"""Recupera a chave de assinatura a partir do backup PKCS#8 da versão."""

from getpass import getpass
import os
from pathlib import Path

from cryptography.hazmat.primitives import serialization as keys


def restore(root: Path, password: bytes) -> Path:
    backup = root / "assinatura"
    key = keys.load_pem_private_key(
        (backup / "farias-league.key.enc").read_bytes(), password=password
    )
    public = key.public_key().public_bytes(
        keys.Encoding.PEM, keys.PublicFormat.SubjectPublicKeyInfo
    )
    if public.strip() not in (root / "scripts/boot.gd").read_text(encoding="utf-8").encode():
        raise ValueError("A chave recuperada não corresponde à chave pública do jogo.")
    directory = root.parent / "Assinatura-FariasLeague"
    directory.mkdir(mode=0o700, exist_ok=True)
    if directory.is_symlink() or directory.resolve().parent != root.parent.resolve():
        raise ValueError("Verifique a pasta de destino da chave.")
    path = directory / "farias-league.key"
    data = key.private_bytes(
        keys.Encoding.PEM, keys.PrivateFormat.TraditionalOpenSSL, keys.NoEncryption()
    )
    with open(path, "xb", opener=lambda p, flags: os.open(p, flags, 0o600)) as f:
        f.write(data)
    return path


if __name__ == "__main__":
    try:
        root = Path(__file__).resolve().parents[2]
        path = restore(root, getpass("Senha do backup de assinatura: ").encode())
    except FileExistsError:
        raise SystemExit("O arquivo de destino já existe. A chave foi preservada.")
    except (OSError, ValueError, TypeError) as error:
        raise SystemExit(f"Não foi possível restaurar a chave. {error}")
    print(f"Chave recuperada em {path}")
