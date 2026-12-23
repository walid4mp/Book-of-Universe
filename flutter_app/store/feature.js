// Draws the Play Store feature graphic (1024x500) for each language. Run: node store/feature.js (needs Playwright).
const { chromium } = require('playwright'); const fs = require('fs'); const path = require('path');
const b64 = (p) => fs.readFileSync(path.join(__dirname, '..', p)).toString('base64');
const covers = ['maktabat-allayl', 'rasail-almina', 'jazirat-almad', 'akher-ishara', 'almiraa'];
const T = { ar: ['مكتبة الكون', 'قصص تأخذك بعيداً', 'rtl'], 'fr-FR': ['KAWN Library', 'Des histoires qui emmènent loin', 'ltr'], 'en-US': ['KAWN Library', 'Stories that take you far', 'ltr'] };
(async () => { const b = await chromium.launch(); const p = await b.newPage({ viewport: { width: 1024, height: 500 } });
  for (const [l, [name, line, dir]] of Object.entries(T)) {
    await p.setContent(`<style>@font-face{font-family:K;src:url(data:font/ttf;base64,${b64('assets/fonts/ReemKufi.ttf')})}@font-face{font-family:P;src:url(data:font/ttf;base64,${b64('assets/fonts/IBMPlexSansArabic-Medium.ttf')})}
      body{margin:0;width:1024px;height:500px;background:#24409A;overflow:hidden;color:#fff;position:relative;direction:${dir}}
      svg{position:absolute;inset:0}.t{position:absolute;inset-inline-start:64px;top:150px;width:400px}h1{font:600 62px/1.2 K;margin:0;word-spacing:.12em}p{font:500 26px/1.5 P;margin:14px 0 0;color:#FFC2B3}
      img{position:absolute;width:176px;height:260px;border-radius:8px;box-shadow:0 14px 30px #0b1a4a99}</style>
      <svg width="1024" height="500" fill="none" stroke="#fff" opacity=".22">${[120, 190, 260, 330, 400].map((r) => `<circle cx="${dir === 'rtl' ? 300 : 724}" cy="250" r="${r}" stroke-width="2"/>`).join('')}</svg>
      <div class="t"><h1>${name}</h1><p>${line}</p></div>
      ${[[0, 40, 150, -9], [4, 395, 150, 9], [1, 125, 110, -5], [3, 310, 110, 5], [2, 217, 84, 0]].map(([i, x, y, a]) => `<img src="data:image/jpeg;base64,${b64('../content/covers/' + covers[i] + '.jpg')}" style="${dir === 'rtl' ? 'left' : 'right'}:${x * .86 + 10}px;top:${y}px;transform:rotate(${dir === 'rtl' ? a : -a}deg)">`).join('')}`);
    await p.evaluate(() => document.fonts.ready); fs.mkdirSync(path.join(__dirname, l, 'images'), { recursive: true });
    await p.screenshot({ path: path.join(__dirname, l, 'images/featureGraphic.png') }); }
  await b.close(); })();
