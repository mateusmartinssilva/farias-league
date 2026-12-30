"""Empacota o jogo já assinado como .deb amd64, no Windows ou Linux.

Python 3.10+ com cryptography. Depois de exportar o jogo no Windows, use
python tools/export/export_linux.py --base caminho/do/pacote_anterior.deb
Para conferir uma distribuição sem gerar nada, troque --base por --verify.
O pacote anterior fornece somente o motor 4.8, o lançador, o atalho e o ícone.
"""

import argparse
import base64
import hashlib
import io
import json
import os
from pathlib import Path, PurePosixPath
import re
import tarfile
import tempfile

from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import padding

ROOT = Path(__file__).resolve().parents[2]
APP = "./opt/farias-league/"
ENGINE = APP + "farias-league.x86_64"
LAUNCHER = "./usr/bin/farias-league"
# Só reutilize estes quatro arquivos conhecidos do pacote 1.4.6 ou compatível.
RUNTIME = {
    ENGINE: "b82e14a8372e07ac58abf333459175bbe2c156e2c66258390dcc7adb4900a535",
    LAUNCHER: "6b96480e9c54c1f7c9a62a7761d6975260518e8f39f98ca8b117e0a025dc4cc9",
    "./usr/share/applications/farias-league.desktop":
        "236dd3ce043e8280c7a0b7f39bd9bfa68e13b1810efa31822c61329e092bdfc1",
    "./usr/share/icons/hicolor/256x256/apps/farias-league.png":
        "eebd9a4a0a2a4c9e0cbf738d24228a4d7c4fc2c4b8f5dd4b666904c3e95db311",
}


def require(ok, message):
    if not ok:
        raise ValueError(message)


def signed_files(folder):
    raw = (folder / "atualizacao.json").read_bytes()
    envelope = json.loads(raw)
    boot = (ROOT / "scripts/boot.gd").read_text("utf-8")
    pem = re.search(r'const PUBLIC_KEY := "([^"]+)"', boot).group(1)
    key = serialization.load_pem_public_key(pem.encode())
    payload = envelope["payload"].encode()
    key.verify(base64.b64decode(envelope["signature"], validate=True),
               payload, padding.PKCS1v15(), hashes.SHA256())
    info = json.loads(payload)
    version = info["version"]
    require(re.fullmatch(r"\d+\.\d+\.\d+", version), "Versão inválida")
    require(version == json.loads((ROOT / "version.json").read_bytes())["version"],
            "O jogo exportado está em outra versão")
    require(info["engine"] == "4.8-stable (official)", "O motor Linux precisa ser atualizado")

    def checked(path, item):
        data = path.read_bytes()
        require(len(data) == item["size"] and hashlib.sha256(data).hexdigest() == item["sha256"],
                f"Arquivo diferente do manifesto assinado: {path}")
        return data

    files = {
        APP + "atualizacao.json": raw,
        APP + "README.md": (folder / "README.md").read_bytes(),
        APP + "farias-league.pck": checked(folder / "FariasLeague.pck", info["pck"]),
    }
    for skin in info["skins"]:
        name = skin["name"]
        require(Path(name).name == name and "\\" not in name and ":" not in name and
                Path(name).suffix.lower() in {".glb", ".gltf", ".cfg", ".bin", ".png", ".jpg", ".jpeg", ".webp"},
                f"Nome de skin inválido: {name}")
        dest = APP + "skins/" + name
        require(dest not in files, f"Skin duplicada: {name}")
        files[dest] = checked(folder / "skins" / name, skin)
    return version, files


def archives(path):
    """Lê apenas os membros habituais do pacote, sem extrair arquivos no disco."""
    with path.open("rb") as src:
        require(src.read(8) == b"!<arch>\n", "Cabeçalho ar inválido")
        for name in ("debian-binary", "control.tar.xz", "data.tar.xz"):
            header = src.read(60)
            require(len(header) == 60 and header[:16].strip().rstrip(b"/") == name.encode()
                    and header[58:] == b"\x60\n", f"Esperado {name}")
            length = int(header[48:58])
            require(0 < length <= path.stat().st_size - src.tell(), f"Tamanho inválido de {name}")
            data = src.read(length)
            if length % 2:
                require(src.read(1) == b"\n", f"Alinhamento inválido de {name}")
            if name == "debian-binary":
                require(data == b"2.0\n", "Versão de .deb inválida")
            else:
                with tarfile.open(fileobj=io.BytesIO(data), mode="r|xz") as archive:
                    yield name, archive
        require(src.read(1) == b"", "Conteúdo excedente no .deb")


def load_runtime(path):
    files = {}
    for name, archive in archives(path):
        if name != "data.tar.xz":
            continue
        for item in archive:
            if item.name in RUNTIME:
                require(item.isfile() and item.size <= 80_000_000 and item.name not in files, item.name)
                data = archive.extractfile(item).read()
                require(hashlib.sha256(data).hexdigest() == RUNTIME[item.name],
                        f"Arquivo Linux desconhecido: {item.name}")
                files[item.name] = data
    require(files.keys() == RUNTIME.keys(), "Motor Linux ou atalhos ausentes")
    return files


def with_dirs(files):
    entries = {".": None}
    for name in files:
        for parent in PurePosixPath(name).parents:
            if str(parent) != ".":
                entries["./" + str(parent)] = None
    return entries | files


def package_contents(version, files):
    data = with_dirs(files)
    kib = sum(1 if b is None else (len(b) + 1023) // 1024 for b in data.values())
    control = f"""Package: farias-league
Version: {version}
Section: games
Priority: optional
Architecture: amd64
Installed-Size: {kib}
Depends: libc6, libgl1, libx11-6, libxcursor1, libxinerama1, libxrandr2, libxi6, libasound2 | libasound2t64, libpulse0
Maintainer: Farias League <noreply@localhost>
Description: Farias League - futebol com carros
 Jogo para LAN feito na Godot 4.8.
"""
    return {"control.tar.xz": with_dirs({"./control": control.encode()}), "data.tar.xz": data}


def mode(name, content):
    return 0o755 if content is None or name in (ENGINE, LAUNCHER) else 0o644


def pack(dst, contents, timestamp):
    def member(name, data):
        dst.write(f"{name:<16}{timestamp:<12}{0:<6}{0:<6}100644  {len(data):<10}\x60\n".encode())
        dst.write(data)
        if len(data) % 2:
            dst.write(b"\n")

    dst.write(b"!<arch>\n")
    member("debian-binary", b"2.0\n")
    for archive_name, files in contents.items():
        buf = io.BytesIO()
        with tarfile.open(fileobj=buf, format=tarfile.USTAR_FORMAT, mode="w:xz", preset=3) as tar:
            for name, data in sorted(files.items()):
                item = tarfile.TarInfo(name)
                item.uname = item.gname = "root"
                item.mtime = timestamp
                item.mode = mode(name, data)
                item.type = tarfile.DIRTYPE if data is None else tarfile.REGTYPE
                item.size = len(data) if data else 0
                tar.addfile(item, io.BytesIO(data) if data is not None else None)
        member(archive_name, buf.getvalue())


def verify(path, contents):
    for archive_name, archive in archives(path):
        pending = contents[archive_name].copy()
        for item in archive:
            require(item.name in pending, f"Entrada inesperada: {item.name}")
            expected = pending.pop(item.name)
            require(item.uid == item.gid == 0 and item.mode == mode(item.name, expected), item.name)
            if expected is None:
                require(item.isdir(), item.name)
            else:
                require(item.isfile() and item.size == len(expected) and
                        archive.extractfile(item).read() == expected, item.name)
        require(not pending, f"Faltam {list(pending)}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--windows", type=Path, default=ROOT / "build/FariasLeague")
    parser.add_argument("--out", type=Path, default=ROOT / "build/Linux")
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--base", type=Path, help="Pacote anterior com o motor 4.8")
    group.add_argument("--verify", type=Path, help="Conferir o pacote indicado")
    args = parser.parse_args()
    version, files = signed_files(args.windows)
    files.update(load_runtime(args.base or args.verify))
    contents = package_contents(version, files)
    if args.verify:
        target = args.verify
        verify(target, contents)
    else:
        args.out.mkdir(parents=True, exist_ok=True)
        target = args.out / f"farias-league_{version}_amd64.deb"
        require(target.resolve() != args.base.resolve(), "Não sobrescreva a base. Use outro --out")
        epoch = int(os.environ.get("SOURCE_DATE_EPOCH", (args.windows / "FariasLeague.pck").stat().st_mtime))
        with tempfile.TemporaryDirectory(dir=args.out) as work:
            tmp = Path(work) / target.name
            with tmp.open("wb") as output:
                pack(output, contents, epoch)
            verify(tmp, contents)
            tmp.replace(target)
    print(f"Pacote conferido: {target} ({target.stat().st_size} bytes)")
    print(f"SHA256: {hashlib.sha256(target.read_bytes()).hexdigest()}")


if __name__ == "__main__":
    main()
