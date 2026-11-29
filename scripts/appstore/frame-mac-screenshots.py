#!/usr/bin/env python3
"""Rahmt Fenster-Aufnahmen der Mac-App für den Mac App Store.

Eingabe: Fenster-Screenshots ohne Schatten (⌘⇧4, Leertaste, ⌥-Klick), also mit
transparenten runden Ecken. Ausgabe: 2880×1800 (16:10, die grösste Mac-Grösse,
die App Store Connect annimmt), das Fenster mittig auf einem dunklen Hintergrund
im Ton des B6-Designs, mit weichem Schatten. Gespeichert als RGB ohne
Alpha-Kanal, damit App Store Connect nichts zu beanstanden hat.

Das Fenster wird nur verkleinert, nie gestreckt: Passt das Seitenverhältnis
nicht genau zu 16:10, bleibt oben und unten bzw. links und rechts mehr Rand.

    python3 scripts/appstore/frame-mac-screenshots.py <aufnahme.png> <ziel.png> [...]

Jeweils Paare aus Aufnahme und Ziel.
"""
import sys

from PIL import Image, ImageDraw, ImageFilter

WIDTH, HEIGHT = 2880, 1800
MARGIN_X, MARGIN_Y = 80, 70          # Mindestrand um das Fenster
TOP_BIAS = 0.45                       # Anteil des freien Raums über dem Fenster
SHADOW_BLUR, SHADOW_OFFSET, SHADOW_ALPHA = 46, 22, 150

# B6: fast schwarz, warm; Amber als Akzent (Theme.Palette.accent).
BG_TOP = (24, 19, 13)
BG_BOTTOM = (9, 8, 7)
GLOW = (240, 168, 48)
GLOW_ALPHA = 34


def backdrop():
    bg = Image.new("RGB", (WIDTH, HEIGHT))
    draw = ImageDraw.Draw(bg)
    for y in range(HEIGHT):
        t = y / (HEIGHT - 1)
        draw.line([(0, y), (WIDTH, y)],
                  fill=tuple(round(a + (b - a) * t) for a, b in zip(BG_TOP, BG_BOTTOM)))
    # Schwacher Amber-Schein hinter der oberen Fensterhälfte.
    glow = Image.new("L", (WIDTH, HEIGHT), 0)
    ImageDraw.Draw(glow).ellipse(
        [WIDTH * 0.15, -HEIGHT * 0.35, WIDTH * 0.85, HEIGHT * 0.55], fill=GLOW_ALPHA)
    glow = glow.filter(ImageFilter.GaussianBlur(220))
    bg.paste(Image.new("RGB", (WIDTH, HEIGHT), GLOW), (0, 0), glow)
    return bg


def frame(src_path, dst_path):
    window = Image.open(src_path).convert("RGBA")
    scale = min((WIDTH - 2 * MARGIN_X) / window.width, (HEIGHT - 2 * MARGIN_Y) / window.height)
    if scale > 1:
        scale = 1.0  # nie hochskalieren, das würde unscharf
    size = (round(window.width * scale), round(window.height * scale))
    window = window.resize(size, Image.LANCZOS)
    x = (WIDTH - size[0]) // 2
    y = round((HEIGHT - size[1]) * TOP_BIAS)

    canvas = backdrop().convert("RGBA")
    shadow = Image.new("RGBA", (WIDTH, HEIGHT), (0, 0, 0, 0))
    mask = window.getchannel("A").point(lambda a: a * SHADOW_ALPHA // 255)
    shadow.paste((0, 0, 0, 255), (x, y + SHADOW_OFFSET), mask)
    shadow = shadow.filter(ImageFilter.GaussianBlur(SHADOW_BLUR))
    canvas = Image.alpha_composite(canvas, shadow)
    canvas.alpha_composite(window, (x, y))
    canvas.convert("RGB").save(dst_path, optimize=True)
    print(f"{dst_path}: {WIDTH}×{HEIGHT}, Fenster {size[0]}×{size[1]} bei ({x}, {y})")


def main():
    args = sys.argv[1:]
    if not args or len(args) % 2:
        sys.exit(__doc__)
    for src, dst in zip(args[::2], args[1::2]):
        frame(src, dst)


if __name__ == "__main__":
    main()
