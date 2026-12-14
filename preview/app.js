(function () {
  const stage = document.getElementById('tvos-stage');
  const guides = document.getElementById('overscan-guides');
  const guideBtn = document.getElementById('toggle-guides-btn');
  const focusHud = document.getElementById('focus-hud');
  const params = new URLSearchParams(window.location.search);

  function fitViewport() {
    const sx = window.innerWidth / 1920;
    const sy = window.innerHeight / 1080;
    const scale = Math.min(1, sx, sy);
    stage.style.transform = scale < 0.999 ? `scale(${scale})` : 'none';
  }
  window.addEventListener('resize', fitViewport);
  fitViewport();

  let currentScreen = params.get('screen') || 'home';
  let currentLibraryFilter = 'movies';
  let currentLibraryTier = 'all';
  let currentLibrarySort = 'recent';
  let currentSearchKind = 'all';
  let searchQuery = params.has('q') ? params.get('q') : 'Dune';
  let searchKeyboardMode = 'letters';
  let recentSearches = ['Dune', 'Severance', 'Lykkeland', 'Bølgen', 'Interstellar'];
  let activeQuickPanel = null;
  let focusedEl = null;

  const LETTERS_KEYS = ['a','b','c','d','e','f','g','h','i','j','k','l','m','n','o','p','q','r','s','t','u','v','w','x','y','z','æ','ø','å'];
  const NUMBERS_KEYS = ['1','2','3','4','5','6','7','8','9','0','-','.',':',"'"];

  const LIBRARY_SORT_LABELS = {
    recent: '⇅ Nylig lagt til',
    rating: '⇅ Høyest vurdert',
    title: '⇅ Alfabetisk'
  };

  const UPSCALE_DESCRIPTIONS = {
    off: 'Standard tvOS-skalering uten ekstra pass',
    auto: 'ML + EWA Lanczos for ≤ 1080p SDR · 4K/HDR urørt',
    line_art: 'Anime4K 2× for ≤ 1080p SDR · 4K/HDR urørt'
  };
  const ROOM_PROFILE_LABELS = {
    auto: 'HDMI: HDR10+ / HDR10 · Aktiv: Stua (5.1.2)',
    stua: 'Låst til Stua · HDMI: HDR10+ / HDR10 · Aktiv: Stua (5.1.2)',
    kjellerstua: 'Låst til Kjellerstua · HDMI: Dolby Vision · Aktiv: Kjellerstua (7.1.4)'
  };
  const roomParam = (params.get('room') || '').toLowerCase();
  const activeRoom = roomParam === 'stua' || roomParam === 'kjellerstua' ? roomParam : 'auto';
  const stressMode = params.get('stress') === '1';
  const nextOverlayMode = params.get('next') === '1';
  const showNextStill = params.get('still') !== '0';

  const comfortState = {
    roomProfileLock: activeRoom,
    lowResUpscaleMode: 'auto',
    upscalesFullHDVideo: true,
    showNerdHUD: false
  };

  const LIBRARY_ITEMS = {
    movies: [
      { title: 'Dune: Part Two', year: '2024 · ★ 8,5', art: 'art-ochre', tier: 'nvme', rating: 8.5 },
      { title: 'Nosferatu', year: '2024 · ★ 7,7', art: 'art-aubergine', tier: 'nvme', rating: 7.7 },
      { title: 'Blade Runner 2049', year: '2017 · ★ 8,0', art: 'art-teal', tier: 'archive', rating: 8.0 },
      { title: 'Oppenheimer', year: '2023 · ★ 8,3', art: 'art-ochre', tier: 'nvme', rating: 8.3 },
      { title: 'Verdens verste menneske', year: '2021 · ★ 7,8', art: 'art-navy', tier: 'archive', rating: 7.8 },
      { title: 'Interstellar', year: '2014 · ★ 8,7', art: 'art-navy', tier: 'nvme', rating: 8.7 },
      { title: 'Kon-Tiki', year: '2012 · ★ 7,2', art: 'art-ochre', tier: 'archive', rating: 7.2 },
      { title: 'Bølgen', year: '2015 · ★ 6,7', art: 'art-teal', tier: 'nvme', rating: 6.7 }
    ],
    series: [
      { title: 'Lykkeland', year: '2018 · ★ 8,1', art: 'art-ochre', tier: 'nvme', rating: 8.1 },
      { title: 'Severance', year: '2022 · ★ 8,7', art: 'art-navy', tier: 'nvme', rating: 8.7 },
      { title: 'Luksusfellen', year: '2008 · ★ 7,8', art: 'art-teal', tier: 'ssd_archive', rating: 7.8 },
      { title: 'Andor', year: '2022 · ★ 8,4', art: 'art-teal', tier: 'nvme', rating: 8.4 }
    ],
    watchlist: [
      { title: 'Dune: Part Two', year: '2024 · ★ 8,5', art: 'art-ochre', tier: 'nvme', rating: 8.5 },
      { title: 'Lykkeland', year: '2018 · ★ 8,1', art: 'art-ochre', tier: 'nvme', rating: 8.1 }
    ],
    lists: [
      { title: 'Nordisk spenning', subtitle: 'Serier', countText: '4 titler' },
      { title: 'Helgefilm · Sci-Fi', subtitle: 'Filmer', countText: '6 titler' }
    ]
  };

  const SEARCH_ITEMS = [
    ...LIBRARY_ITEMS.movies.map((m) => ({ title: m.title, meta: m.year, kind: 'movie', art: m.art, tier: m.tier, kw: m.title.includes('Dune') ? 'denis villeneuve timothee chalamet' : (m.title.includes('Blade') ? 'denis villeneuve ryan gosling' : (m.title.includes('Oppenheimer') || m.title.includes('Interstellar') ? 'christopher nolan' : '')) })),
    ...LIBRARY_ITEMS.series.map((s) => ({ title: s.title, meta: s.year, kind: 'series', art: s.art, tier: s.tier, kw: s.title === 'Luksusfellen' ? 'hallgeir kvadsheim norsk' : (s.title === 'Lykkeland' ? 'norsk' : '') })),
    { title: 'Dune', meta: '2021 · ★ 8,0', kind: 'movie', art: 'art-navy', tier: 'nvme', kw: 'denis villeneuve timothee chalamet' },
    { title: 'Dune: Prophecy', meta: '2024 · Serie', kind: 'series', art: 'art-aubergine', tier: 'usenet', kw: 'bene gesserit' },
    { title: 'Arrival', meta: '2016 · ★ 7,9', kind: 'movie', art: 'art-navy', tier: 'nvme', kw: 'denis villeneuve' },
    { title: 'Sicario', meta: '2015 · ★ 7,7', kind: 'movie', art: 'art-ochre', tier: 'nvme', kw: 'denis villeneuve' },
    { title: 'The Batman', meta: '2022 · ★ 7,8', kind: 'movie', art: 'art-aubergine', tier: 'archive', kw: '' },
    { title: 'Flåklypa Grand Prix', meta: '1975 · ★ 8,4', kind: 'movie', art: 'art-ochre', tier: 'archive', kw: 'norsk' },
    { title: 'Shōgun', meta: '2024 · ★ 8,6', kind: 'series', art: 'art-aubergine', tier: 'nvme', kw: 'shogun' },
    { title: 'The Bear', meta: '2022 · ★ 8,5', kind: 'series', art: 'art-ochre', tier: 'archive', kw: '' },
    { title: 'Makta', meta: '2023 · ★ 8,3', kind: 'series', art: 'art-ochre', tier: 'nvme', kw: 'norsk' },
    { title: 'Pørni', meta: '2021 · ★ 8,1', kind: 'series', art: 'art-aubergine', tier: 'nvme', kw: 'norsk' },
    { title: 'Succession', meta: '2018 · ★ 8,8', kind: 'series', art: 'art-navy', tier: 'nvme', kw: '' },
    { title: 'Chernobyl', meta: '2019 · ★ 9,3', kind: 'series', art: 'art-aubergine', tier: 'archive', kw: '' },
    { title: 'Skam', meta: '2015 · ★ 8,6', kind: 'series', art: 'art-teal', tier: 'archive', kw: 'norsk' }
  ];

  const QUICK_PANELS = {
    subtitles: {
      title: 'Tekst', wide: false,
      rows: [
        { id: 'off', title: 'Av', sub: '', active: false },
        { id: 'nob', title: 'Norsk', sub: 'Innebygd i utgaven', active: true },
        { id: 'eng', title: 'Engelsk', sub: 'Fra egen tekstfil', active: false },
        { id: 'kveldslys', title: 'Kveldslys', sub: 'Varm 75 % (Standard)', active: true, keepOpen: true }
      ]
    },
    audio: {
      title: 'Lyd', wide: false,
      rows: [
        { id: 'eng', title: 'Engelsk', sub: 'TrueHD Atmos 7.1.4', active: true },
        { id: 'ref', title: 'Ren kino', sub: 'Ubehandlet dynamikk og objektlyd', active: true, keepOpen: true },
        { id: 'dialog', title: 'Dialogløft', sub: '+4 dB senterkanal · bevarer Atmos', active: false, keepOpen: true }
      ]
    },
    source: {
      title: 'Utgave', wide: true,
      rows: [
        { id: 's1', title: 'Anbefalt · 4K HDR10+ TrueHD Atmos', sub: 'Norsk · På NVMe · HEVC · 58,4 GB · Spilles nå · FraMeSToR · DV P7 FEL', active: true },
        { id: 's2', title: '4K Dolby Vision Dolby Atmos', sub: 'Strømmes ved start · HEVC · 21,6 GB · FLUX · DDP Atmos', active: false },
        { id: 's3', title: '1080p Dolby Digital+ 5.1', sub: 'I Arkiv · HEVC · 6,2 GB · CtrlHD · Tapsfri lyd', active: false }
      ]
    },
    chapters: {
      title: 'Kapitler', wide: false,
      rows: [
        { id: 'c1', title: 'Prolog', sub: '', trailing: '00:00', active: false },
        { id: 'c2', title: 'Introduksjon', sub: 'Spilles nå', trailing: '04:00', active: true },
        { id: 'c3', title: 'Hjemreise', sub: '', trailing: '05:20', active: false }
      ]
    }
  };

  function getQuickPanelSpec(panelKey) {
    if (panelKey === 'picture') {
      return {
        title: 'Bilde', wide: false,
        rows: [
          { id: 'off', title: 'Oppskalering: Av', sub: UPSCALE_DESCRIPTIONS.off, active: comfortState.lowResUpscaleMode === 'off', keepOpen: true },
          { id: 'auto', title: 'Oppskalering: Auto', sub: UPSCALE_DESCRIPTIONS.auto, active: comfortState.lowResUpscaleMode === 'auto', keepOpen: true },
          { id: 'line_art', title: 'Oppskalering: Animasjon', sub: UPSCALE_DESCRIPTIONS.line_art, active: comfortState.lowResUpscaleMode === 'line_art', keepOpen: true },
          { id: 'lanczos', title: '1080p SDR → 4K (Lanczos)', sub: comfortState.lowResUpscaleMode === 'line_art' ? 'Overstyres av Animasjon (Anime4K 2×)' : '', toggle: true, on: comfortState.upscalesFullHDVideo, keepOpen: true, dividerAfter: true },
          { id: 'hud', title: 'Teknisk oversikt', sub: '', toggle: true, on: comfortState.showNerdHUD, keepOpen: true }
        ]
      };
    }
    return QUICK_PANELS[panelKey] || null;
  }

  function setTextById(id, value) {
    const el = document.getElementById(id);
    if (el) el.textContent = value;
  }

  function syncSettingsComfortUI() {
    setTextById('settings-room-profile-sub', ROOM_PROFILE_LABELS[comfortState.roomProfileLock] || ROOM_PROFILE_LABELS.auto);
    document.querySelectorAll('[data-room-lock]').forEach((b) => b.classList.toggle('is-selected', b.dataset.roomLock === comfortState.roomProfileLock));
    setTextById('settings-upscale-sub', UPSCALE_DESCRIPTIONS[comfortState.lowResUpscaleMode] || UPSCALE_DESCRIPTIONS.auto);
    document.querySelectorAll('[data-upscale-mode]').forEach((b) => b.classList.toggle('is-selected', b.dataset.upscaleMode === comfortState.lowResUpscaleMode));
    const lanczosRow = document.getElementById('settings-lanczos-row');
    if (lanczosRow) lanczosRow.setAttribute('aria-pressed', comfortState.upscalesFullHDVideo ? 'true' : 'false');
    setTextById('settings-lanczos-sub', comfortState.lowResUpscaleMode === 'line_art' ? 'Overstyres av Animasjon (Anime4K 2×)' : 'Skalerer 1080p SDR til 4K · 4K og HDR urørt');
    const lanczosVal = document.getElementById('settings-lanczos-value');
    if (lanczosVal) {
      lanczosVal.textContent = comfortState.upscalesFullHDVideo ? 'På' : 'Av';
      lanczosVal.classList.toggle('is-on', comfortState.upscalesFullHDVideo);
    }
  }

  function formatStorageMeta(tier, suffix) {
    if (tier === 'ssd_archive') return `<span class="tier-dot split"></span>SSD/Arkiv · ${suffix}`;
    if (tier === 'nvme') return `<span class="tier-dot nvme"></span>SSD · ${suffix}`;
    if (tier === 'archive') return `<span class="tier-dot archive"></span>Arkiv · ${suffix}`;
    return suffix;
  }

  function renderPosterCardHTML(item, suffix) {
    return `<div class="poster-slot grid-poster"><article class="poster-card ${item.art}" data-focusable="true" data-action="open-details" data-label="${item.title}"></article><div class="poster-grid-caption"><div class="poster-caption-title">${item.title}</div><div class="poster-caption-meta card-subtitle">${formatStorageMeta(item.tier, suffix)}</div></div></div>`;
  }

  function renderLibraryGrid() {
    const container = document.getElementById('library-grid-container');
    if (!container) return;
    const baseItems = (LIBRARY_ITEMS[currentLibraryFilter] || []).slice();
    const supportsTierSort = currentLibraryFilter === 'movies' || currentLibraryFilter === 'series';
    let items = baseItems;
    if (supportsTierSort && currentLibraryTier === 'nvme') {
      items = items.filter((item) => item.tier === 'nvme' || item.tier === 'ssd_archive');
    } else if (supportsTierSort && currentLibraryTier === 'archive') {
      items = items.filter((item) => item.tier === 'archive' || item.tier === 'ssd_archive');
    }
    if (supportsTierSort && currentLibrarySort === 'title') {
      items.sort((a, b) => a.title.localeCompare(b.title, 'nb'));
    } else if (supportsTierSort && currentLibrarySort === 'rating') {
      items.sort((a, b) => (b.rating || 0) - (a.rating || 0));
    }
    if (currentLibraryFilter === 'lists') {
      container.className = 'library-lists-wrap';
      container.innerHTML = `<div class="list-group">${items.map((list, idx) => `<button class="quick-row" data-focusable="true" data-action="open-catalog" data-label="${list.title}"><div><div class="quick-row-title">${list.title}</div>${list.subtitle ? `<div class="quick-row-sub">${list.subtitle}</div>` : ''}</div><div style="display:flex;align-items:center;gap:14px;"><span class="section-sub">${list.countText}</span><span class="section-sub">›</span></div></button>${idx < items.length - 1 ? '<div class="settings-divider"></div>' : ''}`).join('')}</div>`;
    } else {
      container.className = 'library-grid';
      container.innerHTML = items.map((item) => renderPosterCardHTML(item, item.year)).join('');
    }
    document.querySelectorAll('[data-lib-filter]').forEach((b) => b.classList.toggle('is-selected', b.dataset.libFilter === currentLibraryFilter));
    const tierSortStrip = document.getElementById('library-tier-sort-strip');
    if (tierSortStrip) tierSortStrip.style.display = supportsTierSort ? '' : 'none';
    if (supportsTierSort) {
      setTextById('lib-count-all', String(baseItems.length));
      setTextById('lib-count-nvme', String(baseItems.filter((i) => i.tier === 'nvme' || i.tier === 'ssd_archive').length));
      setTextById('lib-count-archive', String(baseItems.filter((i) => i.tier === 'archive' || i.tier === 'ssd_archive').length));
    }
    document.querySelectorAll('[data-lib-tier]').forEach((b) => b.classList.toggle('is-selected', b.dataset.libTier === currentLibraryTier));
    document.querySelectorAll('[data-lib-sort]').forEach((b) => {
      b.textContent = LIBRARY_SORT_LABELS[currentLibrarySort] || LIBRARY_SORT_LABELS.recent;
      b.classList.toggle('is-selected', currentLibrarySort !== 'recent');
    });
  }

  function renderSearchKeyboard() {
    const cluster = document.getElementById('search-key-cluster');
    if (!cluster) return;
    const isNum = searchKeyboardMode === 'numbers';
    const keys = isNum ? NUMBERS_KEYS : LETTERS_KEYS;
    const defaultChar = searchQuery.trim().toLowerCase() === 'dune' ? 'e' : keys[0];
    cluster.innerHTML = keys.map((ch) => `<button class="search-key${isNum ? ' is-num' : ''}" data-focusable="true" data-char-key="${ch}"${ch === defaultChar ? ' data-entry-default="true"' : ''} data-label="Tast ${ch}">${ch}</button>`).join('');
    const toggleBtn = document.getElementById('search-toggle-mode-btn');
    if (toggleBtn) {
      const label = isNum ? 'abc' : '123';
      toggleBtn.textContent = label;
      toggleBtn.dataset.label = label;
    }
  }

  function renderSearchUI() {
    const trimmed = searchQuery.trim();
    setTextById('search-readout-text', searchQuery);
    const placeholderEl = document.getElementById('search-readout-placeholder');
    if (placeholderEl) placeholderEl.hidden = searchQuery.length > 0;
    const clearBtn = document.getElementById('search-clear-btn');
    if (clearBtn) clearBtn.classList.toggle('is-dimmed', searchQuery.length === 0);
    document.querySelectorAll('[data-search-kind]').forEach((b) => b.classList.toggle('is-selected', b.dataset.searchKind === currentSearchKind));
    const resultsEl = document.getElementById('search-results-container');
    if (!resultsEl) return;
    if (trimmed.length < 2) {
      setTextById('search-readout-summary', '');
      resultsEl.innerHTML = recentSearches.length
        ? `<div class="section-header"><h2 class="section-title">Tidligere søk</h2><button class="pill-btn" data-focusable="true" data-search-clear-recent="1" data-label="Tøm tidligere søk">Tøm</button></div><div class="search-recent-row">${recentSearches.map((t) => `<button class="pill-btn" data-focusable="true" data-recent-term="${t}" data-label="${t}">${t}</button>`).join('')}</div>`
        : '';
      return;
    }
    const qLower = trimmed.toLocaleLowerCase('nb');
    const matches = SEARCH_ITEMS.filter((i) => (currentSearchKind === 'all' || i.kind === currentSearchKind) && (i.title.toLocaleLowerCase('nb').includes(qLower) || (i.kw && i.kw.includes(qLower))));
    const localCount = matches.filter((i) => i.tier === 'nvme' || i.tier === 'archive' || i.tier === 'ssd_archive').length;
    setTextById('search-readout-summary', matches.length ? (localCount > 0 ? `${matches.length} treff · ${localCount} lokalt` : `${matches.length} treff`) : '');
    if (!matches.length) {
      resultsEl.innerHTML = `<div style="padding-top:32px;display:flex;flex-direction:column;align-items:flex-start;gap:16px;"><div class="section-title">Fant ikke «${trimmed}»</div><button class="pill-btn" data-focusable="true" data-search-empty-reset="1" data-label="Tøm søk">Tøm søk</button></div>`;
      return;
    }
    resultsEl.innerHTML = `<div class="search-grid">${matches.map((item) => renderPosterCardHTML(item, item.meta)).join('')}</div>`;
  }

  function openQuickPanel(panelKey, preferredFocusRowId = null) {
    const spec = getQuickPanelSpec(panelKey);
    const panelEl = document.getElementById('player-quick-panel');
    const cueEl = document.getElementById('player-subtitle-cue');
    if (!spec || !panelEl) return;
    activeQuickPanel = panelKey;
    const panelWidth = spec.wide ? 920 : 740;
    panelEl.style.width = `${panelWidth}px`;
    const triggerBtn = document.querySelector(`#screen-player [data-quick-panel="${panelKey}"]`);
    const triggerX = triggerBtn ? triggerBtn.offsetLeft : 90;
    const clampedX = Math.max(90, Math.min(1920 - 90 - panelWidth, triggerX));
    panelEl.style.left = `${clampedX}px`;
    panelEl.className = `player-quick-panel focus-section is-open${spec.wide ? ' is-wide' : ''}`;
    if (cueEl) cueEl.classList.add('is-relocated');
    panelEl.innerHTML = `
      <div class="quick-panel-header">
        <span class="quick-row-title" style="color: var(--text-secondary);">${spec.title}</span>
      </div>
      ${spec.rows.map((r) => `
        <button class="quick-row${r.active ? ' is-active' : ''}" data-focusable="true" data-quick-row="${r.id}" data-keep-open="${r.keepOpen ? '1' : '0'}"${r.toggle ? ` aria-pressed="${r.on ? 'true' : 'false'}"` : ''}>
          <div>
            <div class="quick-row-title">${r.title}</div>
            ${r.sub ? `<div class="quick-row-sub">${r.sub}</div>` : ''}
          </div>
          <div style="display:flex;align-items:center;gap:12px;">
            ${r.toggle
              ? `<span class="quick-row-value${r.on ? ' is-on' : ''}">${r.on ? 'På' : 'Av'}</span>`
              : `${r.trailing ? `<span class="section-sub">${r.trailing}</span>` : ''}${r.active ? '<span class="quick-row-check">✓</span>' : ''}`}
          </div>
        </button>
        ${r.dividerAfter ? '<div class="quick-panel-divider"></div>' : ''}
      `).join('')}
    `;
    const preferredBtn = preferredFocusRowId
      ? panelEl.querySelector(`[data-quick-row="${preferredFocusRowId}"]`)
      : null;
    const activeBtn = preferredBtn || panelEl.querySelector('.quick-row.is-active') || panelEl.querySelector('.quick-row');
    if (activeBtn) setFocus(activeBtn);
  }

  function closeQuickPanel(returnToPill) {
    const prev = activeQuickPanel;
    activeQuickPanel = null;
    const panelEl = document.getElementById('player-quick-panel');
    const cueEl = document.getElementById('player-subtitle-cue');
    if (cueEl) cueEl.classList.remove('is-relocated');
    if (panelEl) {
      panelEl.classList.remove('is-open');
      panelEl.innerHTML = '';
    }
    if (returnToPill && prev) {
      const pill = document.querySelector(`#screen-player [data-quick-panel="${prev}"]`);
      if (pill) setFocus(pill);
    }
  }

  function setGuidesVisible(visible) {
    guides.classList.toggle('is-visible', visible);
    guideBtn.classList.toggle('active', visible);
  }

  if (params.get('guides') === '1') {
    setGuidesVisible(true);
  }
  guideBtn.addEventListener('click', () => {
    setGuidesVisible(!guides.classList.contains('is-visible'));
  });

  function visibleFocusables() {
    return Array.from(stage.querySelectorAll('[data-focusable="true"]')).filter((el) => {
      const parentScreen = el.closest('.screen');
      if (parentScreen && !parentScreen.classList.contains('is-visible')) return false;
      if (activeQuickPanel && currentScreen === 'player') {
        return !!el.closest('#player-quick-panel');
      }
      if (el.closest('#player-quick-panel') && !activeQuickPanel) return false;
      return true;
    });
  }

  function setFocus(el) {
    if (!el) return;
    if (focusedEl) focusedEl.classList.remove('is-focused');
    focusedEl = el;
    focusedEl.classList.add('is-focused');
    const topBar = document.querySelector('.top-bar');
    const inTopBar = !!focusedEl.closest('.top-bar');
    if (topBar) topBar.classList.toggle('has-focus', inTopBar);
    const readoutBar = document.getElementById('search-readout-bar');
    if (readoutBar) readoutBar.classList.toggle('is-keyboard-focused', !!focusedEl.closest('.search-keyboard-strip'));
    const activeScreenEl = document.getElementById(`screen-${currentScreen}`);
    if (activeScreenEl) {
      if (inTopBar) {
        activeScreenEl.scrollLeft = 0;
      } else {
        const shelfRow = focusedEl.closest('.shelf-row');
        if (shelfRow && shelfRow.offsetLeft + shelfRow.offsetWidth <= activeScreenEl.clientWidth) {
          activeScreenEl.scrollLeft = 0;
        }
      }
    }
    const slot = focusedEl.closest('.poster-slot') || focusedEl;
    slot.scrollIntoView({ block: 'nearest', inline: 'nearest' });
    const label = focusedEl.dataset.label || focusedEl.textContent.trim().slice(0, 38);
    focusHud.textContent = `Safe-Zone 90×60px · Screen: ${currentScreen} · Fokus: ${label}`;
  }

  function switchScreen(nextScreen, focusContentTarget = true, keepTopBarFocus = false) {
    if (!['home', 'catalog', 'library', 'search', 'details', 'settings', 'player'].includes(nextScreen)) {
      nextScreen = 'home';
    }
    if (nextScreen !== 'player') closeQuickPanel(false);
    currentScreen = nextScreen;
    stage.dataset.activeScreen = nextScreen;
    const topBar = document.querySelector('.top-bar');
    if (topBar) topBar.style.display = nextScreen === 'player' ? 'none' : 'flex';
    document.querySelectorAll('.screen').forEach((sc) => {
      sc.classList.toggle('is-visible', sc.id === `screen-${nextScreen}`);
    });
    document.querySelectorAll('.nav-tab, .nav-icon-btn').forEach((tab) => {
      tab.classList.toggle('is-active', tab.dataset.targetScreen === nextScreen);
    });
    if (nextScreen === 'library') renderLibraryGrid();
    if (nextScreen === 'search') {
      renderSearchKeyboard();
      renderSearchUI();
    }
    if (focusContentTarget && !keepTopBarFocus) {
      const firstInScreen = nextScreen === 'player'
        ? document.querySelector('#screen-player [data-quick-panel="subtitles"]')
        : (document.querySelector(`#screen-${nextScreen} [data-entry-default="true"]`)
            || document.querySelector(`#screen-${nextScreen} [data-focusable="true"]`));
      if (firstInScreen) setFocus(firstInScreen);
    } else if (topBar && keepTopBarFocus) {
      topBar.classList.add('has-focus');
    }
  }

  function moveSpatialFocus(direction) {
    if (activeQuickPanel) {
      const rows = Array.from(document.querySelectorAll('#player-quick-panel [data-focusable="true"]'));
      const idx = rows.indexOf(focusedEl);
      if (direction === 'ArrowDown' && idx >= 0 && idx + 1 < rows.length) setFocus(rows[idx + 1]);
      if (direction === 'ArrowUp' && idx > 0) setFocus(rows[idx - 1]);
      return;
    }
    const candidates = visibleFocusables();
    if (!candidates.length) return;
    if (!focusedEl || !candidates.includes(focusedEl)) {
      setFocus(candidates[0]);
      return;
    }
    const inTopBar = !!focusedEl.closest('.top-bar');
    if (inTopBar && (direction === 'ArrowLeft' || direction === 'ArrowRight')) {
      const tabs = Array.from(document.querySelectorAll('.top-bar [data-focusable="true"]'));
      const idx = tabs.indexOf(focusedEl);
      const nextIdx = direction === 'ArrowRight' ? Math.min(tabs.length - 1, idx + 1) : Math.max(0, idx - 1);
      const nextTab = tabs[nextIdx];
      if (nextTab) {
        if (nextTab.dataset.targetScreen) {
          switchScreen(nextTab.dataset.targetScreen, false, true);
        }
        setFocus(nextTab);
      }
      return;
    }
    if (inTopBar && direction === 'ArrowDown') {
      const entryTarget = document.querySelector(`#screen-${currentScreen} [data-entry-default="true"]`)
        || document.querySelector(`#screen-${currentScreen} [data-focusable="true"]`);
      if (entryTarget) setFocus(entryTarget);
      return;
    }
    const inSettingsSidebar = !!focusedEl.closest('.settings-sidebar');
    if (!inTopBar && direction === 'ArrowUp') {
      const screenCandidates = candidates.filter((el) => !el.closest('.top-bar'));
      const curRect = focusedEl.getBoundingClientRect();
      const hasContentAbove = screenCandidates.some((el) => {
        if (el === focusedEl) return false;
        if (inSettingsSidebar && !el.closest('.settings-sidebar')) return false;
        if (!inSettingsSidebar && el.closest('.settings-sidebar')) return false;
        return el.getBoundingClientRect().bottom <= curRect.top + 2;
      });
      if (!hasContentAbove) {
        if (currentScreen === 'player' || currentScreen === 'details') {
          return;
        }
        const activeTab = document.querySelector(`.top-bar [data-target-screen="${currentScreen}"]`) || document.querySelector('.top-bar .is-active');
        if (activeTab) {
          setFocus(activeTab);
          return;
        }
      }
    }

    const curRect = focusedEl.getBoundingClientRect();
    const cx = curRect.left + curRect.width / 2;
    const cy = curRect.top + curRect.height / 2;
    const isVertical = direction === 'ArrowUp' || direction === 'ArrowDown';

    const directional = [];
    for (const el of candidates) {
      if (el === focusedEl || (!inTopBar && el.closest('.top-bar'))) continue;
      const r = el.getBoundingClientRect();
      const ex = r.left + r.width / 2;
      const ey = r.top + r.height / 2;
      const dx = ex - cx;
      const dy = ey - cy;

      if (direction === 'ArrowRight' && dx <= 12) continue;
      if (direction === 'ArrowLeft' && dx >= -12) continue;
      if (direction === 'ArrowDown' && dy <= 18) continue;
      if (direction === 'ArrowUp' && dy >= -18) continue;

      const primary = isVertical ? Math.abs(dy) : Math.abs(dx);
      const ortho = isVertical ? Math.abs(dx) : Math.abs(dy);
      directional.push({ el, rect: r, cy: ey, primary, ortho, inSidebar: !!el.closest('.settings-sidebar') });
    }

    if (!directional.length) return;

    const sameRow = (c) =>
      Math.min(curRect.bottom, c.rect.bottom) > Math.max(curRect.top, c.rect.top);

    let pool = directional;
    if (isVertical) {
      pool = pool.filter((c) => (inSettingsSidebar ? c.inSidebar : !c.inSidebar));
      if (!pool.length) return;
      const minPrimary = Math.min(...pool.map((c) => c.primary));
      pool = pool.filter((c) => c.primary <= minPrimary + 48);
    } else if (currentScreen === 'settings') {
      if (inSettingsSidebar) {
        if (direction === 'ArrowLeft') return;
        pool = pool.filter((c) => !c.inSidebar);
        if (!pool.length) return;
        const rowMatches = pool.filter(sameRow);
        if (rowMatches.length) {
          pool = rowMatches;
        } else {
          const minDy = Math.min(...pool.map((c) => Math.abs(c.cy - cy)));
          pool = pool.filter((c) => Math.abs(c.cy - cy) <= minDy + 8);
        }
      } else if (direction === 'ArrowLeft') {
        const detailRowMatches = pool.filter((c) => !c.inSidebar && sameRow(c));
        if (detailRowMatches.length) {
          pool = detailRowMatches;
        } else {
          pool = pool.filter((c) => c.inSidebar);
          if (!pool.length) return;
          const sidebarRowMatches = pool.filter(sameRow);
          if (sidebarRowMatches.length) {
            pool = sidebarRowMatches;
          } else {
            const minDy = Math.min(...pool.map((c) => Math.abs(c.cy - cy)));
            pool = pool.filter((c) => Math.abs(c.cy - cy) <= minDy + 8);
          }
        }
      } else {
        pool = pool.filter((c) => !c.inSidebar && sameRow(c));
        if (!pool.length) return;
      }
    } else {
      pool = pool.filter(sameRow);
      if (!pool.length) return;
    }

    let best = null;
    let bestScore = Infinity;
    for (const c of pool) {
      const score = c.primary + c.ortho * 2.6;
      if (score < bestScore) {
        bestScore = score;
        best = c.el;
      }
    }
    if (best) setFocus(best);
  }

  function focusFirstSearchKey() {
    const firstKey = document.querySelector('#search-key-cluster .search-key');
    if (firstKey) setFocus(firstKey);
  }

  function activateFocused() {
    if (!focusedEl) return;
    const ds = focusedEl.dataset;
    if (ds.roomLock) { comfortState.roomProfileLock = ds.roomLock; syncSettingsComfortUI(); return setFocus(focusedEl); }
    if (ds.upscaleMode) { comfortState.lowResUpscaleMode = ds.upscaleMode; syncSettingsComfortUI(); return setFocus(focusedEl); }
    if (ds.settingToggle === 'lanczos') { comfortState.upscalesFullHDVideo = !comfortState.upscalesFullHDVideo; syncSettingsComfortUI(); return setFocus(focusedEl); }
    if (ds.libFilter) { currentLibraryFilter = ds.libFilter; renderLibraryGrid(); return setFocus(focusedEl); }
    if (ds.libTier) { currentLibraryTier = ds.libTier; renderLibraryGrid(); return setFocus(focusedEl); }
    if (ds.libSort) {
      const order = ['recent', 'rating', 'title'];
      currentLibrarySort = order[(order.indexOf(currentLibrarySort) + 1) % order.length];
      renderLibraryGrid();
      return setFocus(focusedEl);
    }
    if (ds.charKey) {
      if (searchQuery.length < 80) { searchQuery += ds.charKey; renderSearchUI(); }
      return setFocus(focusedEl);
    }
    if (ds.key) {
      if (ds.key === 'space' && searchQuery.length > 0 && !searchQuery.endsWith(' ') && searchQuery.length < 80) {
        searchQuery += ' '; renderSearchUI();
      } else if (ds.key === 'backspace' && searchQuery.length > 0) {
        searchQuery = searchQuery.slice(0, -1); renderSearchUI();
      } else if (ds.key === 'clear') {
        searchQuery = ''; renderSearchUI();
      } else if (ds.key === 'toggleMode') {
        searchKeyboardMode = searchKeyboardMode === 'letters' ? 'numbers' : 'letters';
        renderSearchKeyboard(); renderSearchUI();
      }
      return setFocus(focusedEl);
    }
    if (ds.recentTerm) { searchQuery = ds.recentTerm; renderSearchUI(); return focusFirstSearchKey(); }
    if (ds.searchClearRecent) { recentSearches = []; renderSearchUI(); return focusFirstSearchKey(); }
    if (ds.searchEmptyReset) { searchQuery = ''; renderSearchUI(); return focusFirstSearchKey(); }
    if (ds.searchKind) { currentSearchKind = ds.searchKind; renderSearchUI(); return setFocus(focusedEl); }
    if (ds.quickPanel) return openQuickPanel(ds.quickPanel);
    if (ds.quickRow) {
      const rowId = ds.quickRow;
      if (activeQuickPanel === 'picture') {
        if (rowId === 'off' || rowId === 'auto' || rowId === 'line_art') comfortState.lowResUpscaleMode = rowId;
        else if (rowId === 'lanczos') comfortState.upscalesFullHDVideo = !comfortState.upscalesFullHDVideo;
        else if (rowId === 'hud') comfortState.showNerdHUD = !comfortState.showNerdHUD;
        syncSettingsComfortUI();
        return openQuickPanel('picture', rowId);
      }
      if (ds.keepOpen !== '1') closeQuickPanel(true);
      return;
    }
    if (ds.targetScreen) return switchScreen(ds.targetScreen, true);
    if (ds.action === 'open-catalog') return switchScreen('catalog', true);
    if (ds.action === 'open-details') return switchScreen('details', true);
    if (ds.action === 'open-player') switchScreen('player', true);
  }

  stage.addEventListener('click', (e) => {
    const target = e.target.closest('[data-focusable="true"]');
    if (target) {
      setFocus(target);
      activateFocused();
    }
  });

  window.addEventListener('keydown', (e) => {
    if (['ArrowUp', 'ArrowDown', 'ArrowLeft', 'ArrowRight'].includes(e.key)) {
      e.preventDefault();
      moveSpatialFocus(e.key);
    } else if (e.key === 'Enter' || e.key === ' ') {
      e.preventDefault();
      activateFocused();
    } else if (e.key === 'Escape' || e.key === 'Backspace') {
      e.preventDefault();
      if (currentScreen === 'player' && activeQuickPanel) {
        closeQuickPanel(true);
      } else if (currentScreen === 'player' || currentScreen === 'details') {
        switchScreen('home', true);
      } else {
        const screenEl = document.getElementById(`screen-${currentScreen}`);
        if (screenEl) screenEl.scrollTop = 0;
        const activeTab = document.querySelector(`.top-bar [data-target-screen="${currentScreen}"]`);
        setFocus(activeTab);
      }
    } else if (e.key === 'g' || e.key === 'G') {
      setGuidesVisible(!guides.classList.contains('is-visible'));
    }
  });

  function applyDel4StressStates() {
    const isStua = comfortState.roomProfileLock === 'stua';
    if (stressMode) {
      setTextById('detail-title', 'Fortellinger om den blåfjellgrønne øygruppen i Nord-Norge og det forsvunne fyrtårnet');
      const detailOriginal = document.getElementById('detail-original-title');
      if (detailOriginal) { detailOriginal.hidden = false; detailOriginal.textContent = 'Tales of the Arctic Archipelago and the Vanished Lighthouse'; }
      setTextById('detail-meta-text', '2024 · Drama, Spenning, Dokumentar · 8 sesonger · ★ 8,6 · Ny episode 14. des');
      setTextById('detail-format-text', isStua ? '4K · HDR10+ · Atmos · 5.1.2' : '4K · Dolby Vision · Atmos · 7.1');
      setTextById('detail-overview', 'Langt nordpå samler fiskere og forskere spor etter gamle sjøkart og uforklarlige lysfenomener over sundet gjennom mørketiden.');
      const detailNextCue = document.getElementById('detail-next-cue');
      if (detailNextCue) { detailNextCue.hidden = false; detailNextCue.textContent = 'Neste episode: S4 · E9 · Gjensynet ved den frosne bryggen i Øygarden · 58 min'; }
      const episodesRow = document.getElementById('detail-episodes-row');
      if (episodesRow) {
        const stressEpisodes = [
          { badge: 'Neste', art: 'art-navy', title: 'E09 · Gjensynet ved den frosne bryggen i Øygarden', runtime: '58 min', overview: 'Etter uværet oppdager mannskapet gamle loggbøker på loftet som knytter fyrvokteren til forliset i Vesterålen.' },
          { badge: '', art: 'art-teal', title: 'E10 · På gjensyn før vinterstormen legger is på sundet', runtime: '62 min', overview: 'Astrid og Jørgen krysser fjorden i mørket for å sikre måledataene før isen stenger leia for resten av året.' },
          { badge: '', art: 'art-aubergine', title: 'E11 · Grålysning over skjærgården og fyrtårnets hemmelighet', runtime: '55 min', overview: 'Nye opptak fra havbunnen avslører hvorfor signalene fra bøyen plutselig stanset midt på natten.' }
        ];
        episodesRow.innerHTML = stressEpisodes.map((ep) => `<div class="episode-slot"><article class="backdrop-card episode-card ${ep.art}" data-focusable="true" data-action="open-player" data-label="${ep.title}"><div class="card-shade"></div>${ep.badge ? `<div class="card-top-badges"><span class="badge">${ep.badge}</span></div>` : ''}</article><div class="episode-header-row"><div class="episode-title">${ep.title}</div><div class="episode-runtime">${ep.runtime}</div></div><div class="episode-overview">${ep.overview}</div></div>`).join('');
      }
      setTextById('player-series-line', 'Fortellinger om den blåfjellgrønne øygruppen · S4 E9 · Kapittel 3: Tilbakekomsten til fyrtårnet på ytterste skjær');
      setTextById('player-episode-title', '⏸ Gjensynet ved den frosne bryggen på ytterste øy i Vesterålen om høsten');
      setTextById('player-ends-at', isStua ? '4K HDR10+ · 5.1.2 Atmos · Slutter kl. 23:18' : '4K Dolby Vision P7 FEL · 7.1.4 Atmos · Slutter kl. 23:18');
      const playerCue = document.getElementById('player-subtitle-cue');
      if (playerCue) playerCue.innerHTML = '– Vi blir på øya til første ferge går over fjorden i grålysningen,<br>for ingen slipper over skjæret før uværet har lagt seg.';
    }
    const nextCard = document.getElementById('player-next-episode-card');
    const playerCue = document.getElementById('player-subtitle-cue');
    if (nextCard) {
      if (nextOverlayMode) {
        nextCard.classList.add('is-open');
        nextCard.setAttribute('aria-hidden', 'false');
        nextCard.innerHTML = `<div class="next-episode-card-body">${showNextStill ? '<div class="next-episode-still art-navy"></div>' : ''}<div class="next-episode-text"><div class="next-episode-kicker">Neste episode · S4 E10</div><div class="next-episode-title">På gjensyn i Øygarden før vinterstormen legger is på sundet</div></div></div><div class="next-episode-actions"><button class="pill-btn primary-action next-episode-play-btn" data-focusable="true" data-label="Spill nå"><span class="play-glyph">▶</span> Spill nå · 8 s</button><button class="pill-btn" data-focusable="true" data-label="Skjul">Skjul</button></div>`;
        if (playerCue && !activeQuickPanel) playerCue.classList.add('is-above-next');
      } else {
        nextCard.classList.remove('is-open');
        nextCard.setAttribute('aria-hidden', 'true');
        nextCard.innerHTML = '';
        if (playerCue) playerCue.classList.remove('is-above-next');
      }
    }
  }

  document.body.classList.add('is-bootstrapping');
  applyDel4StressStates();
  syncSettingsComfortUI();
  const initialPanel = params.get('panel');
  const shouldOpenInitialPanel = currentScreen === 'player' && !!initialPanel && !!getQuickPanelSpec(initialPanel);
  switchScreen(currentScreen, !shouldOpenInitialPanel);
  if (shouldOpenInitialPanel) {
    openQuickPanel(initialPanel);
  }
  const initialFocusRaw = params.get('focus');
  if (initialFocusRaw) {
    const dirMap = {
      right: 'ArrowRight',
      left: 'ArrowLeft',
      down: 'ArrowDown',
      up: 'ArrowUp'
    };
    for (const step of initialFocusRaw.split(',')) {
      const arrow = dirMap[step.trim().toLowerCase()];
      if (arrow) moveSpatialFocus(arrow);
    }
  }
  void document.body.offsetWidth;
  document.body.classList.remove('is-bootstrapping');
})();
