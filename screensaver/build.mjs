import { copyFile, mkdir, rm, writeFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import { execFileSync } from 'node:child_process';

const root = path.dirname(fileURLToPath(import.meta.url));
const output = path.join(root, 'build');
const bundle = path.join(output, '4D Swarm.saver');
const contents = path.join(bundle, 'Contents');
await rm(output, { recursive: true, force: true });
await mkdir(path.join(contents, 'MacOS'), { recursive: true });
await mkdir(path.join(contents, 'Resources'), { recursive: true });

await writeFile(path.join(contents, 'Info.plist'), `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.4dswarm.metal-screensaver</string>
<key>CFBundleName</key><string>4D Swarm</string>
<key>CFBundleExecutable</key><string>4D Swarm</string>
<key>CFBundlePackageType</key><string>BNDL</string>
<key>CFBundleVersion</key><string>3</string>
<key>CFBundleShortVersionString</key><string>3.0</string>
<key>NSPrincipalClass</key><string>SwarmMetalScreenSaverView</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
</dict></plist>`);

const run = (command, args) => execFileSync(command, args, { stdio: 'inherit' });
await writeFile(path.join(contents, 'Resources', 'build.txt'), new Date().toISOString() + '\n');
await copyFile(path.join(root, 'Shaders.metal'), path.join(contents, 'Resources', 'Shaders.metal'));
run('xcrun', [
  'clang', '-fobjc-arc', '-fmodules', '-Wall', '-Wextra',
  '-mmacosx-version-min=14.0', '-arch', 'arm64', '-arch', 'x86_64',
  '-bundle', '-framework', 'Cocoa', '-framework', 'ScreenSaver',
  '-framework', 'Metal', '-framework', 'MetalKit',
  path.join(root, 'SwarmScreenSaver.m'), '-o', path.join(contents, 'MacOS', '4D Swarm'),
]);
run('/usr/bin/codesign', ['--force', '--sign', '-', bundle]);
run('/usr/bin/codesign', ['--verify', '--strict', bundle]);
run('/usr/bin/ditto', ['-c', '-k', '--keepParent', bundle, path.join(output, '4D Swarm.zip')]);
console.log(`Built ${bundle}`);

if (process.argv.includes('--test')) {
  const testContents = path.join(output, 'TestHost.app', 'Contents');
  await mkdir(path.join(testContents, 'MacOS'), { recursive: true });
  await writeFile(path.join(testContents, 'Info.plist'), `<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.4dswarm.testhost</string>
<key>CFBundleExecutable</key><string>TestHost</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>`);
  const test = path.join(testContents, 'MacOS', 'TestHost');
  run('xcrun', [
    'clang', '-fobjc-arc', '-fmodules', '-Wall', '-Wextra',
    '-framework', 'Cocoa', '-framework', 'ScreenSaver', '-framework', 'MetalKit',
    path.join(root, 'TestHost.m'), '-o', test,
  ]);
  run(test, [bundle]);
}
