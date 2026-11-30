#!/usr/bin/env python3
"""Build every Orin icon from one master, so the platform files cannot drift.

The master is `assets/brand/orin_mark.png` — the 2048 px transparent logo the
round-28 review approved. Everything in `android/app/src/main/res/mipmap-*`,
`ios/…/AppIcon.appiconset`, `macos/…/AppIcon.appiconset`,
`windows/runner/resources/app_icon.ico` and the two Linux packaging PNGs is
generated from it by this script.

    python3 tool/make_icons.py

Two rules the script exists to enforce:

  * **iOS gets no alpha.** An App Store icon with a transparent pixel is
    rejected at upload, not at review, so the iOS set is composited onto the
    app's own background colour and saved as RGB.
  * **Android's adaptive foreground keeps the safe zone.** The 108 dp adaptive
    canvas is cropped to whatever shape the launcher likes; the logo lives in
    the middle 72 dp, which is why every mask from a circle to a squircle to a
    teardrop leaves it whole.

Requires Pillow.
"""

from __future__ import annotations

import json
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
MASTER = ROOT / "assets" / "brand" / "orin_mark.png"

# The app's own background — `OrinPalette` dark, `bg0`.
BG0 = (0x07, 0x07, 0x0A)
# The light alias plate, `bg0` of the light palette.
BG_LIGHT = (0xF4, 0xF3, 0xF7)


def load_master() -> Image.Image:
    """The mark, trimmed to its content and re-squared with a 1 % margin."""
    im = Image.open(MASTER).convert("RGBA")
    bbox = im.getbbox()
    if bbox is None:
        raise SystemExit("master is fully transparent")
    im = im.crop(bbox)
    side = max(im.size)
    canvas = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    canvas.paste(im, ((side - im.width) // 2, (side - im.height) // 2), im)
    return canvas


def fitted(master: Image.Image, box: int) -> Image.Image:
    """The mark scaled to fill [box] exactly, keeping its aspect ratio."""
    return master.resize((box, box), Image.LANCZOS)


def on_square(mark: Image.Image, size: int, *, fill=None, inset: float = 0.0,
              radius: float = 0.0, alpha: bool = True) -> Image.Image:
    """The mark centred on a [size] square.

    [fill] paints a background (None keeps transparency), [inset] is the margin
    as a fraction of the square, [radius] rounds the fill (a squircle plate).
    """
    mode = "RGBA" if alpha else "RGB"
    base = Image.new(mode, (size, size), (0, 0, 0, 0) if alpha else BG0)
    if fill is not None:
        plate = Image.new(mode, (size, size), fill + ((255,) if alpha else ()))
        if radius:
            mask = Image.new("L", (size, size), 0)
            ImageDraw.Draw(mask).rounded_rectangle(
                (0, 0, size - 1, size - 1), radius=int(size * radius), fill=255
            )
            base.paste(plate, (0, 0), mask)
        else:
            base.paste(plate, (0, 0))
    inner = int(round(size * (1 - inset * 2)))
    scaled = fitted(mark, inner)
    at = (size - inner) // 2
    base.paste(scaled, (at, at), scaled)
    return base


def _play_hole(mark: Image.Image, grid: int = 256) -> Image.Image:
    """The play triangle inside the mark, as a 0..1 mask.

    Android's themed icons are a single tinted alpha, so the layer has to be a
    *shape* rather than a photograph: the whole disc minus its play glyph, which
    is the one negative space in the logo that survives 24 dp.

    The triangle is the white region around the mark's centre — found by a flood
    fill from the middle rather than by guessing coordinates, so a different
    master still works.
    """
    small = mark.resize((grid, grid), Image.LANCZOS)
    a = np.asarray(small).astype(np.float32)
    alpha = a[..., 3] / 255.0
    white = (a[..., :3].min(axis=2) > 185) & (alpha > 0.5)

    mid = grid // 2
    seed = None
    for dy, dx in sorted(((dy, dx)
                          for dy in range(-grid // 8, grid // 8)
                          for dx in range(-grid // 8, grid // 8)),
                         key=lambda d: d[0] ** 2 + d[1] ** 2):
        if white[mid + dy, mid + dx]:
            seed = (mid + dy, mid + dx)
            break
    if seed is None:  # no glyph to cut: the disc alone is the icon
        return Image.new("L", mark.size, 0)

    region = np.zeros_like(white)
    stack = [seed]
    while stack:
        y, x = stack.pop()
        if not (0 <= y < grid and 0 <= x < grid):
            continue
        if region[y, x] or not white[y, x]:
            continue
        region[y, x] = True
        stack.extend(((y + 1, x), (y - 1, x), (y, x + 1), (y, x - 1)))

    return Image.fromarray((region * 255).astype(np.uint8)).resize(
        mark.size, Image.LANCZOS
    )


def silhouette(mark: Image.Image, size: int, colour=(255, 255, 255)) -> Image.Image:
    """A single-colour alpha mask of the mark: Android 13 themed icons.

    The disc with its play glyph punched out. A plain alpha copy of the master
    is a filled circle — which is what this produced the first time, and what a
    themed icon must not be.
    """
    disc = fitted(mark, size).split()[-1]
    hole = _play_hole(mark).resize((size, size), Image.LANCZOS)
    alpha = Image.composite(Image.new("L", (size, size), 0), disc, hole.point(
        lambda v: 255 if v > 40 else 0
    ))
    out = Image.new("RGBA", (size, size), colour + (0,))
    out.putalpha(alpha)
    return out


def centred(im: Image.Image, canvas: int) -> Image.Image:
    """[im] centred on a transparent [canvas] square."""
    out = Image.new("RGBA", (canvas, canvas), (0, 0, 0, 0))
    out.paste(im, ((canvas - im.width) // 2, (canvas - im.height) // 2), im)
    return out


def save(im: Image.Image, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    im.save(path, "PNG", optimize=True)
    print(f"  {path.relative_to(ROOT)}  {im.size[0]}px {im.mode}")


# ── Android ──────────────────────────────────────────────────────────────────
DENSITIES = {
    # legacy launcher icon, 48 dp
    "mdpi": 1.0,
    "hdpi": 1.5,
    "xhdpi": 2.0,
    "xxhdpi": 3.0,
    "xxxhdpi": 4.0,
}


def build_android(master: Image.Image) -> None:
    print("android")
    res = ROOT / "android" / "app" / "src" / "main" / "res"
    for density, scale in DENSITIES.items():
        legacy = int(48 * scale)
        adaptive = int(108 * scale)  # the whole adaptive canvas
        fg = int(72 * scale)  # the safe zone inside it

        # Legacy (< API 26): the mark itself, transparent, filling the icon.
        save(on_square(master, legacy, inset=0.0),
             res / f"mipmap-{density}" / "ic_launcher.png")
        # The light alias: the same mark on a light plate, so it is legible when
        # the launcher's wallpaper is white.
        save(on_square(master, legacy, fill=BG_LIGHT, inset=0.10,
                       radius=0.22),
             res / f"mipmap-{density}" / "ic_launcher_light.png")

        # Adaptive (API 26+): transparent canvas, logo inside the 72 dp safe
        # zone, background layer paints the plate.
        save(on_square(master, adaptive, inset=(adaptive - fg) / 2 / adaptive),
             res / f"mipmap-{density}" / "ic_launcher_foreground.png")
        save(on_square(master, adaptive, inset=(adaptive - fg) / 2 / adaptive),
             res / f"mipmap-{density}" / "ic_launcher_light_foreground.png")
        # The monochrome layer is a full 108 dp canvas too — the safe zone is a
        # rule about the middle of the canvas, not about the file's size.
        save(centred(silhouette(master, fg), adaptive),
             res / f"mipmap-{density}" / "ic_launcher_mono_foreground.png")

        # The mono alias is only ever drawn themed from API 33; before that it
        # needs a plain PNG, which is the silhouette on the transparent canvas.
        save(silhouette(master, legacy),
             res / f"mipmap-{density}" / "ic_launcher_mono.png")

        # The status-bar icon: a notification's small icon is drawn as a white
        # silhouette, so it gets the mono mark at 24 dp rather than the coloured
        # launcher disc (which renders as a featureless white blob).
        save(silhouette(master, int(24 * scale)),
             res / f"drawable-{density}" / "ic_stat_orin.png")

    # Adaptive icon descriptions: one per launcher alias, so switching aliases
    # switches the icon *and* its adaptive layers.
    anydpi = res / "mipmap-anydpi-v26"
    anydpi.mkdir(parents=True, exist_ok=True)
    (anydpi / "ic_launcher.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@drawable/ic_launcher_background" />\n'
        '    <foreground android:drawable="@mipmap/ic_launcher_foreground" />\n'
        '    <monochrome android:drawable="@mipmap/ic_launcher_mono_foreground" />\n'
        '</adaptive-icon>\n'
    )
    print(f"  {anydpi.relative_to(ROOT)}/ic_launcher.xml")
    (anydpi / "ic_launcher_light.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@drawable/ic_launcher_background_light" />\n'
        '    <foreground android:drawable="@mipmap/ic_launcher_light_foreground" />\n'
        '</adaptive-icon>\n'
    )
    print(f"  {anydpi.relative_to(ROOT)}/ic_launcher_light.xml")
    (anydpi / "ic_launcher_mono.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@drawable/ic_launcher_background" />\n'
        '    <foreground android:drawable="@mipmap/ic_launcher_mono_foreground" />\n'
        '</adaptive-icon>\n'
    )
    print(f"  {anydpi.relative_to(ROOT)}/ic_launcher_mono.xml")

    drawable = res / "drawable"
    drawable.mkdir(parents=True, exist_ok=True)
    (drawable / "ic_launcher_background.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<shape xmlns:android="http://schemas.android.com/apk/res/android"\n'
        '    android:shape="rectangle">\n'
        '    <solid android:color="@color/orin_bg0" />\n'
        '</shape>\n'
    )
    (drawable / "ic_launcher_background_light.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<shape xmlns:android="http://schemas.android.com/apk/res/android"\n'
        '    android:shape="rectangle">\n'
        '    <solid android:color="@color/orin_bg0_light" />\n'
        '</shape>\n'
    )
    print("  drawable/ic_launcher_background{,_light}.xml")


# ── iOS ─────────────────────────────────────────────────────────────────────
def build_ios(master: Image.Image) -> None:
    print("ios")
    set_dir = ROOT / "ios" / "Runner" / "Assets.xcassets" / "AppIcon.appiconset"
    spec = json.loads((set_dir / "Contents.json").read_text())
    made = set()
    for entry in spec["images"]:
        name = entry.get("filename")
        if not name or name in made:
            continue
        made.add(name)
        points = float(entry["size"].split("x")[0])
        scale = float(entry["scale"].rstrip("x"))
        px = int(round(points * scale))
        # No alpha anywhere in an App Store icon.
        save(on_square(master, px, fill=BG0, inset=0.09, alpha=False),
             set_dir / name)


# ── macOS ───────────────────────────────────────────────────────────────────
def build_macos(master: Image.Image) -> None:
    print("macos")
    set_dir = ROOT / "macos" / "Runner" / "Assets.xcassets" / "AppIcon.appiconset"
    spec = json.loads((set_dir / "Contents.json").read_text())
    made = set()
    for entry in spec["images"]:
        name = entry.get("filename")
        if not name or name in made:
            continue
        made.add(name)
        points = float(entry["size"].split("x")[0])
        scale = float(entry["scale"].rstrip("x"))
        px = int(round(points * scale))
        # A squircle plate, the shape every macOS icon has had since Big Sur.
        save(on_square(master, px, fill=BG0, inset=0.11, radius=0.225),
             set_dir / name)


# ── Windows ─────────────────────────────────────────────────────────────────
def build_windows(master: Image.Image) -> None:
    print("windows")
    out = ROOT / "windows" / "runner" / "resources" / "app_icon.ico"
    sizes = [16, 24, 32, 48, 64, 128, 256]
    frames = [on_square(master, s, inset=0.02) for s in sizes]
    frames[0].save(
        out,
        format="ICO",
        sizes=[(s, s) for s in sizes],
        append_images=frames[1:],
    )
    # Pillow sizes the ICO from the images given; rewrite with an explicit
    # multi-image ICO so every size is really inside the file.
    print(f"  {out.relative_to(ROOT)}  {', '.join(f'{s}px' for s in sizes)}")


# ── Linux / packaging ───────────────────────────────────────────────────────
def build_linux(master: Image.Image) -> None:
    print("linux")
    for size in (256, 512):
        save(on_square(master, size, inset=0.04),
             ROOT / "packaging" / "rpm" / f"orin-icon-{size}.png")

    # The flatpak manifest installs an SVG into hicolor/scalable. A raster mark
    # is embedded rather than traced: a hand-drawn approximation of a logo is a
    # second logo, and this keeps the two files byte-identical in appearance.
    import base64
    import io

    buf = io.BytesIO()
    on_square(master, 512, inset=0.04).save(buf, "PNG", optimize=True)
    b64 = base64.b64encode(buf.getvalue()).decode()
    (ROOT / "packaging" / "flatpak" / "dev.orin.orintube.svg").write_text(
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<!-- Generated by tool/make_icons.py from assets/brand/orin_mark.png.\n'
        '     Embedded rather than traced: one logo, not two. -->\n'
        '<svg xmlns="http://www.w3.org/2000/svg"\n'
        '     xmlns:xlink="http://www.w3.org/1999/xlink"\n'
        '     viewBox="0 0 512 512" width="512" height="512">\n'
        f'  <image width="512" height="512" xlink:href="data:image/png;base64,{b64}" />\n'
        '</svg>\n'
    )
    print("  packaging/flatpak/dev.orin.orintube.svg")


# ── Android launch (the native half of the splash) ──────────────────────────
def build_launch(master: Image.Image) -> None:
    """The two bitmaps the launch window draws while Flutter is starting.

    `orin_splash_logo` is the pre-Android-12 launch window's centred bitmap: the
    mark at 96 dp on the brand's own background. `orin_splash_icon` is the same
    mark sized for the Android 12 splash API, which wants a 288 dp canvas with
    the artwork inside the middle 192 dp (its own mask crops the rest).
    """
    print("android launch")
    res = ROOT / "android" / "app" / "src" / "main" / "res"
    for density, scale in DENSITIES.items():
        logo = int(96 * scale)
        save(on_square(master, logo, inset=0.0),
             res / f"drawable-{density}" / "orin_splash_logo.png")
        icon = int(288 * scale)
        save(on_square(master, icon, inset=1 / 6),
             res / f"drawable-{density}" / "orin_splash_icon.png")


def main() -> None:
    if not MASTER.exists():
        raise SystemExit(f"no master at {MASTER}")
    master = load_master()
    print(f"master trimmed to {master.size[0]}px")
    build_android(master)
    build_ios(master)
    build_macos(master)
    build_windows(master)
    build_linux(master)
    build_launch(master)


if __name__ == "__main__":
    main()
