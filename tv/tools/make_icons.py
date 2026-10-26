#!/usr/bin/env python3
"""Draws the TV app's launcher icons into tv/icons/. Run from anywhere: python3 make_icons.py"""
from pathlib import Path

from PIL import Image, ImageDraw

OUT = Path(__file__).resolve().parent.parent / "icons"
BACKGROUND = (33, 38, 51)
LINE = (0, 200, 255)
JOINT = (255, 214, 0)

# A figure with raised arms, in a 0..1 square. Adaptive icons crop to the middle ~61%,
# so the figure stays inside 0.25..0.75.
JOINTS = {
    "head": (0.5, 0.30), "neck": (0.5, 0.37), "hips": (0.5, 0.55),
    "l_hand": (0.30, 0.25), "l_elbow": (0.37, 0.33), "r_hand": (0.70, 0.25), "r_elbow": (0.63, 0.33),
    "l_knee": (0.43, 0.65), "l_foot": (0.38, 0.75), "r_knee": (0.57, 0.65), "r_foot": (0.62, 0.75),
}
BONES = [
    ("neck", "hips"), ("neck", "l_elbow"), ("l_elbow", "l_hand"), ("neck", "r_elbow"),
    ("r_elbow", "r_hand"), ("hips", "l_knee"), ("l_knee", "l_foot"), ("hips", "r_knee"),
    ("r_knee", "r_foot"),
]


def figure(size: int, scale: float, background: bool) -> Image.Image:
    image = Image.new("RGBA", (size, size), BACKGROUND + (255,) if background else (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)

    def at(name):
        x, y = JOINTS[name]
        return ((x - 0.5) * scale + 0.5) * size, ((y - 0.5) * scale + 0.5) * size

    width = round(size * 0.035 * scale)
    for a, b in BONES:
        draw.line([at(a), at(b)], fill=LINE, width=width)
    r = size * 0.055 * scale
    hx, hy = at("head")
    draw.ellipse([hx - r, hy - r, hx + r, hy + r], fill=JOINT)
    j = size * 0.02 * scale
    for name in JOINTS:
        if name != "head":
            x, y = at(name)
            draw.ellipse([x - j, y - j, x + j, y + j], fill=JOINT)
    return image


def main() -> None:
    OUT.mkdir(exist_ok=True)
    # The legacy icon is shown uncropped, so the figure can fill more of it.
    figure(192, 1.3, True).save(OUT / "icon_192.png")
    figure(432, 1.0, False).save(OUT / "adaptive_foreground_432.png")
    Image.new("RGBA", (432, 432), BACKGROUND + (255,)).save(OUT / "adaptive_background_432.png")
    figure(512, 1.3, True).save(OUT / "icon_512.png")


if __name__ == "__main__":
    main()
