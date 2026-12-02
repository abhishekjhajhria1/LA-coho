#!/usr/bin/env python3
"""Generates every RepUp logo asset from one geometry source.

    cd rep_coach && python3 tool/brand/brand.py

Needs fonttools and Pillow (pip), and Node with Playwright for the PNGs.
Writes:
  assets/brand/        SVG masters: icon, mark, logo lockup
  android/.../res/     adaptive launcher icon (foreground, background,
                       monochrome), legacy mipmaps, notification icon
  ios/Runner/Assets.xcassets/  AppIcon set and launch image
  store/play/icon-512.png      Play Store icon
  lib/src/ui/repup_mark.g.dart the same geometry for the in-app mark
"""
import json
import math
import os
import subprocess
import tempfile

from fontTools.pens.basePen import BasePen
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont
from PIL import Image

INK = '#0A0A0B'
INK_LIFT = '#1C1B1F'
GOLD = '#CFB27C'
IVORY = '#F2EEE6'

# The mark on the 108-unit adaptive-icon canvas. Launchers show the circle of
# radius 33 around the centre; the mark stays well inside it.
CX = CY = 54.0
RING_R = 21.5
RING_W = 2.0
GAP_DEG = 21  # each side of 12 o'clock: the dot rises out of this gap
DOT_R = 2.9
DOT_CY = 29.2
GLYPH_SIZE = 35.3
BASELINE = 66.0
# Square crop around the mark, for the transparent mark and notification icon.
MARK_BOX = (28.0, 25.4, 52.0)

SERIF = 'assets/fonts/InstrumentSerif-Regular.ttf'
RES = 'android/app/src/main/res'
IOS_ICONS = 'ios/Runner/Assets.xcassets/AppIcon.appiconset'
IOS_LAUNCH = 'ios/Runner/Assets.xcassets/LaunchImage.imageset'


def num(v):
    s = f'{v:.2f}'.rstrip('0').rstrip('.')
    return '0' if s == '-0' else s


def glyph_path(text, size, x, baseline, centre=False):
    """SVG path data for [text] set in Instrument Serif, and its width."""
    font = TTFont(SERIF)
    glyphs = font.getGlyphSet()
    cmap = font.getBestCmap()
    scale = size / font['head'].unitsPerEm
    names = [cmap[ord(c)] for c in text]
    width = sum(font['hmtx'][n][0] for n in names) * scale
    if centre:
        # Centre the ink, not the advance width.
        from fontTools.pens.boundsPen import BoundsPen

        pen = BoundsPen(glyphs)
        glyphs[names[0]].draw(pen)
        x0, _, x1, _ = pen.bounds
        x -= (x0 + x1) / 2 * scale
    pen = SVGPathPen(glyphs, ntos=num)
    cursor = x
    for n in names:
        glyphs[n].draw(TransformPen(pen, (scale, 0, 0, -scale, cursor, baseline)))
        cursor += font['hmtx'][n][0] * scale
    return pen.getCommands(), width


def ring_path():
    a0 = math.radians(GAP_DEG)
    a1 = math.radians(360 - GAP_DEG)
    x0, y0 = CX + RING_R * math.sin(a0), CY - RING_R * math.cos(a0)
    x1, y1 = CX + RING_R * math.sin(a1), CY - RING_R * math.cos(a1)
    return f'M{num(x0)},{num(y0)} A{num(RING_R)},{num(RING_R)} 0 1,1 {num(x1)},{num(y1)}'


def dot_path():
    r = DOT_R
    return (
        f'M{num(CX - r)},{num(DOT_CY)} a{num(r)},{num(r)} 0 1,0 {num(2 * r)},0 '
        f'a{num(r)},{num(r)} 0 1,0 {num(-2 * r)},0z'
    )


R_PATH, _ = glyph_path('R', GLYPH_SIZE, CX, BASELINE, centre=True)


def mark_svg(ring=GOLD, letter=IVORY, ring_w=RING_W):
    return (
        f'<path d="{ring_path()}" fill="none" stroke="{ring}" '
        f'stroke-width="{num(ring_w)}" stroke-linecap="round"/>'
        f'<path d="{dot_path()}" fill="{ring}"/>'
        f'<path d="{R_PATH}" fill="{letter}"/>'
    )


BACKGROUND_SVG = (
    '<defs><radialGradient id="bg" cx="54" cy="41" r="81" '
    'gradientUnits="userSpaceOnUse">'
    f'<stop offset="0" stop-color="{INK_LIFT}"/>'
    f'<stop offset="1" stop-color="{INK}"/></radialGradient></defs>'
    '<rect x="-20" y="-20" width="148" height="148" fill="url(#bg)"/>'
)


def svg(view_box, body):
    return (
        '<svg xmlns="http://www.w3.org/2000/svg" '
        f'viewBox="{view_box}">{body}</svg>\n'
    )


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w') as f:
        f.write(text)


# --- SVG masters ------------------------------------------------------------

# Full-bleed square icon (Play Store, iOS): a little tighter than the
# adaptive canvas so the mark has presence once the store rounds the corners.
ICON_SVG = svg('6 6 96 96', BACKGROUND_SVG + mark_svg())
MX, MY, MS = MARK_BOX
MARK_SVG = svg(f'{num(MX)} {num(MY)} {num(MS)} {num(MS)}', mark_svg())
ROUND_SVG = svg(
    '0 0 108 108',
    '<clipPath id="c"><circle cx="54" cy="54" r="54"/></clipPath>'
    f'<g clip-path="url(#c)">{BACKGROUND_SVG}</g>'
    '<g transform="translate(54 54) scale(1.32) translate(-54 -54)">'
    f'{mark_svg()}</g>',
)
SQUARE_SVG = svg(
    '0 0 108 108',
    '<clipPath id="c"><rect width="108" height="108" rx="24"/></clipPath>'
    f'<g clip-path="url(#c)">{BACKGROUND_SVG}</g>'
    '<g transform="translate(54 54) scale(1.32) translate(-54 -54)">'
    f'{mark_svg()}</g>',
)


def logo_svg(background):
    """Mark plus the RepUp wordmark, on ink or transparent."""
    word, width = glyph_path('RepUp', 40, 0, 0)
    pad = 10
    mark_w = MS
    height = MS
    total = pad + mark_w + 10 + width + pad
    body = ''
    if background:
        body += (
            f'<rect width="{num(total)}" height="{num(height + 2 * pad)}" '
            f'rx="14" fill="{INK}"/>'
        )
    body += (
        f'<g transform="translate({num(pad - MX)} {num(pad - MY)})">'
        f'{mark_svg()}</g>'
        f'<g transform="translate({num(pad + mark_w + 10)} '
        f'{num(pad + height / 2 + 14)})"><path d="{word}" fill="{IVORY}"/></g>'
    )
    return svg(f'0 0 {num(total)} {num(height + 2 * pad)}', body)


# --- Android ------------------------------------------------------------------

XML_HEAD = '<?xml version="1.0" encoding="utf-8"?>\n'


def android_mark(ring, letter, ring_w=RING_W, indent='    '):
    i, j = indent, indent + '    '
    return (
        f'{i}<path\n{j}android:pathData="{ring_path()}"\n'
        f'{j}android:strokeColor="{ring}"\n'
        f'{j}android:strokeWidth="{num(ring_w)}"\n'
        f'{j}android:strokeLineCap="round" />\n'
        f'{i}<path\n{j}android:pathData="{dot_path()}"\n'
        f'{j}android:fillColor="{ring}" />\n'
        f'{i}<path\n{j}android:pathData="{R_PATH}"\n'
        f'{j}android:fillColor="{letter}" />\n'
    )


def android_vector(comment, size, viewport, body, extra_ns=''):
    return (
        XML_HEAD
        + f'<!-- {comment} Generated by tool/brand/brand.py. -->\n'
        + '<vector xmlns:android="http://schemas.android.com/apk/res/android"'
        + extra_ns
        + f'\n    android:width="{size}dp"\n    android:height="{size}dp"\n'
        + f'    android:viewportWidth="{viewport}"\n'
        + f'    android:viewportHeight="{viewport}">\n'
        + body
        + '</vector>\n'
    )


def argb(hex_rgb):
    return '#FF' + hex_rgb[1:]


def write_android():
    write(
        f'{RES}/drawable/ic_launcher_foreground.xml',
        android_vector(
            'RepUp mark: a rep ring whose dot rises out of it, around an R.',
            108,
            108,
            android_mark(argb(GOLD), argb(IVORY)),
        ),
    )
    write(
        f'{RES}/drawable/ic_launcher_monochrome.xml',
        android_vector(
            'Themed (monochrome) launcher icon; the launcher tints it.',
            108,
            108,
            android_mark('#FFFFFFFF', '#FFFFFFFF'),
        ),
    )
    write(
        f'{RES}/drawable/ic_launcher_background.xml',
        android_vector(
            'Launcher icon background: ink with a soft lift.',
            108,
            108,
            '    <path android:pathData="M0,0h108v108h-108z">\n'
            '        <aapt:attr name="android:fillColor">\n'
            '            <gradient\n'
            '                android:type="radial"\n'
            '                android:centerX="54"\n'
            '                android:centerY="41"\n'
            '                android:gradientRadius="81">\n'
            f'                <item android:offset="0" android:color="{argb(INK_LIFT)}" />\n'
            f'                <item android:offset="1" android:color="{argb(INK)}" />\n'
            '            </gradient>\n'
            '        </aapt:attr>\n'
            '    </path>\n',
            extra_ns='\n    xmlns:aapt="http://schemas.android.com/aapt"',
        ),
    )
    # Status-bar icon: white, cropped to the mark, with a bolder ring.
    write(
        f'{RES}/drawable/ic_stat_repup.xml',
        XML_HEAD
        + '<!-- Notification icon: the RepUp mark in white. Generated by tool/brand/brand.py. -->\n'
        + '<vector xmlns:android="http://schemas.android.com/apk/res/android"\n'
        + '    android:width="24dp"\n    android:height="24dp"\n'
        + f'    android:viewportWidth="{num(MS)}"\n    android:viewportHeight="{num(MS)}">\n'
        + f'    <group android:translateX="{num(-MX)}" android:translateY="{num(-MY)}">\n'
        + android_mark('#FFFFFFFF', '#FFFFFFFF', ring_w=3.4, indent='        ')
        + '    </group>\n</vector>\n',
    )
    adaptive = (
        XML_HEAD
        + '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        + '    <background android:drawable="@drawable/ic_launcher_background" />\n'
        + '    <foreground android:drawable="@drawable/ic_launcher_foreground" />\n'
        + '    <monochrome android:drawable="@drawable/ic_launcher_monochrome" />\n'
        + '</adaptive-icon>\n'
    )
    write(f'{RES}/mipmap-anydpi-v26/ic_launcher.xml', adaptive)
    write(f'{RES}/mipmap-anydpi-v26/ic_launcher_round.xml', adaptive)


# --- Flutter -------------------------------------------------------------------


class DartPathPen(BasePen):
    """Records the glyph as Flutter Path calls, in canvas units."""

    def __init__(self, glyphs, transform):
        super().__init__(glyphs)
        self.t = transform
        self.lines = []

    def _p(self, pt):
        a, b, c, d, e, f = self.t
        x, y = pt
        return num(a * x + c * y + e), num(b * x + d * y + f)

    def _moveTo(self, pt):
        self.lines.append('    ..moveTo(%s, %s)' % self._p(pt))

    def _lineTo(self, pt):
        self.lines.append('    ..lineTo(%s, %s)' % self._p(pt))

    def _qCurveToOne(self, p1, p2):
        self.lines.append('    ..quadraticBezierTo(%s, %s, %s, %s)' % (*self._p(p1), *self._p(p2)))

    def _curveToOne(self, p1, p2, p3):
        self.lines.append(
            '    ..cubicTo(%s, %s, %s, %s, %s, %s)' % (*self._p(p1), *self._p(p2), *self._p(p3))
        )

    def _closePath(self):
        self.lines.append('    ..close()')


def dnum(v):
    """A Dart double literal."""
    s = num(v)
    return s if '.' in s else s + '.0'


def write_dart():
    from fontTools.pens.boundsPen import BoundsPen

    font = TTFont(SERIF)
    glyphs = font.getGlyphSet()
    name = font.getBestCmap()[ord('R')]
    scale = GLYPH_SIZE / font['head'].unitsPerEm
    bounds = BoundsPen(glyphs)
    glyphs[name].draw(bounds)
    x0, _, x1, _ = bounds.bounds
    pen = DartPathPen(glyphs, (scale, 0, 0, -scale, CX - (x0 + x1) / 2 * scale, BASELINE))
    glyphs[name].draw(pen)
    write(
        'lib/src/ui/repup_mark.g.dart',
        '// GENERATED by tool/brand/brand.py. Do not edit.\n'
        '// The RepUp mark on the 108-unit adaptive-icon canvas.\n'
        "import 'dart:ui';\n\n"
        f'const kMarkCenter = Offset({dnum(CX)}, {dnum(CY)});\n'
        f'const kMarkRingRadius = {dnum(RING_R)};\n'
        f'const kMarkRingWidth = {dnum(RING_W)};\n'
        f'const kMarkGapDegrees = {dnum(GAP_DEG)};\n'
        f'const kMarkDot = Offset({dnum(CX)}, {dnum(DOT_CY)});\n'
        f'const kMarkDotRadius = {dnum(DOT_R)};\n'
        f'const kMarkBox = Rect.fromLTWH({dnum(MX)}, {dnum(MY)}, {dnum(MS)}, {dnum(MS)});\n\n'
        '/// The serif R, in canvas units.\n'
        'Path markLetterPath() => Path()\n' + '\n'.join(pen.lines) + ';\n',
    )


# --- Rendering ----------------------------------------------------------------


def render(jobs):
    tmp = tempfile.mkdtemp(prefix='repup-brand-')
    for i, job in enumerate(jobs):
        p = os.path.join(tmp, f'{i}.svg')
        write(p, job.pop('svg_text'))
        job['svg'] = p
    spec = os.path.join(tmp, 'jobs.json')
    write(spec, json.dumps(jobs))
    subprocess.run(['node', 'tool/brand/render.js', spec], check=True)


def main():
    write('assets/brand/repup-icon.svg', ICON_SVG)
    write('assets/brand/repup-mark.svg', MARK_SVG)
    write('assets/brand/repup-logo.svg', logo_svg(background=True))
    write('assets/brand/repup-logo-transparent.svg', logo_svg(background=False))
    write_android()
    write_dart()

    jobs = [{'svg_text': ICON_SVG, 'png': 'store/play/icon-512.png', 'size': 512}]
    densities = {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192}
    for d, px in densities.items():
        jobs.append({'svg_text': SQUARE_SVG, 'png': f'{RES}/mipmap-{d}/ic_launcher.png', 'size': px})
        jobs.append({'svg_text': ROUND_SVG, 'png': f'{RES}/mipmap-{d}/ic_launcher_round.png', 'size': px})

    with open(f'{IOS_ICONS}/Contents.json') as f:
        contents = json.load(f)
    ios_files = {}
    for image in contents['images']:
        points = float(image['size'].split('x')[0])
        px = round(points * int(image['scale'][0]))
        ios_files[image['filename']] = px
    for name, px in ios_files.items():
        jobs.append({'svg_text': ICON_SVG, 'png': f'{IOS_ICONS}/{name}', 'size': px})
    for suffix, scale in (('', 1), ('@2x', 2), ('@3x', 3)):
        jobs.append({
            'svg_text': MARK_SVG,
            'png': f'{IOS_LAUNCH}/LaunchImage{suffix}.png',
            'size': 120 * scale,
        })
    render(jobs)

    # App Store icons must not have an alpha channel.
    for name in ios_files:
        p = f'{IOS_ICONS}/{name}'
        Image.open(p).convert('RGB').save(p, optimize=True)
    Image.open('store/play/icon-512.png').convert('RGB').save('store/play/icon-512.png')
    print(f'{len(jobs)} images rendered')


if __name__ == '__main__':
    main()
