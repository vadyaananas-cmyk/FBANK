import io
from PIL import Image, ImageOps

Image.MAX_IMAGE_PIXELS = 40_000_000  # защита от «бомб» (огромных картинок)
MAX_RAW_BYTES = 4 * 1024 * 1024
AVATAR_SIZE = 256


class AvatarError(ValueError):
    pass


def process_avatar(raw: bytes) -> bytes:
    """Любую картинку -> квадрат 256x256 WebP. Всё лишнее (метаданные, GPS) отбрасывается."""
    if not raw or len(raw) > MAX_RAW_BYTES:
        raise AvatarError("Image is empty or too large (max 4 MB)")
    try:
        im = Image.open(io.BytesIO(raw))
        fmt = im.format
        im.load()
    except Exception:
        raise AvatarError("Unsupported or damaged image")
    if fmt not in ("PNG", "JPEG", "WEBP", "GIF"):
        raise AvatarError("Use PNG, JPEG or WebP")
    im = ImageOps.exif_transpose(im).convert("RGBA")
    w, h = im.size
    side = min(w, h)
    left, top = (w - side) // 2, (h - side) // 2
    im = im.crop((left, top, left + side, top + side)).resize((AVATAR_SIZE, AVATAR_SIZE), Image.LANCZOS)
    out = io.BytesIO()
    im.save(out, "WEBP", quality=86, method=4)
    return out.getvalue()
