/* Shared header navigation, phone tab bar, and language state (pmmc-lang) for tool pages. */
(function () {
  'use strict';
  const KEY = 'pmmc-lang';
  const I = {
    home: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round"><path d="M3 11 12 4l9 7v9a1 1 0 0 1-1 1h-5v-6H9v6H4a1 1 0 0 1-1-1z"/></svg>',
    cal: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><rect x="3" y="5" width="18" height="16" rx="2"/><path d="M3 10h18M8 3v4M16 3v4"/></svg>',
    shield: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round"><path d="M12 3 4 6v6c0 4.6 3.4 8.2 8 9 4.6-.8 8-4.4 8-9V6z"/><path d="m8.5 12 2.5 2.5 4.5-5" stroke-linecap="round"/></svg>',
    people: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><circle cx="9" cy="8" r="3.5"/><path d="M2.5 20c.8-3.6 3.4-5.5 6.5-5.5s5.7 1.9 6.5 5.5"/><circle cx="17.5" cy="9" r="2.6"/><path d="M17 14.6c2.4.2 4 1.8 4.6 4.4"/></svg>'
  };
  const LABELS = {
    fr: {
      home: 'Accueil',
      events: 'Événements',
      results: 'Résultats',
      captain: 'Espace joueur',
      captainTab: 'Joueur',
      community: 'Communauté',
      rules: 'Règles',
      contact: 'Contact'
    },
    en: {
      home: 'Home',
      events: 'Events',
      results: 'Results',
      captain: 'Player space',
      captainTab: 'Player',
      community: 'Community',
      rules: 'Rules',
      contact: 'Contact'
    },
    ar: {
      home: 'الرئيسية',
      events: 'الفعاليات',
      results: 'النتائج',
      captain: 'فضاء اللاعب',
      captainTab: 'اللاعب',
      community: 'المجتمع',
      rules: 'القواعد',
      contact: 'تواصل'
    }
  };
  const LANGS = ['en', 'fr', 'ar'];

  function getLang() {
    try { const v = localStorage.getItem(KEY); return LANGS.includes(v) ? v : 'en'; } catch (e) { return 'en'; }
  }
  function saveLang(v) {
    const l = LANGS.includes(v) ? v : 'en';
    try { localStorage.setItem(KEY, l); } catch (e) {}
    return l;
  }

  function renderNav(lang) {
    const t = LABELS[lang] || LABELS.en;
    const page = (document.body && document.body.dataset.page) || '';
    document.documentElement.lang = lang;
    // right to left only on pages translated to Arabic (data-rtl="1"); staff tools stay in French
    document.documentElement.dir = lang === 'ar' && document.body && document.body.dataset.rtl === '1' ? 'rtl' : 'ltr';

    const topNav = document.getElementById('hubTopNav');
    if (topNav) {
      const links = [
        ['index.html#home', t.home, ''],
        ['index.html#events', t.events, ''],
        ['results.html', t.results, page === 'results' || page === 'studio' ? 'on' : ''],
        ['captain.html', t.captain, page === 'captain' ? 'on' : ''],
        ['index.html#community', t.community, ''],
        ['index.html#rules', t.rules, ''],
        ['index.html#contact', t.contact, '']
      ];
      topNav.innerHTML = links.map(([href, text, cls]) => `<a href="${href}" class="${cls}">${text}</a>`).join('');
    }

    const tabbar = document.getElementById('hubTabbar');
    if (tabbar) {
      tabbar.innerHTML =
        `<a href="index.html#home">${I.home}<span>${t.home}</span></a>` +
        `<a href="index.html#events">${I.cal}<span>${t.events}</span></a>` +
        `<a href="results.html" class="${page === 'results' || page === 'studio' ? 'on' : ''}">${I.shield}<span>${t.results}</span></a>` +
        `<a href="captain.html" class="${page === 'captain' ? 'on' : ''}">${I.people}<span>${t.captainTab}</span></a>`;
    }

    const langBtn = document.getElementById('hubLangBtn');
    if (langBtn && langBtn.value !== lang) langBtn.value = lang;
  }

  function setLang(v, silent) {
    const lang = saveLang(v);
    renderNav(lang);
    if (!silent) {
      window.dispatchEvent(new CustomEvent('pmmc-lang-change', { detail: { lang } }));
    }
    return lang;
  }

  window.PMMC_LANG = { get: getLang, set: setLang };

  function init() {
    if (document.body && !document.body.classList.contains('live')) {
      document.body.classList.add('has-hub');
    }
    // the language button becomes a 3-language select: EN, FR, AR
    const old = document.getElementById('hubLangBtn');
    if (old && old.tagName !== 'SELECT') {
      const sel = document.createElement('select');
      sel.id = 'hubLangBtn'; sel.className = old.className + ' lang-sel'; sel.setAttribute('aria-label', 'Language');
      sel.innerHTML = '<option value="en">EN</option><option value="fr">FR</option><option value="ar">ع</option>';
      old.replaceWith(sel);
    }
    renderNav(getLang());
    const langBtn = document.getElementById('hubLangBtn');
    if (langBtn) langBtn.addEventListener('change', e => setLang(e.target.value));
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();
