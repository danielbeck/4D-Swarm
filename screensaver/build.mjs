import { readFile, copyFile, mkdir, rm, writeFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { build } from 'esbuild';

const root = path.dirname(fileURLToPath(import.meta.url));
const output = path.join(root, 'build');
const webkit = process.argv.includes('--webkit');
const metal = !webkit;
const bundle = path.join(output, metal ? '4D Swarm Metal.saver' : '4D Swarm WebKit.saver');
const contents = path.join(bundle, 'Contents');
await rm(output, { recursive: true, force: true });
await mkdir(path.join(contents, 'MacOS'), { recursive: true });
await mkdir(path.join(contents, 'Resources'), { recursive: true });

await writeFile(path.join(contents, 'Info.plist'), `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>${metal ? 'local.4dswarm.metal-screensaver' : 'local.4dswarm.webkit-screensaver'}</string>
<key>CFBundleName</key><string>${metal ? '4D Swarm Metal' : '4D Swarm WebKit'}</string>
<key>CFBundleExecutable</key><string>${metal ? '4D Swarm Metal' : '4D Swarm WebKit'}</string>
<key>CFBundlePackageType</key><string>BNDL</string>
<key>CFBundleVersion</key><string>4</string>
<key>CFBundleShortVersionString</key><string>4.0</string>
<key>NSPrincipalClass</key><string>${metal ? 'SwarmMetalScreenSaverView' : 'SwarmScreenSaverView'}</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
</dict></plist>`);

const run = (command, args) => execFileSync(command, args, { stdio: 'inherit' });
const sourceName = metal ? 'SwarmScreenSaverMetal.m' : 'SwarmScreenSaver.m';
await writeFile(path.join(contents, 'Resources', 'build.txt'), new Date().toISOString() + '\n');
if (metal) {
  await copyFile(path.join(root, 'Shaders.metal'), path.join(contents, 'Resources', 'Shaders.metal'));
  await copyFile(path.join(root, 'thumbnail.png'), path.join(contents, 'Resources', 'thumbnail.png'));
  await copyFile(path.join(root, 'thumbnail@2x.png'), path.join(contents, 'Resources', 'thumbnail@2x.png'));
} else {
  const html = await readFile(path.join(root, '..', 'index.html'), 'utf8');
  const module = html.match(/<script type="module">([\s\S]*?)<\/script>/);
  if (!module) throw new Error('Cannot find application module.');
  if (!html.includes("https://cdn.jsdelivr.net/npm/three@0.183.2/build/three.module.js")) {
    throw new Error('Unexpected Three.js import in index.html.');
  }
  const moduleSource = module[1]
    .replace("https://cdn.jsdelivr.net/npm/three@0.183.2/build/three.module.js", "three")
    .replace('    resizeRenderer();\n\n    agentCountInput', `    resizeRenderer();
    setVectorRandomization(true);
    window.__swarmScreenSaverFrame = () => animate(performance.now());

    agentCountInput`);
  const compiled = await build({
    stdin: { contents: moduleSource, resolveDir: root, sourcefile: 'swarm.js' },
    bundle: true,
    format: 'iife',
    write: false,
    target: 'safari17',
  });
  const localHTML = html
    .replace(module[0], `<script>${compiled.outputFiles[0].text.replaceAll('</script', '<\\/script')}</script>`)
    .replace('<body>', '<body class="screensaver-mode screensaver">')
    .replace('</style>', `
      body.screensaver-mode { overflow: hidden; }
      body.screensaver-mode .header,
      body.screensaver-mode .panel,
      body.screensaver-mode .hint,
      body.screensaver-mode .fullscreen-toggle { display: none !important; }
      body.screensaver-mode .app { display: block; width: 100%; min-height: 100vh; padding: 0; }
      body.screensaver-mode .workspace { display: block; }
      body.screensaver-mode .viewer {
        position: fixed; inset: 0; width: 100vw; height: 100vh; min-height: 0;
        border: 0; border-radius: 0;
      }
    </style>`);
  await writeFile(path.join(contents, 'Resources', 'index.html'), localHTML);
  await copyFile(path.join(root, 'node_modules/three/LICENSE'),
    path.join(contents, 'Resources', 'Three-LICENSE.txt'));
}
run('xcrun', [
  'clang', '-fobjc-arc', '-fmodules', '-Wall', '-Wextra',
  '-mmacosx-version-min=14.0', '-arch', 'arm64', '-arch', 'x86_64',
  '-bundle', '-framework', 'Cocoa', '-framework', 'ScreenSaver',
  ...(metal ? ['-framework', 'Metal', '-framework', 'MetalKit'] : ['-framework', 'WebKit']),
  path.join(root, sourceName), '-o', path.join(contents, 'MacOS', metal ? '4D Swarm Metal' : '4D Swarm WebKit'),
]);
run('/usr/bin/codesign', ['--force', '--sign', '-', bundle]);
run('/usr/bin/codesign', ['--verify', '--strict', bundle]);
run('/usr/bin/ditto', ['-c', '-k', '--keepParent', bundle,
  path.join(output, metal ? '4D Swarm Metal.zip' : '4D Swarm WebKit.zip')]);
console.log(`Built ${bundle}`);

if (process.argv.includes('--test') || process.argv.includes('--preview')) {
  const isPreview = process.argv.includes('--preview');
  const testContents = path.join(output, 'TestHost.app', 'Contents');
  const hostContents = isPreview ? path.join(output, 'PreviewHost.app', 'Contents') : testContents;
  const hostName = isPreview ? 'PreviewHost' : 'TestHost';
  await mkdir(path.join(hostContents, 'MacOS'), { recursive: true });
  await writeFile(path.join(hostContents, 'Info.plist'), `<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.4dswarm.testhost</string>
<key>CFBundleExecutable</key><string>${hostName}</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>`);
  const test = path.join(hostContents, 'MacOS', hostName);
  const testSource = isPreview ? 'PreviewHost.m' : (metal ? 'TestHostMetal.m' : 'TestHost.m');
  run('xcrun', [
    'clang', '-fobjc-arc', '-fmodules', '-Wall', '-Wextra',
    '-framework', 'Cocoa', '-framework', 'ScreenSaver',
    ...(metal ? ['-framework', 'MetalKit'] : ['-framework', 'WebKit']),
    path.join(root, testSource), '-o', test,
  ]);
  if (!isPreview) run(test, [bundle]);
}
