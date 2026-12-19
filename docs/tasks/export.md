# Task: export — Windows build pipeline

Files you own: `export_presets.cfg`, `tools/build.ps1`, `README.md`.
Read AGENTS.md. Godot 4.7.2 export templates are installed in
`%APPDATA%\Godot\export_templates\4.7.2.stable`.

1. Create `export_presets.cfg` (Godot 4 format, `[preset.0]` + `[preset.0.options]`) with one preset
   named "Windows Desktop": platform "Windows Desktop", runnable=true, export_path
   "build/windows/HEMOWORKS.exe", embed PCK into the exe (binary_format/embed_pck=true),
   x86_64, texture_format S3TC/BPTC on, application/product_name "HEMOWORKS",
   application/file_description "HEMOWORKS", application/company_name "Indie",
   application/product_version and file_version "0.1.0.0", no code signing, include filter for
   `*.json` resources (data/ and locale/ JSON files are loaded with FileAccess at runtime, so they MUST
   be included: set `include_filter="data/*.json,locale/*.json"`), exclude `tools/*, docs/*, logs/*, build/*`.
   Check the exact key names against Godot 4.7 by exporting once and reading any errors; if
   `rcedit`/icon warnings appear, they are fine.
2. `tools/build.ps1`: PowerShell script that (a) runs `--headless --path . --import`, (b) exports with
   `& "C:\Users\Пользователь\tools\godot\Godot_v4.7.2-stable_win64_console.exe" --headless --path . --export-release "Windows Desktop" build/windows/HEMOWORKS.exe`,
   (c) creates the folder first, (d) prints the resulting file size, exits non-zero on failure.
3. Run the script. Then run the exported exe with smoke args to verify the build actually works
   and finds the JSON data: `build/windows/HEMOWORKS.exe --headless -- --demo --sim=10 --frames=20 --report`
   must print a REPORT line with organs > 1. Fix the preset until it does.
4. `README.md` (Russian first, then a short English section): what the game is (1 paragraph), how to run
   from the editor, how to build (`powershell -ExecutionPolicy Bypass -File tools/build.ps1`), controls
   cheat-sheet (WASD/arrows pan, wheel zoom, middle drag, 1-8 organs, V vessel, R artery, C valve,
   X remove, Q pipette, Space pause, E evolution, Esc menu/deselect), project structure summary
   (from AGENTS.md), how to regenerate audio (`tools/gen_audio.py`) and sprites
   (`tools/blender/make_sprites.py`).
Do not edit any other files. Final answer: whether the exported exe ran and printed the REPORT line.
