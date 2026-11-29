#!/usr/bin/env python3
"""Draws Crux's app icon: the Southern Cross on a night sky, its brightest star (Acrux) a teal pod sitting on the table's
edge line. Writes the 1024 px PNGs (light, dark, tinted) here and into the app's asset catalog.

    python3 design/icon.py

Needs Pillow. Coordinates are in a 100 x 100 square, as in crux-icon.svg.
"""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

HERE = Path(__file__).resolve().parent
CATALOG = HERE.parent / "ios" / "Crux" / "Resources" / "Assets.xcassets" / "AppIcon.appiconset"

SIZE = 1024
SS = 2  # supersampling
S = SIZE * SS / 100  # pixels per unit

ACCENT = (0x00, 0xA8, 0x9F)  # the accent, a little lighter to glow on the night sky
SKY_TOP, SKY_BOTTOM = (0x04, 0x05, 0x08), (0x15, 0x16, 0x1E)

# Background stars: x, y, radius, opacity.
STARS = [(9, 10, .6, .8), (21, 17, .4, .6), (33, 8, .5, .75), (78, 12, .55, .7), (90, 25, .4, .55), (85, 52, .45, .5),
         (12, 60, .45, .55), (20, 33, .35, .5), (74, 62, .35, .45), (93, 70, .35, .4), (40, 61, .35, .45), (81, 37, .35, .5)]
# The cross: Gacrux (top), Mimosa (left), Delta (right), Epsilon (small), from their sky positions.
GACRUX, MIMOSA, DELTA, EPSILON, ACRUX = (48.6, 21.1), (30.8, 43.3), (65.8, 35.25), (59.1, 49.4), (53.5, 72.7)
EDGE_Y = 78


def px(v):
    return v * S


def glow(size, centre, radius, colour, strength):
    """A soft round glow on its own layer."""
    layer = Image.new("RGBA", size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    r = px(radius) * 0.55
    x, y = px(centre[0]), px(centre[1])
    d.ellipse([x - r, y - r, x + r, y + r], fill=colour + (int(255 * strength),))
    return layer.filter(ImageFilter.GaussianBlur(px(radius) * 0.35))


def draw(dark=False):
    n = SIZE * SS
    img = Image.new("RGBA", (n, n))
    top = tuple(int(c * (0.6 if dark else 1)) for c in SKY_TOP)
    bottom = tuple(int(c * (0.6 if dark else 1)) for c in SKY_BOTTOM)
    d = ImageDraw.Draw(img)
    for y in range(n):
        t = y / (n - 1)
        d.line([(0, y), (n, y)], fill=tuple(int(a + (b - a) * t) for a, b in zip(top, bottom)) + (255,))

    over = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    o = ImageDraw.Draw(over)
    for x, y, r, a in STARS:
        o.ellipse([px(x - r), px(y - r), px(x + r), px(y + r)], fill=(255, 255, 255, int(255 * a)))
    # The table's edge line.
    o.line([(px(10), px(EDGE_Y)), (px(90), px(EDGE_Y))], fill=(255, 255, 255, int(255 * 0.26)), width=int(px(1.1)))
    # The cross's two lines, stopping short of the stars.
    o.line([(px(49.03), px(25.58)), (px(52.74), px(64.74))], fill=(255, 255, 255, int(255 * 0.42)), width=int(px(0.7)))
    o.line([(px(35.19), px(42.29)), (px(62.39), px(36.03))], fill=(255, 255, 255, int(255 * 0.42)), width=int(px(0.7)))
    img = Image.alpha_composite(img, over)

    for centre, radius in ((GACRUX, 6), (MIMOSA, 7)):
        img = Image.alpha_composite(img, glow(img.size, centre, radius, (255, 255, 255), 0.38))
    img = Image.alpha_composite(img, glow(img.size, ACRUX, 22, ACCENT, 0.95))

    stars = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    s = ImageDraw.Draw(stars)
    for (x, y), r, colour in ((GACRUX, 2.1, (0xFF, 0xD9, 0xBF)), (MIMOSA, 2.4, (0xEE, 0xF3, 0xFF)), (DELTA, 1.6, (255, 255, 255)),
                              (EPSILON, 1.1, (255, 255, 255)), (ACRUX, 5.2, ACCENT)):
        s.ellipse([px(x - r), px(y - r), px(x + r), px(y + r)], fill=colour + (255,))
    # The pod's highlight.
    s.ellipse([px(52.2 - 1.7), px(71.2 - 1.7), px(52.2 + 1.7), px(71.2 + 1.7)], fill=(255, 255, 255, 204))
    img = Image.alpha_composite(img, stars)
    return img.resize((SIZE, SIZE), Image.LANCZOS).convert("RGB")


def main():
    (HERE / "icon").mkdir(exist_ok=True)
    light = draw()
    dark = draw(dark=True)
    tinted = light.convert("L").convert("RGB")
    for name, image in (("AppIcon.png", light), ("AppIcon-dark.png", dark), ("AppIcon-tinted.png", tinted)):
        image.save(CATALOG / name, optimize=True)
    light.save(HERE / "icon" / "crux-icon-1024.png", optimize=True)
    dark.save(HERE / "icon" / "crux-icon-dark-1024.png", optimize=True)
    tinted.save(HERE / "icon" / "crux-icon-tinted-1024.png", optimize=True)
    print("Wrote", CATALOG, "and", HERE / "icon")


if __name__ == "__main__":
    main()
