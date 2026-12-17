"""Renders the Tday app icon sources (assets/icon/*.svg) and PNGs.

The icon is a spiral diary ("lifelog") whose page carries a "T" for today,
with a peach bookmark and an AI sparkle at the corner.
Colors come from lib/theme/tday_colors.dart (chartLavender #B1A2EC,
tertiaryContainer #E7E0FB, tertiary #6E5BB8, onTertiaryContainer #2A1C5C,
chartPeach #FFC48A).

Outputs (1024x1024), consumed by flutter_launcher_icons (see pubspec.yaml):
  icon.png             full-bleed square: Android legacy, iOS, web
  icon_rounded.png     rounded square, transparent corners: Windows
  icon_macos.png       macOS-style padded rounded square
  icon_background.png  background colour only: Android adaptive background
  icon_foreground.png  mark only, transparent: Android adaptive foreground
  icon_monochrome.png  white mark, transparent: Android 13+ themed icon

Requires Google Chrome (headless) and Pillow. Usage, from the repo root:
  python tool/render_app_icon.py
Chrome screenshots have no alpha channel, so each transparent variant is
rendered on white and on black and the alpha is recovered from the difference.
"""

from __future__ import annotations

import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image, ImageChops

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "icon"
SIZE = 1024
CHROME_CANDIDATES = [
    r"C:\Program Files\Google\Chrome\Application\chrome.exe",
    r"C:\Program Files (x86)\Google\Chrome\Application\chrome.exe",
    "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
    "google-chrome",
    "chromium",
]

BACKGROUND = "#B1A2EC"
PAGE = "#FFFFFF"
SPINE = "#E7E0FB"
INK = "#6E5BB8"
RING = "#2A1C5C"
ACCENT = "#FFC48A"

# Shapes of the mark, drawn in a 1024 frame. Their bounding box (with the
# sparkle's outline) is centred at (568, 543); mark() recentres and scales it.
NOTEBOOK = '<rect x="232" y="202" width="460" height="620" rx="64"/>'
SPINE_PATH = '<path d="M232 266 A64 64 0 0 1 296 202 H332 V822 H296 A64 64 0 0 1 232 758 Z"/>'
RINGS = "".join(
    f'<circle cx="282" cy="{y}" r="27"/>' for y in (322, 442, 562, 682)
)
BOOKMARK = '<path d="M572 202 H644 V364 L608 334 L572 364 Z"/>'
T_BAR = '<rect x="384" y="410" width="256" height="80" rx="40"/>'
T_STEM = '<rect x="472" y="410" width="80" height="270" rx="40"/>'
SPARKLE = (
    '<path d="M742 572 Q770 694 892 722 Q770 750 742 872 '
    'Q714 750 592 722 Q714 694 742 572 Z"/>'
)
SPARKLE_OUTLINE = 26


def _fill(shape: str, color: str) -> str:
    return f'<g fill="{color}">{shape}</g>'


def mark(scale: float, mono: bool = False) -> str:
    """The diary mark, centred on the 1024 canvas and scaled about it."""
    frame = f"translate(512 512) scale({scale}) translate(-568 -543)"
    if not mono:
        body = (
            _fill(NOTEBOOK, PAGE)
            + _fill(SPINE_PATH, SPINE)
            + _fill(RINGS, RING)
            + _fill(BOOKMARK, ACCENT)
            + _fill(T_BAR + T_STEM, INK)
            + f'<g fill="{ACCENT}" stroke="{PAGE}" stroke-width="{SPARKLE_OUTLINE}" '
            f'stroke-linejoin="round">{SPARKLE}</g>'
        )
        return f'\n  <g transform="{frame}">{body}</g>'
    # Themed icons are one colour: cut the details out of the white page.
    cutouts = (
        _fill(RINGS + T_BAR + T_STEM, "#000")
        + f'<g fill="#000" stroke="#000" stroke-width="{SPARKLE_OUTLINE * 2}" '
        f'stroke-linejoin="round">{SPARKLE}</g>'
    )
    return (
        f'\n  <defs><mask id="cut" maskUnits="userSpaceOnUse" x="0" y="0" '
        f'width="{SIZE}" height="{SIZE}">'
        f'<g transform="{frame}">{_fill(NOTEBOOK, "#FFF")}{cutouts}</g></mask></defs>'
        f'\n  <rect width="{SIZE}" height="{SIZE}" fill="#FFFFFF" mask="url(#cut)"/>'
        f'\n  <g transform="{frame}">{_fill(SPARKLE, "#FFFFFF")}</g>'
    )


def svg(body: str) -> str:
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {SIZE} {SIZE}" '
        f'width="{SIZE}" height="{SIZE}">{body}\n</svg>\n'
    )


VARIANTS: dict[str, tuple[str, bool]] = {
    # name: (svg body, has transparency)
    "icon": (f'\n  <rect width="1024" height="1024" fill="{BACKGROUND}"/>{mark(1.04)}', False),
    "icon_rounded": (
        f'\n  <rect width="1024" height="1024" rx="230" fill="{BACKGROUND}"/>{mark(1.04)}',
        True,
    ),
    "icon_macos": (
        f'\n  <rect x="100" y="100" width="824" height="824" rx="185" fill="{BACKGROUND}"/>'
        f"{mark(0.8)}",
        True,
    ),
    # Adaptive icons show the centre 2/3 of the canvas (masked); keep the mark
    # well inside that safe zone.
    "icon_background": (f'\n  <rect width="1024" height="1024" fill="{BACKGROUND}"/>', False),
    "icon_foreground": (mark(0.66), True),
    "icon_monochrome": (mark(0.66, mono=True), True),
}


def find_chrome() -> str:
    for candidate in CHROME_CANDIDATES:
        path = shutil.which(candidate) or (candidate if Path(candidate).exists() else None)
        if path:
            return path
    sys.exit("Google Chrome not found.")


def screenshot(chrome: str, html: Path, png: Path) -> Image.Image:
    subprocess.run(
        [
            chrome,
            "--headless=new",
            "--disable-gpu",
            "--hide-scrollbars",
            f"--window-size={SIZE},{SIZE}",
            f"--screenshot={png}",
            html.as_uri(),
        ],
        check=True,
        capture_output=True,
    )
    return Image.open(png).convert("RGB")


def render(chrome: str, svg_path: Path, transparent: bool, tmp: Path) -> Image.Image:
    def on(background: str) -> Image.Image:
        html = tmp / f"{svg_path.stem}_{background}.html"
        html.write_text(
            "<html><body style='margin:0;background:" + background + "'>"
            f"<img src='{svg_path.as_uri()}' width='{SIZE}' height='{SIZE}' "
            "style='display:block'></body></html>",
            encoding="utf-8",
        )
        return screenshot(chrome, html, tmp / f"{svg_path.stem}_{background}.png")

    on_black = on("black")
    if not transparent:
        return on_black.convert("RGBA")
    on_white = on("white")
    # white - black = 255 * (1 - alpha) per channel; use the max channel.
    diff = ImageChops.subtract(on_white, on_black).convert("L")
    alpha = diff.point(lambda v: 255 - v)

    # Un-premultiply: colour = on_black / alpha.
    def flat(image: Image.Image):
        # Pillow 12 added get_flattened_data; getdata is deprecated there.
        return getattr(image, "get_flattened_data", image.getdata)()

    pixels = []
    for (r, g, b), a in zip(flat(on_black), flat(alpha)):
        if a == 0:
            pixels.append((0, 0, 0, 0))
        else:
            pixels.append(tuple(min(255, round(c * 255 / a)) for c in (r, g, b)) + (a,))
    out = Image.new("RGBA", (SIZE, SIZE))
    out.putdata(pixels)
    return out


def main() -> None:
    chrome = find_chrome()
    OUT.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp_dir:
        tmp = Path(tmp_dir)
        for name, (body, transparent) in VARIANTS.items():
            svg_path = OUT / f"{name}.svg"
            svg_path.write_text(svg(body), encoding="utf-8")
            image = render(chrome, svg_path, transparent, tmp)
            image.save(OUT / f"{name}.png")
            print(f"wrote {svg_path.relative_to(ROOT)} and {name}.png")


if __name__ == "__main__":
    main()
