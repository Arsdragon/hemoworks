# Task: campaign_ui_fix — second pass on the Ark map and the Genome panel

You (or another agent) built `scripts/ui/campaign_map.gd`, `scripts/ui/genome_panel.gd` and
`locale/campaign_ui.json` in task docs/tasks/campaign_ui.md (read it). The lead reviewed screenshots.
Fix the problems below. Files you own: the same three files, plus `locale/menu.json` key
`MENU_CAMPAIGN_DESC` only. Do not edit anything else.

## Genome panel — bugs
1. **Overlapping nodes.** Several nodes share the same branch AND tier (see data/genome.json: the
   heart branch has `wide_vessels` + `reserves` on tier 1 and `mighty_pulse` + `legacy` on tier 2; the
   defense branch has `thick_tissue` + `fast_reflex` on tier 1 and `keen_sense` + `maturity` on tier 2;
   cells has `complement` + `spleen` on tier 1; blood has `recycling` + `lymph_flow` on tier 1 and
   `early_evolution` + `quick_fever` on tier 2). Right now they are drawn on top of each other, so
   only one is visible and their cost labels overlap ("ϐ ДНК"). Lay out every tier of a column as a
   row: spread k nodes evenly across the column width. Requirement lines must go from the exact
   parent node to the exact child node (diagonal lines are fine; draw them behind the nodes).
   All 19 nodes must be visible and clickable.
2. **Labels under nodes.** Under each node show its short name (`Loc.field(node, "name")`, 12–13 px,
   max 2 lines, centred, autowrap within the node's slot) and, below it, the cost ("4 ДНК") or a check
   mark if owned. Labels must not overlap the circle or each other. Shrink the node circle to ~54 px if
   needed. The column header stays on top.
3. Make the four columns feel distinct: a very faint vertical gradient band in the branch colour
   behind each column.

## Ark map — polish
4. Under each level node draw the level's short name (`Loc.field(level, "name")`, 12 px, centred,
   readable on the dark map, with a soft dark backdrop pill). Locked levels: dim text.
5. In the detail card, multipliers that make the level easier (hp or count < 1, `o2_out` > 1,
   `toxin_out` < 1, `pathogen_speed` < 1) must use the GOOD colour (green), harder ones the WARN/BAD colour.
6. Painted background. A painted illustration of the Ark (4:3, 1600x1200) is being rendered to
   `res://assets/branding/ark_map.png` (it may not exist yet when you start). If the file exists, draw it
   as the map background: fit it into the map area keeping its 4:3 aspect (cover the area, centred; crop
   the overflow with the area's rounded clip), and position every level node at
   `image_rect.position + Vector2(level.x, level.y) * image_rect.size`, where image_rect is the rect
   the picture is drawn into. So nodes sit exactly on the painted chambers. Draw your own vessel path
   and nodes on top, a bit thinner and more transparent than now so the painting shows through, and add
   a soft dark radial vignette at the edges. If the file does not exist, keep a procedural fallback, but
   make it nicer: faint branching vessel veins across the hull, a few soft glowing spots, slow drifting
   particles (respect `Game.settings["reduced_motion"]`).
   To test the image path before the real painting exists, temporarily generate a 1600x1200 placeholder
   PNG with Python/Pillow outside the project, copy it to that path, test, and DELETE it afterwards.
7. The locked paths are almost invisible (dark grey on dark): make them a dashed, softly visible line.

## Other
8. `locale/menu.json` → `MENU_CAMPAIGN_DESC`: describe the new campaign: "7 отсеков Ковчега, у каждого
   свои условия; за победы — ДНК для Генома" (ru + en, same tone as the other mode descriptions).

## Verify
- Smoke test from AGENTS.md: zero SCRIPT ERROR / Parse Error.
- Screenshots: `& "C:\Users\Пользователь\tools\godot\Godot_v4.7.2-stable_win64_console.exe" --path . --resolution 1600x900 --position 0,0 -- --menushot=C:/Temp/map.png --menupanel=campaign`
  and `--menupanel=genome`. LOOK at them: count that 19 genome nodes are visible with names and costs,
  nothing overlaps. Fix and re-shoot until clean.
- `python tools/qa.py --quick` passes.
Final answer: what you changed, the QA line, known issues.
