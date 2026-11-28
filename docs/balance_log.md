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
