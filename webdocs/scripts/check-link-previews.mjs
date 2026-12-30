// Runs after `next build`: every page that is shared has a preview a
// messenger can show. Checks the built pages of this site, and the playground
// and registry sources, which use this site's pictures by URL.
import { existsSync, readdirSync, readFileSync } from 'node:fs';
import { join, relative } from 'node:path';

const webdocs = join(import.meta.dirname, '..');
const repo = join(webdocs, '..');
const out = join(webdocs, 'out');
const site = 'https://nurl-lang.org';
// WhatsApp leaves out a picture over about 300 kB.
const maxBytes = 300_000;

const errors = [];
const pictures = new Set();

function check(file) {
  const text = readFileSync(file, 'utf8');
  const name = relative(repo, file);
  const content = (property) => text.match(new RegExp(`<meta property="${property}" content="([^"]+)"`))?.[1];
  for (const property of ['og:title', 'og:description', 'og:image', 'og:image:width', 'og:image:height']) {
    if (!content(property)) errors.push(`${name}: no ${property}`);
  }
  if (!text.includes('<meta name="twitter:card" content="summary_large_image"')) errors.push(`${name}: twitter:card is not summary_large_image`);
  const image = content('og:image');
  if (image?.startsWith(`${site}/`)) pictures.add(image);
  else if (image) errors.push(`${name}: og:image is not on ${site}: ${image}`);
}

const htmlIn = (dir) => readdirSync(dir, { recursive: true }).filter((file) => file.endsWith('.html')).map((file) => join(dir, file));

const pages = [join(out, 'index.html'), join(out, 'docs.html'), ...htmlIn(join(out, 'docs'))];
const others = [...htmlIn(join(repo, 'nurlapi/static')), join(repo, 'registry/src/index.ts')];
for (const file of [...pages, ...others]) check(file);

for (const url of pictures) {
  const file = join(out, new URL(url).pathname);
  if (!existsSync(file)) {
    errors.push(`${url}: the build made no such file`);
    continue;
  }
  const png = readFileSync(file);
  const size = `${png.readUInt32BE(16)}x${png.readUInt32BE(20)}`;
  if (png.toString('latin1', 1, 4) !== 'PNG' || size !== '1200x630') errors.push(`${url}: not a 1200x630 PNG`);
  if (png.length > maxBytes) errors.push(`${url}: ${png.length} bytes, over ${maxBytes}`);
}

if (errors.length) {
  console.error(`link previews:\n  ${errors.join('\n  ')}`);
  process.exit(1);
}
console.log(`link previews: ${pages.length + others.length} pages, ${pictures.size} pictures`);
