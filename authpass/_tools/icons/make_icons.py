#!/usr/bin/env python3
"""Makes the icons of all apps from the SVG files in docs/ux-audit/brand.

Needs rsvg-convert (brew install librsvg) and Pillow:

    python3 -m venv <venv>
    <venv>/bin/pip install -r authpass/_tools/icons/requirements.txt
    <venv>/bin/python authpass/_tools/icons/make_icons.py

Up to 32 px as shown on the screen, icons use the simpler key.
"""

import io
import re
import subprocess
from pathlib import Path

from PIL import Image, ImageChops

ROOT = Path(__file__).resolve().parents[3]
APP = ROOT / 'authpass'
BRAND = ROOT / 'docs/ux-audit/brand'
WINDOWS = APP / '_tools/windows'

CANVAS = 1024
SMALL = 32

# The keys, cut into bands. In the SVG files the bands only touch, which shows
# as a thin line at most sizes. Here the upper and lower parts reach below the
# middle band, which is drawn last. Android also needs this, because a clip
# path has rough edges there.
KEY = {
    'top': 'M0.25,318.74L53.71,51.45C59.69,21.53 85.96,0 116.47,0L320,0'
           'L430.31,220.62C441.15,242.3 463.31,256 487.55,256L487.55,318.74Z',
    'bottom': 'M832,321.26L832,505.6C832,509.13 829.13,512 825.6,512L774.4,512'
              'C770.87,512 768,509.13 768,505.6L768,454.4'
              'C768,450.87 765.13,448 761.6,448L710.4,448'
              'C706.87,448 704,450.87 704,454.4L704,569.6'
              'C704,573.13 701.13,576 697.6,576L646.4,576'
              'C642.87,576 640,573.13 640,569.6L640,390.4'
              'C640,386.87 637.13,384 633.6,384L487.55,384'
              'C463.31,384 441.15,397.7 430.31,419.38L320,640L116.47,640'
              'C85.96,640 59.69,618.47 53.71,588.55L0.25,321.26Z',
    'middle': 'M12.8,256L864,256C881.67,256 896,270.33 896,288L896,352'
              'C896,369.67 881.67,384 864,384L12.8,384L0.25,321.26'
              'C0.09,320.43 0.09,319.57 0.25,318.74Z',
}
KEY_SMALL = {
    'top': 'M64.8,475.7L118.4,180.6A64,64 0,0 1,181.4 128L418.3,128'
           'A48,48 0,0 1,461.3 154.5L562.7,357.5A48,48 0,0 0,605.7 384'
           'L605.7,475.7Z',
    'bottom': 'M904,484.3L904,576A8,8 0,0 0,896 584L896,808'
              'A24,24 0,0 1,872 832L728,832A24,24 0,0 1,704 808L704,584'
              'A8,8 0,0 0,696 576L605.7,576'
              'A48,48 0,0 0,562.7 602.5L461.3,805.5A48,48 0,0 1,418.3 832'
              'L181.4,832A64,64 0,0 1,118.4 779.4L64.8,484.3Z',
    'middle': 'M81.45,384L920,384A40,40 0,0 1,960 424L960,536'
              'A40,40 0,0 1,920 576L81.45,576L64.8,484.3'
              'A24,24 0,0 1,64.8 475.7Z',
}


def replace(text, old, new):
    assert text.count(old) == 1, f'{old} is not in the SVG file once'
    return text.replace(old, new)


def bands(svg):
    colors = re.findall(r'<path fill="(#\w{6})"', svg)
    assert len(colors) == 3, colors
    return dict(zip(('top', 'middle', 'bottom'), colors))


def inner(svg):
    return svg[svg.index('>') + 1:svg.rindex('</svg>')]


def document(content, size=CANVAS):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{size}" '
            f'height="{size}" viewBox="0 0 {size} {size}">{content}</svg>\n')


def render(svg, width, height=None):
    png = subprocess.run(
        ['rsvg-convert', '-w', str(width), '-h', str(height or width)],
        input=svg.encode(), stdout=subprocess.PIPE, check=True).stdout
    return Image.open(io.BytesIO(png)).convert('RGBA')


def load(name, key):
    svg = (BRAND / name).read_text()
    colors = bands(svg)
    cut = ''.join(f'<path fill="{colors[band]}" d="{key[band]}"/>'
                  for band in ('top', 'bottom', 'middle'))
    seamless = re.sub(r'<g clip-path=.*?</g>', cut, svg)
    seamless = re.sub(r'<clipPath .*?</clipPath>', '', seamless)
    difference = ImageChops.difference(
        render(svg, CANVAS).convert('L'),
        render(seamless, CANVAS).convert('L'))
    differing = sum(difference.histogram()[48:])
    assert differing < 20, f'{name}: the cut key differs in {differing} pixels'
    return seamless.strip(), colors


ICON, ICON_COLORS = load('authpass-icon.svg', KEY)
ICON_SMALL, _ = load('authpass-icon-small.svg', KEY_SMALL)
LOGO, LOGO_COLORS = load('authpass-logo.svg', KEY)
_, LOGO_DARK_COLORS = load('authpass-logo-dark.svg', KEY)

BACKGROUND = re.search(r'<rect [^>]*fill="(#\w{6})"', ICON).group(1)

# Tiles which fill the canvas.
SQUARE = ICON
SQUARE_SMALL = replace(ICON_SMALL, 'rx="200"', 'rx="0"')
TILE = replace(ICON, 'rx="0"', 'rx="200"')
TILE_SMALL = ICON_SMALL
CIRCLE = replace(ICON, 'rx="0"', 'rx="512"')

# The logo without a tile, in the middle of a square.
LOGO_SQUARE = document(f'<g transform="translate(64 192)">{inner(LOGO)}</g>')


def mac(square):
    """Apple's shape: 824 of 1024 with its rounded corners, and a shadow."""
    side = 824
    r = 185.4
    corner = [
        (-1.52866, 0), (-1.08849, 0), (-0.86841, 0), (-0.66993, 0.06550),
        (-0.63149, 0.07491),
        (-0.37282, 0.16906), (-0.16906, 0.37282), (-0.07491, 0.63149),
        (-0.06550, 0.66993),
        (0, 0.86841), (0, 1.08849), (0, 1.52866),
    ]
    path = ''
    for turn in range(4):
        points = []
        for x, y in corner:
            x, y = side / 2 + x * r, -side / 2 + y * r
            for _ in range(turn):
                x, y = -y, x
            points.append(f'{x + 512:.2f},{y + 512:.2f}')
        p = points
        path += (f'{"L" if path else "M"}{p[0]}C{p[1]} {p[2]} {p[3]}L{p[4]}'
                 f'C{p[5]} {p[6]} {p[7]}L{p[8]}C{p[9]} {p[10]} {p[11]}')
    path += 'Z'
    return document(
        '<filter id="s" x="-20%" y="-20%" width="140%" height="140%">'
        '<feGaussianBlur stdDeviation="14"/></filter>'
        f'<clipPath id="m"><path d="{path}"/></clipPath>'
        f'<path d="{path}" transform="translate(0 12)" opacity="0.3" '
        'filter="url(#s)"/>'
        '<g clip-path="url(#m)"><g transform="translate(100 100) '
        f'scale({side / CANVAS})">{inner(square)}</g></g>')


def inset(svg, scale):
    offset = CANVAS * (1 - scale) / 2
    return document(f'<g transform="translate({offset} {offset}) '
                    f'scale({scale})">{inner(svg)}</g>')


def save(image, path):
    path.parent.mkdir(parents=True, exist_ok=True)
    image.save(path, optimize=True)
    print(path.relative_to(ROOT))


def save_opaque(image, path):
    """iOS and the App Store refuse icons with transparency."""
    assert image.getextrema()[3] == (255, 255), path
    save(image.convert('RGB'), path)


def save_text(text, path):
    path.write_text(text)
    print(path.relative_to(ROOT))


def save_ico(path, sizes):
    images = [render(TILE_SMALL if size <= SMALL else TILE, size)
              for size in sizes]
    # Old parts of Windows and the installer read PNG only at 256 px.
    pngs = [image for image in images if image.width == 256]
    data = io.BytesIO()
    entries = []
    for image in images:
        part = io.BytesIO()
        image.save(part, 'ICO', sizes=[image.size],
                   bitmap_format='png' if image in pngs else 'bmp')
        icon = part.getvalue()
        entries.append((icon[6:18], icon[22:]))
    offset = 6 + 16 * len(entries)
    data.write(b'\0\0\1\0' + len(entries).to_bytes(2, 'little'))
    for header, content in entries:
        data.write(header + offset.to_bytes(4, 'little'))
        offset += len(content)
    for _, content in entries:
        data.write(content)
    path.write_bytes(data.getvalue())
    print(path.relative_to(ROOT))


def vector(key, colors, size, viewport, scale, center, alphas=None):
    """An Android drawable with the key in the middle of the viewport."""
    x, y = (viewport / 2 - c * scale for c in center)
    paths = ''.join(
        f'''
    <path
        android:fillColor="{colors[band]}"'''
        + (f'\n        android:fillAlpha="{alphas[band]}"' if alphas else '')
        + f'''
        android:pathData="{key[band]}" />'''
        for band in ('top', 'bottom', 'middle'))
    return f'''<?xml version="1.0" encoding="utf-8"?>
<!-- Made by _tools/icons/make_icons.py -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="{size}dp"
    android:height="{size}dp"
    android:viewportWidth="{viewport}"
    android:viewportHeight="{viewport}">
  <group
      android:scaleX="{scale:.6g}"
      android:scaleY="{scale:.6g}"
      android:translateX="{x:.6g}"
      android:translateY="{y:.6g}">{paths}
  </group>
</vector>
'''


def android():
    main = APP / 'android/app/src/main'
    res = main / 'res'
    middle = (448, 320)
    # Launchers show the inner 72 of 108 dp, and at least a circle of 66 dp.
    # The key fills as much of the 72 as of the canvas in authpass-icon.svg.
    scale = 0.8 * 72 / CANVAS
    assert 'scale(0.8)' in ICON
    save_text(vector(KEY, ICON_COLORS, 108, 108, scale, middle),
              res / 'drawable/ic_launcher_foreground.xml')
    # Android gives it one color, so the bands differ in opacity.
    save_text(vector(KEY, dict.fromkeys(KEY, '#FFFFFF'), 108, 108, scale,
                     middle, {'top': 0.7, 'middle': 1, 'bottom': 0.5}),
              res / 'drawable/ic_launcher_monochrome.xml')
    # On the white start screen.
    save_text(vector(KEY, LOGO_COLORS, 108, 108, scale, middle),
              res / 'drawable/launch_logo.xml')
    # In AutoFill menus and passkey windows, at about 22 dp.
    for folder, colors in (('drawable', LOGO_COLORS),
                           ('drawable-night', LOGO_DARK_COLORS)):
        (res / folder).mkdir(exist_ok=True)
        save_text(vector(KEY_SMALL, colors, 128, CANVAS, 1, (512, 480)),
                  res / folder / 'ic_logo.xml')
    save_text(f'''<?xml version="1.0" encoding="utf-8"?>
<resources>
    <color name="ic_launcher_background">{BACKGROUND}</color>
</resources>
''', res / 'values/ic_launcher_background.xml')
    # Before Android 8, and for Google Play.
    for density, size in (('m', 48), ('h', 72), ('xh', 96), ('xxh', 144),
                          ('xxxh', 192)):
        folder = res / f'mipmap-{density}dpi'
        save(render(inset(TILE, 40 / 48), size), folder / 'ic_launcher.png')
        save(render(inset(CIRCLE, 44 / 48), size),
             folder / 'ic_launcher_round.png')
    save(render(SQUARE, 512), main / 'ic_launcher-playstore.png')
    save(render(SQUARE, 512), main / 'ic_launcher-web.png')


def ios():
    runner = APP / 'ios/Runner'
    # Files for 20 and 29 pt. 40 px is also listed for old iPads at 40 pt.
    small = {20, 29, 40, 58, 60, 87}
    for size in (20, 29, 40, 50, 57, 58, 60, 72, 76, 80, 87, 100, 114, 120,
                 144, 152, 167, 180, 1024):
        save_opaque(render(SQUARE_SMALL if size in small else SQUARE, size),
                    runner / f'Assets.xcassets/AppIcon.appiconset/{size}.png')
    save_opaque(render(SQUARE, 80), runner / 'kdbx_doc_type.png')
    save_text(LOGO_SQUARE, runner / 'AuthPassMacLogo.svg')
    for scale, name in ((1, ''), (2, '@2x'), (3, '@3x')):
        save(render(LOGO_SQUARE, 128 * scale), runner /
             f'Assets.xcassets/LaunchImage.imageset/LaunchImage{name}.png')


def macos():
    for size in (16, 32, 64, 128, 256, 512, 1024):
        # 64 px is 32 pt on a Retina screen.
        svg = mac(SQUARE_SMALL if size <= 2 * SMALL else SQUARE)
        save(render(svg, size), APP /
             f'macos/Runner/Assets.xcassets/AppIcon.appiconset/{size}.png')


def windows():
    sizes = (16, 24, 32, 48, 256)
    portable = WINDOWS / 'portableapps/App/AppInfo'
    for path in (APP / 'windows/runner/resources/authpass_logo.ico',
                 WINDOWS / 'authpass-logo.ico', portable / 'appicon.ico'):
        save_ico(path, sizes)
    for size in (16, 32, 75, 128):
        save(render(TILE_SMALL if size <= SMALL else TILE, size),
             portable / f'appicon_{size}.png')


def linux():
    save(render(TILE, 512), ROOT / 'snap/gui/authpass.png')
    save(render(TILE, 512), ROOT / 'metadata/linux/app.authpass.AuthPass.png')
    save_text(TILE + '\n', ROOT / 'debian/opt/authpass/icon.svg')


def web():
    folder = APP / 'web'
    save(render(TILE_SMALL, 32), folder / 'favicon.png')
    save_ico(folder / 'favicon.ico', (48, 32, 16))
    for size in (192, 512):
        save(render(TILE, size),
             folder / f'icons/authpass-launcher-{size}.png')
        # Android and iOS cut the corners of these.
        save_opaque(render(SQUARE, size),
                    folder / f'icons/authpass-maskable-{size}.png')


def chrome():
    folder = ROOT / 'browser_extensions/autofill/src'
    for size in (16, 32, 48):
        save(render(TILE_SMALL if size <= SMALL else TILE, size),
             folder / f'icon{size}.png')
    # The Chrome Web Store wants 96 px with 16 px around them.
    save(render(inset(TILE, 96 / 128), 128), folder / 'icon128.png')


def fdroid():
    icons = sorted((ROOT / 'metadata/android').glob('**/icon.png'))
    assert icons
    for path in icons:
        save(render(TILE, 512), path)


def in_app():
    save_text(LOGO_SQUARE, ROOT / '_docs/authpass-logo.svg')
    logo = document(f'<g transform="translate(64 0)">{inner(LOGO)}</g>')
    logo = replace(logo, 'height="1024" viewBox="0 0 1024 1024"',
                   'height="640" viewBox="0 0 1024 640"')
    path = APP / 'assets/images/authpass-logo-fit-512w.webp'
    render(logo, 512, 320).save(path, lossless=True)
    print(path.relative_to(ROOT))


android()
ios()
macos()
windows()
linux()
web()
chrome()
fdroid()
in_app()
