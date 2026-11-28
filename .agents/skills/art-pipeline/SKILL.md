---
name: art-pipeline
description: >-
  Guides generation, automated cleaning, scale normalization, and visual QA inspection
  of 2.5D medieval painterly sprites, flags, and textures for Calardia. Use whenever
  generating new unit art, cleaning raw sprites, building lineup review sheets, or
  verifying visual quality.
---

# Calardia Art Pipeline & Quality Gate

## Art Bible (Locked Style)
- **Style**: Rugged hand-painted medieval illustration (inspired by *Battle Brothers* and *The Banner Saga*).
- **Linework**: Crisp, bold dark-brown/black ink outlines so silhouettes remain readable at RTS zoom-out distances.
- **Color Palette**: Slightly desaturated, earthy medieval tones with strong faction heraldry accents (never neon or plastic).
- **Pose & Perspective**: Full body, 3/4 side view facing **right**, combat-ready stance, soft top-left studio lighting.
- **Background Rule**: Strictly solid flat `#FFFFFF` background, NO cast shadow under feet, NO ground, NO dust, NO text, NO borders, generous margin so weapons/hooves/helmets are never clipped.

## Anchor References
- Infantry style anchor: `art_raw/anchor_aurelia_sergeant.png`
- Cavalry style anchor: `art_raw/anchor_aurelia_knight.png`
- Always reference the locked style anchors in prompts (or image-edit workflows) to prevent style drift.

## Processing Workflow
1. Save raw generated art to `art_raw/<unit_id>.png`.
2. Run the sprite processor:
   ```powershell
   python tools/process_sprites.py --input art_raw/<unit_id>.png --output assets/sprites/units/<unit_id>.png --category <infantry|pikeman|archer|cavalry>
   ```
3. Generate or update the comparison lineup sheet:
   ```powershell
   python tools/process_sprites.py --lineup assets/sprites/units --lineup-out art_review/lineup.png
   ```
4. **Mandatory Visual QA**:
   - Inspect both the processed sprite and `art_review/lineup.png` using `read_file`.
   - Reject and regenerate if ANY of the following occur:
     - Style drift (too anime, too photorealistic 3D, or inconsistent line weight).
     - Anatomical / weapon defects (bent spears, floating shields, extra limbs, malformed horse legs).
     - Dirty cutout (white halo fringes, leftover background islands between legs/arms, missing white armor highlights).
     - Poor silhouette readability at small battlefield size.
     - Scale mismatch relative to neighboring units on the lineup baseline.
