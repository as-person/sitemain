#!/usr/bin/env node
// Static site generator with no dependencies. Run from anywhere: node _src/build.mjs
// Reads _src/data/*.json and writes the HTML pages, robots.txt and sitemap.xml to the repo root.
// Every page holds both languages on one URL; the class on <html> decides which one is shown.
import { createHash } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { writeToolboxFeed } from './toolbox.mjs';

const SRC = dirname(fileURLToPath(import.meta.url));
const ROOT = join(SRC, '..');
const readJson = name => JSON.parse(readFileSync(join(SRC, 'data', name), 'utf8'));

const builds = readJson('builds.json');
const ghost = readJson('ghost-spectre.json');
const settings = readJson('settings.json');
const snow = readJson('snow.json'); // winter snow: node _src/snow.mjs auto|on|off
const ownerStats = readJson('owner-stats.json'); // the owner's stat lines: node _src/owner-stats.mjs on|off
const toolbox = readJson('toolbox.json'); // somov Toolbox on the site: publish false hides the Settings card
const featured = readJson('featured.json'); // the card at the top of /settings-for-windows
const archive = readJson('archive.json'); // old builds; "publish": false builds the page into _preview/ only

const SITE = 'https://somov.org';
const CDN = 'https://dl3.somov.org/';
// A tweak's file: a name on dl3, or a full https:// address
const tweakUrl = file => (/^https:/.test(file) ? file : CDN + file);
const GA_ID = 'G-4RBN0G8775';
const YM_ID = 114172668; // Yandex.Metrika
const TELEGRAM = 'https://t.me/+gmXk9-zXZ405YWY6'; // an invite link of the public channel (Invite links): Telegram counts who joined from the site. Keep it.
// Donation methods for /support. QR codes come from _src/qr.py, keep the addresses in sync.
const DONATE = {
  patreon: '', // the Patreon page URL; the card appears on /support once it is set
  yoomoney: 'https://yoomoney.ru/to/4100118200965581',
};
// Crypto on /support. The first network of a coin is its default. `qr` names images/qr-<qr>.svg from _src/qr.py.
const EVM = '0x2842428a11e5c7e7b990e80adf019d7b40e57b9b';
const CRYPTO = [
  { id: 'usdt', name: 'USDT', title: 'Tether', networks: [
    { id: 'trc20', label: 'TRC20', network: 'TRON (TRC20)', address: 'TV38U42SqsUZZKhkoqHtqDyzFrZU4eJsoW', qr: 'tron' },
    { id: 'bep20', label: 'BEP20', network: 'BNB Smart Chain (BEP20)', address: EVM, qr: 'evm' },
    { id: 'ton', label: 'TON', network: 'TON', address: 'UQBFhtxcW-nCZ345ZteeNFN-KBAes5Qk0dcmnH9JGiXxuHlI', qr: 'ton' },
    { id: 'erc20', label: 'ERC20', network: 'Ethereum (ERC20)', address: EVM, qr: 'evm' },
  ] },
  { id: 'usdc', name: 'USDC', title: 'USD Coin', networks: [
    { id: 'erc20', label: 'ERC20', network: 'Ethereum (ERC20)', address: EVM, qr: 'evm' },
    { id: 'sol', network: 'Solana', address: 'CDiaQtzZmhANXHGUmvg2RJKFtim212jWeey6JKxyQyEM', qr: 'sol' },
    { id: 'base', network: 'Base Mainnet', address: EVM, qr: 'evm' },
    { id: 'polygon', network: 'Polygon PoS', address: EVM, qr: 'evm' },
  ] },
  { id: 'btc', name: 'BTC', title: 'Bitcoin', networks: [
    { id: 'btc', network: 'Bitcoin', address: '1Bf7A9JZHuDzu7yTzNqEL9q8KHHfgjMZgu', qr: 'btc' },
  ] },
  { id: 'eth', name: 'ETH', title: 'Ethereum', networks: [
    { id: 'erc20', label: 'ERC20', network: 'Ethereum (ERC20)', address: EVM, qr: 'evm' },
    { id: 'bep20', label: 'BEP20', network: 'BNB Smart Chain (BEP20)', address: EVM, qr: 'evm' },
    { id: 'arbitrum', network: 'Arbitrum One', address: EVM, qr: 'evm' },
  ] },
  { id: 'ltc', name: 'LTC', title: 'Litecoin', networks: [
    { id: 'ltc', network: 'Litecoin', address: 'LU6zxeQq8atUEDW7Q4rBQZRPofMB64SRMj', qr: 'ltc' },
  ] },
  { id: 'doge', name: 'DOGE', title: 'Dogecoin', networks: [
    { id: 'doge', network: 'Dogecoin', address: 'D7YJ6E4M7H6pPXWQXJT5ubaw35ZqbmW4dA', qr: 'doge' },
  ] },
];
const LANGS = ['en', 'ru'];
const TRACKERS = [
  'udp://tracker.torrent.eu.org:451/announce',
  'udp://open.stealth.si:80/announce',
  'udp://open.demonii.com:1337/announce',
  'udp://tracker.dler.org:6969/announce',
  'udp://tracker.theoks.net:6969/announce',
];

// Version mark of a CSS/JS file. Line endings are normalized first: git on Windows may keep the file with CRLF
// on disk while GitHub serves it with LF, and the mark must be the same on any machine.
const assetHash = file => createHash('sha1')
  .update(readFileSync(join(ROOT, file), 'utf8').replace(/\r\n/g, '\n')).digest('hex').slice(0, 8);
const CSS_URL = `/assets/site.css?v=${assetHash('assets/site.css')}`;
// Winter snow: on the page unless snow.json says off; the season dates go with it (node _src/snow.mjs auto|on|off)
const SNOW_URL = `/assets/snow.js?v=${assetHash('assets/snow.js')}`;
// The New Year salute: site.js loads it on 1 January only
const FIREWORKS_URL = `/assets/fireworks.js?v=${assetHash('assets/fireworks.js')}`;
const JS_URL = `/assets/site.js?v=${assetHash('assets/site.js')}`;
const CHAT_URL = `/assets/chat.js?v=${assetHash('assets/chat.js')}`;   // site.js loads it only when the chat is needed

/* -- Helpers ------------------------------------------------------------- */

const esc = value => String(value)
  .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');

// Bilingual inline markup from ready HTML strings.
const L = (en, ru) => (en === ru ? en : `<span class="lang-en">${en}</span><span class="lang-ru">${ru}</span>`);

// Bilingual inline markup from a data value; plain strings are language neutral.
const T = value => (value && typeof value === 'object' ? L(esc(value.en), esc(value.ru)) : esc(value));

// An attribute with an English default; site.js switches it to the current language.
const attr = (name, en, ru) =>
  `${name}="${esc(en)}" data-i18n="${esc(JSON.stringify({ [name]: { en, ru } }))}"`;

const formatSize = (bytes, lang) => {
  const gb = (bytes / 2 ** 30).toFixed(1);
  return lang === 'ru' ? `${gb.replace('.', ',')} ГБ` : `${gb} GB`;
};
const sizeL = bytes => L(formatSize(bytes, 'en'), formatSize(bytes, 'ru'));

// Download click counter: buttons report clicks, the stats line is filled in only for the owner's IP.
const countAttr = (file, kind) => `data-count-file="${esc(file)}" data-count-kind="${kind}"`;
const supportNudge = `<p class="support-nudge">${L('The builds are free. If they helped you, you can <a class="link" href="/support">support the project</a>.', 'Сборки бесплатные. Если пригодились, можно <a class="link" href="/support">поддержать проект</a>.')}</p>`;
const statsLine = (file, kinds = 'download,torrent,magnet') =>
  `<div class="stats-line" data-stats-file="${esc(file)}" data-stats-kinds="${kinds}" hidden></div>`;
// The SHA-256 under a download: shortened, a press copies the whole one. Always lower case on every page,
// whatever case the data has (archive.json keeps them in upper case).
const hashCopy = (sha256, extra = '') => {
  const sha = String(sha256).toLowerCase();
  return `<button type="button" class="hash-copy"${extra} data-copy="${sha}" ${attr('title', 'Copy SHA-256', 'Скопировать SHA-256')}>SHA-256 <code>${sha.slice(0, 8)}…${sha.slice(-8)}</code> <span class="hash-ico">${icon('copy')}${icon('check')}</span></button>`;
};

const PATHS = {
  d: 'M5 12h14m-6-6 6 6-6 6',
  back: 'M19 12H5m6-6-6 6 6 6',
  download: 'M12 4v12m-5-5 5 5 5-5M5 20h14',
  copy: '<rect x="9" y="9" width="11" height="11" rx="2"/><path d="M5 15V6a2 2 0 0 1 2-2h9"/>',
  check: 'm5 12 5 5 9-10',
  send: 'M22 2 11 13M22 2l-7 20-4-9-9-4 20-7Z',
  link: 'M10 13a5 5 0 0 0 7.07 0l3-3a5 5 0 0 0-7.07-7.07l-1.5 1.5M14 11a5 5 0 0 0-7.07 0l-3 3a5 5 0 0 0 7.07 7.07l1.5-1.5',
  external: 'M7 17 17 7M8 7h9v9',   // ↗: the link opens another site in a new tab
  share: 'M4 12v8a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-8M16 6l-4-4-4 4M12 2v13',
  search: '<circle cx="11" cy="11" r="7"/><path d="m20 20-4-4"/>',
  close: 'M6 6l12 12M18 6 6 18',
  left: 'm15 6-6 6 6 6',
  right: 'm9 6 6 6-6 6',
  down: 'm6 9 6 6 6-6',
  alert: '<path d="M10.3 3.9 1.8 18a2 2 0 0 0 1.7 3h17a2 2 0 0 0 1.7-3L13.7 3.9a2 2 0 0 0-3.4 0Z"/><path d="M12 9v4M12 17h.01"/>',
};
const icon = name => {
  const shape = PATHS[name];
  const body = shape.startsWith('<') ? shape : `<path d="${shape}"/>`;
  return `<svg class="icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${body}</svg>`;
};

/* -- Interface strings --------------------------------------------------- */

const S = {
  home: L('Home', 'На главную'),
  download: L('Download', 'Скачать'),
  downloadIso: L('Download ISO', 'Скачать ISO'),
  // Build pages: the button names the image language chosen above it
  downloadIsoIn: { en: L('Download English ISO', 'Скачать английский ISO'), ru: L('Download Russian ISO', 'Скачать русский ISO') },
  english: L('English', 'Английский'),
  russian: L('Russian', 'Русский'),
  final: L('End of Servicing', 'Окончание срока поддержки'), // the same wording as on Ghost Spectre
};
const imageLangName = lang => (lang === 'ru' ? S.russian : S.english);

/* -- Layout -------------------------------------------------------------- */

// The owner is not counted in Analytics: on a device opened with /?noga (/?ga undoes it), and from the IPs
// in OWNER_IPS of the download counter. The page view is sent once the counter has answered that this is
// not the owner's IP; window.siteOwner holds that answer for site.js too.
// A device of the owner on any network: open /?owner=<token> once (OWNER_TOKENS on the counter); the token is kept
// in localStorage as window.ownerToken, sent with every counter request and removed from the address bar.
// /?owner=off forgets it.
const COUNTER_API = 'https://dl3.somov.org/api';
const analytics = `<!-- Owner opt-out: open /?noga to stop counting this device, /?ga to resume. The owner's IPs are set on the counter. -->
<script>
(function(){var ID='${GA_ID}';window.ownerToken='';try{var p=new URLSearchParams(location.search);if(p.has('noga'))localStorage.setItem('ga-optout','1');if(p.has('ga'))localStorage.removeItem('ga-optout');if(localStorage.getItem('ga-optout')==='1')window['ga-disable-'+ID]=true;
if(p.has('owner')){var o=p.get('owner');if(o==='off')localStorage.removeItem('owner-token');else if(o)localStorage.setItem('owner-token',o);p.delete('owner');var q=p.toString();history.replaceState(null,'',location.pathname+(q?'?'+q:'')+location.hash);}
window.ownerToken=localStorage.getItem('owner-token')||'';}catch(e){}
window.siteOwner=window.fetch?fetch('${COUNTER_API}/stats'+(window.ownerToken?'?owner='+encodeURIComponent(window.ownerToken):'')).then(function(r){return r.json()}).catch(function(){return{owner:false}}):Promise.resolve({owner:false});
window.dataLayer=window.dataLayer||[];window.gtag=function(){dataLayer.push(arguments);};gtag('js',new Date());gtag('config',ID,{send_page_view:false});
window.siteOwner.then(function(d){if(d&&d.owner)window['ga-disable-'+ID]=true;});
Promise.race([window.siteOwner,new Promise(function(r){setTimeout(function(){r({owner:false})},2500)})]).then(function(d){if(!(d&&d.owner))gtag('event','page_view');});})();
</script>
<script async src="https://www.googletagmanager.com/gtag/js?id=${GA_ID}"></script>
<!-- Yandex.Metrika: started like Analytics above, only once the counter has answered that this is not the owner
     (and not on a device opened with /?noga). No "ecommerce": there is no shop, and dataLayer belongs to gtag. -->
<script>
(function(m,e,t,r,i,k,a){m[i]=m[i]||function(){(m[i].a=m[i].a||[]).push(arguments)};m[i].l=1*new Date();
for(var j=0;j<document.scripts.length;j++){if(document.scripts[j].src===r){return;}}
k=e.createElement(t),a=e.getElementsByTagName(t)[0],k.async=1,k.src=r,a.parentNode.insertBefore(k,a)})(window,document,'script','https://mc.yandex.ru/metrika/tag.js?id=${YM_ID}','ym');
(function(){var off=false;try{off=localStorage.getItem('ga-optout')==='1'}catch(e){}if(off)return;
Promise.race([window.siteOwner,new Promise(function(r){setTimeout(function(){r({owner:false})},2500)})]).then(function(d){if(d&&d.owner)return;
ym(${YM_ID},'init',{ssr:true,clickmap:true,referrer:document.referrer,url:location.href,accurateTrackBounce:true,trackLinks:true});});})();
</script>`;
const metrikaNoscript = `<noscript><div><img src="https://mc.yandex.ru/watch/${YM_ID}" style="position:absolute; left:-9999px;" alt=""></div></noscript>`;

// Before first paint: use the saved language, otherwise the page language (/ru copies are Russian),
// otherwise the browser language. Visitors of a /ru copy keep the usual address: the prefix is removed
// from the address bar without reloading, and Russian is remembered for the rest of the site.
const langScript = `<script>
(function(){var r=document.documentElement,p=location.pathname,s;try{s=localStorage.getItem('siteLanguage')}catch(e){}if(/^\\/ru(\\/|$)/.test(p)){if(!s){s='ru';try{localStorage.setItem('siteLanguage','ru')}catch(e){}}history.replaceState(null,'',(p.replace(/^\\/ru/,'')||'/')+location.search+location.hash)}var l=s==='ru'||s==='en'?s:(r.lang==='ru'||(navigator.language||'').toLowerCase().indexOf('ru')===0?'ru':'en');r.lang=l;r.classList.remove('lang-en-active','lang-ru-active');r.classList.add('lang-'+l+'-active');if(l==='ru'){if(r.dataset.titleRu)document.title=r.dataset.titleRu;var k=document.createElement('link');k.rel='preload';k.as='font';k.type='font/woff2';k.crossOrigin='';k.href='/assets/fonts/inter-cyrillic-wght-normal.woff2';document.head.appendChild(k);var k2=k.cloneNode();k2.href='/assets/fonts/wix-madefor-display-cyrillic-wght.woff2';document.head.appendChild(k2);}})();
</script>`;

// Build pages: which image language to show before first paint. An explicit URL (-en/-ru) wins,
// otherwise the image follows the site language.
const imageScript = preset => (preset === undefined ? '' : `<script>
document.documentElement.dataset.image=${preset ? `'${preset}'` : "document.documentElement.lang==='ru'?'ru':'en'"};
</script>`);

let PAGE_LANG = 'en';
const langPath = (lang, path) => (lang === 'ru' ? (path === '/' ? '/ru/' : `/ru${path}`) : path);

function head({ path, title, description, imageDefault }) {
  const lang = PAGE_LANG;
  const canonical = `${SITE}${langPath(lang, path)}`;
  const staticImage = imageDefault === undefined ? '' : (imageDefault || (lang === 'ru' ? 'ru' : ''));
  return `<!DOCTYPE html>
<html lang="${lang}"${lang === 'ru' ? ' class="lang-ru-active"' : ''}${staticImage ? ` data-image="${staticImage}"` : ''} data-title-en="${esc(title.en)}" data-title-ru="${esc(title.ru)}" data-chat="${CHAT_URL}" data-fireworks="${FIREWORKS_URL}"${ownerStats.show ? '' : ' data-owner-stats="off"'}${snow.mode === 'off' ? '' : ` data-snow="${SNOW_URL}" data-snow-season="${snow.mode === 'on' ? 'always' : `${snow.from}..${snow.to}`}"${snow.owner_preview ? ' data-snow-owner="1"' : ''}`}>
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1, interactive-widget=resizes-content">
  <title>${esc(title[lang])}</title>
  <meta name="description" content="${esc(description[lang])}">
  <link rel="canonical" href="${canonical}">
  <link rel="alternate" hreflang="en" href="${SITE}${langPath('en', path)}">
  <link rel="alternate" hreflang="ru" href="${SITE}${langPath('ru', path)}">
  <link rel="alternate" hreflang="x-default" href="${SITE}${langPath('en', path)}">
  <meta property="og:type" content="website">
  <meta property="og:site_name" content="Windows by somov">
  <meta property="og:title" content="${esc(title[lang])}">
  <meta property="og:description" content="${esc(description[lang])}">
  <meta property="og:url" content="${canonical}">
  <meta property="og:locale" content="${lang === 'ru' ? 'ru_RU' : 'en_US'}">
  <meta property="og:image" content="${SITE}/images/og.png">
  <meta property="og:image:width" content="1200">
  <meta property="og:image:height" content="630">
  <meta name="twitter:card" content="summary_large_image">
  <meta name="theme-color" content="#0f1115">
  <meta name="color-scheme" content="dark">
  <link rel="icon" href="/favicon.ico" sizes="any">
  <link rel="apple-touch-icon" href="/images/apple-touch-icon.png">
  <link rel="preload" href="/assets/fonts/inter-latin-wght-normal.woff2" as="font" type="font/woff2" crossorigin>
  <link rel="preload" href="/assets/fonts/wix-madefor-display-latin-wght.woff2" as="font" type="font/woff2" crossorigin>
  ${langScript}
  ${imageScript(imageDefault)}
  ${analytics}
  <link rel="stylesheet" href="${CSS_URL}">
</head>`;
}

function header(current) {
  const navLink = (key, href, label) =>
    `<a href="${href}"${current === key ? ' aria-current="page"' : ''}>${label}</a>`;
  return `<a class="skip-link" href="#content">${L('Skip to content', 'Перейти к содержимому')}</a>
  <header class="topbar">
    <div class="container topbar-inner">
      <a href="/" class="brand">
        <img src="/images/logo-mark.png" alt="" width="32" height="32">
        <span>Windows by somov</span>
      </a>
      <nav class="site-nav" ${attr('aria-label', 'Main', 'Основная навигация')}>
        <details class="nav-menu" data-nav-menu>
          <summary${current === 'builds' ? ' aria-current="page"' : ''}>${L('Builds', 'Сборки')} ${icon('down')}</summary>
          <div class="nav-menu-list">
            ${builds.map(b => `<a href="/windows-${b.id}">Windows ${b.id} IoT LTSC <span>${b.version}</span></a>`).join('\n            ')}
            <a class="nav-menu-all" href="/">${L('All builds', 'Все сборки')}</a>
          </div>
        </details>
        ${navLink('ghost', '/ghost-spectre', 'Ghost Spectre')}
        ${navLink('settings', '/settings-for-windows', L('Settings', 'Настройки'))}
        <a class="nav-external" href="${TELEGRAM}" target="_blank" rel="noopener" data-tg-placement="header" aria-label="Telegram">${icon('send')}<span>Telegram</span></a>
      </nav>
      <div class="lang-switch" role="group" aria-label="Site language / Язык сайта">
        <button type="button" data-set-lang="en" aria-pressed="false">EN</button>
        <button type="button" data-set-lang="ru" aria-pressed="false">RU</button>
      </div>
    </div>
  </header>`;
}

// A function, not a constant: the archive link depends on archiveOn(), which differs in the preview pass
const footer = () => `<footer class="footer">
    <div class="container footer-inner">
      <section>
        <h2>${L('Support the project', 'Поддержать проект')}</h2>
        <div class="footer-links">
          <a href="/support">${L('Ways to support', 'Способы поддержки')} ${icon('d')}</a>
        </div>
      </section>
      ${archiveOn() ? `<section>
        <h2>${L('Builds', 'Сборки')}</h2>
        <div class="footer-links">
          <a href="${archiveHref()}">${L('Archive', 'Архив')} ${icon('d')}</a>
        </div>
      </section>` : ''}
      <section>
        <h2>${L('Contact', 'Контакты')}</h2>
        <div class="footer-links">
          ${chatLink('footer', L('Website chat', 'Чат на сайте'))}<span class="chat-dot" hidden></span></a>
          <a href="${TELEGRAM}" target="_blank" rel="noopener" data-tg-placement="footer">Telegram</a>
          <a href="mailto:me@somov.org">me@somov.org</a>
        </div>
        ${chatStats('footer')}
      </section>
      <div class="footer-end"><span class="footer-copy">&copy; somov.org</span></div>
    </div>
  </footer>
  <div class="toast" id="toast" role="status" aria-live="polite"></div>
  <script src="${JS_URL}" defer></script>`;

const shell = (meta, current, body, bodyClass = '') => `${head(meta)}
<body${bodyClass ? ` class="${bodyClass}"` : ''}>
  ${metrikaNoscript}
  ${header(current)}
  ${body}
  ${footer()}
</body>
</html>
`;

// While the archive is not published, a second pass builds the archive page and the pages that link to it
// into _preview/ (GitHub Pages skips folders starting with "_", git ignores it), to try it out locally.
let PREVIEW = false;
const archiveOn = () => archive.publish || PREVIEW;
const archiveHref = (hash = '') => `${PREVIEW ? '/_preview' : ''}/archive${hash}`;
const archivedReleases = buildId => archive.releases.filter(r => r.build === buildId);

function write(relativePath, html) {
  const full = join(PREVIEW ? join(ROOT, '_preview') : ROOT, PAGE_LANG === 'ru' ? `ru/${relativePath}` : relativePath);
  mkdirSync(dirname(full), { recursive: true });
  writeFileSync(full, html);
}

/* -- Home ---------------------------------------------------------------- */

const imageFor = (build, imageLang) => {
  const image = build.images[imageLang];
  return {
    ...image,
    url: `${CDN}${image.file}`,
    magnet: `magnet:?xt=urn:btih:${image.btih}&dn=${encodeURIComponent(image.file)}${TRACKERS.map(t => `&tr=${encodeURIComponent(t)}`).join('')}`,
    path: `/windows-${build.id}-${imageLang}`,
  };
};

function homePage() {
  // Builds no longer updated ("retired": true in builds.json) leave the picker; their pages and files stay,
  // and the home page links to them quietly at the bottom
  const homeBuilds = builds.filter(b => !b.retired);
  const retiredBuilds = builds.filter(b => b.retired);
  const build = homeBuilds[0];
  // The page's own language: without scripts (or before they run) /ru/ leads to the Russian build and ISO
  const image = imageFor(build, PAGE_LANG);

  const data = Object.fromEntries(homeBuilds.map(b => [b.id, {
    title: b.title,
    version: b.version,
    number: b.number,
    date: b.date,
    final: b.final,
    images: Object.fromEntries(LANGS.map(l => {
      const img = imageFor(b, l);
      return [l, {
        file: img.file,
        url: img.url,
        magnet: img.magnet,
        size: { en: formatSize(img.size, 'en'), ru: formatSize(img.size, 'ru') },
        sha256: img.sums.sha256.toLowerCase(),
        details: img.path,
      }];
    })),
  }]));

  const radio = (name, value, label, checked) =>
    `<label><input type="radio" name="${name}" value="${value}"${checked ? ' checked' : ''}><span>${label}</span></label>`;
  // With one build there is nothing to pick but the image language: the switch moves into the download column,
  // right above the button it changes, and the card loses its top row
  const solo = homeBuilds.length === 1;
  const langField = `<fieldset class="lang-field">
            <legend class="field-label">${L('Image language', 'Язык образа')}</legend>
            <div class="segmented">
              ${radio('image-lang', 'en', S.english, PAGE_LANG === 'en')}
              ${radio('image-lang', 'ru', S.russian, PAGE_LANG === 'ru')}
            </div>
          </fieldset>`;

  const body = `<main class="home" id="content">
    <div class="container container-narrow">
      <div class="hero${solo ? '' : ' hero-pick'}">
        <!-- With one build on the page a statement, not a question: there is nothing left to choose between -->
        <h1>${solo ? L(`Windows ${build.id} LTSC, without the bloat`, `Windows ${build.id} LTSC без лишнего`) : L('Which Windows do you want to install?', 'Какую Windows вы хотите установить?')}</h1>
        <!-- Phones swap the subtitle for the build's main fact, so the build block below keeps three lines -->
        <p>${solo ? `<span class="hero-sub">${L('Free builds by somov', 'Бесплатные сборки от somov')}</span><span class="hero-sub-phone">${L('Free · no TPM, Secure Boot or OOBE checks', 'Бесплатно · без проверок TPM, Secure Boot и OOBE')}</span>` : L('IoT Enterprise LTSC builds by somov', 'Сборки IoT Enterprise LTSC от somov')}</p>
      </div>

      <section class="composer" aria-labelledby="build-title">
        ${solo ? '' : `<div class="selectors">
          <fieldset>
            <legend class="field-label">${L('Version', 'Версия')}</legend>
            <div class="segmented">
              ${homeBuilds.map((b, i) => radio('os', b.id, `Windows ${b.id}`, i === 0)).join('\n              ')}
            </div>
          </fieldset>
          ${langField}
        </div>`}

        <div class="result${solo ? ' result-solo' : ''}">
          <div>
            <h2><a id="build-title" href="${image.path}" tabindex="-1">${esc(build.title)}</a></h2>
            <div class="meta">
              <span class="author">${L('Author:', 'Автор:')} <b>somov</b></span>
              <span id="build-version">${build.version}</span>
              <span aria-hidden="true">·</span>
              <span class="mono" id="build-number">${build.number}</span>
              <span aria-hidden="true">·</span>
              <span><span class="lang-en" id="build-date-en">${build.date.en}</span><span class="lang-ru" id="build-date-ru">${build.date.ru}</span></span>
              <span class="badge" id="build-final" hidden>${S.final}</span>
            </div>
            ${solo && build.changes[0] ? `<!-- What was changed in the build, right by its name: a stranger from an ad sees it before the Download button -->
            <p class="result-trust">${icon('check')}<span>${T(build.changes[0])}</span></p>` : ''}
          </div>
          <div class="dl-actions">
            ${solo ? langField : ''}
            <a class="btn btn-primary btn-block" id="download-link" href="${image.url}">
              ${icon('download')} <span>${LANGS.map(l => `<span data-dl-label="${l}"${l === PAGE_LANG ? '' : ' hidden'}>${S.downloadIsoIn[l]}</span>`).join('')} · <span class="lang-en" id="download-size-en">${formatSize(image.size, 'en')}</span><span class="lang-ru" id="download-size-ru">${formatSize(image.size, 'ru')}</span></span>
            </a>
            <div class="dl-alt">
              <a class="btn btn-secondary btn-sm" id="torrent-link" href="${image.url}.torrent">Torrent</a>
              <a class="btn btn-secondary btn-sm" id="magnet-link" href="${esc(image.magnet)}" ${countAttr(image.file, 'magnet')}>Magnet</a>
            </div>
            ${statsLine(image.file)}
          </div>
        </div>
      </section>
      <!-- Under the build, one quiet line: the builds are free, and where to ask -->
      <div class="home-note">
        ${supportNudge}
        ${chatLink('home', `<span>${L('Have a question? Ask in the chat', 'Есть вопрос? Напишите в чат')}</span> ${icon('d')}`, 'details-link')}</a>
        ${chatStats('home')}
      </div>
      <!-- The way into the build page: one large real screenshot (the desktop with About Windows); site.js swaps it
           with the chosen image language -->
      <a class="build-window" id="details-link" href="${image.path}">
        <img src="/images/windows-${build.id}-${PAGE_LANG}/${WINDOW_SHOT}-960.webp" srcset="/images/windows-${build.id}-${PAGE_LANG}/${WINDOW_SHOT}-480.webp 480w, /images/windows-${build.id}-${PAGE_LANG}/${WINDOW_SHOT}-960.webp 960w, /images/windows-${build.id}-${PAGE_LANG}/${WINDOW_SHOT}-1600.webp 1600w" sizes="(min-width: 721px) 960px, calc(100vw - 32px)" data-fan-shot="${WINDOW_SHOT}" data-fan-sizes="480,960,1600" alt="" width="${ratioFor(build, PAGE_LANG)[0]}" height="${ratioFor(build, PAGE_LANG)[1]}" decoding="async">
        <span class="build-window-text">
          <span class="build-window-title">${L('See the build', 'Посмотреть сборку')} ${icon('d')}</span>
          <span class="build-window-sub">${L('6 screenshots, checksums, details', '6 скриншотов, хэши, описание')}</span>
        </span>
      </a>
      <!-- The image language follows the site language before the first paint (site.js is deferred, so without this
           the page showed the ${PAGE_LANG} build for a moment and the switch jumped) -->
      <script>(function(){var r=document.documentElement,l=r.lang==='ru'?'ru':'en',p='${PAGE_LANG}';if(l===p)return;var i=document.querySelector('input[name="image-lang"][value="'+l+'"]');if(i)i.checked=true;document.querySelectorAll('[data-dl-label]').forEach(function(e){e.hidden=e.getAttribute('data-dl-label')!==l});var m=document.querySelector('#details-link img');if(m){m.srcset=m.srcset.split('-'+p+'/').join('-'+l+'/');m.src=m.getAttribute('src').split('-'+p+'/').join('-'+l+'/')}})();</script>

      <noscript>
        ${solo ? '<style>.lang-field { display: none; }</style>' : ''}<!-- without scripts the switch cannot change the button: the links below do the job -->
        <p class="noscript-links">
          ${homeBuilds.flatMap(b => LANGS.map(l => `<a class="link" href="/windows-${b.id}-${l}">Windows ${b.id} (${l === 'ru' ? 'Russian' : 'English'})</a>`)).join(' · ')}
        </p>
      </noscript>

      <nav class="more" ${attr('aria-label', 'More', 'Ещё')}>
        ${retiredBuilds.map(b => `<!-- A build no longer updated but still taken: first in the row -->
        <a class="more-card" href="/windows-${b.id}">
          <span>
            <span class="more-card-title">Windows ${b.id} IoT LTSC</span>
            <span class="more-card-sub">${L(`${b.version} · final, ${b.date.en}`, `${b.version} · финальная, ${b.date.ru.toLowerCase()}`)}</span>
          </span>
          ${icon('d')}
        </a>`).join('\n        ')}
        <a class="more-card" href="/ghost-spectre">
          <span>
            <span class="more-card-title">${L('Ghost Spectre builds', 'Сборки Ghost Spectre')}</span>
            <span class="more-card-sub">${L('Windows 10/11 · by Ghost Spectre', 'Windows 10/11 · автор Ghost Spectre')}</span>
          </span>
          ${icon('d')}
        </a>
        <a class="more-card" href="/settings-for-windows">
          <span>
            <span class="more-card-title">${L('Settings for Windows', 'Настройки для Windows')}</span>
            <span class="more-card-sub">${L('Tools, tweaks and guides', 'Утилиты, твики и инструкции')}</span>
          </span>
          ${icon('d')}
        </a>
        ${archiveOn() && archive.releases.length ? `<!-- Older releases: the third card of the row -->
        <a class="more-card" href="${archiveHref()}">
          <span>
            <span class="more-card-title">${L('Archive of previous versions', 'Архив предыдущих версий')}</span>
            <span class="more-card-sub">${L('Older Windows 11 and 10 builds', 'Прошлые сборки Windows 11 и 10')}</span>
          </span>
          ${icon('d')}
        </a>` : ''}
      </nav>
    </div>
  </main>
  <script type="application/json" id="builds-data">${JSON.stringify(data).replace(/</g, '\\u003c')}</script>`;

  write('index.html', shell({
    path: '/',
    title: { en: 'Windows by somov: IoT Enterprise LTSC builds', ru: 'Windows от somov: сборки IoT Enterprise LTSC' },
    description: {
      en: 'Windows 11 and Windows 10 IoT Enterprise LTSC builds by somov in English and Russian. Direct download, torrent and magnet.',
      ru: 'Сборки Windows 11 и Windows 10 IoT Enterprise LTSC от somov на русском и английском. Прямая загрузка, торрент и magnet.',
    },
  }, 'builds', body));
}

/* -- Build page ---------------------------------------------------------- */

const SHOT_ALT = {
  en: ['Registry Editor window', 'File Explorer and drive properties', 'Settings: About', 'Task Manager: Performance', 'About Windows dialog', 'Settings: Installed apps'],
  ru: ['Окно редактора реестра', 'Проводник и свойства диска', 'Параметры: О системе', 'Диспетчер задач: Производительность', 'Окно «О программе Windows»', 'Параметры: Установленные приложения'],
};

// The first screenshot is shown large: the desktop with the About Windows dialog reads best.
// Screenshot size: one [w, h] for the build, or {en, ru} when the two sets were taken at different sizes
const ratioFor = (build, lang) => (Array.isArray(build.ratio) ? build.ratio : build.ratio[lang]);
const SHOT_ORDER = [5, 2, 3, 4, 1, 6];
// Home: the one large screenshot under the download (the desktop with About Windows)
const WINDOW_SHOT = 5;

// shown: the gallery of the image language the page opens with. Its large first shot is on the first screen of a
// desktop, so it loads at once; everything else (and the hidden gallery of the other language) loads lazily.
function gallery(build, imageLang, shown) {
  const [w, h] = ratioFor(build, imageLang);
  const dir = `/images/windows-${build.id}-${imageLang}`;
  return SHOT_ORDER.map((n, index) => {
    const sizes = index === 0 ? '(min-width: 1024px) 720px, 100vw' : '(min-width: 1024px) 140px, 33vw';
    // 240: the thumbnails on ordinary desktop screens (140px at 100-150%); _src/images.py makes all four sizes
    const srcset = [240, 480, 960, 1600].map(x => `${dir}/${n}-${x}.webp ${x}w`).join(', ');
    const loading = index === 0 && shown ? 'loading="eager" fetchpriority="high"' : 'loading="lazy"';
    return `<a class="shot" href="${dir}/${n}-1600.webp"><img src="${dir}/${n}-${index === 0 ? 960 : 480}.webp" srcset="${srcset}" sizes="${sizes}" width="${w}" height="${h}" ${attr('alt', build.shotAlt?.[n]?.en || SHOT_ALT.en[n - 1], build.shotAlt?.[n]?.ru || SHOT_ALT.ru[n - 1])} ${loading} decoding="async"></a>`;
  }).join('\n          ');
}

function buildPage(build, preset) {
  const images = Object.fromEntries(LANGS.map(l => [l, imageFor(build, l)]));
  const other = l => (l === 'ru' ? 'en' : 'ru');
  const start = preset || PAGE_LANG;
  // One block per image language; CSS shows the one chosen in <html data-image>.
  const V = (fn, tag = 'div', cls = '') => LANGS.map(l => `<${tag} class="img-${l}${cls ? ' ' + cls : ''}">${fn(l)}</${tag}>`).join('');
  const switchLink = (l, content, cls = '') =>
    `<a${cls ? ` class="${cls}"` : ''} href="/windows-${build.id}-${l}" data-switch-image="${l}"${l === start ? ' aria-current="true"' : ''}>${content}</a>`;

  // Hover and screen-reader hint on Torrent / Magnet: which image they are for
  const altTitle = {
    torrent: {
      en: attr('title', 'Torrent of the English image', 'Торрент английского образа'),
      ru: attr('title', 'Torrent of the Russian image', 'Торрент русского образа'),
    },
    magnet: {
      en: attr('title', 'Magnet link of the English image', 'Magnet-ссылка английского образа'),
      ru: attr('title', 'Magnet link of the Russian image', 'Magnet-ссылка русского образа'),
    },
  };
  // Under the image switch at the checksums: what is shown and what the other button does
  const sumsHint = {
    en: L('Checksums of the English image. For the Russian one, press “Russian”: the download button switches too.',
      'Показаны суммы английского образа. Для русского нажмите «Русский» — кнопка скачивания тоже переключится.'),
    ru: L('Checksums of the Russian image. For the English one, press “English”: the download button switches too.',
      'Показаны суммы русского образа. Для английского нажмите «Английский» — кнопка скачивания тоже переключится.'),
  };
  const sumsFor = l => [
    ['SHA-256', images[l].sums.sha256], ['SHA-1', images[l].sums.sha1], ['MD5', images[l].sums.md5],
  ].filter(([, value]) => value);

  const body = `<main class="page" id="content">
    <div class="container build">
      <div class="build-head">
        <a href="/" class="back">${icon('back')} ${S.home}</a>
        <h1 class="page-title">${esc(build.title)}</h1>
        <div class="meta">
          <span class="author">${L('Author:', 'Автор:')} <b>somov</b></span>
          <span>${build.version}</span>
          <span aria-hidden="true">·</span>
          <span class="mono">${build.number}</span>
          <span aria-hidden="true">·</span>
          <span>${T(build.date)}</span>
          ${build.final ? `<span class="badge">${S.final}</span>` : ''}
          ${archiveOn() && archivedReleases(build.id).length ? `<a class="link meta-archive" href="${archiveHref()}">${L('Previous versions', 'Предыдущие версии')}</a>` : ''}
        </div>
        ${shareRow()}
        ${build.retired ? `<p class="retired-note">${L(
          `This build is no longer updated: the last version is from ${build.date.en}. For a new PC take <a class="link" href="/windows-11">Windows 11 LTSC</a>; an up-to-date Windows 10 is on the page of builds by <a class="link" href="/ghost-spectre">Ghost Spectre</a>.`,
          `Сборка больше не обновляется: последняя версия — ${build.date.ru.toLowerCase()}. Для нового ПК берите <a class="link" href="/windows-11">Windows 11 LTSC</a>, свежая Windows 10 есть на странице автора <a class="link" href="/ghost-spectre">Ghost Spectre</a>.`)}</p>` : ''}
        <p class="lead">${T(build.lead)}</p>
      </div>

      <aside class="build-panel" ${attr('aria-label', 'Download', 'Скачать')}>
        <div class="panel">
          <div class="panel-title">${esc(build.title)}</div>
          <div class="panel-label">${L('Image language', 'Язык образа')}</div>
          <nav class="seg-links" ${attr('aria-label', 'Image language', 'Язык образа')}>
            ${LANGS.map(l => switchLink(l, imageLangName(l))).join('\n            ')}
          </nav>
          <dl class="panel-rows">
            <div><dt>${L('Size', 'Размер')}</dt><dd>${V(l => sizeL(images[l].size), 'span')}</dd></div>
            <div><dt>${L('Format', 'Формат')}</dt><dd>ISO · x64</dd></div>
          </dl>
          <div class="dl-actions">
            ${V(l => `
              <a class="btn btn-primary btn-block" href="${images[l].url}">${icon('download')} <span>${S.downloadIsoIn[l]}</span></a>
              <div class="dl-alt">
                <a class="btn btn-secondary btn-sm" href="${images[l].url}.torrent" ${altTitle.torrent[l]}>Torrent</a>
                <a class="btn btn-secondary btn-sm" href="${esc(images[l].magnet)}" ${countAttr(images[l].file, 'magnet')} ${altTitle.magnet[l]}>Magnet</a>
              </div>
              ${hashCopy(images[l].sums.sha256)}
              ${statsLine(images[l].file)}`, 'div', 'dl-variant')}
            ${supportNudge}
          </div>
        </div>
        ${tgCard('build')}
      </aside>

      <div class="build-body">
        <section class="section">
          <h2>${L('What’s changed', 'Что изменено')}</h2>
          <ul class="check-list">
            ${build.changes.map(c => `<li>${icon('check')}<span>${T(c)}</span></li>`).join('\n            ')}
          </ul>
        </section>

        <section class="section">
          <h2>${L('Screenshots', 'Скриншоты')}</h2>
          ${LANGS.map(l => `<div class="gallery img-${l}">
          ${gallery(build, l, l === start)}
          </div>`).join('\n          ')}
        </section>

        <section class="section">
          <h2>${L('How to install', 'Как установить')}</h2>
          <ol class="steps">
            <li><span>${L('Download the ISO and verify its checksum.', 'Скачайте ISO и проверьте контрольную сумму.')}</span></li>
            <li><span>${L('Back up your important files: installation can erase the disk.', 'Сохраните важные файлы: установка может стереть диск.')}</span></li>
            <li><span>${L('Write the ISO to a USB drive of 8 GB or more, for example with', 'Запишите ISO на флешку от 8 ГБ, например с помощью')} <a class="link" href="https://rufus.ie/" target="_blank" rel="noopener">Rufus</a>.</span></li>
            <li><span>${L('Boot from the USB drive and follow the installer.', 'Загрузитесь с флешки и следуйте шагам установщика.')}</span></li>
          </ol>
          ${chatHelp('build', L('Something does not work?', 'Что-то не получается?'), L('Ask in the chat', 'Спросите в чате'), L('we will help.', 'поможем.'))}
        </section>

        <section class="section">
          <h2>${L('System requirements', 'Системные требования')}</h2>
          <dl class="req">
            ${build.requirements.map(r => `<div><dt>${T(r.label)}</dt><dd>${T(r.value)}</dd></div>`).join('\n            ')}
          </dl>
        </section>

        <section class="section">
          <h2>${L('Checksums', 'Контрольные суммы')}</h2>
          <!-- The same image switch as in the download panel (they stay in sync), so it reads as
               choosing the image for the whole page, not just for this block -->
          <div class="sums-head">
            <span class="sums-head-label">${L('Image', 'Образ')}</span>
            <nav class="seg-links seg-inline" ${attr('aria-label', 'Image language of the checksums', 'Язык образа для контрольных сумм')}>
              ${LANGS.map(l => switchLink(l, imageLangName(l))).join('\n              ')}
            </nav>
          </div>
          ${V(l => `
          <p class="sums-hint">${sumsHint[l]}</p>
          <div class="sums">
            ${sumsFor(l).map(([label, value]) => `<div class="sum-row">
              <span class="sum-label">${label}</span>
              <span class="sum-val">${value}</span>
              <button type="button" class="icon-btn" data-copy="${value}" ${attr('aria-label', `Copy ${label}`, `Скопировать ${label}`)}>${icon('copy')}</button>
            </div>`).join('\n            ')}
          </div>
          <p class="sums-file">${esc(images[l].file)}</p>`)}
        </section>
      </div>
    </div>
  </main>

  <div class="dl-bar" hidden>
    ${LANGS.map(l => `<a class="btn btn-primary btn-block img-${l}" href="${images[l].url}">${icon('download')} <span>${S.downloadIsoIn[l]} · ${sizeL(images[l].size)}</span></a>`).join('\n    ')}
  </div>

  <dialog class="lightbox" id="lightbox" ${attr('aria-label', 'Screenshot', 'Скриншот')}>
    <img src="data:," alt="">
    <button type="button" class="lb-btn lb-close" ${attr('aria-label', 'Close', 'Закрыть')}>${icon('close')}</button>
    <button type="button" class="lb-btn lb-prev" ${attr('aria-label', 'Previous', 'Предыдущий')}>${icon('left')}</button>
    <button type="button" class="lb-btn lb-next" ${attr('aria-label', 'Next', 'Следующий')}>${icon('right')}</button>
    <div class="lb-count"></div>
  </dialog>`;

  const sizes = LANGS.map(l => formatSize(images[l].size, 'en')).join(' / ');
  write(`windows-${build.id}${preset ? '-' + preset : ''}.html`, shell({
    path: `/windows-${build.id}`,
    imageDefault: preset,
    title: {
      en: `${build.title} - Windows by somov`,
      ru: `${build.title} - Windows от somov`,
    },
    description: {
      en: `${build.title} ${build.version}, build ${build.number}. English and Russian images (${sizes}). Direct download, torrent, magnet and checksums.`,
      ru: `${build.title} ${build.version}, сборка ${build.number}. Образы на русском и английском (${LANGS.map(l => formatSize(images[l].size, 'ru')).join(' / ')}). Прямая загрузка, торрент, magnet и контрольные суммы.`,
    },
  }, 'builds', body, 'has-dl-bar'));
}

/* -- Ghost Spectre ------------------------------------------------------- */

function ghostPage() {
  const row = item => {
    const url = `${CDN}${item.file}`;
    return `<article class="row${item.muted ? ' row-muted' : ''}"${item.recommended ? ' id="recommended"' : ''}>
          <div>
            <h3 class="row-name">${esc(item.name)} ${item.version}</h3>
            <div class="meta">
              <span class="mono">${item.number}</span>
              <span aria-hidden="true">·</span>
              <span>${T(item.date)}</span>
              <span aria-hidden="true">·</span>
              <span>${sizeL(item.size)}</span>
              ${item.status ? `<span class="badge">${T(item.status)}</span>` : ''}
            </div>
            ${item.sha256 ? hashCopy(item.sha256) : ''}
            ${statsLine(item.file, 'download,torrent')}
          </div>
          <div class="row-actions">
            <a class="btn ${item.recommended ? 'btn-primary' : 'btn-secondary'} btn-sm" href="${url}">${icon('download')} <span>${S.download}</span></a>
            <a class="row-text-link" href="${url}.torrent">Torrent</a>
          </div>
        </article>`;
  };

  // "recommended": true in ghost-spectre.json marks the build to suggest when a visitor does not know which to take
  // (move the mark when a newer one comes out). Its name without the group's "Windows 11": "Pro 25H2",
  // or the item's own "pick" when the full name is too long for the hint.
  const pickGroup = ghost.groups.find(g => g.items.some(i => i.recommended));
  const pick = pickGroup?.items.find(i => i.recommended);
  const pickName = pick ? pick.pick || `${pick.name.replace(pickGroup.title, '').trim()} ${pick.version}` : '';
  const pickHint = pick ? `<p class="pick-hint">${L('Not sure which to choose? Take', 'Не знаете, какую выбрать? Берите')} <a class="link" href="#recommended">${esc(pickName)}</a>.</p>` : '';

  const body = `<main class="page" id="content">
    <div class="container container-narrow">
      <a href="/" class="back">${icon('back')} ${S.home}</a>
      <h1 class="page-title">${L('Ghost Spectre builds', 'Сборки Ghost Spectre')}</h1>
      <p class="page-sub">${L('Windows 10/11 · by Ghost Spectre', 'Windows 10/11 · автор Ghost Spectre')}</p>
      <p class="notice">
        ${L('This page is a download mirror. For questions and support, contact the author:', 'Страница работает как зеркало для скачивания. Вопросы и поддержка у автора:')}
        <a class="link" href="${ghost.youtube}" target="_blank" rel="noopener">YouTube</a> ·
        <a class="link" href="${ghost.website}" target="_blank" rel="noopener">${L('Website', 'Сайт')}</a>
      </p>
      ${pickHint}
      <div class="section">
        ${ghost.groups.map(group => `<section class="group">
        <h2 class="group-title">${group.title}</h2>
        <div class="rows">
        ${group.items.map(row).join('\n        ')}
        </div>
        </section>`).join('\n        ')}
      </div>
    </div>
  </main>`;

  write('ghost-spectre.html', shell({
    path: '/ghost-spectre',
    title: { en: 'Ghost Spectre - Windows by somov', ru: 'Ghost Spectre - Windows от somov' },
    description: {
      en: 'Windows 10 and Windows 11 builds by Ghost Spectre: versions, dates and sizes. Direct download and torrent.',
      ru: 'Сборки Windows 10 и Windows 11 от Ghost Spectre: версии, даты и размеры. Прямая загрузка и торрент.',
    },
  }, 'ghost', body));
}

/* -- Archive of old builds ----------------------------------------------- */

// Old releases stay at the same address as when they were current (dl3.somov.org/<file>), so links never change.
// Their magnets carry the direct link as a webseed (ws=), so they download even when nobody seeds them.
const ARCHIVE_CDN = CDN;

function archivePage() {
  const current = Object.fromEntries(builds.map(b => [b.id, b]));
  const imageRow = (release, lang) => {
    const image = release.images[lang];
    const url = `${ARCHIVE_CDN}${image.file}`;
    const magnet = `magnet:?xt=urn:btih:${image.btih}&dn=${encodeURIComponent(image.file)}`
      + `&ws=${encodeURIComponent(url)}${TRACKERS.map(t => `&tr=${encodeURIComponent(t)}`).join('')}`;
    return `<article class="row">
            <div>
              <h3 class="row-name">${imageLangName(lang)}</h3>
              <div class="meta">
                <span>${sizeL(image.size)}</span>
                <span aria-hidden="true">·</span>
                <span>ISO · x64</span>
              </div>
              ${hashCopy(image.sha256)}
              ${statsLine(image.file)}
            </div>
            <div class="row-actions">
              <a class="btn btn-secondary btn-sm" href="${url}">${icon('download')} <span>${S.download}</span></a>
              <a class="row-text-link" href="${url}.torrent">Torrent</a>
              <a class="row-text-link" href="${esc(magnet)}" ${countAttr(image.file, 'magnet')}>Magnet</a>
            </div>
          </article>`;
  };

  const releaseHtml = release => {
    const build = current[release.build];
    return `<section class="group archive-release" id="b-${release.number}">
        <h2 class="group-title"><span class="mono">${release.number}</span> <span class="archive-date">${T(release.date)}</span></h2>
        <p class="archive-sub">${esc(build.title)} ${release.version} · <span class="author">${L('Author:', 'Автор:')} <b>somov</b></span></p>
        <div class="rows">
          ${LANGS.map(l => imageRow(release, l)).join('\n          ')}
        </div>
      </section>`;
  };

  // Builds in the site's order (Windows 11 first), each with its current version and then its older releases
  const archived = builds.filter(b => archivedReleases(b.id).length);
  const names = sep => archived.map(b => `Windows ${b.id}`).join(sep);
  const currentCard = b => `<a class="more-card archive-current" href="/windows-${b.id}">
        <span>
          <span class="more-card-sub">${L('Current version', 'Актуальная версия')}</span>
          <span class="more-card-title">${esc(b.title)} ${b.version} · <span class="mono">${b.number}</span> · ${T(b.date)}</span>
        </span>
        ${icon('d')}
      </a>`;
  const body = `<main class="page" id="content">
    <div class="container container-narrow">
      <a href="/" class="back">${icon('back')} ${S.home}</a>
      <h1 class="page-title">${L('Build archive', 'Архив сборок')}</h1>
      <p class="page-sub">${L(`Previous versions of the ${names(' and ')} builds by somov. Direct download, torrent and magnet.`, `Предыдущие версии сборок ${names(' и ')} от somov. Прямая загрузка, торрент и magnet.`)}</p>
      ${archived.map(currentCard).join('\n      ')}
      <p class="notice">${L('Old versions do not get fixes and updates. Use them if you need exactly this build.', 'Старые версии не получают исправлений и обновлений. Берите их, если нужна именно эта сборка.')}</p>
      <div class="section">
        ${archived.flatMap(b => archivedReleases(b.id)).map(releaseHtml).join('\n      ')}
      </div>
      ${chatHelp('archive', L('Questions about old versions?', 'Есть вопрос по старым версиям?'), L('Ask in the chat', 'Спросите в чате'))}
    </div>
  </main>`;

  const html = shell({
    path: '/archive',
    title: { en: 'Build archive - Windows by somov', ru: 'Архив сборок - Windows от somov' },
    description: {
      en: 'Previous versions of the Windows 11 and Windows 10 IoT Enterprise LTSC builds by somov: direct download, torrent, magnet and SHA-256.',
      ru: 'Предыдущие версии сборок Windows 11 и Windows 10 IoT Enterprise LTSC от somov: прямая загрузка, торрент, magnet и SHA-256.',
    },
  }, 'builds', body);
  write('archive.html', html);
}

/* -- Settings ------------------------------------------------------------ */

const shareRow = () => `<div class="share">
          <div class="share-more">
            <button type="button" class="share-btn" data-share-toggle aria-haspopup="menu" aria-expanded="false">${icon('share')} ${L('Share', 'Поделиться')}</button>
            <div class="share-menu" role="menu" hidden>
              <button type="button" role="menuitem" data-share-copy>${icon('link')} ${L('Copy link', 'Скопировать ссылку')}</button>
              <button type="button" role="menuitem" data-share-native hidden>${icon('share')} ${L('Other apps…', 'Другие приложения…')}</button>
              <span class="share-sep" role="separator"></span>
              <a role="menuitem" href="#" target="_blank" rel="noopener" data-share-service="telegram">Telegram</a>
              <a role="menuitem" href="#" target="_blank" rel="noopener" data-share-service="whatsapp">WhatsApp</a>
              <a role="menuitem" href="#" target="_blank" rel="noopener" data-share-service="vk">${L('VK', 'ВКонтакте')}</a>
              <a role="menuitem" href="#" target="_blank" rel="noopener" data-share-service="x">X</a>
              <a role="menuitem" href="#" target="_blank" rel="noopener" data-share-service="facebook">Facebook</a>
              <a role="menuitem" href="#" target="_blank" rel="noopener" data-share-service="reddit">Reddit</a>
              <a role="menuitem" href="#" data-share-service="email">Email</a>
            </div>
          </div>
          <div class="stats-line share-stats" data-share-stats hidden></div>
        </div>`;

// A quiet line under instructions: the moment a question comes up, the chat is one click away (opens it, see site.js)
// place: where the link is, counted per place by the counter (CHAT_PLACES); the owner sees the clicks under it
const CHAT_PLACES = ['footer', 'build', 'tweak', 'archive', 'settings', 'settings-empty', 'home'];
const chatLink = (place, text, cls = '') =>
  `<a${cls ? ` class="${cls}"` : ''} href="#chat" data-chat-open data-chat-placement="${place}">${text}`;
const chatStats = place => `<div class="stats-line chat-stats" data-chat-stats="${place}" hidden></div>`;
const chatHelp = (place, question, link, tail = '') =>
  `<p class="help-line">${question} ${chatLink(place, link, 'link')}</a>${tail ? ` — ${tail}` : ''}</p>${chatStats(place)}`;

const tgCard = placement => `<a class="tg-card" href="${TELEGRAM}" target="_blank" rel="noopener" data-tg-placement="${placement}">
          <span class="tg-icon">${icon('send')}</span>
          <span class="tg-text">
            <span class="tg-title">${L('Be the first to know about new builds', 'Узнавайте о новых сборках первыми')}</span>
            <span class="tg-sub">${L('Updates, tweaks and answers to questions on Telegram', 'Обновления, твики и ответы на вопросы — в Telegram')}</span>
          </span>
          <span class="tg-action" aria-hidden="true">${icon('d')}</span>
        </a>
        <div class="stats-line tg-stats" data-tg-stats="${placement}" hidden></div>`;

/* -- Tweaks: shared pieces of the settings list and the tweak pages ------- */

const TWEAK_TAGS = {
  admin: L('Run as administrator', 'Нужны права администратора'),
  reboot: L('Restart required', 'Нужна перезагрузка'),
};

const fileTypeOf = file => decodeURIComponent(file).match(/\.[a-z0-9]+$/i)?.[0].toLowerCase() ?? '';

// Plain text of a bilingual value in one language (for <title> and descriptions).
const textIn = (value, lang) => (value && typeof value === 'object' ? value[lang] : value);

// A link may exist in one language only, or point to a different URL per language.
// Owner-only counter line of a tweak: file downloads (counted by the server), copies and link clicks (reported by the site).
// "warning" in settings.json: something to know before applying the tweak
const tweakWarning = item => (item.warning ? `<p class="item-warning">${icon('alert')}<span>${T(item.warning)}</span></p>` : '');
const tweakFiles = item => [item.file, ...(item.downloads ?? []).map(d => d.file)].filter(f => f && !/^https:/.test(f)).map(f => decodeURIComponent(f));   // only dl3 counts downloads
const tweakStats = item => {
  const kinds = [tweakFiles(item).length && 'download', item.commands && 'copy', item.links?.length && 'link'].filter(Boolean);
  return kinds.length ? `<div class="stats-line tweak-stats" data-tweak-stats="${item.id}" data-kinds="${kinds.join(',')}" hidden></div>` : '';
};
const tweakCount = (id, kind) => `data-count-tweak="${id}" data-count-kind="${kind}"`;

// "main" in settings.json: the link is what people open the page for (a program on its own site), so it is a button.
const mainLinks = (item, size = '') => {
  const main = (item.links ?? []).filter(l => l.main);
  return main.length ? `<div class="main-links">${main.map(l => tweakLinkHtml(l, item.id, `btn btn-${size ? 'secondary' : 'primary'}${size}`)).join('')}</div>` : '';
};
const quietLinks = item => {
  const quiet = (item.links ?? []).filter(l => !l.main);
  return quiet.length ? `<div class="item-links">${quiet.map(l => tweakLinkHtml(l, item.id)).join('')}</div>` : '';
};

const tweakLinkHtml = (link, id, look = 'link') => {
  const mark = look === 'link' ? '' : ` ${icon('external')}`;
  const labelFor = lang => (typeof link.label === 'object' ? link.label[lang] : link.label);
  const urlFor = lang => (typeof link.url === 'object' ? link.url[lang] : link.url);
  if (labelFor('en') && labelFor('ru') && urlFor('en') === urlFor('ru')) {
    return `<a class="${look}" href="${esc(urlFor('en'))}" target="_blank" rel="noopener" ${tweakCount(id, 'link')}>${T(link.label)}${mark}</a>`;
  }
  return LANGS.filter(labelFor).map(lang =>
    `<a class="${look} lang-${lang}" href="${esc(urlFor(lang))}" target="_blank" rel="noopener" ${tweakCount(id, 'link')}>${esc(labelFor(lang))}${mark}</a>`).join('');
};

// A command on screen never breaks inside a flag ("-Analyze"); the copy button copies the exact text from data-copy
const codeHtml = code => esc(code).replace(/(^|\s)(-[\w:]+)/g, '$1<span class="nb">$2</span>');
const tweakCommands = item => (item.commands ? `<div class="commands">${item.commands.map(c => `<div>
              <div class="command-label">${T(c.label)}</div>
              <div class="command"><code>${codeHtml(c.code)}</code><button type="button" class="icon-btn" data-copy="${esc(c.code)}" ${tweakCount(item.id, 'copy')} ${attr('aria-label', `Copy command: ${textIn(c.label, 'en')}`, `Скопировать команду: ${textIn(c.label, 'ru')}`)}>${icon('copy')}</button></div>
            </div>`).join('')}</div>` : '');
const tweakDownloads = item => (item.downloads ? `<div class="main-links">${item.downloads.map(d => `<a class="btn btn-primary" href="${CDN}${d.file}">${icon('download')} ${esc(d.label)}</a>`).join('')}</div>` : '');
const tweakKeys = item => (item.keys ? `<dl class="keys">${item.keys.map(k => `<div><dt>${T(k.combo)}</dt><dd>${T(k.desc)}</dd></div>`).join('')}</dl>` : '');
const tweakTags = item => (item.tags?.length ? `<div class="item-tags">${item.tags.map(tag => `<span class="badge">${TWEAK_TAGS[tag]}</span>`).join('')}</div>` : '');

// General "how to apply" steps by file type; only facts that hold for any file of that type.
function applySteps(item) {
  const type = fileTypeOf(item.file);
  const admin = item.tags?.includes('admin');
  const reboot = item.tags?.includes('reboot');
  const download = L('Download the file.', 'Скачайте файл.');
  let steps;
  if (type === '.reg') {
    steps = [download, L('Double-click it to run.', 'Запустите его двойным щелчком.'), L('Confirm adding the data to the registry.', 'Подтвердите добавление данных в реестр.')];
  } else if (type === '.bat' || type === '.cmd') {
    steps = [download, admin
      ? L('Right-click it and choose “Run as administrator”.', 'Нажмите на него правой кнопкой и выберите «Запуск от имени администратора».')
      : L('Run it with a double-click.', 'Запустите его двойным щелчком.')];
  } else if (type === '.zip' || type === '.rar') {
    steps = [L('Download the archive.', 'Скачайте архив.'), L('Unpack it to any folder.', 'Распакуйте его в любую папку.'), L('Run the program or script from that folder.', 'Запустите программу или скрипт из этой папки.')];
  } else {
    steps = [download, L('Run it and follow the instructions on the screen.', 'Запустите его и следуйте инструкциям на экране.')];
  }
  if (reboot) steps.push(L('Restart your computer.', 'Перезагрузите компьютер.'));
  return steps;
}

function settingsPage() {
  const TAGS = TWEAK_TAGS;
  const fileType = fileTypeOf;
  const linkHtml = tweakLinkHtml;

  // Both languages are searchable, whichever one is on screen.
  const plain = value => (value && typeof value === 'object' ? Object.values(value) : [value]);

  // Words people type that the texts do not contain (the category name is added for every item)
  const SEARCH_EXTRA = {
    store: ['магазин', 'магазин приложений', 'app store'],
    browsers: ['хром', 'яндекс', 'браузер', 'chrome', 'yandex', 'firefox', 'opera'],
    'turn-off-telemetry': ['слежка', 'tracking'],
    donotspy11: ['слежка', 'телеметрия', 'telemetry', 'tracking'],
  };
  const itemHtml = item => {
    const categoryTitle = settings.categories.find(c => c.id === item.category)?.title;
    const searchText = [
      ...plain(categoryTitle), ...(SEARCH_EXTRA[item.id] ?? []), ...(SEARCH_EXTRA[item.category] ?? []),
      ...plain(item.title), ...plain(item.desc), ...plain(item.warning), item.file ? decodeURIComponent(item.file.split('/').pop()) : '',
      ...(item.commands ?? []).flatMap(c => [...plain(c.label), c.code]),
      ...(item.downloads ?? []).map(d => d.label),
      ...(item.keys ?? []).flatMap(k => [...plain(k.combo), ...plain(k.desc)]),
      ...(item.links ?? []).flatMap(link => plain(link.label)),
    ].filter(Boolean).join(' ').toLowerCase();

    const hasAction = Boolean(item.file);
    return `<article class="item" id="${item.id}" data-category="${item.category}" data-search="${esc(searchText)}">
          <div${hasAction ? '' : ' class="item-full"'}>
            <h3 class="item-title"><a href="/tweaks/${item.id}">${T(item.title)}</a></h3>
            ${item.desc ? `<p class="item-desc">${T(item.desc)}</p>` : ''}
            ${tweakWarning(item)}
            ${item.tags?.length ? `<div class="item-tags">${item.tags.map(tag => `<span class="badge">${TAGS[tag]}</span>`).join('')}</div>` : ''}
            ${mainLinks(item, ' btn-sm')}${quietLinks(item)}
            ${item.commands ? `<div class="commands">${item.commands.map(c => `<div>
              <div class="command-label">${T(c.label)}</div>
              <div class="command"><code>${codeHtml(c.code)}</code><button type="button" class="icon-btn" data-copy="${esc(c.code)}" ${tweakCount(item.id, 'copy')} ${attr('aria-label', `Copy command: ${textIn(c.label, 'en')}`, `Скопировать команду: ${textIn(c.label, 'ru')}`)}>${icon('copy')}</button></div>
            </div>`).join('')}</div>` : ''}
            ${item.downloads ? `<div class="chip-links">${item.downloads.map(d => `<a class="btn btn-secondary btn-sm" href="${CDN}${d.file}">${icon('download')} ${esc(d.label)}</a>`).join('')}</div>` : ''}
            ${item.keys ? `<dl class="keys">${item.keys.map(k => `<div><dt>${T(k.combo)}</dt><dd>${T(k.desc)}</dd></div>`).join('')}</dl>` : ''}
            ${tweakStats(item)}
          </div>
          ${hasAction ? `<div class="item-action">
            <a class="btn btn-secondary btn-sm" href="${tweakUrl(item.file)}">${icon('download')} <span>${S.download}</span> <span class="file-type">${fileType(item.file)}</span></a>
          </div>` : ''}
        </article>`;
  };

  // The first section of the page, from _src/data/featured.json ("show": false hides it).
  // It works like a category: its own chip, search and filter. "file" is a file name on dl3 or a full https:// address.
  const featuredHtml = () => {
    if (!featured.show) return '';
    const f = featured;
    const external = Boolean(f.file && /^https?:\/\//.test(f.file));
    const fileUrl = f.file && (external ? f.file : CDN + f.file);
    // The file name for the type label and search. A download address like ...items?path=/dir/name.cmd&download=true
    // keeps the name in the "path" parameter, not at the end of the URL.
    const nameOf = url => {
      const { pathname, searchParams } = new URL(url);
      return decodeURIComponent((searchParams.get('path') || pathname).split('/').pop());
    };
    const fileName = f.file && (external ? nameOf(f.file) : decodeURIComponent(f.file.split('/').pop()));
    const searchText = [...plain(f.heading), ...plain(f.title), ...plain(f.desc), ...plain(f.link?.label), fileName]
      .filter(Boolean).join(' ').toLowerCase();
    // Owner-only line, like the tweaks: downloads of a file on dl3 and clicks on the link
    // A file elsewhere never reaches dl3, so its button reports the click instead (counted with the link clicks)
    const statsFile = f.file && !external ? fileName : '';
    const kinds = [statsFile && 'download', (f.link?.url || external) && 'link'].filter(Boolean);
    const featuredStats = kinds.length
      ? `<div class="stats-line tweak-stats" data-tweak-stats="featured" data-kinds="${kinds.join(',')}" hidden></div>`
      : '';
    return `<section class="section group" data-group="featured">
        <h2 class="group-title">${T(f.heading)}</h2>
        <div class="rows">
        <article class="item" id="featured" data-category="featured" data-search="${esc(searchText)}">
          <div${fileUrl ? '' : ' class="item-full"'}>
            <h3 class="item-title">${T(f.title)}</h3>
            ${f.desc ? `<p class="item-desc">${T(f.desc)}</p>` : ''}
            ${f.link?.url ? `<div class="item-links">${tweakLinkHtml(f.link, 'featured')}</div>` : ''}
            ${featuredStats}
          </div>
          ${fileUrl ? `<div class="item-action">
            <a class="btn btn-secondary btn-sm" href="${esc(fileUrl)}"${external ? ' ' + tweakCount('featured', 'link') : ''}>${icon('download')} <span>${S.download}</span> <span class="file-type">${fileTypeOf(fileName)}</span></a>
          </div>` : ''}
        </article>
        </div>
      </section>`;
  };

  const body = `<main class="page" id="content">
    <div class="container container-narrow">
      <a href="/" class="back">${icon('back')} ${S.home}</a>
      <h1 class="page-title">${L('Settings for Windows', 'Настройки для Windows')}</h1>
      <p class="page-sub">${L('Tools, tweaks and guides', 'Утилиты, твики и инструкции')}</p>

      <div class="toolbar">
        <label class="search">
          <span class="sr-only">${L('Search', 'Поиск')}</span>
          ${icon('search')}
          <input type="search" id="settings-search" ${attr('placeholder', 'Search: telemetry, drivers, Store…', 'Поиск: телеметрия, драйверы, Store…')} autocomplete="off">
        </label>
      </div>
      <!-- Only the search stays on screen while scrolling; the categories scroll away with the page -->
      <div class="chips" role="group" ${attr('aria-label', 'Categories', 'Категории')}>
        <button type="button" class="chip" data-category="all" aria-pressed="true">${L('All', 'Все')}</button>
        ${featured.show ? `<button type="button" class="chip" data-category="featured" aria-pressed="false">${T(featured.heading)}</button>` : ''}
        ${settings.categories.map(c => `<button type="button" class="chip" data-category="${c.id}" aria-pressed="false">${T(c.title)}</button>`).join('\n        ')}
      </div>

      ${toolbox.publish ? `<!-- somov Toolbox: everything on this page in one window on the user's PC (toolbox/, built from settings.json) -->
      <section class="toolbox-card" ${attr('aria-label', 'somov Toolbox', 'somov Toolbox')}>
        <div>
          <h2 class="toolbox-card-title">somov Toolbox</h2>
          <p class="toolbox-card-desc">${L('Everything on this page in one window: tick what you need and press Apply. For Windows 10 and 11.', 'Всё с этой страницы в одном окне: отметьте нужное и нажмите «Применить». Для Windows 10 и 11.')}</p>
          <p class="toolbox-card-note">${L('Unpack the zip and run <b>Start somov Toolbox.cmd</b>. In builds by somov it is already on the desktop.', 'Распакуйте архив и запустите <b>Start somov Toolbox.cmd</b>. В сборках от somov он уже на рабочем столе.')}</p>
        </div>
        <a class="btn btn-secondary btn-sm toolbox-card-btn" href="/toolbox/somov-toolbox.zip" download ${countAttr('somov-toolbox.zip', 'download')}>${icon('download')} <span>${S.download}</span> <span class="file-type">.zip</span></a>
      </section>` : ''}

      <p class="result-count" id="result-count" role="status"></p>
      <details class="owner-stats" id="owner-stats" hidden>
        <summary>${L('Popularity (visible only to you)', 'Популярность (видно только вам)')}</summary>
        <ol></ol>
      </details>
      <p class="empty" id="empty" hidden>${L('Nothing found. Try another word or category, or', 'Ничего не найдено. Попробуйте другое слово или категорию — или')} ${chatLink('settings-empty', L('ask in the chat', 'спросите в чате'), 'link')}</a>.</p>

      ${featuredHtml()}

      ${settings.categories.map(c => `<section class="section group" data-group="${c.id}">
        <h2 class="group-title">${T(c.title)}</h2>
        <div class="rows">
        ${settings.items.filter(i => i.category === c.id).map(itemHtml).join('\n        ')}
        </div>
      </section>`).join('\n      ')}
      ${chatHelp('settings', L('Did not find the setting you need?', 'Не нашли нужную настройку?'), L('Ask in the chat', 'Спросите в чате'))}
    </div>
  </main>`;

  write('settings-for-windows.html', shell({
    path: '/settings-for-windows',
    title: { en: 'Settings for Windows - Windows by somov', ru: 'Настройки для Windows - Windows от somov' },
    description: {
      en: 'Windows tweaks, drivers, PowerShell commands and useful tools, with search and categories.',
      ru: 'Твики Windows, драйверы, команды PowerShell и полезные утилиты, с поиском и категориями.',
    },
  }, 'settings', body));
}

/* -- Tweak pages ------------------------------------------------------------ */

function tweakPage(item) {
  const category = settings.categories.find(c => c.id === item.category);
  const related = settings.items.filter(i => i.category === item.category && i !== item).slice(0, 6);
  const titleIn = lang => textIn(item.title, lang);
  const baseDesc = lang => textIn(item.desc, lang)
    || [titleIn(lang), ...(item.commands ?? []).map(c => textIn(c.label, lang))].join('. ');
  // Search results show the description: a short one ("Run wsreset.bat.") gets a sentence about what the page
  // gives, so it reads as a full snippet (about 70-160 characters)
  const DESC_TAIL = {
    file: { en: 'Free download and step-by-step instructions on somov.org.', ru: 'Бесплатная загрузка и пошаговая инструкция на somov.org.' },
    page: { en: 'Details, links and instructions on somov.org.', ru: 'Описание, ссылки и инструкция на somov.org.' },
  };
  const descIn = lang => {
    const base = baseDesc(lang).trim();
    if (base.length >= 90) return base;
    const end = /[.!?…]$/.test(base) ? '' : '.';
    return `${base}${end} ${DESC_TAIL[item.file ? 'file' : 'page'][lang]}`;
  };
  // A long tweak name leaves no room for the full site name in the title (search results cut it at ~65 characters)
  const titleFor = (lang, suffix) => {
    const full = `${titleIn(lang)} - ${suffix}`;
    return full.length <= 65 ? full : `${titleIn(lang)} - somov`;
  };

  const action = item.file ? `<section class="tweak-card">
          <div class="tweak-download">
            <a class="btn btn-primary" href="${tweakUrl(item.file)}">${icon('download')} <span>${S.download}</span></a>
            <span class="file-type">${fileTypeOf(item.file)}</span>
          </div>
          <h2>${L('How to apply', 'Как применить')}</h2>
          <ol class="steps">
            ${applySteps(item).map(step => `<li><span>${step}</span></li>`).join('\n            ')}
          </ol>
          ${chatHelp('tweak', L('Did not work?', 'Не сработало?'), L('Ask in the chat', 'Спросите в чате'))}
        </section>` : '';
  const extras = [tweakCommands(item), tweakDownloads(item), tweakKeys(item)].filter(Boolean).join('');

  const body = `<main class="page" id="content">
    <div class="container container-narrow">
      <a href="/settings-for-windows" class="back">${icon('back')} ${L('Settings for Windows', 'Настройки для Windows')}</a>
      <p class="tweak-category">${T(category.title)}</p>
      <h1 class="page-title">${T(item.title)}</h1>
      ${shareRow()}
      ${item.desc ? `<p class="lead">${T(item.desc)}</p>` : ''}
      ${tweakWarning(item)}
      ${tweakTags(item)}
      ${mainLinks(item)}${quietLinks(item)}
      ${tweakStats(item)}
      ${action}
      ${extras ? `<section class="tweak-card">${extras}${item.file ? '' : chatHelp('tweak', L('Did not work?', 'Не сработало?'), L('Ask in the chat', 'Спросите в чате'))}</section>` : ''}
      ${related.length ? `<section class="section">
        <h2>${L('More in this category', 'Ещё в этой категории')}</h2>
        <div class="rows">
          ${related.map(r => `<a class="related" href="/tweaks/${r.id}"><span>${T(r.title)}</span>${icon('d')}</a>`).join('\n          ')}
        </div>
      </section>` : ''}
    </div>
  </main>`;

  write(`tweaks/${item.id}.html`, shell({
    path: `/tweaks/${item.id}`,
    title: {
      en: titleFor('en', 'Windows tweaks by somov'),
      ru: titleFor('ru', 'настройки Windows от somov'),
    },
    description: { en: descIn('en'), ru: descIn('ru') },
  }, 'settings', body));
}

/* -- 404 ----------------------------------------------------------------- */

function notFoundPage() {
  write('404.html', `<!DOCTYPE html>
<html lang="en" data-title-en="Page not found - Windows by somov" data-title-ru="Страница не найдена - Windows от somov">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1, interactive-widget=resizes-content">
  <title>404 - Windows by somov</title>
  <meta name="robots" content="noindex">
  <meta name="theme-color" content="#0f1115">
  <meta name="color-scheme" content="dark">
  <link rel="icon" href="/favicon.ico" sizes="any">
  <script>
  // GitHub Pages shows this page for any missing address. Common variants of a real address are sent to it:
  // a trailing slash (/support/), capital letters (/Support), .html and /index (/support.html), and /tweaks/ to
  // the settings list. The fixed address never changes again, so this cannot loop.
  (function(){var p=location.pathname,q=p.toLowerCase().replace(/\\.html$/,'').replace(/\\/index$/,'/').replace(/(.)\\/+$/,'$1');
  if(/^(\\/ru)?\\/tweaks$/.test(q))q=q.replace(/tweaks$/,'settings-for-windows');
  if(q!==p)location.replace(q+location.search+location.hash);})();
  </script>
  ${langScript}
  <link rel="stylesheet" href="${CSS_URL}">
</head>
<body>
  ${header('')}
  <main class="not-found" id="content">
    <h1 class="not-found-code">404</h1>
    <p>${L('This page doesn’t exist.', 'Такой страницы не существует.')}</p>
    <a class="btn btn-primary" href="/">${icon('back')} <span>${L('Back to home', 'На главную')}</span></a>
    <!-- Most people land here from an old link to a build or a tweak: the sections are one click away -->
    <nav class="not-found-links" ${attr('aria-label', 'Sections', 'Разделы')}>
      <a href="/windows-11">Windows 11</a>
      <a href="/windows-10">Windows 10</a>
      <a href="/ghost-spectre">Ghost Spectre</a>
      <a href="/settings-for-windows">${L('Settings for Windows', 'Настройки для Windows')}</a>
    </nav>
  </main>
  ${footer()}
</body>
</html>
`);
}

/* -- Support ------------------------------------------------------------- */

// One card for all coins: pick a coin from a list, then a network if the coin has several.
function cryptoCard(copyRow) {
  const first = CRYPTO[0];
  const variants = CRYPTO.flatMap(coin => coin.networks.map(net => ({ coin, net, key: coin.networks.length > 1 ? `${coin.id}-${net.id}` : coin.id })));
  const isDefault = v => v.coin === first && v.net === first.networks[0];
  const chevron = `<svg class="select-chevron" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="m6 9 6 6 6-6"/></svg>`;
  return `<article class="support-card crypto" id="crypto" data-crypto>
          <h2>${L('Crypto', 'Криптовалюта')}</h2>
          <div class="crypto-fields">
            <div class="select-field">
              <label class="select-label" for="crypto-coin">${L('Coin', 'Монета')}</label>
              <span class="select-wrap">
                <select id="crypto-coin" data-coin-select>
                  ${CRYPTO.map(coin => `<option value="${coin.id}" data-name="${coin.name}" data-sub="${coin.title}">${coin.name} · ${coin.title}</option>`).join('')}
                </select>
                ${chevron}
              </span>
            </div>
            ${CRYPTO.filter(coin => coin.networks.length > 1).map(coin => `<div class="select-field" data-networks-for="${coin.id}"${coin === first ? '' : ' hidden'}>
              <label class="select-label" for="crypto-network-${coin.id}">${L('Network', 'Сеть')}</label>
              <span class="select-wrap">
                <select id="crypto-network-${coin.id}" data-network-select>
                  ${coin.networks.map(net => {
                    const name = net.network.replace(/\s*\(.*\)$/, '');
                    const sub = net.label && net.label !== name ? net.label : '';
                    return `<option value="${net.id}" data-name="${name}" data-sub="${sub}">${net.network}</option>`;
                  }).join('')}
                </select>
                ${chevron}
              </span>
            </div>`).join('\n            ')}
          </div>
          <!-- All QR codes load with the page (about 13 KB together), so switching coin or network is instant -->
          ${variants.map(v => `<div class="crypto-variant" data-variant="${v.key}"${isDefault(v) ? '' : ' hidden'}>
            <a class="qr-wrap" href="/images/qr-${v.net.qr}.png" download="somov-${v.key}-qr.png" ${attr('title', 'Save QR code', 'Сохранить QR-код')}>
              <img class="qr" src="/images/qr-${v.net.qr}.svg" width="160" height="160" ${attr('alt', `QR code of the ${v.coin.name} address`, `QR-код адреса ${v.coin.name}`)} loading="eager">
              <span class="qr-save" aria-hidden="true">${icon('download')}</span>
            </a>
            <div class="crypto-info">
              <p class="crypto-warning">${L(`Send only <b>${v.coin.name}</b> on the <b>${v.net.network}</b> network. A transfer on another network may be lost.`, `Отправляйте только <b>${v.coin.name}</b> в сети <b>${v.net.network}</b>. Перевод в другой сети может потеряться.`)}</p>
              ${copyRow(v.net.address, v.coin.name)}
            </div>
          </div>`).join('\n          ')}
          <noscript>
            <ul class="crypto-list">
              ${variants.map(v => `<li><b>${v.coin.name} · ${v.net.network}</b><br><code>${v.net.address}</code></li>`).join('')}
            </ul>
          </noscript>
        </article>`;
}

function supportPage() {
  const copyRow = (value, label) => `<div class="address">
            <code>${esc(value)}</code>
            <button type="button" class="icon-btn" data-copy="${esc(value)}" ${attr('aria-label', `Copy ${label} address`, `Скопировать адрес ${label}`)}>${icon('copy')}</button>
          </div>`;

  const cards = [
    DONATE.patreon && `<article class="support-card support-card-main">
          <h2>Patreon</h2>
          <p>${L('Any bank card, one-time or monthly.', 'Любая банковская карта, разово или ежемесячно.')}</p>
          <a class="btn btn-primary" href="${esc(DONATE.patreon)}" target="_blank" rel="noopener">${L('Support on Patreon', 'Поддержать на Patreon')}</a>
        </article>`,
    `<article class="support-card support-card-yoomoney" id="yoomoney">
          <h2>${L('YooMoney', 'ЮMoney')}</h2>
          <p>${L('Russian bank cards and YooMoney wallet.', 'Российские карты и кошелёк ЮMoney.')}</p>
          <a class="btn btn-secondary" href="${esc(DONATE.yoomoney)}" target="_blank" rel="noopener">${L('Open YooMoney', 'Перейти в ЮMoney')} ${icon('external')}</a>
        </article>`,
    cryptoCard(copyRow),
  ].filter(Boolean);

  const body = `<main class="page" id="content">
    <div class="container container-narrow">
      <a href="/" class="back">${icon('back')} ${S.home}</a>
      <h1 class="page-title">${L('Support the project', 'Поддержать проект')}</h1>
      <p class="page-sub">${L('All builds and tools on somov.org are free. If they saved you time, you can support the project: it helps pay for the servers and keep the builds up to date. Thank you!', 'Все сборки и утилиты на somov.org бесплатные. Если они сэкономили вам время, можно поддержать проект: это помогает оплачивать серверы и обновлять сборки. Спасибо!')}</p>
      <div class="support-grid">
        ${cards.join('\n        ')}
      </div>
    </div>
  </main>`;

  write('support.html', shell({
    path: '/support',
    title: { en: 'Support the project - Windows by somov', ru: 'Поддержать проект - Windows от somov' },
    description: {
      en: 'Ways to support Windows by somov: YooMoney (Russian bank cards) and crypto (USDT, USDC, BTC, ETH, LTC, DOGE).',
      ru: 'Как поддержать Windows by somov: ЮMoney (российские карты) и криптовалюта (USDT, USDC, BTC, ETH, LTC, DOGE).',
    },
  }, '', body));
}

/* -- Robots and sitemap -------------------------------------------------- */

// Every page of the site, without the /ru prefix and the -en / -ru build variants
const sitePaths = () => ['/', '/ghost-spectre', '/settings-for-windows', '/support',
  ...builds.map(b => `/windows-${b.id}`),
  ...settings.items.map(i => `/tweaks/${i.id}`)];

// Tweak downloads are counted per tweak, not per file name: a new version of a tool comes with a new file name,
// and its count must go on. The counter remembers every file -> tweak pair it has ever seen, so an old file
// opened from an old link still counts for the same tweak. Builds (somov and Ghost Spectre) are not listed:
// their counts are per file, so a new build starts from zero.
function counterFiles() {
  const files = {};
  for (const item of settings.items) for (const file of tweakFiles(item)) files[file] = `tweak:${item.id}`;
  if (featured.show && featured.file && !/^https?:[/][/]/.test(featured.file)) {
    files[decodeURIComponent(featured.file.split('/').pop())] = 'tweak:featured';
  }
  return files;
}

// What the counter on dl3 accepts: it downloads this file from somov.org and ignores anything else,
// so nobody can fill the stats with made-up pages or tweaks.
function counterKeys() {
  writeFileSync(join(ROOT, 'counter-keys.json'), JSON.stringify({
    pages: sitePaths(),
    tweaks: [...settings.items.map(i => i.id), ...(featured.show ? ['featured'] : [])],
    places: ['header', 'footer', 'home', 'build', 'download'], // data-tg-placement of the Telegram links ('download': the line after a download, site.js)
    chatplaces: CHAT_PLACES, // data-chat-placement of the links that open the site chat
    files: counterFiles(),
  }, null, 2) + '\n');
}

function sitemap() {
  const paths = sitePaths();
  const alternates = path => LANGS.map(l => `    <xhtml:link rel="alternate" hreflang="${l}" href="${SITE}${langPath(l, path)}"/>`).join('\n');
  write('sitemap.xml', `<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" xmlns:xhtml="http://www.w3.org/1999/xhtml">
${paths.flatMap(path => LANGS.map(lang => `  <url>
    <loc>${SITE}${langPath(lang, path)}</loc>
${alternates(path)}
  </url>`)).join('\n')}
</urlset>
`);
  write('robots.txt', `User-agent: *\nAllow: /\n\nSitemap: ${SITE}/sitemap.xml\n`);
}

/* -- Run ----------------------------------------------------------------- */

for (const build of builds) {
  for (const imageLang of LANGS) {
    for (const n of SHOT_ORDER) {
      const shot = join(ROOT, `images/windows-${build.id}-${imageLang}/${n}-1600.webp`);
      if (!existsSync(shot)) throw new Error(`Missing screenshot: ${shot}. Run: python _src/images.py`);
    }
  }
}

for (const lang of LANGS) {
  PAGE_LANG = lang;
  homePage();
  ghostPage();
  if (archive.publish) archivePage();
  settingsPage();
  for (const item of settings.items) tweakPage(item);
  supportPage();
  for (const build of builds) {
    buildPage(build, null);
    for (const imageLang of LANGS) buildPage(build, imageLang);
  }
}
// The archive while it is not published: its page, the home page and the Windows 11 page with the links to it,
// into _preview/ only. Open /_preview/archive, /_preview/ and /_preview/windows-11 on the local server.
if (!archive.publish) {
  PREVIEW = true;
  for (const lang of LANGS) {
    PAGE_LANG = lang;
    archivePage();
    homePage();
    for (const build of builds.filter(b => archivedReleases(b.id).length)) buildPage(build, null);
  }
  PREVIEW = false;
}
PAGE_LANG = 'en';
notFoundPage();
sitemap();
counterKeys();
// somov Toolbox: the Settings items for the toolbox window (toolbox/items.json, served at somov.org/toolbox/)
writeToolboxFeed(ROOT, settings, { cdn: CDN, site: SITE });
console.log('Site built.');
