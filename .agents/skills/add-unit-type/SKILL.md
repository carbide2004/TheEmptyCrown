---
name: add-unit-type
description: >-
  Standard procedure for adding a new troop unit into Calardia's Mount & Blade 1
  inspired branching troop tree, including JSON schema fields, sprite processing,
  and headless validation. Use when adding or modifying unit types or faction rosters.
---

# Add Unit Type Runbook

## Steps
1. **Register in `data/units.json`**:
   - Ensure required fields are present: `id`, `name_zh`, `name_en`, `faction`, `tier` (1-5), `role` (`shield_infantry` | `pikeman` | `crossbowman` | `archer` | `heavy_cavalry` | `horse_archer` | `levy` | `commander`), `upgrade_to` (array of valid unit IDs), `wage`, `hp`, `armor`, `move_speed`, `attack_damage`, `attack_cooldown`, `attack_range`, `shield_block_front`, `anti_cavalry_mult`, `charge_bonus`, `mass`, `morale_base`, `ammo`, `projectile_speed`, `sprite_path`, `sprite_world_height`.
   - Verify every ID listed in `upgrade_to` exists in `data/units.json` and has `tier == current.tier + 1`.
2. **Produce & QA Sprite**:
   - Follow the `art-pipeline` skill to generate into `art_raw/`, clean into `assets/sprites/units/`, and visually inspect on `art_review/lineup.png`.
3. **Validate Data Integrity**:
   - Run the data validation test (`tests/test_data_integrity.gd` via Godot `--headless`, or Python schema validator) to verify zero broken upgrade paths, missing sprites, or out-of-range stats.
