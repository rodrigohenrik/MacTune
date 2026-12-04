# Generates the installer window background (660x420 pt) at 1x and 2x.
from PIL import Image, ImageDraw, ImageFont, ImageFilter
import sys

W, H = 660, 420
ICON_Y = 205
LEFT_X, RIGHT_X = 170, 490

def render(scale):
    S = scale * 2  # supersample
    w, h = W * S, H * S
    img = Image.new("RGB", (w, h))
    px = img.load()
    top, bot = (246, 248, 252), (226, 232, 243)
    for y in range(h):
        t = y / (h - 1)
        c = tuple(int(top[i] + (bot[i] - top[i]) * t) for i in range(3))
        for x in range(w):
            px[x, y] = c
    d = ImageDraw.Draw(img, "RGBA")

    # soft halo behind the icons (blurred mask, solid color: no dark edge)
    for cx, col in ((LEFT_X, (70, 215, 245)), (RIGHT_X, (150, 135, 255))):
        mask = Image.new("L", (w, h), 0)
        r = 95 * S
        ImageDraw.Draw(mask).ellipse([cx * S - r, (ICON_Y - 10) * S - r, cx * S + r, (ICON_Y - 10) * S + r], fill=95)
        mask = mask.filter(ImageFilter.GaussianBlur(34 * S))
        img.paste(Image.new("RGB", (w, h), col), (0, 0), mask)
    d = ImageDraw.Draw(img, "RGBA")

    # dashed arrow with a head, from one icon to the other
    y0 = (ICON_Y - 10) * S
    x1, x2 = 265 * S, 395 * S
    col = (62, 76, 110, 255)
    lw = 7 * S
    dash, gap = 18 * S, 12 * S
    x = x1
    while x < x2 - 34 * S:
        d.rounded_rectangle([x, y0 - lw // 2, min(x + dash, x2 - 34 * S), y0 + lw // 2], radius=lw // 2, fill=col)
        x += dash + gap
    d.polygon([(x2, y0), (x2 - 38 * S, y0 - 26 * S), (x2 - 38 * S, y0 + 26 * S)], fill=col)

    font_b = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 25 * S)
    font_r = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", 14 * S)

    def centered(text, y, font, fill):
        bb = d.textbbox((0, 0), text, font=font)
        d.text(((w - (bb[2] - bb[0])) / 2 - bb[0], y * S), text, font=font, fill=fill)

    centered("Instalar o MacTune", 38, font_b, (24, 32, 54, 255))
    centered("Arraste o MacTune para a pasta Aplicativos", 345, font_r, (80, 92, 120, 255))

    return img.resize((W * scale, H * scale), Image.LANCZOS)

out = sys.argv[1]
render(1).save(f"{out}/background.png", dpi=(72, 72))
render(2).save(f"{out}/background@2x.png", dpi=(144, 144))
