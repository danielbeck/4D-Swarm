import { watch } from 'node:fs';
import { spawn, execFileSync } from 'node:child_process';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = path.dirname(fileURLToPath(import.meta.url));
const bundle = path.join(root, 'build', '4D Swarm Metal.saver');
const executable = path.join(root, 'build', 'PreviewHost.app', 'Contents', 'MacOS', 'PreviewHost');
let preview = null;
let timer = null;
let stopping = false;

function build() {
  execFileSync(process.execPath, [path.join(root, 'build.mjs'), '--preview'], {
    cwd: root,
    stdio: 'inherit',
  });
}

function start() {
  preview = spawn(executable, [bundle], { stdio: 'inherit' });
  preview.on('exit', code => {
    preview = null;
    if (!stopping && code === 0) {
      stopping = true;
      process.exit(0);
    }
  });
}

function restart() {
  clearTimeout(timer);
  timer = setTimeout(() => {
    if (preview) {
      stopping = true;
      preview.once('exit', () => {
        stopping = false;
        build();
        start();
      });
      preview.kill('SIGTERM');
    } else {
      build();
      start();
    }
  }, 200);
}

build();
start();
const watched = ['SwarmScreenSaverMetal.m', 'Shaders.metal', 'build.mjs'];
for (const filename of watched) {
  watch(path.join(root, filename), restart);
}
process.on('SIGINT', () => {
  stopping = true;
  if (preview) preview.kill('SIGTERM');
  process.exit(0);
});
console.log('Watching Metal renderer files. Save SwarmScreenSaverMetal.m or Shaders.metal to rebuild and relaunch.');
