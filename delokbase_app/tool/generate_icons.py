"""Builds the browser icons from the brand artwork.

Source (made by the design side; these are the single source of truth):
  assets/images/delokbase-icon.png  square, opaque  → favicon, PWA, Apple touch icon
  assets/images/delokbase-logo.png  transparent mark → in-app logo (used directly)

Usage (from delokbase_app/):
  python tool/generate_icons.py          # web icons only
  python tool/generate_icons.py --ios        # also the iOS AppIcon set
  python tool/generate_icons.py --android    # also Android launcher + adaptive icons
  python tool/generate_icons.py --all        # everything

Needs Pillow (and numpy for --android).
"""

import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
ICON = ROOT / "assets/images/delokbase-icon.png"


def save(img: Image.Image, path: Path, size: int, opaque: bool = False):
    out = img.resize((size, size), Image.LANCZOS)
    if opaque:
        out = out.convert("RGB")
    path.parent.mkdir(parents=True, exist_ok=True)
    out.save(path, optimize=True)
    print(f"  {path.relative_to(ROOT)}  {size}px")


def main():
    icon = Image.open(ICON).convert("RGBA")
    web = ROOT / "web"
    save(icon, web / "favicon.png", 64)
    save(icon, web / "icons/apple-touch-icon.png", 180, opaque=True)
    for px in (192, 512):
        save(icon, web / f"icons/Icon-{px}.png", px)
        # The artwork is full-bleed with the mark inside the central ~70%,
        # which already sits in the maskable safe zone (80% circle).
        save(icon, web / f"icons/Icon-maskable-{px}.png", px, opaque=True)

    if "--android" in sys.argv or "--all" in sys.argv:
        android(icon)

    if "--ios" in sys.argv or "--all" in sys.argv:
        ios = ROOT / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
        sizes = {20: (1, 2, 3), 29: (1, 2, 3), 40: (1, 2, 3), 60: (2, 3), 76: (1, 2), 83.5: (2,), 1024: (1,)}
        for pts, scales in sizes.items():
            for s in scales:
                label = int(pts) if pts == int(pts) else pts
                save(icon, ios / f"Icon-App-{label}x{label}@{s}x.png", round(pts * s), opaque=True)


def split_layers(icon: Image.Image):
    """Separates the artwork into the white mark and the gradient behind it.

    Mark: alpha from how white each pixel is. Background: the artwork's
    gradient runs bottom-left → top-right, so sample it from non-mark pixels
    along that diagonal and repaint it without the mark.
    """
    import numpy as np

    rgb = np.asarray(icon.convert("RGB")).astype(np.float32)
    n = rgb.shape[0]
    whiteness = rgb.min(axis=2)
    # Anti-aliased edge: fully mark above 245, fully gradient below 200.
    alpha = np.clip((whiteness - 200) / 45, 0, 1)
    mark = np.zeros((n, n, 4), np.uint8)
    mark[..., :3] = 255
    mark[..., 3] = (alpha * 255).astype(np.uint8)

    y, x = np.mgrid[0:n, 0:n]
    t = (x + (n - 1 - y)) / (2 * (n - 1))  # 0 bottom-left … 1 top-right
    bins = 512
    idx = np.minimum((t * bins).astype(int), bins - 1)
    bg_px = alpha < 0.01
    sums = np.zeros((bins, 3))
    counts = np.zeros(bins)
    np.add.at(sums, idx[bg_px], rgb[bg_px])
    np.add.at(counts, idx[bg_px], 1)
    have = counts > 0
    centers = np.arange(bins)
    profile = np.stack(
        [np.interp(centers, centers[have], sums[have, c] / counts[have]) for c in range(3)], axis=1
    )
    background = profile[idx].astype(np.uint8)
    return Image.fromarray(mark, "RGBA"), Image.fromarray(background, "RGB")


def android(icon: Image.Image):
    """Legacy PNG launcher icons plus an adaptive icon (API 26+) with a
    monochrome layer for themed icons (Android 13+)."""
    res = ROOT / "android/app/src/main/res"
    # Legacy icons (pre-Android 8): the artwork itself.
    for folder, px in {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}.items():
        save(icon, res / f"mipmap-{folder}/ic_launcher.png", px, opaque=True)

    # Adaptive layers are 108dp; launchers show the central 72dp and mask
    # anything outside a 66dp safe circle. The mark is scaled to 50dp, ~70% of
    # the visible 72dp, matching its share of the original artwork.
    mark, background = split_layers(icon)
    bbox = mark.getchannel("A").getbbox()
    mark = mark.crop(bbox)
    for folder, scale in {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}.items():
        canvas = round(108 * scale)
        glyph = round(50 * scale)
        fg = Image.new("RGBA", (canvas, canvas), (0, 0, 0, 0))
        fg.paste(mark.resize((glyph, glyph), Image.LANCZOS), ((canvas - glyph) // 2,) * 2)
        out = res / f"drawable-{folder}"
        out.mkdir(parents=True, exist_ok=True)
        fg.save(out / "ic_launcher_foreground.png", optimize=True)
        # Monochrome uses only alpha; the system tints it.
        fg.save(out / "ic_launcher_monochrome.png", optimize=True)
        background.resize((canvas, canvas), Image.LANCZOS).save(out / "ic_launcher_background.png", optimize=True)
        print(f"  {out.relative_to(ROOT)}/ic_launcher_{{foreground,background,monochrome}}.png  {canvas}px")

    xml = """<?xml version="1.0" encoding="utf-8"?>
<!-- GENERATED by tool/generate_icons.py from assets/images/delokbase-icon.png -->
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@drawable/ic_launcher_background" />
    <foreground android:drawable="@drawable/ic_launcher_foreground" />
    <monochrome android:drawable="@drawable/ic_launcher_monochrome" />
</adaptive-icon>
"""
    anydpi = res / "mipmap-anydpi-v26"
    anydpi.mkdir(parents=True, exist_ok=True)
    (anydpi / "ic_launcher.xml").write_text(xml, encoding="utf-8")
    print(f"  {(anydpi / 'ic_launcher.xml').relative_to(ROOT)}")


if __name__ == "__main__":
    main()
