"""Generate the campaign-prologue audio with the ElevenLabs API.

  python tools/generate_intro_audio.py sfx        # cinematic sound design (Sound Effects API)
  python tools/generate_intro_audio.py vo         # English narration (Text to Speech API)
  python tools/generate_intro_audio.py all [--force]

Reads ELEVENLABS_API_KEY from the project .env (never printed). Narration lines come from
data/campaign_intro.json ("lines_en" per shot); files land in assets/audio/cinematic/ and are
picked up automatically by scripts/view/campaign_intro_view.gd.
"""
import json
import os
import sys
import time

import requests

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_DIR = os.path.join(ROOT, "assets", "audio", "cinematic")
INTRO_JSON = os.path.join(ROOT, "data", "campaign_intro.json")
API = "https://api.elevenlabs.io"

# Narrator: "George" (warm, captivating British storyteller) from the ElevenLabs premade voices.
NARRATOR_VOICE_ID = "JBFqnCBsd6RMkjVDRZzb"
TTS_MODEL = "eleven_multilingual_v2"
TTS_SETTINGS = {"stability": 0.62, "similarity_boost": 0.82, "style": 0.22, "use_speaker_boost": True, "speed": 0.92}

SFX = {
    "cine_drums_build": ("Slow epic cinematic war drums building in intensity, deep taiko and timpani, huge hall reverb, no melody", 20),
    "cine_horn_call": ("A single long medieval war horn call echoing across misty mountains, deep and mournful, long reverb tail", 8),
    "cine_cavalry_charge": ("Massive heavy cavalry charge approaching, thundering hooves, rattling plate armour, knights shouting a war cry", 10),
    "cine_pike_impact": ("Brutal crash of charging horses into a wall of pikes, splintering wood, horses screaming, steel impacts, chaos", 6),
    "cine_fire_city": ("A walled city burning at night, roaring fire, crackling timber, collapsing beams, distant screams and a tolling bell", 20),
    "cine_arrow_volley": ("A huge volley of arrows: hundreds of bowstrings released together, then a cloud of arrows whistling overhead and thudding down", 7),
    "cine_snow_wind": ("Howling bitter winter wind across a frozen plain, blowing snow, desolate", 20),
    "cine_hall_night": ("Empty stone great hall at night, crackling wall torches, faint wind through high windows, heavy silence", 20),
    "cine_goblet_drop": ("A metal goblet falls onto a stone floor and rolls to a stop, echo in a large empty hall", 4),
    "cine_choir_drone": ("Dark ominous low male choir drone, medieval chant, cinematic, slow and sustained", 20),
    "cine_title_boom": ("Deep cinematic trailer boom hit with a long reverb tail and a low rumbling drone", 7),
    "cine_battle_roar": ("A large medieval battle at close range, thousands of soldiers, clashing swords and shields, shouting, horses", 20),
    "cine_coronation_bells": ("Great cathedral bells ringing in celebration over a city, distant crowd cheering, medieval coronation", 15),
    "cine_army_march": ("An army marching in step on a dirt road, armoured footsteps, banners flapping in the wind, distant drum", 15),
    "cine_steppe_wind": ("Wind over open grassland steppe, distant horses neighing, a hawk cry", 15),
}


def _api_key() -> str:
    with open(os.path.join(ROOT, ".env"), encoding="utf-8") as f:
        for line in f:
            if line.strip().startswith("ELEVENLABS_API_KEY"):
                return line.split("=", 1)[1].strip().strip('"').strip("'")
    raise SystemExit("ELEVENLABS_API_KEY missing from .env")


def _post(path: str, payload: dict, key: str) -> requests.Response:
    for attempt in range(4):
        r = requests.post(API + path, headers={"xi-api-key": key, "Content-Type": "application/json"}, json=payload, timeout=300)
        if r.status_code in (429, 500, 502, 503) and attempt < 3:
            time.sleep(2.0 * (attempt + 1))
            continue
        return r
    return r


def _explain(r: requests.Response) -> str:
    try:
        d = r.json().get("detail", {})
        return "%s: %s" % (d.get("status", r.status_code), d.get("message", r.text[:200]))
    except ValueError:
        return "%d %s" % (r.status_code, r.text[:200])


def gen_sfx(key: str, force: bool) -> None:
    for name, (prompt, secs) in SFX.items():
        path = os.path.join(OUT_DIR, name + ".mp3")
        if os.path.exists(path) and not force:
            print("skip  ", name)
            continue
        r = _post("/v1/sound-generation?output_format=mp3_44100_128", {"text": prompt, "duration_seconds": secs, "prompt_influence": 0.45}, key)
        if not r.ok:
            print("FAIL  ", name, _explain(r))
            if r.status_code in (401, 402):
                return
            continue
        with open(path, "wb") as f:
            f.write(r.content)
        print("sfx   ", name, len(r.content) // 1024, "KB")


def gen_vo(key: str, force: bool) -> None:
    with open(INTRO_JSON, encoding="utf-8") as f:
        data = json.load(f)
    jobs = []
    for shot in data.get("shots", []):
        for i, text in enumerate(shot.get("lines_en", [])):
            jobs.append(("vo_%s_%d" % (shot["id"], i), text))
        for cut in shot.get("cuts", []):
            if cut.get("line_en"):
                jobs.append(("vo_%s_%s" % (shot["id"], cut["faction"]), cut["line_en"]))
    for name, text in jobs:
        path = os.path.join(OUT_DIR, name + ".mp3")
        if os.path.exists(path) and not force:
            print("skip  ", name)
            continue
        payload = {"text": text, "model_id": TTS_MODEL, "voice_settings": TTS_SETTINGS}
        r = _post("/v1/text-to-speech/%s?output_format=mp3_44100_128" % NARRATOR_VOICE_ID, payload, key)
        if not r.ok:
            print("FAIL  ", name, _explain(r))
            if r.status_code in (401, 402):
                print("Text to Speech is not permitted for this key: enable it under ElevenLabs > Developers > API Keys.")
                return
            continue
        with open(path, "wb") as f:
            f.write(r.content)
        print("vo    ", name, len(r.content) // 1024, "KB")


def main() -> None:
    what = sys.argv[1] if len(sys.argv) > 1 else "all"
    force = "--force" in sys.argv
    os.makedirs(OUT_DIR, exist_ok=True)
    key = _api_key()
    if what in ("sfx", "all"):
        gen_sfx(key, force)
    if what in ("vo", "all"):
        gen_vo(key, force)


if __name__ == "__main__":
    main()
