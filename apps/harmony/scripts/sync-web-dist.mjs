import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const SOURCE_DIST = path.resolve(__dirname, '../../ui/dist');
const TARGET_RAWFILE = path.resolve(__dirname, '../entry/src/main/resources/rawfile');

console.log('[sync-web-dist] Source:', SOURCE_DIST);
console.log('[sync-web-dist] Target:', TARGET_RAWFILE);

if (!fs.existsSync(SOURCE_DIST)) {
  console.error('[sync-web-dist] Source dist directory does not exist! Run "yarn workspace @happier-dev/app web" or "expo export --platform web" first.');
  process.exit(1);
}

fs.mkdirSync(TARGET_RAWFILE, { recursive: true });

// Copy files recursively
function copyDir(src, dest) {
  const entries = fs.readdirSync(src, { withFileTypes: true });
  for (const entry of entries) {
    const srcPath = path.join(src, entry.name);
    const destPath = path.join(dest, entry.name);

    if (entry.isDirectory()) {
      fs.mkdirSync(destPath, { recursive: true });
      copyDir(srcPath, destPath);
    } else {
      fs.copyFileSync(srcPath, destPath);
    }
  }
}

copyDir(SOURCE_DIST, TARGET_RAWFILE);
console.log('[sync-web-dist] Successfully synced offline web bundle into OpenHarmony rawfile!');
