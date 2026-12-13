window.__RL_OS__ = 'ios';
const esc = (text) => String(text).replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('"', '&quot;');

window.startIOS = async ({ card, empty, ic, img, mark, secHead, TABS }) => {
  await loadLang(systemLang());
  const invoke = window.__TAURI__.core.invoke;
  const request = action => invoke('launcher', { action });
  const screen = document.getElementById('screen');
  const nav = document.querySelector('nav');
  const tabs = { home: TABS.home, catalog: TABS.catalog, library: TABS.library, user: N_('Account') };
  const favorites = new Set(JSON.parse(localStorage.getItem('favorites') || '[]'));
  const recent = JSON.parse(localStorage.getItem('recent') || '[]');
  const filter = { query: '', origin: '', order: 'popular' };
  let local = [];
  let sources = [];
  let packages = [];
  let personal = [];
  let showPersonal = false;
  let catalogBuild = null;
  const reports = new Map();
  let canImport = false;
  let sourceError = false;
  let sourceBusy = false;
  let store = { apps: [], featured: [] };
  let games = new Map();
  let loading = false;
  let account = {};
  let busy = false;
  let timer;
  let accountRevision = 0;
  let tab = 'home';
  let selected = null;
  let scroll = 0;
  let limit = 60;
  const find = id => games.get(id);
  const art = game => game.source && !game.art ? `<span class="ph-cover source-art">${ic('pad')}</span>` :
    `<span class="ph-cover ${game.store ? 'poster' : ''}"><i>${esc(game.name)}</i>${img(game.art)}</span>`;
  function label(game) {
    if (game.source) return 'C · SDL2';
    if (game.nativePlayer) return 'iOS · ARM64';
    if (game.webPlayer) return 'Web · ' + game.platform;
    if (game.installed) return t('Installed');
    return game.store ? game.platform : game.platform + ' · iOS';
  }
  const tile = game => card({ id: game.id, name: game.title }, esc(label(game)), false, art(game));
  const message = () => esc(t('Something went wrong. Try again in a bit.'));
  const button = (key, title, icon, style = 'sec') =>
    `<button class="ph-btn ph-press ${style}" data-action="${key}">${ic(icon)}${esc(title)}</button>`;
  const savedGames = () => (account.saved || []).map(id => find('rl:' + id)).filter(Boolean);

  function section(title, list, horizontal = false) {
    if (!list.length) return '';
    const layout = horizontal ? 'ph-hs' : 'ph-grid';
    return `<section class="ph-sec">${secHead(title)}<div class="${layout}">${list.map(tile).join('')}</div></section>`;
  }

  function results() {
    const matches = filterGames([...games.values()].filter(game => !game.source || game.store), filter);
    const head = t('All Games') + ' · ' + fmtNum(matches.length);
    const more = matches.length > limit ? button('more', t('Show more'), 'chev') : '';
    return section(head, matches.slice(0, limit)) + more || empty('catalog', esc(t('No games match this filter yet.')));
  }

  function select(key, name, options) {
    const items = options.map(([value, title]) =>
      `<option value="${esc(value)}" ${filter[key] === value ? 'selected' : ''}>${esc(title)}</option>`);
    return `<select class="ph-chip" data-filter="${key}" aria-label="${esc(name)}">${items.join('')}</select>`;
  }

  function catalogPage() {
    const search = esc(t('Search'));
    const origins = [...new Set([...games.values()].map(game => game.platform))].sort();
    const platforms = [['', t('All')], ['native', 'iOS · ARM64'], ['web', 'Web'], ['store', 'RecompLauncher'], ['ios', 'iOS · PadMint'], ...origins.map(name => [name, name])];
    const orders = [['popular', t('Popular')], ['updated', t('Recently Updated')], ['az', t('Alphabetical')]];
    return `<div class="ph-padx">
      <input type="search" aria-label="${search}" placeholder="${search}" value="${esc(filter.query)}">
      <div class="filters">${select('origin', t('Console'), platforms)}${select('order', t('Sort'), orders)}</div>
    </div><div id="results">${results()}</div>`;
  }

  function accountPage() {
    const note = account.offline ? t('Offline') : '';
    let status = t('Keep your saved games with your account.');
    let actions = '';
    if (account.username) {
      status = tf('Signed in as {name}', { name: account.username });
      actions = button('account', t('Refresh'), 'refresh') + button('signout', t('Sign out'), 'user');
    } else if (account.status === 'pending') {
      status = t('Waiting for you to sign in…');
      actions = button('reopen', t('Open the browser again'), 'globe', 'pri') + button('cancel', t('Cancel'), 'back');
    } else {
      if (account.status === 'expired') status = t('That code ran out.');
      if (account.status === 'denied') status = t('Not signed in. You said no on the website.');
      actions = button('start', t('Sign in'), 'user', 'pri');
    }
    const info = busy && account.status !== 'pending' ? esc(t('Loading…')) : actions;
    return `<div class="detail ph-padx">${mark(64)}<h2>RecompLauncher</h2>
      <p>${esc(status)}</p><p class="ph-mut">${esc(note)}</p>${info}
      <p role="alert">${account.error ? message() : ''}</p></div>` + section(t('Saved'), savedGames());
  }

  function banner(game) {
    return `<button data-open="${esc(game.id)}">${img(game.hero, 'bg')}<span class="tint"></span>
      <span class="info"><span class="ph-eyebrow">${esc(t('Featured'))} · ${esc(game.platform)}</span>
      <span class="ph-disp ht">${esc(game.title)}</span><span class="hb">${esc(game.blurb)}</span></span></button>`;
  }

  function catalogStatus() {
    if (loading) return t('Loading…');
    return store.offline ? t('Offline') : '';
  }

  function page() {
    const status = catalogStatus();
    const refresh = tab === 'catalog' ? button('refresh', t('Refresh'), 'refresh', 'sec sm') : '';
    const add = tab === 'library' && canImport ? button('import', t('Add') + ' .rlgame', 'file', 'sec sm') : '';
    const files = tab === 'library' && personal.length ? button('files', t('Files'), 'box', 'sec sm') : '';
    const heading = `<div class="ph-padx ph-row"><h1 class="ph-vt ph-disp ph-grow">${esc(t(tabs[tab]))}</h1>${refresh}${files}${add}</div>`;
    if (tab === 'user') return heading + accountPage();
    if (tab === 'catalog') return heading + `<p class="ph-padx ph-mut" id="catalog-status">${esc(status)}</p>` + catalogPage();
    const native = store.apps.filter(game => game.nativePlayer);
    const ready = section(t('Ready to Play'), native, true);
    const web = store.apps.filter(game => game.webPlayer);
    const installed = local.filter(game => game.installed);
    if (tab === 'library') {
      const saved = [...favorites].map(find).filter(game => game && (!game.source || game.store));
      const warning = sourceError ? `<p class="ph-padx" role="alert">${message()}</p>` : '';
      const filesSection = showPersonal ? section(t('Files'), personal, true) : '';
      const sections = warning + filesSection + section(t('Build') + ' · SDL2', sources, true) + ready + section('Web', web, true) + section(t('Favorites'), saved, true) + section(t('Saved'), savedGames())
        + section(t('Installed'), installed);
      return heading + (sections || empty('library', esc(t('No games yet')) + button('browse', t('Catalog'), 'catalog')));
    }
    const brand = `<div class="brand ph-padx">${mark(34)}<img class="ld" src="wordmark.svg" alt="RecompLauncher">
      ${button('profile', account.username || t('Sign in'), 'user', 'sec sm')}</div>`;
    const played = recent.map(find).filter(game => game?.installed || (game?.source && game.store) || game?.webPlayer || game?.nativePlayer);
    const popular = filterGames(store.apps, { query: '', order: 'popular' }).slice(0, 14);
    const updated = filterGames(store.apps, { query: '', order: 'updated' }).slice(0, 14);
    const hero = `<div class="ph-hero">${store.featured.slice(0, 6).map(banner).join('')}</div>`;
    const notice = status ? empty('catalog', esc(status) + (loading ? '' : button('refresh', t('Refresh'), 'refresh'))) : '';
    return brand + ready + hero + notice + section(t('Continue Playing'), played, true)
      + section('Web', web, true) + section(t('Installed'), installed, true) + section(t('Popular Right Now'), popular, true)
      + section(t('Saved'), savedGames(), true) + section(t('Recently Updated'), updated, true)
      + section('iOS · PadMint', local, true);
  }

  function detail(game) {
    const saved = favorites.has(game.id);
    const favorite = saved ? t('Remove from Favorites') : t('Add to Favorites');
    let actions, info;
    if (game.source) {
      info = [game.sourceVersion, 'C → MIR', game.author].filter(Boolean).join(' · ');
      actions = button('play', t('Play'), 'play', 'pri wide');
      if (game.store) actions += button('website', t('On recomplauncher.com'), 'globe', 'sec wide');
      if (game.removable) actions += button('removeSource', t('Remove'), 'trash', 'sec wide');
    } else if (game.store) {
      const systems = { windows: 'Windows', linux: 'Linux', macos: 'macOS', android: 'Android' };
      const targets = game.systems.map(key => systems[key] || key).join(' · ');
      info = [game.author, game.version, game.soon && t('Coming Soon'), targets].filter(Boolean).join(' · ');
      actions = game.webPlayer ? button('play', t('Play') + ' · Web', 'play', 'pri wide') : '';
      if (game.nativePlayer) {
        info = ['iOS', 'ARM64', game.author].filter(Boolean).join(' · ');
        actions = button('play', t('Play'), 'play', 'pri wide');
      }
      if (canImport && !game.nativePlayer) {
        const title = catalogBuild === game.id ? t('Loading…') : t('Build') + ' · iOS';
        actions += button('buildCatalog', title, 'box', actions ? 'sec wide' : 'pri wide');
      }
      actions += button('website', t('On recomplauncher.com'), 'globe', actions ? 'sec wide' : 'pri wide');
    } else {
      info = 'iOS · ' + (game.installed ? t('Installed') : t('Not installed'));
      actions = game.installed ? button('play', t('Play'), 'play', 'pri wide') : button('setup', t('Setup') + ' · PadMint', 'pad', 'pri wide');
      actions += button('project', t('Game page'), 'catalog', 'sec wide');
    }
    return `<div class="ph-padx">${button('back', t('Back'), 'back')}
      <div class="detail">${art(game)}
        <h1 class="ph-disp">${esc(game.title)}</h1>
        <p class="ph-mut">${esc(game.name)} · ${esc(game.platform)}</p>
        <p>${esc(info)}</p>
        <p role="alert">${esc(reports.get(game.id) || '')}</p>
        ${actions}
        <button class="ph-btn sec wide" data-action="favorite" aria-pressed="${saved}">${ic('heart')}${esc(favorite)}</button>
        ${game.blurb ? `<p>${esc(game.blurb)}</p>` : ''}
        ${game.needs && !game.nativePlayer && !game.source ? `<p class="ph-mut">${esc(game.needs)}</p>` : ''}
      </div></div>`;
  }

  function draw(position = 0) {
    nav.hidden = !!selected;
    nav.innerHTML = Object.entries(tabs).map(([key, name]) =>
      `<button data-tab="${key}" class="${tab === key ? 'on' : ''}" aria-current="${tab === key}">${ic(key)}<span>${esc(t(name))}</span></button>`).join('');
    screen.innerHTML = selected ? detail(find(selected)) : page();
    screen.scrollTop = position;
  }

  function updateGames() {
    const catalog = catalogGames(store.apps, packages);
    sources = catalog.filter(game => game.source);
    games = new Map([...catalog, ...local, ...(showPersonal ? personal : [])].map(game => [game.id, game]));
    if (selected && !find(selected)) selected = null;
    if (tab === 'catalog' && !selected && screen.querySelector('input:focus')) {
      document.getElementById('catalog-status').textContent = catalogStatus();
      const fresh = document.createElement('div');
      fresh.innerHTML = catalogPage();
      screen.querySelector('.filters').replaceWith(fresh.querySelector('.filters'));
      document.getElementById('results').replaceWith(fresh.querySelector('#results'));
      return;
    }
    draw(screen.scrollTop);
  }

  async function loadSources(action = 'sources') {
    if (sourceBusy) return;
    sourceBusy = true;
    sourceError = false;
    try {
      const result = await request(action);
      if (result.cancelled) return;
      canImport = !!result.enabled;
      packages = result.games || [];
      personal = sourceGames(packages.filter(item => !item.repo));
      if (action === 'importSource' && result.personal) showPersonal = true;
      if (action.startsWith('removeSource:')) selected = null;
    } catch {
      sourceError = true;
    } finally {
      sourceBusy = false;
      updateGames();
    }
  }

  async function buildCatalog() {
    const id = selected;
    if (catalogBuild || !find(id)?.store || !canImport || sourceBusy) return;
    catalogBuild = id;
    reports.delete(id);
    draw(screen.scrollTop);
    try {
      const result = await request('buildCatalog:' + id.slice(3));
      if (result.reason) reports.set(id, result.reason);
      if (result.installed) {
        await loadSources();
        if (selected === id && find(id)?.source) {
          const play = screen.querySelector('[data-action="play"]');
          if (play) await launch(play, 'play');
        }
      }
    } catch {
      reports.set(id, t('Something went wrong. Try again in a bit.'));
    } finally {
      catalogBuild = null;
      if (selected === id) draw(screen.scrollTop);
    }
  }

  async function loadStore(force = false) {
    if (loading) return;
    loading = true;
    if (force) draw(screen.scrollTop);
    try {
      store = storeCatalog(await request(force ? 'refresh' : 'list'));
    } catch {
      store.offline = true;
    }
    loading = false;
    updateGames();
  }

  async function refresh() {
    try {
      const next = await invoke('catalog');
      next.sort((a, b) => a.title.localeCompare(b.title));
      if (local.length && next.every((game, i) => game.installed === local[i].installed)) return;
      local = next;
      updateGames();
    } catch {
      if (!games.size) screen.innerHTML = empty('library', message() + button('retry', t('Try again'), 'back'));
    }
  }

  async function accountAction(action) {
    if (busy && action !== 'cancel') return;
    const revision = ++accountRevision;
    const previous = account.username;
    clearTimeout(timer);
    busy = true;
    if (tab === 'user' && !selected && action !== 'poll') draw(screen.scrollTop);
    try {
      const result = await request(action);
      if (revision !== accountRevision) return;
      account = result;
    } catch {
      if (revision !== accountRevision) return;
      account.error = true;
    }
    busy = false;
    if (account.status === 'pending' && !document.hidden) {
      timer = setTimeout(() => accountAction('poll'), account.interval * 1000);
    }
    if (!selected && tab !== 'catalog' && (tab === 'user' || account.username || previous)) draw(screen.scrollTop);
  }

  async function launch(control, destination) {
    const id = selected;
    control.disabled = true;
    if (destination === 'play' && find(id)?.nativePlayer) {
      const proceed = await invoke('prepare_native', { id }).catch(() => false);
      if (!proceed) {
        control.disabled = false;
        return;
      }
    }
    let ok;
    if (find(id)?.source) {
      const result = await request('playSource:' + find(id).source).catch(() => null);
      control.disabled = false;
      if (result?.cancelled) return;
      ok = result?.played;
    } else {
      ok = await invoke('open_game', { id, destination }).catch(() => false);
    }
    control.disabled = false;
    if (!ok) {
      if (destination === 'play' && find(id)?.webPlayer) return;
      await refresh();
      const alert = screen.querySelector('[role=alert]');
      if (alert && selected === id) alert.textContent = t('Something went wrong. Try again in a bit.');
    } else if (destination === 'play') remember(id);
  }

  function remember(id) {
    const history = [id, ...recent.filter(key => key !== id)].slice(0, 12);
    recent.splice(0, recent.length, ...history);
    localStorage.setItem('recent', JSON.stringify(recent));
  }

  screen.addEventListener('load', event => event.target.classList.add('ld'), true);
  screen.addEventListener('error', event => {
    if (event.target.tagName === 'IMG') event.target.hidden = true;
  }, true);
  function search() {
    limit = 60;
    document.getElementById('results').innerHTML = results();
  }
  screen.addEventListener('input', event => {
    if (event.target.type !== 'search') return;
    filter.query = event.target.value;
    search();
  });
  screen.addEventListener('change', event => {
    const key = event.target.dataset.filter;
    if (!key) return;
    filter[key] = event.target.value;
    search();
  });
  document.addEventListener('click', event => {
    const control = event.target.closest('button');
    if (!control) return;
    const { action, open, tab: next } = control.dataset;
    if (action === 'files') {
      showPersonal = !showPersonal;
      return updateGames();
    }
    if (action === 'buildCatalog') return buildCatalog();
    if (action === 'import' && !catalogBuild) return loadSources('importSource');
    if (action === 'removeSource' && !catalogBuild && find(selected)?.removable) return loadSources('removeSource:' + find(selected).source);
    if (action === 'retry') return refresh();
    if (action === 'refresh') return loadStore(true);
    if (['start', 'cancel', 'signout', 'reopen', 'account'].includes(action)) return accountAction(action);
    if (['play', 'project', 'setup', 'website'].includes(action)) return launch(control, action);
    if (action === 'more') {
      limit += 60;
      document.getElementById('catalog-status').textContent = catalogStatus();
      const fresh = document.createElement('div');
      fresh.innerHTML = catalogPage();
      screen.querySelector('.filters').replaceWith(fresh.querySelector('.filters'));
      document.getElementById('results').replaceWith(fresh.querySelector('#results'));
      return;
    }
    if (action === 'back') {
      selected = null;
      return draw(scroll);
    }
    if (action === 'favorite') {
      if (favorites.has(selected)) favorites.delete(selected);
      else favorites.add(selected);
      localStorage.setItem('favorites', JSON.stringify([...favorites]));
      return draw(screen.scrollTop);
    }
    if (open) {
      scroll = screen.scrollTop;
      selected = open;
    } else {
      tab = action === 'profile' ? 'user' : next || 'catalog';
    }
    draw();
  });
  document.addEventListener('visibilitychange', () => {
    if (document.hidden) return clearTimeout(timer);
    refresh();
    if (account.status === 'pending') accountAction('poll');
    else if (account.username) accountAction('account');
  });
  window.addEventListener('focus', refresh);
  loadSources();
  loadStore();
  refresh();
  accountAction('account');
};
