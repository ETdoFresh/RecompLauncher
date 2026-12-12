window.__RL_OS__ = 'ios';
const esc = (text) => String(text).replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('"', '&quot;');

window.startIOS = async ({ card, empty, ic, img, mark, secHead, TABS }) => {
  await loadLang(systemLang());
  const invoke = window.__TAURI__.core.invoke;
  const screen = document.getElementById('screen');
  const nav = document.querySelector('nav');
  const tabs = ['home', 'catalog', 'library'];
  const favorites = new Set(JSON.parse(localStorage.getItem('favorites') || '[]'));
  const recent = JSON.parse(localStorage.getItem('recent') || '[]');
  let games = [];
  let tab = 'home';
  let selected = null;
  let query = '';
  let scroll = 0;
  const find = (id) => games.find((game) => game.id === id);
  const art = (game) => `<span class="ph-cover"><i>${esc(game.name)}</i>${img(game.art)}</span>`;
  const label = (game) => game.installed ? t('Installed') : game.platform;
  const tile = (game) => card({ id: game.id, name: game.title }, esc(label(game)), false, art(game));
  const message = () => esc(t('Something went wrong. Try again in a bit.'));
  const button = (key, title, icon, style = 'sec') =>
    `<button class="ph-btn ph-press ${style}" data-action="${key}">${ic(icon)}${esc(title)}</button>`;

  function section(title, list, horizontal = false) {
    if (!list.length) return '';
    const layout = horizontal ? 'ph-hs' : 'ph-grid';
    return `<section class="ph-sec">${secHead(title)}<div class="${layout}">${list.map(tile).join('')}</div></section>`;
  }

  function results() {
    const term = query.trim().toLocaleLowerCase();
    const matches = games.filter((game) =>
      [game.title, game.name, game.platform].some((value) => value.toLocaleLowerCase().includes(term)));
    return section(t('All Games'), matches) || empty('catalog', esc(t('No games match this filter yet.')));
  }

  function page() {
    const heading = `<div class="ph-padx"><h1 class="ph-vt ph-disp">${esc(t(TABS[tab]))}</h1></div>`;
    if (tab === 'catalog') {
      const search = esc(t('Search'));
      return heading + `<div class="ph-padx"><input type="search" aria-label="${search}" placeholder="${search}" value="${esc(query)}"></div><div id="results">${results()}</div>`;
    }
    const installed = games.filter((game) => game.installed);
    const saved = games.filter((game) => favorites.has(game.id));
    if (tab === 'library') {
      const sections = section(t('Favorites'), saved, true) + section(t('Installed'), installed);
      return heading + (sections || empty('library', esc(t('No games yet')) + button('browse', t('Catalog'), 'catalog')));
    }
    const brand = `<div class="brand ph-padx">${mark(34)}<img class="ld" src="wordmark.svg" alt="RecompLauncher"></div>`;
    const played = recent.map(find).filter((game) => game?.installed);
    const platforms = [...new Set(games.map((game) => game.platform))];
    return brand + section(t('Continue Playing'), played, true) + section(t('Installed'), installed, true)
      + platforms.map((platform) => section(platform, games.filter((game) => game.platform === platform), true)).join('');
  }

  function detail(game) {
    const saved = favorites.has(game.id);
    const favorite = saved ? t('Remove from Favorites') : t('Add to Favorites');
    const status = game.installed ? t('Installed') : t('Not installed');
    const play = game.installed ? button('play', t('Play'), 'play', 'pri wide') : button('setup', t('Setup') + ' · PadMint', 'pad', 'pri wide');
    return `<div class="ph-padx">${button('back', t('Back'), 'back')}
      <div class="detail">${art(game)}
        <h1 class="ph-disp">${esc(game.title)}</h1>
        <p class="ph-mut">${esc(game.name)} · ${esc(game.platform)} · ${esc(status)}</p>
        ${play}
        ${button('project', t('Game page'), 'catalog', 'sec wide')}
        <button class="ph-btn sec wide" data-action="favorite" aria-pressed="${saved}">${ic('heart')}${esc(favorite)}</button>
        <p role="alert"></p>
      </div></div>`;
  }

  function draw(position = 0) {
    nav.hidden = !!selected;
    nav.innerHTML = tabs.map((key) =>
      `<button data-tab="${key}" class="${tab === key ? 'on' : ''}" aria-current="${tab === key}">${ic(key)}<span>${esc(t(TABS[key]))}</span></button>`).join('');
    screen.innerHTML = selected ? detail(find(selected)) : page();
    screen.scrollTop = position;
  }

  async function refresh() {
    try {
      const next = await invoke('catalog');
      next.sort((a, b) => a.title.localeCompare(b.title));
      if (games.length && !screen.querySelector('[data-action=retry]') && next.every((game, i) => game.installed === games[i].installed)) return;
      games = next;
      draw(screen.scrollTop);
    } catch {
      screen.innerHTML = empty('library', message() + button('retry', t('Try again'), 'back'));
    }
  }

  async function launch(control, destination) {
    const id = selected;
    control.disabled = true;
    const ok = await invoke('open_game', { id, destination }).catch(() => false);
    control.disabled = false;
    if (!ok) {
      await refresh();
      const alert = screen.querySelector('[role=alert]');
      if (alert && selected === id) alert.textContent = t('Something went wrong. Try again in a bit.');
    } else if (destination === 'play') {
      const history = [id, ...recent.filter((key) => key !== id)].slice(0, 12);
      recent.splice(0, recent.length, ...history);
      localStorage.setItem('recent', JSON.stringify(recent));
    }
  }

  screen.addEventListener('load', (event) => event.target.classList.add('ld'), true);
  screen.addEventListener('input', (event) => {
    query = event.target.value;
    document.getElementById('results').innerHTML = results();
  });
  document.addEventListener('click', (event) => {
    const control = event.target.closest('button');
    if (!control) return;
    const { action, open, tab: next } = control.dataset;
    if (action === 'retry') return refresh();
    if (['play', 'project', 'setup'].includes(action)) return launch(control, action);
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
      tab = next || 'catalog';
    }
    draw();
  });
  document.addEventListener('visibilitychange', () => {
    if (!document.hidden) refresh();
  });
  window.addEventListener('focus', refresh);
  await refresh();
};
