// WebMCP (https://webmachinelearning.github.io/webmcp/): tools an AI agent
// running in the visitor's browser can call on any nurl-lang.org page.
// Read-only and same-origin: they read the Markdown the site already
// serves (/llms.txt, /llms-full.txt, /docs/<page>.md); building NURL
// stays with the MCP server (play.nurl-lang.org/mcp), whose HTTP API does
// not take cross-origin calls from a page.
//
// Plain JavaScript, inlined in every page by app/layout.tsx, so it runs
// before hydration, needs no bundle chunk, and a scanner reading the HTML
// sees the registration. A browser without `document.modelContext` (or the
// older `navigator.modelContext`) skips it.
import { mcpUrl, playgroundUrl, registryUrl, siteUrl } from './shared';

const setup = {
  mcp_server: {
    url: mcpUrl,
    transport: 'streamable-http',
    auth: 'none',
    claude_code: `claude mcp add --transport http nurl ${mcpUrl}`,
    card: `${siteUrl}/.well-known/mcp/server-card.json`,
  },
  http_api: { openapi: `${playgroundUrl}/openapi.json`, swagger_ui: `${playgroundUrl}/docs` },
  agent_skill: `${siteUrl}/.well-known/agent-skills/nurl/SKILL.md`,
  docs: { index: `${siteUrl}/llms.txt`, all_in_one: `${siteUrl}/llms-full.txt` },
  install: {
    linux_freebsd: `curl -fsSL ${siteUrl}/install.sh | sh`,
    windows: `irm ${siteUrl}/install.ps1 | iex`,
    macos: `build from source: ${siteUrl}/docs/install.md`,
  },
  registry: registryUrl,
  playground: playgroundUrl,
};

export const webmcpScript = `(() => {
  const ctx = (typeof document !== 'undefined' && document.modelContext) ||
    (typeof navigator !== 'undefined' && navigator.modelContext);
  if (!ctx || typeof ctx.registerTool !== 'function') return;

  const SETUP = ${JSON.stringify(setup)};

  const text = async (path) => {
    const res = await fetch(path, { headers: { Accept: 'text/markdown, text/plain' } });
    if (!res.ok) throw Object.assign(new Error(path + ': HTTP ' + res.status), { status: res.status });
    return res.text();
  };

  // A query is whitespace-separated tokens. A word (two or more
  // characters) matches anywhere, case-insensitively, so "match" finds
  // "matching". A short token — one character, or symbols only — is NURL
  // syntax: a type keyword (i, s, Z), an operator (^^, ->, ?), so it
  // matches only standing alone, case-sensitively.
  const escapeRe = (t) => t.replace(/[.*+?^\${}()|[\\]\\\\]/g, '\\\\$&');
  const matcher = (raw) => {
    const word = raw.replace(/^[^\\p{L}\\p{N}_]+|[^\\p{L}\\p{N}_]+$/gu, '');
    if (word.length > 1) return new RegExp(escapeRe(word), 'giu');
    return new RegExp('(?<![\\\\p{L}\\\\p{N}_])' + escapeRe(raw) + '(?![\\\\p{L}\\\\p{N}_])', 'gu');
  };
  const count = (re, s, cap) => {
    re.lastIndex = 0;
    let n = 0, first = -1, m;
    while (n < cap && (m = re.exec(s))) {
      if (first < 0) first = m.index;
      n++;
      if (m[0] === '') re.lastIndex++;
    }
    return { n, first };
  };

  let pages;
  const loadPages = async () => {
    if (pages) return pages;
    const all = await text('/llms-full.txt');
    const heads = [...all.matchAll(/^# (.+) \\((\\/docs[^)]*)\\)$/gm)];
    pages = heads.map((m, i) => ({
      title: m[1],
      path: m[2],
      body: all.slice(m.index + m[0].length, i + 1 < heads.length ? heads[i + 1].index : all.length),
    }));
    return pages;
  };

  const docPath = (input) => {
    let p = String(input || '').trim();
    try { p = new URL(p, location.origin).pathname; } catch {}
    p = p.replace(/\\.md$/, '').replace(/\\/+$/, '');
    if (!p.startsWith('/docs')) p = '/docs/' + p.replace(/^\\/+/, '');
    return p.replace(/\\/+$/, '') || '/docs';
  };

  const tools = [
    {
      name: 'search_nurl_docs',
      description: 'Search the NURL programming language documentation (syntax, standard library, memory model, tooling, platforms). Returns the best-matching pages with an excerpt and the Markdown URL to read in full with read_nurl_doc.',
      inputSchema: {
        type: 'object',
        properties: {
          query: { type: 'string', description: 'Words to look for, e.g. "pattern matching" or "http server"' },
          limit: { type: 'integer', minimum: 1, maximum: 20, description: 'Most results to return (default 5)' },
        },
        required: ['query'],
      },
      annotations: { readOnlyHint: true },
      async execute({ query, limit }) {
        const res = String(query || '').trim().split(/\\s+/).filter(Boolean).map(matcher);
        if (!res.length) return { error: 'empty query' };
        const scored = (await loadPages()).map((page) => {
          let score = 0, first = -1;
          for (const re of res) {
            score += 10 * Math.min(count(re, page.title, 1).n, 1);
            const hit = count(re, page.body, 50);
            score += hit.n;
            if (first < 0) first = hit.first;
          }
          return { page, score, first };
        }).filter((r) => r.score > 0).sort((a, b) => b.score - a.score);
        return {
          results: scored.slice(0, Math.min(Math.max(Number(limit) || 5, 1), 20)).map(({ page, score, first }) => {
            const at = Math.max(0, first);
            return {
              title: page.title,
              url: location.origin + page.path,
              markdown_url: location.origin + page.path + '.md',
              score,
              excerpt: page.body.slice(Math.max(0, at - 120), at + 280).replace(/\\s+/g, ' ').trim(),
            };
          }),
        };
      },
    },
    {
      name: 'read_nurl_doc',
      description: 'Read one page of the NURL documentation as Markdown. Accepts a docs path or slug ("/docs/cheat-sheet", "cheat-sheet") or a full nurl-lang.org URL. Start with "cheat-sheet" for the whole syntax on one page, or "common-pitfalls" before writing NURL.',
      inputSchema: {
        type: 'object',
        properties: { page: { type: 'string', description: 'Docs path, slug or URL' } },
        required: ['page'],
      },
      annotations: { readOnlyHint: true },
      async execute({ page }) {
        const path = docPath(page);
        try {
          return { url: location.origin + path, markdown: await text(path + '.md') };
        } catch (e) {
          if (e.status === 404) return { error: 'No docs page at ' + path + '; list_nurl_docs lists them all.' };
          // Anything else (5xx, rate limit, network) is not a missing page:
          // say what happened and that a retry may succeed.
          return {
            error: e.status ? 'HTTP ' + e.status + ' reading ' + path + '.md' : 'Network error reading ' + path + '.md: ' + e.message,
            status: e.status || null,
            retryable: !e.status || e.status === 429 || e.status >= 500,
          };
        }
      },
    },
    {
      name: 'list_nurl_docs',
      description: 'List every page of the NURL documentation by section, with a one-line description and Markdown URL (the site\\'s llms.txt).',
      inputSchema: { type: 'object', properties: {} },
      annotations: { readOnlyHint: true },
      async execute() {
        return { markdown: await text('/llms.txt') };
      },
    },
    {
      name: 'get_nurl_toolchain_setup',
      description: 'How to compile NURL: the hosted MCP server (build for Linux, Windows, macOS, WebAssembly, RISC-V/ARM64, unikernels without a local toolchain), its HTTP API, the agent skill for writing NURL, and the install commands for a local toolchain.',
      inputSchema: { type: 'object', properties: {} },
      annotations: { readOnlyHint: true },
      async execute() {
        return SETUP;
      },
    },
  ];

  for (const tool of tools) {
    try {
      Promise.resolve(ctx.registerTool(tool))
        .catch((e) => console.warn('WebMCP: registering ' + tool.name + ' failed', e));
    } catch (e) {
      console.warn('WebMCP: registering ' + tool.name + ' failed', e);
    }
  }
})();`;
