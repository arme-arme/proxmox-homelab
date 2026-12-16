// Backgrounds and logos for the dashboard, drawn in code (own work, no copied pictures).
function rng(seed) { return () => (seed = (seed * 16807) % 2147483647) / 2147483647; }
const W = 1600, H = 900;
const n = v => Math.round(v * 10) / 10;

function stars(r, count, maxY, color = '#fff') {
  let s = '';
  for (let i = 0; i < count; i++) s += `<circle cx="${n(r() * W)}" cy="${n(r() * maxY)}" r="${n(0.4 + r() * 1.3)}" fill="${color}" opacity="${n(0.2 + r() * 0.7)}"/>`;
  return s;
}
function ridge(r, y, rough, color, step = 40, bottom = H) { // a line of hills
  let d = `M0 ${bottom}L0 ${y}`, h = y;
  for (let x = 0; x <= W + step; x += step) { h += (r() - 0.5) * rough; h += (y - h) * 0.12; d += `L${x} ${n(h)}`; }
  return `<path d="${d}L${W} ${bottom}Z" fill="${color}"/>`;
}
function pine(x, y, h, color) {
  let d = '';
  for (let i = 0; i < 5; i++) { const t = y - h + (i * h) / 6, w = (h * (0.1 + i * 0.065)); d += `M${n(x)} ${n(t)}L${n(x - w)} ${n(t + h * 0.27)}L${n(x + w)} ${n(t + h * 0.27)}Z`; }
  return `<path d="${d}M${n(x - h * 0.025)} ${n(y - h * 0.1)}v${n(h * 0.1)}h${n(h * 0.05)}v${n(-h * 0.1)}Z" fill="${color}"/>`;
}
function pines(r, count, y, spread, min, max, color, from = 0, to = W) {
  let s = '';
  for (let i = 0; i < count; i++) s += pine(from + ((i + r() * 0.8) / count) * (to - from), y + (r() - 0.5) * spread, min + r() * (max - min), color);
  return s;
}
function leaves(r, cx, cy, rx, ry, count, colors) { // painted foliage
  let s = '';
  for (let i = 0; i < count; i++) {
    const a = r() * 6.283, d = Math.sqrt(r()), x = cx + Math.cos(a) * d * rx, y = cy + Math.sin(a) * d * ry;
    s += `<ellipse cx="${n(x)}" cy="${n(y)}" rx="${n(8 + r() * 20)}" ry="${n(4 + r() * 9)}" fill="${colors[Math.floor(r() * colors.length)]}" opacity="${n(0.5 + r() * 0.5)}" transform="rotate(${Math.round(r() * 70 - 35)} ${n(x)} ${n(y)})"/>`;
  }
  return s;
}
const svg = (defs, body) => `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${W} ${H}" preserveAspectRatio="xMidYMid slice"><defs>${defs}</defs>${body}</svg>`;
const linear = (id, stops) => `<linearGradient id="${id}" x1="0" y1="0" x2="0" y2="1">${stops.map(([o, c, a = 1]) => `<stop offset="${o}" stop-color="${c}" stop-opacity="${a}"/>`).join('')}</linearGradient>`;
const radial = (id, stops, extra = '') => `<radialGradient id="${id}" ${extra}>${stops.map(([o, c, a = 1]) => `<stop offset="${o}" stop-color="${c}" stop-opacity="${a}"/>`).join('')}</radialGradient>`;
const blur = (id, v) => `<filter id="${id}" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="${v}"/></filter>`;

const SCENES = {
  lake() { // evening lake with red trees and lanterns
    const r = rng(77);
    let b = `<rect width="${W}" height="${H}" fill="url(#sky)"/>`;
    for (let i = 0; i < 26; i++) b += `<ellipse cx="${n(r() * W)}" cy="${n(70 + r() * 290)}" rx="${n(90 + r() * 230)}" ry="${n(5 + r() * 16)}" fill="${['#f0838a', '#c9607f', '#5c4a78', '#f7a98e'][i % 4]}" opacity="${n(0.1 + r() * 0.2)}" filter="url(#b8)"/>`;
    b += `<circle cx="1010" cy="405" r="260" fill="url(#sun)"/><circle cx="1010" cy="405" r="38" fill="#ffd9b8" opacity=".95"/>`;
    b += ridge(r, 385, 44, '#4b3f66', 46, 470) + ridge(r, 415, 34, '#33355a', 34, 480) + pines(r, 70, 468, 8, 26, 72, '#1c2440');
    b += `<rect y="465" width="${W}" height="${H - 465}" fill="url(#water)"/><rect x="880" y="465" width="260" height="${H - 465}" fill="url(#shine)" filter="url(#b20)"/>`;
    for (let i = 0; i < 170; i++) {
      const y = 472 + Math.pow(r(), 1.5) * 400, near = (y - 465) / 435, mid = r() < 0.5;
      b += `<rect x="${n(mid ? 1010 + (r() - 0.5) * (170 + near * 420) : r() * W)}" y="${n(y)}" width="${n(20 + r() * 130 * (0.4 + near))}" height="${n(1 + near * 3.4)}" rx="2" fill="${mid ? ['#ffb59a', '#f77f86', '#ffd2b0'][i % 3] : ['#243a5e', '#7c4a70', '#16233f'][i % 3]}" opacity="${n(0.25 + r() * 0.45)}"/>`;
    }
    b += `<path d="M0 640C180 610 330 690 470 730C600 768 520 840 640 900L0 900Z" fill="#0d1426"/><path d="M1600 700C1480 690 1400 760 1290 800C1210 830 1200 870 1160 900L1600 900Z" fill="#0d1426"/>`;
    b += `<path d="M96 900C120 700 84 520 150 330C170 260 130 150 60 60L104 40C170 140 214 210 214 300C260 230 330 190 420 170L424 184C320 220 250 290 222 390C176 560 200 720 190 900Z" fill="#150f22"/>`;
    b += leaves(r, 130, 90, 330, 130, 330, ['#8e2440', '#b5304a', '#d4485a', '#6a1c3a', '#4a1634']) + leaves(r, 390, 180, 150, 62, 90, ['#b5304a', '#d4485a', '#e8686a', '#6a1c3a']);
    b += leaves(r, 1520, 70, 250, 110, 230, ['#6a1c3a', '#8e2440', '#b5304a', '#3c1430']);
    for (const [x, y, k] of [[300, 668, 1], [452, 712, 1.15], [1400, 738, 1.1]]) b += `<circle cx="${x}" cy="${y}" r="${80 * k}" fill="url(#lamp)"/><path d="M${x - 11 * k} ${y - 15 * k}h${22 * k}l${4 * k} ${30 * k}h${-30 * k}Z" fill="#ffb06a"/><path d="M${x - 15 * k} ${y - 18 * k}h${30 * k}v${4 * k}h${-30 * k}ZM${x - 2} ${y + 15 * k}h4v${46 * k}h-4Z" fill="#120c1c"/>`;
    for (let i = 0; i < 60; i++) { const x = r() * 620, y = 760 + r() * 140; b += `<path d="M${n(x)} 900Q${n(x + 6)} ${n(y)} ${n(x + (r() - 0.5) * 50)} ${n(y - 40)}" stroke="#090e1c" stroke-width="3" fill="none"/>`; }
    return svg(linear('sky', [[0, '#14233f'], [.28, '#43406b'], [.42, '#a5557a'], [.5, '#f08a7e'], [.56, '#f7b08f']]) + linear('water', [[0, '#b5627c'], [.2, '#5a4570'], [.6, '#1d2c4d'], [1, '#0d1730']])
      + linear('shine', [[0, '#ffc09c', .9], [1, '#f4747f', .1]]) + radial('sun', [[0, '#ffd9b0', .95], [.3, '#ff9d86', .5], [1, '#ff7d86', 0]]) + radial('lamp', [[0, '#ffc27d', .75], [1, '#ff8a4d', 0]]) + blur('b8', 9) + blur('b20', 22), b);
  },
  planet() { // big planet with a glowing edge
    const r = rng(12);
    let b = `<rect width="${W}" height="${H}" fill="#07040f"/><rect width="${W}" height="${H}" fill="url(#neb)"/>` + stars(r, 260, H);
    b += `<circle cx="800" cy="990" r="770" fill="#c13bff" opacity=".55" filter="url(#b60)"/><circle cx="800" cy="990" r="700" fill="url(#pl)"/>`;
    b += `<g clip-path="url(#c)" opacity=".55">`;
    for (let i = 0; i < 90; i++) b += `<ellipse cx="${n(100 + r() * 1400)}" cy="${n(310 + r() * 560)}" rx="${n(40 + r() * 190)}" ry="${n(3 + r() * 13)}" fill="${['#e879f9', '#7e22ce', '#f0abfc', '#3b0764'][i % 4]}" opacity="${n(0.05 + r() * 0.16)}" filter="url(#b6)" transform="rotate(-14 800 600)"/>`;
    b += `</g><circle cx="800" cy="990" r="699" fill="none" stroke="#ffc4ff" stroke-width="2.5" opacity=".75"/><circle cx="1290" cy="170" r="44" fill="url(#moon)"/>`;
    return svg(radial('neb', [[0, '#5b1a8a', .55], [1, '#07040f', 0]], 'cx=".5" cy=".75" r=".75"') + radial('pl', [[0, '#12051f'], [.62, '#1d0836'], [.86, '#5a149c'], [.97, '#d23df2'], [1, '#ffb3ff']], 'cx=".5" cy=".56" r=".56"')
      + radial('moon', [[0, '#e9c8ff'], [1, '#6b3aa0']], 'cx=".35" cy=".35" r=".8"') + `<clipPath id="c"><circle cx="800" cy="990" r="700"/></clipPath>` + blur('b60', 55) + blur('b6', 6), b);
  },
  cabin() { // winter night, warm windows
    const r = rng(31);
    let b = `<rect width="${W}" height="${H}" fill="url(#sky)"/>` + stars(r, 220, 480, '#fdf3dc');
    b += `<circle cx="1240" cy="190" r="230" fill="url(#mg)"/><circle cx="1240" cy="190" r="58" fill="#fdf0cf"/><circle cx="1222" cy="176" r="10" fill="#e9d5a8" opacity=".6"/><circle cx="1256" cy="206" r="14" fill="#e9d5a8" opacity=".5"/>`;
    b += ridge(r, 470, 90, '#25365c', 60) + ridge(r, 540, 60, '#1c2a4b', 50) + pines(r, 64, 640, 24, 70, 170, '#14203b');
    b += `<path d="M0 640C260 590 520 660 820 630C1120 600 1380 650 1600 610L1600 900L0 900Z" fill="#8fa3cc"/><path d="M0 640C260 590 520 660 820 630C1120 600 1380 650 1600 610L1600 900L0 900Z" fill="url(#snow)"/>`;
    b += `<ellipse cx="452" cy="735" rx="330" ry="80" fill="url(#warm)"/>`;
    b += `<path d="M330 560h240v150h-240Z" fill="#4a2c22"/>`; for (let i = 0; i < 7; i++) b += `<path d="M330 ${580 + i * 20}h240" stroke="#331d17" stroke-width="3"/>`;
    b += `<path d="M300 570L450 455L600 570Z" fill="#3a211b"/><path d="M290 574L450 448L610 574L596 586L450 472L304 586Z" fill="#e6ecfa"/><path d="M520 462h26v54l-26 -20Z" fill="#2f1b16"/><path d="M516 456h34v10h-34Z" fill="#e6ecfa"/>`;
    for (let i = 0; i < 7; i++) b += `<ellipse cx="${533 + i * 13 + r() * 14}" cy="${440 - i * 38}" rx="${13 + i * 7}" ry="${11 + i * 5}" fill="#c5cfe6" opacity="${n(0.3 - i * 0.036)}" filter="url(#b8)"/>`;
    for (const x of [356, 506]) b += `<circle cx="${x + 20}" cy="622" r="95" fill="url(#lamp)"/><path d="M${x} 600h40v44h-40Z" fill="#ffc568"/><path d="M${x + 20} 600v44M${x} 622h40" stroke="#4a2c22" stroke-width="4"/>`;
    b += `<path d="M428 620h44v90h-44Z" fill="#2c1712"/><circle cx="464" cy="668" r="3" fill="#ffc568"/><circle cx="450" cy="530" r="13" fill="#ffc568"/>`;
    b += `<path d="M0 760C300 710 560 790 900 750C1200 716 1400 770 1600 730L1600 900L0 900Z" fill="#c3d0ec" opacity=".45"/>` + pines(r, 7, 840, 40, 190, 330, '#0d162b', -20, 250) + pines(r, 11, 850, 40, 200, 380, '#0d162b', 1130, 1620);
    for (let i = 0; i < 150; i++) b += `<circle cx="${n(r() * W)}" cy="${n(r() * H)}" r="${n(0.8 + r() * 2.2)}" fill="#fff" opacity="${n(0.25 + r() * 0.5)}"/>`;
    return svg(linear('sky', [[0, '#0b1228'], [.45, '#22335f'], [.7, '#5a5f93']]) + linear('snow', [[0, '#b7c6e8', .9], [1, '#4d608f', .9]]) + radial('mg', [[0, '#ffe9b8', .55], [1, '#ffe9b8', 0]]) + radial('lamp', [[0, '#ffcf7d', .8], [1, '#ff9b3d', 0]]) + radial('warm', [[0, '#ffbe6b', .6], [1, '#ffbe6b', 0]]) + blur('b8', 7), b);
  },
  aurora() { // northern lights over mountains
    const r = rng(5);
    let b = `<rect width="${W}" height="${H}" fill="url(#sky)"/>` + stars(r, 280, 560);
    [['#34f5c5', 300, 60, .5], ['#4ade80', 235, 80, .36], ['#818cf8', 180, 70, .42], ['#c084fc', 350, 50, .32]].forEach(([c, y, a, o], k) => {
      let d = `M-100 ${y}`, back = '';
      for (let x = -100; x <= 1700; x += 100) { const yy = y + Math.sin(x / 210 + k * 1.7) * a + (r() - 0.5) * 24; d += `L${x} ${n(yy)}`; back = `L${x} ${n(yy - 120 - r() * 110)}` + back; }
      b += `<path d="${d}${back}Z" fill="${c}" opacity="${o}" filter="url(#b30)"/>`;
    });
    b += ridge(r, 560, 150, '#1b3350', 70) + ridge(r, 640, 90, '#12253c', 55) + pines(r, 60, 760, 30, 60, 150, '#0a1728');
    b += `<rect y="750" width="${W}" height="150" fill="url(#lk)"/>`;
    for (let i = 0; i < 90; i++) b += `<rect x="${n(r() * W)}" y="${n(756 + r() * 140)}" width="${n(30 + r() * 170)}" height="2" rx="1" fill="${['#34f5c5', '#818cf8', '#0a1728'][i % 3]}" opacity="${n(0.12 + r() * 0.26)}"/>`;
    return svg(linear('sky', [[0, '#050a1c'], [.6, '#0c2440'], [1, '#14405a']]) + linear('lk', [[0, '#12384a'], [1, '#050d1a']]) + blur('b30', 26), b);
  },
  purple() { // calm, nothing but color
    return svg(linear('g', [[0, '#4c1184'], [1, '#210a44']]) + radial('a', [[0, '#a855f7', .55], [1, '#a855f7', 0]]) + radial('p', [[0, '#ec4899', .38], [1, '#ec4899', 0]]),
      `<rect width="${W}" height="${H}" fill="url(#g)"/><circle cx="280" cy="140" r="620" fill="url(#a)"/><circle cx="1420" cy="820" r="640" fill="url(#p)"/>`);
  },
  blue() { // what it looks like today
    return svg(radial('g', [[0, '#1e3a5f'], [.55, '#0f172a'], [1, '#0b1120']], 'cx=".5" cy="0" r="1"'), `<rect width="${W}" height="${H}" fill="url(#g)"/>`);
  },
};

// Logos: one color, they take the accent color of the theme
const LOGOS = {
  feather: `<path d="M10 54C18 34 32 14 58 8C60 24 50 42 28 46C24 47 20 47 17 46" /><path d="M10 54C20 40 32 28 48 18" /><path d="M28 34L40 33M22 41L33 41M35 27L46 25" />`,
  house: `<path d="M8 30L32 9L56 30" /><path d="M14 27V54H50V27" /><rect x="21" y="32" width="22" height="7" rx="2" /><rect x="21" y="43" width="22" height="7" rx="2" /><path d="M26 35.5h.1M26 46.5h.1M33 35.5h5M33 46.5h5" />`,
  planet: `<circle cx="32" cy="32" r="15" /><path d="M19 40C9 46 4 51 6 54C10 59 29 49 44 36C57 25 62 14 58 10C55 7 47 11 39 18" /><path d="M24 26c3-3 7-4 11-3" />`,
  mountain: `<path d="M5 52L24 20L35 38L41 30L59 52Z" /><path d="M18 30L24 33L29 28" /><circle cx="47" cy="15" r="6" />`,
  letter: `<path d="M12 54L31 10L52 54" /><path d="M20 38C30 32 42 34 58 24" /><circle cx="59" cy="23" r="1.5" />`,
};
if (typeof module !== 'undefined') module.exports = { SCENES, LOGOS };
