"""Builds all Steam store/library images from assets/branding/{keyart,keyart_wide,logo,icon}.png.
Run: python tools/make_capsules.py  -> assets/branding/steam/*.png (+ graded keyart, boot splash, icons)"""
import os
from PIL import Image, ImageEnhance, ImageFilter, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
B = os.path.join(ROOT, "assets", "branding")
OUT = os.path.join(B, "steam")
os.makedirs(OUT, exist_ok=True)
PLUM = (27, 21, 48)

def grade(im):
    """Lift the haze: deeper blacks, a bit more contrast/saturation, soft vignette."""
    im = im.convert("RGB")
    im = Image.eval(im, lambda v: max(0, min(255, int((v - 14) * 1.07))))
    im = ImageEnhance.Contrast(im).enhance(1.16)
    im = ImageEnhance.Color(im).enhance(1.14)
    w, h = im.size
    vig = Image.new("L", (w, h), 0)
    d = ImageDraw.Draw(vig)
    d.ellipse([-w * 0.15, -h * 0.25, w * 1.15, h * 1.25], fill=255)
    vig = vig.filter(ImageFilter.GaussianBlur(min(w, h) * 0.12))
    dark = Image.new("RGB", (w, h), PLUM)
    return Image.composite(im, Image.blend(im, dark, 0.55), vig)

def cover(im, size, focus=(0.5, 0.5)):
    """Resize + crop to fill `size`, keeping `focus` (relative point) inside the frame."""
    tw, th = size
    s = max(tw / im.width, th / im.height)
    r = im.resize((int(im.width * s + 0.5), int(im.height * s + 0.5)), Image.LANCZOS)
    x = int(min(max(r.width * focus[0] - tw / 2, 0), r.width - tw))
    y = int(min(max(r.height * focus[1] - th / 2, 0), r.height - th))
    return r.crop((x, y, x + tw, y + th))

def paste_logo(base, logo, width_frac, pos_frac, shadow=True):
    lw = int(base.width * width_frac)
    lg = logo.resize((lw, int(logo.height * lw / logo.width)), Image.LANCZOS)
    x = int(base.width * pos_frac[0] - lg.width / 2)
    y = int(base.height * pos_frac[1] - lg.height / 2)
    if shadow:
        sh = Image.new("RGBA", lg.size, (12, 6, 24, 0))
        sh.putalpha(lg.getchannel("A").point(lambda a: int(a * 0.55)))
        sh = sh.filter(ImageFilter.GaussianBlur(max(4, lw // 60)))
        base.paste(sh, (x + lw // 120, y + lw // 80), sh)
    base.paste(lg, (x, y), lg)
    return base

key = grade(Image.open(os.path.join(B, "keyart.png")))
key.save(os.path.join(B, "keyart_graded.png"))
wide = grade(Image.open(os.path.join(B, "keyart_wide.png")))
logo = Image.open(os.path.join(B, "logo.png")).convert("RGBA")
icon = Image.open(os.path.join(B, "icon.png")).convert("RGBA")

def capsule(name, size, focus, logo_w, logo_pos, src=None):
    im = cover(src or key, size, focus).convert("RGBA")
    if logo_w:
        paste_logo(im, logo, logo_w, logo_pos)
    im.convert("RGB").save(os.path.join(OUT, name + ".png"))

capsule("header_capsule", (920, 430), (0.52, 0.5), 0.6, (0.36, 0.2))
capsule("small_capsule", (462, 174), (0.5, 0.5), 0.86, (0.5, 0.5))
capsule("main_capsule", (1232, 706), (0.45, 0.5), 0.56, (0.33, 0.17))
capsule("vertical_capsule", (748, 896), (0.47, 0.5), 0.9, (0.5, 0.11))
capsule("library_capsule", (600, 900), (0.47, 0.5), 0.9, (0.5, 0.1))
wide.convert("RGB").resize((3840, 1240), Image.LANCZOS).save(os.path.join(OUT, "library_hero.png"))
lib_logo = Image.new("RGBA", (1280, 720), (0, 0, 0, 0))
paste_logo(lib_logo, logo, 0.92, (0.5, 0.5), shadow=False)
lib_logo.save(os.path.join(OUT, "library_logo.png"))
bg = cover(key, (1438, 810)).filter(ImageFilter.GaussianBlur(18))
Image.blend(bg, Image.new("RGB", bg.size, PLUM), 0.55).save(os.path.join(OUT, "page_background.png"))
# in-game: boot splash, window icon, menu hero
splash = cover(key, (1920, 1080)).convert("RGBA")
splash = Image.blend(splash, Image.new("RGBA", splash.size, PLUM + (255,)), 0.35)
paste_logo(splash, logo, 0.5, (0.5, 0.5))
splash.convert("RGB").save(os.path.join(B, "boot_splash.png"))
icon.resize((256, 256), Image.LANCZOS).save(os.path.join(ROOT, "icon.png"))
icon.save(os.path.join(OUT, "icon_512.png"))
icon.resize((256, 256), Image.LANCZOS).save(os.path.join(B, "icon.ico"), sizes=[(16, 16), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
print("capsules written to", OUT)
