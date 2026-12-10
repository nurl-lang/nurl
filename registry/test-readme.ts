// Unit tests for the README pipeline (markdown rendering + tar extraction).
// Run with: node test-readme.ts   (Node >= 22 strips the TS types natively).
import { readFileSync } from "node:fs";
import { gzipSync } from "node:zlib";
import { renderMarkdown } from "./src/markdown.ts";
import { highlight, highlightLines, languageFor, languageForPath } from "./src/highlight.ts";
import { findReadmeInTar, findTarMember, joinRelPath, normalizeRelPath, listTarFiles, listTarSrcModules, readmeFirstParagraph, gunzipBounded, countTarEntries, ArchiveTooLarge, MAX_UNPACKED_BYTES } from "./src/readme.ts";
import { renderNurldoc, extractSymbols, symbolsIndex } from "./src/nurldoc.ts";

let pass = 0, fail = 0;
function ok(cond: boolean, msg: string) {
  if (cond) { pass++; } else { fail++; console.log(`FAIL: ${msg}`); }
}
function has(hay: string, needle: string, msg: string) {
  ok(hay.includes(needle), `${msg} (missing: ${JSON.stringify(needle)})`);
}
function absent(hay: string, needle: string, msg: string) {
  ok(!hay.includes(needle), `${msg} (should not contain: ${JSON.stringify(needle)})`);
}

// ── markdown: blocks ──────────────────────────────────────────────────
has(renderMarkdown("# Title"), "<h1>Title</h1>", "h1");
has(renderMarkdown("### Sub"), "<h3>Sub</h3>", "h3");
has(renderMarkdown("- a\n- b"), "<ul>\n<li>a</li>\n<li>b</li>\n</ul>", "ul");
has(renderMarkdown("1. x\n2. y"), "<ol>\n<li>x</li>\n<li>y</li>\n</ol>", "ol");
has(renderMarkdown("> quoted"), "<blockquote>quoted</blockquote>", "blockquote");
has(renderMarkdown("---"), "<hr />", "hr");
has(renderMarkdown("one\ntwo"), "<p>one two</p>", "paragraph join");
has(renderMarkdown("```sh\nls -l\n```"), `<pre><code class="language-sh">ls -l</code></pre>`, "fenced code w/ lang");
has(renderMarkdown("```\nx<y\n```"), "x&lt;y", "code block escapes html");

// ── markdown: inline ──────────────────────────────────────────────────
has(renderMarkdown("a `b` c"), "<code>b</code>", "inline code");
has(renderMarkdown("**bold**"), "<strong>bold</strong>", "bold");
has(renderMarkdown("see [docs](https://x.io)"), `<a href="https://x.io" rel="noopener nofollow">docs</a>`, "link");
// code span content must not be re-processed as emphasis
has(renderMarkdown("`a*b*c`"), "<code>a*b*c</code>", "no emphasis inside code");
absent(renderMarkdown("`a*b*c`"), "<em>", "no <em> inside code span");

// ── inline spans that wrap across source lines (paragraph re-join) ─────
has(renderMarkdown("see [the\ndocs](https://x.io)"), `<a href="https://x.io" rel="noopener nofollow">the docs</a>`, "link wrapped across two lines");
has(renderMarkdown("a **bo\nld** word"), "<strong>bo ld</strong>", "bold wrapped across two lines");

// ── images ────────────────────────────────────────────────────────────
const idResolve = (u: string) =>
  /^[a-z]+:/i.test(u) || u.startsWith("/") || u.startsWith("#") ? u : "/files/yoloe/0.1.0/" + u;
has(renderMarkdown("![dog](docs/demo.png)"), `<img src="docs/demo.png" alt="dog" loading="lazy" />`, "image renders as <img>");
has(renderMarkdown("![dog](docs/demo.png)", idResolve), `<img src="/files/yoloe/0.1.0/docs/demo.png"`, "relative image src rewritten");
has(renderMarkdown("![x](https://e.org/a.png)", idResolve), `src="https://e.org/a.png"`, "absolute image src untouched");
has(renderMarkdown("![a](x.png) then [b](https://y.io)"), `<img src="x.png"`, "image beside link: image ok");
has(renderMarkdown("![a](x.png) then [b](https://y.io)"), `<a href="https://y.io"`, "image beside link: link ok");
absent(renderMarkdown("![x](javascript:alert(1))"), "<img", "javascript: image rejected");
absent(renderMarkdown("![x](javascript:alert(1))"), 'src="javascript', "javascript: not emitted as an image src");
// underscores in a filename must not be italicised
has(renderMarkdown("![p](docs/demo_promptable.png)"), `src="docs/demo_promptable.png"`, "underscores in image path survive");

// ── relative-path normalisation (asset route safety) ──────────────────
ok(normalizeRelPath("docs/demo.png") === "docs/demo.png", "normalize keeps clean path");
ok(normalizeRelPath("./docs/x.png") === "docs/x.png", "normalize strips leading ./");
ok(normalizeRelPath("../secret") === null, "normalize rejects ..");
ok(normalizeRelPath("a/../../b") === null, "normalize rejects embedded ..");
ok(normalizeRelPath("/etc/passwd") === null, "normalize rejects absolute");

// ── GFM table (with escaped pipes, like nq's README) ──────────────────
const tbl = renderMarkdown("| A | B |\n| - | - |\n| 1 | x \\| y |");
has(tbl, "<table>", "table open");
has(tbl, "<th>A</th>", "table header cell");
has(tbl, "<td>x | y</td>", "escaped pipe in cell");

// ── XSS safety ────────────────────────────────────────────────────────
absent(renderMarkdown("<script>alert(1)</script>"), "<script>", "raw html escaped");
has(renderMarkdown("<script>alert(1)</script>"), "&lt;script&gt;", "raw html shown as text");
absent(renderMarkdown("[x](javascript:alert(1))"), 'href="javascript', "javascript: link rejected");
absent(renderMarkdown("[x](data:text/html,evil)"), 'href="data:', "data: link rejected");
ok(!/<[^>]*\sonerror=/.test(renderMarkdown('![x](" onerror=alert(1) src=x)')), "no attribute injection");
// a sneaky sentinel collision attempt: plain " 0 " text must survive intact
has(renderMarkdown("value is 0 here"), "value is 0 here", "no placeholder collision on bare digits");

// ── tar extraction ────────────────────────────────────────────────────
function tarWith(name: string, body: string): Uint8Array {
  const data = new TextEncoder().encode(body);
  const blocks = Math.ceil(data.length / 512);
  const buf = new Uint8Array(512 + blocks * 512 + 1024); // header + data + 2 zero blocks
  const enc = new TextEncoder();
  buf.set(enc.encode(name), 0);                        // name @ 0
  buf.set(enc.encode("0000644\0"), 100);               // mode
  buf.set(enc.encode(data.length.toString(8).padStart(11, "0") + "\0"), 124); // size (octal)
  buf[156] = 0x30;                                      // typeflag '0'
  buf.set(enc.encode("ustar\0"), 257);                 // magic
  buf.set(enc.encode("00"), 263);                      // version
  buf.set(data, 512);                                  // file data
  return buf;
}
ok(findReadmeInTar(tarWith("README.md", "# Hi\n")) === "# Hi\n", "extract README.md");
ok(findReadmeInTar(tarWith("src/main.nu", "x")) === null, "no README -> null");
// nested-path README is found by basename
ok(findReadmeInTar(tarWith("nq/README.md", "# nq\n")) === "# nq\n", "README under a dir");

// ── tar file listing (the /packages/<n>/<v>/files page) ───────────────
// Multi-member archive builder; `typeflag`/`prefix` let one member carry
// USTAR long-path or GNU-longname metadata.
function tarMulti(members: { name: string; body: string; typeflag?: number; prefix?: string }[]): Uint8Array {
  const enc = new TextEncoder();
  const parts: Uint8Array[] = [];
  for (const m of members) {
    const data = enc.encode(m.body);
    const buf = new Uint8Array(512 + Math.ceil(data.length / 512) * 512);
    buf.set(enc.encode(m.name), 0);
    buf.set(enc.encode("0000644\0"), 100);
    buf.set(enc.encode(data.length.toString(8).padStart(11, "0") + "\0"), 124);
    buf[156] = m.typeflag ?? 0x30;
    buf.set(enc.encode("ustar\0"), 257);
    buf.set(enc.encode("00"), 263);
    if (m.prefix) buf.set(enc.encode(m.prefix), 345);
    buf.set(data, 512);
    parts.push(buf);
  }
  parts.push(new Uint8Array(1024)); // end-of-archive
  const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0));
  let off = 0;
  for (const p of parts) { out.set(p, off); off += p.length; }
  return out;
}
{
  const files = listTarFiles(tarMulti([
    { name: "nurl.toml", body: "[package]\n" },
    { name: "./src/main.nu", body: "code" },
    { name: "docs/", body: "", typeflag: 0x35 },               // directory: skipped
    { name: "docs/pic.png", body: "png-bytes" },
  ]));
  ok(files.length === 3, `listing has 3 files (got ${files.length})`);
  ok(files[0].path === "nurl.toml" && files[0].size === 10, "member path + size");
  ok(files[1].path === "src/main.nu", "leading ./ stripped");
  ok(files.every((f) => f.path !== "docs/"), "directory member skipped");
}
{
  // USTAR prefix reassembly for >100-char paths.
  const files = listTarFiles(tarMulti([{ name: "leaf.nu", body: "x", prefix: "very/deep/dir" }]));
  ok(files[0].path === "very/deep/dir/leaf.nu", "ustar prefix joined");
}
{
  // GNU longname: an 'L' pseudo-entry carries the NEXT member's path and
  // must itself not appear in the listing (nor pick up the ustar prefix).
  const files = listTarFiles(tarMulti([
    { name: "././@LongLink", body: "some/very/long/path/file.nu\0", typeflag: 0x4c },
    { name: "some/very/long/path/", body: "y", prefix: "ignored-for-longname" },
    { name: "plain.nu", body: "z" },
  ]));
  ok(files.length === 2, `longname listing has 2 files (got ${files.length})`);
  ok(files[0].path === "some/very/long/path/file.nu", "GNU longname applied");
  ok(files[1].path === "plain.nu", "longname does not leak to later members");
}

// ── round-trip: real nq README renders without throwing ───────────────
try {
  const nq = readFileSync(new URL("../packages/nq/README.md", import.meta.url), "utf8");
  const html = renderMarkdown(nq);
  has(html, "<h1>", "nq README has an h1");
  has(html, "<table>", "nq README table renders");
  has(html, "<code>nq</code>", "nq README inline code renders");
  absent(html, "<script", "nq README produces no script tag");
  // gzip+tar round-trip shape check (decompress happens in the Worker via
  // DecompressionStream; here we just confirm our tar reader finds it).
  const gz = gzipSync(Buffer.from(tarWith("README.md", nq)));
  ok(gz.length > 0, "gzip of tar produced bytes");
} catch (e) {
  fail++; console.log(`FAIL: nq README round-trip threw: ${e}`);
}

// ── README first paragraph (description fallback) ────────────────────
ok(readmeFirstParagraph("# t — x\n\nOne dependency for **serving** HTTP.\nSecond line.\n\nNext para.") ===
  "One dependency for serving HTTP. Second line.", "first paragraph joined, bold stripped, heading skipped");
ok(readmeFirstParagraph("# only a title") === "", "title-only README yields empty");
ok(readmeFirstParagraph("no heading at all\n\nrest") === "no heading at all", "headingless README works");

// ── nurldoc: doc surface extraction ──────────────────────
const NUDOC = `// demo.nu — the fixture module.

// A friendly greeting for @who.
@ demo_hello s who -> i { ^ 0 }

// file-private, must NOT appear in the API docs.
@ __demo_secret i x -> i { ^ x }

// A record with fields.
: Point {
    i x
    i y
}
`;
{
  const md = renderNurldoc(NUDOC, "demo.nu");
  has(md, "# demo.nu", "nurldoc emits the module title");
  has(md, "the fixture module", "nurldoc emits the header prose");
  has(md, "demo_hello", "nurldoc documents the public function");
  has(md, "friendly greeting", "nurldoc keeps the doc comment");
  absent(md, "__demo_secret", "nurldoc omits file-private functions");
  has(md, "Point", "nurldoc documents a type");
  has(md, "```nurl", "nurldoc fences the type definition");
  has(md, "i x", "nurldoc includes the type fields");
}
{
  const gz = tarMulti([
    { name: "README.md", body: "# demo\n" },
    { name: "src/demo.nu", body: NUDOC },
    { name: "nurl.toml", body: "[package]\nname=x\n" },
  ]);
  const mods = listTarSrcModules(gz);
  ok(mods.length === 1, "listTarSrcModules finds exactly the src/*.nu module");
  ok(mods.length === 1 && mods[0].path === "src/demo.nu", "listTarSrcModules returns the src path");
  ok(mods.length === 1 && mods[0].text.includes("demo_hello"), "listTarSrcModules returns the module text");
}

// ── nurldoc: symbol index (registry search) ──────────────
{
  const syms = extractSymbols(NUDOC);
  ok(syms.includes("demo_hello"), "extractSymbols finds the public function");
  ok(syms.includes("Point"), "extractSymbols finds the type");
  ok(!syms.includes("__demo_secret"), "extractSymbols omits file-private functions");
  const idx = symbolsIndex([{ path: "src/demo.nu", text: NUDOC }]);
  ok(idx.includes("demo_hello") && idx.includes("Point"), "symbolsIndex joins the module symbols");
  // a caller searching a symbol substring finds it
  ok(idx.toLowerCase().includes("hello"), "symbol index is substring-searchable");
}

// ── bounded gunzip (agora #163) ────────────────────────────────────────
// A bomb — one member of 70 MiB of zeros, ~70 KiB compressed — stops at the
// cap; a small archive passes; tar members count. One member, because whether
// DecompressionStream reads past the first member differs between Node
// releases; the cap holds either way.
{
  const bomb = gzipSync(Buffer.alloc(70 * 1024 * 1024));
  ok(bomb.length < 1024 * 1024, "bomb is small compressed");
  let refused = false;
  try {
    await gunzipBounded(new Response(bomb).body!);
  } catch (e) {
    refused = e instanceof ArchiveTooLarge;
  }
  ok(refused, `a gzip bomb is refused at ${MAX_UNPACKED_BYTES} bytes`);
  let refusedSmallCap = false;
  try {
    await gunzipBounded(new Response(gzipSync(Buffer.alloc(5000))).body!, 4096);
  } catch (e) {
    refusedSmallCap = e instanceof ArchiveTooLarge;
  }
  ok(refusedSmallCap, "a cap below the expansion refuses");
  const small = await gunzipBounded(new Response(gzipSync(Buffer.from("hello"))).body!);
  ok(new TextDecoder().decode(small) === "hello", "a small archive gunzips intact");
  // A two-member tar image: two 512-byte headers (one file of 3 bytes).
  const tar = new Uint8Array(512 * 4);
  tar.set(new TextEncoder().encode("a.txt"), 0);
  tar.set(new TextEncoder().encode("00000000003"), 124);
  tar.set(new TextEncoder().encode("abc"), 512);
  tar.set(new TextEncoder().encode("b.txt"), 1024);
  tar.set(new TextEncoder().encode("00000000000"), 1024 + 124);
  ok(countTarEntries(tar) === 2, `countTarEntries counts members (got ${countTarEntries(tar)})`);
}

// ── <details> / <summary> ─────────────────────────────────────────────
{
  const md = [
    "   <details><summary>the nginx configuration</summary>",
    "",
    "```nginx",
    "worker_processes 3;",
    "```",
    "",
    "nproxy used the equivalent `nproxy.toml` (`access_log = \"off\"`,",
    "`keepalive = 512`).",
    "</details>",
  ].join("\n");
  const h = renderMarkdown(md);
  has(h, "<details>\n<summary>the nginx configuration</summary>", "details + summary emitted");
  has(h, `<pre><code class="language-nginx">`, "fenced code inside details");
  has(h, "<code>keepalive = 512</code>).</p>\n</details>", "paragraph closes before </details>");
  absent(h, "&lt;details", "details tags not shown as text");
  absent(h, "&lt;summary", "summary tags not shown as text");
  has(renderMarkdown("<details open>\n<summary>S</summary>\n\nbody\n\n</details>"), "<details open>", "details open kept");
  has(renderMarkdown("<details>\n<summary>**b** <x></summary>\nbody</details>"), "<summary><strong>b</strong> &lt;x&gt;</summary>", "summary is inline-rendered + escaped");
  has(renderMarkdown("<details>\nunclosed"), "</details>", "an unclosed details is closed at the end");
  has(renderMarkdown("</details>"), "&lt;/details&gt;", "a stray </details> stays text");
  absent(renderMarkdown("<details onclick=\"x()\">"), "<details onclick", "attributes never pass through");
  has(renderMarkdown("```\n<details>\n```"), "&lt;details&gt;", "details inside fenced code is code");
}

// ── fences ────────────────────────────────────────────────────────────
has(renderMarkdown("~~~\nx\n~~~"), "<pre><code>x</code></pre>", "tilde fence");
has(renderMarkdown("````text\n```\ninner\n```\n````"), "```\ninner\n```", "a longer fence holds a shorter one");
has(renderMarkdown("  ```\n    a\n  b\n  ```"), "<pre><code>  a\nb</code></pre>", "fence indentation stripped from content");
has(renderMarkdown("```nurl params=\"x\"\n@ f → i { ^ 1 }\n```"), `class="language-nurl"`, "info string's first word is the language");

// ── syntax highlighting (the playground's NURL grammar) ───────────────
{
  const h = highlight("@ main → i {\n  ( puts `hi\\n` ) // c\n  ^ 0\n}", "nurl");
  has(h, "<span class=hb>@</span> <span class=hf>main</span>", "function sigil + name");
  has(h, "<span class=ht>i</span>", "primitive type");
  has(h, "<span class=hs>`hi</span><span class=he>\\n</span><span class=hs>`</span>", "string + escape");
  has(h, "<span class=hc>// c</span>", "comment");
  has(h, "<span class=hk>^</span> <span class=hn>0</span>", "return + number");
  const multi = highlightLines("( x `a\nb` )", "nurl");
  ok(multi.length === 2 && multi[1].startsWith("<span class=hs>b`</span>"), "a string state carries across lines");
  has(highlight("<script>", "nurl"), "&lt;", "highlighted text is escaped");
  absent(highlight("a <b> \"c\" & d", "sh"), "<b>", "no markup survives highlighting");
  has(highlight('name = "x"', "toml"), '<span class=hi>name</span> <span class=ho>=</span> <span class=hs>&quot;x&quot;</span>', "toml");
  has(highlight("worker_processes 3;", "nginx"), "<span class=hk>worker_processes</span>", "nginx directive");
  ok(highlight("plain <x>", null) === "plain &lt;x&gt;", "unknown language: escaped only");
  ok(languageFor("NU") === "nurl" && languageFor("jsonc") === "json" && languageFor("console") === "sh", "fence aliases");
  ok(languageForPath("src/main.nu") === "nurl" && languageForPath("nurl.toml") === "toml" &&
     languageForPath("Makefile") === "make" && languageForPath("LICENSE") === null, "file languages");
  has(renderMarkdown("```nu\n@ f → i { ^ 1 }\n```"), "<span class=hf>f</span>", "README nurl block highlighted");
  has(renderMarkdown("```sh\nls -l\n```"), `<pre><code class="language-sh">ls -l</code></pre>`, "plain shell words stay plain");
}

// ── mermaid + svg blocks ──────────────────────────────────────────────
{
  const mm = renderMarkdown("```mermaid\ngraph TD; A-->B\n```");
  has(mm, `class="codewrap mmwrap" data-mm`, "mermaid block marked for drawing");
  has(mm, `<code class="language-mermaid">graph TD; A--&gt;B</code>`, "mermaid source kept (escaped)");
  const svg = renderMarkdown("```svg\n<svg xmlns=\"http://www.w3.org/2000/svg\"><script>alert(1)</script></svg>\n```");
  has(svg, `<img class=svgimg alt="SVG image" src="data:image/svg+xml;charset=utf-8,%3Csvg`, "svg shown as a data: image");
  absent(svg, "<svg", "svg markup never inlined");
  absent(svg, "<script", "svg script never inlined");
  has(renderMarkdown("```xml\n<?xml version=\"1.0\"?>\n<svg/>\n```"), "svgwrap", "xml that is an <svg> is an image");
  absent(renderMarkdown("```xml\n<note/>\n```"), "svgwrap", "other xml is code");
}

// ── link resolution kinds ─────────────────────────────────────────────
{
  const kinds: string[] = [];
  renderMarkdown("![i](a.png) [l](b.md)", (u, k) => { kinds.push(`${k}:${u}`); return u; });
  ok(kinds.join(",") === "img:a.png,link:b.md", `resolver told img vs link (got ${kinds.join(",")})`);
}

// ── relative paths in the file viewer ─────────────────────────────────
ok(joinRelPath("docs/deep", "../../README.md") === "README.md", "join climbs within the archive");
ok(joinRelPath("", "./docs//x.md") === "docs/x.md", "join drops . and empty segments");
ok(joinRelPath("docs", "../../x") === null, "join refuses to leave the archive");
{
  const t = tarMulti([
    { name: "README.md", body: "r" },
    { name: "leaf.nu", body: "deep", prefix: "very/deep/dir" },
  ]);
  ok(new TextDecoder().decode(findTarMember(t, "very/deep/dir/leaf.nu")!) === "deep", "findTarMember: long (prefixed) path");
  ok(findTarMember(t, "leaf.nu") === null, "findTarMember: exact paths only");
}

// ── review fixes (PR #2736) ───────────────────────────────────────────
{
  // A line of thousands of </details> (or <details>) tags costs its length,
  // not its length squared.
  let t = performance.now();
  const many = renderMarkdown("<details>\nx " + "</details>".repeat(52000));
  ok(performance.now() - t < 3000, `52k closing tags render in linear time (${(performance.now() - t).toFixed(0)} ms)`);
  ok(many.split("</details>").length - 1 === 1, "only the one open details is closed; the rest stay text");
  t = performance.now();
  renderMarkdown("<details>".repeat(52000) + "<summary>s</summary>x");
  ok(performance.now() - t < 3000, `52k opening tags render in linear time (${(performance.now() - t).toFixed(0)} ms)`);
  has(renderMarkdown("<details open><summary>a</summary> text </details>"),
    "<details open>\n<summary>a</summary>\n<p>text</p>\n</details>", "open + summary + text + close on one line");

  // Words that fail a lookahead are consumed once (CSS property, TOML key,
  // C-family call): a long colon-free line is not quadratic.
  for (const [lang, line] of [["css", "a".repeat(1000)], ["toml", "a-".repeat(500)], ["js", "a-".repeat(500)]] as const) {
    const code = Array(130).fill(line).join("\n");
    const t0 = performance.now();
    highlight(code, lang);
    ok(performance.now() - t0 < 1500, `${lang}: 128 KiB of failing words highlights in linear time (${(performance.now() - t0).toFixed(0)} ms)`);
  }
  has(highlight("a { color: red; }", "css"), "<span class=hi>color</span>", "css property still coloured");
  has(highlight("margin: 10px;", "css"), "<span class=hn>10px</span>", "css number still coloured");
  has(highlight("a.b-c = 1", "toml"), "<span class=hi>a.b-c</span>", "toml dotted key still coloured");
  has(highlight("foo(1)", "js"), "<span class=hf>foo</span>", "js call still coloured");

  // Listing and lookup share one canonical path form.
  ok(normalizeRelPath("docs//./notes.txt/") === "docs/notes.txt", "normalize drops . and empty segments");
  ok(normalizeRelPath("/etc/passwd") === null && normalizeRelPath("./") === null, "normalize rejects absolute + empty");
  const t2 = tarMulti([
    { name: "docs//notes.txt", body: "one" },
    { name: "./docs/notes.txt", body: "second" },
    { name: "../evil", body: "x" },
    { name: "/abs", body: "x" },
  ]);
  const lf = listTarFiles(t2);
  ok(lf.length === 1 && lf[0].path === "docs/notes.txt", `duplicates listed once under the canonical path (got ${JSON.stringify(lf)})`);
  ok(lf[0].size === 6, "a duplicate is listed with the last copy's size");
  ok(new TextDecoder().decode(findTarMember(t2, "docs/notes.txt")!) === "second", "lookup returns the last copy (what unpack leaves)");
  ok(new TextDecoder().decode(findTarMember(t2, "docs//notes.txt")!) === "second", "a non-canonical request finds the canonical member");
  ok(findTarMember(t2, "../evil") === null, "unsafe paths are never found");
}

console.log(`\n==== ${pass} passed, ${fail} failed ====`);
process.exit(fail ? 1 : 0);
