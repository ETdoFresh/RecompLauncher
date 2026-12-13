"""Stage the upstream phone assets and declare the bundled PadMint URL schemes."""
import json
import os
from urllib.parse import urlsplit
import plistlib
import re
import shutil
import subprocess
from pathlib import Path

ui = Path('../ui')
dist = Path('dist')
dist.mkdir(exist_ok=True)
for name in ['phone.js', 'phone.css', 'app.css', 'i18n.js']:
    shutil.copy(ui / name, dist)
for name in ['fonts', 'i18n']:
    shutil.copytree(ui / name, dist / name, dirs_exist_ok=True)
for path in Path('web').iterdir():
    shutil.copy(path, dist)
shutil.copy(ui / 'img/wordmark.svg', dist)

games = json.loads(Path('library.json').read_text())['games']
schemes = sorted({game['link'] for game in games})
if len(schemes) > 50 or not all(re.fullmatch(r'padmint-[a-z0-9-]+', s) for s in schemes):
    raise ValueError('Invalid PadMint schemes or iOS query limit exceeded')
if len({g['id'] for g in games}) != len(games):
    raise ValueError('Duplicate game ID')
for game in games:
    if not re.fullmatch(r'https://github.com/[\w.-]+/[\w.-]+/?', game['repo']):
        raise ValueError(game['repo'])

build = Path('build')
icons = build / 'Assets.xcassets/AppIcon.appiconset'
icons.mkdir(parents=True, exist_ok=True)
players = {}
if registry := os.getenv('RL_WEB_PLAYERS'):
    players = json.loads(Path(registry).read_text())
    for project, address in players.items():
        url = urlsplit(address)
        if not re.fullmatch(r'[a-zA-Z0-9_.-]+', project):
            raise ValueError('Invalid project identifier')
        if url.scheme != 'https' or not url.hostname or url.username or url.password or not url.path.endswith('/'):
            raise ValueError('Use a public HTTPS game directory ending in /')
(build / 'WebPlayers.json').write_text(json.dumps(players))
engines = {}
dependencies = []
if registry := os.getenv('RL_NATIVE_PLAYERS'):
    registry = Path(registry).resolve()
    engines = json.loads(registry.read_text())
    for project, name in engines.items():
        if not re.fullmatch(r'[a-zA-Z0-9_.-]+', project) or not re.fullmatch(r'[A-Za-z][A-Za-z0-9_]*', name):
            raise ValueError('Invalid native player identifier')
        if project in players:
            raise ValueError('Choose one player per project')
    for name in sorted(set(engines.values())):
        framework = registry.parent / ('build-' + os.environ['RL_SDK']) / (name + '.framework')
        if not (framework / name).is_file():
            raise FileNotFoundError(framework)
        dependencies.append(dict(framework=str(framework), embed=True, link=False, codeSign=True))
target = {'dependencies': dependencies}
source_player = os.getenv('RL_SOURCE_PLAYER', '')
if source_player:
    if source_player not in engines.values():
        raise ValueError('Source player must be an embedded native framework')
    source_dir = Path(os.environ['RL_SOURCE_PACKAGES'])
    signer = source_dir / 'signer.pub'
    if signer.stat().st_size != 32:
        raise ValueError('Expected a 32-byte Ed25519 public key')
    shutil.copy(signer, build / 'SourceSigner.pub')
    packages = build / 'SourceGames'
    if packages.exists():
        shutil.rmtree(packages)
    packages.mkdir()
    for package in (source_dir / 'bundled').glob('*.rlgame'):
        shutil.copy(package, packages)
    target['sources'] = [
        {'path': 'SourceSigner.pub', 'buildPhase': 'resources'},
        {'path': 'SourceGames', 'type': 'folder', 'buildPhase': 'resources'},
    ]
spec = {'targets': {'RecompLauncher': target}}
(build / 'Native.json').write_text(json.dumps(spec))
source = '../src-tauri/icons/icon.png'
Path('src-tauri/icons').mkdir(exist_ok=True)
shutil.copy(source, 'src-tauri/icons/icon.png')
subprocess.run(['sips', '-z', '1024', '1024', source, '--out', icons / 'Icon.png'], check=True)
info = {'author': 'xcode', 'version': 1}
(icons.parent / 'Contents.json').write_text(json.dumps({'info': info}))
image = {'idiom': 'universal', 'platform': 'ios', 'size': '1024x1024', 'filename': 'Icon.png'}
(icons / 'Contents.json').write_text(json.dumps({'info': info, 'images': [image]}))
(build / 'Info.plist').write_bytes(plistlib.dumps({
    'CFBundleIdentifier': '$(PRODUCT_BUNDLE_IDENTIFIER)',
    'CFBundleName': '$(PRODUCT_NAME)',
    'CFBundleExecutable': '$(EXECUTABLE_NAME)',
    'CFBundlePackageType': 'APPL',
    'CFBundleShortVersionString': '0.7.0',
    'CFBundleVersion': '7',
    **({'RLSourcePlayer': source_player} if source_player else {}),
    'UILaunchScreen': {},
    'UIUserInterfaceStyle': 'Dark',
    'LSApplicationQueriesSchemes': schemes,
    'RLNativePlayers': engines,
    'UISupportedInterfaceOrientations': ['UIInterfaceOrientation' + direction for direction in
        ['Portrait', 'PortraitUpsideDown', 'LandscapeLeft', 'LandscapeRight']],
}))
