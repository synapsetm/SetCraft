#!/usr/bin/env python3
"""Synthetische Demo-Tracks für App-Store-Screenshots und die App-Review.

Alles hier ist selbst erzeugt (Klänge, Namen, Cover): keine fremden Samples,
keine echten Titel, keine fremden Cover. Die Tracks sind deshalb frei
verwendbar – für Screenshots, die Apple zeigen darf, und als Test-Paket für
die Prüfer, die keine eigene Musik haben.

Jeder Track hat Intro, Aufbau, Drop, Breakdown, zweiten Drop und Outro. Die
Akkordfolge steht in der getaggten Tonart, das Tempo stimmt mit TBPM überein,
damit eine Neu-Analyse dieselben Werte ergibt.

    python3 scripts/appstore/make-demo-tracks.py <Zielordner>

Braucht numpy, Pillow und lame (`brew install lame`).
"""
import colorsys
import os
import subprocess
import sys
import tempfile
import wave

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

SR = 44100
SECONDS = 200          # Ziel-Länge; gerundet auf ganze Takte
BITRATE = 192          # kbps, hält das Test-Paket klein

NOTE = {"C": 0, "C#": 1, "Db": 1, "D": 2, "D#": 3, "Eb": 3, "E": 4, "F": 5,
        "F#": 6, "Gb": 6, "G": 7, "G#": 8, "Ab": 8, "A": 9, "A#": 10, "Bb": 10, "B": 11}

# Künstler, Titel, Genre, BPM, Camelot, Grundton, Moll, Sterne, Stil, Farbton
TRACKS = [
    ("Velora Grid", "Midnight Circuit", "House", 124, "8A", "A", True, 4, "house", 0.58),
    ("Kiro Vale", "Low Tide Signal", "Deep House", 122, "5A", "C", True, 5, "house", 0.50),
    ("Astra Fold", "Copper Skies", "Melodic Techno", 128, "11A", "F#", True, 4, "techno", 0.07),
    ("Mono Harbor", "Static Bloom", "Techno", 132, "6A", "G", True, 3, "techno", 0.75),
    ("Lumen Pace", "Afterlight", "Progressive House", 126, "9B", "G", False, 5, "house", 0.12),
    # E-Moll: in Es-Moll zogen die Obertöne der Sägezahn-Stabs die Analyse auf 1A.
    ("Oktav Lane", "Rush Hour Theory", "Drum & Bass", 174, "9A", "E", True, 4, "dnb", 0.95),
    ("Ferro Isle", "Glass Engine", "Psy-Trance", 145, "4A", "F", True, 3, "psy", 0.33),
    ("Pulse Atelier", "Neon Carousel", "Nu Disco", 118, "8B", "C", False, 4, "disco", 0.85),
]

rng = np.random.default_rng(20261128)


def hz(midi):
    return 440.0 * 2 ** ((midi - 69) / 12)


def env_exp(n, rate):
    t = np.arange(n) / SR
    return np.exp(-t * rate)


def kick_sample():
    n = int(0.42 * SR)
    t = np.arange(n) / SR
    f = 46 + 95 * np.exp(-t * 30)
    body = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 8.5)
    click = rng.standard_normal(n) * np.exp(-t * 500) * 0.25
    return (body + click) * 0.95


def noise_hit(seconds, rate, highpass=True, gain=1.0):
    n = int(seconds * SR)
    x = rng.standard_normal(n)
    if highpass:
        x = np.diff(x, prepend=0.0)          # betont die Höhen
        x = np.diff(x, prepend=0.0)
        x /= 4
    return x * env_exp(n, rate) * gain


def clap_sample():
    n = int(0.25 * SR)
    t = np.arange(n) / SR
    x = rng.standard_normal(n)
    x = np.diff(x, prepend=0.0)
    # drei kurze Schläge wie bei einer Clap, dann Ausklang
    env = np.zeros(n)
    for d in (0.0, 0.011, 0.022):
        i = int(d * SR)
        env[i:] += np.exp(-(t[: n - i]) * 90) * 0.5
    env += np.exp(-t * 18) * 0.35
    tone = np.sin(2 * np.pi * 190 * t) * np.exp(-t * 35) * 0.3
    return (x * env + tone) * 0.55


def tone(freqs, seconds, attack=0.005, release_rate=3.0, gain=1.0, saw=False):
    n = int(seconds * SR)
    t = np.arange(n) / SR
    out = np.zeros(n)
    for f in freqs:
        if saw:
            for h in range(1, 7):
                out += np.sin(2 * np.pi * f * h * t) / h
        else:
            out += np.sin(2 * np.pi * f * t) + 0.25 * np.sin(2 * np.pi * 2 * f * t)
    env = np.minimum(1.0, t / max(attack, 1e-4)) * np.exp(-t * release_rate)
    return out * env * gain / max(1, len(freqs))


def add(buf, start, sample):
    i = int(round(start * SR))
    if i >= len(buf):
        return
    j = min(len(buf), i + len(sample))
    buf[i:j] += sample[: j - i]


def chords(root, minor):
    """Vier Akkorde à zwei Takte: Moll i–VI–iv–V, Dur I–V–vi–IV.

    Moll mit Dur-Dominante (Leitton): i–VI–III–VII hätte genau die Akkorde der
    parallelen Dur-Tonart, und die Key-Analyse landete dort (8A → 8B).
    """
    r = NOTE[root]
    if minor:
        steps = [(0, [0, 3, 7]), (8, [0, 4, 7]), (5, [0, 3, 7]), (7, [0, 4, 7])]
    else:
        steps = [(0, [0, 4, 7]), (7, [0, 4, 7]), (9, [0, 3, 7]), (5, [0, 4, 7])]
    return [((r + s) % 12, ivs) for s, ivs in steps]


def render(bpm, root, minor, style):
    beat = 60.0 / bpm
    bar = 4 * beat
    bars = int(round(SECONDS / bar / 8)) * 8
    total = bars * bar
    left = np.zeros(int(total * SR) + SR)
    right = np.zeros_like(left)

    # Abschnitte in Takten: Intro, Aufbau, Drop, Breakdown, Drop 2, Outro
    cut = [0, bars // 8, bars * 3 // 16, bars // 2, bars * 5 // 8, bars * 7 // 8, bars]
    names = ["intro", "build", "drop", "breakdown", "drop", "outro"]

    def section(b):
        for k in range(6):
            if cut[k] <= b < cut[k + 1]:
                return names[k]
        return "outro"

    kick = kick_sample()
    clap = clap_sample()
    hat_closed = noise_hit(0.05, 70, gain=0.22)
    hat_open = noise_hit(0.22, 14, gain=0.16)
    prog = chords(root, minor)

    for b in range(bars):
        sec = section(b)
        t0 = b * bar
        pc, ivs = prog[(b // 2) % 4]
        chord_midi = [57 + ((pc - 9) % 12) + iv for iv in ivs]      # um A3
        bass_midi = 33 + ((pc - 9) % 12)                           # um A1
        has_kick = sec in ("intro", "build", "drop", "outro")
        has_full = sec == "drop"

        # Schlagzeug
        if style == "dnb":
            if has_kick:
                for p in (0.0, 2.5):
                    add(left, t0 + p * beat, kick); add(right, t0 + p * beat, kick)
                for p in (1.0, 3.0):
                    add(left, t0 + p * beat, clap * 1.2); add(right, t0 + p * beat, clap * 1.2)
            for e in range(8):
                g = 0.9 if e % 2 else 0.6
                add(left, t0 + e * beat / 2, hat_closed * g)
                add(right, t0 + e * beat / 2 + 0.004, hat_closed * g * 0.8)
        else:
            if has_kick:
                for p in range(4):
                    add(left, t0 + p * beat, kick); add(right, t0 + p * beat, kick)
            if sec != "intro" and sec != "breakdown" and style != "psy":
                for p in (1, 3):
                    add(left, t0 + p * beat, clap); add(right, t0 + p * beat, clap)
            for p in range(4):
                hat = hat_open if style == "disco" else hat_closed
                add(left, t0 + (p + 0.5) * beat, hat)
                add(right, t0 + (p + 0.5) * beat + 0.006, hat * 0.85)
            if has_full and style in ("techno", "psy"):
                for s in range(16):
                    if s % 4:
                        add(right, t0 + s * beat / 4, hat_closed * 0.35)

        # Bass
        if sec in ("build", "drop") or (sec == "outro" and style == "psy"):
            f = hz(bass_midi)
            if style == "psy":
                for p in range(4):
                    for s in (1, 2, 3):
                        note = tone([f], beat / 4 * 0.9, release_rate=18, gain=0.55, saw=True)
                        add(left, t0 + (p + s / 4) * beat, note); add(right, t0 + (p + s / 4) * beat, note)
            elif style == "dnb":
                # mit den Kicks neu angeschlagen, wie im DnB üblich
                for p in (0.0, 2.5):
                    note = tone([f], beat * 1.4, attack=0.01, release_rate=2.5, gain=0.55)
                    add(left, t0 + p * beat, note); add(right, t0 + p * beat, note)
            elif style == "disco":
                for e in range(8):
                    ff = f * (2 if e % 2 else 1)
                    note = tone([ff], beat / 2 * 0.85, release_rate=9, gain=0.45, saw=True)
                    add(left, t0 + e * beat / 2, note); add(right, t0 + e * beat / 2, note)
            else:
                for p in range(4):
                    note = tone([f], beat / 2 * 0.9, release_rate=7, gain=0.5, saw=True)
                    add(left, t0 + (p + 0.5) * beat, note); add(right, t0 + (p + 0.5) * beat, note)

        # Flächen im Breakdown und leise im Aufbau
        if sec in ("breakdown", "build"):
            pad = tone([hz(m) for m in chord_midi], bar, attack=0.4 * bar, release_rate=0.5,
                       gain=0.75 if sec == "breakdown" else 0.35)
            add(left, t0, pad); add(right, t0 + 0.012, pad)

        # Akkord-Stabs im Drop
        if has_full:
            stab_times = (0.5, 1.5, 2.75, 3.5) if style != "dnb" else (0.0, 1.5, 2.5, 3.0)
            for p in stab_times:
                stab = tone([hz(m) for m in chord_midi], beat * 0.6, release_rate=6, gain=0.5, saw=True)
                add(left, t0 + p * beat, stab); add(right, t0 + p * beat + 0.008, stab * 0.9)

        # Arpeggio im Breakdown und zweiten Drop
        if sec == "breakdown" or (has_full and b >= cut[4]):
            arp_notes = chord_midi + [chord_midi[0] + 12]
            for s in range(16):
                m = arp_notes[s % len(arp_notes)] + 12
                note = tone([hz(m)], beat / 4 * 0.9, release_rate=14, gain=0.28)
                pan = 0.6 + 0.4 * (s % 2)
                add(left, t0 + s * beat / 4, note * pan); add(right, t0 + s * beat / 4, note * (1.6 - pan))

    n = int(total * SR)
    mix = np.stack([left[:n], right[:n]], axis=1)
    mix = np.tanh(mix * 0.9)
    mix *= 0.89 / max(1e-9, np.max(np.abs(mix)))
    return mix


def cover(path, hue, seed):
    r = np.random.default_rng(seed)
    size = 1000
    c1 = tuple(int(255 * v) for v in colorsys.hsv_to_rgb(hue, 0.75, 0.55))
    c2 = tuple(int(255 * v) for v in colorsys.hsv_to_rgb((hue + 0.12) % 1, 0.85, 0.18))
    grad = np.linspace(0, 1, size)[:, None]
    img = (np.array(c1) * (1 - grad[..., None]) + np.array(c2) * grad[..., None])
    img = np.repeat(img, size, axis=1).astype(np.uint8)
    im = Image.fromarray(img, "RGB")
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    for _ in range(7):
        x, y = r.integers(0, size, 2)
        rad = int(r.integers(80, 420))
        h = (hue + r.uniform(-0.08, 0.2)) % 1
        col = tuple(int(255 * v) for v in colorsys.hsv_to_rgb(h, 0.6, 1.0))
        d.ellipse([x - rad, y - rad, x + rad, y + rad], outline=col + (150,), width=int(r.integers(4, 14)))
    for k in range(18):
        y = int(size * (0.62 + 0.02 * k))
        d.line([(0, y), (size, y - int(r.integers(-30, 30)))], fill=(255, 255, 255, 40), width=2)
    layer = layer.filter(ImageFilter.GaussianBlur(1.2))
    im = Image.alpha_composite(im.convert("RGBA"), layer).convert("RGB")
    im.save(path, "JPEG", quality=88)


def write_wav(path, mix):
    pcm = (mix * 32767).astype("<i2")
    with wave.open(path, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        for i, (artist, title, genre, bpm, camelot, root, minor, stars, style, hue) in enumerate(TRACKS):
            wav = os.path.join(tmp, "t.wav")
            art = os.path.join(tmp, "cover.jpg")
            write_wav(wav, render(bpm, root, minor, style))
            cover(art, hue, 1000 + i)
            mp3 = os.path.join(out, f"{artist} - {title}.mp3")
            comment = "★" * stars + "☆" * (5 - stars) + " | Synthetic demo track, made for SetCraft"
            subprocess.run([
                "lame", "--quiet", "-b", str(BITRATE), "--id3v2-only", "--id3v2-utf16",
                "--tt", title, "--ta", artist, "--tl", "SetCraft Demo", "--ty", "2026",
                "--tv", f"TCON={genre}", "--tc", comment,
                "--tv", f"TBPM={bpm}", "--tv", f"TKEY={camelot}", "--ti", art,
                wav, mp3,
            ], check=True)
            print(f"{os.path.basename(mp3)}: {bpm} BPM, {camelot}, {stars}★")


if __name__ == "__main__":
    main()
