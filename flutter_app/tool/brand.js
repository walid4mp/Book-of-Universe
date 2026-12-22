// Renders the logo, launcher icons and splash from one drawing. Run: node tool/brand.js (needs Playwright).
const { chromium } = require('playwright'); const fs = require('fs'); const path = require('path');
const root = path.join(__dirname, '..');
// An open book at the centre of an astrolabe's orbits.
const art = (ink, dot) => `<g fill="none" stroke="${ink}" stroke-linecap="round">
  <circle cx="256" cy="256" r="196" stroke-width="7" opacity=".45"/><circle cx="256" cy="256" r="150" stroke-width="8" opacity=".75"/></g>
  <circle cx="394.6" cy="117.4" r="17" fill="${dot}"/><circle cx="126" cy="331" r="12" fill="${ink}"/>
  <path fill="${ink}" d="M248 214c-26-20-58-26-92-22v112c34-4 66 2 92 22zM264 214c26-20 58-26 92-22v112c-34-4-66 2-92 22z"/>`;
const svg = (size, bg, scale, body) => `<svg xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}" viewBox="0 0 512 512">${bg}<g transform="translate(256 256) scale(${scale}) translate(-256 -256)">${body}</g></svg>`;
const L = '#24409A'; const V = '#FF8A70';
const jobs = [['assets/brand/mark.png', 512, `<rect width="512" height="512" rx="116" fill="${L}"/>`, 0.92, art('#fff', V)], ['store/play_store_512.png', 512, `<rect width="512" height="512" fill="${L}"/>`, 0.84, art('#fff', V)]];
const res = 'android/app/src/main/res';
for (const [d, m] of [['mdpi', 1], ['hdpi', 1.5], ['xhdpi', 2], ['xxhdpi', 3], ['xxxhdpi', 4]]) {
  jobs.push([`${res}/mipmap-${d}/ic_launcher.png`, 48 * m, `<rect width="512" height="512" rx="116" fill="${L}"/>`, 0.92, art('#fff', V)]);
  jobs.push([`${res}/drawable-${d}/ic_launcher_foreground.png`, 108 * m, '', 0.56, art('#fff', V)]);
  jobs.push([`${res}/drawable-${d}/ic_notification.png`, 24 * m, '', 1.2, '<path fill="#fff" d="M248 154c-36-28-82-36-130-30v204c48-6 94 2 130 30zM264 154c36-28 82-36 130-30v204c-48-6-94 2-130 30z"/>']);
  jobs.push([`${res}/drawable-${d}/splash.png`, 128 * m, `<rect width="512" height="512" rx="116" fill="${L}"/>`, 0.92, art('#fff', V)]);
}
(async () => {
  const b = await chromium.launch(); const p = await b.newPage();
  for (const [file, size, bg, scale, body] of jobs) {
    await p.setViewportSize({ width: size, height: size });
    await p.setContent(`<body style="margin:0">${svg(size, bg, scale, body)}</body>`);
    const out = path.join(root, file); fs.mkdirSync(path.dirname(out), { recursive: true });
    await p.screenshot({ path: out, omitBackground: true });
  }
  await b.close();
})();
