#!/usr/bin/env python3
"""Publica uma versao nova do Telinha para o atualizador do Bostil.

Uso:
  python tools/publicar_telinha.py <Telinha-Instalador.exe> <versao>              # so mostra o resumo
  python tools/publicar_telinha.py <Telinha-Instalador.exe> <versao> --publicar   # cria a Release e sobe o manifest.json

O atualizador so atualiza quem ja tem o Telinha instalado; quem nao tem nao recebe nada.
So biblioteca padrao. Precisa de git e gh (GitHub CLI) logado para --publicar.
"""
import argparse
import hashlib
import json
import re
import subprocess
import sys
from pathlib import Path

REPO = "Guilherme-Sotoa/bostil-mods"
RAIZ = Path(__file__).resolve().parent.parent
NOME = "Telinha-Instalador.exe"


def rodar(*cmd):
    print("$", " ".join(cmd))
    subprocess.run(cmd, cwd=RAIZ, check=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("instalador")
    ap.add_argument("versao")
    ap.add_argument("--publicar", action="store_true")
    args = ap.parse_args()

    exe = Path(args.instalador)
    if exe.name != NOME or not exe.is_file():
        sys.exit(f"Passe o arquivo {NOME} (recebi {exe})")
    if not re.fullmatch(r"\d+\.\d+\.\d+", args.versao):
        sys.exit("Versao no formato 2.0.3")
    tag = f"telinha-v{args.versao}"
    bloco = {
        "versao": args.versao,
        "url": f"https://github.com/{REPO}/releases/download/{tag}/{NOME}",
        "sha256": hashlib.sha256(exe.read_bytes()).hexdigest(),
    }
    print(f"Telinha {args.versao}: {exe.stat().st_size // (1024 * 1024)} MB, sha256 {bloco['sha256']}")
    if not args.publicar:
        print("(nada foi enviado; use --publicar)")
        return

    estado = subprocess.run(["git", "status", "--porcelain"], cwd=RAIZ, capture_output=True, text=True).stdout
    sujos = [l for l in estado.splitlines() if not l[3:].startswith(("dist/", "manifest.json"))]
    if sujos:
        sys.exit("Repositorio com mudancas fora do manifest.json:\n" + "\n".join(sujos))
    rodar("gh", "release", "create", tag, "--repo", REPO, "--title", f"Telinha {args.versao}",
          "--notes", "Instalador do Telinha. O Atualizar.bat atualiza sozinho quem ja tem o Telinha.",
          "--latest=false", str(exe))
    caminho = RAIZ / "manifest.json"
    manifesto = json.loads(caminho.read_text(encoding="utf-8"))
    manifesto["telinha"] = bloco
    caminho.write_text(json.dumps(manifesto, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    rodar("git", "add", "manifest.json")
    rodar("git", "commit", "-m", f"Telinha {args.versao}")
    rodar("git", "push", "origin", "main")


if __name__ == "__main__":
    main()
