// Draws the pictures and puts them into ../config/custom.css and custom.js:  node build.js
// Needs Node, Google Chrome (path below) and ffmpeg.
const fs = require('fs'), path = require('path'), os = require('os'), { execFileSync } = require('child_process');
const { SCENES, LOGOS } = require('./scenes.js');
const CHROME = 'C:/Program Files/Google/Chrome/Application/chrome.exe', OUT = path.join(__dirname, '../config');
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'dash-'));
function shoot(name, html, w, h) {
  const page = path.join(tmp, name + '.html'), png = path.join(tmp, name + '.png');
  fs.writeFileSync(page, '<!DOCTYPE html><meta charset="utf-8"><style>html,body{margin:0;background:transparent;overflow:hidden}</style>' + html);
  execFileSync(CHROME, ['--headless=new', '--user-data-dir=' + path.join(tmp, 'chrome'), `--window-size=${w},${h}`, '--default-background-color=00000000', '--hide-scrollbars', '--screenshot=' + png, 'file:///' + page.replace(/\\/g, '/')], { stdio: 'ignore', timeout: 60000 });
  return png;
}
function webp(png, args) {
  const file = png.replace('.png', '.webp');
  execFileSync('ffmpeg', ['-v', 'error', '-y', '-i', png, ...args, file]);
  return 'data:image/webp;base64,' + fs.readFileSync(file).toString('base64');
}
const lake = SCENES.lake().replace('</svg>', '<rect width="1600" height="900" fill="#05060c" opacity=".55"/></svg>').replace('<svg ', '<svg width="2560" height="1440" ');
const title = `<div style="font:400 92px 'Segoe Script','Bradley Hand',cursive;color:#fff;width:1100px;height:170px;display:flex;align-items:center;justify-content:center;white-space:nowrap;text-shadow:0 3px 26px #000b">arme's home lab</div>`;
const logo = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" fill="none" stroke="#ff9d95" stroke-width="3" stroke-linecap="round" stroke-linejoin="round">${LOGOS.mountain}</svg>`;
const css = fs.readFileSync(path.join(__dirname, 'custom.css'), 'utf8')
  .replace('@@LAKE@@', () => webp(shoot('lake', lake, 2560, 1440), ['-quality', '82']))
  .replace('@@TITLE@@', () => webp(shoot('title', title, 1100, 170), ['-quality', '90']))
  .replace('@@LOGO@@', () => 'data:image/svg+xml;base64,' + Buffer.from(logo).toString('base64'));
fs.writeFileSync(path.join(OUT, 'custom.css'), css);
fs.copyFileSync(path.join(__dirname, 'custom.js'), path.join(OUT, 'custom.js'));
fs.rmSync(tmp, { recursive: true, force: true, maxRetries: 5, retryDelay: 500 });
console.log('custom.css', Math.round(css.length / 1024), 'KB');
