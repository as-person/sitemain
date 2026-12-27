(function () {
  'use strict';

  const $ = (selector, root = document) => root.querySelector(selector);
  const $$ = (selector, root = document) => Array.from(root.querySelectorAll(selector));
  const root = document.documentElement;

  const STRINGS = {
    en: { copied: 'Copied', copyFailed: 'Could not copy', found: 'Found', clicks: 'Downloads', download: 'Download', linkCopied: 'Link copied', copies: 'Copies', linkClicks: 'Link clicks', tgClicks: 'Telegram clicks', fromHere: 'from here', views: 'Page views', today: 'today', week: '7 days', month: '30 days', total: 'all time', allCount: 'total', people: 'people', repeated: 'repeated', sum: 'Total', onlyYou: 'visible only to you', viaKey: 'signed in by key', shareMenu: 'Share menu', shareOpened: 'opened', shared: 'shared', share_open: 'Opened the menu', share_copy: 'Copy link', share_native: 'Other apps', share_vk: 'VK', chatClicks: 'Chat opened' },
    ru: { copied: 'Скопировано', copyFailed: 'Не удалось скопировать', found: 'Найдено', clicks: 'Скачиваний', download: 'Скачать', linkCopied: 'Ссылка скопирована', copies: 'Копирований', linkClicks: 'Переходов', tgClicks: 'Переходов в Telegram', fromHere: 'отсюда', views: 'Просмотры страницы', today: 'сегодня', week: 'неделя', month: 'месяц', total: 'за всё время', allCount: 'всего', people: 'людей', repeated: 'повторно', sum: 'Итого', onlyYou: 'видно только вам', viaKey: 'вход по ключу', shareMenu: 'Меню «Поделиться»', shareOpened: 'открыли', shared: 'поделились', share_open: 'Открыли меню', share_copy: 'Скопировать ссылку', share_native: 'Другие приложения', share_vk: 'ВКонтакте', chatClicks: 'Открыли чат' },
  };
  const currentLang = () => (root.lang === 'ru' ? 'ru' : 'en');
  const t = key => STRINGS[currentLang()][key];

  /* Language: both languages are in the page, the class on <html> picks one */
  function applyLang(lang) {
    root.lang = lang;
    root.classList.toggle('lang-ru-active', lang === 'ru');
    root.classList.toggle('lang-en-active', lang !== 'ru');
    const title = lang === 'ru' ? root.dataset.titleRu : root.dataset.titleEn;
    if (title) document.title = title;
    $$('[data-i18n]').forEach(element => {
      Object.entries(JSON.parse(element.dataset.i18n)).forEach(([name, values]) => {
        element.setAttribute(name, values[lang]);
      });
    });
    $$('[data-set-lang]').forEach(button => {
      button.setAttribute('aria-pressed', String(button.dataset.setLang === lang));
    });
  }

  const languageListeners = [];
  $$('[data-set-lang]').forEach(button => {
    button.addEventListener('click', () => {
      const lang = button.dataset.setLang;
      try { localStorage.setItem('siteLanguage', lang); } catch (e) {}
      applyLang(lang);
      languageListeners.forEach(listener => listener(lang));
    });
  });
  applyLang(currentLang());

  /* Toast and copy to clipboard */
  const toast = $('#toast');
  let toastTimer;
  function showToast(message) {
    if (!toast) return;
    toast.textContent = message;
    toast.classList.add('is-visible');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => toast.classList.remove('is-visible'), 1800);
  }

  function legacyCopy(text) {
    const area = document.createElement('textarea');
    area.value = text;
    area.style.position = 'fixed';
    area.style.opacity = '0';
    document.body.appendChild(area);
    area.select();
    const copied = document.execCommand('copy');
    area.remove();
    if (!copied) throw new Error('copy failed');
  }

  function copyText(text) {
    if (navigator.clipboard && window.isSecureContext) {
      return navigator.clipboard.writeText(text).catch(() => legacyCopy(text));
    }
    return new Promise(resolve => resolve(legacyCopy(text)));
  }

  $$('[data-copy]').forEach(button => {
    let timer;
    button.addEventListener('click', () => {
      copyText(button.dataset.copy).then(() => {
        button.classList.add('is-copied');
        showToast(t('copied'));
        clearTimeout(timer);
        timer = setTimeout(() => button.classList.remove('is-copied'), 1800);
      }).catch(() => showToast(t('copyFailed')));
    });
  });

  /* Download counter: report clicks; the server returns the counts only to the owner's IP */
  const COUNTER = 'https://dl3.somov.org/api';
  // On the owner's own device (opened once with /?owner=<token>, see `analytics` in _src/build.mjs) every request
  // carries the token: the counter shows the stats and does not count the owner, on any network.
  const withOwner = url => (window.ownerToken ? url + (url.includes('?') ? '&' : '?') + 'owner=' + encodeURIComponent(window.ownerToken) : url);
  // Sends a counter request that survives leaving the page
  const ping = url => {
    if (!(navigator.sendBeacon && navigator.sendBeacon(url))) fetch(url, { method: 'POST', mode: 'no-cors', keepalive: true }).catch(() => {});
  };
  // The page as the counter knows it: /ru copies and the -en / -ru build addresses are the same page
  const pagePathNow = () => (location.pathname.toLowerCase()
    .replace(/\.html$/, '').replace(/\/index$/, '/').replace(/^\/ru(?=\/|$)/, '')
    .replace(/^(\/windows-1[01])-(en|ru)$/, '$1').replace(/(.)\/+$/, '$1')) || '/';

  function reportClick(event) {
    const link = event.target.closest && event.target.closest('[data-count-file], [data-count-tweak]');
    if (!link) return;
    const target = link.dataset.countTweak ? 'tweak=' + link.dataset.countTweak : 'file=' + encodeURIComponent(link.dataset.countFile);
    const url = withOwner(COUNTER + '/count?' + target + '&kind=' + link.dataset.countKind);
    if (!(navigator.sendBeacon && navigator.sendBeacon(url))) {
      fetch(url, { method: 'POST', mode: 'no-cors', keepalive: true }).catch(() => {});
    }
  }
  document.addEventListener('click', reportClick);
  document.addEventListener('auxclick', event => {
    if (event.button === 1) reportClick(event);
  });

  let statsCounts = null;
  // Owner stats: a short line with the unique count (one person once a day), and on click a small table
  // "people / total / repeated" with every action. The open state survives re-rendering (language switch).
  function statDetails(host, summary, rows, sumRow) {
    const wasOpen = !!$('details[open]', host);
    const details = document.createElement('details');
    details.className = 'owner-stat';
    details.open = wasOpen;
    const head = document.createElement('summary');
    head.textContent = summary;
    const table = document.createElement('table');
    const cells = (tag, values) => {
      const tr = document.createElement('tr');
      values.forEach((value, i) => {
        const cell = document.createElement(i === 0 ? 'th' : tag);
        cell.textContent = value;
        tr.append(cell);
      });
      return tr;
    };
    const list = rows.concat(sumRow && rows.length > 1 ? [{
      label: t('sum'), unique: rows.reduce((n, r) => n + r.unique, 0), all: rows.reduce((n, r) => n + r.all, 0), sum: true,
    }] : []);
    table.append(cells('th', ['', t('people'), t('allCount'), t('repeated')]),
      ...list.map(r => {
        const tr = cells('td', [r.label, r.unique, Math.max(r.all, r.unique), Math.max(r.all - r.unique, 0)]);
        if (r.sum) tr.className = 'sum';
        return tr;
      }));
    details.append(head, table);
    host.replaceChildren(details);
  }

  function renderStats() {
    if (!statsCounts) return;
    $$('[data-stats-file]').forEach(line => {
      const counts = statsCounts[line.dataset.statsFile] || {};
      const parts = line.dataset.statsKinds.split(',').map(kind => ({
        label: kind === 'download' ? t('download') : kind === 'torrent' ? 'Torrent' : 'Magnet',
        value: counts[kind] || 0,
        all: counts['all:' + kind] || 0,
      }));
      const total = parts.reduce((sum, part) => sum + part.value, 0);
      statDetails(line, t('clicks') + ': ' + total, parts.map(part => ({ label: part.label, unique: part.value, all: part.all })), true);
      line.hidden = false;
    });

    // Tweaks: downloads of their files (the server counts them under the tweak, whatever the file version),
    // copied commands and opened links
    const tweakNumbers = line => {
      const own = statsCounts['tweak:' + line.dataset.tweakStats] || {};
      return {
        download: own.download || 0,
        copy: own.copy || 0,
        link: own.link || 0,
        all: { download: own['all:download'] || 0, copy: own['all:copy'] || 0, link: own['all:link'] || 0 },
      };
    };
    const kindLabel = kind => t(kind === 'download' ? 'clicks' : kind === 'copy' ? 'copies' : 'linkClicks');
    const tweakText = (line, numbers) => line.dataset.kinds.split(',').map(kind => kindLabel(kind) + ': ' + numbers[kind]).join(' · ');
    $$('[data-tweak-stats]').forEach(line => {
      const numbers = tweakNumbers(line);
      statDetails(line, tweakText(line, numbers), line.dataset.kinds.split(',')
        .map(kind => ({ label: kindLabel(kind), unique: numbers[kind], all: numbers.all[kind] })), false);
      line.hidden = false;
    });

    // Telegram cards: clicks on any channel link on the site, and on this card's place
    $$('[data-tg-stats]').forEach(line => {
      const site = statsCounts.tg || {};
      const here = statsCounts['tg:' + line.dataset.tgStats] || {};
      statDetails(line, t('tgClicks') + ': ' + (site.click || 0) + ' · ' + t('fromHere') + ' ' + (here.click || 0), [
        { label: t('tgClicks'), unique: site.click || 0, all: site['all:click'] || 0 },
        { label: t('fromHere'), unique: here.click || 0, all: here['all:click'] || 0 },
      ], false);
      line.hidden = false;
    });

    // Links to the site chat: opened from anywhere on the site, and from this place
    $$('[data-chat-stats]').forEach(line => {
      const site = statsCounts.chat || {};
      const here = statsCounts['chat:' + line.dataset.chatStats] || {};
      statDetails(line, t('chatClicks') + ': ' + (site.click || 0) + ' · ' + t('fromHere') + ' ' + (here.click || 0), [
        { label: t('chatClicks'), unique: site.click || 0, all: site['all:click'] || 0 },
        { label: t('fromHere'), unique: here.click || 0, all: here['all:click'] || 0 },
      ], false);
      line.hidden = false;
    });

    // Share menu of this page: opened, and what was chosen in it
    $$('[data-share-stats]').forEach(line => {
      const counts = statsCounts['share:' + pagePathNow()] || {};
      const actions = ['open', 'copy', 'native', 'telegram', 'whatsapp', 'vk', 'x', 'facebook', 'reddit', 'email'];
      const names = { telegram: 'Telegram', whatsapp: 'WhatsApp', x: 'X', facebook: 'Facebook', reddit: 'Reddit', email: 'Email' };
      const shared = actions.slice(1).reduce((n, a) => n + (counts[a] || 0), 0);
      statDetails(line, t('shareMenu') + ': ' + t('shareOpened') + ' ' + (counts.open || 0) + ' · ' + t('shared') + ' ' + shared,
        actions.filter(a => a === 'open' || counts[a] || counts['all:' + a])
          .map(a => ({ label: names[a] || t('share_' + a), unique: counts[a] || 0, all: counts['all:' + a] || 0 })), false);
      line.hidden = false;
    });

    // Settings page: every tweak ranked by its total, for the owner only
    const ranking = $('#owner-stats');
    if (ranking) {
      const rows = $$('.item [data-tweak-stats]').map(line => {
        const numbers = tweakNumbers(line);
        const item = line.closest('.item');
        const link = $('.item-title a', item);
        // Tweaks link to their own page; the featured item at the top has none, so it links to itself
        const href = link ? link.getAttribute('href') : '#' + item.id;
        // Not innerText: for an item hidden by the search it returns both languages at once
        const titleEl = $('.item-title', item);
        const title = ($('.lang-' + currentLang(), titleEl) || titleEl).textContent.trim();
        return { numbers, line, total: numbers.download + numbers.copy + numbers.link, title, href };
      }).sort((a, b) => b.total - a.total);
      $('ol', ranking).replaceChildren(...rows.map(row => {
        const li = document.createElement('li');
        const a = document.createElement('a');
        a.href = row.href;
        a.textContent = row.title;
        const value = document.createElement('span');
        value.textContent = row.total;
        value.title = tweakText(row.line, row.numbers);
        li.append(a, value);
        return li;
      }));
      ranking.hidden = false;
    }
  }
  // node _src/owner-stats.mjs off puts data-owner-stats="off" on <html>: no stat lines and no views bar, for the owner too
  const showOwnerStats = root.dataset.ownerStats !== 'off';
  if (showOwnerStats && $('[data-stats-file], [data-tweak-stats], [data-tg-stats], [data-chat-stats], [data-share-stats]')) {
    languageListeners.push(renderStats);
    // The page asks the counter once, in <head>; see `analytics` in _src/build.mjs.
    (window.siteOwner || fetch(withOwner(COUNTER + '/stats')).then(response => response.json()))
      .then(data => {
        if (data.owner) {
          statsCounts = data.counts;
          renderStats();
        }
      })
      .catch(() => {});
  }

  /* Page views: one per IP per page per day, counted on the server (the owner is not counted).
     /ru copies and the -en / -ru build URLs count as the same page. The owner sees the numbers under the header. */
  if (!$('.not-found')) {
    const pagePath = pagePathNow();
    if (/^\/[a-z0-9/-]{0,100}$/.test(pagePath)) {
      // For the owner's statistics page (it reads them from the nginx log): where the visitor came from, as a
      // category only (the other site's name, never its full address), and the language they read the site in
      const sourceOf = () => {
        const q = new URLSearchParams(location.search);
        if (q.has('yclid') || q.has('gclid') || /cpc|ppc|ad/i.test(q.get('utm_medium') || '')) return 'ad';
        const tag = (q.get('utm_source') || q.get('from') || '').toLowerCase();
        if (/^(tg|telegram)$/.test(tag)) return 'telegram';
        let host = '';
        try { host = document.referrer ? new URL(document.referrer).hostname.replace(/^www\./, '') : ''; } catch (e) {}
        if (!host) return 'none';
        if (host === location.hostname || host.endsWith('somov.org')) return 'site';
        if (/(^|\.)google\./.test(host)) return 'google';
        if (/(^|\.)(yandex|ya)\.[a-z]+$/.test(host)) return 'yandex';
        if (/(^|\.)bing\.com$/.test(host)) return 'bing';
        if (/(^|\.)(t\.me|telegram\.org|telegram\.me)$/.test(host)) return 'telegram';
        if (/(^|\.)(vk\.com|vk\.ru)$/.test(host)) return 'vk';
        return 'ref:' + host.slice(0, 60);
      };
      const url = withOwner(COUNTER + '/count?page=' + encodeURIComponent(pagePath) + '&kind=view'
        + '&src=' + encodeURIComponent(sourceOf()) + '&lang=' + currentLang());
      if (!(navigator.sendBeacon && navigator.sendBeacon(url))) {
        fetch(url, { method: 'POST', mode: 'no-cors', keepalive: true }).catch(() => {});
      }
      (window.siteOwner || fetch(withOwner(COUNTER + '/stats')).then(response => response.json()))
        .then(data => {
          const topbar = $('.topbar');
          if (!data.owner || !topbar || !showOwnerStats) return;
          const views = data.counts['page:' + pagePath] || {};
          const bar = document.createElement('div');
          bar.className = 'page-views';
          bar.innerHTML = '<div class="container"></div>';
          const render = () => {
            const periods = [['today', 'today'], ['week', 'week'], ['month', 'month'], ['total', '']];
            const summary = t('views') + ': ' + periods.map(([label, key]) => t(label) + ' ' + (views[key || 'view'] || 0)).join(' · ')
              + ' (' + t('onlyYou') + ')'
              // Recognized by the device key, not the IP: normal on a phone, on the home PC it means the IP changed
              + (data.via === 'token' ? ' · ' + t('viaKey') : '');
            statDetails(bar.firstChild, summary, periods.map(([label, key]) => ({
              label: t(label), unique: views[key || 'view'] || 0, all: views[key ? 'hits_' + key : 'hits'] || 0,
            })), false);
          };
          render();
          languageListeners.push(render);
          // Wide screens: over the top padding of <main> (see .page-views in site.css), so it moves nothing on the page.
          // Phones: right under the header; inside <main> it would sit below main's top padding, with a gap above it.
          const narrow = matchMedia('(max-width: 720px)');
          const placeBar = () => {
            if (narrow.matches || !$('main')) topbar.after(bar);
            else $('main').prepend(bar);
          };
          placeBar();
          narrow.addEventListener('change', placeBar);
        })
        .catch(() => {});
    }
  }

  /* Header links on a phone: fade the right edge while there is more of the row to scroll to */
  const nav = $('.site-nav');
  if (nav) {
    const fade = () => nav.classList.toggle('is-scrollable', nav.scrollLeft + nav.clientWidth < nav.scrollWidth - 2);
    // Keep the word "Telegram" whenever the row fits with it; switch to the plane icon only if it does not
    const fitTelegram = () => {
      nav.classList.remove('tg-icon-only');
      if (nav.scrollWidth > nav.clientWidth + 1) nav.classList.add('tg-icon-only');
      fade();
    };
    fitTelegram();
    if (document.fonts && document.fonts.ready) document.fonts.ready.then(fitTelegram);
    nav.addEventListener('scroll', fade, { passive: true });
    addEventListener('resize', fitTelegram);
    languageListeners.push(fitTelegram);
  }

  /* Category chips on a phone: one row that scrolls sideways; a soft fade on the right shows there is more */
  const chipRow = $('.chips');
  if (chipRow) {
    const fadeChips = () => chipRow.classList.toggle('is-scrollable', chipRow.scrollLeft + chipRow.clientWidth < chipRow.scrollWidth - 2);
    fadeChips();
    if (document.fonts && document.fonts.ready) document.fonts.ready.then(fadeChips);
    chipRow.addEventListener('scroll', fadeChips, { passive: true });
    addEventListener('resize', fadeChips);
    languageListeners.push(fadeChips);
  }

  /* Header "Builds" menu (a <details>, so it works without scripts too). Closes on a click outside or Esc.
     On phones the nav row scrolls sideways and would clip it, so there it is placed under the button by hand. */
  $$('[data-nav-menu]').forEach(menu => {
    const list = $('.nav-menu-list', menu);
    const place = () => {
      if (!menu.open || !matchMedia('(max-width: 900px)').matches) {
        list.style.cssText = '';
        return;
      }
      const r = $('summary', menu).getBoundingClientRect();
      const width = Math.min(260, innerWidth - 32);
      list.style.cssText = `position: fixed; top: ${r.bottom + 6}px; left: ${Math.max(16, Math.min(r.left, innerWidth - width - 16))}px; min-width: ${width}px;`;
    };
    // Opening it may scroll the nav row or the page a little to show the button: that must not close it
    let openedAt = 0;
    menu.addEventListener('toggle', () => { if (menu.open) openedAt = Date.now(); place(); });
    addEventListener('resize', place);
    addEventListener('scroll', () => {
      if (!menu.open || !matchMedia('(max-width: 900px)').matches) return;
      if (Date.now() - openedAt < 500) place(); else menu.open = false;
    }, { passive: true });
    // Scrolling the nav row sideways keeps the menu under its button
    $('.site-nav') && $('.site-nav').addEventListener('scroll', place, { passive: true });
    document.addEventListener('click', event => { if (menu.open && !menu.contains(event.target)) menu.open = false; });
    document.addEventListener('keydown', event => {
      if (event.key === 'Escape' && menu.open) { menu.open = false; $('summary', menu).focus(); }
    });
  });

  /* Home: build picker */
  const buildsData = $('#builds-data');
  if (buildsData) {
    const builds = JSON.parse(buildsData.textContent);
    const osInputs = $$('input[name="os"]');
    const langInputs = $$('input[name="image-lang"]');
    const selected = inputs => inputs.find(input => input.checked).value;
    const selectImageLang = lang => {
      langInputs.find(input => input.value === lang).checked = true;
    };

    function render() {
      // One build on the home page: no version picker, the build is the only one in the data
      const os = osInputs.length ? selected(osInputs) : Object.keys(builds)[0];
      const imageLang = selected(langInputs);
      const build = builds[os];
      const image = build.images[imageLang];
      $('#build-title').textContent = build.title;
      $('#build-version').textContent = build.version;
      $('#build-number').textContent = build.number;
      $('#build-date-en').textContent = build.date.en;
      $('#build-date-ru').textContent = build.date.ru;
      $('#build-final').hidden = !build.final;
      $('#details-link').href = image.details;
      // The screenshot shows the chosen build in the chosen language (data-fan-sizes: the widths it has, small first)
      $$('[data-fan-shot]').forEach(img => {
        const base = `/images/windows-${os}-${imageLang}/${img.dataset.fanShot}`;
        const widths = (img.dataset.fanSizes || '240,480').split(',');
        img.srcset = widths.map(w => `${base}-${w}.webp ${w}w`).join(', ');
        img.src = `${base}-${widths[widths.length - 1]}.webp`;
      });
      $('#build-title').href = image.details; // the title leads to the build page too
      $('#download-link').href = image.url;
      // "Download English ISO" / "Download Russian ISO": the button names the chosen image language
      $$('[data-dl-label]').forEach(label => { label.hidden = label.dataset.dlLabel !== imageLang; });
      $('#download-size-en').textContent = image.size.en;
      $('#download-size-ru').textContent = image.size.ru;
      $('#torrent-link').href = image.url + '.torrent';
      $('#magnet-link').href = image.magnet;
      $('#magnet-link').dataset.countFile = image.file;
      $('.composer [data-stats-file]').dataset.statsFile = image.file;
      renderStats();
    }

    // A new choice: the changed details settle in, so the eye catches that they changed (not on reduced motion)
    const calm = matchMedia('(prefers-reduced-motion: reduce)');
    function settle() {
      if (calm.matches || !Element.prototype.animate) return;
      $$('.result h2, .result .meta, .build-window img, #download-link > span').forEach(el => el.animate(
        [{ opacity: .25, transform: 'translateY(3px)' }, { opacity: 1, transform: 'none' }],
        { duration: 240, easing: 'cubic-bezier(.2, .8, .2, 1)' }
      ));
    }

    // The image language follows the site language.
    selectImageLang(currentLang());
    render();
    osInputs.concat(langInputs).forEach(input => input.addEventListener('change', () => { render(); settle(); }));

    // The screenshot for the other image language loads while the browser is idle, so a switch shows them at once
    // (12 small files; the size the screen takes, as the browser would pick from srcset)
    const preloadFan = () => {
      if (navigator.connection && navigator.connection.saveData) return; // the visitor asked to save traffic
      // The screenshot of the other image language, at the width the browser chose, so a switch shows it at once
      $$('[data-fan-shot]').forEach(img => {
        const src = img.currentSrc || img.src;
        const other = src.replace(/-(en|ru)\/(\d+)-/, (m, lang, n) => `-${lang === 'en' ? 'ru' : 'en'}/${n}-`);
        if (other !== src) new Image().src = other;
      });
    };
    addEventListener('load', () => (window.requestIdleCallback || setTimeout)(preloadFan), { once: true });
    languageListeners.push(lang => {
      selectImageLang(lang);
      render();
    });
  }

  /* Dropdown in the site style on top of a native <select>. The <select> keeps the value,
     so the page works without scripts; the list supports mouse, touch and keyboard. */
  let dropdownId = 0;
  function enhanceSelect(select) {
    const wrap = select.closest('.select-wrap');
    const label = $('.select-label', select.closest('.select-field'));
    if (label) label.removeAttribute('for'); // the native <select> is hidden now
    const id = 'dd' + (++dropdownId);
    const check = '<svg class="dd-check" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="m5 12 5 5 9-10"/></svg>';
    const content = option => {
      const name = document.createElement('span');
      name.className = 'dd-name';
      name.textContent = option.dataset.name || option.text;
      const sub = document.createElement('span');
      sub.className = 'dd-sub';
      sub.textContent = option.dataset.sub || '';
      return [name, sub];
    };

    const button = document.createElement('button');
    button.type = 'button';
    button.className = 'dd-button';
    button.setAttribute('aria-haspopup', 'listbox');
    button.setAttribute('aria-expanded', 'false');
    if (label) {
      label.id = id + '-label';
      button.setAttribute('aria-labelledby', id + '-label ' + id + '-value');
    }

    const list = document.createElement('ul');
    list.className = 'dd-list';
    list.setAttribute('role', 'listbox');
    list.tabIndex = -1;
    list.hidden = true;
    if (label) list.setAttribute('aria-labelledby', id + '-label');

    const items = Array.from(select.options).map((option, index) => {
      const item = document.createElement('li');
      item.id = id + '-' + index;
      item.setAttribute('role', 'option');
      item.dataset.value = option.value;
      item.append(...content(option));
      item.insertAdjacentHTML('beforeend', check);
      item.addEventListener('click', () => choose(index));
      item.addEventListener('mousemove', () => highlight(index));
      list.append(item);
      return item;
    });

    let active = select.selectedIndex;
    function paint() {
      const value = document.createElement('span');
      value.id = id + '-value';
      value.style.display = 'contents';
      value.append(...content(select.options[select.selectedIndex]));
      button.replaceChildren(value);
      items.forEach((item, i) => item.setAttribute('aria-selected', String(i === select.selectedIndex)));
    }
    function highlight(index) {
      active = (index + items.length) % items.length;
      items.forEach((item, i) => item.classList.toggle('is-active', i === active));
      list.setAttribute('aria-activedescendant', items[active].id);
      items[active].scrollIntoView({ block: 'nearest' });
    }
    function open() {
      list.hidden = false;
      wrap.classList.add('is-open');
      button.setAttribute('aria-expanded', 'true');
      highlight(select.selectedIndex);
      list.focus();
    }
    function close(returnFocus) {
      if (list.hidden) return;
      list.hidden = true;
      wrap.classList.remove('is-open');
      button.setAttribute('aria-expanded', 'false');
      if (returnFocus) button.focus();
    }
    function choose(index) {
      if (index !== select.selectedIndex) {
        select.selectedIndex = index;
        select.dispatchEvent(new Event('change', { bubbles: true }));
      }
      paint();
      close(true);
    }

    button.addEventListener('click', () => (list.hidden ? open() : close(false)));
    button.addEventListener('keydown', event => {
      if (['ArrowDown', 'ArrowUp', 'Enter', ' '].includes(event.key)) {
        event.preventDefault();
        open();
      }
    });
    list.addEventListener('keydown', event => {
      const keys = {
        ArrowDown: () => highlight(active + 1),
        ArrowUp: () => highlight(active - 1),
        Home: () => highlight(0),
        End: () => highlight(items.length - 1),
        Enter: () => choose(active),
        ' ': () => choose(active),
        Escape: () => close(true),
      };
      if (keys[event.key]) {
        event.preventDefault();
        keys[event.key]();
      } else if (event.key === 'Tab') {
        close(false);
      }
    });
    document.addEventListener('click', event => {
      if (!wrap.contains(event.target)) close(false);
    });
    select.addEventListener('change', paint);

    wrap.prepend(button);
    wrap.append(list);
    wrap.classList.add('is-enhanced');
    paint();
  }

  /* Telegram links: report clicks to Analytics and to the counter with the place they came from */
  const reportTelegram = (link, event) => {
    if (event.type === 'auxclick' && event.button !== 1) return;
    if (typeof window.gtag === 'function') {
      window.gtag('event', 'telegram_click', { placement: link.dataset.tgPlacement, transport_type: 'beacon' });
    }
    const url = withOwner(COUNTER + '/count?tg=' + link.dataset.tgPlacement + '&kind=click');
    if (!(navigator.sendBeacon && navigator.sendBeacon(url))) {
      fetch(url, { method: 'POST', mode: 'no-cors', keepalive: true }).catch(() => {});
    }
  };
  /* Links that open the site chat: the counter keeps the clicks per place (footer, build, tweak...) */
  $$('[data-chat-placement]').forEach(link => {
    link.addEventListener('click', () => {
      if (typeof window.gtag === 'function') {
        window.gtag('event', 'chat_open', { placement: link.dataset.chatPlacement, transport_type: 'beacon' });
      }
      const url = withOwner(COUNTER + '/count?chat=' + link.dataset.chatPlacement + '&kind=click');
      if (!(navigator.sendBeacon && navigator.sendBeacon(url))) {
        fetch(url, { method: 'POST', mode: 'no-cors', keepalive: true }).catch(() => {});
      }
    });
  });

  $$('[data-tg-placement]').forEach(link => {
    link.addEventListener('click', event => reportTelegram(link, event));
    link.addEventListener('auxclick', event => reportTelegram(link, event));
  });

  /* After a download starts: one quiet line offers the Telegram channel. The visitor waits for gigabytes and has
     just trusted the site, the best moment to ask. Shown once per page, next to the button that was pressed;
     not shown again once the visitor has followed it. Its clicks count as the "download" place. */
  const tgHome = $('[data-tg-placement]');
  const TG_DONE = 'tgFromDownload';
  const tgDone = () => { try { return localStorage.getItem(TG_DONE) === '1'; } catch { return false; } };
  let tgShown = false;
  const isDownload = link => /\.iso(\.torrent)?$/i.test(link.pathname || '') || /^magnet:/i.test(link.getAttribute('href') || '');
  function offerTelegram(link) {
    if (tgShown || !tgHome || tgDone()) return;
    const ru = currentLang() === 'ru';
    const note = document.createElement('a');
    note.className = 'tg-after';
    note.href = tgHome.href;
    note.target = '_blank';
    note.rel = 'noopener';
    note.dataset.tgPlacement = 'download';
    note.innerHTML = '<span class="tg-after-icon" aria-hidden="true"><svg class="icon" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M22 2 11 13M22 2l-7 20-4-9-9-4 20-7Z"/></svg></span>'
      + '<span class="tg-after-text"><span class="tg-after-title"></span><span class="tg-after-sub"></span></span>';
    $('.tg-after-title', note).textContent = ru ? 'Пока качается — подпишитесь на канал' : 'While it downloads, join the channel';
    $('.tg-after-sub', note).textContent = ru ? 'Новые сборки и ответы на вопросы в Telegram' : 'New builds and answers to questions on Telegram';
    const send = event => {
      reportTelegram(note, event);
      try { localStorage.setItem(TG_DONE, '1'); } catch {}
    };
    note.addEventListener('click', send);
    note.addEventListener('auxclick', send);

    // Where: the phone's download bar, the download column (before the support line), or under a list row
    const bar = link.closest('.dl-bar');
    const actions = link.closest('.dl-actions');
    const row = link.closest('.row');
    if (bar) bar.prepend(note);
    else if (actions) actions.insertBefore(note, $(':scope > .support-nudge', actions));
    else if (row) row.append(note);
    else return;
    tgShown = true;
    if (!matchMedia('(prefers-reduced-motion: reduce)').matches && note.animate) {
      note.animate([{ opacity: 0, transform: 'translateY(-4px)' }, { opacity: 1, transform: 'none' }],
        { duration: 260, easing: 'cubic-bezier(.2, .8, .2, 1)' });
    }
  }
  document.addEventListener('click', event => {
    const link = event.target.closest && event.target.closest('a[href]');
    if (link && isDownload(link)) offerTelegram(link);
  });
  document.addEventListener('auxclick', event => {
    const link = event.button === 1 && event.target.closest && event.target.closest('a[href]');
    if (link && isDownload(link)) offerTelegram(link);
  });

  /* Support page: tapping a QR code downloads it; a download icon confirms it for a moment */
  $$('.qr-wrap').forEach(link => {
    let timer;
    link.addEventListener('click', () => {
      link.classList.add('is-saved');
      clearTimeout(timer);
      timer = setTimeout(() => link.classList.remove('is-saved'), 2000);
    });
  });

  /* Support page: pick a coin, then a network when the coin has several */
  const cryptoCard = $('[data-crypto]');
  if (cryptoCard) {
    const coinSelect = $('[data-coin-select]', cryptoCard);
    function renderCrypto() {
      const coin = coinSelect.value;
      let key = coin;
      $$('[data-networks-for]', cryptoCard).forEach(field => {
        field.hidden = field.dataset.networksFor !== coin;
        if (!field.hidden) key = coin + '-' + $('select', field).value;
      });
      $$('[data-variant]', cryptoCard).forEach(v => { v.hidden = v.dataset.variant !== key; });
    }
    $$('select', cryptoCard).forEach(select => {
      select.addEventListener('change', renderCrypto);
      enhanceSelect(select);
    });
    renderCrypto();
  }

  /* Build page: share the page as it is open now, including the image language in the URL */
  const shareUrl = () => location.origin + location.pathname;
  const shareLinks = {
    telegram: (url, title) => 'https://t.me/share/url?url=' + encodeURIComponent(url) + '&text=' + encodeURIComponent(title),
    whatsapp: (url, title) => 'https://wa.me/?text=' + encodeURIComponent(title + ' ' + url),
    vk: (url, title) => 'https://vk.com/share.php?url=' + encodeURIComponent(url) + '&title=' + encodeURIComponent(title),
    x: (url, title) => 'https://x.com/intent/post?url=' + encodeURIComponent(url) + '&text=' + encodeURIComponent(title),
    facebook: url => 'https://www.facebook.com/sharer/sharer.php?u=' + encodeURIComponent(url),
    reddit: (url, title) => 'https://www.reddit.com/submit?url=' + encodeURIComponent(url) + '&title=' + encodeURIComponent(title),
    email: (url, title) => 'mailto:?subject=' + encodeURIComponent(title) + '&body=' + encodeURIComponent(url),
  };
  $$('.share-more').forEach(box => {
    const toggle = $('[data-share-toggle]', box);
    const menu = $('.share-menu', box);
    const native = $('[data-share-native]', box);
    if (navigator.share) native.hidden = false;
    const items = () => $$('[role="menuitem"]', menu).filter(item => !item.hidden);
    // Owner-only stats: the menu was opened, and what was chosen in it
    const report = action => ping(withOwner(COUNTER + '/count?share=' + action + '&on=' + encodeURIComponent(pagePathNow()) + '&kind=click'));
    function open() {
      report('open');
      const url = shareUrl();
      $$('[data-share-service]', menu).forEach(link => { link.href = shareLinks[link.dataset.shareService](url, document.title); });
      menu.hidden = false;
      toggle.setAttribute('aria-expanded', 'true');
      items()[0].focus();
    }
    function close(returnFocus) {
      if (menu.hidden) return;
      menu.hidden = true;
      toggle.setAttribute('aria-expanded', 'false');
      if (returnFocus) toggle.focus();
    }
    toggle.addEventListener('click', () => (menu.hidden ? open() : close(false)));
    menu.addEventListener('keydown', event => {
      const list = items();
      const index = list.indexOf(document.activeElement);
      if (event.key === 'Escape') { event.preventDefault(); close(true); }
      if (event.key === 'ArrowDown') { event.preventDefault(); list[(index + 1) % list.length].focus(); }
      if (event.key === 'ArrowUp') { event.preventDefault(); list[(index - 1 + list.length) % list.length].focus(); }
      if (event.key === 'Tab') close(false);
    });
    menu.addEventListener('click', event => {
      const item = event.target.closest('[role="menuitem"]');
      if (!item) return;
      report(item.dataset.shareService || (item.matches('[data-share-copy]') ? 'copy' : 'native'));
      if (item.matches('[data-share-copy]')) {
        copyText(shareUrl()).then(() => showToast(t('linkCopied'))).catch(() => showToast(t('copyFailed')));
      } else if (item.matches('[data-share-native]')) {
        navigator.share({ title: document.title, url: shareUrl() }).catch(() => {});
      }
      close(false);
    });
    document.addEventListener('click', event => {
      if (!box.contains(event.target)) close(false);
    });
  });

  /* Build page: image language switch. Both languages are in the page; the URL follows the choice. */
  const imageSwitches = $$('[data-switch-image]');
  if (imageSwitches.length) {
    const syncImageSwitches = () => imageSwitches.forEach(link => {
      link.setAttribute('aria-current', String(link.dataset.switchImage === root.dataset.image));
    });
    syncImageSwitches();
    // On the shared /windows-NN address, name the shown language in the URL right away,
    // so a copied link opens the same image for whoever receives it.
    const shownLink = imageSwitches.find(link => link.dataset.switchImage === root.dataset.image);
    if (shownLink && !/-(en|ru)$/.test(location.pathname)) {
      history.replaceState(null, '', shownLink.getAttribute('href') + location.search + location.hash);
    }
    const showImage = lang => {
      const link = imageSwitches.find(l => l.dataset.switchImage === lang);
      root.dataset.image = lang;
      history.replaceState(null, '', link.getAttribute('href') + location.search + location.hash);
      syncImageSwitches();
    };
    imageSwitches.forEach(link => link.addEventListener('click', event => {
      event.preventDefault();
      showImage(link.dataset.switchImage);
    }));
    // Same as on the home page: switching the site language switches the image language too.
    languageListeners.push(showImage);
  }

  /* A picture on the whole screen: the screenshots of a build page and the photos in the chat (chat.js) share this.
     `step(dir)` shows the next (1) or previous (-1) picture, `canStep(dir)` says if there is one (no canStep: always),
     `leave()` closes the dialog after a swipe up or down. */
  function photoGestures(lightbox, image, { step: stepTo, canStep, leave }) {
    // Gestures on the picture, not the page. Touch: swipe left or right to browse, up or down to close,
    // pinch or double-tap to zoom, drag to move a zoomed picture. Mouse: click or wheel to zoom, drag to move.
    const reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
    const EASE = '220ms cubic-bezier(.2, 0, 0, 1)';
    const MAX_ZOOM = 4;
    const DOUBLE_TAP_ZOOM = 2.5;
    const zoom = { s: 1, x: 0, y: 0 };
    const pointers = new Map();
    let gesture = null;
    let lastTap = null;
    let lastPointerType = 'mouse';
    let suppressClick = false;
    image.draggable = false;

    function setDrag(x, y, fade) {
      image.style.translate = x + 'px ' + y + 'px';
      if (fade === undefined) lightbox.style.removeProperty('--fade');   // how dark the backdrop is: see site.css
      else lightbox.style.setProperty('--fade', fade.toFixed(3));
    }
    function animate(apply, done) {
      const ms = reduceMotion.matches ? 0 : 220;
      image.style.transition = ms ? ['translate', 'transform', 'opacity'].map(p => p + ' ' + EASE).join(', ') : 'none';
      lightbox.style.transition = ms ? 'background-color ' + EASE : 'none';
      apply();
      setTimeout(() => {
        image.style.transition = lightbox.style.transition = '';
        if (done) done();
      }, ms);
    }
    function resetDrag() {
      image.style.transition = lightbox.style.transition = '';
      image.style.translate = image.style.opacity = '';
      lightbox.style.removeProperty('--fade');
    }

    function applyZoom() {
      image.style.transform = zoom.s === 1 ? '' : 'translate(' + zoom.x + 'px, ' + zoom.y + 'px) scale(' + zoom.s + ')';
      lightbox.classList.toggle('is-zoomed', zoom.s > 1);
    }
    function resetZoom() {
      zoom.s = 1;
      zoom.x = zoom.y = 0;
      applyZoom();
    }
    // The image box as laid out, without the zoom.
    function baseRect() {
      const r = image.getBoundingClientRect();
      return { cx: r.left + r.width / 2 - zoom.x, cy: r.top + r.height / 2 - zoom.y, w: r.width / zoom.s, h: r.height / zoom.s };
    }
    // A zoomed picture moves only as far as its edges reach the edges of the screen.
    function clampPan(base) {
      const mx = Math.max(0, (base.w * zoom.s - window.innerWidth) / 2);
      const my = Math.max(0, (base.h * zoom.s - window.innerHeight) / 2);
      zoom.x = Math.min(mx, Math.max(-mx, zoom.x));
      zoom.y = Math.min(my, Math.max(-my, zoom.y));
    }
    // Zoom to `s`, keeping the point under (px, py) in place.
    function zoomAt(s, px, py, base) {
      base = base || baseRect();
      s = Math.min(MAX_ZOOM, Math.max(1, s));
      zoom.x = px - base.cx - (px - base.cx - zoom.x) * s / zoom.s;
      zoom.y = py - base.cy - (py - base.cy - zoom.y) * s / zoom.s;
      zoom.s = s;
      if (s === 1) zoom.x = zoom.y = 0;
      else clampPan(base);
      applyZoom();
    }
    function toggleZoom(px, py) {
      animate(() => (zoom.s > 1 ? resetZoom() : zoomAt(DOUBLE_TAP_ZOOM, px, py)));
    }
    // After a pinch: back to the allowed zoom range and inside the edges.
    function settleZoom(base) {
      animate(() => {
        if (zoom.s <= 1.02) return resetZoom();
        zoom.s = Math.min(MAX_ZOOM, zoom.s);
        clampPan(base);
        applyZoom();
      });
    }
    function swallowClick() {
      suppressClick = true;
      setTimeout(() => { suppressClick = false; }, 0);
    }

    lightbox.addEventListener('close', () => {
      pointers.clear();
      gesture = lastTap = null;
      resetDrag();
      resetZoom();
    });

    function startSingle(event) {
      const start = { id: event.pointerId, x: event.clientX, y: event.clientY, t: event.timeStamp, moved: false };
      gesture = zoom.s > 1
        ? Object.assign(start, { type: 'pan', x0: zoom.x, y0: zoom.y, base: baseRect() })
        : Object.assign(start, { type: 'swipe', dx: 0, dy: 0, axis: null });
    }
    function startPinch() {
      if (gesture && gesture.type === 'swipe') setDrag(0, 0);
      const [a, b] = Array.from(pointers.values());
      gesture = {
        type: 'pinch',
        d0: Math.max(1, Math.hypot(a.x - b.x, a.y - b.y)),
        m0: { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 },
        s0: zoom.s, x0: zoom.x, y0: zoom.y, base: baseRect(),
      };
    }

    lightbox.addEventListener('pointerdown', event => {
      lastPointerType = event.pointerType;
      if (event.target.closest('button, a')) return;
      // The mouse drags only a zoomed picture; browsing is on the buttons and arrow keys.
      if (event.pointerType === 'mouse' && (event.button !== 0 || zoom.s === 1)) return;
      if (event.pointerType === 'mouse') event.preventDefault();
      pointers.set(event.pointerId, { x: event.clientX, y: event.clientY });
      image.style.transition = lightbox.style.transition = 'none';
      if (pointers.size === 2) startPinch();
      else if (pointers.size === 1) startSingle(event);
    });

    lightbox.addEventListener('pointermove', event => {
      const point = pointers.get(event.pointerId);
      if (!point || !gesture) return;
      point.x = event.clientX;
      point.y = event.clientY;
      if (gesture.type === 'pinch') {
        if (pointers.size < 2) return;
        const [a, b] = Array.from(pointers.values());
        const m = { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 };
        const s = Math.min(MAX_ZOOM * 1.25, Math.max(0.6, gesture.s0 * Math.hypot(a.x - b.x, a.y - b.y) / gesture.d0));
        zoom.x = m.x - gesture.base.cx - (gesture.m0.x - gesture.base.cx - gesture.x0) * s / gesture.s0;
        zoom.y = m.y - gesture.base.cy - (gesture.m0.y - gesture.base.cy - gesture.y0) * s / gesture.s0;
        zoom.s = s;
        image.style.transform = 'translate(' + zoom.x + 'px, ' + zoom.y + 'px) scale(' + s + ')';
        return;
      }
      if (event.pointerId !== gesture.id) return;
      const dx = event.clientX - gesture.x;
      const dy = event.clientY - gesture.y;
      if (Math.hypot(dx, dy) > 8) gesture.moved = true;
      if (gesture.type === 'pan') {
        zoom.x = gesture.x0 + dx;
        zoom.y = gesture.y0 + dy;
        clampPan(gesture.base);
        applyZoom();
        return;
      }
      gesture.dx = dx;
      gesture.dy = dy;
      if (!gesture.axis && gesture.moved) gesture.axis = Math.abs(dx) > Math.abs(dy) ? 'x' : 'y';
      if (gesture.axis === 'x') setDrag(dx, 0);
      if (gesture.axis === 'y') setDrag(0, dy, Math.max(0.3, 1 - Math.abs(dy) / 400));
    });

    function tap(event) {
      if (event.pointerType === 'mouse') return;
      const isDouble = lastTap && event.timeStamp - lastTap.t < 300
        && Math.hypot(event.clientX - lastTap.x, event.clientY - lastTap.y) < 30;
      if (isDouble) {
        lastTap = null;
        swallowClick();
        toggleZoom(event.clientX, event.clientY);
      } else {
        lastTap = { t: event.timeStamp, x: event.clientX, y: event.clientY };
      }
    }

    let awaySide = 1;
    function flyAway(done) {
      animate(() => { setDrag(0, awaySide * window.innerHeight, 0); image.style.opacity = '0'; }, done);
    }

    function endSwipe(event, g) {
      const { axis, dx, dy, t } = g;
      const distance = axis === 'x' ? dx : dy;
      const speed = Math.abs(distance) / Math.max(1, event.timeStamp - t);
      const passed = event.type === 'pointerup' && (Math.abs(distance) > 60 || (speed > 0.5 && Math.abs(distance) > 20));
      const step = dx < 0 ? 1 : -1;
      if (!passed || (axis === 'x' && canStep && !canStep(step))) return animate(() => setDrag(0, 0));
      if (axis === 'y') {
        awaySide = dy > 0 ? 1 : -1;
        return leave();
      }
      // The next image comes in from the side the finger moved away from.
      animate(() => { setDrag(-step * window.innerWidth, 0); image.style.opacity = '0'; }, () => {
        image.style.transition = 'none';
        stepTo(step);
        setDrag(step * 60, 0);
        image.offsetWidth; // apply the start position before animating in
        animate(() => { setDrag(0, 0); image.style.opacity = ''; });
      });
    }

    function endPointer(event) {
      if (!pointers.delete(event.pointerId) || !gesture) return;
      const g = gesture;
      if (g.type === 'pinch') {
        swallowClick();
        lastTap = null;
        settleZoom(g.base);
        // One finger still down: it goes on moving the zoomed picture.
        const [rest] = Array.from(pointers.entries());
        gesture = null;
        if (rest && zoom.s > 1.02) {
          gesture = { type: 'pan', id: rest[0], x: rest[1].x, y: rest[1].y, t: event.timeStamp, moved: true, x0: zoom.x, y0: zoom.y, base: g.base };
        }
        return;
      }
      if (event.pointerId !== g.id) return;
      gesture = null;
      if (!g.moved) {
        if (g.type === 'swipe') resetDrag();
        return tap(event);
      }
      swallowClick();
      lastTap = null;
      if (g.type === 'swipe' && g.axis) endSwipe(event, g);
    }
    lightbox.addEventListener('pointerup', endPointer);
    lightbox.addEventListener('pointercancel', endPointer);

    // Mouse: a click zooms in at the cursor and the next click back out; the wheel zooms smoothly.
    // A drag of a zoomed picture is not a click: the capture listener below swallows it.
    image.addEventListener('click', event => {
      if ((event.pointerType || lastPointerType) === 'mouse') toggleZoom(event.clientX, event.clientY);
    });
    lightbox.addEventListener('wheel', event => {
      event.preventDefault();
      image.style.transition = 'none';
      zoomAt(zoom.s * Math.exp(-event.deltaY * 0.002), event.clientX, event.clientY);
    }, { passive: false });

    // A swipe, pinch or drag must not count as a tap on the backdrop.
    lightbox.addEventListener('click', event => {
      if (suppressClick) event.stopImmediatePropagation();
    }, true);
    return { resetZoom, resetDrag, flyAway };
  }

  /* Build page: screenshot lightbox on a native dialog */
  const lightbox = $('#lightbox');
  if (lightbox && lightbox.showModal) {
    let shots = [];
    const image = $('img', lightbox);
    const counter = $('.lb-count', lightbox);
    let current = 0;

    // Full-size screenshots that are downloaded and decoded, by URL.
    const ready = new Set();
    const loading = new Map();
    function preload(url) {
      if (ready.has(url)) return Promise.resolve();
      if (!loading.has(url)) {
        const loader = new Image();
        loader.src = url;
        loading.set(url, loader.decode().then(() => { ready.add(url); }).finally(() => loading.delete(url)));
      }
      return loading.get(url);
    }

    function show(index) {
      gestures.resetZoom();
      current = (index + shots.length) % shots.length;
      const url = shots[current].href;
      const thumb = $('img', shots[current]);
      image.alt = thumb.alt;
      // Fixed proportions, so swapping the thumbnail for the full size does not change the size on screen.
      image.style.setProperty('--ar', thumb.getAttribute('width') / thumb.getAttribute('height'));
      counter.textContent = (current + 1) + ' / ' + shots.length;
      if (ready.has(url)) {
        image.src = url;
      } else {
        // Show the thumbnail the page already has at once, then swap in the full size when it is ready.
        image.src = thumb.currentSrc || thumb.src;
        preload(url).then(() => {
          if (shots[current] && shots[current].href === url) image.src = url;
        }).catch(() => {
          if (shots[current] && shots[current].href === url) image.src = url;
        });
      }
      // Fetch the neighbours too, so browsing on does not wait.
      [current + 1, current - 1].forEach(i => preload(shots[(i + shots.length) % shots.length].href).catch(() => {}));
    }

    // Each image language has its own gallery; browse only the one that was clicked.
    $$('.shot').forEach(shot => shot.addEventListener('click', event => {
      event.preventDefault();
      shots = $$('.shot', shot.closest('.gallery'));
      show(shots.indexOf(shot));
      lightbox.showModal();
    }));
    $('.lb-close', lightbox).addEventListener('click', () => lightbox.close());
    $('.lb-prev', lightbox).addEventListener('click', () => show(current - 1));
    $('.lb-next', lightbox).addEventListener('click', () => show(current + 1));
    lightbox.addEventListener('click', event => {
      if (event.target === lightbox) lightbox.close();
    });
    lightbox.addEventListener('keydown', event => {
      if (event.key === 'ArrowLeft') show(current - 1);
      if (event.key === 'ArrowRight') show(current + 1);
    });

    const gestures = photoGestures(lightbox, image, {
      step: dir => show(current + dir),
      leave: () => gestures.flyAway(() => lightbox.close()),
    });
  }

  /* Build page: on small screens, the download bar is shown whenever the panel's Download button is out of sight:
     before it (the first screen of a phone is the title and the description, the panel comes later) and after it.
     The button, not the whole panel: the panel's top edge peeking at the bottom of the screen is not a button. */
  const panelButtons = $$('.panel .btn-primary');   // one per image language; the hidden one never counts
  const bar = $('.dl-bar');
  if (panelButtons.length && bar && 'IntersectionObserver' in window) {
    // The bar stays in the page and slides in and out (CSS .is-shown) instead of appearing at once
    bar.hidden = false;
    const inView = new Map();
    const observer = new IntersectionObserver(entries => {
      entries.forEach(entry => inView.set(entry.target, entry.intersectionRatio > 0.9));
      bar.classList.toggle('is-shown', ![...inView.values()].some(Boolean));
    }, { threshold: [0, 0.9, 1] });
    panelButtons.forEach(button => observer.observe(button));
  }

  /* Settings: search and category filter */
  const search = $('#settings-search');
  if (search) {
    const items = $$('.item');
    const groups = $$('.group');
    const chips = $$('.chip');
    const count = $('#result-count');
    const empty = $('#empty');
    const toolboxCard = $('.toolbox-card');
    let category = 'all';

    function applyFilter() {
      const words = search.value.toLowerCase().split(/\s+/).filter(Boolean);
      // A Russian word of 5+ letters loses its ending (телеметрия, телеметрию -> телеметри), and every word must
      // start a word in the text: "store" no longer finds "restore"
      const stem = w => (/[а-яё]/.test(w) && w.length > 4 ? w.replace(/(ами|ями|ого|ему|ими|ыми|ой|ей|ий|ый|ая|яя|ое|ее|ов|ев|ам|ям|ах|ях|ом|ем|ы|и|а|я|у|ю|е|о|ь)$/, '') : w);
      const patterns = words.map(w => new RegExp('(^|[^a-zа-яё0-9])' + stem(w).replace(/[.*+?^${}()|[\]\\]/g, '\\$&')));
      let visible = 0;
      items.forEach(item => {
        const inCategory = category === 'all' || item.dataset.category === category;
        const matches = patterns.every(re => re.test(item.dataset.search));
        item.hidden = !(inCategory && matches);
        if (!item.hidden) visible += 1;
      });
      groups.forEach(group => {
        group.hidden = !$$('.item', group).some(item => !item.hidden);
      });
      // The Toolbox card stands between the search and the list: it steps aside for results, unless it is what they look for
      if (toolboxCard) toolboxCard.hidden = words.length ? !words.every(w => 'somov toolbox тулбокс'.includes(w)) : category !== 'all';
      empty.hidden = visible > 0 || Boolean(toolboxCard && !toolboxCard.hidden);
      // "Nothing found" has its own link to the chat: the line under the list would repeat it
      $$('.page .help-line').forEach(line => { line.hidden = visible === 0; });
      count.textContent = t('found') + ': ' + (visible + (words.length && toolboxCard && !toolboxCard.hidden ? 1 : 0));
    }

    search.addEventListener('input', applyFilter);
    chips.forEach(chip => chip.addEventListener('click', () => {
      category = chip.dataset.category;
      chips.forEach(other => other.setAttribute('aria-pressed', String(other === chip)));
      applyFilter();
    }));
    languageListeners.push(applyFilter);
    applyFilter();
  }

  /* Chat with the author: the code is in assets/chat.js (the address is in data-chat on <html>) and loads only when
     needed, as most visitors never open the chat: at once for a returning visitor (an answer may be waiting,
     the unread badge needs it) or when the address ends in #chat, otherwise on the first press of a Chat link. */
  const chatOpeners = $$('[data-chat-open]');
  if (chatOpeners.length && root.dataset.chat) {
    window.siteChat = { $, $$, root, currentLang, languageListeners, showToast, t, photoGestures };
    let chatLoading = null;
    const loadChat = () => chatLoading || (chatLoading = new Promise((resolve, reject) => {
      const script = document.createElement('script');
      script.src = root.dataset.chat;
      script.onload = resolve;
      script.onerror = () => { chatLoading = null; script.parentNode.removeChild(script); reject(); };
      document.head.appendChild(script);
    }));
    let returning = false;
    try { returning = !!localStorage.getItem('chatVisitor'); } catch (e) {}
    if (returning || location.hash === '#chat' || new URLSearchParams(location.search).has('chatreset')) {
      loadChat().catch(() => {});
    } else {
      const firstPress = event => {
        event.preventDefault();
        const opener = event.currentTarget;
        loadChat().then(() => {
          chatOpeners.forEach(o => o.removeEventListener('click', firstPress));
          window.siteChat.open({ preventDefault() {}, currentTarget: opener });
        }).catch(() => showToast(currentLang() === 'ru' ? 'Не удалось открыть чат' : 'Could not open the chat'));
      };
      chatOpeners.forEach(o => o.addEventListener('click', firstPress));
    }
  }

  /* The New Year salute (assets/fireworks.js): on 1 January by the visitor's date, once for each visitor every New Year,
     on the first page they look at (a tab opened in the background waits until it is seen). Unlike the snow,
     also for those who have animations off in the system (the owner's choice). ?salute=1 shows it on any day and is not remembered: to check it.
     The button next to the snowflake (runSnow below), there from 1 to 14 January, shows it again as often as one likes. */
  function saluteButtonDays() {
    const d = new Date();
    return (d.getMonth() === 0 && d.getDate() < 15) || new URLSearchParams(location.search).get('salute') === '1';
  }
  // done(false): it could not be shown
  function loadSalute(done) {
    const script = document.createElement('script');
    script.src = root.dataset.fireworks;
    script.onload = () => done(!!window.somovFireworks);
    script.onerror = () => done(false);
    document.head.append(script);
  }
  if (root.dataset.fireworks) newYearSalute();
  function newYearSalute() {
    if (new URLSearchParams(location.search).get('salute') === '1') { loadSalute(() => {}); return; }
    const today = () => { const d = new Date(); return d.getMonth() === 0 && d.getDate() === 1 ? String(d.getFullYear()) : ''; };
    if (!today()) return;
    const start = () => {
      if (document.visibilityState !== 'visible') return;
      document.removeEventListener('visibilitychange', start);
      const year = today();
      // Remembered before it starts; where nothing can be remembered it is not shown, or it would come on every page
      try {
        if (!year || localStorage.getItem('salute') === year) return;
        localStorage.setItem('salute', year);
      } catch (e) { return; }
      loadSalute(shown => { if (!shown) try { localStorage.removeItem('salute'); } catch (e) {} });
    };
    document.addEventListener('visibilitychange', start);
    start();
  }

  /* Winter snow (assets/snow.js): every year in the season of _src/data/snow.json (1 Dec - 31 Jan), or always / never
     as the owner switched it (node _src/snow.mjs auto|on|off, then GitPush). In the season it falls for everyone,
     unless the visitor turned it off with the snowflake switch in the header (remembered) or has animations off in the system;
     ?snow=0 / ?snow=1: off / on for this visit. Out of the season there is nothing at all. */
  if (root.dataset.snow) snowSeason();
  function snowSeason() {
    const store = (where, key, value) => { try { return value === undefined ? where.getItem(key) : where.setItem(key, value); } catch (e) { return null; } };
    const asked = new URLSearchParams(location.search).get('snow');
    if (asked === '1' || asked === '0') store(sessionStorage, 'snowVisit', asked === '1' ? 'on' : 'off');
    // The season: 'always' (switched on by hand) or 'MM-DD..MM-DD' by the visitor's date, every year (it may cross
    // New Year: 12-01..01-31)
    const range = root.dataset.snowSeason || '';
    const md = (() => { const d = new Date(); return String(d.getMonth() + 1).padStart(2, '0') + '-' + String(d.getDate()).padStart(2, '0'); })();
    const [from, to] = range.split('..');
    const season = range === 'always' || (from && to && (from <= to ? md >= from && md <= to : md >= from || md <= to));
    if (season) { runSnow(); return; }
    // Out of the season nothing at all (no snow, no link, ?snow is not looked at), except the owner's preview:
    // with data-snow-owner (node _src/snow.mjs preview on) the owner (his IP or device key) gets it to watch beforehand
    if (root.dataset.snowOwner && window.siteOwner) window.siteOwner.then(d => { if (d && d.owner) runSnow(); });
  }

  // The salute button, left of the snowflake, from 1 to 14 January: a press starts it, a second one ends it
  function saluteButton() {
    const button = document.createElement('button');
    button.type = 'button';
    button.className = 'salute-switch';
    button.innerHTML = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'
      + '<path d="M5.800 11.300 2 22l10.700-3.790M4 3h.01M22 8h.01M15 2h.01M22 20h.01m0-18-2.240.75a2.900 2.900 0 0 0-1.960 3.120c.1.860-.57 1.630-1.450 1.630h-.38c-.860 0-1.600.6-1.760 1.440L14 10M22 13l-.82-.33c-.860-.34-1.820.2-1.980 1.110-.11.7-.72 1.220-1.430 1.220H17M11 2l.33.82c.34.860-.2 1.820-1.110 1.980C9.520 4.900 9 5.520 9 6.230V7M11 13c1.930 1.930 2.830 4.170 2 5-.83.83-3.070-.07-5-2-1.930-1.930-2.830-4.170-2-5 .83-.83 3.070.07 5 2Z"/></svg>';
    const label = () => {
      button.title = currentLang() === 'ru' ? 'Салют' : 'Fireworks';
      button.setAttribute('aria-label', button.title);
    };
    button.addEventListener('click', () => {
      if (window.somovFireworks) { window.somovFireworks.end(); return; }
      loadSalute(shown => {
        if (!shown) showToast(currentLang() === 'ru' ? 'Браузер не смог показать салют' : 'The browser could not show the fireworks');
      });
    });
    languageListeners.push(label);
    label();
    // Gone at 0:00 on 15 January, on a page left open too
    const now = new Date(), left = new Date(now.getFullYear(), 0, 15) - now;
    if (left > 0) setTimeout(() => button.remove(), left);
    return button;
  }

  function runSnow() {
    const store = (where, key, value) => { try { return value === undefined ? where.getItem(key) : where.setItem(key, value); } catch (e) { return null; } };
    const season = true;
    const visit = store(sessionStorage, 'snowVisit');
    const choice = store(localStorage, 'snow');   // 'on' / 'off' from the switch in the header
    const calm = matchMedia('(prefers-reduced-motion: reduce)').matches;
    const wanted = () => (visit ? visit === 'on' : choice ? choice === 'on' : season && !calm);
    const SNOW_TEXT = { en: ['Turn off the snow', 'Let it snow'], ru: ['Выключить снег', 'Включить снег'] };
    let on = false;

    const load = () => {
      const script = document.createElement('script');
      script.src = root.dataset.snow;
      script.defer = true;
      document.head.append(script);
    };
    // from: the switch, when the visitor turned the snow on: the snow bursts out of it (snow.js reads where it is)
    const start = from => {
      on = true;
      if (from) {
        const r = from.getBoundingClientRect();
        window.somovSnowArrival = { x: r.left + r.width / 2, y: r.top + r.height / 2 };
      }
      if (window.somovSnow) {
        // still melting from the last switch-off: the new snow comes as soon as the old one is gone
        if (window.somovSnow.melting) window.addEventListener('somov-snow-gone', () => { if (on) load(); }, { once: true });
        return;
      }
      load();
    };
    // Switched off: the snow thaws (turns to rain, the piles melt) and is gone in under two seconds
    const stop = () => {
      on = false;
      delete window.somovSnowArrival;
      if (window.somovSnow) window.somovSnow.melt ? window.somovSnow.melt() : window.somovSnow.stop();
    };

    // The switch: a round snowflake button in the header, next to the language switch, where a visitor looks for
    // such things (crossed out while the snow is off). Only while there is snow to switch: the rest of the year the
    // header is as always.
    const langSwitch = $('.topbar-inner .lang-switch');
    if (langSwitch) {
      const toggle = document.createElement('button');
      toggle.type = 'button';
      toggle.className = 'snow-switch';
      toggle.innerHTML = '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" '
        + 'stroke-linejoin="round" aria-hidden="true"><path d="M2 12h20M12 2v20m8-6-4-4 4-4M4 8l4 4-4 4M16 4l-4 4-4-4M8 20l4-4 4 4"/>'
        + '<path class="snow-slash snow-slash-gap" d="m3 3 18 18"/><path class="snow-slash" d="m3 3 18 18"/></svg>';
      const label = () => {
        const text = SNOW_TEXT[currentLang()][on ? 0 : 1];
        toggle.setAttribute('aria-label', text);
        toggle.title = text;
        toggle.setAttribute('aria-pressed', String(on));
      };
      toggle.addEventListener('click', () => {
        if (on) stop(); else start(toggle);
        store(localStorage, 'snow', on ? 'on' : 'off');
        store(sessionStorage, 'snowVisit', on ? 'on' : 'off');
        toggle.classList.remove('is-breath', 'is-snow-on', 'is-snow-off');
        void toggle.offsetWidth;                  // restart the button's animation on a quick second press
        toggle.classList.add(on ? 'is-snow-on' : 'is-snow-off');
        if (navigator.vibrate && matchMedia('(pointer: coarse)').matches) navigator.vibrate(on ? 12 : 8);   // a light tick under the finger
        label();
      });
      langSwitch.before(toggle);
      languageListeners.push(label);
      if (root.dataset.fireworks && saluteButtonDays()) toggle.before(saluteButton());
      // Once a tab, a soft breath of the button shows where the snow is switched off: 2.5 s after the snow has
      // finished coming in (snow.js says so), not over it
      if (!store(sessionStorage, 'snowHint')) {
        const breathe = () => setTimeout(() => {
          if (!on || store(sessionStorage, 'snowHint')) return;
          store(sessionStorage, 'snowHint', '1');
          toggle.classList.add('is-breath');
          toggle.addEventListener('animationend', () => toggle.classList.remove('is-breath'), { once: true });
        }, 2500);
        if (window.somovSnow && window.somovSnow.ready) breathe();
        else window.addEventListener('somov-snow-ready', breathe, { once: true });
      }
      if (wanted()) start();
      label();
    } else if (wanted()) {
      start();
    }
  }
})();
