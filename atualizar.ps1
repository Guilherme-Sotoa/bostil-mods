# Atualizador do Bostil
# PowerShell 5.1, sem modulos extras. Nunca apaga jar: o que sai vira ".jar.antigo".
param(
    [string]$Instancia = '',
    [string]$Manifesto = 'https://raw.githubusercontent.com/Guilherme-Sotoa/bostil-mods/main/manifest.json',
    [switch]$SimularJogoAberto   # so para teste: finge que o Minecraft esta aberto nos primeiros 15 s
)
$fimSimulacao = (Get-Date).AddSeconds(15)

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

# Telinha (app de transmitir tela dos amigos) instalado neste PC: versao, ou $null se nao tem.
function VersaoTelinha {
    $chaves = @(Get-ChildItem 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall' -ErrorAction SilentlyContinue |
        ForEach-Object { Get-ItemProperty -LiteralPath $_.PSPath -ErrorAction SilentlyContinue } |
        Where-Object { $_.DisplayName -like 'Telinha*' -and $_.DisplayVersion })
    if ($chaves.Count -eq 0) { return $null }
    try { return [version]$chaves[0].DisplayVersion } catch { return $null }
}

# Atualiza o Telinha de quem ja tem (quem nao tem nao recebe nada). Erro aqui so avisa: nao mexe no pack.
function AtualizarTelinha($info, $tmp) {
    if (-not $info -or -not $info.versao) { return }
    $instalada = VersaoTelinha
    if (-not $instalada) { return }
    $nova = [version]$info.versao
    if ($instalada -ge $nova) { Ok ('Telinha em dia (' + $info.versao + ')'); return }
    Titulo ('Telinha: atualizando da ' + $instalada + ' para a ' + $info.versao)
    try {
        $instalador = Join-Path $tmp 'Telinha-Instalador.exe'
        Write-Host '  baixando...'
        Baixar $info.url $instalador
        if ((Sha256 $instalador) -ne $info.sha256) { throw 'o arquivo baixado nao confere (sha256)' }
        if (Get-Process -Name 'Telinha' -ErrorAction SilentlyContinue) {
            Write-Host '  O Telinha esta aberto. Feche ele para terminar (ou feche esta janela para pular).'
            while (Get-Process -Name 'Telinha' -ErrorAction SilentlyContinue) { Start-Sleep -Seconds 2 }
            Start-Sleep -Seconds 1
        }
        $p = Start-Process -FilePath $instalador -ArgumentList '/S' -Wait -PassThru
        $depois = VersaoTelinha
        if ($p.ExitCode -ne 0) { throw ('o instalador terminou com codigo ' + $p.ExitCode) }
        if (-not $depois -or $depois -lt $nova) { throw 'a versao instalada nao mudou' }
        Ok ('Telinha atualizado para a ' + $info.versao)
    } catch {
        Aviso ('Telinha nao foi atualizado: ' + $_.Exception.Message + '. O pack nao foi afetado; rode de novo depois.')
    }
}

# O jogo segura o logs\latest.log da instancia do comeco ao fim: se nao da para abrir
# esse arquivo sozinho, o Bostil esta aberto (outra instancia ou outro Java aberto nao contam).
function JogoAberto($inst) {
    if ($SimularJogoAberto -and ((Get-Date) -lt $fimSimulacao)) { return $true }
    $log = Join-Path $inst 'logs\latest.log'
    if (-not (Test-Path -LiteralPath $log)) { return $false }
    try {
        $f = [IO.File]::Open($log, 'Open', 'Read', 'None')
        $f.Close()
        return $false
    } catch {
        return $true
    }
}

Write-Host '=============================================' -ForegroundColor Cyan
Write-Host '           Atualizador do Bostil' -ForegroundColor Cyan
Write-Host '=============================================' -ForegroundColor Cyan

# 1. Instancia: pasta do CurseForge com o BostilCore na pasta mods, ou com "Bostil" no nome.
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
    $abertoNoComeco = JogoAberto $Instancia
    if ($abertoNoComeco) {
        Titulo 'O Bostil esta aberto: pode continuar jogando.'
        Write-Host '  Vou baixar tudo agora e trocar quando voce fechar o jogo.'
    }

    # 2. Manifesto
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

    # 3. Mods (e shaderpacks): confere cada um pelo sha256; baixa o que falta ou mudou.
    #    Tudo fica na pasta temporaria ate o jogo fechar.
    $prontos = @(); $emDia = 0
    $total = @($man.mods).Count; $i = 0
    foreach ($m in $man.mods) {
        $i++
        $destino = Join-Path (Join-Path $Instancia $m.pasta) $m.arquivo
        if ((Test-Path -LiteralPath $destino) -and ((Sha256 $destino) -eq $m.sha256)) { $emDia++; continue }
        Write-Host ('  [{0}/{1}] baixando {2}' -f $i, $total, $m.arquivo)
        $baixado = Join-Path $tmp ('dl-' + $i)
        try {
            Baixar $m.url $baixado
            if ((Sha256 $baixado) -ne $m.sha256) { throw 'o arquivo baixado nao confere (sha256)' }
            $prontos += [pscustomobject]@{ baixado = $baixado; destino = $destino; arquivo = $m.arquivo }
        } catch {
            Erro ($m.arquivo + ': ' + $_.Exception.Message)
            $falhas++
        }
    }
    Ok ('{0} em dia, {1} baixados' -f $emDia, $prontos.Count)

    $configOk = $antes -and ($antes.config -eq $man.edicao)
    $zip = Join-Path $tmp 'config.zip'
    $zipPronto = $false
    if (-not $configOk) {
        try {
            Baixar $man.configs.url $zip
            if ((Sha256 $zip) -ne $man.configs.sha256) { throw 'o zip baixado nao confere (sha256)' }
            $zipPronto = $true
        } catch {
            Erro ('configs: ' + $_.Exception.Message)
            $falhas++
        }
    }

    # 4. Jogo aberto: espera fechar. Nada na instancia foi mexido ate aqui.
    if (JogoAberto $Instancia) {
        Titulo 'Tudo baixado. Agora e so FECHAR O JOGO quando quiser.'
        Write-Host '  Deixe esta janela aberta: a troca e feita sozinha assim que o jogo fechar.'
        Write-Host '  (Fechar esta janela antes cancela; e so rodar de novo depois.)'
        do {
            while (JogoAberto $Instancia) { Start-Sleep -Seconds 2 }
            Start-Sleep -Seconds 2   # respiro para o jogo soltar os arquivos
        } while (JogoAberto $Instancia)
        Ok 'O jogo fechou. Trocando...'
    }

    foreach ($p in $prontos) {
        try {
            $pasta = Split-Path $p.destino -Parent
            if (-not (Test-Path -LiteralPath $pasta)) { New-Item -ItemType Directory -Path $pasta | Out-Null }
            if (Test-Path -LiteralPath $p.destino) { [void](Aposentar $p.destino) }
            Move-Item -LiteralPath $p.baixado -Destination $p.destino
        } catch {
            Erro ($p.arquivo + ': ' + $_.Exception.Message)
            $falhas++
        }
    }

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
    if ($zipPronto) {
        Titulo 'Configs do pack'
        try {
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

    # 8. Telinha (so para quem ja tem). Depois do registro: fechar a janela aqui nao estraga o pack.
    AtualizarTelinha $man.telinha $tmp

    # 9. Resumo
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
