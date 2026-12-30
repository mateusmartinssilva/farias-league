"""Gera um MSI por usuário a partir da exportação Windows assinada.

Requer Windows e CPython 3.12 x64 (msilib deixou de existir na versão 3.13).
Execute após export_windows.ps1. Nenhuma chave privada é necessária.
"""

import ctypes
import hashlib
import json
import os
import re
import subprocess
import tempfile
import uuid
from pathlib import Path

import msilib as m
from msilib import schema, sequence


ROOT = Path(__file__).resolve().parents[2]
GAME = ROOT / "build" / "FariasLeague"
OUTPUT = ROOT / "build" / "Windows"
APP = "Farias League"
UPGRADE = "{39B8B0DA-57AE-4773-81B8-C7FDEEC65C81}"
CAB = "Farias.cab"


def guid(name):
    return "{" + str(uuid.uuid5(uuid.UUID(UPGRADE), name)).upper() + "}"


def check(ok, message):
    if not ok:
        raise ValueError(message)


def inputs():
    version = json.loads((ROOT / "version.json").read_text(encoding="utf-8-sig"))["version"]
    check(re.fullmatch(r"\d+\.\d+\.\d+", version), "Versão inválida")
    env = json.loads((GAME / "atualizacao.json").read_text(encoding="utf-8-sig"))
    info = json.loads(env["payload"])
    check(info["version"] == version and env["signature"], "Confira a exportação assinada")
    files = [GAME / "FariasLeague.exe", GAME / "atualizacao.json", GAME / "README.md"]
    for entry in [info["pck"], *info["skins"]]:
        if entry is info["pck"]:
            path = GAME / "FariasLeague.pck"
        else:
            name = entry["name"]
            check(Path(name).name == name and name.lower().endswith(".glb"), "Skin inválida")
            path = GAME / "skins" / name
        check(path.stat().st_size == entry["size"] and
              hashlib.sha256(path.read_bytes()).hexdigest() == entry["sha256"], str(path))
        files.append(path)
    check(len(set(files)) == len(files), "Arquivo duplicado")
    return version, {f"GameFile{i:03d}": path for i, path in enumerate(files)}


def sequences(db):
    # Remover a versão antiga dentro da transação permite reverter a troca.
    for table in ("InstallExecuteSequence", "InstallUISequence",
                  "AdminExecuteSequence", "AdminUISequence"):
        rows = []
        for action, condition, order in getattr(sequence, table):
            if order < 0:
                continue
            if action == "LaunchConditions":
                order = 250  # depois de FindRelatedProducts
            elif action == "RemoveExistingProducts":
                order = 1520
            rows.append((action, condition, order))
        if table == "InstallUISequence":
            rows.extend([("Welcome", "NOT Installed", 1250), ("Done", "NOT Installed", -1)])
        m.add_data(db, table, rows)
    m.add_data(db, "TextStyle", [("Normal", "Segoe UI", 9, None, 0),
                                 ("Title", "Segoe UI", 15, None, 1)])
    title = "[ProductName] [ProductVersion]"
    welcome = m.Dialog(db, "Welcome", 50, 50, 310, 156, 3, title, "Go", "Go", "Cancel")
    welcome.text("Header", 14, 12, 280, 22, 3, r"{\Title}" + title)
    welcome.text("Body", 14, 45, 280, 32, 3, "O jogo e os carros ficam no seu perfil. "
                 "Para jogar, abra Farias League no menu Iniciar.")
    welcome.text("Path", 14, 82, 280, 30, 3, "[INSTALLDIR]")
    welcome.line("Line", 0, 115, 310, 1)
    welcome.pushbutton("Go", 148, 126, 70, 19, 3, "Instalar", "Cancel").event("EndDialog", "Return")
    welcome.pushbutton("Cancel", 226, 126, 70, 19, 3, "Cancelar", "Go").event("EndDialog", "Exit")
    done = m.Dialog(db, "Done", 50, 50, 310, 115, 3, title, "OK", "OK", "OK")
    done.text("Header", 14, 12, 280, 22, 3, r"{\Title}Tudo pronto!")
    done.text("Body", 14, 44, 280, 25, 3, "Abra Farias League pelo menu Iniciar.")
    done.pushbutton("OK", 226, 83, 70, 19, 3, "Concluir", "OK").event("EndDialog", "Return")


def create(package, version, files):
    db = m.init_database(str(package), schema, APP, guid("Product/" + version), version, APP)
    si = db.GetSummaryInformation(4)
    si.SetProperty(m.PID_TEMPLATE, "x64;1046")
    si.SetProperty(m.PID_PAGECOUNT, 405)
    si.SetProperty(m.PID_WORDCOUNT, 10)  # mídia compactada e instalação sem elevação
    si.Persist()
    view = db.OpenView("UPDATE `Property` SET `Value` = '1046' WHERE `Property` = 'ProductLanguage'")
    view.Execute(None)
    view.Close()
    m.add_data(db, "Property", [
        ("UpgradeCode", UPGRADE), ("DefaultUIFont", "Normal"), ("ARPNOMODIFY", "1"),
        ("SecureCustomProperties", "OLDPRODUCTS;NEWPRODUCTS")])
    m.add_data(db, "Upgrade", [
        (UPGRADE, None, version, None, 0, None, "OLDPRODUCTS"),
        (UPGRADE, version, None, None, 2, None, "NEWPRODUCTS")])
    m.add_data(db, "LaunchCondition", [
        ("Installed OR NOT NEWPRODUCTS", "Este computador possui uma versao mais recente."),
        ("NOT ALLUSERS", "Instale o jogo no seu perfil de usuario.")])
    m.add_data(db, "Directory", [
        ("TARGETDIR", None, "SourceDir"),
        ("ProgramMenuFolder", "TARGETDIR", "."),
        ("LocalAppDataFolder", "TARGETDIR", "."),
        ("GamesRoot", "LocalAppDataFolder", "Programs"),
        ("INSTALLDIR", "GamesRoot", "FARIAS~1|FariasLeague"),
        ("SKINSDIR", "INSTALLDIR", "skins")])
    m.add_data(db, "Feature", [("Game", None, APP, None, 1, 1, "INSTALLDIR", 0)])
    sequences(db)
    for i, (file_id, path) in enumerate(files.items(), 1):
        folder = "INSTALLDIR" if path.parent == GAME else "SKINSDIR"
        rel = path.relative_to(GAME).as_posix()
        marker = "Reg" + file_id
        # A chave HKCU permite ao Windows verificar o componente por usuário.
        m.add_data(db, "Component", [(file_id, guid(rel), folder, 256 | 4, None, marker)])
        m.add_data(db, "FeatureComponents", [("Game", file_id)])
        m.add_data(db, "Registry", [(marker, 1, r"Software\FariasLeague\Installer",
                                     path.name, version, file_id)])
        name = f"FL{i:06d}{path.suffix[:4]}|{path.name}"
        m.add_data(db, "File", [(file_id, file_id, name, path.stat().st_size, None, None, 512, i)])
    exe_id = next(iter(files))
    m.add_data(db, "Shortcut", [("StartMenu", "ProgramMenuFolder", "FARIAS~1|Farias League",
                                  exe_id, f"[#{exe_id}]", None, APP, None, None, None, 1, "INSTALLDIR")])
    for folder in ("SKINSDIR", "INSTALLDIR"):
        m.add_data(db, "RemoveFile", [("Clean" + folder, exe_id, None, folder, 2)])
    cab_path = package.parent / CAB
    m.FCICreate(str(cab_path), [(str(path), name) for name, path in files.items()])
    m.add_data(db, "Media", [(1, len(files), None, "#" + CAB, None, None)])
    m.add_stream(db, CAB, str(cab_path))
    db.Commit()


def verify(package, files):
    """Confere as tabelas e lê o gabinete embutido sem registrar o MSI."""
    db = m.OpenDatabase(str(package), m.MSIDBOPEN_READONLY)
    for table, total in [("File", len(files)), ("Component", len(files)),
                         ("Shortcut", 1), ("CustomAction", 0)]:
        view = db.OpenView(f"SELECT * FROM `{table}`")
        view.Execute(None)
        count = 0
        while view.Fetch():
            count += 1
        view.Close()
        check(count == total, table)
    # msilib não expõe MsiRecordReadStream. Leia a cópia de dentro do MSI.
    api = ctypes.WinDLL("msi")
    opened = []

    def handle(function, *args):
        value = ctypes.c_uint()
        check(function(*args, ctypes.byref(value)) == 0, function.__name__)
        opened.append(value)
        return value

    copy = package.parent / "check.cab"
    try:
        src = handle(api.MsiOpenDatabaseW, str(package), None)
        query = "SELECT `Data` FROM `_Streams` WHERE `Name` = 'Farias.cab'"
        view = handle(api.MsiDatabaseOpenViewW, src, query)
        check(api.MsiViewExecute(view, 0) == 0, "MsiViewExecute")
        record = handle(api.MsiViewFetch, view)
        buf = ctypes.create_string_buffer(65536)
        with copy.open("wb") as out:
            while True:
                n = ctypes.c_uint(len(buf))
                check(api.MsiRecordReadStream(record, 1, buf, ctypes.byref(n)) == 0, "CAB")
                if not n.value:
                    break
                out.write(buf.raw[:n.value])
    finally:
        for value in reversed(opened):
            api.MsiCloseHandle(value)
    dest = package.parent / "extract"
    dest.mkdir()
    expand = Path(os.environ["SystemRoot"]) / "System32" / "expand.exe"
    subprocess.run([expand, copy, "-F:*", dest], check=True, stdout=subprocess.DEVNULL)
    check({p.name for p in dest.iterdir()} == set(files), "Conteúdo inesperado")
    for name, original in files.items():
        check((dest / name).read_bytes() == original.read_bytes(), original.name)


if __name__ == "__main__":
    check(m.AMD64, "Use Python 3.12 x64")
    version, files = inputs()
    OUTPUT.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=OUTPUT) as work:
        package = Path(work) / f"FariasLeague-{version}-Windows-x64.msi"
        create(package, version, files)
        verify(package, files)
        target = OUTPUT / package.name
        package.replace(target)
        print(f"{target} ({target.stat().st_size} bytes, {len(files)} arquivos conferidos)")
