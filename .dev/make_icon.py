"""The UnitFrames icon: a round portrait ringed by its health.

Run from the addon folder: python -B .dev/make_icon.py media/UnitFrames-Icon.tga [preview folder]
(Pillow). It writes a 64x64 32-bit TGA, as the 1.12 client reads; with a
preview folder, two enlarged PNGs to look at. The look is the family's
(ActionBars' first): a dark round backdrop, the addons' orange, the part that
matters lit."""
import sys
from PIL import Image, ImageDraw, ImageFilter

S = 256
ORANGE, ORANGE_HI, ORANGE_LO = (255, 158, 56), (255, 214, 150), (178, 110, 39)
DIM, DIM_HI, DIM_LO = (120, 92, 66), (170, 140, 110), (84, 64, 46)
BLACK = (0, 0, 0, 255)


def unit(d, g):  # UnitFrames: a round portrait, its ring the health, most of it left
    box = (44, 44, 212, 212)
    d.ellipse((36, 36, 220, 220), fill=BLACK)
    d.arc(box, -90, 180, fill=ORANGE, width=22)            # health: three quarters
    d.arc(box, 180, 270, fill=DIM_LO, width=22)            # the missing quarter
    g.arc((36, 36, 220, 220), -90, 180, fill=(255, 158, 56, 150), width=34)
    d.arc((52, 52, 204, 204), -80, 0, fill=ORANGE_HI, width=6)
    d.ellipse((70, 70, 186, 186), fill=DIM)                 # the portrait
    d.ellipse((104, 84, 152, 132), fill=DIM_HI)             # head
    d.chord((80, 132, 176, 228), 180, 360, fill=DIM_HI)     # shoulders
    d.ellipse((66, 66, 190, 190), outline=BLACK, width=6)


def render(draw):
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(img).ellipse((6, 6, S - 6, S - 6), fill=(12, 10, 8, 235))
    layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    glow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    draw(ImageDraw.Draw(layer), ImageDraw.Draw(glow))
    out = Image.alpha_composite(img, glow.filter(ImageFilter.GaussianBlur(10)))
    out = Image.alpha_composite(out, layer)
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).ellipse((6, 6, S - 6, S - 6), fill=255)
    out.putalpha(Image.composite(out.getchannel("A"), Image.new("L", (S, S), 0), mask))
    return out.resize((64, 64), Image.LANCZOS)


small = render(unit)
small.save(sys.argv[1])
if len(sys.argv) < 3:
    sys.exit()
from pathlib import Path
out_dir = Path(sys.argv[2])
small.resize((256, 256), Image.NEAREST).save(out_dir / "preview_big.png")
# What the minimap shows: 20x20 on a green map.
bg = Image.new("RGBA", (40, 40), (90, 110, 80, 255))
bg.alpha_composite(small.resize((20, 20), Image.LANCZOS), (10, 10))
bg.resize((160, 160), Image.NEAREST).save(out_dir / "preview_minimap.png")
