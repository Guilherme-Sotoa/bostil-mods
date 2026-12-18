# Atualizador do Bostil
# PowerShell 5.1, sem modulos extras. Nunca apaga jar: o que sai vira ".jar.antigo".
param(
    [string]$Instancia = '',
    [string]$Manifesto = 'https://raw.githubusercontent.com/Guilherme-Sotoa/bostil-mods/main/manifest.json',
    [switch]$SimularJogoAberto   # so para teste: finge que o Minecraft esta aberto
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}
Add-Type -AssemblyName System.IO.Compression.FileSystem

function Titulo($t)  { Write-Host ''; Write-Host $t -ForegroundColor Cyan }
function Ok($t)      { Write-Host ('  [ok] ' + $t) -ForegroundColor Green }
function Aviso($t)   { Write-Host ('  [!]  ' + $t) -ForegroundColor Yellow }
function Erro($t)    { Write-Host ('  [X]  ' + $t) -ForegroundColor Red }

# Baixa (http/https) ou copia (file:/// ou caminho local) para o destino.
function Baixar($origem, $destino) {
    if ($origem -match '^file:///') {
        Copy-Item -LiteralPath ([Uri]$origem).LocalPath -Destination $destino -Force
    } elseif ($origem -match '^https?://') {
        $wc = New-Object Net.WebClient
        $wc.Headers.Add('User-Agent', 'BostilAtualizador/1.0')
        try { $wc.DownloadFile($origem, $destino) } finally { $wc.Dispose() }
    } else {
        Copy-Item -LiteralPath $origem -Destination $destino -Force
    }
}

function Sha256($caminho) { return (Get-FileHash -LiteralPath $caminho -Algorithm SHA256).Hash.ToLowerInvariant() }

# Renomeia para .antigo (numera se ja existir um igual). Nunca apaga.
function Aposentar($caminho) {
    $alvo = $caminho + '.antigo'
    $n = 2
    while (Test-Path -LiteralPath $alvo) { $alvo = $caminho + '.antigo' + $n; $n++ }
    Rename-Item -LiteralPath $caminho -NewName (Split-Path $alvo -Leaf)
    return (Split-Path $alvo -Leaf)
}

Write-Host '=============================================' -ForegroundColor Cyan
Write-Host '           Atualizador do Bostil' -ForegroundColor Cyan
Write-Host '=============================================' -ForegroundColor Cyan

# 1. Jogo aberto?
if ($SimularJogoAberto -or (Get-Process -Name javaw -ErrorAction SilentlyContinue)) {
    Titulo 'O Minecraft esta aberto.'
    Erro 'Feche o jogo e rode este arquivo de novo.'
    Erro 'Nada foi mexido.'
    exit 2
}

# 2. Instancia: pasta do CurseForge com o BostilCore na pasta mods, ou com "Bostil" no nome.
$raizInstancias = Join-Path $env:USERPROFILE 'curseforge\minecraft\Instances'
if ($Instancia -eq '') {
    $cands = @()
    if (Test-Path -LiteralPath $raizInstancias) {
        $cands = @(Get-ChildItem -LiteralPath $raizInstancias -Directory | Where-Object {
            $m = Join-Path $_.FullName 'mods'
            (Test-Path -LiteralPath $m) -and (($_.Name -like '*Bostil*') -or
                (@(Get-ChildItem -LiteralPath $m -Filter 'bostilcore-*.jar' -File -ErrorAction SilentlyContinue).Count -gt 0))
        })
    }
    if ($cands.Count -eq 1) {
        $Instancia = $cands[0].FullName
    } elseif ($cands.Count -gt 1) {
        Titulo 'Achei mais de uma instalacao do Bostil. Qual voce quer atualizar?'
        for ($i = 0; $i -lt $cands.Count; $i++) { Write-Host ('  {0}) {1}' -f ($i + 1), $cands[$i].Name) }
        $r = Read-Host 'Digite o numero'
        $n = 0
        if (-not [int]::TryParse($r, [ref]$n) -or $n -lt 1 -or $n -gt $cands.Count) { Erro 'Numero invalido. Nada foi mexido.'; exit 1 }
        $Instancia = $cands[$n - 1].FullName
    } else {
        Titulo 'Nao achei o Bostil no CurseForge.'
        Write-Host '  Primeiro instale o pack: no CurseForge, Criar perfil > Importar > escolha o Bostil-<versao>.zip.'
        Write-Host '  Se ja instalou: clique com o botao direito no pack > Abrir pasta, e cole aqui o caminho dessa pasta.'
        $Instancia = (Read-Host 'Caminho da pasta (Enter para sair)').Trim('"').Trim()
        if ($Instancia -eq '') { exit 1 }
    }
}
$Instancia = $Instancia.Trim('"')
if ((Split-Path $Instancia -Leaf) -ieq 'mods') { $Instancia = Split-Path $Instancia -Parent }
$pastaMods = Join-Path $Instancia 'mods'
if (-not (Test-Path -LiteralPath $pastaMods)) { Erro ('Nao existe a pasta mods em: ' + $Instancia); Erro 'Nada foi mexido.'; exit 1 }
Titulo 'Instalacao escolhida:'
Write-Host ('  ' + $Instancia)

$registro = Join-Path $Instancia 'bostil-atualizador.json'
$antes = $null
if (Test-Path -LiteralPath $registro) {
    try { $antes = Get-Content -LiteralPath $registro -Raw -Encoding UTF8 | ConvertFrom-Json } catch { $antes = $null }
}

$tmp = Join-Path ([IO.Path]::GetTempPath()) ('bostil-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $tmp | Out-Null
$falhas = 0
try {
    # 3. Manifesto
    $arqManifesto = Join-Path $tmp 'manifest.json'
    try {
        Baixar $Manifesto $arqManifesto
        $man = Get-Content -LiteralPath $arqManifesto -Raw -Encoding UTF8 | ConvertFrom-Json
    } catch {
        Erro 'Nao consegui ler a lista de mods (internet fora do ar?).'
        Erro 'Nada foi mexido.'
        exit 1
    }
    Titulo ('Edicao ' + $man.edicao + ' (' + @($man.mods).Count + ' arquivos)')
    if ($antes -and $antes.edicao) { Write-Host ('  Voce estava na ' + $antes.edicao + '.') }

    # 4. Mods (e shaderpacks): confere cada um pelo sha256; baixa o que falta ou mudou.
    $novos = 0; $emDia = 0
    $total = @($man.mods).Count; $i = 0
    foreach ($m in $man.mods) {
        $i++
        $pasta = Join-Path $Instancia $m.pasta
        if (-not (Test-Path -LiteralPath $pasta)) { New-Item -ItemType Directory -Path $pasta | Out-Null }
        $destino = Join-Path $pasta $m.arquivo
        if ((Test-Path -LiteralPath $destino) -and ((Sha256 $destino) -eq $m.sha256)) { $emDia++; continue }
        Write-Host ('  [{0}/{1}] baixando {2}' -f $i, $total, $m.arquivo)
        $baixado = Join-Path $tmp ('dl-' + $i)
        try {
            Baixar $m.url $baixado
            if ((Sha256 $baixado) -ne $m.sha256) { throw 'o arquivo baixado nao confere (sha256)' }
            if (Test-Path -LiteralPath $destino) { [void](Aposentar $destino) }
            Move-Item -LiteralPath $baixado -Destination $destino
            $novos++
        } catch {
            Erro ($m.arquivo + ': ' + $_.Exception.Message)
            $falhas++
        }
    }
    Ok ('{0} em dia, {1} baixados' -f $emDia, $novos)

    # 5. O que saiu do pack: estava na lista anterior e nao esta na nova, ou comeca com um prefixo de "remover".
    $agora = @{}
    foreach ($m in $man.mods) { $agora[($m.pasta + '/' + $m.arquivo).ToLowerInvariant()] = $true }
    $saidas = @()
    if ($antes -and $antes.arquivos) {
        foreach ($a in $antes.arquivos) {
            $c = Join-Path $Instancia $a
            if (-not $agora.ContainsKey($a.ToLowerInvariant()) -and (Test-Path -LiteralPath $c)) { $saidas += $c }
        }
    }
    foreach ($f in (Get-ChildItem -LiteralPath $pastaMods -Filter '*.jar' -File)) {
        if ($agora.ContainsKey(('mods/' + $f.Name).ToLowerInvariant())) { continue }
        foreach ($p in $man.remover) {
            if ($f.Name.StartsWith($p, [StringComparison]::OrdinalIgnoreCase)) { $saidas += $f.FullName; break }
        }
    }
    foreach ($c in ($saidas | Select-Object -Unique)) {
        if (Test-Path -LiteralPath $c) { Aviso ('saiu do pack: ' + (Split-Path $c -Leaf) + ' -> ' + (Aposentar $c)) }
    }

    # 6. Configs do pack: as de servidor vao por cima a cada edicao nova; as de cliente so para quem nao tem.
    $configOk = $antes -and ($antes.config -eq $man.edicao)
    if (-not $configOk) {
        Titulo 'Configs do pack'
        $zip = Join-Path $tmp 'config.zip'
        try {
            Baixar $man.configs.url $zip
            if ((Sha256 $zip) -ne $man.configs.sha256) { throw 'o zip baixado nao confere (sha256)' }
            $arq = [IO.Compression.ZipFile]::OpenRead($zip)
            $n = 0
            try {
                foreach ($e in $arq.Entries) {
                    if ($e.FullName.EndsWith('/')) { continue }
                    # Config de cliente (gosto de cada um): so entra se o arquivo ainda nao existe.
                    $cliente = $e.FullName.StartsWith('cliente/')
                    $rel = $(if ($cliente) { $e.FullName.Substring(8) } else { $e.FullName })
                    $alvo = Join-Path $Instancia ($rel -replace '/', '\')
                    if ($cliente -and (Test-Path -LiteralPath $alvo)) { continue }
                    $dir = Split-Path $alvo -Parent
                    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
                    [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $alvo, $true)
                    $n++
                }
            } finally { $arq.Dispose() }
            Ok ($n.ToString() + ' arquivos de config')
            $configOk = $true
        } catch {
            Erro ('configs: ' + $_.Exception.Message)
            $falhas++
        }
    }

    # 7. Registro do que foi instalado (para a proxima edicao saber o que saiu).
    $reg = [ordered]@{
        edicao   = $(if ($falhas -eq 0) { $man.edicao } elseif ($antes) { $antes.edicao } else { '' })
        config   = $(if ($configOk) { $man.edicao } elseif ($antes) { $antes.config } else { '' })
        arquivos = @($man.mods | ForEach-Object { $_.pasta + '/' + $_.arquivo })
    }
    [IO.File]::WriteAllText($registro, ($reg | ConvertTo-Json -Depth 3), (New-Object Text.UTF8Encoding $false))

    # 8. Resumo
    Titulo ('Novidades da ' + $man.edicao + ':')
    foreach ($l in $man.novidades) { Write-Host ('  - ' + $l) }
    Write-Host ''
    if ($falhas -eq 0) {
        Write-Host 'Tudo certo! Pode abrir o jogo.' -ForegroundColor Green
    } else {
        Write-Host ('Terminou com ' + $falhas + ' erro(s). Rode de novo; se repetir, mande o texto desta janela para o Guilherme.') -ForegroundColor Yellow
        exit 3
    }
} finally {
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
