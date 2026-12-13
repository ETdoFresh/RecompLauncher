const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const view = vm.createContext({});
vm.runInContext(fs.readFileSync(path.join(__dirname, '../ios/web/store.js'), 'utf8'), view);

test('an embedded game stays available without a cached catalog', () => {
  const catalog = view.storeCatalog({
    apps: [], origins: [], banner: [], offline: true, nativePlayers: { example: 'Example' }
  });
  const games = view.filterGames(catalog.apps, { query: 'example', origin: 'native' });
  assert.equal(games.length, 1);
  assert.equal(games[0].id, 'rl:example');
  assert.equal(games[0].nativePlayer, true);
  assert.equal(catalog.offline, true);
});

test('only the signed build selects native games, with one entry per catalog project', () => {
  const source = {
    apps: [
      { id: 'one', name: 'First', origin: 'pc' },
      { id: 'two', name: 'Second', origin: 'pc', nativePlayer: true }
    ],
    origins: [], banner: [], players: ['two'], nativePlayers: { one: 'Engine' }
  };
  const { apps } = view.storeCatalog(source);
  assert.equal(apps.length, 2);
  assert.equal(apps[0].title, 'First');
  assert.equal(apps[1].nativePlayer, false);
  assert.equal(view.filterGames(apps, { query: '', origin: 'web' })[0].id, 'rl:two');
  assert.equal(view.filterGames(apps, { query: '', origin: 'native' })[0].id, 'rl:one');
});

test('local source games stay distinct from matching catalog and PadMint IDs', () => {
  const [game] = view.sourceGames([{ id: 'demo', title: 'Local Demo', removable: true }]);
  const remote = view.storeCatalog({ apps: [{ id: 'demo', name: 'Remote Demo' }], origins: [], banner: [] });
  assert.equal(game.id, 'source:demo');
  assert.equal(game.removable, true);
  assert.notEqual(game.id, remote.apps[0].id);
  assert.equal(view.filterGames([game], { query: 'local', origin: 'SDL2' }).length, 1);
  for (const origin of ['ios', 'store', 'native', 'web']) {
    assert.equal(view.filterGames([game], { query: '', origin }).length, 0);
  }
});

test('a verified source package uses the catalog tile and stable saved ID', () => {
  const { apps } = view.storeCatalog({
    apps: [{ id: 'demo', repo: 'org/demo', name: 'Catalog Name', source: 'spoof' }],
    origins: [], banner: []
  });
  assert.equal(apps[0].source, undefined);
  const games = view.catalogGames(apps, [{ id: 'demo', title: 'Build', repo: 'org/demo', version: '1.2' }]);
  assert.equal(games.length, 1);
  assert.equal(games[0].id, 'rl:demo');
  assert.equal(games[0].title, 'Catalog Name');
  assert.equal(games[0].source, 'demo');
  assert.equal(games[0].sourceVersion, '1.2');
});

test('a matching slug from a different repository cannot attach to a listing', () => {
  const games = view.catalogGames([{ id: 'rl:demo', repo: 'org/demo' }], [{ id: 'demo', repo: 'someone/demo' }]);
  assert.equal(games.length, 1);
  assert.equal(games[0].source, undefined);
});

test('offline source entries use signed metadata and omit private examples', () => {
  const games = view.catalogGames([], [{ id: 'one', title: 'Local' }, { id: 'two', title: 'Two', repo: 'org/two' }]);
  assert.equal(games.length, 1);
  assert.equal(games[0].id, 'rl:two');
  assert.equal(games[0].title, 'Two');
});
