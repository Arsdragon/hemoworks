# CREDITS

## Creator

- Design & code — **Arsdrako**

## Visual remake

- Original game and Blender artwork by Arsdrako.
- Living Atlas models, animation, materials, field renders, Godot integration and viewer developed with OpenAI Codex. The local MCP tools run Blender 4.3.2 and Cycles. The collection builds on the game's 21 original designs and adds the vessel, artery, valve and four elite mite variants.
- The model viewer uses Onest © 2021 The Onest Project Authors and Orbitron © 2018 The Orbitron Project Authors, under the SIL Open Font License 1.1. Both licences are included with the viewer.
- New illustrations, cutouts and medals generated for HEMOWORKS using OpenAI ImageGen.
- The 11 ward backgrounds, nacre surface and coral sprite sheet in `assets/depth` were generated for this game with OpenAI ImageGen. The game places the corals from each map and shades the surface in real time.
- The game draws its menus, overlays, vital signs and animation in Godot. Illustrations in the
  atlas are visual references. The simulation and the game's data files define play.
- Onest © 2021 The Onest Project Authors, under the SIL Open Font License 1.1.
  See [the font license](assets/fonts/Onest-OFL.txt).

## Sound effects

- New effects for the heart, building, combat and microscope, the current inside the Host and the Living Atlas film were created for HEMOWORKS with OpenAI Sound. Six original stereo recordings were cut, layered, filtered and mixed using `tools/sound/mix.py`. The shipped files are listed in [the sound manifest](tools/sound/game.sha256).
- The remaining procedural effects, including the achievement chime and menu transitions, are original work generated with `tools/gen_audio.py` (CC0).

## Engine

- [Godot Engine](https://godotengine.org/) — MIT License


## Music (licensed, CC0)
All four tracks are CC0 1.0 (public domain) — free for commercial use, no attribution required.
We credit the authors anyway with thanks:
- **"Cosmic Navigation"** by Synth-thetic — https://opengameart.org/content/cosmic-navigation (in-game calm theme)
- **"Pulse"**, **"Urgent"**, **"Title"** from **"Dark Sci-Fi Audio Pack"** by SRG774 —
  https://opengameart.org/content/dark-sci-fi-audio-pack (wave, boss and menu themes)
Imported with `tools/import_music.py` (resampled, seamless-loop crossfade, OGG Vorbis).
The procedural tracks from `tools/gen_audio.py` remain as fallbacks.
