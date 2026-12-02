#!/usr/bin/env python3
"""Builds the Play Store graphics for every listing language.

    cd rep_coach
    REPUP_SHOTS=/tmp/shots REPUP_SHOTS_SCALE=3 \\
      REPUP_SHOTS_FALLBACK_FONT=/path/NotoSansDevanagari-Regular.ttf \\
      flutter test test/screenshots_test.dart          # once per language,
                                                       # with REPUP_SHOTS_LANG
    python3 tool/store/graphics.py /tmp/shots /path/NotoSansDevanagari-Regular.ttf

Writes fastlane/metadata/android/<locale>/images/: featureGraphic.png
(1024x500), icon.png (512x512) and phoneScreenshots/*.jpg (1080x1920, 9:16).
Needs Pillow and Node with Playwright (see tool/brand/render.js).
"""
import json
import os
import shutil
import subprocess
import sys
import tempfile

from PIL import Image

ROOT = os.path.abspath('.')
FONTS = f'{ROOT}/assets/fonts'

# (screenshot name from test/screenshots_test.dart, caption per language).
# Screens are cropped to their top, except those listed in BOTTOM.
BOTTOM = {'06-workout'}
SHOTS = [
    ('01-onboarding', {
        'en': 'Your private coach.',
        'hi': 'आपका निजी कोच।',
        'es': 'Tu entrenador privado.',
        'fr': 'Votre coach privé.',
        'de': 'Dein privater Coach.',
    }),
    ('03-train', {
        'en': 'A session made for today.',
        'hi': 'आज के लिए बना सेशन।',
        'es': 'Una sesión pensada para hoy.',
        'fr': 'Une séance pensée pour aujourd’hui.',
        'de': 'Eine Einheit, gemacht für heute.',
    }),
    ('06-workout', {
        'en': 'Every rep counted. Every rep coached.',
        'hi': 'हर रेप गिना गया। हर रेप पर कोचिंग।',
        'es': 'Cada repetición contada. Y corregida.',
        'fr': 'Chaque répétition comptée. Et coachée.',
        'de': 'Jede Wiederholung gezählt. Und gecoacht.',
    }),
    ('09-summary', {
        'en': 'See how you did, and how to recover.',
        'hi': 'देखिए कैसा रहा, और रिकवरी कैसे करें।',
        'es': 'Mira cómo te fue y cómo recuperarte.',
        'fr': 'Votre bilan, et comment récupérer.',
        'de': 'Wie es lief, und wie du dich erholst.',
    }),
    ('13-reminders', {
        'en': 'Water, meals and breaks, right on time.',
        'hi': 'पानी, भोजन और ब्रेक, ठीक समय पर।',
        'es': 'Agua, comidas y pausas, a su hora.',
        'fr': 'Eau, repas et pauses, au bon moment.',
        'de': 'Wasser, Essen und Pausen, genau rechtzeitig.',
    }),
    ('07-crew', {
        'en': 'Train with friends, phone to phone.',
        'hi': 'दोस्तों के साथ ट्रेनिंग, फ़ोन से फ़ोन।',
        'es': 'Entrena con amigos, de teléfono a teléfono.',
        'fr': 'Entre amis, de téléphone à téléphone.',
        'de': 'Mit Freunden, von Handy zu Handy.',
    }),
    ('11-progress', {
        'en': 'Levels, badges and records.',
        'hi': 'लेवल, बैज और रिकॉर्ड।',
        'es': 'Niveles, insignias y récords.',
        'fr': 'Niveaux, badges et records.',
        'de': 'Level, Abzeichen und Rekorde.',
    }),
]

TAGLINE = {
    'en': ('Train with quiet precision.', 'Counts every rep. Coaches your form. Stays on your phone.'),
    'hi': ('शांत सटीकता के साथ ट्रेन करें।', 'हर रेप की गिनती। फ़ॉर्म पर कोचिंग। सब आपके फ़ोन पर।'),
    'es': ('Entrena con serena precisión.', 'Cuenta cada repetición. Corrige tu técnica. Todo en tu teléfono.'),
    'fr': ('Entraînez-vous avec une précision discrète.', 'Compte chaque répétition. Corrige votre forme. Reste sur votre téléphone.'),
    'de': ('Trainiere mit ruhiger Präzision.', 'Zählt jede Wiederholung. Korrigiert deine Haltung. Bleibt auf deinem Handy.'),
}

LOCALES = {'en': 'en-US', 'hi': 'hi-IN', 'es': 'es-ES', 'fr': 'fr-FR', 'de': 'de-DE'}


def css(deva):
    return f"""
@font-face {{ font-family: Serif; src: url(file://{FONTS}/InstrumentSerif-Regular.ttf); }}
@font-face {{ font-family: Sans; src: url(file://{FONTS}/Inter-Variable.ttf); }}
@font-face {{ font-family: Deva; src: url(file://{deva}); }}
html, body {{ margin: 0; }}
body {{ background: radial-gradient(120% 70% at 50% 0%, #1C1B1F 0%, #0A0A0B 70%);
       color: #F2EEE6; overflow: hidden; }}
.serif {{ font-family: Serif, Deva, serif; font-weight: 400; }}
.sans {{ font-family: Sans, Deva, sans-serif; }}
"""


def mark(size):
    svg = open(f'{ROOT}/assets/brand/repup-mark.svg').read()
    return svg.replace('<svg ', f'<svg width="{size}" height="{size}" ')


def screenshot_html(lang, caption, image, deva, bottom=False):
    tracking = '0.02em' if lang == 'hi' else '0.32em'
    # Bottom-anchored screens get a complete frame that ends above the edge.
    frame = 'height: 1300px;' if bottom else ''
    img = 'position: absolute; bottom: 0;' if bottom else ''
    return f"""<!doctype html><html><head><meta charset="utf-8"><style>{css(deva)}
body {{ width: 1080px; height: 1920px; position: relative; }}
.top {{ position: absolute; top: 118px; left: 90px; right: 90px; text-align: center; }}
.brand {{ display: inline-flex; align-items: center; gap: 14px; color: #CFB27C;
          font-size: 24px; letter-spacing: {tracking}; text-transform: uppercase; }}
h1 {{ margin: 34px 0 0; font-size: 80px; line-height: 1.06; letter-spacing: -0.5px;
      text-wrap: balance; }}
.phone {{ position: absolute; top: 560px; left: 130px; width: 820px; {frame}
          border-radius: 64px; overflow: hidden; border: 2px solid #3A3A3E;
          box-shadow: 0 40px 120px rgba(0,0,0,.55), 0 0 0 10px #131314; }}
.phone img {{ display: block; width: 100%; {img} }}
</style></head><body>
<div class="top"><div class="brand sans">{mark(34)}<span>RepUp</span></div>
<h1 class="serif">{caption}</h1></div>
<div class="phone"><img src="file://{image}"></div>
</body></html>"""


def feature_html(lang, deva):
    title, sub = TAGLINE[lang]
    return f"""<!doctype html><html><head><meta charset="utf-8"><style>{css(deva)}
body {{ width: 1024px; height: 500px; display: flex; align-items: center;
        background: radial-gradient(90% 120% at 22% 40%, #1E1D22 0%, #0A0A0B 72%); }}
.mark {{ margin-left: 96px; flex: none; }}
.text {{ margin-left: 56px; margin-right: 72px; }}
.word {{ font-size: 92px; line-height: 1; }}
.title {{ margin-top: 18px; font-size: 38px; line-height: 1.15; color: #CFB27C; }}
.sub {{ margin-top: 18px; font-size: 19px; line-height: 1.45; color: #A7A195; }}
</style></head><body>
<div class="mark">{mark(250)}</div>
<div class="text"><div class="word serif">RepUp</div>
<div class="title serif">{title}</div><div class="sub sans">{sub}</div></div>
</body></html>"""


def main():
    shots_dir, deva = sys.argv[1], sys.argv[2]
    tmp = tempfile.mkdtemp(prefix='repup-store-')
    jobs, outputs = [], []
    for lang, locale in LOCALES.items():
        images = f'fastlane/metadata/android/{locale}/images'
        shutil.rmtree(f'{images}/phoneScreenshots', ignore_errors=True)
        os.makedirs(f'{images}/phoneScreenshots', exist_ok=True)
        shutil.copy('store/play/icon-512.png', f'{images}/icon.png')
        page = f'{tmp}/feature-{lang}.html'
        open(page, 'w', encoding='utf-8').write(feature_html(lang, deva))
        jobs.append({'html': page, 'png': f'{images}/featureGraphic.png', 'width': 1024, 'height': 500})
        suffix = '' if lang == 'en' else f'-{lang}'
        for i, (name, captions) in enumerate(SHOTS, 1):
            raw = os.path.abspath(f'{shots_dir}/{name}{suffix}.png')
            page = f'{tmp}/{lang}-{i}.html'
            open(page, 'w', encoding='utf-8').write(
                screenshot_html(lang, captions[lang], raw, deva, bottom=name in BOTTOM)
            )
            png = f'{tmp}/{lang}-{i}.png'
            jobs.append({'html': page, 'png': png, 'width': 1080, 'height': 1920})
            outputs.append((png, f'{images}/phoneScreenshots/{i}_{name[3:]}.jpg'))
    spec = f'{tmp}/jobs.json'
    json.dump(jobs, open(spec, 'w'))
    subprocess.run(['node', 'tool/brand/render.js', spec], check=True)
    for png, jpg in outputs:
        Image.open(png).convert('RGB').save(jpg, quality=90, optimize=True, progressive=True)
    for lang, locale in LOCALES.items():
        p = f'fastlane/metadata/android/{locale}/images/featureGraphic.png'
        Image.open(p).convert('RGB').save(p, optimize=True)
    print(f'{len(jobs)} graphics')


if __name__ == '__main__':
    main()
