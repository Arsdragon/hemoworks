# HEMOWORKS — v0.3.1 (support, polish, Steam prep)

## New
- **Support window** (main menu and pause): write to the developer with an optional system report;
  replies arrive in the same window. Supporter DLC owners get a live chat with the developer.
  Server: `support/server` (Cloudflare Worker + D1), developer console: `support/desk`.
- The ship is now called **the Host** (Носитель) everywhere.
- Rare jokes from the symbiont in quiet moments, a few lighter lines in the codex.
- Monitor-style windows: chamfered screens set in a breathing membrane rim, instrument keys.

## Fixed
- Crash in the release build when pressing Esc in the Genome, the Host map or the Codex.
- Tutorial said vessels carry 8 and arteries 24; it is 12 and 32.
- Ward title cards were hard to read on light paintings; the result card showed "+0 DNA";
  notifications floated over the pause and result windows; the petri dish showed a wave timer;
  a long disease line pushed the wave panel over the abilities; the heart showed dead buttons.
- Mast cell sprite lost its stray floating beads; the vessel achievement icon stays in its ring.

## Steam prep
- Saves moved to `%APPDATA%/HEMOWORKS` (old saves are copied over once).
- Auto-pause when the window loses focus; Steam achievement hook (GodotSteam builds).
- New store screenshots, privacy policy draft and a Steam checklist in `docs/steam/`.

# HEMOWORKS — v0.3 (meta progression and diseases)

## New
- **Campaign of 7 wards, each a disease with its own rule:** Common Cold (mucus slows enemies),
  Bacteremia (germs appear in the blood), Poisoning (toxin surges), Smoker's Lungs (soot chokes lungs,
  coughing fits stun enemies but tear vessels), Diabetes (excess glucose corrodes vessels, guts surge),
  Atherosclerosis (plaque narrows vessels until rebuilt), Arrhythmia (the heart stumbles; final ward
  with the Spore Mother). The HUD shows what the disease does and when it strikes next.
- **DNA and the Genome:** every ward pays DNA (first clear, new stars, Legacy bonus); 19 genes in four
  branches — heart, defence, new cells, blood & metabolism. Profile saved in user://profile.json.
- **4 unlockable immune cells:** Macrophage (bites and heals itself), Complement (slows enemies and
  makes them vulnerable), Spleen (turns kills into biomass, filters blood), NK Cell (snipes the toughest).
- **Organ levels I–III** in battle (+30% work, +25% HP per level; level III needs Cell Maturity).
- **Blood flows through organs:** a fed organ supplies the vessels leaving its other sides.
- **Host map** with a painted Blender cross-section of the ship; reworked Genome tree UI.
- Organic vessel outlets (vessels flare into organs with capillaries), per-role organ animations,
  bigger build-bar icons, drag-to-draw membranes, infected organs burst when removed.
- 6 new achievements (18 total); symbiont log entry for every ward.

# HEMOWORKS — v0.2 (Steam-ready slice)

## Gameplay
- Living-host factory defense: vessels with capacity, pressure and rupture; arteries; valves.
- 11 organs: heart, lung, gut, liver, membrane, mast cell, antibody gland, lymph node, nerve node,
  stem cell (repairs organs and vessels), pump node (re-pressurises distant lines).
- Enemies: spore mite, driller (damages vessels, leaves mould), phage (dives into the bloodstream),
  spore sac (sprouts inland, breeds mites, spreads mould), boss Spore Mother.
- Blood infection: pathogens ride the flow, infected organs breed more; lymph nodes filter, valves quarantine.
- Tissue mould (creep), oxygen / glucose / toxins homeostasis, glucose surplus feeds infection.
- Active abilities: Fever (F) and Antibiotic (B). 12 trade-off mutations (genes per wave).
- Modes: hands-on tutorial (36 steps, ends with a fortified base), 20-wave campaign with story logs,
  endless "Chronic Fever" with a saved record, "Petri Dish" sandbox. Difficulty: easy / normal / hard.
- Three biomes picked by seed (Lung Reef, Mint Lagoon, Peach Dunes); every seed validated playable.

## Presentation
- Soft pastel bioluminescent look: one-shader map with travelling pulse, vessels plugging into organs,
  merged membrane walls, air-pocket bubbles; Blender-rendered sprites; organ grow-in, wound blush, hit flash.
- HUD "medical monitor", wave banners with boss warnings, end screen with stats and stars, F1 controls,
  Ctrl+Z undo, port and coverage previews, inspector with problem explanations, codex.
- Procedural soundtrack (ambient / tension / boss) and SFX; seamless loops.
- 12 achievements, region + seed in the pause menu, RU / EN.

## Tech
- Fixed 10 Hz simulation, atomic saves with validation, autosave per wave.
- Performance: 150 enemies at ~50 FPS on integrated graphics after profiling passes.
- QA: `python tools/qa.py` (modes x difficulties, save/load, locale, 100 map seeds, tutorial bot,
  campaign bot). Balance verified by an autoplay bot on 3 seeds x 3 difficulties.
- Steam assets: capsules, library hero/logo, 6 screenshots, RU/EN trailers (build/trailer/), store texts.
