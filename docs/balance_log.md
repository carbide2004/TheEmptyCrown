# Calardia Combat Balance & Simulation Log

## 2026-11-28 — Initial Headless Balance Verification & Core Simulation Fixes

Verified via:
```powershell
& "E:\InfraSoftware\Godot\Godot_v4.7.2-stable_win64_console.exe" --headless --path . --script res://tests/run_balance_sim.gd
```

### Bugs Identified & Fixed

1. **Instant 180° Spin in `shield_wall` / `HOLD` (`scripts/sim/battle_world.gd`)**
   - **Symptom**: In Scenario 2 (12 Aurelia Knights charging into the rear of 22 Greystone Sergeants facing away), `s.facing.lerp(..., dt * 8.0)` let back-rank sergeants spin ~160° around in ~0.15s before impact, turning rear charges into frontal shield-blocked hits (`495` burst dmg across 10 impacts, `peak_rear_pressure = 0.35`).
   - **Fix**: Replaced unstable `lerp` facing with angular turn-rate clamping (`angle_to` clamped by `turn_rate * dt`: `1.65 rad/s` for `shield_wall`, `3.0` for mounted, `3.4` for other infantry) and prevented `HOLD`/`MOVE` infantry from auto-turning to enemies behind them until melee contact.
   - **Result**: Rear charges now connect cleanly from behind (`12` impacts, `1457` burst dmg [40.9% squad HP] in 4s, `peak_rear_pressure = 2.00`, morale drops `88.0 -> 11.8` and routs at `4.0s`).

2. **Phantom Dead-Commander Morale Penalty (`scripts/sim/battle_world.gd`)**
   - **Symptom**: `_step_morale()` applied `-12.0` dead-commander morale penalty even when a skirmish setup had no commander squad on that team (e.g., Scenario 1 pikemen dropped to `56.0` morale with `0` casualties).
   - **Fix**: Added `_team_has_commander_setup` tracking in `BattleWorld.initialize()` so the `-12.0` penalty applies only when a team's commander actually dies or routs.

3. **Hair-Trigger Instant-Rout Cascades (`scripts/sim/battle_world.gd`)**
   - **Symptom**: High per-hit charge shock (`4.5 + 3.5*m`) + very fast morale decay (`rate = 2.6`) + uncapped nearby-rout panic caused healthy Tier 5 Greystone Sergeants (`21/22` alive, 1 casualty) to panic-rout in Scenario 5.
   - **Fix**: Tuned morale lerp drop rate (`2.6 -> 0.85`, recovery `0.85 -> 0.55`), capped nearby-rout panic at 2 squads (`-18` max), moderated per-impact charge shock (`(2.8 + 2.4*m) * dir_mult`, cap `40.0`), and tuned casualty loss scaling (`52 -> 60`).

4. **AI Pikemen Un-Bracing Before Impact (`scripts/sim/battle_ai.gd`, `scripts/sim/squad_sim.gd`)**
   - **Symptom**: In Scenario 5, `BattleAI` re-ran `assign_slots_to_soldiers()` every `0.65s` when cavalry was `< 16m`, causing pikemen to shuffle slots above `1.45 m/s` and fail `is_braced()`, yielding `0` pike-countered impacts across the entire 112v112 battle.
   - **Fix**: Avoided re-shuffling slots in `BattleAI` when pikemen are already in `HOLD` aligned within `dot >= 0.85` of incoming cavalry, raised `HOLD` brace speed tolerance to `2.1 m/s`, and widened braced pike frontal arc to `dot_front >= 0.15`.
   - **Result**: Scenario 5 AI pikemen landed `9` braced pike-countered impacts (`#10` scored `24` kills halting flanking knights).

### Verified Headless Simulation Results (5/5 PASS)

| Scenario | Key Telemetry | Result |
|---|---|---|
| **1. Cav Frontal Charge vs Braced Pikes** (12 `aurelia_knight` vs 22 `greystone_pikeman`) | `10` countered / `2` uncountered impacts, Pikes `22/22` alive (`12` kills, `74.3` morale), Knights wiped in `3.4s` | **PASS** |
| **2. Cav Rear Charge vs Shield Infantry** (12 `aurelia_knight` vs 22 `greystone_sergeant`) | `12` rear impacts, `1457` DMG (`40.9%` HP) in 4s, `peak_rear_pressure=2.00`, morale `88.0 -> 11.8`, rout at `4.0s` | **PASS** |
| **3. High-Ground Crossbows vs Low-Ground Shields** (16 `greystone_sharpshooter` vs 22 `aurelia_sergeant`, `dh=+7.02m`) | Downhill `60s`: `295` shots, `266` hits (`71.4%` shield blocked, `76` penetrated), `1972` DMG, `6/22` casualties vs Uphill baseline `1234` DMG, `1/22` casualties (`+59.8%` DMG) | **PASS** |
| **4. Infantry Tier Gap** (20 `aurelia_sergeant` T5 vs 24 `aurelia_levy` T1) | Sergeants `20/20` alive (`9` kills), Levies `9` casualties + `15` routed in `4.9s` | **PASS** |
| **5. Full MVP 112v112 Skirmish** (`create_mvp_skirmish(104729)`) | Finished cleanly in `28.0s`, Winner: Team 1 (`greystone`), `12` shock / `9` pike-countered impacts, `8/12` squads routed, Aurelia `80` cas / `38` kills vs Greystone `38` cas / `80` kills | **PASS** |

---

## 2026-11-28 — v0.4.0 Combat Depth: Stamina/Fatigue, Forest & Snow Terrain, Routing Rally

### Core Formulas Added

1. **Stamina / Fatigue (`scripts/sim/soldier_sim.gd`, `scripts/sim/squad_sim.gd`, `scripts/sim/battle_world.gd`)**
   - Per-soldier `stamina` (`0..100`) with armor weight factor `armor_load = 0.88 + clamp(armor/80, 0, 0.48)`.
   - 5 Fatigue Tiers (`FRESH >=75`, `ACTIVE >=50`, `TIRED >=25`, `VERY_TIRED >=10`, `EXHAUSTED <10`):
     - Speed mult: `1.00 / 0.94 / 0.85 / 0.74 / 0.62`
     - Melee damage mult: `1.00 / 0.95 / 0.87 / 0.77 / 0.66`
     - Attack cooldown mult: `1.00 / 1.06 / 1.16 / 1.30 / 1.45` (ranged reload scaled at `0.55x` severity)
     - Charge momentum cap/rate mult: `1.00 / 0.92 / 0.78 / 0.62 / 0.45`
     - Morale penalty: `0 / -3 / -7 / -13 / -20`
   - Drain rates: marching `1.15/s * armor_load`, charging `4.1/s * armor_load`, melee `2.6/s * armor_load` (`-1.1` per swing, `-3.5` per charge impact), uphill `+4.5 * slope_dir * armor_load`, water `+2.4/s`, ladder climb `+3.2/s`, ranged shot `-2.0` + `1.6s` rest-suppression. Idle `HOLD` recovers `+5.4/s` (`0.50x` in water, `0.72x` in snow). Commander `[Q] Hold` grants `+12.0` stamina second-wind.

2. **Forest & Snow Terrain Effects (`scripts/sim/terrain_height_field.gd`, `scripts/sim/battle_world.gd`, `scripts/view/terrain_mesh_view.gd`)**
   - **Forest**: Deterministic `forest_zones` generated in `TerrainHeightField` and rendered 1:1 by `TerrainMeshView`.
     - Mounted in forest: `0.66x` speed (scaled by cover), charge momentum capped at `0.45`, charge build `0.48x`, melee damage `0.78x`, `+1.65/s` stamina drain.
     - Infantry in forest: `0.90x` speed, `+0.35/s` stamina drain.
     - Ranged canopy cover: `35% * cover` projectile canopy intercept + `0.82x` glancing damage (`~43%` net ranged damage reduction); outgoing fire from woods widens dispersion `1.18x`.
   - **Snow (`biome == "snow"`)**: `get_snow_depth(x, z)` in `[0.65, 1.0]` (`0.0` in river water, `0.35` on swept stone ramparts).
     - Speed: mounted `0.70x` (net `~77%` at avg depth), foot `0.82x` (net `~85%`).
     - Cavalry charge momentum cap `0.72` (net `~0.77`), build rate `0.74x`.
     - Extra movement stamina drain (`+2.3/s` mounted, `+1.45/s` foot) and slower idle rest (`0.72x`).

3. **Routing Rally & Shatter (`scripts/sim/squad_sim.gd`, `scripts/sim/battle_world.gd`, `scripts/sim/battle_ai.gd`)**
   - First rout (`rout_count == 1`, `alive_ratio >= 0.25`, `alive >= 3`) is rallyable; second rout (`rout_count >= 2`) or `< 25%` / `< 3` remaining marks `shattered = true` (permanent rout, zero infinite-loop risk).
   - Pursuit suppression: any fighting enemy within `14.0m` blocks rally and drains morale `-3.5/s`. Right-clicking a routing enemy issues explicit pursuit (`pursue_routing = true`).
   - Safe rally recovery: `+5.5/s` base (`+7.5/s` commander aura, `+2.5/s` >=55% alive, `+2.0/s` high discipline, `+8.0/s` active `[Q] Hold`, `0.65x` if exhausted or commander dead). Triggers rally at `morale >= 34.0` after `3.2s` (`1.2s` with `[Q] Hold`) if baseline resolve `>= 16.0`.

### Verified v0.4.0 Headless Simulation Results (All 4 Suites PASS)

- `tests/test_data_integrity.gd`: **PASS** (0 errors)
- `tests/run_balance_sim.gd`: **5/5 PASS** (Scenario 5: `39.0s`, Winner: Team 1, `7/12` squads routed, `T0_cas=76`, `T1_cas=52`)
- `tests/test_siege_and_gen.gd`: **6/6 PASS** (Test 6 full 116v104 ladder siege: `113.9s`, Winner: Team 1, `9` ladder raises, `17` courtyard attackers)
- `tests/test_v040_mechanics.gd`: **7/7 PASS**
  - Test 1 (Stamina Drain & Recovery): `6s` drain `cav=64.9 < hvy=90.9 < lgt=93.1`, `8s` rest `20->62.0`, `Q-hold 40->52.0` (immediate cache refresh)
  - Test 2 (Fatigue Penalties): Exhausted vs Fresh cav `6.3 vs 10.0 m/s`, `mom 0.45 vs 1.00`; 16v16 mirror duel won by Fresh `16/16` alive
  - Test 3 (Forest): `cav_spd=67% (mom=0.45)`, `inf_spd=90%`, volley dmg `1181 vs 2087 (57%)`, `62` canopy blocks
  - Test 4 (Snow): `cav_spd=77% (mom=0.77)`, `inf_spd=85%`, move stam `77.1 vs 82.3`, rest `49.1 vs 55.7`, water excludes snow
  - Test 5 (Routing Rally & Shatter): Natural rally `3.2s`, pursuit blocks rally, `[Q] Hold` rally `1.2s`, `pursue_routing` clears on rally, 2nd-rout & `<25%` shatters verified
  - Test 6 (Integrated Snow+Forest+River 112v112): Finished cleanly in `58.6s`, `7` forest zones, `min_stam=0.0`, `5` organic rallies, `0` NaNs
  - Test 7 (Edge-Case Regressions): Ranged pursuit of routing squad fires `22` bolts, siege wall blocks pursuit suppression (`siege_wall_rally=true`), partial map-exit before rally preserves exact `BattleResult` / `has_ammo()` / `get_commander_position()`, and AI-vs-AI river+forest skirmish (`seed=202604`) converges in `47.6s` (fixing a 180s ping-pong stalemate)

---

## 2026-11-28 — v0.6.0 Full 6-Faction Roster, Horse Archer Skirmish AI, Thrown Weapons & Desert Biome

### Core Formulas & Systems Added

1. **Ashland Horse Archer Fire-on-the-Move & Skirmish/Kiting AI (`scripts/sim/battle_world.gd`, `scripts/sim/battle_ai.gd`, `scripts/sim/squad_sim.gd`)**
   - `SquadSim.is_horse_archer()` (`is_mounted() and is_ranged()`) enables firing while galloping at full speed (`moving_shot` dispersion `1.18x`, smooth gallop facing while aiming Parthian shots via `attack_dir`).
   - Horse archers holding ammo do not accumulate lance-charge momentum unless explicitly ordered `CHARGE` (preventing 4x charge stamina burn while kiting).
   - Dedicated `BattleAI._step_horse_archer_skirmish()` maintains standoff band `[48%..80%]` of `attack_range` (`~17m..32m`) in `loose` formation with Cantabrian-circle tangential orbiting and map-edge inward steering; automatically falls back into melee cavalry role when ammo reaches `0`.
   - Player right-click `ATTACK_SQUAD` on an enemy with ammo-bearing horse archers skirmish-orbits instead of charging headfirst into melee.

2. **Secondary Thrown Weapons — Throwing Axes & Javelins (`data/units.json`, `scripts/sim/soldier_sim.gd`, `scripts/sim/projectile_sim.gd`, `scripts/sim/battle_world.gd`)**
   - Separate `thrown_*` schema keeps melee `shield_infantry` roles intact (`is_ranged() == false`, zero melee sidearm penalty) and preserves all `test_data_integrity.gd` invariants.
   - **Valgard Throwing Axes** (`valgard_warrior` 2×, `valgard_veteran` 2×, `valgard_huscarl` 3×): range `16.0–18.5m`, dmg `23–31`, AP `0.34–0.42`, `shield_pen = 0.22`, morale shock `+1.8`, spinning flight (`spin_rate = 14.0 rad/s`).
   - **Solari Javelins** (`solari_veteran_footman` 2×, `solari_infantry` 2×, `solari_guard` 3×, `solari_skirmisher` 4×): range `20.0–25.0m`, dmg `22–29`, AP `0.32–0.40`, `shield_pen = 0.14`, `anti_cavalry_mult = 1.32`, morale shock `+1.5`.
   - Fired both while advancing and while holding formation within `[4.2m, eff_thrown_range]`.

3. **Desert Biome (`desert` — 日轮沙漠) (`scripts/sim/terrain_height_field.gd`, `scripts/sim/battle_world.gd`, `assets/shaders/terrain.gdshader`, `scripts/view/terrain_mesh_view.gd`, `scripts/view/battle_view.gd`, `scripts/view/pre_battle_panel.gd`, `scripts/view/battle_hud.gd`)**
   - Wind-sculpted dune heightfield undulations, sparse oasis copses (`0.18x`), golden windswept sand/sandstone shader (`biome_id == 4`), warm desert sky/haze, oasis river palette, and sand/heat stamina drain (`+0.85–0.95 * armor_load * desert_heat` moving, `0.84x` idle rest, excluded inside oasis river water).

### Verified v0.6.0 Headless Simulation Results (All 5 Suites + View/Shader Compile PASS)

- `tests/test_data_integrity.gd`: **PASS** (0 errors, 6 factions, 56 units)
- `tests/run_balance_sim.gd`: **5/5 PASS** (bit-for-bit preserved; Scenario 5: `39.0s`, Winner: Team 1)
- `tests/test_siege_and_gen.gd`: **6/6 PASS** (Test 6: `73.5s`, `8` ladder raises, `17` courtyard attackers, keep capture `1.00` in `12.1s`)
- `tests/test_v040_mechanics.gd`: **7/7 PASS** (bit-for-bit preserved)
- `tests/test_v060_factions.gd`: **7/7 PASS**
  - Test 1 (Dedicated 6-Faction Sprites): `11/11` new sprites present on disk, `0` missing, `0` cross-faction placeholder leaks
  - Test 2 (Distinct 6-Faction Default Rosters): `6/6` unique curated field & siege presets
  - Test 3 (Horse Archer Skirmish & Kiting): `194` arrows fired (`139` moving events), avg standoff `22.1m`, `0` melee ticks with ammo, `14/14` survivors, `937` DMG; `0`-ammo fallback charges cleanly; player `ATTACK_SQUAD` skirmishes (`72` shots, `0` melee)
  - Test 4 (Throwing Axes & Javelins): `41` spinning axes (`243` pre-melee DMG vs shield wall); `32` guard + `48` skirmisher anti-cav javelins (`1351` DMG vs knights, dual-weapon cooldown synchronized); `0` out-of-range wasted throws
  - Test 5 (Desert Biome): deterministic, `33/36` dune height delta vs temperate, sparse oases (`1 < 6`), water excludes desert heat, heavy march stamina `68.9 < 74.5`, desert siege initializes cleanly
  - Test 6 (6-Faction Cross Matchups): `valgard > frostmarch` (`48.4s`, `25` vs `73` cas), `solari > ashland` (`27.4s`, `64` vs `10` cas), `solari > aurelia` (`38.3s`, `26` vs `53` cas), `valgard > greystone` (`92.5s`, `50` vs `72` cas), `frostmarch > ashland` (`97.3s`, `75` vs `65` cas) — `0` NaNs across all 5 battles
  - Test 7 (Edge-Case Regressions): explicit `CHARGE` on ammo-bearing horse archers closes into melee (`ha_chg=true`), `solari_skirmisher` shared recovery prevents bow+javelin double-dip (`3s=32j+0b`, `12s=49b`), `0` duplicate siege defender spawns, `0` mid-ladder throws, 0-ammo mounted-only siege attackers withdraw cleanly (`15.5s`), player siege horse archers stay south of walls (`min_z=2.0m`, `95` shots)


---

## 2026-12-09 — Battle Rewards: Less Direct Gold, Battlefield Spoils

Goal: battle gold income was too high; loot (items) should carry more of the reward. All numbers now live in `data/campaign_world.json` → `rules.battle_rewards` (applied by `scripts/campaign/campaign_battle_rewards.gd`). One aftermath (`_apply_enemy_battle_results`) serves every player victory: auto-resolve and tactical encounters, join battles, siege assaults, village defense, player village raids (militia) and army field battles.

### Formulas

- **Purse (direct gold)**: `max(10, ((30 + tier_sum * 4) * loot_mult + 130 if an enemy hero fought) * loot_share * victory_gold_mult)` (was `72 + tier_sum * 14.5`, boss `260`, min `25`).
- **Join-battle aid gift**: caravan `90`, lord `70`, min `40` (was `180` / `140` / `80`).
- **Battlefield spoils (new)**, on top of the unchanged carried-inventory loot: base-price budget `(15 + defeated_tier_sum * 5.5) * loot_mult * loot_share * victory_gold_mult`, filled only with existing items — regional trade goods 55%, food rations 30%, mounts ≤15% by value. Riding horses only if the defeated side had riders (`6%` per mounted soldier defeated, cap `85%` per mount roll); pack mules otherwise at `35%`. Expected value = budget; overshoot ≤ one item. `defeated_tier_sum` counts only casualties in army field battles (same as prisoner capture).
- Renown, victory morale, prisoner capture and carried-item capture odds moved to the same block, values unchanged. `victory_gold_mult` perks (`tac_75_b`, `trd_75_b`) scale the spoils too.

### Reference battles (`tests/test_battle_rewards.gd`, 200 rolls each)

| Battle | Old gold | New purse | Spoils base | Spoils sold @0.86 | Spoils sold, avg town | New total | % of old | Carried loot (unchanged) |
|---|---|---|---|---|---|---|---|---|
| 10 T1 looters (loot 0.85) | 184 | 60 | 59 | 51 | 54 | 111 | 60% | 141 |
| 25 T2 mountain bandits (1.15) | 917 | 265 | 334 | 287 | 283 | 552 | 60% | 253 |
| 25 T2 steppe riders (1.32, mounted) | 1052 | 304 | 382 | 329 | 339 | 633 | 60% | 287 |
| Boss band 14×T2 + 8×T3 (1.73) | 1687 | 541 | 521 | 448 | 449 | 989 | 59% | 319 |
| 100-man T3 lord party (hero) | 4682 | 1360 | 1665 | 1432 | 1325 | 2792 | 60% | 756 |
| Join 25×T2 at 50% share + caravan aid | 638 | 132 + 90 | 169 | 146 | 144 | 368 | 58% | 129 |

"Carried loot" is the expected base value of what the beaten party actually carried and the player captures (same before and after); for small bandit fights it is as large as the new purse + spoils, so the effective cut there is milder than 40%.

