"""Generates Google Play Console Main Store Listing assets for Tday.

Outputs into docs/play_store/:
  01_app_icon_512x512.png           (512x512, copied from web/icons/Icon-512.png)
  02_feature_graphic_1024x500.png   (1024x500, 24-bit RGB)
  03_phone_01_home_1080x1920.png    (1080x1920, 24-bit RGB)
  04_phone_02_timeline_1080x1920.png
  05_phone_03_ledger_1080x1920.png
  06_phone_04_calendar_1080x1920.png
  07_phone_05_diary_ai_1080x1920.png
  08_phone_06_dark_mode_1080x1920.png
  09_tablet_01_home_1920x1200.png   (1920x1200, 24-bit RGB)
  10_tablet_02_timeline_1920x1200.png
  11_tablet_03_calendar_1920x1200.png
  12_tablet_04_ledger_dark_1920x1200.png

Usage, from the repo root:
  python tool/render_play_store_assets.py
"""

from __future__ import annotations

import html
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
SHOTS_DIR = ROOT.parent / ".shots"
OUT_DIR = ROOT / "docs" / "play_store"
ICON_512 = ROOT / "web" / "icons" / "Icon-512.png"
ICON_ROUNDED = ROOT / "assets" / "icon" / "icon_rounded.png"
FONT_PATH = Path(r"C:\Windows\Fonts\NotoSansKR-VF.ttf")

CHROME_CANDIDATES = [
    r"C:\Program Files\Google\Chrome\Application\chrome.exe",
    r"C:\Program Files (x86)\Google\Chrome\Application\chrome.exe",
    "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
    "google-chrome",
    "chromium",
]

MAX_BYTES = 8 * 1024 * 1024


def find_chrome() -> str:
    for candidate in CHROME_CANDIDATES:
        path = shutil.which(candidate) or (candidate if Path(candidate).exists() else None)
        if path:
            return path
    sys.exit("Google Chrome not found.")


def font_face_css() -> str:
    if FONT_PATH.exists():
        return (
            "@font-face {"
            "  font-family: 'NotoSansKR';"
            f"  src: url('{FONT_PATH.as_uri()}') format('truetype');"
            "  font-weight: 100 900;"
            "  font-style: normal;"
            "}"
        )
    return ""


def render_html_to_png(
    chrome: str,
    html_content: str,
    out_path: Path,
    width: int,
    height: int,
    tmp: Path,
) -> None:
    html_file = tmp / f"{out_path.stem}.html"
    raw_png = tmp / f"{out_path.stem}_raw.png"
    html_file.write_text(html_content, encoding="utf-8")

    # Add +120px height so Windows Chrome minimum window height never clips a 500px canvas.
    subprocess.run(
        [
            chrome,
            "--headless=new",
            "--disable-gpu",
            "--hide-scrollbars",
            "--force-device-scale-factor=1",
            f"--window-size={width},{height + 120}",
            f"--screenshot={raw_png}",
            html_file.as_uri(),
        ],
        check=True,
        capture_output=True,
    )

    with Image.open(raw_png) as img:
        cropped = img.crop((0, 0, width, height)).convert("RGB")
        cropped.save(out_path, format="PNG", optimize=True)


def build_feature_graphic_html() -> str:
    icon_uri = ICON_ROUNDED.as_uri()
    desktop_uri = (SHOTS_DIR / "desktop_home_light.png").as_uri()
    mobile_uri = (SHOTS_DIR / "mobile_home_light.png").as_uri()
    return f"""<!DOCTYPE html>
<html lang="ko">
<head>
<meta charset="utf-8">
<style>
{font_face_css()}
* {{ box-sizing: border-box; }}
html, body {{
  margin: 0;
  padding: 0;
  width: 1024px;
  height: 500px;
  overflow: hidden;
  font-family: 'NotoSansKR', 'Malgun Gothic', sans-serif;
}}
.canvas {{
  position: fixed;
  top: 0;
  left: 0;
  width: 1024px;
  height: 500px;
  overflow: hidden;
  background: linear-gradient(135deg, #F6F3FF 0%, #E6DFFF 54%, #D5C8FF 100%);
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: 48px 56px;
}}
.glow-a {{
  position: absolute;
  width: 420px;
  height: 420px;
  border-radius: 50%;
  background: radial-gradient(circle, rgba(177, 162, 236, 0.42) 0%, rgba(177, 162, 236, 0) 70%);
  top: -150px;
  right: 80px;
  pointer-events: none;
}}
.glow-b {{
  position: absolute;
  width: 340px;
  height: 340px;
  border-radius: 50%;
  background: radial-gradient(circle, rgba(255, 196, 138, 0.35) 0%, rgba(255, 196, 138, 0) 70%);
  bottom: -140px;
  left: -60px;
  pointer-events: none;
}}
.left {{
  position: relative;
  z-index: 2;
  width: 500px;
  display: flex;
  flex-direction: column;
  gap: 18px;
}}
.brand-row {{
  display: flex;
  align-items: center;
  gap: 14px;
}}
.brand-row img {{
  width: 52px;
  height: 52px;
  border-radius: 14px;
  box-shadow: 0 6px 18px rgba(42, 28, 92, 0.16);
}}
.brand-name {{
  font-size: 26px;
  font-weight: 800;
  color: #191528;
  letter-spacing: -0.02em;
}}
.pill {{
  display: inline-flex;
  align-items: center;
  padding: 6px 14px;
  border-radius: 999px;
  background: rgba(255, 255, 255, 0.85);
  border: 1.5px solid #D5C8FF;
  color: #2A1C5C;
  font-size: 12px;
  font-weight: 800;
  letter-spacing: 0.06em;
}}
h1 {{
  margin: 0;
  font-size: 42px;
  font-weight: 800;
  line-height: 1.22;
  color: #191528;
  letter-spacing: -0.03em;
  word-break: keep-all;
}}
.sub {{
  margin: 0;
  font-size: 16px;
  font-weight: 500;
  line-height: 1.5;
  color: #494263;
  word-break: keep-all;
}}
.chips {{
  display: flex;
  flex-wrap: wrap;
  gap: 8px;
  margin-top: 4px;
}}
.chip {{
  padding: 8px 14px;
  border-radius: 999px;
  background: #FFFFFF;
  color: #2A1C5C;
  font-size: 13px;
  font-weight: 700;
  box-shadow: 0 3px 10px rgba(42, 28, 92, 0.08);
}}
.right {{
  position: relative;
  z-index: 2;
  width: 410px;
  height: 404px;
}}
.desktop-card {{
  position: absolute;
  top: 24px;
  right: 0;
  width: 340px;
  height: 213px;
  border-radius: 16px;
  overflow: hidden;
  border: 3px solid #FFFFFF;
  box-shadow: 0 18px 42px rgba(26, 20, 56, 0.18);
  background: #FFFFFF;
}}
.desktop-card img {{
  width: 100%;
  height: 100%;
  object-fit: cover;
  display: block;
}}
.phone-frame {{
  position: absolute;
  left: 8px;
  bottom: -14px;
  width: 186px;
  height: 396px;
  border-radius: 28px;
  border: 6px solid #1E1B2E;
  background: #1E1B2E;
  overflow: hidden;
  box-shadow: 0 22px 48px rgba(26, 20, 56, 0.26);
}}
.phone-frame img {{
  width: 100%;
  height: 100%;
  object-fit: cover;
  display: block;
}}
</style>
</head>
<body>
  <div class="canvas">
    <div class="glow-a"></div>
    <div class="glow-b"></div>
    <div class="left">
      <div class="brand-row">
        <img src="{icon_uri}" alt="Tday">
        <span class="brand-name">Tday</span>
        <span class="pill">PRIVACY-FIRST AI LIFELOG</span>
      </div>
      <h1>하루를 기록하면,<br>AI가 정리합니다</h1>
      <p class="sub">외부 서버 없이 내 기기 안에서 동작하는 일과 · 가계부 · 캘린더</p>
      <div class="chips">
        <span class="chip">24시간 타임라인</span>
        <span class="chip">가계부 · 예산</span>
        <span class="chip">로컬 AI 일기</span>
        <span class="chip">캘린더 연동</span>
      </div>
    </div>
    <div class="right">
      <div class="desktop-card">
        <img src="{desktop_uri}" alt="Desktop Home">
      </div>
      <div class="phone-frame">
        <img src="{mobile_uri}" alt="Mobile Home">
      </div>
    </div>
  </div>
</body>
</html>
"""


def build_phone_card_html(
    *,
    bg: str,
    tag: str,
    title: str,
    subtitle: str,
    image_file: str,
    dark: bool = False,
) -> str:
    shot_uri = (SHOTS_DIR / image_file).as_uri()
    if dark:
        title_color = "#F5F2FF"
        sub_color = "#B9B1D6"
        pill_bg = "#2B2545"
        pill_fg = "#C7B9FF"
        pill_border = "#42396B"
        bezel_color = "#322C4A"
    else:
        title_color = "#191528"
        sub_color = "#4B4466"
        pill_bg = "#FFFFFF"
        pill_fg = "#3A2C70"
        pill_border = "rgba(42, 28, 92, 0.12)"
        bezel_color = "#1E1B2E"

    return f"""<!DOCTYPE html>
<html lang="ko">
<head>
<meta charset="utf-8">
<style>
{font_face_css()}
* {{ box-sizing: border-box; }}
html, body {{
  margin: 0;
  padding: 0;
  width: 1080px;
  height: 1920px;
  overflow: hidden;
  font-family: 'NotoSansKR', 'Malgun Gothic', sans-serif;
}}
.canvas {{
  position: fixed;
  top: 0;
  left: 0;
  width: 1080px;
  height: 1920px;
  overflow: hidden;
  background: {bg};
  display: flex;
  flex-direction: column;
  align-items: center;
}}
.header {{
  width: 100%;
  padding: 84px 72px 40px;
  display: flex;
  flex-direction: column;
  align-items: center;
  text-align: center;
  gap: 16px;
}}
.pill {{
  display: inline-block;
  padding: 10px 24px;
  border-radius: 999px;
  background: {pill_bg};
  border: 1.5px solid {pill_border};
  color: {pill_fg};
  font-size: 22px;
  font-weight: 800;
  letter-spacing: 0.06em;
}}
h1 {{
  margin: 0;
  font-size: 54px;
  font-weight: 800;
  line-height: 1.24;
  color: {title_color};
  letter-spacing: -0.03em;
  word-break: keep-all;
}}
.sub {{
  margin: 0;
  font-size: 28px;
  font-weight: 500;
  line-height: 1.4;
  color: {sub_color};
  word-break: keep-all;
}}
.phone-wrap {{
  margin-top: 8px;
  width: 688px;
  height: 1456px;
  border-radius: 56px;
  border: 14px solid {bezel_color};
  background: {bezel_color};
  overflow: hidden;
  box-shadow: 0 28px 70px rgba(26, 20, 56, 0.22);
}}
.phone-wrap img {{
  width: 660px;
  height: 1428px;
  object-fit: contain;
  display: block;
}}
</style>
</head>
<body>
  <div class="canvas">
    <div class="header">
      <span class="pill">{html.escape(tag)}</span>
      <h1>{html.escape(title)}</h1>
      <p class="sub">{html.escape(subtitle)}</p>
    </div>
    <div class="phone-wrap">
      <img src="{shot_uri}" alt="{html.escape(title)}">
    </div>
  </div>
</body>
</html>
"""


PHONE_CARDS = [
    {
        "filename": "03_phone_01_home_1080x1920.png",
        "bg": "#EFEAFF",
        "tag": "ALL-IN-ONE DASHBOARD",
        "title": "오늘 하루를 한눈에",
        "subtitle": "예산·활동 링부터 AI 오늘 브리핑까지",
        "image_file": "mobile_home_light.png",
        "dark": False,
    },
    {
        "filename": "04_phone_02_timeline_1080x1920.png",
        "bg": "#E7F3EE",
        "tag": "24-HOUR TIMELINE",
        "title": "분 단위 24시간 타임라인",
        "subtitle": "빠른 일과 기록과 자정 넘김 일정 자동 연결",
        "image_file": "mobile_timeline_light.png",
        "dark": False,
    },
    {
        "filename": "05_phone_03_ledger_1080x1920.png",
        "bg": "#E8F1FB",
        "tag": "SMART LEDGER",
        "title": "가계부 · 예산 · 정기 구독",
        "subtitle": "더치페이 정산과 월간 예산을 빈틈없이",
        "image_file": "mobile_ledger_light.png",
        "dark": False,
    },
    {
        "filename": "06_phone_04_calendar_1080x1920.png",
        "bg": "#FDF0E4",
        "tag": "CALENDAR & SYNC",
        "title": "캘린더 & Google 연동",
        "subtitle": "할 일 · 예정 · 루틴 스트릭을 한 화면에서",
        "image_file": "mobile_calendar_light.png",
        "dark": False,
    },
    {
        "filename": "07_phone_05_diary_ai_1080x1920.png",
        "bg": "#ECEEFC",
        "tag": "PRIVACY-FIRST AI",
        "title": "AI가 정리하는 하루 일기",
        "subtitle": "로컬 Ollama 기본 지원 · 선택형 BYOK 연결",
        "image_file": "mobile_diary_light.png",
        "dark": False,
    },
    {
        "filename": "08_phone_06_dark_mode_1080x1920.png",
        "bg": "#181526",
        "tag": "DARK MODE & SECURITY",
        "title": "편안한 다크 모드와 암호화",
        "subtitle": "외부 서버 없이 기기 내 AES-256-GCM 안전 보관",
        "image_file": "mobile_home_dark.png",
        "dark": True,
    },
]

TABLET_CARDS = [
    ("09_tablet_01_home_1920x1200.png", "desktop_home_light.png"),
    ("10_tablet_02_timeline_1920x1200.png", "desktop_timeline_light.png"),
    ("11_tablet_03_calendar_1920x1200.png", "desktop_calendar_light.png"),
    ("12_tablet_04_ledger_dark_1920x1200.png", "desktop_ledger_dark.png"),
]


def verify_outputs() -> None:
    print(f"{'File':<40} {'Size':>10} {'Mode':>5} {'Ratio':>6} {'Bytes':>10}")
    print("-" * 76)
    for path in sorted(OUT_DIR.glob("*.png")):
        size_bytes = path.stat().st_size
        with Image.open(path) as img:
            w, h = img.size
            ratio = max(w, h) / min(w, h)
            print(f"{path.name:<40} {f'{w}x{h}':>10} {img.mode:>5} {ratio:>6.2f} {size_bytes:>10,}")
            if path.name != "01_app_icon_512x512.png":
                assert img.mode == "RGB", f"{path.name} must be RGB, got {img.mode}"
            if path.name not in ("01_app_icon_512x512.png", "02_feature_graphic_1024x500.png"):
                assert ratio <= 2.0, f"{path.name} aspect ratio {ratio:.2f} > 2.0"
            assert size_bytes < MAX_BYTES, f"{path.name} exceeds 8 MB"


def main() -> None:
    chrome = find_chrome()
    OUT_DIR.mkdir(parents=True, exist_ok=True)

    # 1. App icon (512x512)
    shutil.copy2(ICON_512, OUT_DIR / "01_app_icon_512x512.png")

    with tempfile.TemporaryDirectory() as tmp_dir:
        tmp = Path(tmp_dir)

        # 2. Feature Graphic (1024x500)
        render_html_to_png(
            chrome,
            build_feature_graphic_html(),
            OUT_DIR / "02_feature_graphic_1024x500.png",
            1024,
            500,
            tmp,
        )

        # 3. Phone Screenshots (1080x1920)
        for card in PHONE_CARDS:
            render_html_to_png(
                chrome,
                build_phone_card_html(
                    bg=card["bg"],
                    tag=card["tag"],
                    title=card["title"],
                    subtitle=card["subtitle"],
                    image_file=card["image_file"],
                    dark=card["dark"],
                ),
                OUT_DIR / card["filename"],
                1080,
                1920,
                tmp,
            )

    # 4. Tablet Screenshots (1920x1200)
    for out_name, src_name in TABLET_CARDS:
        with Image.open(SHOTS_DIR / src_name) as img:
            resized = img.convert("RGB").resize((1920, 1200), Image.Resampling.LANCZOS)
            resized.save(OUT_DIR / out_name, format="PNG", optimize=True)

    verify_outputs()


if __name__ == "__main__":
    main()
