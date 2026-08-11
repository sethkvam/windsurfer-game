import { readFileSync, readdirSync } from 'node:fs';
import { gzipSync } from 'node:zlib';
import { join } from 'node:path';

const DIST_DIR = new URL('../dist/', import.meta.url);
const manifest = JSON.parse(readFileSync(new URL('.vite/manifest.json', DIST_DIR), 'utf8'));
const entry = Object.values(manifest).find((item) => item.isEntry);

if (!entry) throw new Error('Vite manifest does not contain an application entry.');

const byFile = new Map(Object.values(manifest).map((item) => [item.file, item]));
const initialFiles = new Set();

function visit(file) {
  if (initialFiles.has(file)) return;
  initialFiles.add(file);
  const item = byFile.get(file);
  for (const importedKey of item?.imports ?? []) {
    const imported = manifest[importedKey];
    if (imported) visit(imported.file);
  }
}

visit(entry.file);

const allJavaScript = readdirSync(new URL('assets/', DIST_DIR))
  .filter((file) => file.endsWith('.js'))
  .map((file) => `assets/${file}`);

function sizes(files) {
  return files.reduce((total, file) => {
    const content = readFileSync(join(DIST_DIR.pathname, file));
    total.minified += content.byteLength;
    total.gzip += gzipSync(content).byteLength;
    return total;
  }, { minified: 0, gzip: 0 });
}

const initial = sizes([...initialFiles].filter((file) => file.endsWith('.js')));
const total = sizes(allJavaScript);
const budgets = { initialGzip: 250_000, totalGzip: 1_300_000 };

console.log(`[bundle] initial JS ${format(initial.minified)} min / ${format(initial.gzip)} gzip across ${initialFiles.size} entry chunks`);
console.log(`[bundle] total JS   ${format(total.minified)} min / ${format(total.gzip)} gzip across ${allJavaScript.length} chunks`);

if (initial.gzip > budgets.initialGzip) {
  throw new Error(`Initial JavaScript gzip ${initial.gzip} exceeds ${budgets.initialGzip} byte budget.`);
}
if (total.gzip > budgets.totalGzip) {
  throw new Error(`Total JavaScript gzip ${total.gzip} exceeds ${budgets.totalGzip} byte budget.`);
}

function format(bytes) {
  return `${(bytes / 1_000).toFixed(2)} kB`;
}
