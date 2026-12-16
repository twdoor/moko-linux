"""Read the flattened preview without unpacking any layer data."""
import io
import sys
import zipfile
from pathlib import Path

source, output, size = sys.argv[1:]
with zipfile.ZipFile(source) as drawing:
    preview = drawing.getinfo("preview.png")
    if preview.file_size > 16 * 1024 * 1024:
        sys.exit(1)
    data = drawing.read(preview)

if not data.startswith(b"\x89PNG\r\n\x1a\n"):
    sys.exit(1)
width = int.from_bytes(data[16:20], "big")
height = int.from_bytes(data[20:24], "big")
if not (0 < width <= 4096 and 0 < height <= 4096):
    sys.exit(1)

try:
    from PIL import Image
except ImportError:
    # The file manager can scale the original embedded PNG.
    Path(output).write_bytes(data)
else:
    with Image.open(io.BytesIO(data), formats=["PNG"]) as image:
        image.thumbnail((int(size), int(size)))
        image.save(output, "PNG")
