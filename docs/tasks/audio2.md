# Task: audio2 — boss theme and extra sounds

Files you own: `tools/gen_audio.py`, `assets/audio/*`, `scripts/core/audio.gd`, `CREDITS.md`.
Read AGENTS.md, audio.gd, gen_audio.py, tools/fix_loops.py (run it after generating music!),
enemy_manager.gd (enemies list; boss def_id "spore_mother").

1. gen_audio.py — ADD (do not change existing sounds; keep the fixed seed so old files stay identical):
   - `music_boss.wav`: 64 s mono 22.05 kHz loop, same key as the others, urgent but not harsh:
     a deeper, faster heartbeat pulse (~110 bpm), low swelling drones, a dissonant-then-resolving
     bell motif. Then run `python tools/fix_loops.py` after adding "music_boss.wav" to its list
     (you may edit tools/fix_loops.py for that one line).
   - sfx: `boss_roar` (low crystalline groan, 1.6 s), `achievement` (sparkly major chime, 1.2 s),
     `panel_open` (soft airy whoosh up, 0.2 s), `panel_close` (whoosh down, 0.2 s),
     `wall_hit` (soft muffled thud, 0.15 s).
   Keep peak about -3 dBFS, no clipping, short fades.
2. audio.gd:
   - Music priority every 2 s: if any living enemy with `def_id == "spore_mother"` → music_boss;
     elif enemies alive → music_tension; else music_ambient. Crossfade as now.
   - When a spore_mother first appears (new boss in the list) play "boss_roar" once.
   - Expose the new names to `play_sfx` (they are just files, so this should already work).
3. CREDITS.md: mention the new tracks are also procedural.
Verify: run gen_audio.py + fix_loops.py, smoke test, `python tools/qa.py --quick` all passed.
Final answer: summary + QA line.
