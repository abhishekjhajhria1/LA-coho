// Renders SVG files to PNG with headless Chromium (Playwright).
//   node tool/brand/render.js jobs.json
// jobs.json: [{"svg": "path.svg", "png": "out.png", "size": 512}, ...]
// A job may give "html" (a page to load) instead of "svg".
// Square jobs use "size"; others give "width" and "height".
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');

(async () => {
  const jobs = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
  const browser = await chromium.launch();
  const page = await browser.newPage();
  for (const job of jobs) {
    const width = job.width || job.size;
    const height = job.height || job.size;
    await page.setViewportSize({ width, height });
    if (job.html) {
      await page.goto('file://' + path.resolve(job.html));
    } else {
      const svg = fs.readFileSync(job.svg, 'utf8');
      await page.setContent(
        `<html><body style="margin:0;background:transparent">` +
          svg.replace('<svg ', `<svg width="${width}" height="${height}" `) +
          `</body></html>`,
      );
    }
    await page.evaluate(() => document.fonts.ready);
    fs.mkdirSync(path.dirname(job.png), { recursive: true });
    await page.screenshot({
      path: job.png,
      omitBackground: true,
      clip: { x: 0, y: 0, width, height },
    });
  }
  await browser.close();
})();
