"""Contact sheet of all sprites (plain Python + Pillow).  python tools/blender/contact_sheet.py [out.png]"""
import os, sys
from PIL import Image
root = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'assets', 'sprites'))
out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), 'contact_sheet.png')
files = []
for sub in ('organs', 'enemies'):
    d = os.path.join(root, sub)
    if os.path.isdir(d):
        files += [os.path.join(d, f) for f in sorted(os.listdir(d)) if f.endswith('.png')]
sizes = [128, 64, 32]
W = 128 * len(files) // 2 + 20
cols = 7
rows = (len(files) + cols - 1) // cols
cell = 128 + 70
sheet = Image.new('RGBA', (cols * cell, rows * 200), (240, 222, 224, 255))
for i, f in enumerate(files):
    im = Image.open(f).convert('RGBA')
    x = (i % cols) * cell; y = (i // cols) * 200
    a = im.resize((128, 128), Image.LANCZOS); sheet.alpha_composite(a, (x + 2, y + 2))
    b = im.resize((64, 64), Image.LANCZOS); sheet.alpha_composite(b, (x + 2, y + 134))
    c = im.resize((32, 32), Image.LANCZOS); sheet.alpha_composite(c, (x + 72, y + 134))
sheet.save(out)
print(out)
