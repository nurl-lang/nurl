// A small, dependency-free, XSS-safe Markdown -> HTML renderer.
//
// Scope: the subset that package READMEs actually use -- ATX headings,
// fenced code blocks (syntax-highlighted; ```mermaid drawn as a diagram and
// ```svg shown as an image), blockquotes, unordered/ordered lists, GFM
// tables, horizontal rules, paragraphs, collapsible <details>/<summary>
// sections, and inline code / bold / italic / links.
// It is NOT a full CommonMark implementation; it is deliberately tiny and
// predictable.
//
// Security: this renders untrusted input (any package author's README), so
// every run of literal text is HTML-escaped, raw HTML in the source is
// never passed through (the one exception is the <details>/<summary> pair,
// which is recognised as structure and re-emitted as fixed tags, never
// copied), and link targets are restricted to a safe scheme allowlist (no
// javascript: / data:). SVG blocks become an <img> of a data: URL: an image
// runs no script and loads nothing.

import { highlight, languageFor, MAX_HIGHLIGHT_BYTES } from "./highlight.ts";

function esc(s: string): string {
  return s.replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]!));
}

// Validate a link target. `url` arrives already HTML-escaped, so attribute
// injection is impossible here; we only need to reject dangerous schemes.
// Allowed: http(s), mailto, and same-document / relative links.
function safeUrl(url: string): string | null {
  const u = url.trim();
  if (u === "") return null;
  // A scheme is letters/digits/+/-/. followed by ':'. If there is no scheme
  // before the path, it is a relative URL -- allow it.
  const scheme = u.match(/^([a-zA-Z][a-zA-Z0-9+.-]*):/);
  if (scheme) {
    const s = scheme[1].toLowerCase();
    if (s !== "http" && s !== "https" && s !== "mailto") return null;
  }
  return u;
}

// A Private-Use-Area codepoint that cannot appear in escaped README text,
// used as a collision-free placeholder for already-rendered code spans.
const SENTINEL = String.fromCharCode(0xe000);

// A URL rewriter for relative targets (e.g. a README's `docs/demo.png`):
// given a validated target, returns the URL to actually use. Default:
// identity. The package page passes one that points relative paths at the
// tarball-asset route so images and intra-package links resolve.
// `kind` says whether the target is an image source or a link: a package page
// sends images to the raw-asset route and links to the file viewer.
export type UrlResolver = (url: string, kind?: "img" | "link") => string;
const identity: UrlResolver = (u) => u;

// Inline formatting for a single run of text.
function inline(raw: string, resolve: UrlResolver = identity): string {
  let s = esc(raw);

  // Pull code spans out first so their contents are never re-processed by
  // the emphasis / link passes below.
  const codes: string[] = [];
  s = s.replace(/`([^`]+)`/g, (_m, c: string) => {
    codes.push(`<code>${c}</code>`);
    return `${SENTINEL}${codes.length - 1}${SENTINEL}`;
  });

  s = s.replace(/\*\*([^*\n]+)\*\*/g, "<strong>$1</strong>");
  s = s.replace(/__([^_\n]+)__/g, "<strong>$1</strong>");
  s = s.replace(/(^|[^*])\*([^*\n]+)\*/g, "$1<em>$2</em>");
  s = s.replace(/(^|[^_\w])_([^_\n]+)_/g, "$1<em>$2</em>");

  // Images first (`![alt](src)`) so the link pass below doesn't swallow the
  // inner `[alt](src)`. Relative `src` is resolved (e.g. to the tarball-asset
  // route); the scheme allowlist still rejects `javascript:` / `data:`.
  s = s.replace(/!\[([^\]]*)\]\(([^)\s]+)\)/g, (m, alt: string, url: string) => {
    const safe = safeUrl(url);
    return safe ? `<img src="${resolve(safe, "img")}" alt="${alt}" loading="lazy" />` : m;
  });

  s = s.replace(/\[([^\]]*)\]\(([^)\s]+)\)/g, (_m, text: string, url: string) => {
    const safe = safeUrl(url);
    return safe
      ? `<a href="${resolve(safe, "link")}" rel="noopener nofollow">${text}</a>`
      : `[${text}](${url})`;
  });

  const restore = new RegExp(`${SENTINEL}(\\d+)${SENTINEL}`, "g");
  s = s.replace(restore, (_m, n: string) => codes[+n]);
  return s;
}

// ── GFM table helpers ─────────────────────────────────────────────────

// Split a table row on unescaped `|`, dropping the optional leading/
// trailing pipe, and unescape `\|` inside each cell.
function splitRow(line: string): string[] {
  let t = line.trim();
  t = t.replace(/^\|/, "").replace(/\|$/, "");
  return t.split(/(?<!\\)\|/).map((c) => c.replace(/\\\|/g, "|").trim());
}

// A delimiter row is `---|:--:|--` style: each cell only `-`, `:`, spaces,
// with at least one `-`.
function isDelimRow(line: string): boolean {
  const t = line.trim().replace(/^\|/, "").replace(/\|$/, "");
  if (!t.includes("-")) return false;
  return t.split(/(?<!\\)\|/).every((c) => /^\s*:?-+:?\s*$/.test(c));
}

function renderTable(lines: string[], start: number, out: string[], resolve: UrlResolver = identity): number {
  out.push("<table>\n<thead>\n<tr>");
  for (const c of splitRow(lines[start])) out.push(`<th>${inline(c, resolve)}</th>`);
  out.push("</tr>\n</thead>\n<tbody>\n");
  let i = start + 2; // skip header + delimiter row
  while (i < lines.length && lines[i].includes("|") && lines[i].trim() !== "") {
    out.push("<tr>");
    for (const c of splitRow(lines[i])) out.push(`<td>${inline(c, resolve)}</td>`);
    out.push("</tr>\n");
    i++;
  }
  out.push("</tbody>\n</table>\n");
  return i - 1; // caller's loop does i++
}

// ── Code blocks ───────────────────────────────────────────────────────

// An SVG block: one marked svg, or an xml/html one whose content is an <svg>.
function isSvg(lang: string, code: string): boolean {
  let t = code.trim();
  if (!t) return false;
  if (lang === "svg") return true;
  if (lang !== "xml" && lang !== "html") return false;
  if (t.startsWith("<?xml")) t = t.slice(t.indexOf("?>") + 2).trim();
  return t.startsWith("<svg");
}

const MAX_SVG_BYTES = 512 * 1024;

function codeHead(label: string, what: string): string {
  return `<div class=codehead><span>${esc(label)}</span>` +
    `<button class="cbtn mmtoggle" type=button title="Show the ${what} or its source">Source</button>` +
    `<button class="cbtn mmsvg" type=button title="Download the ${what} as SVG">SVG</button>` +
    `<button class="cbtn mmcopy" type=button title="Copy the source">Copy</button></div>`;
}

// A mermaid diagram: drawn in the browser by mermaid.js (the page loads it
// only when one is present); until then, and without script, its source.
export function mermaidBlock(code: string): string {
  return `<div class="codewrap mmwrap" data-mm>${codeHead("mermaid", "diagram")}` +
    `<div class=mmd><div class=mmwait>drawing the diagram…</div></div>` +
    `<pre><code class="language-mermaid">${esc(code)}</code></pre></div>`;
}

// An SVG image: shown as an <img> of a data: URL, never inlined as markup.
export function svgBlock(code: string): string {
  const url = "data:image/svg+xml;charset=utf-8," + encodeURIComponent(code.trim());
  return `<div class="codewrap mmwrap svgwrap">${codeHead("svg", "image")}` +
    `<div class=mmd><img class=svgimg alt="SVG image" src="${esc(url)}"></div>` +
    `<pre><code class="language-svg">${esc(code)}</code></pre></div>`;
}

// One fenced block, by its info string's first word.
function codeBlock(info: string, code: string): string {
  const lang = (info.split(/[\s,{]/)[0] ?? "").toLowerCase();
  if (lang === "mermaid" && code.trim()) return mermaidBlock(code) + "\n";
  if (isSvg(lang, code) && code.length <= MAX_SVG_BYTES) return svgBlock(code) + "\n";
  const hl = languageFor(lang);
  const body = hl && code.length <= MAX_HIGHLIGHT_BYTES ? highlight(code, hl) : esc(code);
  return `<pre><code${lang ? ` class="language-${esc(lang)}"` : ""}>${body}</code></pre>\n`;
}

// ── <details> / <summary> ─────────────────────────────────────────────

const OPEN_DETAILS = /<details(?:\s+open)?\s*>/iy;
const SUMMARY = /<summary>.*?<\/summary>/iy;

// Split the <details>, <summary>…</summary> and </details> tags that open
// or close a line onto lines of their own (outside fenced code), so the
// block loop meets each as a whole line: `<details><summary>x</summary>`
// and `text</details>` are both common in READMEs.
function splitDetails(lines: string[]): string[] {
  const out: string[] = [];
  let fence: { ch: string; n: number } | null = null;
  for (const line of lines) {
    const f = line.match(/^\s*(`{3,}|~{3,})/);
    if (fence) {
      if (f && f[1][0] === fence.ch && f[1].length >= fence.n && line.trim() === f[1]) fence = null;
      out.push(line);
      continue;
    }
    if (f) { fence = { ch: f[1][0], n: f[1].length }; out.push(line); continue; }
    const t = line.trim();
    if (!/^<\/?(details|summary)\b|<\/details>$/i.test(t)) { out.push(line); continue; }
    // One pass each way, append-only (a line of thousands of tags must
    // cost its length, not its length squared): closing tags counted back
    // from the end, then opening tags read forward up to them.
    let end = t.length, closes = 0;
    for (;;) {
      let e = end;
      while (e > 0 && /\s/.test(t[e - 1])) e--;
      if (e >= 10 && t.slice(e - 10, e).toLowerCase() === "</details>") { end = e - 10; closes++; continue; }
      end = e;
      break;
    }
    let pos = 0;
    for (;;) {
      let m: RegExpExecArray | null = null;
      for (const re of [OPEN_DETAILS, SUMMARY]) {
        re.lastIndex = pos;
        m = re.exec(t);
        if (m && pos + m[0].length <= end) break;
        m = null;
      }
      if (!m) break;
      out.push(m[0]);
      pos += m[0].length;
      while (pos < end && /\s/.test(t[pos])) pos++;
    }
    if (pos < end) out.push(t.slice(pos, end));
    for (let k = 0; k < closes; k++) out.push("</details>");
  }
  return out;
}

// ── Block renderer ────────────────────────────────────────────────────

type Block = "p" | "ul" | "ol" | "bq" | null;

export function renderMarkdown(src: string, resolve: UrlResolver = identity): string {
  const lines = splitDetails(src.replace(/\r\n?/g, "\n").split("\n"));
  const out: string[] = [];
  let details = 0; // open <details> elements
  let open: Block = null;
  // Raw lines of the current paragraph / blockquote. Inline formatting is
  // applied to the JOINED text, so links and other spans that wrap across
  // source lines (`[text\n](url)`) are reassembled before parsing.
  let buf: string[] = [];

  const close = () => {
    if (open === "p") out.push(`<p>${inline(buf.join(" "), resolve)}</p>\n`);
    else if (open === "bq") out.push(`<blockquote>${inline(buf.join(" "), resolve)}</blockquote>\n`);
    else if (open === "ul") out.push("</ul>\n");
    else if (open === "ol") out.push("</ol>\n");
    buf = [];
    open = null;
  };
  // openTag is emitted immediately for list blocks; paragraph / blockquote
  // text is buffered and rendered on close(), so pass "" for those.
  const ensure = (b: Block, openTag: string) => {
    if (open !== b) { close(); if (openTag) out.push(openTag); open = b; }
  };

  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];

    // Fenced code block: ``` or ~~~, closed by a fence of the same
    // character at least as long. Content lines lose up to the opening
    // fence's own indentation.
    const fence = line.match(/^(\s*)(`{3,}|~{3,})(.*)$/);
    if (fence && !(fence[2][0] === "`" && fence[3].includes("`"))) {
      close();
      const indent = fence[1].length, ch = fence[2][0], n = fence[2].length;
      const closeRe = new RegExp(`^\\s*${ch === "`" ? "`" : "~"}{${n},}\\s*$`);
      i++;
      const code: string[] = [];
      while (i < lines.length && !closeRe.test(lines[i])) {
        const l = lines[i];
        const lead = l.match(/^ */)![0].length;
        code.push(l.slice(Math.min(lead, indent)));
        i++;
      }
      out.push(codeBlock(fence[3].trim(), code.join("\n")));
      continue; // i sits on the closing fence (or past end); loop ++ advances
    }

    // <details> / <summary> / </details>, each on a line of its own
    // (splitDetails put them there).
    const det = line.trim().match(/^<details(\s+open)?\s*>$/i);
    if (det) { close(); out.push(det[1] ? "<details open>\n" : "<details>\n"); details++; continue; }
    const sum = line.trim().match(/^<summary>(.*?)<\/summary>$/i);
    if (sum && details > 0) { close(); out.push(`<summary>${inline(sum[1], resolve)}</summary>\n`); continue; }
    if (/^<\/details>$/i.test(line.trim()) && details > 0) { close(); out.push("</details>\n"); details--; continue; }

    if (line.trim() === "") { close(); continue; }

    // ATX heading.
    const h = line.match(/^(#{1,6})\s+(.*?)\s*#*\s*$/);
    if (h) { close(); const n = h[1].length; out.push(`<h${n}>${inline(h[2], resolve)}</h${n}>\n`); continue; }

    // Horizontal rule.
    if (/^ {0,3}([-*_])\s*(\1\s*){2,}$/.test(line)) { close(); out.push("<hr />\n"); continue; }

    // Blockquote.
    const bq = line.match(/^>\s?(.*)$/);
    if (bq) { ensure("bq", ""); buf.push(bq[1]); continue; }

    // GFM table (current line has a pipe, next line is a delimiter row).
    if (line.includes("|") && i + 1 < lines.length && isDelimRow(lines[i + 1])) {
      close();
      i = renderTable(lines, i, out, resolve);
      continue;
    }

    // Unordered list item.
    const ul = line.match(/^\s*[-*+]\s+(.*)$/);
    if (ul) { ensure("ul", "<ul>\n"); out.push(`<li>${inline(ul[1], resolve)}</li>\n`); continue; }

    // Ordered list item.
    const ol = line.match(/^\s*\d+\.\s+(.*)$/);
    if (ol) { ensure("ol", "<ol>\n"); out.push(`<li>${inline(ol[1], resolve)}</li>\n`); continue; }

    // Paragraph (consecutive plain lines join with a space, then inline).
    ensure("p", "");
    buf.push(line.trim());
  }

  close();
  while (details-- > 0) out.push("</details>\n");
  return out.join("");
}
