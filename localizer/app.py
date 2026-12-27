"""Windows entry point for installing, launching and maintaining the locale."""

import argparse
import ctypes
import os
import re
import subprocess
import sys
import traceback
from pathlib import Path

from engine import build_overlay, file_digest, read_json, synchronize, write_json

BUNDLE = Path(__file__).resolve().parent
PROGRAM = Path(sys.executable).parent if getattr(sys, "frozen", False) else BUNDLE
STATE = PROGRAM / "generated"
STATUS = STATE / "installation.json"
MEMORY = STATE / "memory.json"
GAME_JAR = Path("app/lib/Live2D_Cubism.jar")
JAVA = Path("app/jre/bin/javaw.exe")
REFERENCE_AGENT = (
    BUNDLE if getattr(sys, "frozen", False) else BUNDLE.parent / "build"
) / "reference-agent.jar"


def inspect_editor(root, supported_only=True):
    root = root.resolve(strict=True)
    if os.name != "nt" or ";" in str(root):
        raise ValueError("Нужна папка Cubism для Windows. Точка с запятой в пути не поддерживается.")
    script = (root / "CubismEditor5.bat").read_text(encoding="ascii")
    version = re.search(r"^rem Live2D Cubism ver ([0-9.]+)\s*$", script, re.MULTILINE)
    classpath = re.search(r"^set CLASS_PATH=(.+)$", script, re.MULTILINE)
    natives = re.search(r"^set NATIVE_PATH=(.+)$", script, re.MULTILINE)
    if not all((version, classpath, natives)) or not (root / GAME_JAR).is_file():
        raise ValueError("Выберите папку установленного Live2D Cubism Editor.")
    allowed = read_json(BUNDLE / "compatibility.json", {})["verified_versions"]
    if supported_only and version[1] not in allowed:
        raise ValueError(f"Версия Cubism {version[1]} пока не проверена. Поддерживаются {', '.join(allowed)}.")
    if not (root / JAVA).is_file():
        raise ValueError("В папке Cubism отсутствует javaw.exe.")

    def expand_list(value, jars=False):
        paths = []
        for relative in value.split(";"):
            child = (root / relative).resolve()
            if not child.is_relative_to(root) or (jars and child.suffix.lower() != ".jar"):
                raise ValueError("Формат штатного списка библиотек Cubism не поддерживается.")
            paths.append(str(child))
        return paths

    return root, version[1], expand_list(classpath[1], jars=True), expand_list(natives[1])


def install(editor):
    root, version, _, _ = inspect_editor(editor)
    jar = root / GAME_JAR
    fingerprint = file_digest(jar)
    memory, _ = synchronize(jar, MEMORY, model=PROGRAM / "model")
    if fingerprint != file_digest(jar):
        raise ValueError("Cubism обновился во время установки. Запустите установщик повторно.")
    overlay = STATE / f"locale-{version}-{fingerprint[:12]}-{file_digest(MEMORY)[:12]}.jar"
    if not overlay.exists():
        build_overlay(jar, memory, overlay)
    write_json(STATUS, {"editor": str(root), "jar": fingerprint, "overlay": overlay.name})


def launch(document, english=False):
    state = read_json(STATUS, {})
    if not state:
        raise ValueError("Сначала установите русификатор.")
    root, _, classpath, natives = inspect_editor(Path(state["editor"]))
    reference = []
    if not english:
        original = root / GAME_JAR
        if state["jar"] != file_digest(original):
            raise ValueError("Файлы Cubism изменились. Переустановите подходящую версию русификатора.")
        overlay = STATE / Path(state["overlay"]).name
        if not overlay.is_file() or not REFERENCE_AGENT.is_file():
            raise ValueError("Файлы русификатора отсутствуют. Запустите установщик повторно.")
        classpath.insert(0, str(overlay))
        reference = [
            f"-javaagent:{REFERENCE_AGENT}", f"-Dcubismru.original={original}",
            f"-Dcubismru.overlay={overlay}",
        ]
    command = [
        str(root / JAVA), *reference, "-classpath", ";".join(classpath),
        "-Djava.library.path=" + ";".join(natives), "-Djogamp.gluegen.UseTempJarCache=false",
        "-Dsun.java2d.d3d=false", "-Duser.language=en", "-XX:MaxRAMPercentage=100",
        "-Djava.locale.providers=COMPAT,SPI", "com.live2d.cubism.CECubismEditorApp",
    ]
    if document:
        command.append(str(document.resolve(strict=True)))
    environment = os.environ.copy()
    environment["PATH"] = os.pathsep.join([str(root / "app/dll64"), environment.get("PATH", "")])
    subprocess.Popen(command, cwd=root, env=environment)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="action")
    installer = commands.add_parser("install")
    installer.add_argument("editor", type=Path)
    launcher = commands.add_parser("launch")
    launcher.add_argument("document", nargs="?", type=Path)
    launcher.add_argument("--english", action="store_true")
    sync = commands.add_parser("sync")
    sync.add_argument("--editor", required=True, type=Path)
    sync.add_argument("--memory", required=True, type=Path)
    sync.add_argument("--pending", required=True, type=Path)
    sync.add_argument("--model", type=Path)
    sync.add_argument("--apply", type=Path)
    sync.add_argument("--seed-overlay", type=Path)
    sync.add_argument("--output", type=Path)
    args = parser.parse_args()
    action = args.action or "launch"
    if action == "install":
        install(args.editor)
    elif action == "launch":
        launch(getattr(args, "document", None), getattr(args, "english", False))
    else:
        root, version, _, _ = inspect_editor(args.editor, supported_only=False)
        if args.seed_overlay and version != "5.3.05":
            raise ValueError("Архив первоначального перевода можно импортировать только для Cubism 5.3.05.")
        jar = root / GAME_JAR
        memory, summary = synchronize(
            jar, args.memory, args.pending, args.model, args.seed_overlay, args.apply,
        )
        if args.output:
            build_overlay(jar, memory, args.output)
        if sys.stdout:
            print(dict(summary))


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        if sys.stderr:
            traceback.print_exc()
        else:
            STATE.mkdir(parents=True, exist_ok=True)
            (STATE / "error.log").write_text(traceback.format_exc(), encoding="utf-8")
            if len(sys.argv) < 2 or sys.argv[1] != "install":
                ctypes.windll.user32.MessageBoxW(None, str(error), "Live2D Cubism — Русский", 0x10)
        sys.exit(1)
