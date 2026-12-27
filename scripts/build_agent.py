"""Compile and package the read-only Swing reference agent."""

import subprocess
import tempfile
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile

root = Path(__file__).resolve().parents[1]
output = root / "build" / "reference-agent.jar"
output.parent.mkdir(exist_ok=True)

with tempfile.TemporaryDirectory() as directory:
    classes = Path(directory)
    subprocess.run(
        ["javac", "--release", "17", "-encoding", "UTF-8", "-d", str(classes),
         str(root / "agent" / "ReferenceAgent.java")],
        check=True,
    )
    with ZipFile(output, "w", ZIP_DEFLATED) as archive:
        archive.writestr(
            "META-INF/MANIFEST.MF",
            "Manifest-Version: 1.0\r\nPremain-Class: cubismru.ReferenceAgent\r\n\r\n",
        )
        for path in sorted(classes.rglob("*.class")):
            archive.write(path, path.relative_to(classes).as_posix())
