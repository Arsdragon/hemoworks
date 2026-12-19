"""Artist review sheet for organ sprites (system Python + Pillow).

  python tools/blender/review_sheet.py NEW_DIR OUT.png [--old git|DIR|none] [--names a,b,c]

For every organ: the new sprite at 110 px (in-game size) on the tissue pink and on the dark UI colour, at
48 px (build bar) on both, and the old sprite (git HEAD, or the working tree file when HEAD has none) the
same way underneath, so old and new can be compared side by side.
"""
import io, os, subprocess, sys
from PIL import Image, ImageDraw

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
ORDER = ['heart', 'pump', 'lung', 'gut', 'liver', 'membrane', 'mast_cell', 'antibody_gland', 'lymph_node',
         'nerve_node', 'stem_cell', 'macrophage', 'complement', 'spleen', 'nk_cell']
PINK = (242, 212, 220, 255)
DARK = (10, 20, 24, 255)


def old_sprite(name, mode):
    if mode == 'none':
        return None
    if mode != 'git':
        p = os.path.join(mode, name + '.png')
        return Image.open(p).convert('RGBA') if os.path.exists(p) else None
    try:
        data = subprocess.run(['git', 'show', 'HEAD:assets/sprites/organs/%s.png' % name], cwd=ROOT,
                              capture_output=True, check=True).stdout
        return Image.open(io.BytesIO(data)).convert('RGBA')
    except Exception:
        p = os.path.join(ROOT, 'assets', 'sprites', 'organs', name + '.png')
        return Image.open(p).convert('RGBA') if os.path.exists(p) else None


def tile(im, size, bg):
    t = Image.new('RGBA', (size + 4, size + 4), bg)
    if im is not None:
        t.alpha_composite(im.resize((size, size), Image.LANCZOS), (2, 2))
    return t


def main():
    a = sys.argv[1:]
    new_dir, out = a[0], a[1]
    mode = a[a.index('--old') + 1] if '--old' in a else 'git'
    names = a[a.index('--names') + 1].split(',') if '--names' in a else ORDER
    names = [n for n in names if os.path.exists(os.path.join(new_dir, n + '.png'))]
    cw, ch = 236, 300 if mode != 'none' else 190
    cols = 5
    rows = (len(names) + cols - 1) // cols
    sheet = Image.new('RGBA', (cols * cw, rows * ch), (60, 52, 64, 255))
    d = ImageDraw.Draw(sheet)
    for i, n in enumerate(names):
        x, y = (i % cols) * cw, (i // cols) * ch
        new = Image.open(os.path.join(new_dir, n + '.png')).convert('RGBA')
        d.text((x + 4, y + 2), n, fill=(255, 255, 255, 255))
        sheet.alpha_composite(tile(new, 110, PINK), (x + 2, y + 16))
        sheet.alpha_composite(tile(new, 110, DARK), (x + 118, y + 16))
        for k, (img, bg) in enumerate(((new, PINK), (new, DARK))):
            sheet.alpha_composite(tile(img, 48, bg), (x + 2 + k * 54, y + 134))
        sheet.alpha_composite(tile(new, 44, PINK), (x + 118, y + 136))
        sheet.alpha_composite(tile(new, 64, DARK), (x + 166, y + 120))
        if mode != 'none':
            old = old_sprite(n, mode)
            d.text((x + 4, y + 188), 'old', fill=(200, 200, 200, 255))
            sheet.alpha_composite(tile(old, 96, PINK), (x + 30, y + 190))
            sheet.alpha_composite(tile(old, 48, DARK), (x + 132, y + 190))
            sheet.alpha_composite(tile(old, 48, PINK), (x + 132, y + 242))
    sheet.save(out)
    print(out)


if __name__ == '__main__':
    main()
