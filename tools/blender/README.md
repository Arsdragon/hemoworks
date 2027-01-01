# HEMOWORKS · Blender

[Living Atlas](living/README.md) includes the 28 editable Blender studies, the MCP client and server, the recipes for the animated glTF models and the new game art. The original sprites remain available from the game's **Classic sprites** setting.

## Classic sprite generator

Renders top-down orthographic 256x256 transparent PNGs (Blender 5.0, EEVEE, headless).

```
& "C:\Users\Пользователь\AppData\Local\Programs\Blender 3D\blender.exe" -b --factory-startup -P tools/blender/make_sprites.py -- all
& "...\blender.exe" -b --factory-startup -P tools/blender/make_sprites.py -- heart lung     # only some
```
Options: `--size 256`, `--out <dir>` (default `assets/sprites`, written to `organs/` and `enemies/`).
Names: heart lung gut liver membrane mast_cell antibody_gland lymph_node nerve_node spore_mite driller phage spore_mother.
Each model is one `m_<name>()` function in `make_sprites.py`; it returns the fill fraction of the frame (auto-framed).
Enemies face +X. A full render takes a few minutes.

Contact sheet (needs Pillow): `python tools/blender/contact_sheet.py [out.png]`

## Branding (assets/branding)
```
blender -b --factory-startup -P tools/blender/make_branding.py -- logo                      # logo.png
blender -b --factory-startup -P tools/blender/make_branding.py -- keyart --raw <tmpdir>     # raw key art renders
python tools/blender/branding_post.py keyart <tmpdir>                                       # bloom/grade -> keyart.png, keyart_wide.png
blender ... make_sprites.py -- heart --size 512 --out <tmpdir>; python tools/blender/branding_post.py icon <tmpdir>/organs/heart.png   # icon.png
```
