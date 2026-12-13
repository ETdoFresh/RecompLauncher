// Keep the account's project IDs distinct from the installed PadMint app IDs.
function storeCatalog(source) {
  const native = new Map(Object.entries(source.nativePlayers || {}));
  const players = new Set(source.players);
  const platforms = new Map(source.origins.map(item => [item.id, item.name]));
  const apps = source.apps.map(app => ({
    id: 'rl:' + app.id,
    repo: app.repo,
    title: app.name,
    name: app.game || app.name,
    platform: platforms.get(app.origin) || app.origin,
    art: storeImage(app.cover, 320),
    hero: storeImage(app.hero, 960),
    author: app.author || '',
    version: app.version || '',
    blurb: app.blurb || '',
    needs: app.needs || '',
    downloads: Number(app.downloads) || 0,
    released: app.released || '',
    soon: app.soon,
    systems: app.systems || [],
    store: true,
    webPlayer: players.has(app.id),
    nativePlayer: native.has(app.id),
  }));
  const index = new Map(apps.map(app => [app.id, app]));
  // A bundled engine can run on first launch offline, or after a catalog removal.
  for (const [id, name] of native) {
    if (index.has('rl:' + id)) continue;
    apps.push({ id: 'rl:' + id, title: name, name, platform: 'iOS', systems: [], art: '',
      store: true, nativePlayer: true, downloads: 0, released: '' });
  }
  const featured = source.banner.map(id => index.get('rl:' + id)).filter(app => app?.hero);
  return { apps, featured, offline: source.offline };
}

function storeImage(url, width) {
  const file = /^https:\/\/(?:www\.)?recomp(?:store|launcher)\.com\/media\/([\w.-]+)$/i.exec(url);
  return file ? 'https://recompstore.com/api/thumb.php?f=' + encodeURIComponent(file[1]) + '&w=' + width : '';
}

function filterGames(games, { query, origin, order }) {
  const terms = query.trim().toLocaleLowerCase().split(/\s+/);
  const matches = games.filter(game => {
    if (origin === 'native' && !game.nativePlayer) return false;
    if (origin === 'web' && !game.webPlayer) return false;
    if (origin === 'ios' && (game.store || game.source)) return false;
    if (origin === 'store' && !game.store) return false;
    if (origin && !['store', 'ios', 'web', 'native'].includes(origin) && game.platform !== origin) return false;
    const fields = [game.title, game.name, game.platform, game.author, ...(game.systems || [])];
    const text = fields.join(' ').toLocaleLowerCase();
    return terms.every(term => text.includes(term));
  });
  if (order === 'az') return matches.sort((a, b) => a.title.localeCompare(b.title));
  if (order === 'updated') return matches.sort((a, b) => (b.released || '').localeCompare(a.released || ''));
  return matches.sort((a, b) => (b.downloads || 0) - (a.downloads || 0));
}

// Keep local packages separate from remote catalog IDs and PadMint URL schemes.
function sourceGames(entries) {
  return entries.map(({ id, title, removable }) => ({
    id: 'source:' + id, source: id, name: title, title, removable,
    platform: 'SDL2', art: '', downloads: 0, released: ''
  }));
}

// Join only native-verified packages to their catalog identity. Offline,
// the signed metadata supplies the tile until the catalog returns.
function catalogGames(apps, packages) {
  const games = new Map(apps.map(game => [game.id, game]));
  for (const item of packages) {
    if (!item.repo) continue;
    const id = 'rl:' + item.id;
    const listing = games.get(id);
    if (listing && (listing.nativePlayer || listing.repo !== item.repo)) continue;
    const base = listing || { id, title: item.title, name: item.title, art: '', systems: [],
      platform: 'SDL2', store: true, repo: item.repo, version: item.version };
    games.set(id, { ...base, source: item.id, sourceVersion: item.version, removable: item.removable });
  }
  return [...games.values()];
}
