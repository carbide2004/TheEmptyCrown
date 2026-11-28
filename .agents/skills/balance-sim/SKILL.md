---
name: balance-sim
description: >-
  Runs headless Godot 4 combat simulations to verify Mount & Blade / Total War
  tactical counters (cavalry charge vs shield infantry, pikemen vs cavalry,
  high-ground crossbows, morale routs). Use when tuning combat math or validating
  unit balance changes.
---

# Headless Balance Simulation Runbook

## Steps
1. Execute the headless simulation suite using Godot's console binary:
   ```powershell
   & "E:\InfraSoftware\Godot\Godot_v4.7.2-stable_win64_console.exe" --headless --path "e:\Workplace_Tanhaowen\calardia" --script res://tests/run_balance_sim.gd
   ```
2. Verify expected tactical counter invariants:
   - **Cavalry frontal charge into braced Pikemen**: Pikemen win decisively.
   - **Cavalry rear/flank charge into Shield Infantry**: Heavy shock damage and rapid morale drop.
   - **High-ground Crossbowmen vs Low-ground Shield Infantry**: Noticeable range/damage advantage while shields still mitigate frontal bolts.
   - **Full MVP Battle (Aurelia vs Greystone, equal budget)**: Roughly balanced (35%-65% win rate range depending on tactics/terrain, no instant wipe bugs, morale routs trigger cleanly).
3. Record key adjustments in `docs/balance_log.md` when tuning core formulas.
