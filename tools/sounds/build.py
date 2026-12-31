"""Cuts the game's sounds out of field recordings: python tools/sounds/build.py SOURCES OUT

tools/sounds/pack.gd then packs OUT into assets/sounds.

SOURCES holds clones of github.com/buddingmonkey/FreeFirearmsSFXLibrary as "fa" and of
github.com/zuujis-cc0/opengameart-sound-effect-N as "z-N" (5 GB, so they are not in this repository). Every
recording used is CC0; THIRD-PARTY-NOTICES.md lists them. Needs numpy, scipy and ffmpeg.

A gunshot outdoors is far louder at its peak than its echo, more than speakers can show. `squeeze` brings
the quiet part up, as the ear and every film mix do. A big blast is a small one slowed down: by the
Hopkinson-Cranz law the pressure wave of a charge W times as heavy lasts W^(1/3) times as long.
"""

import subprocess
import sys
from pathlib import Path

import numpy as np
from scipy.io import wavfile
from scipy.signal import butter, resample_poly, sosfilt, sosfiltfilt

HI = 96000  # the firearm library's own rate; slowed-down shots need it
RATE = 48000
GUNS = "fa/Master Tracks/"
MUD = "z-10/25-cc0-mud-sfx/25-CC0-mud-sfx/mud_%02d.ogg"
WALK = "z-11/fantozzis-footsteps-grasssand-stone/Fantozzi-footsteps/Fantozzi-footsteps/flac/Fantozzi-%s.flac"
CLOTH = "z-11/footsteps-leather-cloth-armor/footsteps/footsteps/step_%s.ogg"
HIT = "z-11/impact/qubodupImpact/qubodupImpact/qubodupImpact%s.flac"
CLINK = "z-9/metal-impact-sounds/%s.wav"
PAPER = "z-9/various-paper-sound-effects/sounds_6/WAV/Paper %s.wav"
WOOD = "z-12/35-wooden-crackshitsdestructions/independent_nu_ljudbank-wood_crack_hit_destruction/wood_impact/%s.mp3.flac"

SRC = Path(sys.argv[1])
OUT = Path(sys.argv[2])
rng = np.random.default_rng(1944)
_cache: dict = {}


def load(path: str) -> np.ndarray:
    """The recording at 96 kHz, two channels."""
    if path not in _cache:
        raw = subprocess.run(["ffmpeg", "-v", "error", "-i", str(SRC / path), "-ac", "2", "-ar", str(HI), "-f", "f32le", "-"], capture_output=True, check=True).stdout
        _cache[path] = np.frombuffer(raw, np.float32).reshape(-1, 2).astype(np.float64)
    return _cache[path]


def cut(path: str, at: float, seconds: float) -> np.ndarray:
    x = load(path)
    a = max(0, int(at * HI))
    piece = x[a:a + int(seconds * HI)].copy()
    short = int(seconds * HI) - len(piece)
    return np.pad(piece, ((0, short), (0, 0))) if short > 0 else piece


def mono(x: np.ndarray) -> np.ndarray:
    return x.mean(1) if x.ndim == 2 else x


def band(x: np.ndarray, low: float = 0.0, high: float = 0.0, order: int = 2, rate: int = HI) -> np.ndarray:
    if low > 0.0:
        x = sosfilt(butter(order, low, "highpass", fs=rate, output="sos"), x, axis=0)
    if high > 0.0:
        x = sosfilt(butter(order, high, "lowpass", fs=rate, output="sos"), x, axis=0)
    return x


def bright(x: np.ndarray, db: float, above: float = 3000.0) -> np.ndarray:
    """Lifts the sharp, airy part of a bang that the squeezing dulls. The tail is left alone: only hiss is there."""
    t = np.arange(len(x)) / HI
    much = (10.0 ** (db / 20.0) - 1.0) * (1.0 - 0.75 * np.clip((t - 0.15) / 0.6, 0.0, 1.0))
    return x + band(x, above, 20000.0, 1) * (much[:, None] if x.ndim == 2 else much)


def slow(x: np.ndarray, times: float) -> np.ndarray:
    """Plays it `times` as slowly, so everything in it is that much lower and longer."""
    return resample_poly(x, int(round(times * 20)), 20, axis=0)


def thump(x: np.ndarray, times: float = 3.0, seconds: float = 0.16) -> np.ndarray:
    """The push in the chest: the blast itself, slowed until it lies at 45 to 150 Hz. Microphones near a muzzle
    hardly catch it. Driven hard, so that its overtones carry it on speakers too small for the note itself."""
    low = band(slow(band(mono(x), 40.0, 900.0)[:int(0.09 * HI)], times), 42.0, 150.0)[:int(seconds * HI)]
    low = band(np.tanh(low / np.abs(low).max() * 2.5), 40.0, 330.0)
    return fade(low / np.abs(low).max(), 0.0005, len(low) / HI * 0.7)


def fade(x: np.ndarray, head: float, tail: float, rate: int = HI) -> np.ndarray:
    x = x.copy()
    a, b = max(1, int(head * rate)), max(1, int(tail * rate))
    up, down = np.sin(np.linspace(0, np.pi / 2, a)) ** 2, np.cos(np.linspace(0, np.pi / 2, b)) ** 2
    shape = (slice(None), None) if x.ndim == 2 else slice(None)
    x[:a] *= up[shape]
    x[-b:] *= down[shape]
    return x


def loudness(x: np.ndarray, attack: float = 0.0006, release: float = 0.045) -> np.ndarray:
    """How loud it is from moment to moment: rises at once, falls slowly."""
    level = np.abs(x).max(1) if x.ndim == 2 else np.abs(x)
    n = max(1, int(attack * HI))
    level = np.pad(level, (0, -len(level) % n)).reshape(-1, n).max(1)
    keep = np.exp(-n / HI / release)
    out = np.empty_like(level)
    now = 0.0
    for i, v in enumerate(level):
        now = max(v, now * keep)
        out[i] = now
    return np.interp(np.arange(len(x)), np.arange(len(out)) * n, out)


def squeeze(x: np.ndarray, power: float, most_db: float) -> np.ndarray:
    x = x / np.abs(x).max()
    gain = np.minimum(np.maximum(loudness(x), 1e-6) ** (power - 1.0), 10.0 ** (most_db / 20.0))
    return x * (gain[:, None] if x.ndim == 2 else gain)


def shape(x: np.ndarray, curve: list, most_db: float = 36.0, strength: float = 0.95) -> np.ndarray:
    """Lifts what follows the bang toward `curve`, [seconds, dB below the peak]. Only what was recorded is
    lifted: ground, trees and hills are in it, but 30 to 50 dB under a peak no speaker can reproduce."""
    x = x / np.abs(x).max()
    power = (x ** 2).mean(1) if x.ndim == 2 else x ** 2
    n = int(0.002 * HI)
    steps = np.pad(power, (0, -len(power) % n)).reshape(-1, n).mean(1)
    for wide in (7, 9):
        steps = np.convolve(np.pad(steps, wide // 2, "edge"), np.hanning(wide + 2)[1:-1] / np.hanning(wide + 2).sum(), "valid")
    at = (np.arange(len(steps)) + 0.5) * 0.002
    want = np.interp(at, [p[0] for p in curve], [p[1] for p in curve])
    lift = np.clip(want - 10.0 * np.log10(steps + 1e-12), 0.0, most_db) * strength * np.clip((at - 0.003) / 0.008, 0.0, 1.0)
    gain = 10.0 ** (np.interp(np.arange(len(x)) / HI, at, lift) / 20.0)
    return x * (gain[:, None] if x.ndim == 2 else gain)


# assumption: how a shot dies away at the shooter's ear, at a few dozen metres and across the fields
AT_EAR = [(0.0, -3.0), (0.012, -9.0), (0.04, -14.0), (0.12, -18.0), (0.3, -23.0), (0.7, -31.0), (1.4, -44.0), (2.3, -62.0)]
AT_FIELD = [(0.0, -3.0), (0.012, -11.0), (0.04, -17.0), (0.12, -19.0), (0.3, -23.0), (0.7, -30.0), (1.4, -42.0), (2.3, -60.0)]
AT_FAR = [(0.0, -6.0), (0.012, -10.0), (0.04, -14.0), (0.12, -13.0), (0.3, -16.0), (0.7, -23.0), (1.4, -35.0), (2.3, -55.0)]


def drive(x: np.ndarray, db: float) -> np.ndarray:
    return np.tanh(x / np.abs(x).max() * 10.0 ** (db / 20.0))


def add(into: np.ndarray, x: np.ndarray, at: float, gain: float = 1.0) -> np.ndarray:
    a = int(at * HI)
    n = min(len(x), len(into) - a)
    if n > 0:
        into[a:a + n] += x[:n] * gain
    return into


def save(name: str, takes: list, peak: float = 0.95) -> None:
    for i, x in enumerate(takes):
        y = resample_poly(x, RATE, HI, axis=0)
        y = y / np.abs(y).max() * peak if peak > 0.0 else y * 0.8  # 0: they are even already
        wavfile.write(OUT / f"{name}_{i + 1}.wav", RATE, np.round(np.clip(y, -1.0, 1.0) * 32767).astype(np.int16))


# ---------------------------------------------------------------- small arms

# name: (folder, microphones behind the shooter, beside the muzzle, and some way in front), each a list of
# [recording, second at which each shot begins]. The front ones hear the bullet's crack first.
ARMS = {
    "rifle_west": ("AR-15", [("D_27", [.50, 4.79, 10.16]), ("D_29", [.63, 5.58])], [("D_31", [.50, 7.17, 12.55]), ("D_32", [.70, 5.65])],
                   [("D_23", [.52, 3.61]), ("D_24", [.55, 3.94]), ("D_26", [.42])]),
    "rifle_east": ("AK-47", [("C_39", [.54, 3.77, 7.27]), ("C_42", [.73, 3.90])], [("C_25", [.80, 4.03, 7.53]), ("C_28", [1.09, 4.26])],
                   [("C_31", [.36, 4.42]), ("C_23", [1.02]), ("C_37", [.66]), ("C_17", [.34])]),
    "marksman_west": ("Tikka", [("W_26", [.85, 8.94]), ("W_28", [.73, 11.68])], [("W_27", [.74, 8.83]), ("W_29", [.58, 11.53])],
                      [("W_22", [.71, 9.58]), ("W_24", [.76, 7.41])]),
    "marksman_east": ("Mosin Nagant", [("M_20", [1.84, 10.61, 18.73]), ("M_22", [1.18])], [("M_19", [2.38, 11.15, 19.27]), ("M_21", [1.03])],
                      [("M_24", [.79, 9.70, 18.45]), ("M_26", [2.11])]),
    "pistol_west": ("Walther PPQ", [("X_38", [.91, 6.29, 10.51]), ("X_40", [1.76])], [("X_39", [1.41, 6.44, 10.66]), ("X_41", [1.01])],
                    [("X_30", [1.38]), ("X_31", [1.08, 5.24]), ("X_33", [.93])]),
    "pistol_east": ("Bersa", [("F_44", [.53, 5.97]), ("F_45", [.48, 4.56])], [("F_46", [.47, 5.91]), ("F_47", [.33, 4.41])],
                    [("F_40", [.34, 6.88]), ("F_42", [.33, 6.86])]),
    # assumption: no free recording of a light machine gun was found, so a rifle of its own stands in for each
    "lmg_west": ("1917", [("B_17", [1.49, 6.31]), ("B_18", [2.42, 8.92])], [("B_23", [1.05, 4.64]), ("B_24", [1.31, 6.73])],
                 [("B_15", [.56, 9.30]), ("B_16", [1.63])]),
    "lmg_east": ("SKS", [("U_13", [2.36, 8.52, 17.01]), ("U_15", [1.72, 4.90, 8.35])], [("U_12", [2.39, 11.43, 17.56]), ("U_14", [3.58, 6.76, 10.21])],
                 [("U_16", [1.93, 14.71, 20.61]), ("U_18", [12.84])]),
}
BODY, LONG = 0.42, 2.3  # seconds of bang and of echo


def shots(folder: str, tracks: list, seconds: float) -> list:
    """Every shot in these recordings, each beginning 1.5 ms before the blast itself."""
    out = []
    for name, starts in tracks:
        path = f"{GUNS}{folder}/{name}.wav"
        for s in starts:
            near = np.abs(cut(path, s - 0.004, 0.075)).max(1)
            blast = len(near) - 1
            for i in range(0, len(near)):  # the loudest swing within 3 ms carries on; the crack before it does not
                if near[i] > 0.5 * near.max() and near[i:i + int(0.004 * HI)].sum() > 0.45 * max(near[k:k + int(0.004 * HI)].sum() for k in range(0, len(near), 96)):
                    blast = i
                    break
            out.append(cut(path, s - 0.004 + blast / HI - 0.0015, seconds))
    return out


def split(x: np.ndarray) -> tuple:
    """The bang and the echo apart, so that a burst can bang many times and echo once."""
    a, b = int(0.10 * HI), int(0.34 * HI)
    t = np.clip((np.arange(len(x)) - a) / (b - a), 0.0, 1.0)
    w = np.cos(t * np.pi / 2) ** 2
    w = w[:, None] if x.ndim == 2 else w
    return (x * w)[:int(BODY * HI)], fade(x * (1.0 - w), 0.001, 0.8)


# The guns kept as they were recorded, with their own working parts in each shot: what makes one gun sound
# unlike another is its timbre, and a shared shape, drive and thump flatten it. name: [working-part takes]
NATURAL = {
    "rifle_west": [("AR-15/D_12", .29), ("AR-15/D_13", .33), ("AR-15/D_13", 1.18), ("AR-15/D_11", .39)],
    "rifle_east": [("AK-47/C_13", .13), ("AK-47/C_1", .26), ("AK-47/C_1", .87)],
    "lmg_west": [("1917/B_5", .94), ("1917/B_14", 1.32)],
    "lmg_east": [("SKS/U_4", 1.74), ("SKS/U_2", 3.30)],
    "marksman_west": [("Tikka/W_12", .30), ("Tikka/W_10", .30)],
    "marksman_east": [("SKS/U_5", 1.17), ("SKS/U_6", .88)],
    "pistol_west": [("Walther PPQ/X_16", .89), ("Walther PPQ/X_17", 1.14)],
    "pistol_east": [("Bersa/F_17", .98), ("Bersa/F_9", 1.89)],
}


def lift(x: np.ndarray, db: float) -> np.ndarray:
    """Louder by `db`, only the sharpest points rounded off. Below 0.7 of full nothing is touched."""
    x = x / np.abs(x).max() * 10.0 ** (db / 20.0)
    a = np.abs(x)
    return np.sign(x) * np.where(a < 0.7, a, 0.7 + 0.3 * np.tanh((a - 0.7) / 0.3))


def weigh(x: np.ndarray) -> tuple:
    """(weight below 200 Hz, sharpness) of the first twelfth of a second, as the game's tests measure them."""
    y = resample_poly(mono(x)[:int(0.09 * HI)], RATE, HI)[:4000]
    k = 1.0 - np.exp(-2.0 * np.pi * 200.0 / RATE)
    under = np.empty_like(y)
    now = 0.0
    for i, v in enumerate(y):
        now += k * (v - now)
        under[i] = now
    rest = y - under
    middle = float((rest ** 2).sum()) + 1e-12
    return float((under ** 2).sum()) / middle, float((np.diff(rest, prepend=0.0) ** 2).sum()) / middle


def tone(x: np.ndarray) -> np.ndarray:
    """A plain tone control and level: filters and nothing else, so each gun stays itself. It is turned only as
    far as this gun needs to have the weight and edge the game asks of every shot."""
    squared = lift(x, 8.0)
    low, high = 1.0, 0.0
    for _ in range(14):
        y = squared + low * band(squared, 0.0, 200.0, 1) + high * band(squared, 3000.0, 0.0, 1)  # after the lift, so that nothing clips it away
        y = fade(y / np.abs(y).max() * 0.98, 0.0002, 0.5)
        deep, sharp = weigh(y)
        if deep >= 0.46 and sharp >= 0.075:  # a margin over the tests, which hear it packed and at 44.1 kHz
            break
        low *= 1.35 if deep < 0.46 else 1.0
        high = high * 1.4 + 0.4 if sharp < 0.075 else high
    return y


def natural(name: str, folder: str, behind: list, front: list) -> None:
    own, own_echo, bangs, near_echo, far = [], [], [], [], []
    works = [pick(f"{GUNS}{t}.wav", 0.22, 150.0, 0.0, at) for t, at in NATURAL[name]]
    for i, x in enumerate(shots(folder, behind, LONG)):
        x = tone(band(x, 30.0))
        add(x, works[i % len(works)][:, None].repeat(2, 1), 0.022, 0.30)  # assumption: the bolt, by ear
        bang, echo = split(x)
        own.append(bang)
        own_echo.append(echo)
    for f in shots(folder, front, LONG):
        x = tone(band(mono(f), 30.0))
        bang, echo = split(x)
        bangs.append(bang)
        near_echo.append(echo)
        far.append(fade(band(x, 40.0, 8000.0, 1), 0.004, 0.9))
    scale = max(np.abs(x).max() for x in own)
    save(f"{name}_own", own)
    save(f"{name}_own_echo", own_echo[:3], 0.95 * float(np.mean([np.abs(x).max() for x in own_echo])) / scale)
    save(f"{name}_near_echo", near_echo[:3], 0.95 * float(np.mean([np.abs(x).max() for x in near_echo])))
    if name.startswith("rifle"):  # the country map plays whole shots, near and far
        save(f"{name}_near", bangs)
        save(f"{name}_far", far[:3], 0.9)
    parts = [[], [], []]
    for x in bangs:
        x = x / np.abs(x).max() * 1.15
        under = [sosfiltfilt(butter(2, f, "lowpass", fs=HI, output="sos"), x) for f in (160.0, 1800.0)]
        for into, y in zip(parts, (under[0], under[1] - under[0], x - under[1])):
            into.append(y)
    for part_name, takes in zip(("low", "mid", "high"), parts):
        save(f"{name}_{part_name}", takes, 0.0)


def small_arms() -> None:
    for name, (folder, behind, beside, front) in ARMS.items():
        if name in NATURAL:
            natural(name, folder, behind, front)
            continue
        own, own_echo, bangs, near_echo, far = [], [], [], [], []
        seconds = LONG
        for b, m in zip(shots(folder, behind, seconds), shots(folder, beside, seconds)):
            dry = 4.0 if "pistol" in name else 0.0  # a small charge wakes less of the land
            x = shape(band(b, 30.0), [(t, db - dry * min(1.0, t / 0.04)) for t, db in AT_EAR])
            punch = squeeze(band(mono(m), 45.0, 18000.0), 0.75, 10.0)
            weight = squeeze(band(slow(band(mono(m), 40.0, 1200.0)[:int(0.1 * HI)], 2.2), 40.0, 500.0), 0.7, 10.0)
            x[:len(weight)] += fade(weight, 0.0005, 0.12)[:, None] * 0.5
            x = bright(x + 0.4 * punch[:, None], 9.0)
            x = x / np.abs(x).max()
            low = thump(m, 2.6 if "pistol" in name else (3.6 if "lmg" in name else 3.2))
            x[:len(low)] += low[:, None] * (0.7 if "pistol" in name else (0.8 if "lmg" in name else 0.62))
            x = drive(x, 5.0)
            bang, echo = split(x)
            own.append(bang)
            own_echo.append(echo)
        for f in shots(folder, front, seconds):
            x = band(mono(f), 35.0)
            low = thump(x, 3.0)
            z = bright(shape(x, AT_FIELD), 9.0)
            z = z / np.abs(z).max()
            z[:len(low)] += low * (0.35 if "pistol" in name else 0.42)
            bang, echo = split(drive(z, 4.0))
            bangs.append(bang)
            near_echo.append(echo)
            # Far off, the blast has spread out and the land's answer is nearly as loud
            y = bright(shape(x, AT_FAR), 7.0)
            low = thump(x, 3.6, 0.3)
            y[:len(low)] += low * 0.42 * np.abs(y).max()
            far.append(fade(band(y, 40.0, 8000.0, 1), 0.004, 0.9))
        scale = max(np.abs(x).max() for x in own)
        save(f"{name}_own", own)
        save(f"{name}_own_echo", own_echo[:3], 0.95 * float(np.mean([np.abs(x).max() for x in own_echo])) / scale)
        save(f"{name}_near_echo", near_echo[:3], 0.95 * float(np.mean([np.abs(x).max() for x in near_echo])))
        if name.startswith("rifle"):  # the country map plays whole shots, near and far
            save(f"{name}_near", bangs)
            save(f"{name}_far", far[:3], 0.9)
        # The bang in three parts that add up to it again, so that the game can weigh them for every shot
        parts = [[], [], []]
        for x in bangs:
            x = x / np.abs(x).max() * 1.15  # saved at 0.8 of this
            under = [sosfiltfilt(butter(2, f, "lowpass", fs=HI, output="sos"), x) for f in (160.0, 1800.0)]
            for into, y in zip(parts, (under[0], under[1] - under[0], x - under[1])):
                into.append(y)
        for part, takes in zip(("low", "mid", "high"), parts):
            save(f"{name}_{part}", takes, 0.0)


def older_game() -> None:
    """The first game sends a whole burst as one sound. These are real bursts of three and four."""
    whole = [fade(drive(shape(band(mono(x), 35.0), AT_FIELD), 5.0), 0.0005, 0.8) for x in shots("Mosin Nagant", ARMS["marksman_east"][3], LONG)]
    save("rifle", whole)
    curve = [(0.0, -3.0), (0.30, -9.0), (0.42, -18.0), (0.7, -24.0), (1.2, -31.0), (2.0, -46.0), (2.8, -62.0)]
    save("mg_burst", [fade(drive(shape(band(mono(cut(f"{GUNS}AK-47/{n}.wav", at, 2.8)), 35.0), curve), 5.0), 0.0005, 0.8) for n, at in [("C_33", 2.33), ("C_33", 7.61), ("C_34", .735), ("C_34", 5.165)]])


def cracks() -> None:
    """The bullet's own shock wave, recorded in front of the rifle before the blast got there."""
    out = []
    for path, s, gap in [("AR-15/D_25", .74, .0145), ("AR-15/D_25", 4.22, .0145), ("AR-15/D_26", .42, .0145), ("AR-15/D_26", 3.64, .0145),
                         ("Tikka/W_23", .92, .0130), ("AK-47/C_17", .34, .0110), ("Mosin Nagant/M_24", .79, .0140), ("Mosin Nagant/M_24", 9.70, .0140)]:
        path = f"{GUNS}{path}.wav"
        near = np.abs(cut(path, s - 0.004, 0.02)).max(1)
        s += -0.004 + int(np.argmax(near > 0.10 * near.max())) / HI - 0.0008
        snap = fade(squeeze(band(mono(cut(path, s, gap)), 250.0), 0.62, 16.0), 0.0002, 0.006)
        x = np.zeros(int(0.55 * HI))
        add(x, drive(snap, 5.0), 0.0)
        gap_fill = band(mono(cut(path, s + gap + 0.05, 0.12)), 900.0, 11000.0)
        add(x, fade(gap_fill / np.abs(gap_fill).max(), 0.004, 0.09), 0.004, 0.22)
        # What the woods send back of it: the same recording's echo, thinned to the crack's own pitch
        wash = band(mono(cut(path, s + 0.09, 0.5)), 900.0, 9000.0)
        add(x, fade(wash / np.abs(wash).max(), 0.02, 0.35), 0.03, 0.12)
        out.append(x)
    save("crack", out)
    save("crack_burst", [mixed(*[[out[(i * 3 + k) % 8], 0.092 * k, 0.8 + 0.2 * rng.random()] for k in range(3 + i % 2)]) for i in range(3)])  # the AK-47 fires every 92 ms


# ---------------------------------------------------------------- blasts

def blast(kind: str, take: int, times: float, seconds: float, earth: float, echo: float) -> np.ndarray:
    folder, _, beside, front = ARMS[["rifle_east", "marksman_east", "marksman_west"][take % 3]]
    x = np.zeros(int(seconds * HI))
    charge = band(mono(shots(folder, beside, 0.5)[take % 3]), 30.0)
    wave = slow(charge, times)[:len(x)]
    add(x, drive(squeeze(wave, 0.62, 16.0), 9.0), 0.0)
    crisp = mono(shots(folder, beside, 0.4)[(take + 1) % 3])  # the first instant is as sharp as any shot
    add(x, bright(squeeze(band(slow(crisp, 1.0 + times * 0.05), 400.0), 0.7, 12.0), 6.0), 0.0, 0.7)
    ground = slow(mono(shots(folder, front, 2.3)[take % 2]), min(2.6, 1.0 + times * 0.17))
    ground = squeeze(band(ground, 28.0, 6000.0 / (times / 4.5) ** 0.5, 1), 0.45, 26.0)
    add(x, fade(ground, 0.05, 0.3), 0.012, echo)
    big = (times / 4.4) ** 0.6
    x = shape(x, [(0.0, -3.0), (0.03 * big, -7.0), (0.12 * big, -12.0), (0.35 * big, -18.0), (0.9 * big, -26.0), (2.0 * big, -40.0), (3.4 * big, -62.0)], 30.0)
    low = thump(charge, times * 0.8, 0.12 * times)
    add(x, low, 0.0, 0.9)
    x = drive(x, 4.0)
    if earth > 0.0:  # what it threw up comes down again
        for _ in range(int(34 * earth)):
            at = 0.10 + rng.gamma(2.2, 0.20 * (times / 4.5) ** 0.35)
            clod = band(mono(cut(MUD % rng.choice([2, 4, 5, 7, 9, 16, 19]), 0.03, 0.4)), 150.0, rng.uniform(4000.0, 14000.0))
            clod = slow(clod / np.abs(clod).max(), rng.uniform(0.8, 1.5))
            add(x, fade(clod, 0.002, 0.1), at, earth * rng.uniform(0.03, 0.17) * np.exp(-at * 0.9))
    return fade(band(x, 24.0), 0.0002, seconds * 0.4)


def blasts() -> None:
    # Slowed by the cube root of charge over the 1.6 to 3.2 g of powder in a rifle round:
    # 180 g in a hand grenade, 700 g in an 81 mm bomb, 2.2 kg in a 105 mm shell, 1 kg of propellant behind it
    save("grenade_impact", [blast("grenade", i, 4.4, 3.4, 1.0, 0.50) for i in range(4)])
    save("81mm_impact", [blast("mortar", i, 6.6, 4.0, 1.0, 0.55) for i in range(3)])
    save("105mm_impact", [blast("shell", i, 9.6, 5.0, 1.0, 0.60) for i in range(3)])
    save("105mm_muzzle", [blast("gun", i, 7.6, 4.2, 0.0, 0.75) for i in range(3)])
    save("launcher", [blast("tube", i, 3.0, 2.0, 0.0, 0.45) for i in range(2)])
    far = []
    for i in range(4):
        x = blast("guns far off", i, 11.0, 5.0, 0.0, 1.5)
        far.append(fade(band(squeeze(x, 0.6, 14.0), 26.0, 260.0, 1), 0.09, 2.2))
    save("distant_artillery", far, 0.9)
    # A whole fight some way off: real shots and bursts, none of them close
    fights = []
    single = shots("AK-47", ARMS["rifle_east"][3], 2.3) + shots("AR-15", ARMS["rifle_west"][3], 2.3)
    bursts = [cut(f"{GUNS}AK-47/{n}.wav", at, 2.4) for n, at in [("C_20", 1.11), ("C_20", 5.53), ("C_21", .86), ("C_22", .96)]]
    for i in range(5):
        x = np.zeros(int(6.0 * HI))
        t = 0.05
        while t < 3.6:
            shot = bursts[rng.integers(len(bursts))] if rng.random() < 0.45 else single[rng.integers(len(single))]
            y = squeeze(band(bright(mono(shot), 4.0), 40.0, 4500.0, 1), 0.45, 26.0)
            loud = rng.uniform(0.15, 0.7)
            add(x, fade(slow(y, rng.uniform(0.95, 1.12)), 0.004, 0.8), t, loud)
            add(x, thump(mono(shot), 3.6, 0.3), t, loud * 0.5)
            t += rng.gamma(1.6, 0.32)
        fights.append(fade(x, 0.01, 1.6))
    save("distant_battle", fights, 0.85)


# ---------------------------------------------------------------- what bullets hit, and boots

def pick(path: str, seconds: float, low: float = 0.0, high: float = 0.0, at: float = 0.0, times: float = 1.0) -> np.ndarray:
    x = band(mono(cut(path, at, seconds)), low, high)
    level = np.abs(x)
    start = max(0, int(np.argmax(level > 0.12 * level.max())) - int(0.002 * HI))
    x = slow(x[start:], times)
    return fade(x / np.abs(x).max(), 0.001, min(0.08, len(x) / HI * 0.35))


def mixed(*layers) -> np.ndarray:
    """[sound, when, how loud] on top of each other."""
    x = np.zeros(int(max(len(s) / HI + at for s, at, _ in layers) * HI) + 1)
    for s, at, gain in layers:
        add(x, s, at, gain)
    return x


def ears_and_debris() -> None:
    """Ringing ears after something too loud, and what comes down or breaks off after a hit."""
    # assumption: two close high tones that beat, coming up fast and dying away to nothing within five seconds
    t = np.arange(int(5.0 * HI)) / HI
    env = np.minimum(1.0, t / 0.06) * np.exp(-t / 1.3) * np.clip((5.0 - t) / 1.5, 0.0, 1.0)
    save("ringing", [env * (np.sin(2 * np.pi * f * t) + 0.5 * np.sin(2 * np.pi * (f + 7.0) * t) + 0.18 * np.sin(2 * np.pi * 1.47 * f * t) * np.exp(-t / 0.5)) for f in (3950.0, 4420.0)], 0.6)

    def fall(piece: list, count: int, spread: float, seed: int) -> np.ndarray:
        r = np.random.default_rng(seed)
        x = np.zeros(int((spread + 0.5) * HI))
        for _ in range(count):
            y = slow(piece[r.integers(len(piece))], r.uniform(0.7, 1.5))
            add(x, fade(y / np.abs(y).max(), 0.002, min(0.08, len(y) / HI * 0.5)), r.uniform(0.0, 1.0) ** 1.5 * spread, r.uniform(0.15, 0.9))
        return x
    clods = [pick(MUD % n, 0.3, 150.0, 9000.0) for n in (2, 4, 5, 7, 9, 16, 19)]
    chips = [pick("z-9/breaking-rock/rock_break_0.ogg", 0.25, 500.0), pick(HIT % "Stone", 0.2, 600.0), pick(CLINK % "thud2", 0.2, 800.0)]
    splinters = [pick(WOOD % n, 0.3, 300.0) for n in ("crack06", "crack07", "crack09")]
    for name, piece, count, spread in (("earth", clods, 16, 0.9), ("stone", chips, 11, 0.7), ("wood", splinters, 7, 0.45)):
        save(f"debris_{name}", [fall(piece, count, spread, 70 + i) for i in range(3)], 0.8)


def impacts() -> None:
    thud = [pick(CLINK % n, 0.4, 0.0, 1500.0) for n in ("thud2", "thud3")]
    thud = [x + np.pad(thump(x, 1.6, 0.12), (0, len(x)))[:len(x)] * 0.7 for x in thud]
    mud = [pick(MUD % n, 0.6, 120.0) for n in (2, 4, 5, 7, 9, 19)]
    stone, rock = pick(HIT % "Stone", 0.4), pick("z-9/breaking-rock/rock_break_0.ogg", 0.4, 200.0)
    save("hit_earth", [drive(mixed([slow(thud[i % 2], 0.7), 0.0, 0.9], [slow(mud[i], 0.75), 0.004, 0.7], [slow(mud[(i + 2) % 6], 0.9), 0.11, 0.16]), 5.0) for i in range(6)])
    save("hit_stone", [drive(mixed([slow(stone, v), 0.0, 1.0], [slow(rock, 0.6 * v), 0.003, 0.55], [pick(CLINK % "clink2", 0.2, 2500.0, 0.0, 0.0, 0.5 * v), 0.05 + 0.05 * v, 0.07], [slow(rock, 0.45 * v), 0.16 * v, 0.10]), 5.0) for v in (0.55, 0.65, 0.75, 0.85, 1.0)])
    wood = pick(HIT % "Wood", 0.4)
    save("hit_wood", [drive(mixed([slow(wood, v), 0.0, 1.0], [slow(pick(WOOD % n, 0.5, 300.0), 0.8), 0.004, 0.5]), 4.0) for v, n in ((0.6, "crack06"), (0.72, "crack07"), (0.85, "crack09"), (1.0, "crack06"))])
    save("hit_body", [drive(mixed([pick(HIT % n, 0.25, 0.0, 6000.0, 0.0, v), 0.0, 0.8], [slow(thud[i % 2], 0.8), 0.0, 0.8]), 4.0) for i, (n, v) in enumerate((("Meat01", 0.8), ("Meat02", 0.8), ("Meat01", 1.0), ("Meat02", 1.05)))])
    save("hit_steel", [pick(CLINK % n, 0.3, 200.0, 0.0, 0.0, v) for n, v in (("clink1_0", 0.8), ("clink2", 0.8), ("clink3", 0.8))])


def even(takes: list, level: float) -> list:
    """The same loudness for each, so that no step stands out; the few sharpest points are rounded off."""
    out = []
    for x in takes:
        n = int(0.05 * HI)
        loud = np.sqrt(np.convolve(x ** 2, np.ones(n) / n, "same").max())
        out.append(np.tanh(x / loud * level))
    top = max(np.abs(x).max() for x in out)
    return [x / top for x in out]


def boots() -> None:
    """A boot, the ground under it and now and then a strap."""
    heel = [band(mono(cut(CLOTH % n, 0.0, 0.25)), 60.0) for n in ("lth1", "lth2", "lth4", "cloth1", "cloth2", "cloth3")]
    heel = [fade(x / np.abs(x).max(), 0.001, 0.05) for x in heel]
    sand = [pick(WALK % n, 0.45, 90.0, 15000.0) for n in ("SandL1", "SandR1", "SandL2", "SandR2", "SandL3", "SandR3")]
    stone = [pick(WALK % n, 0.4, 70.0) for n in ("StoneL1", "StoneR1", "StoneL2", "StoneR2", "StoneL3", "StoneR3")]
    wet = [pick(MUD % n, 0.5, 80.0, 13000.0) for n in (2, 4, 5, 7, 14, 16)]
    save("step_field", even([mixed([squeeze(sand[i], 0.8, 8.0), 0.004, 1.0], [heel[i], 0.0, 0.45]) for i in range(6)], 0.35), 0.0)
    save("step_road", even([mixed([squeeze(stone[i], 0.8, 8.0), 0.0, 1.0], [heel[i], 0.0, 0.4]) for i in range(6)], 0.35), 0.0)
    save("step_mud", even([mixed([squeeze(wet[i], 0.8, 8.0), 0.0, 1.0], [heel[i], 0.0, 0.35]) for i in range(6)], 0.35), 0.0)
    save("cloth", [bright(mixed([slow(heel[a], 1.5), 0.0, 1.0], [slow(heel[b], 1.3), 0.16, 0.8], [slow(heel[c], 1.7), 0.33, 0.55]), 6.0, 2000.0) for a, b, c in ((3, 4, 5), (4, 0, 3), (5, 3, 1))], 0.6)


# ---------------------------------------------------------------- working parts

def part(track: str, at: float, seconds: float) -> np.ndarray:
    return fade(squeeze(band(mono(cut(f"{GUNS}{track}.wav", at, seconds)), 90.0), 0.85, 6.0), 0.004, 0.08)


def handling() -> None:
    save("rifle_west_out", [part("AR-15/D_3", 1.42, .35), part("AR-15/D_3", 3.78, .35)], 0.95)
    save("rifle_west_in", [part("AR-15/D_4", .92, .60)], 0.95)
    save("rifle_west_bolt", [part("AR-15/D_14", .36, .62)], 0.95)
    save("rifle_west_switch", [part("AR-15/D_19", .29, .25), part("AR-15/D_19", 1.06, .25)], 0.5)
    save("rifle_west_empty", [part("AR-15/D_16", .35, .35)], 0.6)
    save("rifle_east_out", [part("AK-47/C_11", .22, .42)], 0.95)
    save("rifle_east_in", [part("AK-47/C_10", .18, .45)], 0.95)
    save("rifle_east_bolt", [part("AK-47/C_14", .17, .62), part("AK-47/C_14", 1.08, .66)], 0.95)
    save("rifle_east_switch", [part("AK-47/C_4", .42, .28), part("AK-47/C_4", 2.70, .28)], 0.5)
    save("rifle_east_empty", [part("AK-47/C_7", .32, .35)], 0.6)
    save("pistol_west_out", [part("Walther PPQ/X_5", 1.30, .40)], 0.95)
    save("pistol_west_in", [part("Walther PPQ/X_4", .82, .30), part("Walther PPQ/X_4", 2.95, .32)], 0.95)
    save("pistol_west_bolt", [part("Walther PPQ/X_21", .62, .42), part("Walther PPQ/X_21", 2.56, .42)], 0.95)
    save("pistol_west_empty", [part("Walther PPQ/X_19", .82, .25), part("Walther PPQ/X_19", 2.90, .25)], 0.5)
    # What the weapon does by itself when it fires, heard with a cheek on the stock
    def works(track: str, at: float, seconds: float = 0.20) -> np.ndarray:
        x = pick(f"{GUNS}{track}.wav", seconds, 300.0, 0.0, at)
        return bright(x, 3.0)
    save("rifle_west_action", [works("AR-15/D_12", .29), works("AR-15/D_13", .33), works("AR-15/D_13", 1.18), works("AR-15/D_11", .39)], 0.8)
    save("rifle_east_action", [works("AK-47/C_13", .13), works("AK-47/C_1", .26), works("AK-47/C_1", .87)], 0.8)
    save("pistol_west_action", [works("Walther PPQ/X_16", .89), works("Walther PPQ/X_17", 1.14)], 0.8)
    save("belt", [mixed(*[[pick(f"{GUNS}AK-47/{n}.wav", .22, 500.0, 0.0, at), 0.10 * i + 0.02 * rng.random(), rng.uniform(0.4, 1.0)] for i, (n, at) in enumerate(order)])
                  for order in ([("C_15", .50), ("C_16", 1.06), ("C_15", 1.87), ("C_16", 2.55), ("C_15", 1.14)], [("C_16", .48), ("C_15", 3.02), ("C_16", 1.89), ("C_15", 1.14), ("C_16", 3.39)])], 0.7)


def handling_others() -> None:
    """Working parts for the guns that had none of their own."""
    def heavy(*pieces) -> np.ndarray:  # a cover and a box of belt: several parts, slower and so weightier
        return mixed(*[[slow(part(t, at, secs), 1.18), when, gain] for t, at, secs, when, gain in pieces])
    def works(track: str, at: float) -> np.ndarray:
        return bright(pick(f"{GUNS}{track}.wav", 0.20, 300.0, 0.0, at), 3.0)

    save("lmg_west_out", [heavy(("1917/B_2", .76, .45, 0.0, 1.0), ("1917/B_0", 8.44, .50, .30, .9))], 0.95)
    save("lmg_west_in", [heavy(("1917/B_0", 4.16, .55, 0.0, 1.0), ("1917/B_6", .44, .35, .48, .8))], 0.95)
    save("lmg_west_bolt", [heavy(("1917/B_10", 7.65, .60, 0.0, 1.0), ("1917/B_10", 12.55, .60, .45, .9))], 0.95)
    save("lmg_west_switch", [part("1917/B_8", .58, .25)], 0.5)
    save("lmg_west_empty", [heavy(("1917/B_6", .44, .35, 0.0, 1.0))], 0.6)
    save("lmg_west_action", [mixed([works("1917/B_5", .94), 0.0, 1.0], [works("1917/B_1", .76), 0.035, 0.6]), mixed([works("1917/B_14", 1.32), 0.0, 1.0], [works("1917/B_5", .94), 0.04, 0.6])], 0.8)

    save("lmg_east_out", [heavy(("SKS/U_1", .87, .45, 0.0, 1.0), ("SKS/U_0", 8.83, .55, .28, .9))], 0.95)
    save("lmg_east_in", [heavy(("SKS/U_0", 13.00, .60, 0.0, 1.0), ("SKS/U_0", 5.55, .45, .50, .8))], 0.95)
    save("lmg_east_bolt", [heavy(("SKS/U_5", 1.17, .60, 0.0, 1.0), ("SKS/U_2", .80, .50, .42, .9))], 0.95)
    save("lmg_east_switch", [part("SKS/U_8", .98, .25)], 0.5)
    save("lmg_east_empty", [heavy(("SKS/U_6", .88, .35, 0.0, 1.0))], 0.6)
    save("lmg_east_action", [mixed([works("SKS/U_4", 1.74), 0.0, 1.0], [works("SKS/U_3", .49), 0.035, 0.6]), mixed([works("SKS/U_2", 3.30), 0.0, 1.0], [works("SKS/U_4", 1.74), 0.04, 0.6])], 0.8)

    save("marksman_west_out", [part("1917/B_0", .70, .40), part("1917/B_0", 2.19, .40)], 0.95)
    save("marksman_west_in", [part("1917/B_0", 13.82, .45), part("1917/B_0", 5.45, .45)], 0.95)
    save("marksman_west_bolt", [mixed([part("1917/B_1", .76, .35), 0.0, 1.0], [part("1917/B_2", 2.92, .40), 0.20, 1.0], [part("1917/B_5", .94, .35), 0.46, 1.0], [part("1917/B_6", .44, .30), 0.68, 0.8])], 0.95)
    save("marksman_west_switch", [part("1917/B_8", .58, .20)], 0.45)
    save("marksman_west_empty", [part("1917/B_10", .31, .30)], 0.6)
    save("marksman_west_action", [works("1917/B_5", .94), works("1917/B_2", .76)], 0.8)

    save("marksman_east_out", [part("SKS/U_0", 1.40, .40)], 0.95)
    save("marksman_east_in", [part("SKS/U_0", 15.89, .45)], 0.95)
    save("marksman_east_bolt", [part("SKS/U_5", 1.17, .60), part("SKS/U_2", 3.30, .50)], 0.95)
    save("marksman_east_switch", [part("SKS/U_8", .98, .20)], 0.45)
    save("marksman_east_empty", [part("SKS/U_6", .88, .30)], 0.6)
    save("marksman_east_action", [works("SKS/U_4", 1.74), works("SKS/U_3", .49)], 0.8)
    save("pistol_east_out", [part("Bersa/F_3", 1.06, .40)], 0.9)
    save("pistol_east_in", [part("Bersa/F_2", .96, .32)], 0.9)
    save("pistol_east_bolt", [part("Bersa/F_31", .85, .45), part("Bersa/F_31", 9.57, .45)], 0.9)
    save("pistol_east_empty", [part("Bersa/F_23", .79, .25)], 0.5)
    save("pistol_east_action", [works("Bersa/F_17", .98), works("Bersa/F_9", 1.89)], 0.8)


def foley() -> None:
    """The weapon and its sling against hands, sleeves and webbing."""
    wear = [bright(band(mono(cut(CLOTH % n, 0.0, 0.3)), 350.0, 0.0, 1), 8.0, 1800.0) for n in ("cloth1", "cloth2", "cloth3", "lth1", "lth2", "lth4")]
    wear = [fade(x / np.abs(x).max(), 0.004, 0.10) for x in wear]
    # The sliding stock and the selector: small loose metal
    loose = [pick(f"{GUNS}AR-15/{n}.wav", 0.22, 700.0, 0.0, at) for n, at in (("D_17", .60), ("D_17", 2.25), ("D_17", 3.61), ("D_18", 1.81), ("D_18", 3.46), ("D_19", .29))]
    hand = [pick(CLINK % n, 0.25, 120.0, 6000.0, 0.0, v) for n, v in (("thud2", 0.6), ("thud3", 0.55), ("thud2", 0.75))]
    save("weapon_up", even([mixed([slow(wear[i], 1.1), 0.0, 1.0], [loose[i], 0.09, 0.45], [hand[i], 0.17, 0.45], [wear[(i + 1) % 3], 0.19, 0.5], [loose[i + 2], 0.22, 0.16]) for i in range(3)], 0.4), 0.0)
    save("weapon_down", even([mixed([slow(wear[(i + 1) % 3], 1.3), 0.0, 1.0], [loose[i + 1], 0.12, 0.4], [hand[(i + 1) % 3], 0.21, 0.3]) for i in range(3)], 0.4), 0.0)
    save("weapon_rattle", even([mixed([loose[i], 0.0, 0.8], [wear[i % 3], 0.0, 0.7], [loose[(i + 2) % 6], 0.05 + 0.01 * i, 0.35]) for i in range(6)], 0.4), 0.0)
    save("weapon_rest", even([mixed([hand[i], 0.0, 1.0], [loose[i], 0.012, 0.5], [wear[i], 0.03, 0.4], [loose[i + 3], 0.10, 0.25]) for i in range(3)], 0.4), 0.0)
    save("pouch", even([mixed([slow(wear[3 + i], 1.2), 0.0, 1.0], [wear[i], 0.12, 0.8], [loose[i + 1], 0.20, 0.3], [slow(wear[(i + 1) % 3], 1.2), 0.24, 0.6]) for i in range(3)], 0.4), 0.0)
    save("get_down", even([mixed([slow(wear[i], 1.5), 0.0, 1.0], [slow(wear[3 + i], 1.3), 0.14, 0.9], [hand[i], 0.26, 0.8], [loose[i + 2], 0.29, 0.3], [wear[(i + 1) % 3], 0.36, 0.6]) for i in range(3)], 0.4), 0.0)
    # An empty case on a hard floor: it rings high, bounces and rolls
    case = [pick(CLINK % n, 0.2, 1800.0, 0.0, 0.0, v) for n, v in (("clink1_0", 0.42), ("clink2", 0.40), ("clink3", 0.45), ("clink2", 0.33))]
    save("brass", [mixed([case[i], 0.0, 1.0], [case[(i + 1) % 4], 0.13 + 0.02 * i, 0.5], [case[i], 0.22 + 0.02 * i, 0.3], [case[(i + 2) % 4], 0.28 + 0.03 * i, 0.16]) for i in range(4)], 0.7)


def older_rifle() -> None:
    # The older game's bolt rifle
    save("bolt", [part("Mosin Nagant/M_13", .48, 1.25), part("Mosin Nagant/M_13", 3.30, 1.25)], 0.7)
    save("reload", [mixed([part("Mosin Nagant/M_2", .64, .36), .10, .8], [part("Mosin Nagant/M_3", .58, .40), .42, .9], [part("Mosin Nagant/M_1", 3.10, 1.05), 1.0, .8],
                          [part("Mosin Nagant/M_5", .78, .36), 2.35, .9], [part("Mosin Nagant/M_7", .70, .30), 2.72, .8])], 0.7)
    save("breech", [mixed([slow(part("Mosin Nagant/M_3", .58, .40), 2.2), 0.0, 1.0], [slow(part("Mosin Nagant/M_7", .70, .30), 2.4), 0.85, 0.9])], 0.8)
    save("empty", [part("Mosin Nagant/M_10", 1.17, .25)], 0.5)
    save("mag_drop", [mixed([part("AK-47/C_10", .18, .45), 0.0, 0.6], [part("AR-15/D_16", .35, .35), 0.09, 0.35]), mixed([part("AR-15/D_4", .92, .60), 0.0, 0.5], [part("AK-47/C_7", .32, .35), 0.12, 0.35])], 0.8)


def odds_and_ends() -> None:
    save("paper", [pick(PAPER % n, 0.7, 150.0) for n in ("Sound - 1", "Sound - 2", "Sound - 3")], 0.5)
    spade = "z-9/shovel-sound/shovel_0.ogg"
    save("dig", [mixed([pick(spade, 0.30, 120.0, 14000.0, 0.0, v), 0.0, 0.9], [slow(pick(MUD % n, 0.6, 120.0, 6000.0), 1.2), 0.16, 0.6]) for v, n in ((1.0, 3), (1.12, 17), (0.92, 19))], 0.7)
    save("hammer", [mixed([pick(HIT % "Wood", 0.3, 100.0, 0.0, 0.0, v), 0.0, 1.0], [pick(HIT % "Wood", 0.3, 100.0, 0.0, 0.0, v * 1.03), 0.42, 0.85], [pick(HIT % "Wood", 0.3, 100.0, 0.0, 0.0, v * 0.97), 0.80, 0.95]) for v in (0.8, 0.95)], 0.7)
    # A smoke grenade: the fuse pops, then the filling hisses out
    hiss = band(mono(cut("z-11/rain-loopable/Rain OGG/1.ogg", 3.0, 4.0)), 1800.0, 9000.0)
    pop = pick(CLINK % "thud3", 0.3, 0.0, 3000.0, 0.0, 0.6)
    save("smoke", [mixed([pop, 0.0, 1.0], [fade(hiss / np.abs(hiss).max(), 0.05, 3.2), 0.02, 0.5])], 0.7)
    save("radio", [fade(mono(cut("z-8/radio-noise-1/radio_noise_loop.wav", at, 0.45)), 0.01, 0.08) for at in (2.0, 9.0)], 0.4)
    # Loops for the older game: the end runs into the beginning
    for name, path, at, seconds in [("rain", "z-11/rain-loopable/Rain OGG/3.ogg", 5.0, 9.0), ("rotor", "z-11/helicopter-sounds/helicopter_0.mp3", 6.2, 2.9), ("engine", "z-11/engine-sounds2/engine_sound.mp3", 2.0, 6.0)]:
        x = band(mono(cut(path, at, seconds)), 30.0)
        n = int(0.4 * HI)
        k = np.linspace(0.0, np.pi / 2, n)
        x[:n] = x[:n] * np.sin(k) + x[-n:] * np.cos(k)
        save(name, [x[:-n]], 0.7)


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    for old in OUT.glob("*.wav"):
        old.unlink()
    for job in (small_arms, older_game, cracks, blasts, impacts, ears_and_debris, boots, handling, handling_others, foley, older_rifle, odds_and_ends):
        job()
    print(len(list(OUT.glob("*.wav"))), "sounds,", sum(p.stat().st_size for p in OUT.glob("*.wav")) // 1024, "KB")
