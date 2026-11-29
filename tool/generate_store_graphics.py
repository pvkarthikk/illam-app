#!/usr/bin/env python3
"""Generates Google Play Store Feature Graphic (1024x500 RGB) and framed 9:16
phone screenshots (1080x1920 RGB) from docs/assets/screenshot/*.png."""

from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter, ImageFont, features

ROOT = Path(__file__).resolve().parent.parent
OUT_IMAGES = ROOT / 'fastlane' / 'metadata' / 'android' / 'en-US' / 'images'
PHONE_OUT = OUT_IMAGES / 'phoneScreenshots'
SRC_SCREENSHOTS = ROOT / 'docs' / 'assets' / 'screenshot'
ICON_PATH = OUT_IMAGES / 'icon.png'

FONTS = {
    'serif': ROOT / 'docs' / 'assets' / 'fonts' / 'YoungSerif-Regular.ttf',
    'bold': Path('/usr/share/fonts/truetype/inter-zorin-os/Inter-Bold.ttf'),
    'semibold': Path('/usr/share/fonts/truetype/inter-zorin-os/Inter-SemiBold.ttf'),
    'medium': Path('/usr/share/fonts/truetype/inter-zorin-os/Inter-Medium.ttf'),
    'regular': Path('/usr/share/fonts/truetype/inter-zorin-os/Inter-Regular.ttf'),
    'tamil_bold': Path('/usr/share/fonts/truetype/noto/NotoSansTamil-Bold.ttf'),
    'fallback_bold': Path('/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf'),
    'fallback_reg': Path('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'),
}


def load_font(key: str, size: int) -> ImageFont.FreeTypeFont:
    path = FONTS[key]
    if not path.exists():
        path = FONTS['fallback_bold' if 'bold' in key or key == 'serif' else 'fallback_reg']
    return ImageFont.truetype(str(path), size)


# Illam palette (lib/core/design/nest_colors.dart)
PAPER = (244, 236, 223)
PAPER_2 = (235, 224, 206)
INK = (29, 42, 33)
INK_2 = (71, 84, 74)
PRIMARY = (35, 80, 58)
PRIMARY_DEEP = (23, 56, 40)
PRIMARY_CARD = (43, 95, 70)
ON_PRIMARY = (255, 248, 236)
PRIMARY_SOFT = (220, 232, 218)
ACCENT = (217, 143, 28)
ACCENT_LIGHT = (240, 180, 78)
BEZEL = (24, 34, 27)
BEZEL_EDGE = (68, 84, 72)

SLIDES = [
    (
        '01_today.png',
        'Your home at a glance',
        'Daily focus, house-help check-ins & quick widgets',
    ),
    (
        '02_lists.png',
        'Smart shopping lists',
        'Auto-grouped aisles, Store Mode & one-tap share',
    ),
    (
        '03_tasks.png',
        'Todos, routines & trips',
        'Shared chores, due reminders & family packing lists',
    ),
    (
        '04_meals.png',
        'Weekly meals & recipes',
        'Plan menus and add missing ingredients in a tap',
    ),
    (
        '05_money.png',
        'Spends & Bill Scanner',
        'Track ₹ spends offline, scan receipts & budgets',
    ),
    (
        '06_staff_attendance.png',
        'Help at home & daily flow',
        'Check in house help, review menus & ready orders',
    ),
]


def round_mask(size: tuple[int, int], radius: int) -> Image.Image:
    w, h = size
    scale = 2
    mask = Image.new('L', (w * scale, h * scale), 0)
    draw = ImageDraw.Draw(mask)
    draw.rounded_rectangle(
        (0, 0, w * scale - 1, h * scale - 1),
        radius=radius * scale,
        fill=255,
    )
    return mask.resize((w, h), Image.Resampling.LANCZOS)


def paste_rounded(
    canvas: Image.Image,
    overlay: Image.Image,
    xy: tuple[int, int],
    radius: int,
) -> None:
    mask = round_mask(overlay.size, radius)
    canvas.paste(overlay.convert('RGB'), xy, mask)


def draw_kolam_dots(
    draw: ImageDraw.ImageDraw,
    x0: int,
    y0: int,
    cols: int,
    rows: int,
    step: int,
    r: int,
    color: tuple[int, int, int],
) -> None:
    for row in range(rows):
        for col in range(cols):
            cx = x0 + col * step
            cy = y0 + row * step
            draw.ellipse((cx - r, cy - r, cx + r, cy + r), fill=color)


def build_feature_graphic() -> Path:
    W, H = 1024, 500
    canvas = Image.new('RGBA', (W, H), PRIMARY + (255,))
    draw = ImageDraw.Draw(canvas)

    # Subtle diagonal depth band & kolam dot texture on right
    draw.polygon(
        [(580, 0), (W, 0), (W, H), (440, H)],
        fill=PRIMARY_DEEP + (255,),
    )
    draw_kolam_dots(draw, 46, 34, 6, 4, 24, 2, (46, 102, 74, 180))
    draw_kolam_dots(draw, 840, 36, 7, 5, 24, 2, (38, 86, 62, 200))

    # Top warm gold accent bar
    draw.rectangle((0, 0, W, 6), fill=ACCENT + (255,))

    # App icon card on left
    if ICON_PATH.exists():
        icon = Image.open(ICON_PATH).convert('RGBA').resize((88, 88), Image.Resampling.LANCZOS)
        # Soft icon shadow
        shadow = Image.new('RGBA', (104, 104), (0, 0, 0, 0))
        ImageDraw.Draw(shadow).rounded_rectangle((8, 8, 96, 96), radius=22, fill=(10, 22, 16, 110))
        shadow = shadow.filter(ImageFilter.GaussianBlur(6))
        canvas.alpha_composite(shadow, (50, 56))
        icon_mask = round_mask((88, 88), 20)
        canvas.paste(icon, (58, 60), icon_mask)

    font_title = load_font('serif', 58)
    font_tamil = load_font('tamil_bold', 28)
    font_tagline = load_font('bold', 27)
    font_sub = load_font('regular', 20)
    font_pill = load_font('semibold', 16)

    # Wordmark "Illam" + Tamil "இல்லம்" beside icon
    draw.text((168, 52), 'Illam', font=font_title, fill=ON_PRIMARY)
    if features.check('raqm'):
        title_box = draw.textbbox((168, 52), 'Illam', font=font_title)
        draw.text((title_box[2] + 16, 76), 'இல்லம்', font=font_tamil, fill=ACCENT_LIGHT)

    draw.text(
        (168, 122),
        'Offline-first household app',
        font=font_tagline,
        fill=ACCENT_LIGHT,
    )

    # Gold divider
    draw.rounded_rectangle((58, 184, 140, 189), radius=3, fill=ACCENT + (255,))

    # Subtitle
    draw.text(
        (58, 206),
        'Shared routines, groceries, spends, meal plans & house-help pay.\n'
        'Private on your family’s phones — syncs over home Wi-Fi.',
        font=font_sub,
        fill=PRIMARY_SOFT,
        spacing=8,
    )

    # Feature pills grid
    pills = [
        'Todos & Trips',
        'Lists & Store Mode',
        'Meals & Recipes',
        'Spends & Bill Scan',
        'Staff Pay & Leave',
        'No Accounts · No Ads',
    ]
    px, py = 58, 304
    max_x = 588
    for label in pills:
        tb = draw.textbbox((0, 0), label, font=font_pill)
        pw = (tb[2] - tb[0]) + 28
        ph = 36
        if px + pw > max_x:
            px = 58
            py += ph + 12
        draw.rounded_rectangle(
            (px, py, px + pw, py + ph),
            radius=18,
            fill=PRIMARY_CARD + (255,),
            outline=(143, 208, 168, 90),
            width=1,
        )
        draw.text((px + 14, py + 8), label, font=font_pill, fill=ON_PRIMARY)
        px += pw + 10

    # Embedded phone preview on the right (01_today.png)
    hero_path = SRC_SCREENSHOTS / '01_today.png'
    if hero_path.exists():
        src = Image.open(hero_path).convert('RGB')
        screen_w = 276
        screen_h = round(screen_w * src.height / src.width)
        screen = src.resize((screen_w, screen_h), Image.Resampling.LANCZOS)

        frame_pad = 10
        fw = screen_w + frame_pad * 2
        fh = screen_h + frame_pad * 2
        fx, fy = 684, 34

        shadow = Image.new('RGBA', (fw + 40, fh + 40), (0, 0, 0, 0))
        ImageDraw.Draw(shadow).rounded_rectangle(
            (20, 20, 20 + fw, 20 + fh),
            radius=32,
            fill=(8, 16, 12, 140),
        )
        shadow = shadow.filter(ImageFilter.GaussianBlur(12))
        canvas.alpha_composite(shadow, (fx - 20, fy - 14))

        draw.rounded_rectangle(
            (fx, fy, fx + fw, fy + fh),
            radius=30,
            fill=BEZEL + (255,),
            outline=BEZEL_EDGE + (255,),
            width=2,
        )
        paste_rounded(canvas, screen, (fx + frame_pad, fy + frame_pad), radius=22)

    out_path = OUT_IMAGES / 'featureGraphic.png'
    OUT_IMAGES.mkdir(parents=True, exist_ok=True)
    canvas.convert('RGB').save(out_path, format='PNG', optimize=True)
    return out_path


def build_phone_screenshot(filename: str, title: str, subtitle: str) -> Path:
    src_path = SRC_SCREENSHOTS / filename
    if not src_path.exists():
        raise FileNotFoundError(f'Missing source screenshot: {src_path}')

    W, H = 1080, 1920
    canvas = Image.new('RGBA', (W, H), PAPER + (255,))
    draw = ImageDraw.Draw(canvas)

    # Subtle background warmth & corner kolam dots
    draw.rectangle((0, 0, W, 12), fill=PRIMARY + (255,))
    draw.rectangle((0, 12, W, 17), fill=ACCENT + (255,))
    draw_kolam_dots(draw, 44, 52, 4, 3, 22, 2, (206, 194, 175))
    draw_kolam_dots(draw, W - 120, 52, 4, 3, 22, 2, (206, 194, 175))

    font_headline = load_font('serif', 54)
    font_sub = load_font('medium', 28)

    # Centered headline + gold accent bar + subtitle
    hb = draw.textbbox((0, 0), title, font=font_headline)
    hx = (W - (hb[2] - hb[0])) // 2
    draw.text((hx, 74), title, font=font_headline, fill=INK)

    draw.rounded_rectangle((W // 2 - 48, 152, W // 2 + 48, 158), radius=3, fill=ACCENT + (255,))

    sb = draw.textbbox((0, 0), subtitle, font=font_sub)
    sx = (W - (sb[2] - sb[0])) // 2
    draw.text((sx, 178), subtitle, font=font_sub, fill=INK_2)

    # Scaled crisp device screenshot inside rounded bezel
    src = Image.open(src_path).convert('RGB')
    screen_h = 1520
    screen_w = round(screen_h * src.width / src.height)
    screen = src.resize((screen_w, screen_h), Image.Resampling.LANCZOS)

    bezel = 16
    fw = screen_w + bezel * 2
    fh = screen_h + bezel * 2
    fx = (W - fw) // 2
    fy = 272

    shadow = Image.new('RGBA', (fw + 70, fh + 70), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle(
        (35, 35, 35 + fw, 35 + fh),
        radius=52,
        fill=(29, 42, 33, 64),
    )
    shadow = shadow.filter(ImageFilter.GaussianBlur(18))
    canvas.alpha_composite(shadow, (fx - 35, fy - 20))

    draw.rounded_rectangle(
        (fx, fy, fx + fw, fy + fh),
        radius=48,
        fill=BEZEL + (255,),
        outline=BEZEL_EDGE + (255,),
        width=2,
    )
    # Subtle speaker slot & side buttons hint on top bezel
    draw.rounded_rectangle(
        (W // 2 - 40, fy + 6, W // 2 + 40, fy + 10),
        radius=2,
        fill=(55, 68, 59, 255),
    )
    paste_rounded(canvas, screen, (fx + bezel, fy + bezel), radius=36)

    out_path = PHONE_OUT / filename
    PHONE_OUT.mkdir(parents=True, exist_ok=True)
    canvas.convert('RGB').save(out_path, format='PNG', optimize=True)
    return out_path


def main() -> None:
    fg = build_feature_graphic()
    print(f'Generated {fg.relative_to(ROOT)}')
    for filename, title, subtitle in SLIDES:
        out = build_phone_screenshot(filename, title, subtitle)
        print(f'Generated {out.relative_to(ROOT)}')


if __name__ == '__main__':
    main()
