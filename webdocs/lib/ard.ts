// Agentic Resource Discovery (https://agenticresourcediscovery.org/spec/,
// ARD v0.91) and its predecessor, the AI Catalog (https://ai-catalog.io/,
// specVersion 0.9): one document listing the agent-usable resources of the
// NURL project, served at /.well-known/ard.json (ARD's path) and
// /.well-known/ai-catalog.json (AI Catalog's), linked as rel="ard" from
// the homepage and as `Agentmap:` from robots.txt.
import { mcpUrl, playgroundUrl, registryUrl, repoUrl, siteUrl } from './shared';

const publisher = 'nurl-lang.org';
const urn = (name: string, kind: string) => `urn:air:${publisher}:${name}:${kind}`;

export function aiCatalog() {
  return {
    specVersion: '0.9',
    host: {
      displayName: 'The NURL Project',
      identifier: publisher,
      documentationUrl: `${siteUrl}/docs`,
      logoUrl: `${siteUrl}/graphics/nurl1c.svg`,
    },
    entries: [
      {
        identifier: urn('nurl', 'mcp'),
        displayName: 'NURL language toolchain (MCP server)',
        type: 'application/mcp-server-card+json',
        url: `${siteUrl}/.well-known/mcp/server-card.json`,
        description: `Hosted MCP server at ${mcpUrl}, no authentication: compiles NURL to Linux, Windows, macOS, WebAssembly, RISC-V/ARM64 and unikernel binaries, and reads the grammar, docs, changelog, stdlib, examples and compiler tests.`,
        capabilities: ['nurl_build_native', 'nurl_build_wasm', 'nurl_build_windows', 'nurl_build_macos', 'nurl_build_target', 'nurl_build_unikernel', 'nurl_docs', 'nurl_api', 'nurl_grep'],
        representativeQueries: [
          'compile this NURL program to a Linux binary',
          'build NURL source to WebAssembly',
          'what does the NURL standard library offer for HTTP',
          'cross-compile a NURL program for RISC-V',
        ],
        tags: ['nurl', 'compiler', 'programming-language', 'llvm'],
      },
      {
        identifier: urn('nurl', 'skill'),
        displayName: 'Writing NURL',
        type: 'application/agent-skills+md',
        url: `${siteUrl}/.well-known/agent-skills/nurl/SKILL.md`,
        description: 'Agent skill: how to write, check and build programs in NURL, a compiled prefix-notation language (.nu files).',
        representativeQueries: [
          'write a NURL program',
          'fix this NURL compile error',
          'how do I write a function in NURL',
        ],
        tags: ['nurl', 'skill'],
      },
      {
        identifier: urn('compiler-api', 'openapi'),
        displayName: 'NURL compiler HTTP API',
        type: 'application/vnd.oai.openapi+json',
        url: `${playgroundUrl}/openapi.json`,
        description: 'OpenAPI 3.1 description of the playground build service: the same compile endpoints as the MCP server over plain HTTP, no authentication.',
        representativeQueries: [
          'HTTP API to compile NURL source',
          'build a Windows exe from NURL over REST',
        ],
        tags: ['nurl', 'api', 'openapi'],
      },
      {
        identifier: urn('docs', 'llms'),
        displayName: 'NURL documentation (llms.txt)',
        type: 'text/markdown',
        url: `${siteUrl}/llms.txt`,
        description: `Index of the NURL docs as Markdown links; every page in one file at ${siteUrl}/llms-full.txt.`,
        representativeQueries: [
          'NURL language reference',
          'NURL syntax cheat sheet',
          'how does memory ownership work in NURL',
        ],
        tags: ['nurl', 'documentation'],
      },
      {
        identifier: urn('registry', 'catalog'),
        displayName: 'NURL package registry',
        type: 'application/json',
        url: `${registryUrl}/api/v1/catalog`,
        description: `Catalog of NURL packages as JSON; search at ${registryUrl}/api/v1/search?q=…, browse at ${registryUrl}. Publishing needs a token: ${siteUrl}/auth.md.`,
        representativeQueries: [
          'find a NURL package for JSON parsing',
          'which NURL packages exist for machine learning',
        ],
        tags: ['nurl', 'packages', 'registry'],
      },
    ],
    metadata: { repository: repoUrl },
  };
}
