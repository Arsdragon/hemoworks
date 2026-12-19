# Task: balance3 — bot handles new content, rebalance for 3 difficulties

Files you own: `scripts/world/debug_bot.gd`, `data/organs.json` (VALUES only), `data/enemies.json`
(values), `data/waves.json`, `data/mutations.json` (values), `docs/balance_report.md`.
Read docs/balance_report.md (your previous work), docs/tasks/balance2.md, AGENTS.md, sim.gd
(note recent core changes: wounded heart keeps >= 75% output, starvation 5 hp/s, GLUCOSE_CAP 300,
repair role, homeostasis assist), enemy_manager.gd + wave_manager.gd (new: spore_sac — stationary
inland spawner, `"spawn": "inland"` groups on waves 8/11/14/17; spore_mother now spawns 2 mites / 5 s),
data/organs.json (new organ stem_cell, role "repair").

Runs are reproducible now: `& "<godot console>" --headless --path . --fixed-fps 20 -- --bot --seed=7 --difficulty=normal --frames=60000 --report`
(also `--difficulty=easy|hard`). Use seeds 7, 11, 23. Run 2 processes in parallel at most.

1. Bot: react to spore sacs — when a living enemy with def_id "spore_sac" exists, place an antibody
   gland (connected by a vessel to the nearest connected vessel cell) within 6 cells of it if none
   covers it; build 1 stem cell near the heart/main trunk after wave 6 and one near the defense line
   after wave 10; keep everything else.
2. Targets (normal): the bot reaches wave >= 15 on all three seeds and wins at least one.
   Easy: wins on 2 of 3. Hard: reaches wave >= 10 on all three. Idle bot (`--bot=idle`) dies before
   wave 6 on normal. Prefer small, readable value changes; don't make early waves harder.
3. Update docs/balance_report.md with a new section "Balance 3" (table: seed x difficulty → result).
Final answer: the result table and key changes.
