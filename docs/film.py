"""Draws docs/film.mp4, docs/demo.gif and docs/grids.png. The grids come from legacy/hammerspoon/layout.lua, through film.lua.

Run: python3 docs/film.py          (needs nvim, Pillow, ffmpeg and rsvg-convert)
     python3 docs/film.py 9.5 21   (only these seconds, as PNG files in the current folder)
"""
import json
import math
import random
import subprocess
import sys
import tempfile
from functools import cache
from io import BytesIO
from multiprocessing import Pool
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFont

DOCS = Path(__file__).resolve().parent
W, H, FPS, SECONDS = 1920, 1080, 24, 24.5
BAR = 138  # black bars, for a 2.39:1 picture
NIGHT, INK, PAPER = (6, 6, 7), (13, 13, 15), (255, 255, 255)
PINK, YELLOW, CYAN, LIME = (255, 46, 136), (255, 230, 0), (45, 226, 230), (170, 255, 60)
GLASS = (20, 20, 23)
TINT = {
    "Browser": CYAN,
    "Terminal": LIME,
    "Chat": PINK,
    "Notes": YELLOW,
    "Editor": (178, 120, 255),
    "Reader": (255, 122, 40),
}
wobble = 0  # changes 8 times per second, so the lines tremble as if drawn by hand
# Where a person leaves the windows: x, y, w, h.
MESS = {
    "Browser": (150, 120, 1050, 640),
    "Terminal": (760, 330, 820, 520),
    "Chat": (1290, 90, 480, 700),
    "Notes": (330, 520, 620, 460),
    "Editor": (560, 210, 900, 600),
    "Reader": (620, 260, 760, 600),
}


@cache
def steps():
    command = ["nvim", "-l", DOCS / "film.lua", DOCS.parent / "legacy/hammerspoon"]
    return json.loads(subprocess.run(command, stdout=subprocess.PIPE, text=True, check=True).stdout)


def rects(windows):
    return {w["name"]: tuple(w[k] for k in "xywh") for w in windows}


@cache
def font(size, name="Menlo"):
    folder = "/System/Library/Fonts/"
    files = {"Menlo": "Menlo.ttc", "Marker": "MarkerFelt.ttc", "Impact": "Supplemental/Impact.ttf"}
    return ImageFont.truetype(folder + files[name], size, index=1 if name == "Marker" else 0)


# Curves


def part(t, start, end):
    """How much of start..end is done at `t`, from 0 to 1."""
    return min(1, max(0, (t - start) / (end - start)))


def ease(p):
    return p * p * (3 - 2 * p)


def spring(p):
    """The curve of the app: it goes a little past the end and comes back."""
    if p <= 0 or p >= 1:
        return min(1, max(0, p))
    w, d = 9, 0.72
    wd = w * math.sqrt(1 - d * d)
    return 1 - math.exp(-d * w * p) * (math.cos(wd * p) + d * w / wd * math.sin(wd * p))


def mix(a, b, p):
    return tuple(x + (y - x) * p for x, y in zip(a, b))


def color(a, b, p):
    return tuple(round(v) for v in mix(a, b, p))


# Windows


def rough(rect, amount, seed):
    """The corners of a rectangle drawn in a hurry."""
    dice, (x, y, w, h) = random.Random(f"{seed}{wobble}"), rect
    corners = ((x, y), (x + w, y), (x + w, y + h), (x, y + h))
    return [(a + dice.uniform(-amount, amount), b + dice.uniform(-amount, amount)) for a, b in corners]


def lines(draw, name, w, h):
    """Invented content."""
    dice, tint, dim, pale = random.Random(name), TINT[name], (68, 68, 74), (205, 205, 210)
    y = 84
    if name == "Browser":
        draw.rectangle((28, y, w - 28, y + 170), fill=tint)
        draw.rectangle((56, y + 44, 56 + w * 0.42, y + 76), fill=INK)
        draw.rectangle((56, y + 96, 56 + w * 0.28, y + 112), fill=PINK)
        y += 206
    while y < h - 30:
        if name == "Chat":
            wide, mine = (w - 56) * dice.uniform(0.35, 0.7), dice.random() < 0.45
            x = w - 28 - wide if mine else 28
            draw.rectangle((x, y, x + wide, y + 42), fill=tint if mine else dim)
            y += 62
            continue
        code = name in ("Editor", "Terminal")
        x = 30 + (dice.choice((0, 0, 28, 56)) if name == "Editor" else 0)
        if name == "Terminal" and dice.random() < 0.3:
            draw.text((28, y - 7), ">", font=font(20), fill=tint)
            x = 54
        for _ in range(dice.randint(2, 4) if code else 1):
            size = dice.uniform(40, 170) if code else (w - 60) * dice.uniform(0.5, 0.95)
            if x + size > w - 28:
                break
            draw.rectangle((x, y, x + size, y + 11), fill=dice.choice((tint, pale, dim, dim)) if code else dim)
            x += size + 14
        y += 30


def window(image, name, rect, light=0.0, shown=1.0):
    """`light`: how white and thick the border is."""
    x, y, w, h = (round(v) for v in rect)
    if w < 40 or h < 40 or shown <= 0 or x > image.width or x + w < 0:
        return
    layer = Image.new("RGB", (w, h), GLASS)
    draw, tint = ImageDraw.Draw(layer), TINT[name]
    lines(draw, name, w, h)
    draw.rectangle((0, 0, w, 52), fill=tint)
    draw.text((22, 5), name.upper(), font=font(36, "Marker"), fill=INK)
    for i in range(3):
        draw.line([(w - 34 - i * 34 + a, 16 + b) for a, b in ((0, 0), (18, 20))], fill=INK, width=5)
        draw.line([(w - 34 - i * 34 + a, 16 + b) for a, b in ((18, 0), (0, 20))], fill=INK, width=5)
    image.paste(layer, (x, y), Image.new("L", (w, h), round(255 * shown)))
    draw, edge = ImageDraw.Draw(image), color(tint, PAPER, light)
    for turn in range(2):  # two strokes that do not agree
        corners = rough((x + 3, y + 3, w - 6, h - 6), 4, f"{name}{turn}")
        draw.line([*corners, corners[0]], fill=edge, width=4 + round(5 * light), joint="curve")


# Picture


@cache
def void():
    """A black wall with the dots of a cheap photocopy in two corners."""
    image = Image.new("RGB", (W, H), NIGHT)
    draw = ImageDraw.Draw(image)
    for x in range(0, W, 26):
        for y in range(0, H, 26):
            for tone, far in ((PINK, math.hypot(x, H - y)), (CYAN, math.hypot(W - x, y))):
                size = 10 * (1 - far / 620)
                if size > 0.8:
                    draw.ellipse((x - size, y - size, x + size, y + size), fill=tone)
    return image


def finish(image, bars=1.0):
    draw, bar = ImageDraw.Draw(image), round(BAR * bars)
    draw.rectangle((0, 0, W, bar), fill=(0, 0, 0))
    draw.rectangle((0, H - bar, W, H), fill=(0, 0, 0))
    return image


def typed(draw, xy, text, t, start, size, fill, cursor):
    """Text that appears key by key."""
    end = start + len(text) / 30
    if t >= start:
        shown = text[: int((t - start) * 30) + 1]
        draw.text(xy, shown, font=font(size), fill=fill)
        if cursor and (t < end or int(t * 2.5) % 2 == 0):
            x = xy[0] + draw.textlength(shown, font=font(size)) + size * 0.2
            draw.rectangle((x, xy[1] + size * 0.05, x + size * 0.55, xy[1] + size * 1.15), fill=PINK)


def paper(image, middle, text, size, tone, turn):
    """Words cut from a magazine and glued on the picture."""
    left, top, right, bottom = font(size, "Impact").getbbox(text)
    w, h = right - left + size * 0.7, bottom - top + size * 0.5
    note = Image.new("RGBA", (round(w + 20), round(h + 20)), (0, 0, 0, 0))
    draw = ImageDraw.Draw(note)
    draw.polygon(rough((10, 10, w, h), size * 0.06, text), fill=tone)
    draw.text((10 + size * 0.35 - left, 10 + size * 0.25 - top), text, font=font(size, "Impact"), fill=INK)
    note = note.rotate(turn, Image.BICUBIC, expand=True)
    image.paste(note, (round(middle[0] - note.width / 2), round(middle[1] - note.height / 2)), note)


def caption(image, t, text, start, end, tone=YELLOW):
    """One strip of paper for each word, in the lower bar."""
    if not start <= t < end:
        return
    words = text.split()
    sizes = [font(46, "Impact").getlength(word) + 44 for word in words]
    x = (W - sum(sizes)) / 2
    for i, (word, size) in enumerate(zip(words, sizes)):
        if t >= start + i * 0.12:
            turn = random.Random(f"{word}{i}").uniform(-4, 4)
            paper(image, (x + size / 2, H - 68), word, 46, PAPER if i % 2 else tone, turn)
        x += size


def counters(image, order, hands=None):
    draw = ImageDraw.Draw(image)
    tone = PINK if order < 0.5 else LIME
    draw.text((90, 44), "ORDER", font=font(44, "Marker"), fill=PAPER)
    for i in range(20):
        full = i < round(order * 20)
        draw.line((236 + i * 17, 86, 246 + i * 17, 52), fill=tone if full else (52, 52, 57), width=7)
    draw.text((606, 44), f"{round(order * 100)} %", font=font(44, "Marker"), fill=tone)
    if hands is not None:
        draw.text((W - 90, 44), f"HANDS USED: {hands}", font=font(44, "Marker"), fill=YELLOW, anchor="ra")


def monitor(paint, zoom, pan=0.0):
    """The screen of the Mac on the wall. `pan`: 0 the first space, 1 the next one."""
    screen = Image.new("RGB", (W, H), INK)
    draw = ImageDraw.Draw(screen)
    for x in range(0, W, 120):
        draw.line((x, 0, x, H), fill=(26, 26, 30))
    for y in range(0, H, 120):
        draw.line((0, y, W, y), fill=(26, 26, 30))
    paint(screen, -pan * W)
    draw = ImageDraw.Draw(screen)
    draw.rectangle((0, 0, W, 30), fill=(0, 0, 0))
    for i in range(2):
        on = 1 - abs(pan - i)
        draw.ellipse((W / 2 - 24 + i * 32, 6, W / 2 - 8 + i * 32, 22), fill=color((70, 70, 76), PINK, on))
    image, w, h = void().copy(), round(W * zoom), round(H * zoom)
    x, y = (W - w) // 2, (H - h) // 2
    image.paste(screen.resize((w, h), Image.LANCZOS), (x, y))
    draw = ImageDraw.Draw(image)
    for turn in range(2):
        corners = rough((x - 6, y - 6, w + 12, h + 12), 4, f"screen{turn}")
        draw.line([*corners, corners[0]], fill=PAPER, width=5, joint="curve")
    return image


def shake(image, t, start, force=26):
    """The hit of the drum: the picture jumps and calms down."""
    left = force * (1 - part(t, start, start + 0.35)) if t >= start else 0
    if left <= 0:
        return image
    dice = random.Random(round(t * FPS))
    return ImageChops.offset(image, round(dice.uniform(-left, left)), round(dice.uniform(-left, left)))


# Scenes. `t` is the time in the whole film.

BOOT, CHAOS, RUN, GRID, NEXT, SLEEP, NAME = 0, 5.4, 8.8, 10.0, 12.6, 17.4, 20.2


def boot(t):
    image = void().copy()
    draw = ImageDraw.Draw(image)
    script = [
        ("$ whoami", 0.4, PINK),
        ("a lazy developer", 1.15, PAPER),
        ("$ cat why.txt", 1.95, PINK),
        ("I want my windows in order.", 2.75, PAPER),
        ("I do not want to move them.", 3.85, YELLOW),
    ]
    last = max((i for i, line in enumerate(script) if t >= line[1]), default=0)
    for i, (text, start, tone) in enumerate(script):
        typed(draw, (470, 325 + i * 86), text, t, start, 50, tone, i == last)
    if t >= 1.75:  # "lazy" gets its marker
        width = font(50).getlength("a")
        for turn in range(2):
            a, b, _, _ = rough((470 + 2 * width, 474 + turn * 7, 4 * width, 0), 4, f"lazy{turn}")
            draw.line((a, b), fill=PINK, width=6)
    return finish(image)


def chaos(t):
    first = steps()[4]["here"]

    def paint(screen, dx):
        for i, w in enumerate(first):
            p = part(t, CHAOS + 0.2 + i * 0.5, CHAOS + 0.45 + i * 0.5)
            x, y, wide, high = MESS[w["name"]]
            grow = 0.86 + 0.14 * spring(p)
            box = (x + wide * (1 - grow) / 2, y + high * (1 - grow) / 2, wide * grow, high * grow)
            window(screen, w["name"], box, shown=ease(p))
        sweep = part(t, RUN + 0.55, GRID)
        if 0 < sweep < 1:  # Panestro looks at the windows
            ImageDraw.Draw(screen).rectangle((sweep * W - 8, 30, sweep * W + 8, H), fill=PAPER)

    image = finish(monitor(paint, 0.66 + 0.04 * part(t, CHAOS, GRID)))
    count = sum(t >= CHAOS + 0.2 + i * 0.5 for i in range(5))
    counters(image, 1 - 0.2 * count)
    caption(image, t, "FIVE WINDOWS, ZERO ORDER", CHAOS + 1.6, RUN)
    caption(image, t, "$ open Panestro.app", RUN, GRID, CYAN)
    return image


def grid(t):
    target = rects(steps()[4]["here"])

    def paint(screen, dx):
        for i, (name, rect) in enumerate(target.items()):
            start = GRID + i * 0.06
            light = 1 - part(t, start + 0.7, start + 1.6)
            window(screen, name, mix(MESS[name], rect, spring(part(t, start, start + 0.7))), light)

    image = finish(shake(monitor(paint, 0.70 + 0.01 * part(t, GRID, NEXT)), t, GRID + 0.3))
    counters(image, ease(part(t, GRID, GRID + 0.7)), 0)
    caption(image, t, "NOBODY TOUCHED THE MOUSE", GRID + 0.7, NEXT)
    return image


def next_space(t):
    here, there = rects(steps()[4]["here"]), rects(steps()[5]["next"])["Reader"]
    leave = ease(part(t, NEXT + 1.3, NEXT + 2.2))
    pan = ease(part(t, NEXT + 1.5, NEXT + 2.3)) - ease(part(t, NEXT + 3.9, NEXT + 4.6))
    goal = (there[0] + W, *there[1:])

    def paint(screen, dx):
        for name, (x, y, w, h) in here.items():
            window(screen, name, (x + dx, y, w, h))
        x, y, w, h = mix(MESS["Reader"], goal, leave)
        window(screen, "Reader", (x + dx, y, w, h), 1 - part(t, NEXT + 2.3, NEXT + 3.2), ease(part(t, NEXT, NEXT + 0.3)))
        light = math.sin(math.pi * part(t, NEXT + 1.0, NEXT + 2.0))
        draw = ImageDraw.Draw(screen)
        for i in range(40 if light > 0.01 else 0):  # the edge where it leaves
            tone = color(INK, PINK, light * (1 - i / 40) ** 2)
            draw.line((W - 1 - i, 30, W - 1 - i, H), fill=tone)

    image = finish(monitor(paint, 0.71, pan))
    counters(image, 1, 0)
    caption(image, t, "NO ROOM FOR ONE MORE?", NEXT + 0.2, NEXT + 1.6)
    caption(image, t, "IT GETS A SPACE OF ITS OWN", NEXT + 1.6, SLEEP, CYAN)
    return image


SIDE = 620  # points of the logo in the picture


@cache
def drawing(hair, awake):
    """icons/logo.svg with the hair `hair` tenths up, and the eyes open or half closed."""
    svg = (DOCS.parent / "icons/logo.svg").read_text()
    svg = svg.replace('<g id="hair">', f'<g transform="translate(0 {39 * (1 - hair / 10)}) scale(1 {hair / 10})">')
    if awake:
        svg = svg.replace('<g id="lids">', '<g display="none">')
    png = subprocess.run(["rsvg-convert", "-w", str(SIDE)], input=svg.encode(), stdout=subprocess.PIPE, check=True).stdout
    return Image.open(BytesIO(png)).convert("RGBA")


def logo(t):
    """The windows crash into one, and it has a face."""
    crash, here = SLEEP + 0.6, rects(steps()[4]["here"])
    aside, image = ease(part(t, NAME - 0.4, NAME)), void().copy()
    middle = (W / 2 - 470 * aside, H / 2)
    if t < crash:
        for name, (x, y, w, h) in here.items():
            start = ((W - W * 0.71) / 2 + x * 0.71, (H - H * 0.71) / 2 + y * 0.71, w * 0.71, h * 0.71)
            window(image, name, mix(start, (W / 2 - 200, H / 2 - 80, 400, 300), part(t, SLEEP, crash) ** 2))
        return finish(image, 1 - part(t, SLEEP, crash))
    if t < crash + 0.09:
        return Image.new("RGB", (W, H), PINK if t < crash + 0.045 else YELLOW)
    draw = ImageDraw.Draw(image)
    for i in range(18 if aside < 1 else 0):  # rays, like a sticker
        angle, dice = i * math.tau / 18, random.Random(f"ray{i}{wobble}")
        near, far = 440, 500 + dice.uniform(0, 70)
        ray = [(middle[0] + math.cos(angle) * d, middle[1] + math.sin(angle) * d) for d in (near, far)]
        draw.line(ray, fill=color((PINK, YELLOW, CYAN)[i % 3], NIGHT, aside), width=12)
    hair = round(10 * spring(part(t, crash + 0.5, crash + 1.1)))
    face = drawing(max(1, hair), t < SLEEP + 2.1)
    grow = 0.8 + 0.2 * spring(part(t, crash, crash + 0.5))
    face = face.resize((round(SIDE * grow),) * 2, Image.LANCZOS).rotate(4, Image.BICUBIC, expand=True)
    image.paste(face, (round(middle[0] - face.width / 2), round(middle[1] - face.height / 2)), face)
    for i in range(3):
        begin = SLEEP + 2.3 + i * 0.6
        age = (t - begin) % 1.8 / 1.8 if t > begin else 0
        if 0 < age < 0.85:
            place = (middle[0] + 300 + 100 * age, middle[1] - 200 - 260 * age)
            draw.text(place, "Z", font=font(round(50 + 50 * age), "Marker"), fill=(PINK, YELLOW, CYAN)[i])
    tones, x = (PAPER, PINK, YELLOW, CYAN), 880
    for i, letter in enumerate("PANESTRO"):
        width = font(112, "Impact").getlength(letter) + 50
        if t >= NAME + i * 0.09:
            turn = random.Random(f"title{i}").uniform(-7, 7)
            paper(image, (x + width / 2, 430 + (i % 2) * 14), letter, 112, tones[i % 4], turn)
        x += width
    if t >= NAME + 1.0:
        draw.text((880, 560), "Open a window. The rest make room.", font=font(54, "Marker"), fill=PAPER)
    typed(draw, (884, 650), "# written by someone too lazy to do it", t, NAME + 1.7, 32, LIME, True)
    image = shake(image, t, crash, 34)
    return Image.blend(image, Image.new("RGB", (W, H)), ease(part(t, SECONDS - 0.4, SECONDS)))


def frame(t):
    global wobble
    wobble = int(t * 8)
    for start, scene in ((SLEEP, logo), (NEXT, next_space), (GRID, grid), (CHAOS, chaos), (BOOT, boot)):
        if t >= start:
            return scene(t)


def save(job):
    t, path = job
    frame(t).save(path, compress_level=1)


def grids(path):
    """Six small screens, one for each step."""
    sheet = Image.new("RGB", (1440, 546), NIGHT)
    for i, step in enumerate(steps()):
        windows = step["next"] or step["here"]

        screen = Image.new("RGB", (W, H), INK)
        for name, rect in rects(windows).items():
            window(screen, name, rect)
        draw = ImageDraw.Draw(screen)
        label = "next space" if step["next"] else f"{i + 1} window{'s' if i else ''}"
        draw.text((14, 1), label, font=font(24), fill=PAPER)
        sheet.paste(screen.resize((464, 261), Image.LANCZOS), (i % 3 * 488, i // 3 * 285))
    sheet.save(path, optimize=True)


def main():
    if len(sys.argv) > 1:
        for text in sys.argv[1:]:
            save((float(text), f"film-{text}.png"))
        return
    grids(DOCS / "grids.png")
    with tempfile.TemporaryDirectory() as folder:
        with Pool(8) as pool:
            pool.map(save, [(n / FPS, f"{folder}/{n:04}.png") for n in range(round(SECONDS * FPS))], chunksize=8)
        source = ["ffmpeg", "-y", "-loglevel", "error", "-framerate", str(FPS), "-i", f"{folder}/%04d.png"]
        video = ["-c:v", "libx264", "-preset", "slow", "-crf", "24", "-pix_fmt", "yuv420p"]
        subprocess.run([*source, *video, "-movflags", "+faststart", DOCS / "film.mp4"], check=True)
        palette = "split[a][b];[a]palettegen=max_colors=128:stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=5"
        subprocess.run([*source, "-vf", f"fps=12,scale=960:-1:flags=lanczos,{palette}", DOCS / "demo.gif"], check=True)


if __name__ == "__main__":
    main()
