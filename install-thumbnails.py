"""Install the drawing type and a freedesktop thumbnailer for this user."""
import shlex
import shutil
import sys
from pathlib import Path

share = Path(__file__).resolve().parent / "share"
destination = Path(sys.argv[1])
mime = destination / "mime/packages/moko.xml"
mime.parent.mkdir(parents=True, exist_ok=True)
shutil.copyfile(share / "mime/packages/moko.xml", mime)

# Nautilus and Luciole sandbox thumbnailers. /usr is mounted there, but
# scripts in the home directory are hidden. Embed the source as one argument.
source = (share / "thumbnailers/moko.py").read_text(encoding="utf-8")
argument = shlex.quote(source).replace("\\", "\\\\").replace("\n", "\\n").replace("%", "%%")
entry = destination / "thumbnailers/moko.thumbnailer"
entry.parent.mkdir(parents=True, exist_ok=True)
entry.write_text(
    "[Thumbnailer Entry]\n"
    "TryExec=/usr/bin/python3\n"
    f"Exec=/usr/bin/python3 -I -c {argument} %i %o %s\n"
    "MimeType=application/x-moko;\n",
    encoding="utf-8",
)
