# Calardia Combat Balance & Simulation Log

## 2026-11-28 — Initial Headless Balance Verification & Core Simulation Fixes

Verified via:
```powershell
& "E:\InfraSoftware\Godot\Godot_v4.7.2-stable_win64_console.exe" --headless --path "e:\Workplace_Tanhaowen\calardia" --script res://tests/run_balance_sim.gd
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

