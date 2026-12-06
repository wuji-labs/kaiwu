// Copyright (c) 2026 Qianyuan Zhizhong Group (WUJILabs)
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

const TARGET_RAWFILE = path.resolve(__dirname, '../entry/src/main/resources/rawfile');
const PRESERVED_ENTRIES = new Set([
  '.gitkeep',
  'offline-fallback.html',
  'manifest.json',
]);

function countEntries(targetPath) {
  let files = 0;
  let bytes = 0;
  if (!fs.existsSync(targetPath)) {
    return { files, bytes };
  }
  const stat = fs.statSync(targetPath);
  if (!stat.isDirectory()) {
    return { files: 1, bytes: stat.size };
  }
  const entries = fs.readdirSync(targetPath, { withFileTypes: true });
  for (const entry of entries) {
    const child = countEntries(path.join(targetPath, entry.name));
    files += child.files;
    bytes += child.bytes;
  }
  return { files, bytes };
}

function cleanStaleRawfiles() {
  fs.mkdirSync(TARGET_RAWFILE, { recursive: true });
  const topEntries = fs.readdirSync(TARGET_RAWFILE, { withFileTypes: true });
  let removedFiles = 0;
  let removedBytes = 0;
  let removedTopEntries = 0;

  for (const entry of topEntries) {
    if (PRESERVED_ENTRIES.has(entry.name)) {
      continue;
    }
    const fullPath = path.join(TARGET_RAWFILE, entry.name);
    const stats = countEntries(fullPath);
    fs.rmSync(fullPath, { recursive: true, force: true });
    removedFiles += stats.files;
    removedBytes += stats.bytes;
    removedTopEntries += 1;
  }

  console.log(
    `[harmony:rawfile] Clean complete: removed ${removedFiles} files (${(removedBytes / (1024 * 1024)).toFixed(2)} MB) across ${removedTopEntries} stale entries.`,
  );
  console.log(`[harmony:rawfile] Preserved minimal offline shell entries: ${Array.from(PRESERVED_ENTRIES).join(', ')}`);
}

const args = new Set(process.argv.slice(2));
if (args.has('--clean') || args.size === 0) {
  cleanStaleRawfiles();
} else {
  console.error('[harmony:rawfile] Unsupported arguments. Use "node scripts/sync-web-dist.mjs --clean".');
  process.exit(1);
}
