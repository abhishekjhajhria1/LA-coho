#!/usr/bin/env python3
"""Builds store/privacy-policy.html from store/privacy-policy.md.

    cd rep_coach && python3 tool/store/privacy_html.py   (needs: pip install markdown)

The page is self-contained, so it can be hosted anywhere (GitHub Pages, any
static host) and its address pasted into Play Console.
"""
import markdown

body = markdown.markdown(open('store/privacy-policy.md', encoding='utf-8').read())
page = f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>RepUp privacy policy</title>
<style>
  :root {{ --ink:#0A0A0B; --ivory:#F2EEE6; --stone:#A7A195; --gold:#CFB27C; --line:#29292C; }}
  html {{ background: var(--ink); }}
  body {{ margin: 0 auto; max-width: 680px; padding: 48px 20px 80px; color: var(--stone);
         font: 16px/1.6 -apple-system, "Segoe UI", Roboto, "Noto Sans", sans-serif; }}
  h1 {{ color: var(--ivory); font: 400 40px/1.1 Georgia, "Times New Roman", serif; margin: 0 0 8px; }}
  h2 {{ color: var(--ivory); font: 500 18px/1.3 inherit; margin: 36px 0 8px;
        padding-top: 24px; border-top: 1px solid var(--line); }}
  em {{ color: var(--gold); font-style: normal; font-size: 14px; letter-spacing: .04em; }}
  strong {{ color: var(--ivory); font-weight: 600; }}
  li {{ margin: 6px 0; }}
  a {{ color: var(--gold); }}
</style>
</head>
<body>
{body}
</body>
</html>
"""
open('store/privacy-policy.html', 'w', encoding='utf-8').write(page)
print('store/privacy-policy.html')
