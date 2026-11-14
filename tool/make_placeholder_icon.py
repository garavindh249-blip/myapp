"""
Generates the placeholder launcher icon and its adaptive-icon layers (Step 9).

Three PNGs are produced, which is what a correct Android adaptive icon needs:

  assets/icon/app_icon.png             1024x1024  solid indigo + white cap
                                       (the LEGACY/Play-listing image)
  assets/icon/app_icon_foreground.png   1024x1024  TRANSPARENT + white cap
                                       (the adaptive foreground layer)
  assets/icon/app_icon_monochrome.png   1024x1024  TRANSPARENT + black cap
                                       (the themed-icon layer, Android 13+)

Reusing the solid square as the adaptive foreground (what the generator does by
default) is wrong: the launcher masks and scales that layer, so the cap would be
cramped and the mask would cut through the icon's own background instead of
around a centred glyph.

This is a PLACEHOLDER so the release is not blocked on artwork. Replace
assets/icon/app_icon.png with a real 1024x1024 PNG and re-run:

    flutter pub run flutter_launcher_icons

Run with:  python tool/make_placeholder_icon.py
"""

import os
from PIL import Image, ImageDraw

SIZE = 1024
INDIGO = (79, 70, 229, 255)   # 0xFF4F46E5 - AppTheme.primary
WHITE = (255, 255, 255, 255)
BLACK = (0, 0, 0, 255)
CLEAR = (0, 0, 0, 0)

ICON_DIR = os.path.join("assets", "icon")


def draw_cap(draw, colour, cx, cy, scale):
    """Draws a graduation cap centred on (cx, cy).

    `scale` shrinks the glyph relative to the 1024 canvas, which is how the
    foreground layer keeps the glyph inside the launcher's safe zone (Android
    masks roughly the outer 18% on each side).
    """
    def s(v):
        return int(v * scale)

    diamond_w = s(760)   # full width of the cap's top surface
    diamond_h = s(430)
    band = s(64)         # thickness of the cap board
    stroke = s(34)

    # Top surface: a diamond.
    draw.polygon([
        (cx, cy - diamond_h // 2),
        (cx + diamond_w // 2, cy),
        (cx, cy + diamond_h // 2),
        (cx - diamond_w // 2, cy),
    ], fill=colour)

    # Board edge: a thin band under the front half.
    draw.polygon([
        (cx - diamond_w // 2, cy),
        (cx, cy + diamond_h // 2),
        (cx + diamond_w // 2, cy),
        (cx + diamond_w // 2, cy + band),
        (cx, cy + diamond_h // 2 + band),
        (cx - diamond_w // 2, cy + band),
    ], fill=colour)

    # Head block hanging under the cap.
    head_w = s(240)
    head_top = cy + s(90)
    head_h = s(190)
    draw.rounded_rectangle(
        [cx - head_w // 2, head_top, cx + head_w // 2, head_top + head_h],
        radius=s(36),
        fill=colour,
    )

    # Tassel: cord from the right of the board, plus a knot at the end.
    tx = cx + s(280)
    ty = cy + s(140)
    draw.line([(tx, ty), (tx, ty + s(190))], fill=colour, width=stroke)
    knot = s(44)
    draw.ellipse([tx - knot, ty + s(190) - knot, tx + knot, ty + s(190) + knot],
                 fill=colour)


def save(img, name):
    path = os.path.join(ICON_DIR, name)
    img.save(path, "PNG")
    print(f"Wrote {path} ({img.size[0]}x{img.size[1]})")


os.makedirs(ICON_DIR, exist_ok=True)

# 1. Legacy / Play listing image: solid indigo, cap drawn large.
legacy = Image.new("RGBA", (SIZE, SIZE), INDIGO)
draw_cap(ImageDraw.Draw(legacy), WHITE, SIZE // 2, int(SIZE * 0.46), 1.0)
save(legacy, "app_icon.png")

# 2. Adaptive foreground: transparent, glyph inside the mask safe zone.
fg = Image.new("RGBA", (SIZE, SIZE), CLEAR)
draw_cap(ImageDraw.Draw(fg), WHITE, SIZE // 2, SIZE // 2, 0.62)
save(fg, "app_icon_foreground.png")

# 3. Themed (monochrome) layer for Android 13+ themed icons: transparent, and
#    BLACK because the system tints it to the user's palette.
mono = Image.new("RGBA", (SIZE, SIZE), CLEAR)
draw_cap(ImageDraw.Draw(mono), BLACK, SIZE // 2, SIZE // 2, 0.62)
save(mono, "app_icon_monochrome.png")

print("\nPlaceholder icon generated. Replace app_icon.png with real artwork when ready.")