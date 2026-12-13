// Stage a verified snapshot outside the source tree. Never copy a developer's data directory.
import fs from 'node:fs';
import path from 'node:path';
import { createHash } from 'node:crypto';
import { CatalogUpdater } from '../service-v5/src/catalog-updater.mjs';
import configureMacProxy from '../service-v5/src/macos-proxy.cjs';

configureMacProxy(process.env);
const [cache, destination] = process.argv.slice(2);
const updater = new CatalogUpdater({ dataDir: cache, bundledDir: destination });
const files = ['catalog.jsonl', 'tags.json', 'home-top.json'];
function matchesManifest(manifest) {
  return files.every(name => {
    const file = path.join(updater.userDir, name);
    const expected = manifest.files[name + '.gz']?.rawSha256 || manifest.files[name]?.sha256;
    return fs.existsSync(file) && expected && createHash('sha256').update(fs.readFileSync(file)).digest('hex') === expected;
  });
}
let manifest = await updater.fetchRemoteManifest();
if (!matchesManifest(manifest)) {
  ({ manifest } = await updater.update());
  if (!matchesManifest(manifest)) throw new Error('离线目录内容与清单不符，构建已停止。');
}
const { vnCount, version } = manifest;
for (const name of files) fs.copyFileSync(path.join(updater.userDir, name), path.join(destination, name));
fs.writeFileSync(path.join(destination, 'catalog-manifest.json'), JSON.stringify(manifest, null, 2) + '\n');
console.log(`离线目录 ${version} · ${vnCount} 部作品`);
