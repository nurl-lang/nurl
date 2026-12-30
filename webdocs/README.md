# webdocs

The site https://nurl-lang.org: the homepage and the documentation pages, built
with [Fumadocs](https://fumadocs.dev) on Next.js as a static export, and served
by a Cloudflare Worker.

```bash
pnpm install
pnpm dev             # http://localhost:3000
pnpm build           # the static site, in out/
pnpm types:check
```

`pnpm build` needs a git checkout with the `origin` remote: it reads the version
and the commit from git, and the benchmark results from the `bench-data` branch.

## Layout

| Path | What |
| --- | --- |
| `content/docs/*.mdx` | The documentation pages; `meta.json` is their order in the sidebar |
| `app/(home)`, `lib/home-content.ts` | The homepage and its text |
| `app/docs` | The layout of a documentation page |
| `components/formal-explorer.tsx`, `scripts/gen-formal-data.mjs` | The proof explorer, and the script that reads its data from `formal/` and `tools/fuzz/holes/` |
| `lib/link-preview.ts`, `components/og-cards.tsx`, `app/og` | What a shared link shows: the Open Graph tags, and the pictures drawn at build time. The playground (`nurlapi/static/*.html`) and the registry (`registry/src/index.ts`) use `/og/playground.png` and `/og/registry.png` from here; `scripts/check-link-previews.mjs` checks all three after a build |
| `app/api/search/route.ts` | The search index |
| `lib/source.ts` | Where Fumadocs finds the pages |
| `source.config.ts` | Fumadocs MDX options, such as the front matter schema |
| `worker/index.ts`, `wrangler.jsonc` | The Cloudflare Worker |

Every `nurl` code block of the pages in `WEBDOCS_PAGES`
(`tools/check_doc_examples.py`) is compiled in CI:
[`docs/TOOLING.md`](../docs/TOOLING.md#documentation-examples). A new page is
added to that list.

## Diagrams

Write a diagram as a fenced code block with the language `mermaid` in any
`content/docs/*.mdx` page:

````md
```mermaid
flowchart LR
  A["source (.nu)"] --> B[nurlc] --> C["LLVM IR"]
```
````

`lib/remark-mermaid.ts` turns the fence into `<Mermaid chart="..." />`
(`components/mermaid.tsx`), which renders it to SVG in the browser with the
`mermaid` package, in the light or dark theme the site shows. The package is
loaded only on pages that contain a diagram. Flowcharts use the dagre layout.
The Markdown twins and `/llms-full.txt` keep the fence as written. A diagram
with a syntax error shows the parser message and its source in place of the
SVG, so check new diagrams with `pnpm dev`. Use the diagram types GitHub
also renders (`flowchart`, `sequenceDiagram`, `stateDiagram-v2`,
`classDiagram`, `erDiagram`), quote labels that contain punctuation
(`A["text (x)"]`), and leave out HTML labels and `click`: the renderer runs
with `securityLevel: 'strict'`.

## For agents

nurl-lang.org is built to be read by AI agents as well as people (Cloudflare's
Agent Readiness checks, https://isitagentready.com):

| URL | Source | What |
| --- | --- | --- |
| `/robots.txt` | `public/robots.txt` | Every crawler allowed; `Content-Signal` search, ai-input and ai-train all `yes`; points at the sitemap |
| `/sitemap.xml` | `app/sitemap.ts` | The homepage and every docs page |
| `/llms.txt`, `/llms-full.txt` | `app/llms*.txt`, `lib/agents.ts` | The docs index (Markdown links) and every page in one file |
| `Accept: text/markdown`, `/docs/<page>.md` | `worker/index.ts` | Every page's Markdown twin; `/` → `/index.md` (`app/index.md`, `lib/agents.ts`) |
| `/.well-known/api-catalog` | `app/.well-known/api-catalog` | RFC 9727 catalog of the playground API, the MCP server and the registry API |
| `/.well-known/mcp/server-card.json` | `app/.well-known/mcp/…` | MCP Server Card for `https://play.nurl-lang.org/mcp` |
| `/.well-known/agent-skills/index.json` | `app/.well-known/agent-skills/…` | Agent Skills index; the skill itself is `public/.well-known/agent-skills/nurl/SKILL.md` (digest computed at build) |
| `/.well-known/ard.json`, `/.well-known/ai-catalog.json` | `app/.well-known/ard.json`, `lib/ard.ts` | Agentic Resource Discovery / AI Catalog entries: MCP server, skill, OpenAPI, docs, registry |
| `/auth.md` | `public/auth.md` | What needs no credentials, and how an agent gets a registry publish token |
| WebMCP tools | `lib/webmcp.ts` (inlined by `app/layout.tsx`) | `search_nurl_docs`, `read_nurl_doc`, `list_nurl_docs`, `get_nurl_toolchain_setup` for in-browser agents |

The Worker (`worker/index.ts`) runs only for the paths in `wrangler.jsonc`'s
`assets.run_worker_first`; everything else is served straight from the
static export. To try it locally: `pnpm build && npx wrangler dev`, then
`curl -H 'Accept: text/markdown' localhost:8787/`.
