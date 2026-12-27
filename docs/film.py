"""Draws docs/demo.gif and docs/grids.png. The grids come from layout.lua, through film.lua.

Run: python3 docs/film.py (needs nvim, Pillow and ffmpeg)
"""
import json
import subprocess
import tempfile
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

DOCS = Path(__file__).resolve().parent
STEPS = json.loads(
    subprocess.run(["nvim", "-l", DOCS / "film.lua", DOCS.parent], capture_output=True, text=True, check=True).stdout
)
W, H, FPS = 1920, 1080, 20
SKY = ((27, 95, 163), (150, 199, 232))
PAPER, INK, SOFT = (246, 249, 252), (16, 38, 58), (205, 217, 228)
TINT = {
    "Browser": (47, 128, 208),
    "Terminal": (22, 38, 54),
    "Chat": (38, 160, 120),
    "Notes": (240, 188, 66),
    "Editor": (112, 96, 214),
    "Reader": (226, 98, 82),
}


def font(size, bold=False):
    return ImageFont.truetype("/System/Library/Fonts/HelveticaNeue.ttc", size, index=1 if bold else 0)


def sky():
    strip = Image.new("RGB", (1, H))
    for y in range(H):
        strip.putpixel((0, y), tuple(round(a + (b - a) * y / H) for a, b in zip(*SKY)))
    return strip.resize((W, H))


BACK = sky()


def window(draw, win, dx=0):
    x, y, w, h = win["x"] + dx, win["y"], win["w"], win["h"]
    if x > W or x + w < 0 or w < 60 or h < 80:
        return
    tint = TINT[win["name"]]
    draw.rounded_rectangle((x, y, x + w, y + h), 16, fill=PAPER)
    draw.rounded_rectangle((x, y, x + w, y + 50), 16, fill=tint)
    draw.rectangle((x, y + 32, x + w, y + 50), fill=tint)
    for i in range(3):
        draw.ellipse((x + 18 + i * 26, y + 18, x + 32 + i * 26, y + 32), fill=(255, 255, 255))
    draw.text((x + 108, y + 11), win["name"], font=font(26, True), fill=(255, 255, 255))
    line, row = y + 82, 0
    while line < y + h - 30:
        width = (w - 60) * (0.92, 0.78, 0.86, 0.5)[row % 4]
        draw.rounded_rectangle((x + 30, line, x + 30 + width, line + 14), 7, fill=SOFT)
        line, row = line + (36 if row % 4 != 3 else 60), row + 1


def frame(here, there, slide, count):
    """One picture. `slide` goes from 0 (first space) to 1 (next space)."""
    image = BACK.copy()
    draw = ImageDraw.Draw(image)
    for win in here:
        window(draw, win, -slide * W)
    for win in there:
        window(draw, win, (1 - slide) * W)
    draw.rectangle((0, 0, W, 30), fill=(13, 61, 110))
    draw.text((16, 2), f"{count} window{'s' if count > 1 else ''}", font=font(22, True), fill=(255, 255, 255))
    label = "Next space" if slide > 0.5 else "First space"
    draw.text((W - 16, 2), label, font=font(22), fill=(255, 255, 255), anchor="ra")
    return image


def ease(t):
    return t * t * (3 - 2 * t)


def between(old, new, t):
    """Windows on their way from one grid to the next. A new one grows from its own center."""
    before, out = {w["name"]: w for w in old}, []
    for win in new:
        center = {"x": win["x"] + win["w"] / 2, "y": win["y"] + win["h"] / 2, "w": 0, "h": 0}
        start = before.get(win["name"], center)
        out.append({"name": win["name"], **{k: start[k] + (win[k] - start[k]) * t for k in "xywh"}})
    return out


def film():
    old = []
    for count, step in enumerate(STEPS, 1):
        for i in range(1, 9):
            yield frame(between(old, step["here"], ease(i / 8)), step["next"], 0, count)
        for _ in range(16):
            yield frame(step["here"], step["next"], 0, count)
        if step["next"]:
            for start, end in ((0, 1), (1, 0)):
                for i in range(1, 13):
                    yield frame(step["here"], step["next"], start + (end - start) * ease(i / 12), count)
                for _ in range(28):
                    yield frame(step["here"], step["next"], end, count)
        old = step["here"]


def main():
    with tempfile.TemporaryDirectory() as folder:
        for n, image in enumerate(film()):
            image.resize((960, 540), Image.LANCZOS).save(f"{folder}/{n:04}.png")
        palette = "split[a][b];[a]palettegen=max_colors=96[p];[b][p]paletteuse=dither=bayer:bayer_scale=4"
        subprocess.run(
            ["ffmpeg", "-y", "-loglevel", "error", "-framerate", str(FPS), "-i", f"{folder}/%04d.png"]
            + ["-filter_complex", palette, DOCS / "demo.gif"],
            check=True,
        )
    gap, small = 24, (464, 261)
    sheet = Image.new("RGB", (small[0] * 3 + gap * 2, small[1] * 2 + gap), (255, 255, 255))
    for i, step in enumerate(STEPS):
        picture = frame(step["here"], step["next"], 1 if step["next"] else 0, i + 1).resize(small, Image.LANCZOS)
        sheet.paste(picture, ((small[0] + gap) * (i % 3), (small[1] + gap) * (i // 3)))
    sheet.save(DOCS / "grids.png", optimize=True)


main()
