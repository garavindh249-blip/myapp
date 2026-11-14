"""
Derives the release launcher-icon layers from the real artwork `assets/app.png`.

WHY THIS SCRIPT EXISTS
======================

`assets/app.png` is the artwork the release ships, but it is NOT a launcher
icon master as-is:

    * it is 548x455 -- wider than it is tall, and
    * 57% of it is transparent padding around a centred emblem.

`flutter_launcher_icons` resizes its input straight to a SQUARE by calling
`image.copyResize(width: N, height: N)`, with no aspect-ratio preservation. Fed
`assets/app.png` directly it would stretch the emblem ~20% taller than it is
wide (a circle would render as a vertical ellipse).

So this script performs the one normalisation that is required to feed the
generator faithfully: it crops the transparent padding to the artwork's content
bounding box and centres that content on a SQUARE, aspect-preserving canvas. It
does NOT redraw, recolour or otherwise alter the artwork, and it NEVER writes to
`assets/app.png` (that file stays the untouched source of truth).

It then produces the three layers a correct Android adaptive icon needs, using
the exact same conventions as `tool/make_placeholder_icon.py` (the placeholder
generator this replaces):

    assets/icon/app_icon.png             1024x1024  the artwork on its own
                                                    background colour (legacy /
                                                    Play-listing image)
    assets/icon/app_icon_foreground.png  1024x1024  TRANSPARENT + emblem scaled
                                                    into the launcher's safe zone
    assets/icon/app_icon_monochrome.png  1024x1024  TRANSPARENT + black emblem
                                                    silhouette (Android 13+
                                                    themed icons)

After running this, regenerate every Android density with:

    flutter pub run flutter_launcher_icons

Run with:  python tool/make_app_icon.py
"""

import os
from collections import Counter

from PIL import Image

SIZE = 1024
SRC = os.path.join("assets", "app.png")
ICON_DIR = os.path.join("assets", "icon")

# The generated mipmap-anydpi-v26/ic_launcher.xml wraps the foreground drawable
# in `<inset android:inset="16%" />` (flutter_launcher_icons' default), so the
# drawable is already scaled to 68% when the launcher draws it. Sizing the
# artwork to 90% of this canvas therefore lands it at ~0.61 of the final icon --
# the 66dp "safe zone" Google recommends inside the 108dp adaptive canvas, which
# every launcher mask is guaranteed to keep visible.
#
# (The placeholder used 0.62 here, which double-shrank to ~0.42 once the 16%
# inset above was applied; that is why the old glyph looked undersized.)
FOREGROUND_SCALE = 0.90
LEGACY_SCALE = 0.86

# A pixel this bright is treated as part of the emblem for the monochrome layer
# (the artwork is a light emblem on a dark background).
MONO_LUMA_THRESHOLD = 110


def dominant_opaque_colour(image):
    """The artwork's own background colour, for the legacy tile.

    Falls back to a neutral dark slate when the image has no clearly dominant
    opaque colour, so the tile never ends up transparent-by-accident.
    """
    counts = Counter()
    pixels = image.load()
    # Sample on a grid: the exact mode does not need every one of ~250k pixels.
    for y in range(0, image.height, 2):
        for x in range(0, image.width, 2):
            r, g, b, a = pixels[x, y]
            if a > 200:
                counts[(r // 8 * 8, g // 8 * 8, b // 8 * 8)] += 1
    if not counts:
        return (28, 38, 47, 255)
    r, g, b = counts.most_common(1)[0][0]
    return (r, g, b, 255)


def fit_on_square(content, scale):
    """Scales `content` to `scale` of a SIZE square and centres it, transparent.

    Aspect ratio is preserved: the longer side becomes `scale * SIZE`, the
    shorter side is derived from it. Nothing is cropped or stretched.
    """
    longest = max(content.width, content.height)
    target = max(1, int(SIZE * scale))
    factor = target / longest
    resized = content.resize(
        (max(1, round(content.width * factor)), max(1, round(content.height * factor))),
        Image.LANCZOS,
    )
    canvas = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    canvas.alpha_composite(
        resized,
        ((SIZE - resized.width) // 2, (SIZE - resized.height) // 2),
    )
    return canvas


def emblem_silhouette(content):
    """A black, transparent-background silhouette of the bright emblem.

    Android tints the monochrome layer to the user's palette, so only the shape
    matters. Using the bright region isolates the emblem from the dark badge it
    sits on; if the artwork has no bright region, the whole opaque shape is used
    instead so the themed icon is never blank.
    """
    grey = content.convert("L")
    alpha = content.getchannel("A")
    mask = Image.new("L", content.size, 0)
    mask_px = mask.load()
    grey_px = grey.load()
    alpha_px = alpha.load()
    bright = 0
    for y in range(content.height):
        for x in range(content.width):
            if alpha_px[x, y] > 128 and grey_px[x, y] >= MONO_LUMA_THRESHOLD:
                mask_px[x, y] = 255
                bright += 1

    # ~0.4% of the content is the floor below which the bright region is
    # treated as noise rather than the emblem.
    if bright < (content.width * content.height) * 0.004:
        mask = alpha.point(lambda v: 255 if v > 128 else 0)

    black = Image.new("RGBA", content.size, (0, 0, 0, 255))
    black.putalpha(mask)
    return black


def save(image, name):
    path = os.path.join(ICON_DIR, name)
    image.save(path, "PNG")
    print(f"Wrote {path} ({image.size[0]}x{image.size[1]})")


def main():
    art = Image.open(SRC).convert("RGBA")
    print(f"Source {SRC}: {art.width}x{art.height}")

    bbox = art.getbbox()
    if bbox is None:
        raise SystemExit(f"{SRC} is fully transparent; nothing to derive.")
    content = art.crop(bbox)
    print(f"Content bounding box: {bbox} -> {content.width}x{content.height}")

    backdrop = dominant_opaque_colour(content)
    print(f"Backdrop colour: #{backdrop[0]:02X}{backdrop[1]:02X}{backdrop[2]:02X}")

    os.makedirs(ICON_DIR, exist_ok=True)

    # 1. Legacy / Play-listing image: the artwork on its own background colour,
    #    filling the square (no launcher mask is applied to this one).
    legacy = Image.new("RGBA", (SIZE, SIZE), backdrop)
    legacy.alpha_composite(fit_on_square(content, LEGACY_SCALE))
    save(legacy, "app_icon.png")

    # 2. Adaptive foreground: transparent, emblem inside the mask safe zone.
    save(fit_on_square(content, FOREGROUND_SCALE), "app_icon_foreground.png")

    # 3. Themed (monochrome) layer for Android 13+.
    save(fit_on_square(emblem_silhouette(content), FOREGROUND_SCALE),
         "app_icon_monochrome.png")

    print("\nIcon layers generated from assets/app.png.")
    print("Run: flutter pub run flutter_launcher_icons")


if __name__ == "__main__":
    main()
