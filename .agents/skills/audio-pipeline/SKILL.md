---
name: audio-pipeline
description: >-
  Guides generation, loudness/peak normalization, spectral quality auditing,
  listening QA, gain calibration, and Godot import/verification of SFX and BGM for The Empty Crown.
  Use whenever generating, replacing, or tuning battle SFX, UI/campaign foley, or BGM tracks.
---

# The Empty Crown Audio Pipeline & Loudness Quality Gate

## 1. Generation & Sourcing Constraints
- **ElevenLabs Key**: Always use **`ELEVENLABS_API_KEY_2`** (`ELEVENLABS_API_KEY` is depleted). Never print API keys in logs.
- **Prompt Style**: Grounded, weathered medieval historical acoustic foley & orchestral/folk instruments (no modern synths, no electronic hits, no shrill brass synth chords, no vocals/lyrics unless explicitly requested for battle callouts).
- **Drop-In Conventions**:
  - Battle & UI/Campaign SFX live in `assets/audio/` (priority `.ogg > .mp3 > .wav`, documented in `assets/audio/AUDIO_PROMPTS.md`).
  - BGM tracks live in `assets/audio/bgm/` (priority `.ogg > .mp3 > .wav`, documented in `assets/audio/BGM_PROMPTS.md`).

## 2. Mandatory Loudness, Spectral & Listening Audit (Before Wiring)
Never ship a generated clip solely because the file size is non-zero. Run BOTH a quantitative audit (via `imageio_ffmpeg` + `numpy` RMS/peak/spectral script) AND direct listening QA (`read_file` on the audio file) on every new or replaced clip:

1. **Loudness Alignment & Peak Limiting**:
   - **BGM (`assets/audio/bgm/`)**: Normalize to **`-14.0 LUFS` integrated** (`-1.0 dBTP` true peak ceiling), matching existing core tracks (`bgm_main_menu.wav`, `bgm_campaign_field.wav`, `bgm_battle_field.wav`, `bgm_battle_siege.wav`, `bgm_crown_triumph.wav`). Trim >1.0s leading/trailing silence for clean looping and crossfades.
   - **Battle SFX (`BattleAudioView`)**: Prevent MP3 decode clipping (`peak <= -1.5 dBFS`) and align active RMS to sibling category targets (frequent melee/ranged/arrow hits around `-16` to `-18 dBFS`; heavy impacts/horns/siege events around `-13` to `-15 dBFS`). Never leave outliers > ±2.5 dB from sibling cues.
   - **UI / Campaign Foley (`UIAudio`)**: Keep subtle, cohesive, and non-fatiguing (`peak <= -2.0 dBFS`, active RMS around `-19` to `-22 dBFS`, crisp onset with `< 50 ms` leading silence so clicks/orders feel instant).
2. **Spectral & Subjective Listening Screening**:
   - Listen to every newly generated SFX via `read_file` before committing.
   - Reject and regenerate (or route to a proven warm fallback) any clip with:
     - **Harsh narrowband / synthetic whistle resonance** (e.g., >60% energy concentrated in a narrow 0.7–3.0 kHz tonal spike, as happened with the first `skill_battle_buff.mp3`);
     - **MIDI/synthetic-sounding brass or chime tones** that clash with the gritty acoustic medieval aesthetic;
     - **Jarring/out-of-context foley** (e.g., loud metallic door slamming on town/village entry);
     - **Noticeable background music bleed, abrupt end clicks/pops, excessive sub-bass boom (<80 Hz), or dead-air tails**.
   - For loopable beds (`amb_*`, `loop_*`, BGM), verify steady energy across the clip with no mid-track dropouts or loud seam clicks.

## 3. Gain Calibration & Wiring Rules
- **Conservative Default Mix**:
  - `BgmManager.BASE_VOLUME_DB` sits around `-10.5 dB` so BGM supports combat/UI without masking foley.
  - `UIAudio` button clicks (`-11.5 dB`) and campaign foley (`SFX_BASE_DB` around `-11.0` to `-8.0 dB` after loudness normalization) must never startle the player or overpower BGM.
  - `BattleAudioView` frequent hits (melee/arrow) must have per-category `COOLDOWN_MS` throttles and lower per-instance gain than rare tactical cues (horns, gate break) to prevent dense-combat clipping.
- **Bus & Settings Contract**:
  - Never mute Godot's Master bus `0` for SFX mute (that breaks BGM; enforced by `tests/test_ui_style_guard.gd`).
  - Respect `GameSettings` SFX/BGM volume sliders & mute flags, and preserve `GameSession.showcase_mode` audio behavior so automated showcase renders stay deterministic.

## 4. Import & Verification
1. Import new or re-encoded audio files into Godot so `.import` metadata is updated and tracked:
   ```powershell
   E:\InfraSoftware\Godot\Godot_v4.7.2-stable_win64_console.exe --headless --path e:\Workplace_Tanhaowen\calardia --import
   ```
2. Run headless verification:
   ```powershell
   pwsh -File tools/run_tests.ps1 -Mode fast
   ```
   Confirm `test_campaign_scenes_smoke` (UIAudio + BgmManager checks) and `test_ui_style_guard` pass with 0 failures.
