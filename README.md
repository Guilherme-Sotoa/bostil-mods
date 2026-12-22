# Bostil

Modpack do Guilherme e dos amigos (Minecraft 1.21.1, NeoForge). Aqui ficam o instalador e o atualizador.

## Primeira vez (instalar o pack)

1. Instale o app do [CurseForge](https://www.curseforge.com/download/app) e abra a aba **Minecraft**.
2. Baixe o **`Bostil-<versão>.zip`** da [última versão](https://github.com/Guilherme-Sotoa/bostil-mods/releases/latest) (não descompacte).
3. No CurseForge: **Criar perfil personalizado** (o "+" do lado de "Meus modpacks") > **Importar** > escolha o zip. Ele baixa os mods sozinho (uns 1,3 GB).
4. Baixe também o [`Atualizar.bat`](https://github.com/Guilherme-Sotoa/bostil-mods/releases/latest/download/Atualizar.bat) e guarde onde quiser.
5. Dê dois cliques no `Atualizar.bat` (confere tudo e acerta o que faltar). Quando aparecer "Tudo certo!", abra o jogo pelo CurseForge.
6. **Memória**: no CurseForge, nos três pontinhos do Bostil > Configurações do perfil, ponha pelo menos **12 GB** de RAM (16 se tiver 32 GB no PC).
   Em "Argumentos adicionais de Java", acrescente: `-XX:ReservedCodeCacheSize=512M -XX:MaxGCPauseMillis=30`

## Edição nova (atualizar)

1. Dê dois cliques no `Atualizar.bat`, **com o jogo aberto ou fechado**. Ele sempre busca a versão mais nova de si mesmo.
2. Com o jogo aberto: pode continuar jogando. Ele baixa tudo e avisa; **deixe a janela dele aberta** e, quando quiser, feche o jogo. A troca é feita sozinha assim que o jogo fecha.
3. Espere o "Tudo certo!" e abra o jogo.

**Não use "Atualizar" no app do CurseForge para o Bostil**: ele pode trocar mods por versões que o pack não usa. Quem cuida das versões é o `Atualizar.bat`.

## O que o atualizador faz

- Acha sozinho a instalação do Bostil no CurseForge (se tiver mais de uma, pergunta; se não achar, pede a pasta).
- Confere cada mod pela assinatura (sha256): o que está em dia, pula; o que falta ou mudou, baixa.
- Com o Bostil aberto, só baixa: nada na pasta do jogo muda até ele fechar. Fechar a janela do atualizador antes disso cancela sem estragar nada (é só rodar de novo).
- **Não apaga nada.** Mod que saiu do pack vira `.jar.antigo` na mesma pasta (o jogo ignora).
- A cada edição nova, põe as configs do pack por cima. As de cliente (vídeo, teclas, som, HUD, minimapa, shader, JEI, Jade) só vêm se você ainda não tiver o arquivo: o que você mudou fica como você deixou.
- Mostra as novidades da edição no fim.
- Se você tem o **Telinha** (o app de transmitir tela), atualiza ele também. Quem não tem não recebe nada. Se o Telinha estiver aberto, ele pede para fechar.

## Se der erro

- **"O Windows protegeu o computador" (SmartScreen)**: **Mais informações** > **Executar assim mesmo**. O `.bat` só roda o `atualizar.ps1` deste repositório; dá para abrir os dois no Bloco de Notas.
- **"Não consegui ler a lista de mods"**: veja a internet e tente de novo.
- **Algum mod com erro**: o resto fica instalado. Rode de novo; se repetir, mande o texto da janela para o Guilherme.

---

## Para o Guilherme

Edição nova, depois de o Bostil DEV estar pronto e a edição nova estar no `EDITIONS` do BostilCore:

```
python tools/publicar.py             # monta em dist/ e mostra o resumo (nada é enviado)
python tools/publicar.py --publicar  # cria a Release v<edição> e sobe o manifest.json
```

- A fonte é a instância **Bostil DEV** (pastas `mods`, `shaderpacks`, `config`, `defaultconfigs`) e o `minecraftinstance.json` dela (ids do CurseForge). A edição e as novidades vêm do BostilCore (`patchnotes.json` e `pt_br.json`) do repositório Bostil.
- Mod do CurseForge vai pelo link do CDN dele; mod de fora (posto à mão) é procurado no Modrinth pelo sha1; os nossos vão como anexo da Release. Sem origem, o script para e diz qual.
- Mod que saiu do pack: o atualizador aposenta sozinho (estava na lista anterior e não está na nova). Para pegar quem montou o pack de outro jeito, ponha o prefixo em `REMOVER` no `tools/publicar.py`.
- Configs: tudo de `config/` e `defaultconfigs/`, menos cópias de segurança e o que é pessoal ou vem do YOSBR (`FORA_CAMINHOS`). As de cliente (`eh_cliente`, `CLIENTE_CAMINHOS`) vão em `cliente/` dentro do zip e só entram onde não existem. Exceção: as de `POR_CIMA_CAMINHOS` (hoje só `config/justenoughthreads-client.toml`) têm "client" no nome mas são ajuste do pack e vão por cima de todos.
- Telinha novo: `python tools/publicar_telinha.py <Telinha-Instalador.exe> <versão>` mostra o resumo; com `--publicar` cria a Release `telinha-v<versão>` e põe o bloco `telinha` no `manifest.json`. As edições novas do pack mantêm esse bloco sozinhas.
- O `atualizar.ps1` precisa continuar salvo em UTF-8 **com BOM**, e o `Atualizar.bat` com fim de linha CRLF.
- Jogo aberto = o `logs\latest.log` da instância preso (o jogo segura esse arquivo enquanto roda); outra instância ou outro Java aberto não contam. `-SimularJogoAberto` finge o jogo aberto nos primeiros 15 s.
- Teste local sem rede: `.\atualizar.ps1 -Instancia "<pasta>" -Manifesto "<manifest.json local>"` (as URLs do manifesto podem ser `file:///...`).
