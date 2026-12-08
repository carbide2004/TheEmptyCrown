#!/usr/bin/env python3
"""Generate the 2D animated campaign-prologue audio suite via ElevenLabs API.

Generates bespoke BGM, ambience loops, cinematic SFX, and gritty English narrator VO
into `assets/audio/cinematic_2d/`, leaving legacy `assets/audio/cinematic/` untouched.

Usage:
  python tools/generate_intro_2d_audio.py bgm
  python tools/generate_intro_2d_audio.py amb
  python tools/generate_intro_2d_audio.py sfx
  python tools/generate_intro_2d_audio.py vo
  python tools/generate_intro_2d_audio.py all [--force]
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import time
from pathlib import Path

import requests

ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "assets" / "audio" / "cinematic_2d"
INTRO_JSON = ROOT / "data" / "campaign_intro_2d.json"
API = "https://api.elevenlabs.io"

# Gritty weathered storyteller voice candidates (falls back cleanly if unavailable).
# "George" (JBFqnCBsd6RMkjVDRZzb) is warm, dry British storytelling; we can also probe for
# deeper weathered voices like "Brian" / "Callum" / "Bill" or stick with tuned George.
DEFAULT_VOICE_ID = "JBFqnCBsd6RMkjVDRZzb"
TTS_MODEL = "eleven_multilingual_v2"
TTS_SETTINGS = {
    "stability": 0.56,
    "similarity_boost": 0.82,
    "style": 0.28,
    "use_speaker_boost": True,
    "speed": 0.90,
}

# BGM tracks: tries ElevenLabs Music API (/v1/music) first for real composed medieval orchestral
# tracks; automatically falls back to ElevenLabs Sound Effects v2 loopable musical beds if
# the account plan does not include /v1/music.
BGM_SPECS: dict[str, tuple[str, float]] = {
    "bgm_intro_solemn": (
        "Dark gritty medieval historical orchestral film score, solo mournful cello playing a slow brooding minor motif over a hushed hurdy-gurdy drone and faint low contrabass, dry intimate acoustic chamber recording like The Witcher 3 and Battle Brothers, no vocals, no electronic synths, atmospheric and restrained",
        22.0,
    ),
    "bgm_intro_rising": (
        "Continuous unbroken steady dark medieval war drum rhythm and low cello ostinato playing without any pause or silence from start to finish, gritty historical Total War tension percussion with dark bowed strings, steady 85 BPM pulse, zero gaps, no vocals, seamless loop",
        16.0,
    ),
    "bgm_intro_finale": (
        "Continuous unbroken somber noble medieval solo cello and low warm horn drone sustaining seamlessly from start to finish with steady soft marching bass drum pulse underneath, gritty hopeful dawn atmosphere, zero silence gaps, no vocals, seamless loop",
        16.0,
    ),
}

# Looping atmospheric ambience beds (Loop: True)
AMB_SPECS: dict[str, tuple[str, float]] = {
    "amb_study_night": (
        "Quiet stone medieval royal chamber at night, soft crackle of beeswax candles, faint distant winter wind outside thick stone walls, heavy hushed interior room tone, no music, no voices, seamless loop",
        10.0,
    ),
    "amb_hall_cold": (
        "Vast empty medieval stone cathedral banquet hall at night, hollow cold draft whispering through stone arches, very faint distant torch crackle, haunting silence, no music, no voices, seamless loop",
        10.0,
    ),
    "amb_mountain_wind": (
        "Cold misty highland gorge wind blowing over rocky cliffs, subtle distant rattle of iron armor and banners fluttering in gusts, gritty outdoor atmosphere, no music, no voices, seamless loop",
        10.0,
    ),
    "amb_arctic_sea": (
        "Bitter northern winter wind howling over freezing pine shore and icy dark fjord waves lapping against gravel beach, desolate cold coastal atmosphere, no music, no voices, seamless loop",
        10.0,
    ),
    "amb_steppe_dusk": (
        "Dry open steppe grassland wind rushing at dusk across arid plains, faint distant flapping canvas war tent and faraway horses, desolate sweeping atmosphere, no music, no voices, seamless loop",
        10.0,
    ),
    "amb_desert_fire": (
        "Hot dry desert breeze across a stone terrace paired with steady close-range charcoal fire brazier crackling and glowing embers, arid sunlit heat, no music, no voices, seamless loop",
        10.0,
    ),
    "amb_tavern_rain": (
        "Heavy night rain pattering against a small leaded-glass medieval tavern window, soft crackling hearth fire and low creak of old timber indoors, cozy yet gritty dark atmosphere, no voices, no music, seamless loop",
        10.0,
    ),
    "amb_dawn_road": (
        "Crisp cold spring dawn breeze over wet mud and pine trees, subtle distant flapping cloth banner and quiet morning countryside air, hopeful yet austere atmosphere, no music, no voices, seamless loop",
        10.0,
    ),
}

# Timestamped one-shot cinematic SFX (Loop: False) — single-purpose crisp foley
SFX_SPECS: dict[str, tuple[str, float]] = {
    "sfx_wax_seal": (
        "Single heavy solid dull wooden thump of a brass seal stamp pressing firmly once into warm soft wax on a thick oak desk, clean brief weighted impact, no paper crumpling, no rustling, dry intimate foley",
        1.4,
    ),
    "sfx_goblet_drop": (
        "A heavy medieval silver wine goblet tumbling onto cold stone flagstones, sharp metallic ring and clatter rolling to a stop with cavernous stone hall echo, liquid wine splashing softly, dramatic foley, no music",
        3.5,
    ),
    "sfx_horses_depart": (
        "Group of saddled horses trotting and galloping away down a stone courtyard at night, rhythmic muffled hooves receding into distance, natural outdoor foley, no metallic rattle, no music",
        4.0,
    ),
    "sfx_lance_armor": (
        "Heavy armored medieval knight warhorses shifting and snorting in cold mist, deep leather saddle creak and solid iron plate armor clink, grounded historical foley, no music",
        2.6,
    ),
    "sfx_crossbow_volley": (
        "Three heavy medieval steel crossbows firing thick war bolts in quick succession, crisp mechanical trigger snap and fierce whistling bolts cutting through mountain air, realistic foley, no music",
        2.4,
    ),
    "sfx_yew_bow_volley": (
        "Stout wooden medieval yew longbow creaking taut as string draws back, followed immediately by a sharp volley of feathered arrows whistling upward through cold winter wind, realistic outdoor foley, no music",
        3.2,
    ),
    "sfx_longship_shore": (
        "Heavy wooden medieval longship keel grinding firmly onto icy wet beach gravel accompanied by a cold crashing northern sea wave splash, gritty outdoor coastal foley, no music",
        3.2,
    ),
    "sfx_steppe_hooves": (
        "Heavy rhythmic thunder of medieval steppe horses galloping fast across dry packed earth plains, muffled bass hoofbeats and rushing dust wind, realistic cinematic foley, no horse whinny or squeal, no music",
        4.0,
    ),
    "sfx_parchment_burn": (
        "Dramatic close-up fiery whoosh of flame suddenly igniting dry parchment on hot glowing charcoal, bright roaring fire burst settling into rich warm crackling embers, realistic cinema foley, no paper crumpling, no music",
        3.5,
    ),
    "sfx_distant_bell": (
        "Single somber heavy medieval cathedral bronze bell tolling once from far away across a silent cold stone city, deep resonant decay fading into silence, no music",
        5.0,
    ),
    "sfx_war_drum_slam": (
        "Single massive dry deep medieval leather war drum strike with punchy low bass hit and brief dark room decay, dramatic cinema smash-cut impact, no music",
        2.0,
    ),
    "sfx_silver_coins_slap": (
        "Crisp realistic heavy handful of real metal silver coins slapping firmly onto a solid wooden oak table and scattering with bright authentic metallic clinks settling to rest, close studio foley, no static, no music",
        2.2,
    ),
    "sfx_thunder_distant": (
        "Low subtle distant midnight rain thunder rumbling softly outside a tavern window, moody atmospheric rumble, no crackle, no music",
        3.8,
    ),
    "sfx_title_boom": (
        "Monumental dark historical trailer boom: single massive deep war drum strike layered with a mournful low bronze war horn resonance and long dark stone reverb tail, no melody, clean cinematic decay",
        5.5,
    ),
    "sfx_sword_slam": (
        "Heavy medieval iron broadsword plunging forcefully blade-first into rocky earth and gravel, sharp metallic steel ring and heavy stone thud, gritty dramatic foley, no music",
        2.2,
    ),
    "sfx_dawn_horn": (
        "Single distant solitary low medieval bronze war horn sustaining one solemn deep note echoing gently across misty morning hills, weathered historical brass tone like Total War, no fanfare melody, no music",
        4.5,
    ),
    "sfx_mud_march": (
        "Small band of armored medieval mercenaries walking steadily along a wet muddy dirt road, rhythmic boots squelching softly in damp earth, leather gear and iron mail subtly shifting, grounded outdoor foley, no music",
        5.5,
    ),
}


def load_api_key() -> str:
    key = os.environ.get("ELEVENLABS_API_KEY", "").strip()
    if key:
        return key
    env_path = ROOT / ".env"
    if env_path.exists():
        for raw_line in env_path.read_text(encoding="utf-8-sig").splitlines():
            line = raw_line.strip()
            if line.startswith("ELEVENLABS_API_KEY") and "=" in line:
                val = line.split("=", 1)[1].strip().strip('"').strip("'")
                if val:
                    return val
    raise SystemExit("ELEVENLABS_API_KEY missing from environment or .env")


def post_with_retry(path: str, payload: dict, key: str, timeout: int = 180) -> requests.Response:
    last: requests.Response | None = None
    for attempt in range(4):
        resp = requests.post(
            API + path,
            headers={
                "xi-api-key": key,
                "Content-Type": "application/json",
                "Accept": "audio/mpeg",
            },
            json=payload,
            timeout=timeout,
        )
        last = resp
        if resp.status_code in (429, 500, 502, 503) and attempt < 3:
            time.sleep(2.0 * (attempt + 1))
            continue
        return resp
    assert last is not None
    return last


def explain_error(resp: requests.Response) -> str:
    try:
        detail = resp.json().get("detail", resp.json())
        if isinstance(detail, dict):
            return f"{detail.get('status', resp.status_code)}: {detail.get('message', str(detail)[:220])}"
        return f"{resp.status_code}: {str(detail)[:220]}"
    except Exception:
        return f"{resp.status_code}: {resp.text[:220]}"


def gen_bgm(key: str, force: bool, only: str = "") -> int:
    fails = 0
    music_api_supported: bool | None = None
    for name, (prompt, secs) in BGM_SPECS.items():
        if only and name != only:
            continue
        out_path = OUT_DIR / f"{name}.mp3"
        if out_path.exists() and out_path.stat().st_size > 2048 and not force:
            print(f"[SKIP] bgm {name}.mp3 ({out_path.stat().st_size // 1024} KB)")
            continue

        # Attempt ElevenLabs Music API (/v1/music) first; fallback to Sound Effects v2 loop if unavailable.
        data_bytes: bytes | None = None
        if music_api_supported is not False:
            music_payload = {
                "prompt": prompt,
                "music_length_ms": int(secs * 1000),
                "force_instrumental": True,
            }
            resp = post_with_retry("/v1/music?output_format=mp3_44100_128", music_payload, key, timeout=240)
            if resp.ok and len(resp.content) > 2048:
                music_api_supported = True
                data_bytes = resp.content
                print(f"[OK]   bgm(music) {name}.mp3 ({len(data_bytes) // 1024} KB)")
            else:
                print(f"[INFO] /v1/music unavailable for {name} ({explain_error(resp)}), falling back to sound-generation loop...")
                if resp.status_code in (401, 402, 403, 404, 422):
                    music_api_supported = False

        if data_bytes is None:
            sfx_payload = {
                "text": prompt,
                "model_id": "eleven_text_to_sound_v2",
                "duration_seconds": min(22.0, secs),
                "prompt_influence": 0.42,
                "loop": True,
            }
            resp = post_with_retry("/v1/sound-generation?output_format=mp3_44100_128", sfx_payload, key)
            if not resp.ok or len(resp.content) < 2048:
                print(f"[FAIL] bgm {name}: {explain_error(resp)}", file=sys.stderr)
                fails += 1
                if resp.status_code in (401, 402):
                    return fails
                continue
            data_bytes = resp.content
            print(f"[OK]   bgm(sfx-loop) {name}.mp3 ({len(data_bytes) // 1024} KB)")

        out_path.write_bytes(data_bytes)
        time.sleep(0.3)
    return fails


def gen_sound_table(specs: dict[str, tuple[str, float]], key: str, force: bool, loop: bool, label: str, only: str = "") -> int:
    fails = 0
    for name, (prompt, secs) in specs.items():
        if only and name != only:
            continue
        out_path = OUT_DIR / f"{name}.mp3"
        if out_path.exists() and out_path.stat().st_size > 1024 and not force:
            print(f"[SKIP] {label} {name}.mp3 ({out_path.stat().st_size // 1024} KB)")
            continue
        payload: dict[str, object] = {
            "text": prompt,
            "model_id": "eleven_text_to_sound_v2",
            "duration_seconds": secs,
            "prompt_influence": 0.45 if not loop else 0.40,
        }
        if loop:
            payload["loop"] = True
        resp = post_with_retry("/v1/sound-generation?output_format=mp3_44100_128", payload, key)
        if not resp.ok or len(resp.content) < 1024:
            print(f"[FAIL] {label} {name}: {explain_error(resp)}", file=sys.stderr)
            fails += 1
            if resp.status_code in (401, 402):
                return fails
            continue
        out_path.write_bytes(resp.content)
        print(f"[OK]   {label} {name}.mp3 ({len(resp.content) // 1024} KB)")
        time.sleep(0.25)
    return fails


def gen_vo(key: str, force: bool, voice_id: str, only: str = "") -> int:
    data = json.loads(INTRO_JSON.read_text(encoding="utf-8"))
    jobs: list[tuple[str, str]] = []
    for shot in data.get("shots", []):
        sid = str(shot["id"])
        for i, text in enumerate(shot.get("lines_en", [])):
            jobs.append((f"vo_{sid}_{i}", str(text)))

    fails = 0
    for idx, (name, text) in enumerate(jobs):
        if only and name != only:
            continue
        out_path = OUT_DIR / f"{name}.mp3"
        if out_path.exists() and out_path.stat().st_size > 1024 and not force:
            print(f"[SKIP] vo {name}.mp3 ({out_path.stat().st_size // 1024} KB)")
            continue
        payload: dict[str, object] = {
            "text": text,
            "model_id": TTS_MODEL,
            "voice_settings": TTS_SETTINGS,
        }
        # Pass previous/next text context to keep prosody smooth and cohesive across cuts.
        if idx > 0:
            payload["previous_text"] = jobs[idx - 1][1]
        if idx + 1 < len(jobs):
            payload["next_text"] = jobs[idx + 1][1]
        resp = post_with_retry(f"/v1/text-to-speech/{voice_id}?output_format=mp3_44100_128", payload, key)
        if not resp.ok or len(resp.content) < 1024:
            print(f"[FAIL] vo {name}: {explain_error(resp)}", file=sys.stderr)
            fails += 1
            if resp.status_code in (401, 402):
                return fails
            continue
        out_path.write_bytes(resp.content)
        print(f"[OK]   vo {name}.mp3 ({len(resp.content) // 1024} KB)")
        time.sleep(0.25)
    return fails


def main() -> int:
    parser = argparse.ArgumentParser(description="Generate 2D intro prologue audio via ElevenLabs")
    parser.add_argument("target", nargs="?", default="all", choices=["bgm", "amb", "sfx", "vo", "all"])
    parser.add_argument("--force", action="store_true", help="Overwrite existing files")
    parser.add_argument("--only", type=str, default="", help="Generate only a single base filename")
    parser.add_argument("--voice", type=str, default=DEFAULT_VOICE_ID, help="ElevenLabs voice ID for VO")
    args = parser.parse_args()

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    key = load_api_key()
    fails = 0
    if args.target in ("bgm", "all"):
        fails += gen_bgm(key, args.force, args.only)
    if args.target in ("amb", "all"):
        fails += gen_sound_table(AMB_SPECS, key, args.force, True, "amb", args.only)
    if args.target in ("sfx", "all"):
        fails += gen_sound_table(SFX_SPECS, key, args.force, False, "sfx", args.only)
    if args.target in ("vo", "all"):
        fails += gen_vo(key, args.force, args.voice, args.only)

    print(f"\nDONE ({args.target}): {fails} failed.")
    return 0 if fails == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
