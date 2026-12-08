import hashlib
import re
import unicodedata
from io import BytesIO
from pathlib import Path

from fastapi import HTTPException
from PIL import Image, UnidentifiedImageError

MAX_IMAGE = 20 * 1024 * 1024
FORMATS = {"PNG": ".png", "JPEG": ".jpg", "WEBP": ".webp", "GIF": ".gif"}
ASSET = re.compile(r"[a-f0-9]{64}\.(?:png|jpe?g|webp|gif)\Z")


def filename(name):
    # macOS ships NFD filenames; canonicalize to NFC so synced notes resolve identically on the web.
    name = unicodedata.normalize("NFC", name)
    if (not name.endswith(".md") or name.startswith(".") or not name[:-3].strip()
            or any(c in "/\\" or ord(c) < 32 or ord(c) == 127 for c in name)
            or len(name.encode()) > 255):
        raise HTTPException(422, "invalid Markdown filename")
    return name


def folded(name):
    return "".join(c for c in unicodedata.normalize("NFD", name.casefold()) if not unicodedata.combining(c))


def summary(content):
    tags, visible = set(), []
    done = total = images = 0
    fence = None
    for line in content.splitlines():
        stripped = line.strip()
        marker = re.match(r"^(`{3,}|~{3,})", stripped)
        if marker:
            run = marker[1]
            if fence is None:
                fence = run
            elif run[0] == fence[0] and len(run) >= len(fence):
                fence = None
            continue
        if fence or not stripped:
            continue
        task = re.match(r"^\s*[-+*]\s+\[([ xX])\]\s+", line)
        if task:
            total += 1
            done += task[1].lower() == "x"
        images += len(re.findall(r"!\[[^]]*\]\([^)]+\)", line))
        tags.update(re.findall(r"(?<![\w#])#([\w-]+)", line))
        plain = re.sub(r"!\[[^]]*\]\([^)]+\)", "", stripped)
        plain = re.sub(r"^(?:#{1,6}\s+|>\s*|[-*+]\s+(?:\[[ xX]\]\s*)?)", "", plain)
        plain = re.sub(r"\[([^]]+)\]\([^)]+\)", r"\1", plain).strip("`*_~ ")
        if plain and not re.fullmatch(r"[-=_* ]+", plain):
            visible.append(plain)
    return " ".join(visible)[:200], sorted(tags), done, total, images


def image_name(original, data):
    if not original or "/" in original or "\\" in original or original.startswith("."):
        raise HTTPException(422, "invalid image filename")
    ext = Path(original).suffix.lower()
    if ext not in {".png", ".jpg", ".jpeg", ".gif", ".webp"}:
        raise HTTPException(415, "unsupported image type")
    if len(data) > MAX_IMAGE:
        raise HTTPException(413, "image exceeds 20 MB")
    try:
        with Image.open(BytesIO(data)) as image:
            suffix = FORMATS.get(image.format)
            image.verify()
    except (OSError, ValueError, SyntaxError, Image.DecompressionBombError, UnidentifiedImageError) as exc:
        raise HTTPException(415, "invalid image") from exc
    if suffix != (".jpg" if ext == ".jpeg" else ext):
        raise HTTPException(415, "image format and filename differ")
    digest = hashlib.sha256(data).hexdigest()
    return digest + suffix, digest
