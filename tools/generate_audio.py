#!/usr/bin/env python3
"""Offline medieval battlefield audio synthesizer for Calardia (Route 3 baseline pack).

Generates organic, restrained, peak-normalized 16-bit 44.1kHz mono WAV assets under
`assets/audio/`. Every sound maps 1:1 to a filename in `BattleAudioView`, so any file
can later be replaced drop-in with CC0 real-world Foley recordings (.wav or .ogg)
without touching a single line of GDScript.
"""

from __future__ import annotations

import wave
from pathlib import Path
import numpy as np

SR: int = 44100
OUT_DIR: Path = Path(__file__).resolve().parent.parent / "assets" / "audio"


def fft_bandpass(x: np.ndarray, lo_hz: float, hi_hz: float) -> np.ndarray:
    """Smooth zero-phase FFT bandpass filter."""
    n = len(x)
    freqs = np.fft.rfftfreq(n, 1.0 / SR)
    spec = np.fft.rfft(x)
    lo_mask = np.clip((freqs - lo_hz * 0.7) / max(1.0, lo_hz * 0.6), 0.0, 1.0) if lo_hz > 0.0 else 1.0
    hi_mask = np.clip((hi_hz * 1.35 - freqs) / max(1.0, hi_hz * 0.55), 0.0, 1.0) if hi_hz < SR * 0.5 else 1.0
    return np.fft.irfft(spec * lo_mask * hi_mask, n=n)


def pink_noise(rng: np.random.Generator, n: int) -> np.ndarray:
    """1/f-weighted noise via FFT shaping."""
    white = rng.standard_normal(n)
    freqs = np.fft.rfftfreq(n, 1.0 / SR)
    scale = 1.0 / np.maximum(freqs, 25.0) ** 0.55
    scale[0] = 0.0
    out = np.fft.irfft(np.fft.rfft(white) * scale, n=n)
    return out / (np.max(np.abs(out)) + 1e-9)


def make_seamless_loop(sig: np.ndarray, fade_sec: float = 0.45) -> np.ndarray:
    """Crossfade tail into head for click-free seamless looping."""
    fade_n = min(int(fade_sec * SR), len(sig) // 4)
    if fade_n < 16:
        return sig
    body = sig[:-fade_n].copy()
    tail = sig[-fade_n:]
    w = np.linspace(0.0, 1.0, fade_n)
    body[:fade_n] = body[:fade_n] * np.sin(w * np.pi * 0.5) + tail * np.cos(w * np.pi * 0.5)
    return body


def add_field_reverb(x: np.ndarray, wet: float = 0.14) -> np.ndarray:
    """Subtle open-air early reflections so hits feel outdoors rather than dry studio."""
    out = x.copy()
    taps = [(0.023, 0.45), (0.047, 0.28), (0.083, 0.16), (0.127, 0.09)]
    for delay_s, gain in taps:
        d = int(delay_s * SR)
        if d < len(x):
            out[d:] += x[:-d] * (gain * wet)
    return out


def save_wav(name: str, samples: np.ndarray, peak: float = 0.82) -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    x = np.asarray(samples, dtype=np.float64)
    x = x - np.mean(x)
    # Soft limiting for warm analog feel
    mx = float(np.max(np.abs(x))) + 1e-9
    x = np.tanh((x / mx) * 1.15)
    x = x / (float(np.max(np.abs(x))) + 1e-9) * peak
    pcm = np.clip(x * 32767.0, -32768.0, 32767.0).astype(np.int16)
    path = OUT_DIR / name
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(SR)
        wf.writeframes(pcm.tobytes())


def synth_wind(seed: int, lo: float, hi: float, whistle_hz: float = 0.0, dur: float = 6.5) -> np.ndarray:
    rng = np.random.default_rng(seed)
    n = int(dur * SR)
    t = np.arange(n) / SR
    base = fft_bandpass(pink_noise(rng, n), lo, hi)
    gust = 0.65 + 0.22 * np.sin(2.0 * np.pi * 0.18 * t + 0.4) + 0.13 * np.sin(2.0 * np.pi * 0.37 * t + 1.9)
    sig = base * gust
    if whistle_hz > 0.0:
        w_noise = fft_bandpass(rng.standard_normal(n), whistle_hz * 0.88, whistle_hz * 1.14)
        w_lfo = 0.4 + 0.6 * np.maximum(0.0, np.sin(2.0 * np.pi * 0.23 * t + 0.7))
        sig += w_noise * w_lfo * 0.35
    return make_seamless_loop(sig, 0.55)


def synth_hooves_loop(seed: int = 104) -> np.ndarray:
    """Layered multi-horse muffled earth gallop loop."""
    rng = np.random.default_rng(seed)
    dur = 3.6
    n = int(dur * SR)
    sig = np.zeros(n, dtype=np.float64)
    # 5 overlapping riders with realistic 3-beat gallop spacing
    horse_offsets = [0.0, 0.11, 0.23, 0.34, 0.47]
    for h_idx, phase in enumerate(horse_offsets):
        cycle = 0.46 + 0.025 * (h_idx % 3)
        t_cur = phase
        while t_cur < dur - 0.15:
            for beat_dt, gain in [(0.0, 0.85), (0.095, 1.0), (0.185, 0.72)]:
                ts = t_cur + beat_dt + rng.uniform(-0.012, 0.012)
                idx = int(ts * SR)
                hit_len = int(0.085 * SR)
                if 0 <= idx and idx + hit_len < n:
                    ht = np.arange(hit_len) / SR
                    env = np.exp(-ht / 0.024) * np.minimum(1.0, ht / 0.004)
                    thud = np.sin(2.0 * np.pi * (115.0 * np.exp(-ht * 14.0) + 45.0) * ht) * 0.55
                    dirt = fft_bandpass(rng.standard_normal(hit_len), 120.0, 520.0) * 0.9
                    sig[idx:idx + hit_len] += (thud + dirt) * env * gain * rng.uniform(0.75, 1.15)
            t_cur += cycle
    sig = fft_bandpass(sig, 55.0, 950.0)
    return make_seamless_loop(sig, 0.40)


def synth_melee_steel(seed: int, pitch_mult: float = 1.0) -> np.ndarray:
    rng = np.random.default_rng(seed)
    n = int(0.30 * SR)
    t = np.arange(n) / SR
    # Sharp contact scrape
    scrape = fft_bandpass(rng.standard_normal(n), 2100.0, 7200.0) * np.exp(-t / 0.014) * 0.85
    # Inharmonic iron/steel blade resonances
    modes = [
        (1380.0, 0.22, 0.11),
        (1970.0, 0.30, 0.13),
        (2740.0, 0.34, 0.10),
        (3490.0, 0.26, 0.085),
        (4520.0, 0.20, 0.065),
        (5860.0, 0.14, 0.045),
    ]
    ring = np.zeros(n)
    for freq, amp, decay in modes:
        f = freq * pitch_mult * rng.uniform(0.97, 1.03)
        ring += np.sin(2.0 * np.pi * f * t + rng.uniform(0, 6.28)) * np.exp(-t / decay) * amp
    ring *= np.minimum(1.0, t / 0.002)
    # Subtle low hilt thud
    thud = np.sin(2.0 * np.pi * 165.0 * t) * np.exp(-t / 0.022) * 0.28
    return add_field_reverb(scrape + ring + thud, 0.12)


def synth_melee_shield(seed: int, pitch_mult: float = 1.0) -> np.ndarray:
    rng = np.random.default_rng(seed)
    n = int(0.25 * SR)
    t = np.arange(n) / SR
    # Heavy oak board knock
    wood_f = (175.0 * pitch_mult) * np.exp(-t * 18.0) + 68.0
    wood = np.sin(2.0 * np.pi * np.cumsum(wood_f) / SR) * np.exp(-t / 0.045) * 0.85
    knock = fft_bandpass(rng.standard_normal(n), 180.0, 680.0) * np.exp(-t / 0.028) * 0.95
    # Brief iron boss clink
    rim = np.sin(2.0 * np.pi * 2380.0 * pitch_mult * t) * np.exp(-t / 0.032) * 0.18
    rim += fft_bandpass(rng.standard_normal(n), 1700.0, 4000.0) * np.exp(-t / 0.016) * 0.22
    return add_field_reverb((wood + knock + rim) * np.minimum(1.0, t / 0.002), 0.12)


def synth_bow(seed: int, pitch_mult: float = 1.0) -> np.ndarray:
    rng = np.random.default_rng(seed)
    n = int(0.24 * SR)
    t = np.arange(n) / SR
    # Taut bowstring damped twang
    f_str = (170.0 * pitch_mult) * np.exp(-t * 10.0) + 110.0
    twang = np.sin(2.0 * np.pi * np.cumsum(f_str) / SR) * np.exp(-t / 0.042) * 0.65
    twang += 0.30 * np.sin(2.0 * np.pi * 340.0 * pitch_mult * t) * np.exp(-t / 0.025)
    # Feathered arrow air zip
    whoosh_env = np.exp(-((t - 0.055) / 0.042) ** 2)
    whoosh = fft_bandpass(rng.standard_normal(n), 1100.0, 3600.0) * whoosh_env * 0.72
    return (twang + whoosh) * np.minimum(1.0, t / 0.002)


def synth_crossbow(seed: int = 301) -> np.ndarray:
    rng = np.random.default_rng(seed)
    n = int(0.22 * SR)
    t = np.arange(n) / SR
    # Mechanical trigger/nut click + heavy short string snap
    click = fft_bandpass(rng.standard_normal(n), 2400.0, 6200.0) * np.exp(-t / 0.008) * 0.95
    snap_f = 290.0 * np.exp(-t * 24.0) + 125.0
    snap = np.sin(2.0 * np.pi * np.cumsum(snap_f) / SR) * np.exp(-t / 0.028) * 0.8
    zip_env = np.exp(-((t - 0.035) / 0.032) ** 2)
    bolt_zip = fft_bandpass(rng.standard_normal(n), 1500.0, 4800.0) * zip_env * 0.55
    return (click + snap + bolt_zip) * np.minimum(1.0, t / 0.0015)


def synth_throw(seed: int = 310) -> np.ndarray:
    rng = np.random.default_rng(seed)
    n = int(0.30 * SR)
    t = np.arange(n) / SR
    # Sweeping whoosh + subtle spinning axe flutter
    env = np.sin(np.pi * np.clip(t / 0.26, 0.0, 1.0)) ** 1.4
    flutter = 0.72 + 0.28 * np.sin(2.0 * np.pi * 19.0 * t)
    low_air = fft_bandpass(rng.standard_normal(n), 280.0, 950.0) * env * flutter * 0.85
    hi_air = fft_bandpass(rng.standard_normal(n), 950.0, 2400.0) * env * 0.45
    return low_air + hi_air


def synth_charge_impact(seed: int = 401) -> np.ndarray:
    rng = np.random.default_rng(seed)
    n = int(0.46 * SR)
    t = np.arange(n) / SR
    # Deep seismic impact + crunching shields/armor
    sub_f = 95.0 * np.exp(-t * 14.0) + 34.0
    sub = np.sin(2.0 * np.pi * np.cumsum(sub_f) / SR) * np.exp(-t / 0.11) * 1.15
    crunch = fft_bandpass(rng.standard_normal(n), 160.0, 1500.0) * np.exp(-t / 0.075) * 0.90
    clang = np.sin(2.0 * np.pi * 1620.0 * t) * np.exp(-t / 0.08) * 0.16
    clang += np.sin(2.0 * np.pi * 2410.0 * t) * np.exp(-t / 0.06) * 0.12
    return add_field_reverb((sub + crunch + clang) * np.minimum(1.0, t / 0.003), 0.22)


def synth_ladder_raise(seed: int = 415) -> np.ndarray:
    rng = np.random.default_rng(seed)
    n = int(0.42 * SR)
    t = np.arange(n) / SR
    sig = np.zeros(n)
    for dt_hit, g in [(0.0, 1.0), (0.065, 0.65)]:
        idx = int(dt_hit * SR)
        m = n - idx
        ht = np.arange(m) / SR
        timber = np.sin(2.0 * np.pi * (135.0 * np.exp(-ht * 16.0) + 58.0) * ht) * np.exp(-ht / 0.075) * 0.95
        grit = fft_bandpass(rng.standard_normal(m), 220.0, 1400.0) * np.exp(-ht / 0.045) * 0.70
        sig[idx:] += (timber + grit) * g
    return add_field_reverb(sig * np.minimum(1.0, t / 0.003), 0.18)


def synth_drum_hit(t: np.ndarray, f0: float, f1: float, decay: float, rng: np.random.Generator) -> np.ndarray:
    freq = (f0 - f1) * np.exp(-t * 18.0) + f1
    skin = np.sin(2.0 * np.pi * np.cumsum(freq) / SR) * np.exp(-t / decay)
    slap = fft_bandpass(rng.standard_normal(len(t)), 140.0, 620.0) * np.exp(-t / 0.018) * 0.45
    return (skin + slap) * np.minimum(1.0, t / 0.003)


def synth_cmd_move(seed: int = 501) -> np.ndarray:
    rng = np.random.default_rng(seed)
    n = int(0.20 * SR)
    t = np.arange(n) / SR
    return synth_drum_hit(t, 138.0, 74.0, 0.055, rng)


def synth_cmd_attack(seed: int = 502) -> np.ndarray:
    rng = np.random.default_rng(seed)
    n = int(0.32 * SR)
    sig = np.zeros(n)
    for dt_s, g, f0 in [(0.0, 0.82, 132.0), (0.085, 1.0, 156.0)]:
        idx = int(dt_s * SR)
        ht = np.arange(n - idx) / SR
        sig[idx:] += synth_drum_hit(ht, f0, 68.0, 0.075, rng) * g
    return add_field_reverb(sig, 0.15)


def synth_cmd_formation(seed: int = 503) -> np.ndarray:
    rng = np.random.default_rng(seed)
    n = int(0.24 * SR)
    sig = np.zeros(n)
    for dt_s, g in [(0.0, 0.75), (0.055, 1.0)]:
        idx = int(dt_s * SR)
        m = n - idx
        ht = np.arange(m) / SR
        knock = fft_bandpass(rng.standard_normal(m), 260.0, 1100.0) * np.exp(-ht / 0.022) * 0.75
        body = np.sin(2.0 * np.pi * 210.0 * ht) * np.exp(-ht / 0.032) * 0.55
        sig[idx:] += (knock + body) * g
    return sig


def synth_brass_note(
    dur: float,
    freq_hz: float,
    rng: np.random.Generator,
    scoop_semitones: float = -0.8,
    attack_s: float = 0.11,
    release_s: float = 0.32,
) -> np.ndarray:
    """Warm medieval war-horn voice with gentle breath scoop and filtered brass harmonics."""
    n = int(dur * SR)
    t = np.arange(n) / SR
    scoop = 2.0 ** ((scoop_semitones * np.exp(-t / 0.08)) / 12.0)
    vib = 1.0 + 0.0055 * np.sin(2.0 * np.pi * 5.2 * t) * np.clip((t - 0.18) / 0.25, 0.0, 1.0)
    inst_f = freq_hz * scoop * vib
    phase = 2.0 * np.pi * np.cumsum(inst_f) / SR

    # Warm brass harmonic stack
    harm_weights = [(1, 1.0), (2, 0.68), (3, 0.42), (4, 0.22), (5, 0.10), (6, 0.04)]
    tone = np.zeros(n)
    for k, w in harm_weights:
        tone += np.sin(phase * k) * w
    breath = fft_bandpass(rng.standard_normal(n), freq_hz * 1.5, freq_hz * 5.5) * 0.10

    env = np.minimum(1.0, t / max(0.01, attack_s))
    rel_mask = np.clip((dur - t) / max(0.01, release_s), 0.0, 1.0) ** 1.4
    return (tone + breath) * env * rel_mask


def synth_horn_start(seed: int = 601) -> np.ndarray:
    rng = np.random.default_rng(seed)
    horn = synth_brass_note(1.45, 146.83, rng, scoop_semitones=-1.1, attack_s=0.14, release_s=0.40)
    # Subtle deep war-drum undertone at horn onset
    n = len(horn)
    t = np.arange(n) / SR
    drum = synth_drum_hit(t, 110.0, 56.0, 0.18, rng) * 0.42
    return add_field_reverb(horn + drum, 0.28)


def synth_horn_rally(seed: int = 602) -> np.ndarray:
    rng = np.random.default_rng(seed)
    n1 = synth_brass_note(0.42, 196.0, rng, scoop_semitones=-0.6, attack_s=0.07, release_s=0.14)
    n2 = synth_brass_note(0.85, 293.66, rng, scoop_semitones=-0.4, attack_s=0.07, release_s=0.30)
    overlap = int(0.08 * SR)
    out = np.zeros(len(n1) + len(n2) - overlap)
    out[:len(n1)] += n1 * 0.88
    out[len(n1) - overlap:] += n2
    return add_field_reverb(out, 0.26)


def synth_rout_drum(seed: int = 603) -> np.ndarray:
    rng = np.random.default_rng(seed)
    n = int(0.75 * SR)
    sig = np.zeros(n)
    for dt_s, f0, f1, g in [(0.0, 118.0, 62.0, 0.95), (0.17, 102.0, 54.0, 0.85), (0.36, 86.0, 46.0, 0.72)]:
        idx = int(dt_s * SR)
        ht = np.arange(n - idx) / SR
        sig[idx:] += synth_drum_hit(ht, f0, f1, 0.14, rng) * g
    return add_field_reverb(sig, 0.22)


def synth_battle_victory(seed: int = 701) -> np.ndarray:
    rng = np.random.default_rng(seed)
    # Dignified D5 medieval brass chord + deep kettledrums
    dur = 2.05
    n = int(dur * SR)
    sig = np.zeros(n)
    lead1 = synth_brass_note(0.48, 220.0, rng, -0.4, 0.07, 0.14)
    lead2 = synth_brass_note(1.62, 293.66, rng, -0.3, 0.09, 0.55)
    fifth = synth_brass_note(1.62, 146.83, rng, -0.2, 0.10, 0.55)
    sig[:len(lead1)] += lead1 * 0.75
    off = int(0.40 * SR)
    sig[off:off + len(lead2)] += lead2 * 0.80 + fifth * 0.65
    for dt_s, g in [(0.0, 0.55), (0.20, 0.60), (0.40, 0.95)]:
        idx = int(dt_s * SR)
        ht = np.arange(n - idx) / SR
        sig[idx:] += synth_drum_hit(ht, 112.0, 56.0, 0.20, rng) * g
    return add_field_reverb(sig, 0.32)


def synth_battle_defeat(seed: int = 702) -> np.ndarray:
    rng = np.random.default_rng(seed)
    dur = 1.95
    n = int(dur * SR)
    sig = np.zeros(n)
    h1 = synth_brass_note(0.60, 146.83, rng, -0.3, 0.10, 0.20)
    h2 = synth_brass_note(1.35, 110.0, rng, 0.5, 0.12, 0.50)
    sig[:len(h1)] += h1 * 0.80
    off = int(0.52 * SR)
    sig[off:off + len(h2)] += h2 * 0.85
    for dt_s, g in [(0.0, 0.55), (0.52, 0.80)]:
        idx = int(dt_s * SR)
        ht = np.arange(n - idx) / SR
        sig[idx:] += synth_drum_hit(ht, 88.0, 44.0, 0.26, rng) * g
    return add_field_reverb(sig, 0.32)


def synth_ui_click(seed: int = 801, pitch_scale: float = 1.0) -> np.ndarray:
    """Restrained, dry medieval oak-wood & leather tactile UI click (~75 ms, zero chime/tail)."""
    rng = np.random.default_rng(seed)
    dur = 0.075
    n = int(dur * SR)
    t = np.arange(n) / SR
    # Warm low-mid wooden tap (fast pitch drop, heavily damped, no metallic ring)
    f_body = (295.0 * np.exp(-t * 85.0) + 165.0) * pitch_scale
    ph_body = 2.0 * np.pi * np.cumsum(f_body) / SR
    env_body = np.exp(-t / 0.0105) * np.minimum(1.0, t / 0.0009)
    wood_body = np.sin(ph_body) * env_body * 0.72
    wood_mode2 = np.sin(2.0 * np.pi * (620.0 * pitch_scale) * t) * np.exp(-t / 0.0055) * 0.24
    # Crisp, dry parchment/leather contact transient right at onset
    snap_noise = fft_bandpass(rng.standard_normal(n), 850.0, 2600.0)
    snap_env = np.exp(-t / 0.0032) * np.minimum(1.0, t / 0.0006)
    tactile_snap = snap_noise * snap_env * 0.55
    sig = wood_body + wood_mode2 + tactile_snap
    sig = fft_bandpass(sig, 95.0, 3800.0)
    # Smooth tail fade to exact zero so rapid clicks never pop
    fade_n = int(0.012 * SR)
    sig[-fade_n:] *= np.linspace(1.0, 0.0, fade_n)
    return sig


def main() -> None:
    import sys

    ui_assets = {
        "ui_click_01.wav": (synth_ui_click(801, 1.00), 0.68),
        "ui_click_02.wav": (synth_ui_click(802, 0.94), 0.68),
    }
    if "--only-ui" in sys.argv[1:]:
        for fname, (samples, peak) in ui_assets.items():
            save_wav(fname, samples, peak=peak)
        print(f"Generated {len(ui_assets)} UI WAV assets in {OUT_DIR}")
        return

    assets = {
        "amb_wind_field.wav": (synth_wind(101, 160.0, 560.0), 0.45),
        "amb_wind_snow.wav": (synth_wind(102, 130.0, 480.0, whistle_hz=640.0), 0.48),
        "amb_wind_desert.wav": (synth_wind(103, 220.0, 1350.0, whistle_hz=480.0), 0.44),
        "loop_hooves.wav": (synth_hooves_loop(104), 0.65),
        "melee_steel_01.wav": (synth_melee_steel(201, 1.00), 0.78),
        "melee_steel_02.wav": (synth_melee_steel(202, 0.88), 0.78),
        "melee_shield_01.wav": (synth_melee_shield(211, 1.00), 0.82),
        "melee_shield_02.wav": (synth_melee_shield(212, 0.90), 0.82),
        "ranged_bow_01.wav": (synth_bow(301, 1.00), 0.76),
        "ranged_bow_02.wav": (synth_bow(302, 0.92), 0.76),
        "ranged_crossbow.wav": (synth_crossbow(305), 0.80),
        "ranged_throw.wav": (synth_throw(310), 0.76),
        "charge_impact.wav": (synth_charge_impact(401), 0.86),
        "ladder_raise.wav": (synth_ladder_raise(415), 0.84),
        "cmd_move.wav": (synth_cmd_move(501), 0.72),
        "cmd_attack.wav": (synth_cmd_attack(502), 0.78),
        "cmd_formation.wav": (synth_cmd_formation(503), 0.74),
        "horn_start.wav": (synth_horn_start(601), 0.80),
        "horn_rally.wav": (synth_horn_rally(602), 0.78),
        "rout_drum.wav": (synth_rout_drum(603), 0.80),
        "battle_victory.wav": (synth_battle_victory(701), 0.82),
        "battle_defeat.wav": (synth_battle_defeat(702), 0.80),
        **ui_assets,
    }
    for fname, (samples, peak) in assets.items():
        save_wav(fname, samples, peak=peak)
    print(f"Generated {len(assets)} medieval WAV assets in {OUT_DIR}")


if __name__ == "__main__":
    main()
