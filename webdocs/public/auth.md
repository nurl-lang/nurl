# auth.md — NURL

How an AI agent gets credentials for NURL services, on behalf of a user.

## What needs no credentials

Almost everything. Use these without registering, signing in or sending
any key:

- **Docs:** https://nurl-lang.org (every page also as Markdown:
  `Accept: text/markdown`, or `/docs/<page>.md`; index at `/llms.txt`)
- **MCP server:** `https://play.nurl-lang.org/mcp` (Streamable HTTP) —
  compile NURL for every target, read the grammar, docs, stdlib and
  examples. Card: https://nurl-lang.org/.well-known/mcp/server-card.json
- **Compiler HTTP API:** https://play.nurl-lang.org/openapi.json
- **Package registry, read side:** search, browse and install packages —
  `https://reg.nurl-lang.org/api/v1/search?q=…`,
  `https://reg.nurl-lang.org/api/v1/catalog`, `nurlpkg install <name>`

The hosted services are public: never send secrets in source code you
compile there.

## What needs a token: publishing packages

Writing to the package registry (`https://reg.nurl-lang.org`) — publish,
yank, unyank, revoke, mint tokens — takes a registry **publish token** as
`Authorization: Bearer <token>`. There is no OAuth client registration and
no agent self-registration: a token always belongs to a human user's
GitHub account, and the user hands it to the agent.

### 1. The user signs in (once, in a browser)

Ask the user to open **https://reg.nurl-lang.org/login** and sign in with
GitHub (scope `read:user` only). The page then shows a publish token once.
It expires after 90 days.

Never ask the user to paste the token into the conversation. Ask them to
put it where your tools read it:

- the environment variable `NURL_TOKEN`, or
- `nurlpkg login`, which prompts for it without echo and stores it
  owner-only in `~/.nurl/credentials`.

`nurlpkg` reads `$NURL_TOKEN` first, then the stored credential.

### 2. Prefer a token limited to the packages you work on

With the user's full token, mint a narrower one for yourself:

```http
POST https://reg.nurl-lang.org/api/v1/token/new
Authorization: Bearer <full token>
Content-Type: application/json

{"name": "agent", "pkgs": ["my-package"], "ttl_days": 7}
```

The answer is `{"ok": true, "token": "…", "expires_at": <ms>, "pkgs": [...]}`.
A scoped token can publish only the listed packages (1–32 names) and
cannot mint further tokens. `ttl_days` is 1–365, default 90. This is the
same mechanism CI uses.

### 3. Use it

```bash
NURL_TOKEN=<token> nurlpkg publish
```

or `POST https://reg.nurl-lang.org/api/v1/publish` with the Bearer token,
the `X-Nurl-Package` and `X-Nurl-Version` headers, `X-Nurl-Deps` — the
package's registry dependencies as a JSON array of `{"name", "req"}`, e.g.
`[{"name":"json","req":"^0.3"}]`, or `[]` for none — and the `.tar.gz` as
the body. Leaving `X-Nurl-Deps` out records no dependencies, and a
published version cannot be changed afterwards. `nurlpkg publish` reads the
dependencies from `nurl.toml`, packs the tarball and sends that request for
you.

### 4. When you are done, revoke it

```http
POST https://reg.nurl-lang.org/api/v1/revoke
Authorization: Bearer <the token to revoke>
```

### Errors

| Answer | Meaning | What to do |
| --- | --- | --- |
| `401 unauthorized` | Token missing, unknown or expired | Ask the user to sign in again at /login |
| `403 token_scope` | Scoped token, package not in its list | Mint a token that lists the package |
| `403 scoped_token_cannot_mint` | Minting needs the full token | Mint with the user's full (unscoped) token |
| `429 rate_limited` | Too many requests | Wait `Retry-After` seconds |

The first account to publish a package name owns it; versions are
immutable once published.
