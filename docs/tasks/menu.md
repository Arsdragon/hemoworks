# Task: menu — main menu, settings, credits

Files you own: `scripts/ui/main_menu.gd` (+ optional `scripts/ui/menu_*.gd`),
`scripts/ui/settings_panel.gd`, `shaders/menu_bg.gdshader`, `locale/menu.json`.
Read AGENTS.md, game.gd, ui_theme.gd, loc.gd. `scenes/main.tscn` is a full-rect Control with
`main_menu.gd` — build everything in code in `_ready()`; set `theme = UITheme.get_theme()`.

FIRST LINES of `_ready()` must keep the smoke-test behaviour:
`if OS.get_cmdline_user_args().size() > 0: Game.start_game.call_deferred("campaign"); return`

- Animated background: full-rect ColorRect with `shaders/menu_bg.gdshader` — dark plum space with
  slowly drifting pastel glowing cells/bubbles and a softly pulsing pink heart glow (≈70 bpm) on
  the right side. Subtle, not busy.
- Title "HEMOWORKS" (font size ~84, `UITheme.font(800)`, soft glow via a shadow/outline), subtitle
  from Loc: "Живой ковчег. Твоя кровь — их шоссе." / "A living ark. Your blood is their highway."
- Buttons (left column, rounded; `Audio.play_sfx("hover")` on mouse_entered, "click" on press):
  Continue (only if `user://autosave.json` exists; read "mode" from that JSON;
  `Game.start_game(mode, 0, "user://autosave.json")`), New game → panel with three modes:
  Campaign (20 waves), Endless ("Хроническая лихорадка" / "Chronic fever"), Sandbox
  ("Чашка Петри" / "Petri dish"), each with a one-line description, plus an optional seed field →
  `Game.start_game(mode, seed)`; Settings; Credits; Quit.
- `scripts/ui/settings_panel.gd` (class_name SettingsPanel, extends PanelContainer, reusable):
  language (Русский / English), master / music / sfx / ui volume sliders, fullscreen, high contrast,
  reduced motion, edge scrolling, homeostasis assist — via `Game.set_setting(key, value)`;
  a Close button emitting signal `closed`.
- Credits panel: Loc text (design & code: the author with AI assistants; engine Godot (MIT);
  audio procedurally generated; fonts: system).
- Rebuild texts on `Loc.language_changed`. Keyboard focus navigation works (grab_focus first button).
- `Audio.play_music("music_ambient")` in `_ready()`.
- Small version label bottom-right "v0.1 prototype".

Done when: the smoke test passes with no errors (it must still auto-start the game).
