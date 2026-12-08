# The Empty Crown (《空冕》) Project Rules (AGENTS.md)

The Empty Crown (《空冕》) is a 2.5D medieval tactical & sandbox strategy game combining **Mount & Blade (Warband)** sandbox progression & branching troop trees with **simplified Total War** real-time formation battles.

## 1. Engine & Environment
- **Engine**: Godot 4.7.2 Standard (`GDScript`, no .NET/C#).
- **Local Godot CLI**: `E:\InfraSoftware\Godot\Godot_v4.7.2-stable_win64_console.exe`
- **Local Godot GUI**: `E:\InfraSoftware\Godot\Godot_v4.7.2-stable_win64.exe`
- Always use Godot 4.x GDScript syntax with **strict static typing** (`var speed: float = 4.5`, `func take_damage(amount: float) -> void:`).
- Avoid `class_name` collisions; keep filenames `snake_case.gd` and classes `PascalCase`.

## 2. Core Architecture: Strict Simulation / Presentation Separation
- `data/`: Pure JSON data tables (`factions.json`, `units.json`, `formations.json`). **Never hardcode unit stats, wages, or faction colors inside scripts.**
- `scripts/sim/`: Pure battle simulation (`BattleWorld`, `SquadSim`, `SoldierSim`, `ProjectileSim`, `TerrainHeightField`, `BattleAI`).
  - Must NOT depend on `Camera3D`, `Sprite3D`, `AudioStreamPlayer`, or `Control` nodes.
  - Must run cleanly under `godot --headless` for automated tests and balance simulations.
  - Entry/exit contract: `BattleSetup` (factions, squads, terrain seed) -> `BattleResult` (casualties, routed, prisoners, XP) so a future Warband-style World Map integrates cleanly.
- `scripts/view/`: 2.5D visual layer (3D sloped terrain mesh/shader, Billboard `Sprite3D` paper soldiers, procedural paper-puppet bounce/charge/hit-flash animations, RTS camera, drag-formation preview gizmos, HUD).
- `tests/`: Automated unit and headless battle simulation scripts runnable via CLI.

## 3. Factions & Troop Trees (Original Lore, Warband Archetypes)
Six original factions inspired by Mount & Blade 1 (Warband):
1. `aurelia` (**奥瑞恩王国 / Kingdom of Aurelia**): Balanced heavy knights, shield sergeants, crossbowmen. Colors: Crimson `#9E2A2B` & Antique Gold `#D4A338`.
2. `greystone` (**格雷石共和国 / Greystone Republic**): Anti-cavalry pikemen/sergeants & armor-piercing heavy crossbowmen. Colors: Forest Green `#2D5A3D` & Dark Iron `#4A525A`.
3. `valgard` (**瓦尔加盟邦 / Valgard Clans**): Elite heavy shield infantry & throwing-axe raiders, no cavalry. Colors: Frost Blue `#3B6E8C` & Silver `#C8D1D9`.
4. `frostmarch` (**霜原公国 / Frostmarch Principality**): High-ROF longbowmen & two-handed poleaxe infantry. Colors: Deep Plum `#5B3758` & Snow `#E6E8E6`.
5. `ashland` (**阿什兰汗国 / Ashland Khanate**): Nomadic horse archers & light lancers. Colors: Terracotta `#B55233` & Sand Gold `#D9B46A`.
6. `solari` (**日轮苏丹国 / Solari Sultanate**): Armored heavy shock cavalry & javelin skirmishers. Colors: Ochre `#C97A2B` & Ivory `#EDE4D3`.

## 4. Art & Audio Quality Gates (Non-Negotiable)
- Visual style: **Gritty hand-painted medieval illustration** (inspired by *Battle Brothers* & *The Banner Saga*): bold clean dark-ink outlines, weathered painterly shading, desaturated earthy medieval palette, 3/4 side view facing right.
- **NEVER** drop raw AI images directly into `assets/sprites/`.
- Raw outputs go to `art_raw/`, must be processed by `tools/process_sprites.py` (border flood-fill cutout, anti-halo fringe cleanup, bottom-center foot pivot, consistent height scaling), and must pass visual QA inspection before moving to `assets/sprites/`.
- When modifying art or adding units, follow the `art-pipeline` and `add-unit-type` skills in `.agents/skills/`.
- **Audio Loudness & Spectral Gate**: **NEVER** ship newly generated SFX or BGM straight from AI APIs without auditing loudness (LUFS / RMS / True Peak against sibling assets), checking for harsh narrowband/synthetic whistle artifacts (e.g., excessive 0.7–3 kHz tonal spikes), listening-checking via `read_file`, and calibrating conservative default gain (`base_db`). Always use `ELEVENLABS_API_KEY_2` (key 1 is depleted) and follow the `audio-pipeline` skill in `.agents/skills/`.

## 5. Verification Discipline
- After editing GDScript files, run the parallel headless test runner (`pwsh -File tools/run_tests.ps1 -Mode fast`; use `-Mode full -FuzzActions 100` before major releases).
- Before claiming a combat balance change works, run the headless battle verification script in `tests/`.

## 6. Collaboration, Git & Release Workflow
- **Context & Subagent Delegation**: Implement large or multi-module features via a dedicated subagent (`invoke_subagent`) to avoid crowding the main conversation context; handle small fixes and minor features directly in the main session.
- **Git Discipline**: Commit changes locally in clean, logical batches (including tracked `.gd.uid` files when adding scripts). **Never** run `git push` — the user pushes manually.
- **Major Version Auto-Packaging**: On every major/milestone version, automatically bump the main menu version footer (`scripts/view/main_menu_view.gd`), sync top-level `"version"` in `data/showcase.json`, update `export_presets.cfg`, create an annotated git tag (`vX.Y.Z`), and export `build/TheEmptyCrown_vX.Y.Z.exe` via Godot CLI. Do not re-package for isolated minor bug fixes unless requested.
