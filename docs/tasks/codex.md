# Task: codex — in-game encyclopedia

Files you own: `scripts/ui/codex_panel.gd` (new, class_name CodexPanel, extends PanelContainer,
signal `closed`), `locale/codex.json` (new), and in `scripts/ui/main_menu.gd` ONLY: an
"Энциклопедия / Codex" button above "Достижения" opening the panel like the achievements panel does
(also add a `--menupanel=codex` case to `_debug_shot`).
Read AGENTS.md, ui_theme.gd, achievements_panel.gd (reuse its look), data/organs.json, data/enemies.json,
data/mutations.json, data/abilities.json, defs.gd, loc.gd.

Layout: a large centered panel (≈1100x720 at 1600x900, scales with the window) with 4 tabs on top
(Органы / Враги / Мутации / Механики), a scrollable list of entries on the left (icon + name) and a
detail view on the right.
- Organs (`Defs.organ_order` + heart + vessels/artery/valve from `Defs.vessels`): sprite
  `res://assets/sprites/organs/<id or def.sprite>.png` (vessel types: draw a pink tube glyph), name,
  description, then a stats table built from the def: cost, size, HP, blood demand (flow), O2 use/out,
  glucose use/out, biomass out, toxins out/filter, range/damage/cooldown, radius/boost, repair radius…
  only the keys present, with friendly localized labels (CX_STAT_*), hotkey.
- Enemies (`Defs.enemies`): sprite `res://assets/sprites/enemies/<id>.png`, name, description, HP, speed,
  damage, special behaviour line (phage: dives into vessels; driller: damages vessels and leaves mould;
  sac: stationary inland spawner; spore_mother: boss that births mites).
- Mutations: grouped by branch (from data/mutations.json "branches"), each with tier, cost, effects
  (green bonus / red cost, same wording as the evolution panel if you can reuse it).
- Mechanics: 9 short illustrated articles written by you in locale/codex.json (ru + en, 3-5 sentences
  each, friendly): Сосуды и давление; Перегрузка и артерии; Кислород; Глюкоза и биомасса; Токсины;
  Заражение крови (фаги, лимфоузлы, клапаны); Плесень ткани; Способности (лихорадка, антибиотик);
  Мутации и гены. Each article gets a simple glyph drawn in code.
Keyboard: Esc closes; Tab/arrow navigation works. Rebuild on `Loc.language_changed`.
Verify: smoke test + `python tools/qa.py --quick` all passed. Final answer: summary + QA line.
