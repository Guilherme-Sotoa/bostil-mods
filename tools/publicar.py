#!/usr/bin/env python3
"""Monta uma edicao do Bostil para os amigos e (com --publicar) publica no GitHub.

Uso:
  python tools/publicar.py                # so monta em dist/ e mostra o resumo (nada e enviado)
  python tools/publicar.py --publicar     # monta, cria a Release v<edicao> e sobe o manifest.json

O que sai em dist/:
  - Bostil-<edicao>.zip         zip do CurseForge (Importar no app): mods do CurseForge pelo manifest.json,
                                 o resto (nossos jars, mods de fora do CurseForge e configs) em overrides/
  - bostil-config-<edicao>.zip  as configs do pack, que o atualizador poe por cima a cada edicao nova
  - os nossos jars              (Plantio, Estacoes, Nutricao, BostilCore, Bostil Tela, Caixinha, CryptoFarm, Bostil Ping)
  - manifest.json               lista completa do que o atualizador confere (url + sha256 de cada arquivo)

Fonte da verdade: a instancia Bostil DEV (pasta mods e config) e o minecraftinstance.json dela (ids do CurseForge).
A edicao e as novidades vem do BostilCore (data/bostilcore/patchnotes.json e lang/pt_br.json) do repositorio Bostil.
So biblioteca padrao. Precisa de git e gh (GitHub CLI) logado para --publicar.
"""
import argparse
import datetime
import hashlib
import io
import json
import subprocess
import sys
import urllib.parse
import urllib.request
import zipfile
from pathlib import Path

REPO = "Guilherme-Sotoa/bostil-mods"
RAIZ = Path(__file__).resolve().parent.parent
DIST = RAIZ / "dist"
INSTANCIA = Path.home() / "curseforge/minecraft/Instances/Bostil DEV"
BOSTIL = Path.home() / "Downloads/Bostil"
RECURSOS = BOSTIL / "bostilcore/src/main/resources"
MINECRAFT = "1.21.1"

# Os nossos jars (prefixo): vao na Release e no overrides/mods do zip.
NOSSOS = ["plantio-", "estacoes-", "nutricao-", "bostilcore-", "bostil-tela-", "caixinha-", "cryptofarm-", "bostilping-"]

# Mods que sairam do pack: o atualizador aposenta (vira .jar.antigo) qualquer jar que comece assim.
REMOVER = [
    "InventoryProfilesNext-", "libIPN-", "emi-", "emi_ores-", "randomium-", "undergroundvillages-",
    "kubejs-", "rhino-", "better_mob_combat_reimagined-", "retrodamageindicators-", "ajustes-",
]

# Configs que NAO vao: copias de seguranca e o que e pessoal ou vem dos padroes do YOSBR (config/yosbr).
FORA_SUFIXOS = (".antigo", ".ligado", ".fmlearlywindow", ".bostil", ".teste", ".bak", ".old")
FORA_TRECHOS = (".antes-", ".antigo")
FORA_CAMINHOS = (
    "config/iris.properties", "config/sodium-options.json", "config/particlerain", "config/xaero/",
    "config/xaerohud.txt", "config/jei/world", "config/spark/", "config/chunky/tasks", "config/sodium-fingerprint.json",
    "config/libipn", "config/ajustes-common.toml",
    "config/bostilcore-client.toml",  # painelDoLivro = true só no DEV (painel do Livro em teste, 17/12/2026)
    "config/cwb.json",  # Cubes Without Borders: modo de tela de cada um, o mod regrava ao fechar o jogo (20/12/2026)
    # progresso e dados do Guilherme, nao sao config
    "config/thematic/discoveries.json", "config/thematic/guide_state.json", "config/control_freak/player.json",
)

# Configs de cliente (gosto de cada um: volume, teclas, HUD, telas, graficos). Vao no zip em "cliente/" e o
# atualizador so as poe para quem ainda nao tem o arquivo; nunca sobrescreve (pedido do Guilherme, 18/12/2026).
CLIENTE_CAMINHOS = (
    "config/MouseTweaks.cfg", "config/dynamic_fps.json", "config/betterclouds-v1.json", "config/betterfog/",
    "config/entityculling.json", "config/immediatelyfast.json", "config/lambdynlights.toml",
    "config/notenoughanimations.json", "config/iris-excluded.json", "config/jade/", "config/emi.css",
    "config/enhanced_bes.properties", "config/badoptimizations.txt", "config/sound_physics_remastered/",
    "config/transition.json", "config/trender.json", "config/sizeable_foliage.properties",
    "config/sodium-mixins.properties", "config/fzzy_config/", "config/control_freak/", "config/gnetum.json",
    "config/mezz_config/", "config/mezz_config_gui/", "config/crash_assistant/", "config/better_lib_popups.json",
    "config/gear_balancer/ui.json", "config/simplytooltips/", "config/neoorigins/hud.json",
    "config/inventoryprofilesnext/", "config/creativecore-client.json",
)


# Configs com "client" no nome que sao ajuste do pack, nao gosto de cada um: vao por cima de todos a cada edicao.
POR_CIMA_CAMINHOS = (
    # Just Enough Threads: plugins do JEI que tem de rodar na thread principal (mainThreadPlugins). Sem o do
    # Apothic Enchanting as receitas de infusao nao aparecem no EMI (22/12/2026, decisao do Guilherme).
    "config/justenoughthreads-client.toml",
)


def eh_cliente(rel):
    if rel in POR_CIMA_CAMINHOS:
        return False
    nome = rel.rsplit("/", 1)[-1].lower()
    if "client" in nome or "/client/" in rel.lower():
        return True
    return any(rel == c or rel.startswith(c.rstrip("/") + "/") for c in CLIENTE_CAMINHOS)


def sha(caminho, alg="sha256"):
    h = hashlib.new(alg)
    with open(caminho, "rb") as f:
        for bloco in iter(lambda: f.read(1 << 20), b""):
            h.update(bloco)
    return h.hexdigest()


def edicao_atual():
    lista = json.loads((RECURSOS / "data/bostilcore/patchnotes.json").read_text(encoding="utf-8"))
    ed = lista[0]
    pt = json.loads((RECURSOS / "assets/bostilcore/lang/pt_br.json").read_text(encoding="utf-8"))
    linhas = [pt[f"bostilcore.patch.{ed['edicao']}.{n}"] for n in range(1, ed["linhas"] + 1)]
    return ed["edicao"], linhas


def addons_curseforge():
    dados = json.loads((INSTANCIA / "minecraftinstance.json").read_text(encoding="utf-8"))
    loader = dados["baseModLoader"]["name"]  # ex.: neoforge-21.1.267
    por_nome, por_sha1 = {}, {}
    for a in dados["installedAddons"]:
        f = a["installedFile"]
        info = {"projectID": a["addonID"], "fileID": f["id"], "url": f.get("downloadUrl"), "nome": a["name"],
                "arquivo": f["fileName"]}
        por_nome[f["fileName"]] = info
        for h in f.get("hashes") or []:
            if h.get("type") == 1:  # sha1
                por_sha1[h["value"]] = info
    return loader, por_nome, por_sha1


def url_encodada(url):
    base, _, arquivo = url.rpartition("/")
    return base + "/" + urllib.parse.quote(urllib.parse.unquote(arquivo))


def modrinth(sha1):
    req = urllib.request.Request(f"https://api.modrinth.com/v2/version_file/{sha1}?algorithm=sha1",
                                 headers={"User-Agent": "bostil-publicar/1.0"})
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            v = json.load(r)
    except Exception:
        return None
    for f in v.get("files", []):
        if f.get("hashes", {}).get("sha1") == sha1:
            return f["url"]
    return None


def configs_do_pack():
    """(arquivo no disco, caminho dentro do zip) das configs que vao para os amigos."""
    saida = []
    for pasta in ("config", "defaultconfigs"):
        raiz = INSTANCIA / pasta
        if not raiz.exists():
            continue
        for p in sorted(raiz.rglob("*")):
            if not p.is_file():
                continue
            rel = p.relative_to(INSTANCIA).as_posix()
            if p.name.endswith(FORA_SUFIXOS) or any(t in parte for parte in rel.split("/") for t in FORA_TRECHOS):
                continue
            if any(rel == c or rel.startswith(c.rstrip("/") + "/") for c in FORA_CAMINHOS):
                continue
            saida.append((p, rel))
    return saida


def montar():
    edicao, novidades = edicao_atual()
    loader, por_nome, por_sha1 = addons_curseforge()
    base_release = f"https://github.com/{REPO}/releases/download/v{edicao}/"
    DIST.mkdir(exist_ok=True)
    for velho in DIST.iterdir():
        velho.unlink()

    itens, cf_files, overrides, nossos = [], [], [], []
    arquivos = [("mods", p) for p in sorted((INSTANCIA / "mods").glob("*.jar"))]
    arquivos += [("shaderpacks", p) for p in sorted((INSTANCIA / "shaderpacks").glob("*.zip"))]
    faltando = []
    for pasta, p in arquivos:
        s1 = sha(p, "sha1")
        info = por_sha1.get(s1) or por_nome.get(p.name)
        item = {"arquivo": p.name, "pasta": pasta, "sha256": sha(p)}
        if any(p.name.startswith(n) for n in NOSSOS):
            item["url"] = base_release + urllib.parse.quote(p.name)
            nossos.append(p)
            overrides.append((p, f"{pasta}/{p.name}"))
        elif info and info.get("url"):
            if info["arquivo"] != p.name:
                sys.exit(f"{p.name}: no CurseForge o arquivo se chama {info['arquivo']}; renomeie nas instancias "
                         "(senao quem instala pelo zip fica com o mod em dobro)")
            item["url"] = url_encodada(info["url"])
            cf_files.append({"projectID": info["projectID"], "fileID": info["fileID"], "required": True})
        else:
            url = modrinth(s1)
            if not url:
                faltando.append(p.name)
                continue
            item["url"] = url
            overrides.append((p, f"{pasta}/{p.name}"))
        itens.append(item)
    if faltando:
        sys.exit("Sem origem para baixar (nem CurseForge, nem Modrinth, nem nosso): " + ", ".join(faltando))

    configs = configs_do_pack()
    zip_config = DIST / f"bostil-config-{edicao}.zip"
    with zipfile.ZipFile(zip_config, "w", zipfile.ZIP_DEFLATED) as z:
        for p, rel in configs:
            z.write(p, ("cliente/" + rel) if eh_cliente(rel) else rel)

    cf_manifest = {
        "minecraft": {"version": MINECRAFT, "modLoaders": [{"id": loader, "primary": True}]},
        "manifestType": "minecraftModpack", "manifestVersion": 1,
        "name": "Bostil", "version": edicao, "author": "Guilherme",
        "files": cf_files, "overrides": "overrides",
    }
    zip_cf = DIST / f"Bostil-{edicao}.zip"
    with zipfile.ZipFile(zip_cf, "w", zipfile.ZIP_DEFLATED) as z:
        z.writestr("manifest.json", json.dumps(cf_manifest, indent=2))
        for p, rel in overrides:
            z.write(p, "overrides/" + rel)
        for p, rel in configs:
            z.write(p, "overrides/" + rel)

    for p in nossos:
        (DIST / p.name).write_bytes(p.read_bytes())

    manifesto = {
        "edicao": edicao,
        "data": datetime.date.today().isoformat(),
        "neoforge": loader,
        "novidades": novidades,
        "mods": itens,
        "remover": REMOVER,
        "configs": {"url": base_release + zip_config.name, "sha256": sha(zip_config)},
    }
    # O Telinha tem Release propria (tools/publicar_telinha.py): a edicao nova so carrega o que ja esta publicado.
    atual = RAIZ / "manifest.json"
    if atual.exists():
        telinha = json.loads(atual.read_text(encoding="utf-8")).get("telinha")
        if telinha:
            manifesto["telinha"] = telinha
    (DIST / "manifest.json").write_text(json.dumps(manifesto, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"Edicao {edicao} ({loader}): {len(itens)} arquivos ({len(cf_files)} do CurseForge, "
          f"{len(nossos)} nossos, {len(overrides) - len(nossos)} de fora), {len(configs)} configs "
          f"({sum(eh_cliente(r) for _, r in configs)} de cliente, so para quem nao tem)")
    print(f"  {zip_cf.name}: {zip_cf.stat().st_size // 1024} KB; {zip_config.name}: {zip_config.stat().st_size // 1024} KB")
    return edicao, novidades


def rodar(*cmd):
    print("$", " ".join(cmd))
    subprocess.run(cmd, cwd=RAIZ, check=True)


def publicar(edicao, novidades):
    estado = subprocess.run(["git", "status", "--porcelain"], cwd=RAIZ, capture_output=True, text=True).stdout
    sujos = [l for l in estado.splitlines() if not l[3:].startswith(("dist/", "manifest.json"))]
    if sujos:
        sys.exit("Repositorio com mudancas fora do manifest.json:\n" + "\n".join(sujos))
    notas = "\n".join("- " + l for l in novidades)
    anexos = [str(p) for p in DIST.iterdir() if p.name != "manifest.json"] + [str(RAIZ / "Atualizar.bat")]
    rodar("gh", "release", "create", f"v{edicao}", "--repo", REPO, "--title", f"Bostil {edicao}", "--notes", notas, *anexos)
    (RAIZ / "manifest.json").write_bytes((DIST / "manifest.json").read_bytes())
    rodar("git", "add", "manifest.json")
    rodar("git", "commit", "-m", f"Edicao {edicao}")
    rodar("git", "push", "origin", "main")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--publicar", action="store_true")
    args = ap.parse_args()
    edicao, novidades = montar()
    if args.publicar:
        publicar(edicao, novidades)


if __name__ == "__main__":
    main()
