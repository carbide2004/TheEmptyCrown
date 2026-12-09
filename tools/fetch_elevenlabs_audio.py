#!/usr/bin/env python3
"""Batch-generate Calardia's medieval battlefield & campaign/UI sound effects via ElevenLabs Sound Effects API.

Reads `ELEVENLABS_API_KEY_2` from environment or local `.env` (never prints the key) and writes
`.mp3` files into `assets/audio/`, which `BattleAudioView` and `UIAudio` load automatically.

Usage:
  python tools/fetch_elevenlabs_audio.py                  # Generate all missing .mp3 assets
  python tools/fetch_elevenlabs_audio.py --only horn_start --force
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

ROOT_DIR: Path = Path(__file__).resolve().parent.parent
OUT_DIR: Path = ROOT_DIR / "assets" / "audio"
ENV_PATH: Path = ROOT_DIR / ".env"
API_URL: str = "https://api.elevenlabs.io/v1/sound-generation?output_format=mp3_44100_128"

# (base_name, duration_seconds, loop, prompt_influence, prompt)
SOUND_SPECS: list[tuple[str, float, bool, float, str]] = [
    (
        "amb_wind_field",
        9.0,
        True,
        0.40,
        "Subtle outdoor medieval open grassland wind blowing gently across rolling hills, soft airy breeze, sparse distant meadow atmosphere, no birds, no music, no voices, seamless natural field ambience",
    ),
    (
        "amb_wind_snow",
        9.0,
        True,
        0.40,
        "Cold winter mountain wind howling softly across a snowy tundra battlefield, hollow icy gusts, crisp desolate northern atmosphere, no voices, no music, seamless outdoor winter ambience",
    ),
    (
        "amb_wind_desert",
        9.0,
        True,
        0.40,
        "Dry warm desert wind blowing across open sand dunes with subtle fine sand hiss, arid sunlit canyon breeze, sparse atmosphere, no voices, no music, seamless desert ambience",
    ),
    (
        "loop_hooves",
        7.0,
        True,
        0.42,
        "Group of armored medieval warhorses galloping together across packed dirt and grass, rhythmic muffled thunderous hoofbeats, subtle leather saddle creak, no neighing, no shouting, no music, seamless loop",
    ),
    (
        "melee_steel_01",
        0.65,
        False,
        0.45,
        "Single sharp realistic medieval steel sword clash, crisp iron blade ringing against blade, short metallic scrape, outdoor foley, no voices, no music",
    ),
    (
        "melee_steel_02",
        0.70,
        False,
        0.45,
        "Single heavy medieval battle axe or broadsword striking iron armor plate, gritty metallic impact clang with short gritty ring, realistic outdoor combat foley, no voices, no music",
    ),
    (
        "melee_shield_01",
        0.60,
        False,
        0.45,
        "Single heavy sword blow blocked by a thick oak medieval kite shield, punchy wooden thud with faint iron rim rattle, realistic close combat foley, no voices, no music",
    ),
    (
        "melee_shield_02",
        0.60,
        False,
        0.45,
        "Single weapon impact hitting a sturdy Viking round wooden shield with iron boss, solid dull wood knock and subtle metal clink, outdoor battle foley, no voices, no music",
    ),
    (
        "ranged_bow_01",
        0.60,
        False,
        0.45,
        "Single realistic medieval longbow shooting an arrow, taut bowstring twang followed immediately by crisp feathered arrow air whoosh, outdoor foley, no impact, no music",
    ),
    (
        "ranged_bow_02",
        0.60,
        False,
        0.45,
        "Single snappy medieval recurve horse bow release, tight string snap and fast sharp arrow zip through the air, clean dry outdoor foley, no impact, no music",
    ),
    (
        "ranged_crossbow",
        0.60,
        False,
        0.45,
        "Single heavy medieval steel crossbow firing a bolt, crisp mechanical trigger latch click, powerful stiff bowstring thwack and fast heavy bolt zip, realistic outdoor foley, no music",
    ),
    (
        "ranged_throw",
        0.65,
        False,
        0.45,
        "Single heavy throwing axe or war javelin hurled hard through the air, forceful spinning whoosh swoosh with weight, outdoor medieval weapon foley, no voices, no music",
    ),
    (
        "charge_impact",
        1.0,
        False,
        0.45,
        "Heavy armored medieval cavalry slamming into an infantry shield wall, thunderous bass impact crash, splintering wood shields and crunching plate armor, dramatic realistic war foley, no music",
    ),
    (
        "ladder_raise",
        1.0,
        False,
        0.45,
        "Heavy wooden medieval siege ladder slamming firmly against a stone castle battlement wall, solid heavy timber thud with rough stone scrape, realistic outdoor foley, no voices, no music",
    ),
    (
        "cmd_move",
        0.60,
        False,
        0.42,
        "Single subtle crisp medieval leather war drum tap, short clean tactical RTS move command cue, dry warm tone, not loud, no music",
    ),
    (
        "cmd_attack",
        0.80,
        False,
        0.42,
        "Firm double strike on a deep medieval war drum accompanied by a brief crisp steel sword draw shimmer, punchy tactical attack order cue, no voices, no music",
    ),
    (
        "cmd_formation",
        0.65,
        False,
        0.42,
        "Two tight synchronized medieval wooden shield knocks and armored boots locking into formation, crisp disciplined RTS formation change cue, no voices, no music",
    ),
    (
        "horn_start",
        2.5,
        False,
        0.42,
        "Single deep weathered medieval brass war horn blast echoing slightly across an open battlefield, gritty historical Total War battle start signal, low resonant animal horn or bronze carnyx, no music",
    ),
    (
        "horn_rally",
        1.9,
        False,
        0.42,
        "Inspiring rising two-note medieval bronze war horn call to rally troops back into formation, clear noble brass tone outdoors with subtle natural echo, no background music",
    ),
    (
        "rout_drum",
        1.3,
        False,
        0.42,
        "Three tense descending muffled low war drum beats signaling soldiers breaking ranks and routing, ominous muted medieval skin drum roll, no voices, no music",
    ),
    (
        "battle_victory",
        3.0,
        False,
        0.40,
        "Dignified medieval victory fanfare with two resonant brass war horns playing a noble fifth chord over deep kettledrum strikes, gritty historical war atmosphere, clean ending",
    ),
    (
        "battle_defeat",
        2.8,
        False,
        0.40,
        "Somber low medieval war horn playing a slow mournful descending note over a single heavy muffled bass drum hit, tragic historical battlefield defeat cue, clean decay",
    ),
    # --- Medieval War Cries, Command Shouts & Melee Crowd Vocals ---
    (
        "loop_melee_crowd",
        8.0,
        True,
        0.40,
        "Distant to midground medieval melee battle clamor outdoors, fighting soldiers grunting and shouting with muffled clashing steel and shields, gritty historical Total War combat crowd bed, no modern words, no music, seamless loop",
    ),
    (
        "voice_cmd_move_01",
        2.4,
        False,
        0.45,
        "A gruff medieval knight commander shouting clearly outdoors with natural breath onset: \"Forward, men! March!\" Rugged deep weathered male voice on an open battlefield, subtle armor rustle, realistic historical Total War unit acknowledgment, clean fade out, no music",
    ),
    (
        "voice_cmd_move_02",
        2.4,
        False,
        0.45,
        "A stern medieval infantry sergeant barking an order outdoors with natural onset: \"Move out! Double time!\" Hoarse authoritative male warrior voice on a windy field, grounded gritty medieval atmosphere, clean ending, no music",
    ),
    (
        "voice_cmd_attack_01",
        2.8,
        False,
        0.45,
        "A fierce medieval battle commander roaring outdoors with natural onset: \"Charge! Break their lines!\" followed by a brief gritty roar of armored soldiers rushing forward, authentic Total War medieval combat voice, no music",
    ),
    (
        "voice_cmd_attack_02",
        2.8,
        False,
        0.45,
        "A battle-hardened medieval captain shouting fiercely outdoors with natural onset: \"For honor! Strike them down!\" Deep gravelly male warrior voice echoing softly across an open field, authentic historical warfare, no music",
    ),
    (
        "voice_cmd_formation",
        2.5,
        False,
        0.45,
        "A disciplined medieval sergeant commanding his troops outdoors with natural onset: \"Hold formation! Shields up!\" Firm gritty male voice with subtle metallic shield clank in the background, realistic historical army, no music",
    ),
    (
        "voice_warcry_01",
        2.8,
        False,
        0.45,
        "A gritty medieval warrior captain shouting over distant combat outdoors with natural onset: \"Stand fast! Show no mercy!\" Raw hoarse male battle cry with subtle soldiers shouting behind him, authentic medieval warfare, no music",
    ),
    (
        "voice_warcry_02",
        2.8,
        False,
        0.45,
        "A resolute medieval commander shouting passionately outdoors with natural onset: \"Rally to the banner! Hold the line!\" Weathered noble male voice rallying troops on an open battlefield, authentic historical Total War tone, no music",
    ),
    (
        "voice_grunt_01",
        0.90,
        False,
        0.42,
        "Single gritty male medieval soldier exertion grunt during heavy sword swing in combat, natural breath onset without abrupt pop, raw brief hoarse warrior effort outdoors, dry realistic foley, no music",
    ),
    (
        "voice_grunt_02",
        0.90,
        False,
        0.42,
        "Single brief rough male warrior battle grunt from taking a heavy blow to armor in melee combat, natural onset without abrupt clip, raw realistic medieval soldier vocalization outdoors, no music",
    ),
    # --- Expanded Battlefield Foley & Siege Events ---
    (
        "melee_steel_03",
        0.65,
        False,
        0.45,
        "Single medieval halberd or poleaxe iron blade clashing sharply against a steel sword, ringing low-mid metallic parry scrape outdoors, realistic historical combat foley, no voices, no music",
    ),
    (
        "melee_shield_03",
        0.60,
        False,
        0.45,
        "Single heavy mace or spear blow slamming into a metal-rimmed medieval heater shield, dense wooden thump with brief iron buckle rattle, realistic close combat foley, no voices, no music",
    ),
    (
        "ranged_crossbow_02",
        0.60,
        False,
        0.45,
        "Single heavy medieval windlass crossbow release, sharp iron sear snap and deep taut bowstring twang launching a heavy quarrel bolt outdoors, dry realistic foley, no music",
    ),
    (
        "charge_impact_02",
        1.05,
        False,
        0.45,
        "Armored warhorses crashing violently into a medieval infantry line, heavy thudding collision of steel plate, oak shields cracking, leather and iron jangle, gritty battle foley, no music",
    ),
    (
        "arrow_hit_shield",
        0.50,
        False,
        0.45,
        "Single medieval steel-tipped arrow or crossbow bolt slamming sharply into a thick oak wooden shield, crisp piercing wood thwack and brief shaft vibration, dry outdoor foley, no voices, no music",
    ),
    (
        "arrow_hit_flesh",
        0.50,
        False,
        0.45,
        "Single medieval arrow striking padded gambeson leather and chainmail armor, short muffled thud with faint mail link clink, gritty realistic combat impact foley, no voices, no music",
    ),
    (
        "pike_brace_counter",
        0.95,
        False,
        0.45,
        "Charging medieval cavalry colliding brutally with a wall of braced wooden pikes, loud cracking ashwood shafts, crunching iron armor impact and brief horse snort, gritty historical battle foley, no music",
    ),
    (
        "gate_ram_hit",
        1.10,
        False,
        0.45,
        "Heavy oak battering ram slamming hard against a massive iron-bound medieval wooden castle gate, deep booming timber thud with heavy iron hinge rattle, outdoor siege foley, no voices, no music",
    ),
    (
        "gate_break",
        1.80,
        False,
        0.45,
        "Massive iron-bound wooden castle gate splintering apart and crashing inward during a medieval siege, heavy snapping timber beams, iron bolts shearing and wooden planks collapsing, outdoor foley, no music",
    ),
    (
        "siege_wall_captured",
        2.10,
        False,
        0.42,
        "Triumphant deep medieval bronze war horn sounding a resolute rising call backed by two heavy war drum strikes, castle wall captured battlefield signal outdoors, gritty historical tone, no music",
    ),
    (
        "skill_battle_buff",
        1.35,
        False,
        0.42,
        "Deep warm medieval animal ox-horn blast blown low outdoors over a brief rolling wooden war drum and armored shields tapping together twice, rugged earthy historical Total War rallying order, low mellow tone, no high whistle, no synth, no music",
    ),
    # --- Additional Battlefield Command, Formation & Combat Variants ---
    (
        "cmd_formation_02",
        0.65,
        False,
        0.42,
        "Disciplined group of medieval infantry grounding wooden spear butts firmly onto packed earth in unison with subtle iron chainmail shift, short crisp RTS formation change cue, dry outdoor foley, no voices, no music",
    ),
    (
        "cmd_formation_03",
        0.65,
        False,
        0.42,
        "Synchronized oak shields and steel bucklers locking edge-to-edge with tight leather strap rustle and a single muted war drum tap, crisp medieval shield-wall formation cue, outdoor foley, no voices, no music",
    ),
    (
        "voice_cmd_formation_02",
        2.30,
        False,
        0.45,
        "A veteran medieval infantry sergeant shouting firmly outdoors with natural breath onset: \"Close ranks! Lock shields!\" Deep weathered gravelly male warrior voice with faint wooden shield clack, realistic Total War battle command, clean ending, no music",
    ),
    (
        "voice_cmd_formation_03",
        2.30,
        False,
        0.45,
        "A stern medieval battle captain shouting clearly outdoors with natural breath onset: \"Hold the line! Stand ready!\" Gruff authoritative English male commander voice on an open breezy field, authentic historical warfare, clean fade, no music",
    ),
    (
        "cmd_move_02",
        0.60,
        False,
        0.42,
        "Two brisk muted taps on a taut medieval leather marching skin drum with a brief soft armored boot step on gravel, clean subtle RTS move order cue, warm dry tone, no voices, no music",
    ),
    (
        "cmd_attack_02",
        0.80,
        False,
        0.42,
        "Crisp metallic rasp of two steel blades drawn swiftly from leather scabbards over a single deep war drum beat, grounded medieval tactical attack order cue, no voices, no music",
    ),
    (
        "ranged_throw_02",
        0.65,
        False,
        0.45,
        "Single heavy iron-tipped medieval war javelin hurled forcefully through open air, swift tight ashwood shaft whoosh, crisp realistic outdoor weapon throw foley, no impact, no voices, no music",
    ),
    (
        "arrow_hit_shield_02",
        0.50,
        False,
        0.45,
        "Single heavy crossbow quarrel bolt slamming squarely into an iron-rimmed oak heater shield, punchy deep wood knock with faint metal rim vibration, dry outdoor battle foley, no voices, no music",
    ),
    (
        "arrow_hit_flesh_02",
        0.50,
        False,
        0.45,
        "Single medieval steel-tipped arrow striking thick boiled leather and padded gambeson armor, short heavy muffled impact thud with subtle leather creak, realistic outdoor combat foley, no voices, no music",
    ),
    # --- Restrained Campaign & UI Physical Foley (low-frequency, non-intrusive) ---
    (
        "sfx_war_horn_diplomacy",
        2.30,
        False,
        0.42,
        "Deep ominous distant medieval war horn echoing across misty valleys over a single muffled low kettledrum strike, solemn declaration of war cue, gritty historical atmosphere, no music",
    ),
    (
        "sfx_page_turn",
        0.55,
        False,
        0.45,
        "Single crisp thick medieval parchment book page turning smoothly in a quiet study, dry tactile paper rustle foley, clean short sound, no voices, no music",
    ),
    (
        "sfx_save_quill",
        0.75,
        False,
        0.45,
        "Quick scratch of a feather quill pen writing a brief signature on coarse parchment followed by a soft wooden desk tap, restrained medieval chronicle save cue, no voices, no music",
    ),
]


def load_api_key() -> str:
    env_map: dict[str, str] = {}
    if ENV_PATH.exists():
        for raw_line in ENV_PATH.read_text(encoding="utf-8-sig").splitlines():
            line = raw_line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            k, v = line.split("=", 1)
            val = v.strip().strip('"').strip("'")
            if val:
                env_map[k.strip()] = val
    val = os.environ.get("ELEVENLABS_API_KEY_2", "").strip() or env_map.get("ELEVENLABS_API_KEY_2", "")
    if val:
        return val
    return ""


def generate_one(api_key: str, text: str, duration: float, loop: bool, influence: float) -> bytes:
    payload: dict[str, object] = {
        "text": text,
        "model_id": "eleven_text_to_sound_v2",
        "duration_seconds": duration,
        "prompt_influence": influence,
    }
    if loop:
        payload["loop"] = True

    data = json.dumps(payload).encode("utf-8")
    req = urllib.request.Request(
        API_URL,
        data=data,
        headers={
            "xi-api-key": api_key,
            "Content-Type": "application/json",
            "Accept": "audio/mpeg",
        },
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=60) as resp:
        return resp.read()


def main() -> int:
    parser = argparse.ArgumentParser(description="Fetch Calardia SFX from ElevenLabs API")
    parser.add_argument("--only", type=str, default="", help="Generate only one asset by base name")
    parser.add_argument("--prefix", type=str, default="", help="Generate only assets whose name starts with prefix")
    parser.add_argument("--force", action="store_true", help="Overwrite existing .mp3 files")
    args = parser.parse_args()

    api_key = load_api_key()
    if not api_key:
        print("[ERROR] ELEVENLABS_API_KEY_2 not found in environment or .env", file=sys.stderr)
        return 1

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    targets = [
        s for s in SOUND_SPECS
        if (not args.only or s[0] == args.only)
        and (not args.prefix or s[0].startswith(args.prefix))
    ]
    if not targets:
        print(f"[ERROR] Unknown asset name '{args.only}'", file=sys.stderr)
        return 1

    ok_count = 0
    fail_count = 0
    for idx, (name, dur, loop, infl, prompt) in enumerate(targets, start=1):
        out_path = OUT_DIR / f"{name}.mp3"
        if out_path.exists() and out_path.stat().st_size > 1024 and not args.force:
            print(f"[{idx:02d}/{len(targets):02d}] {name}.mp3 SKIP (exists, {out_path.stat().st_size // 1024} KB)")
            ok_count += 1
            continue

        try:
            audio_bytes = generate_one(api_key, prompt, dur, loop, infl)
            if len(audio_bytes) < 512:
                raise RuntimeError(f"Unexpected tiny response ({len(audio_bytes)} bytes)")
            out_path.write_bytes(audio_bytes)
            print(f"[{idx:02d}/{len(targets):02d}] {name}.mp3 OK ({len(audio_bytes) / 1024.0:.1f} KB, dur={dur}s, loop={loop})")
            ok_count += 1
            time.sleep(0.25)
        except urllib.error.HTTPError as exc:
            err_body = ""
            try:
                err_body = exc.read().decode("utf-8", errors="replace")[:260]
            except Exception:
                pass
            print(f"[{idx:02d}/{len(targets):02d}] {name}.mp3 HTTP {exc.code}: {err_body}", file=sys.stderr)
            fail_count += 1
            if exc.code in (401, 403):
                print("[ABORT] Authentication/permission error — stopping batch.", file=sys.stderr)
                return 2
        except Exception as exc:
            print(f"[{idx:02d}/{len(targets):02d}] {name}.mp3 ERROR: {exc}", file=sys.stderr)
            fail_count += 1

    print(f"\nDONE: {ok_count}/{len(targets)} succeeded, {fail_count} failed.")
    return 0 if fail_count == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
