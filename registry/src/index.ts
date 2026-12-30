// registry/src/index.ts — NURL package registry (Cloudflare Worker).
//
// Read path (static, cacheable):
//   GET  /index/<name>.json            → R2 object index/<name>.json
//   GET  /pkgs/<name>/<file>.tar.gz    → R2 object pkgs/<name>/<file>.tar.gz
//
// Write path (authenticated):
//   POST /api/v1/publish               → Bearer token; X-Nurl-Package /
//        X-Nurl-Version headers; body = .tar.gz. The server recomputes the
//        SHA-256 (never trusts a client digest), enforces first-publisher
//        name ownership + version immutability by reserving the version in
//        D1 first (atomically, so a concurrent loser writes nothing), then
//        writes the tarball + the updated index to R2 and commits.
//
// Auth bootstrap (GitHub OAuth):
//   GET  /login                        → redirect to GitHub authorize
//   GET  /auth/callback?code=...       → exchange, upsert user, mint a
//        registry token (shown once; only its peppered SHA-256 is stored)
//
// This implements exactly the wire contract the NURL client already drives
// (see stdlib/ext/pkg_fetch.nu + pkg_publish.nu and the round-trip proven
// against a static python registry). It runs locally under `wrangler dev`
// (miniflare simulates R2 + D1) — no Cloudflare account needed to test.

import { renderMarkdown, mermaidBlock, type UrlResolver } from "./markdown.ts";
import { highlightLines, languageForPath, HIGHLIGHT_CSS } from "./highlight.ts";
import { findReadmeInTar, manifestKeyInTar, findTarMember, joinRelPath, extractFile, extractManifestDescription, normalizeRelPath, listTarFiles, listTarSrcModules, extractPackageSymbols, descriptionInTar, symbolsInTar, gunzipBounded, countTarEntries, ArchiveTooLarge, MAX_TAR_ENTRIES } from "./readme.ts";
import { renderNurldoc, symbolsIndex } from "./nurldoc.ts";
import { SPONSOR_LOGOS } from "./sponsors.ts";

export interface Env {
  REG_BUCKET: R2Bucket;
  REG_DB: D1Database;
  GITHUB_CLIENT_ID: string;
  GITHUB_CLIENT_SECRET: string; // wrangler secret
  TOKEN_PEPPER: string;         // wrangler secret
  REGISTRY_URL: string;         // public base, e.g. https://reg.nurl-lang.org
  REG_SIGN_KEY?: string;        // wrangler secret: base64 Ed25519 seed (32B) —
                                // signs every published tarball (minisign legacy
                                // 'Ed' mode). Unset ⇒ publishes stay unsigned.
  REG_SIGN_KEYID?: string;      // 16 hex chars: the minisign keyid embedded in
                                // signatures. MUST equal the keyid inside the
                                // public key the clients pin (bytes 2..10 of its
                                // base64 payload). Unset ⇒ the production keyid.
  RL_PUBLISH_PER_HOUR?: string; // rate-limit overrides (numbers as strings;
  RL_MINT_PER_HOUR?: string;    //  defaults 30 / 10 / 120 / 10). Mostly for
  RL_SEARCH_PER_MIN?: string;   //  the local test harness — production runs
  RL_TOKEN_NEW_PER_HOUR?: string; // on the defaults.
}

const NAME_RE = /^[a-z0-9](?:[a-z0-9_-]{0,63})$/;
const VERSION_RE = /^\d+\.\d+\.\d+(?:[-+][0-9A-Za-z.\-]+)*$/;
// A publish reservation older than this is a dead worker's (no commit, no
// rollback); the same publisher may reclaim it. Far past any real publish.
const STALE_RESERVATION_MS = 15 * 60_000;

function json(body: unknown, status = 200, extra: Record<string, string> = {}): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json", ...extra },
  });
}

function toHex(buf: ArrayBuffer): string {
  return [...new Uint8Array(buf)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

async function sha256Hex(data: ArrayBuffer | string): Promise<string> {
  const buf = typeof data === "string" ? new TextEncoder().encode(data) : data;
  return toHex(await crypto.subtle.digest("SHA-256", buf));
}

// ── Package signing (minisign legacy 'Ed' mode) ──────────────────────
// The registry holds a project Ed25519 key and signs every tarball with it.
// nurlpkg pins the matching public key and verifies with its pure-NURL
// minisign implementation, so a compromised R2/CDN can't swap in bad bytes.
//
// We use minisign's LEGACY signature (algorithm 'Ed'): a raw Ed25519
// signature over the tarball bytes — no BLAKE2b prehash — because Web Crypto
// exposes Ed25519 but not BLAKE2b. The pure-NURL verifier supports both.

// keyid = 8 bytes embedded in the .minisig; clients check it equals the keyid
// inside the public key they pin, so it must match bytes 2..10 of that key's
// base64 payload. Default = the production key's keyid
// (pub RWTGgah04Ft7n6+UNxc/MKT4eMViHBo4DLgKryJVbv9ZwedeQWpmmPq5); override
// with env.REG_SIGN_KEYID (16 hex chars) when signing with a different key
// (self-hosted registries, the local test harness).
const DEFAULT_SIGN_KEYID = new Uint8Array([0xc6, 0x81, 0xa8, 0x74, 0xe0, 0x5b, 0x7b, 0x9f]);

function signKeyid(env: Env): Uint8Array {
  const hex = env.REG_SIGN_KEYID;
  if (!hex) return DEFAULT_SIGN_KEYID;
  if (!/^[0-9a-fA-F]{16}$/.test(hex)) throw new Error("REG_SIGN_KEYID must be 16 hex chars (8 bytes)");
  const out = new Uint8Array(8);
  for (let i = 0; i < 8; i++) out[i] = parseInt(hex.slice(i * 2, i * 2 + 2), 16);
  return out;
}

// PKCS#8 wrapper for a bare Ed25519 seed: SEQUENCE header + OID + the 32-byte
// seed as an OCTET STRING. Lets crypto.subtle.importKey ingest a raw seed.
const PKCS8_ED25519_PREFIX = new Uint8Array([
  0x30, 0x2e, 0x02, 0x01, 0x00, 0x30, 0x05, 0x06, 0x03, 0x2b, 0x65, 0x70,
  0x04, 0x22, 0x04, 0x20,
]);

function b64ToBytes(b64: string): Uint8Array {
  const bin = atob(b64);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

function bytesToB64(bytes: Uint8Array): string {
  let bin = "";
  for (let i = 0; i < bytes.length; i++) bin += String.fromCharCode(bytes[i]);
  return btoa(bin);
}

// Produce the .minisig text signing `body` with the given base64 Ed25519 seed.
async function signTarball(seedB64: string, keyid: Uint8Array, body: ArrayBuffer): Promise<string> {
  const seed = b64ToBytes(seedB64);
  if (seed.length !== 32) throw new Error("REG_SIGN_KEY must be a 32-byte Ed25519 seed");
  const pkcs8 = new Uint8Array(PKCS8_ED25519_PREFIX.length + 32);
  pkcs8.set(PKCS8_ED25519_PREFIX);
  pkcs8.set(seed, PKCS8_ED25519_PREFIX.length);
  const key = await crypto.subtle.importKey("pkcs8", pkcs8, { name: "Ed25519" }, false, ["sign"]);
  const sig = new Uint8Array(await crypto.subtle.sign("Ed25519", key, body)); // raw msg
  // signature line 2 = base64( 'Ed' | keyid(8) | sig(64) )
  const line = new Uint8Array(2 + 8 + 64);
  line[0] = 0x45; // 'E'
  line[1] = 0x64; // 'd'  → legacy raw-Ed25519 mode
  line.set(keyid, 2);
  line.set(sig, 10);
  return `untrusted comment: nurl registry signature\n${bytesToB64(line)}\n`;
}

// token_hash = sha256(pepper || token), hex. The pepper is a Worker secret
// so a D1 dump alone can't be brute-forced into live tokens.
function hashToken(token: string, pepper: string): Promise<string> {
  return sha256Hex(pepper + token);
}

function randomToken(): string {
  const b = new Uint8Array(32);
  crypto.getRandomValues(b);
  return [...b].map((x) => x.toString(16).padStart(2, "0")).join("");
}

interface UserRow {
  id: number;
  github_id: number;
  login: string;
  // Per-token package scope: null ⇒ the token may act on every package the
  // user owns; else only on the listed names. Set at token mint, immutable.
  tokenPkgs: string[] | null;
}

// Resolve the Bearer token to a user, or null. Enforces token expiry;
// bumps last_used_at.
async function userFromAuth(req: Request, env: Env): Promise<UserRow | null> {
  const auth = req.headers.get("authorization") ?? "";
  const m = auth.match(/^Bearer\s+(.+)$/i);
  if (!m) return null;
  const hash = await hashToken(m[1].trim(), env.TOKEN_PEPPER);
  const row = await env.REG_DB.prepare(
    `SELECT u.id AS id, u.github_id AS github_id, u.login AS login,
            t.id AS tid, t.expires_at AS expires_at, t.pkgs AS pkgs
       FROM tokens t JOIN users u ON u.id = t.user_id
      WHERE t.token_hash = ?`,
  ).bind(hash).first<UserRow & { tid: number; expires_at: number | null; pkgs: string | null }>();
  if (!row) return null;
  if (row.expires_at !== null && row.expires_at < Date.now()) return null; // expired
  await env.REG_DB.prepare(`UPDATE tokens SET last_used_at = ? WHERE id = ?`)
    .bind(Date.now(), row.tid).run();
  const tokenPkgs = row.pkgs ? row.pkgs.split(",").filter((s) => s.length > 0) : null;
  return { id: row.id, github_id: row.github_id, login: row.login, tokenPkgs };
}

// ── Rate limiting (D1 fixed window) ───────────────────────────────────
// One upsert per checked request: reset the window if it has lapsed, else
// increment, and read the count back. Returns true when the request is
// within the limit. Keys are per-user for authenticated writes and per-IP
// for anonymous endpoints.
async function rateLimit(env: Env, key: string, limit: number, windowMs: number): Promise<boolean> {
  const now = Date.now();
  const row = await env.REG_DB.prepare(
    `INSERT INTO rate_limits (key, window_start, count) VALUES (?1, ?2, 1)
     ON CONFLICT(key) DO UPDATE SET
       count        = CASE WHEN window_start <= ?2 - ?3 THEN 1 ELSE count + 1 END,
       window_start = CASE WHEN window_start <= ?2 - ?3 THEN ?2 ELSE window_start END
     RETURNING count`,
  ).bind(key, now, windowMs).first<{ count: number }>();
  return (row?.count ?? 1) <= limit;
}

function rlNum(v: string | undefined, dflt: number): number {
  const n = v ? parseInt(v, 10) : NaN;
  return Number.isFinite(n) && n > 0 ? n : dflt;
}

function clientIp(req: Request): string {
  return req.headers.get("cf-connecting-ip") ?? "unknown";
}

interface IndexDep { name: string; req: string; }
interface IndexVersion { version: string; checksum: string; yanked: boolean; deps: IndexDep[]; }
interface PackageIndex { name: string; versions: IndexVersion[]; }

async function readIndex(env: Env, name: string): Promise<PackageIndex> {
  const obj = await env.REG_BUCKET.get(`index/${name}.json`);
  if (!obj) return { name, versions: [] };
  return JSON.parse(await obj.text()) as PackageIndex;
}

// Read-modify-write of index/<name>.json as a compare-and-swap on the R2
// etag (create-only when absent), retried on a lost race, so concurrent
// publishes / yanks of one package never drop each other's entry.
async function updateIndex(env: Env, name: string, edit: (idx: PackageIndex) => void): Promise<void> {
  const key = `index/${name}.json`;
  for (let attempt = 0; attempt < 16; attempt++) {
    const obj = await env.REG_BUCKET.get(key);
    const idx: PackageIndex = obj ? JSON.parse(await obj.text()) : { name, versions: [] };
    edit(idx);
    const put = await env.REG_BUCKET.put(key, JSON.stringify(idx), {
      onlyIf: obj ? { etagMatches: obj.etag } : { etagDoesNotMatch: "*" },
    });
    if (put) return;
  }
  throw new Error("index_contended");
}

// Optional X-Nurl-Deps: JSON array of { name, req }. Lets transitive
// registry resolution work; defaults to [] when the client omits it.
function parseDeps(req: Request): IndexDep[] {
  const raw = req.headers.get("x-nurl-deps");
  if (!raw) return [];
  try {
    const arr = JSON.parse(raw);
    if (!Array.isArray(arr)) return [];
    return arr
      .filter((d) => d && typeof d.name === "string" && typeof d.req === "string")
      .map((d) => ({ name: d.name, req: d.req }));
  } catch {
    return [];
  }
}

async function serveR2(env: Env, key: string, contentType: string): Promise<Response> {
  const obj = await env.REG_BUCKET.get(key);
  if (!obj) return json({ error: "not_found" }, 404);
  const headers = new Headers();
  headers.set("content-type", contentType);
  headers.set("etag", obj.httpEtag);
  // Tarballs are content-addressed + immutable; index is small + mutable.
  headers.set("cache-control", key.startsWith("pkgs/") ? "public, max-age=31536000, immutable" : "public, max-age=60");
  return new Response(obj.body, { headers });
}

// Image MIME types we serve from package tarballs (README assets). Limiting
// to images keeps the asset route from doubling as a general file host.
const ASSET_MIME: Record<string, string> = {
  png: "image/png", jpg: "image/jpeg", jpeg: "image/jpeg", gif: "image/gif",
  webp: "image/webp", svg: "image/svg+xml", ico: "image/x-icon",
  bmp: "image/bmp", avif: "image/avif",
};

// GET /files/<name>/<version>/<relpath> — extract a README-referenced image
// straight from the published tarball. Version-pinned, so immutable-cacheable.
async function handleFile(env: Env, name: string, version: string, rel: string): Promise<Response> {
  if (!NAME_RE.test(name) || !VERSION_RE.test(version)) return json({ error: "bad_path" }, 400);
  const safe = normalizeRelPath(rel);
  if (!safe) return json({ error: "bad_path" }, 400);
  const ext = safe.includes(".") ? safe.split(".").pop()!.toLowerCase() : "";
  const mime = ASSET_MIME[ext];
  if (!mime) return json({ error: "unsupported_type" }, 415);
  let data: Uint8Array | null = null;
  try { data = await extractFile(env.REG_BUCKET, name, version, safe); }
  catch { return json({ error: "extract_failed" }, 500); }
  if (!data) return json({ error: "not_found" }, 404);
  const headers = new Headers();
  headers.set("content-type", mime);
  headers.set("cache-control", "public, max-age=31536000, immutable");
  headers.set("x-content-type-options", "nosniff");
  // Neutralise any script an SVG might carry, even on direct navigation.
  headers.set("content-security-policy", "default-src 'none'; style-src 'unsafe-inline'; sandbox");
  return new Response(data, { headers });
}

// ── Name hygiene (typosquat + reserved) ───────────────────────────────
// Toolchain binaries, stdlib roots, and this Worker's own route segments —
// claiming any of these as a package name is confusing at best and an
// attack surface at worst.
const RESERVED_NAMES = new Set([
  "nurl", "nurlc", "nurlpkg", "nurlfmt", "nurldoc", "nurlapi", "nurl-lsp",
  "std", "stdlib", "core", "ext", "deps", "test", "tests", "bench",
  "api", "admin", "index", "files", "pkgs", "packages", "login", "auth",
  "search", "stats", "www",
]);

// Normalised form for lookalike detection: separators dropped, common
// digit↔letter homoglyphs folded. "imag3" and "im-age" both normalise
// to "image".
function squatNormalize(name: string): string {
  const homo: Record<string, string> = { "0": "o", "1": "l", "3": "e", "4": "a", "5": "s", "7": "t" };
  let out = "";
  for (const c of name) {
    if (c === "-" || c === "_") continue;
    out += homo[c] ?? c;
  }
  return out;
}

function levenshtein(a: string, b: string): number {
  if (a === b) return 0;
  const m = a.length, n = b.length;
  let prev = Array.from({ length: n + 1 }, (_, j) => j);
  for (let i = 1; i <= m; i++) {
    const cur = [i];
    for (let j = 1; j <= n; j++) {
      cur[j] = Math.min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1));
    }
    prev = cur;
  }
  return prev[n];
}

// A NEW package name is rejected when it is reserved, or when it is a
// lookalike of an existing package owned by SOMEONE ELSE (normalised-equal,
// or raw edit distance ≤ 1). The owner of `http` may publish `http2`;
// a stranger may not publish `htttp`.
async function newNameRejection(env: Env, name: string, userId: number): Promise<string | null> {
  if (RESERVED_NAMES.has(name)) return "reserved_name";
  const rows = await env.REG_DB.prepare(`SELECT name, owner_user_id FROM packages`)
    .all<{ name: string; owner_user_id: number }>();
  const norm = squatNormalize(name);
  for (const r of rows.results ?? []) {
    if (r.owner_user_id === userId) continue;
    if (squatNormalize(r.name) === norm || levenshtein(name, r.name) <= 1) {
      return `name_too_similar:${r.name}`;
    }
  }
  return null;
}

async function handlePublish(req: Request, env: Env): Promise<Response> {
  const user = await userFromAuth(req, env);
  if (!user) return json({ error: "unauthorized" }, 401);
  if (!(await rateLimit(env, `pub:${user.id}`, rlNum(env.RL_PUBLISH_PER_HOUR, 30), 3_600_000))) {
    return json({ error: "rate_limited" }, 429, { "retry-after": "3600" });
  }

  const name = (req.headers.get("x-nurl-package") ?? "").toLowerCase();
  const version = req.headers.get("x-nurl-version") ?? "";
  if (!NAME_RE.test(name)) return json({ error: "invalid_name" }, 400);
  if (!VERSION_RE.test(version)) return json({ error: "invalid_version" }, 400);
  // Per-token package scope (M9): a scoped token acts only on its list.
  if (user.tokenPkgs && !user.tokenPkgs.includes(name)) {
    return json({ error: "token_scope" }, 403);
  }

  const body = await req.arrayBuffer();
  if (body.byteLength === 0) return json({ error: "empty_body" }, 400);
  if (body.byteLength > 16 * 1024 * 1024) return json({ error: "too_large" }, 413);
  const checksum = await sha256Hex(body);

  // First-publisher ownership. These reads only refuse early; the
  // reservation below is what decides.
  const owner = await env.REG_DB.prepare(`SELECT owner_user_id FROM packages WHERE name = ?`)
    .bind(name).first<{ owner_user_id: number }>();
  if (owner && owner.owner_user_id !== user.id) return json({ error: "not_owner" }, 403);
  // New names pass reserved-word + lookalike (typosquat) checks.
  if (!owner) {
    const rejection = await newNameRejection(env, name, user.id);
    if (rejection) return nameRejected(rejection);
  }

  // A bounded look inside before anything is reserved, stored or signed
  // (agora #163): the archive must gunzip within MAX_UNPACKED_BYTES and hold
  // at most MAX_TAR_ENTRIES members, or the publish leaves nothing behind.
  // The image is kept for the description and symbols below.
  let tar: Uint8Array;
  try {
    tar = await gunzipBounded(new Response(body).body!);
    if (countTarEntries(tar) > MAX_TAR_ENTRIES) return json({ error: "archive_too_many_entries" }, 422);
  } catch (e) {
    if (e instanceof ArchiveTooLarge) return json({ error: "archive_too_large" }, 413);
    return json({ error: "bad_archive" }, 422);
  }

  // Reserve (name, version) atomically before anything public is written
  // (agora #162): one D1 batch is one transaction, so of two concurrent
  // publishers exactly one owns the name (its PRIMARY KEY) and exactly one
  // holds the `pending` version row, which only the owner may insert. The
  // loser stops here, having written nothing. `now` identifies this
  // reservation; a stale one its worker died holding is reclaimed by the
  // same publisher.
  const now = Date.now();
  const deps = parseDeps(req);
  const [, pkgIns, verIns] = await env.REG_DB.batch([
    env.REG_DB.prepare(
      `DELETE FROM versions WHERE name = ?1 AND version = ?2 AND pending = 1
          AND published_by = ?3 AND published_at < ?4`,
    ).bind(name, version, user.id, now - STALE_RESERVATION_MS),
    env.REG_DB.prepare(
      `INSERT INTO packages (name, owner_user_id, created_at) VALUES (?1, ?2, ?3)
       ON CONFLICT(name) DO NOTHING`,
    ).bind(name, user.id, now),
    env.REG_DB.prepare(
      `INSERT INTO versions (name, version, checksum, yanked, published_by, published_at, pending)
       SELECT ?1, ?2, ?3, 0, ?4, ?5, 1
        WHERE EXISTS (SELECT 1 FROM packages WHERE name = ?1 AND owner_user_id = ?4)
          AND NOT EXISTS (SELECT 1 FROM versions WHERE name = ?1 AND version = ?2)`,
    ).bind(name, version, checksum, user.id, now),
  ]);
  if ((verIns.meta?.changes ?? 0) === 0) {
    const won = await env.REG_DB.prepare(`SELECT owner_user_id FROM packages WHERE name = ?`)
      .bind(name).first<{ owner_user_id: number }>();
    return won && won.owner_user_id !== user.id
      ? json({ error: "not_owner" }, 403)
      : json({ error: "version_exists" }, 409);
  }
  const createdPkg = (pkgIns.meta?.changes ?? 0) === 1;

  const tarKey = `pkgs/${name}/${name}-${version}.tar.gz`;
  let wroteTar = false, indexed = false;
  // Undo whatever this publish made visible, then drop the reservation (and
  // the package row, when this publish created it and nothing else landed).
  const rollback = async () => {
    if (indexed) {
      await updateIndex(env, name, (idx) => {
        idx.versions = idx.versions.filter((v) => v.version !== version);
      }).catch(() => {});
    }
    if (wroteTar) await env.REG_BUCKET.delete([tarKey, `${tarKey}.minisig`]).catch(() => {});
    const undo = [
      env.REG_DB.prepare(
        `DELETE FROM versions WHERE name = ?1 AND version = ?2 AND pending = 1
            AND published_by = ?3 AND published_at = ?4`,
      ).bind(name, version, user.id, now),
    ];
    if (createdPkg) {
      undo.push(env.REG_DB.prepare(
        `DELETE FROM packages WHERE name = ?1 AND owner_user_id = ?2
            AND NOT EXISTS (SELECT 1 FROM versions WHERE name = ?1)`,
      ).bind(name, user.id));
    }
    await env.REG_DB.batch(undo).catch(() => {});
  };

  try {
    // Two strangers racing lookalike NEW names both passed the check above;
    // re-run it now that both rows exist, so neither slips past the other.
    if (createdPkg) {
      const rejection = await newNameRejection(env, name, user.id);
      if (rejection) {
        await rollback();
        return nameRejected(rejection);
      }
    }

    // Sign before storing, so the signature lands with the bytes. A signing
    // failure ABORTS the publish — we never expose an unsigned tarball once
    // a key is configured (fail-closed).
    let sig: string | null = null;
    if (env.REG_SIGN_KEY) {
      try {
        sig = await signTarball(env.REG_SIGN_KEY, signKeyid(env), body);
      } catch (e) {
        await rollback();
        return json({ error: "signing_failed", detail: String(e) }, 500);
      }
    }
    wroteTar = true;
    await env.REG_BUCKET.put(tarKey, body);
    if (sig !== null) {
      await env.REG_BUCKET.put(`${tarKey}.minisig`, sig, {
        httpMetadata: { contentType: "text/plain" },
      });
    }

    // Description comes from the tarball's own manifest, extracted
    // server-side (never a client header) — the latest publish wins, so a
    // wording fix ships with the next version. Extraction failure must not
    // fail the publish: the description is search metadata, not integrity.
    // Both are read from the image the bounded check above unpacked, not
    // by fetching the stored tarball back and gunzipping it twice more.
    let description = "";
    try { description = descriptionInTar(tar); } catch { /* search metadata only */ }
    // The public symbol names (nurldoc over src/*.nu) — same failure policy:
    // search metadata, never integrity, so extraction failure can't fail the
    // publish. The latest version's surface wins.
    const symbols = await symbolsInTar(tar).catch(() => "");

    // An entry a dead reservation of this version left behind is replaced.
    indexed = true;
    await updateIndex(env, name, (idx) => {
      idx.versions = idx.versions.filter((v) => v.version !== version);
      idx.versions.push({ version, checksum, yanked: false, deps });
    });

    // Commit. Only overwrite metadata with a non-empty value — a failed
    // extraction must not wipe a good description/symbol index from an
    // earlier publish.
    const [, committed] = await env.REG_DB.batch([
      env.REG_DB.prepare(
        `UPDATE packages SET
           description = CASE WHEN ?1 != '' THEN ?1 ELSE description END,
           symbols     = CASE WHEN ?2 != '' THEN ?2 ELSE symbols END
         WHERE name = ?3`,
      ).bind(description, symbols, name),
      env.REG_DB.prepare(
        `UPDATE versions SET pending = 0 WHERE name = ?1 AND version = ?2 AND pending = 1
            AND published_by = ?3 AND published_at = ?4`,
      ).bind(name, version, user.id, now),
    ]);
    // Reclaimed as stale by a later publish of the same version: that one
    // now owns the R2 objects, so leave them to it.
    if ((committed.meta?.changes ?? 0) === 0) return json({ error: "reservation_lost" }, 409);
  } catch (e) {
    await rollback();
    return json({ error: "publish_failed", detail: String(e) }, 500);
  }

  return json({ ok: true, name, version, checksum });
}

function nameRejected(rejection: string): Response {
  const [error, conflict] = rejection.split(":");
  return json(conflict ? { error, conflict } : { error }, 403);
}

// Constant-time string compare (avoid leaking the admin key via timing).
function ctEq(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let d = 0;
  for (let i = 0; i < a.length; i++) d |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return d === 0;
}

// POST /api/v1/admin/sign-backfill — sign every already-published tarball that
// lacks a .minisig, using the registry key. Idempotent: re-running only signs
// what's still missing. Gated on presenting the REG_SIGN_KEY seed itself
// (X-Reg-Sign-Key), so only the key holder can trigger it. This is the
// one-time migration that lets nurlpkg make signature checks MANDATORY without
// stranding packages published before signing existed.
async function handleSignBackfill(req: Request, env: Env): Promise<Response> {
  if (!env.REG_SIGN_KEY) return json({ error: "signing_not_configured" }, 503);
  const presented = req.headers.get("x-reg-sign-key") ?? "";
  if (!ctEq(presented, env.REG_SIGN_KEY)) return json({ error: "unauthorized" }, 401);

  // Enumerate everything under pkgs/ (paginated), then sign each .tar.gz whose
  // .minisig sibling is absent.
  const keys = new Set<string>();
  let cursor: string | undefined;
  do {
    const page = await env.REG_BUCKET.list({ prefix: "pkgs/", cursor, limit: 1000 });
    for (const o of page.objects) keys.add(o.key);
    cursor = page.truncated ? page.cursor : undefined;
  } while (cursor);

  let signed = 0, skipped = 0, failed = 0;
  const errors: string[] = [];
  for (const key of keys) {
    if (!key.endsWith(".tar.gz")) continue;
    if (keys.has(`${key}.minisig`)) { skipped++; continue; }
    try {
      const obj = await env.REG_BUCKET.get(key);
      if (!obj) { failed++; errors.push(`${key}: vanished`); continue; }
      const body = await obj.arrayBuffer();
      const sig = await signTarball(env.REG_SIGN_KEY, signKeyid(env), body);
      await env.REG_BUCKET.put(`${key}.minisig`, sig, { httpMetadata: { contentType: "text/plain" } });
      signed++;
    } catch (e) {
      failed++;
      errors.push(`${key}: ${String(e)}`);
    }
  }
  return json({ ok: failed === 0, signed, skipped, failed, errors });
}

// POST /api/v1/admin/desc-backfill — re-extract [package].description from
// each package's newest tarball into D1, for packages published before the
// description column existed (or whose row is still empty).
//
// Rate-limited but PUBLIC, deliberately: unlike sign-backfill (which
// wields the signing key and must stay key-holder-gated), this endpoint
// only derives data from published, immutable, world-readable tarballs
// and only fills rows that are still empty — a caller can't make it
// write anything that publishing doesn't already allow, and a re-run is
// a no-op. The rate limit bounds the R2 reads a hostile caller could
// trigger. (Key-holder gating was tried first and locked the operator
// out: the seed lives only as a Cloudflare secret, which is write-only.)
async function handleDescBackfill(req: Request, env: Env): Promise<Response> {
  if (!(await rateLimit(env, `descbf:${clientIp(req)}`, 2, 3_600_000))) {
    return json({ error: "rate_limited" }, 429, { "retry-after": "3600" });
  }

  const rows = await env.REG_DB.prepare(
    `SELECT p.name AS name, ${LATEST_SUBQUERY} AS latest, p.description AS description
       FROM packages p`,
  ).all<CatalogRow>();
  let updated = 0, skipped = 0, failed = 0;
  const errors: string[] = [];
  for (const r of rows.results ?? []) {
    if (r.description || !r.latest) { skipped++; continue; }
    try {
      const d = await extractManifestDescription(env.REG_BUCKET, r.name, r.latest);
      if (!d) { skipped++; continue; }
      await env.REG_DB.prepare(`UPDATE packages SET description = ? WHERE name = ?`)
        .bind(d, r.name).run();
      updated++;
    } catch (e) {
      failed++;
      errors.push(`${r.name}: ${String(e)}`);
    }
  }
  return json({ ok: failed === 0, updated, skipped, failed, errors });
}

// POST /api/v1/admin/symbols-backfill — extract the src/*.nu symbol index
// for every package published before the `symbols` column existed (or whose
// index is still empty). Same rate-limited, idempotent shape as
// desc-backfill; re-running only fills the blanks.
async function handleSymbolsBackfill(req: Request, env: Env): Promise<Response> {
  if (!(await rateLimit(env, `symbf:${clientIp(req)}`, 2, 3_600_000))) {
    return json({ error: "rate_limited" }, 429, { "retry-after": "3600" });
  }
  const rows = await env.REG_DB.prepare(
    `SELECT p.name AS name, ${LATEST_SUBQUERY} AS latest, p.symbols AS symbols
       FROM packages p`,
  ).all<CatalogRow>();
  let updated = 0, skipped = 0, failed = 0;
  const errors: string[] = [];
  for (const r of rows.results ?? []) {
    if (r.symbols || !r.latest) { skipped++; continue; }
    try {
      const sym = await extractPackageSymbols(env.REG_BUCKET, r.name, r.latest);
      if (!sym) { skipped++; continue; }
      await env.REG_DB.prepare(`UPDATE packages SET symbols = ? WHERE name = ?`)
        .bind(sym, r.name).run();
      updated++;
    } catch (e) {
      failed++;
      errors.push(`${r.name}: ${String(e)}`);
    }
  }
  return json({ ok: failed === 0, updated, skipped, failed, errors });
}

// ── GitHub OAuth (token bootstrap) ────────────────────────────────────

const PAGE_STYLE =
  `:root{--fg:#1a1a1a;--muted:#667085;--faint:#98a2b3;--bg:#fff;--panel:#f8fafc;` +
    `--line:#e4e7ec;--code:#f2f4f7;--link:#0b62d6;--accent:#14b8a6;--bad:#c0262d}` +
  `@media (prefers-color-scheme:dark){:root{--fg:#e6e8eb;--muted:#a0a8b5;--faint:#7c8594;` +
    `--bg:#14151c;--panel:#1b1d26;--line:#2b2e3a;--code:#232633;--link:#6aa8ff;--bad:#ff6b6b}}` +
  `*{box-sizing:border-box}` +
  `html{background:var(--bg)}` +
  `body{font-family:system-ui,-apple-system,Segoe UI,Roboto,sans-serif;max-width:72rem;` +
    `margin:0 auto;padding:1.5rem 1.25rem 4rem;line-height:1.6;color:var(--fg);background:var(--bg)}` +
  `a{color:var(--link);text-decoration:none}a:hover{text-decoration:underline}` +
  `h1{margin:.2em 0 .15em;font-size:2rem;line-height:1.2;word-break:break-word}` +
  `h2.side{font-size:.78rem;text-transform:uppercase;letter-spacing:.06em;color:var(--muted);margin:1.6rem 0 .5rem}` +
  `code{background:var(--code);padding:.1em .35em;border-radius:4px;font-size:.9em}` +
  `pre{background:var(--code);padding:1rem;border-radius:8px;overflow:auto;font-size:.9em}` +
  `pre code{background:transparent;padding:0}` +
  `.muted{color:var(--muted)}.faint{color:var(--faint)}.bad{color:var(--bad)}` +
  `.crumbs{font-size:.9rem;color:var(--muted);margin-bottom:.4rem}` +
  `.crumbs a{color:var(--muted)}.crumbs a:hover{color:var(--link)}` +
  `.ver{display:inline-block;font-family:ui-monospace,SFMono-Regular,Menlo,monospace;font-size:.8em;` +
    `background:var(--code);border:1px solid var(--line);border-radius:999px;padding:.05em .6em;vertical-align:middle}` +
  `h1 .ver{font-size:.42em;font-weight:500;position:relative;top:-.25em}` +
  `.lead{font-size:1.08rem;color:var(--muted);margin:.2rem 0 0}` +
  `.readme{margin-top:1rem}` +
  `.readme img{max-width:100%}` +
  `.readme table{border-collapse:collapse;margin:1rem 0;display:block;overflow:auto}` +
  `.readme th,.readme td{border:1px solid var(--line);padding:.4rem .7rem;text-align:left}` +
  `.readme th{background:var(--panel)}` +
  `.readme blockquote{border-left:3px solid var(--line);margin:1em 0;padding:.2rem 1rem;color:var(--muted)}` +
  `.readme h1,.readme h2{border-bottom:1px solid var(--line);padding-bottom:.2em}` +
  `.readme hr{border:0;border-top:1px solid var(--line);margin:2rem 0}` +
  `.site-head{display:flex;align-items:center;gap:.6rem;` +
    `margin:0 0 1.8rem;padding-bottom:1rem;border-bottom:1px solid var(--line)}` +
  `.site-head .brand{display:flex;align-items:center;gap:.6rem;text-decoration:none;color:var(--fg)}` +
  `.site-head .badge{display:inline-flex;border-radius:8px;overflow:hidden;` +
    `box-shadow:0 2px 10px rgba(20,184,166,.25)}` +
  `.site-head .badge img{display:block}` +
  `.site-head .wm{font-size:1.1rem;font-weight:600;letter-spacing:.01em}` +
  `.site-head .wm b{color:var(--accent)}` +
  `.site-head .spacer{flex:1}` +
  `.site-head nav{display:flex;gap:1.1rem;font-size:.88rem}` +
  `.site-head nav a{color:var(--muted);white-space:nowrap}.site-head nav a:hover{color:var(--link)}` +
  `.site-head .wm{white-space:nowrap}` +
  `@media (max-width:30rem){.site-head nav{gap:.7rem;font-size:.8rem}.site-head nav a.ext{display:none}}` +
  `.sponsor{display:inline-flex;align-items:center;gap:.45rem;font-size:.75rem;color:var(--muted);` +
    `white-space:nowrap;text-decoration:none}` +
  `.sponsor:hover{color:var(--fg);text-decoration:none}` +
  `.sponsor img{height:16px;width:auto;display:block}` +
  `.site-head .sponsor{padding:.2rem .7rem;border:1px solid var(--line);border-radius:999px;margin-right:.6rem}` +
  `.site-head .sponsor:hover{border-color:var(--accent)}` +
  `@media (max-width:44rem){.site-head .sponsor{display:none}}` +
  `footer .sponsor{margin-top:.9rem;font-size:.85rem}footer .sponsor img{height:20px}` +
  `.search{display:flex;gap:.5rem;margin:1rem 0 .6rem}` +
  `.search input{flex:1;font:inherit;padding:.6rem .85rem;border:1px solid var(--line);border-radius:8px;` +
    `background:var(--bg);color:var(--fg)}` +
  `.search input:focus{outline:2px solid var(--accent);outline-offset:-1px}` +
  `button,.btn{font:inherit;font-size:.9rem;padding:.55rem 1rem;border-radius:8px;border:1px solid var(--line);` +
    `background:var(--panel);color:var(--fg);cursor:pointer}` +
  `button:hover{border-color:var(--accent)}` +
  `.pkgs{list-style:none;padding:0;margin:1rem 0;display:grid;gap:.75rem;` +
    `grid-template-columns:repeat(auto-fill,minmax(20rem,1fr))}` +
  `.pkgs li{border:1px solid var(--line);border-radius:10px;padding:.85rem 1rem;background:var(--panel);` +
    `transition:border-color .15s}` +
  `.pkgs li:hover{border-color:var(--accent)}` +
  `.pkgs .top{display:flex;align-items:baseline;gap:.5rem;justify-content:space-between}` +
  `.pkgs .name{font-weight:600;font-size:1.05rem}` +
  `.pkgs p{margin:.3rem 0 0;font-size:.92rem;color:var(--muted)}` +
  `.layout{display:grid;grid-template-columns:minmax(0,1fr) 19rem;gap:2.5rem;margin-top:1.5rem}` +
  `@media (max-width:52rem){.layout{grid-template-columns:minmax(0,1fr)}.layout aside{order:-1}}` +
  `aside .install{position:relative}` +
  `aside .install pre{margin:0;padding:.75rem 2.6rem .75rem .8rem;font-size:.82em}` +
  `aside .copy{position:absolute;top:.35rem;right:.35rem;padding:.2rem .5rem;font-size:.75rem}` +
  `dl.meta{display:grid;grid-template-columns:auto 1fr;gap:.25rem .9rem;margin:0;font-size:.9rem}` +
  `dl.meta dt{color:var(--muted)}dl.meta dd{margin:0;word-break:break-word}` +
  `ul.plain{list-style:none;padding:0;margin:0;font-size:.92rem}ul.plain li{padding:.15rem 0}` +
  `details.versions{border:1px solid var(--line);border-radius:10px;background:var(--panel)}` +
  `details.versions summary{cursor:pointer;padding:.6rem .85rem;font-size:.92rem;list-style:none;` +
    `display:flex;justify-content:space-between;align-items:center}` +
  `details.versions summary::-webkit-details-marker{display:none}` +
  `details.versions summary::after{content:"▸";color:var(--muted);transition:transform .15s}` +
  `details.versions[open] summary::after{transform:rotate(90deg)}` +
  `details.versions ol{list-style:none;margin:0;padding:0 .85rem .5rem;max-height:24rem;overflow:auto;` +
    `border-top:1px solid var(--line)}` +
  `details.versions li{display:flex;flex-wrap:wrap;gap:.1rem .6rem;align-items:baseline;` +
    `padding:.4rem 0;border-bottom:1px solid var(--line);font-size:.85rem}` +
  `details.versions li:last-child{border-bottom:0}` +
  `details.versions .v{font-family:ui-monospace,SFMono-Regular,Menlo,monospace;font-weight:600}` +
  `details.versions .links{margin-left:auto}` +
  `.files{border-collapse:collapse;width:100%}` +
  `.files td{border-bottom:1px solid var(--line);padding:.3rem .5rem}` +
  `footer{margin-top:4rem;padding-top:1rem;border-top:1px solid var(--line);font-size:.85rem;color:var(--muted)}` +
  // README / changelog: collapsible sections
  `.readme details{border:1px solid var(--line);border-radius:8px;padding:.45rem 1rem;margin:1rem 0}` +
  `.readme summary{cursor:pointer;font-weight:600}.readme details[open]>summary{margin-bottom:.6rem}` +
  // package tabs (Readme · Changelog · Files · API)
  `.tabs{display:flex;flex-wrap:wrap;gap:.1rem;border-bottom:1px solid var(--line);margin:1.2rem 0 0}` +
  `.tabs a{padding:.45rem .95rem;color:var(--muted);border-bottom:2px solid transparent;margin-bottom:-1px}` +
  `.tabs a:hover{color:var(--fg);text-decoration:none}` +
  `.tabs a.on{color:var(--fg);border-bottom-color:var(--accent);font-weight:600}` +
  // mermaid diagrams + svg images (as nurllama draws them)
  `.codewrap{margin:1rem 0}` +
  `.codehead{display:flex;align-items:center;gap:.3rem;background:var(--panel);border:1px solid var(--line);` +
    `border-bottom:0;border-radius:8px 8px 0 0;padding:.15rem .4rem .15rem .85rem;font-size:.78rem;color:var(--muted)}` +
  `.codehead span{flex:1;font-family:ui-monospace,SFMono-Regular,Menlo,monospace}` +
  `.cbtn{font:inherit;font-size:.75rem;padding:.1rem .55rem;border:1px solid transparent;background:none;` +
    `color:var(--muted);border-radius:6px;cursor:pointer}` +
  `.cbtn:hover{color:var(--fg);border-color:var(--line);background:var(--code)}` +
  `html:not(.js) .cbtn{display:none}` +
  `.codewrap pre{margin:0;border-radius:0 0 8px 8px;border:1px solid var(--line)}` +
  `.mmd{background:var(--code);border:1px solid var(--line);border-radius:0 0 8px 8px;padding:1rem;overflow-x:auto;text-align:center}` +
  `.mmd svg{max-width:100%;height:auto;cursor:zoom-in}.mmd img.svgimg{max-width:100%;max-height:70vh;cursor:zoom-in}` +
  `.mmwrap pre{display:none}.mmwrap.showsrc pre,.mmwrap.failed pre{display:block}.mmwrap.showsrc .mmd{display:none}` +
  `html:not(.js) .mmwrap:not(.svgwrap) pre{display:block}html:not(.js) .mmwrap:not(.svgwrap) .mmd{display:none}` +
  `.mmwrap.failed .mmd{border-radius:0;border-bottom:0;text-align:left}` +
  `.mmwrap.failed .mmtoggle,.mmwrap.failed .mmsvg{display:none}` +
  `.mmwait{color:var(--muted);font-size:.85rem}.mmerr{color:var(--bad);font-size:.85rem;white-space:pre-wrap}` +
  `#lightbox{position:fixed;inset:0;background:rgba(0,0,0,.78);display:none;align-items:center;` +
    `justify-content:center;z-index:50;cursor:zoom-out}#lightbox.show{display:flex}` +
  `#lightbox img{width:92vw;height:92vh;object-fit:contain;background:var(--code);border-radius:8px}` +
  // the file viewer
  `.filehead{display:flex;flex-wrap:wrap;align-items:center;gap:.4rem 1rem;margin:1.2rem 0 0;padding:.55rem .9rem;` +
    `background:var(--panel);border:1px solid var(--line);border-radius:8px 8px 0 0;font-size:.88rem}` +
  `.filehead .spacer{flex:1}.filehead code{background:none;padding:0;font-weight:600}` +
  `.filebody{border:1px solid var(--line);border-top:0;border-radius:0 0 8px 8px;padding:.2rem 1.4rem 1rem;margin:0}` +
  `pre.src{margin:0;border:1px solid var(--line);border-top:0;border-radius:0 0 8px 8px;counter-reset:ln;` +
    `padding:.7rem 0;line-height:1.5;font-size:.84em}` +
  `pre.src .l{display:block;padding-right:1rem;min-height:1.5em}` +
  `pre.src .l::before{counter-increment:ln;content:counter(ln);display:inline-block;width:3.2em;` +
    `margin-right:1.1em;text-align:right;color:var(--faint);user-select:none}` +
  `pre.src .l:target{background:rgba(20,184,166,.16)}` +
  `.fileimg{border:1px solid var(--line);border-top:0;border-radius:0 0 8px 8px;padding:1.2rem;text-align:center;background:var(--code)}` +
  `.fileimg img{max-width:100%;max-height:80vh}` +
  `.files a{font-family:ui-monospace,SFMono-Regular,Menlo,monospace;font-size:.9em}` +
  HIGHLIGHT_CSS;

// mermaid.js for ```mermaid blocks — the release nurllama pins (same sha256),
// from jsDelivr with Subresource Integrity, loaded only by pages that hold
// a diagram.
const MERMAID_SRC = "https://cdn.jsdelivr.net/npm/mermaid@12.4.1/dist/mermaid.min.js";
const MERMAID_SRI = "sha384-z0cuOi4jvuyyFKlaE/uufTDT1IuX+FasUgwIYWcQpTQbzihEruzZs4waB7YMxREO";

// The page script for diagram / svg blocks (see markdown.ts mermaidBlock /
// svgBlock): draws the diagrams (strict mode — mermaid sanitises its own
// output), Source/Diagram toggle, SVG download, copy, and a click-to-zoom
// lightbox. Mirrors packages/nurllama/src/webui.nu.
const CODE_SCRIPT = `(function(){
var d=document,lib=null,seq=0;
function g(i){return d.getElementById(i)}
function dark(){return matchMedia("(prefers-color-scheme: dark)").matches}
function err(w,msg){var b=w.querySelector(".mmd");b.textContent="";var e=d.createElement("div");e.className="mmerr";e.textContent=msg;b.appendChild(e);w.classList.add("failed")}
function load(){if(!lib)lib=new Promise(function(ok,no){var s=d.createElement("script");s.src=${JSON.stringify(MERMAID_SRC)};s.integrity=${JSON.stringify(MERMAID_SRI)};s.crossOrigin="anonymous";s.async=true;
s.onload=function(){ok()};s.onerror=function(){s.remove();lib=null;no(new Error("mermaid.js did not load"))};d.head.appendChild(s)});return lib}
function draw(){var ws=[].slice.call(d.querySelectorAll(".mmwrap[data-mm]"));if(!ws.length)return;
load().then(function(){mermaid.initialize({startOnLoad:false,securityLevel:"strict",theme:dark()?"dark":"default",fontFamily:"system-ui, sans-serif"});
var p=Promise.resolve();ws.forEach(function(w){p=p.then(function(){var src=w.querySelector("code").textContent,id="mmd"+(++seq);
return mermaid.render(id,src).then(function(r){w.querySelector(".mmd").innerHTML=r.svg;w.classList.remove("failed")},function(x){
err(w,"This diagram does not parse: "+String((x&&x.message)||x));[id,"d"+id].forEach(function(k){var j=g(k);if(j)j.remove()})})})})},
function(x){ws.forEach(function(w){err(w,"Diagrams are unavailable: "+x.message)})})}
function box(src){var lb=g("lightbox");if(!lb){lb=d.createElement("div");lb.id="lightbox";lb.appendChild(d.createElement("img"));
lb.onclick=function(){lb.classList.remove("show")};d.body.appendChild(lb)}lb.firstChild.src=src;lb.classList.add("show")}
d.addEventListener("keydown",function(e){var lb=g("lightbox");if(e.key==="Escape"&&lb)lb.classList.remove("show")});
d.addEventListener("error",function(e){var t=e.target;if(!t||!t.classList||!t.classList.contains("svgimg"))return;
var w=t.closest(".svgwrap");if(w)err(w,"This SVG does not draw (not well-formed SVG)")},true);
d.addEventListener("click",function(e){var t=e.target.closest(".mmtoggle"),w;
if(t){w=t.closest(".mmwrap");t.textContent=w.classList.toggle("showsrc")?(w.classList.contains("svgwrap")?"Image":"Diagram"):"Source";return}
t=e.target.closest(".mmcopy");if(t){w=t.closest(".codewrap");navigator.clipboard.writeText(w.querySelector("code").textContent).then(function(){t.textContent="Copied";setTimeout(function(){t.textContent="Copy"},1500)});return}
t=e.target.closest(".mmsvg");if(t){w=t.closest(".mmwrap");var sv=w.querySelector(".mmd svg"),svgw=w.classList.contains("svgwrap"),txt=svgw?w.querySelector("code").textContent:sv?sv.outerHTML:"";if(!txt)return;
var a=d.createElement("a");a.href=URL.createObjectURL(new Blob([txt],{type:"image/svg+xml"}));a.download=svgw?"image.svg":"diagram.svg";d.body.appendChild(a);a.click();a.remove();setTimeout(function(){URL.revokeObjectURL(a.href)},5000);return}
t=e.target.closest(".mmd img.svgimg, .fileimg img");if(t){box(t.src);return}
t=e.target.closest(".mmd svg");if(t){var c=t.cloneNode(true),vb=t.viewBox&&t.viewBox.baseVal;if(vb&&vb.width){c.setAttribute("width",vb.width);c.setAttribute("height",vb.height);c.removeAttribute("style")}
box("data:image/svg+xml;charset=utf-8,"+encodeURIComponent(c.outerHTML))}});
matchMedia("(prefers-color-scheme: dark)").addEventListener("change",function(){if(lib)draw()});
draw()})();`;

// Same icon as nurlapi/static/favicon.svg — served directly at /favicon.svg
// so the registry header badge and tab icon work standalone without external
// cross-origin image dependencies.
const FAVICON_SVG =
  `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 640 640">\n` +
  `  <rect width="640" height="640" rx="128" fill="#1e1e2e"/>\n` +
  `  <path fill="#14b8a6" d="m 441.2201,305.6673 -0.1953,120.9121 0.3457,69.8593 h -91.7441 v -131.0937 l -126.041,98.5351 -38.5391,-49.2988 80.961,-63.291 h -190.5254 l -0.012,120.9453 c 0,51.1151 41.1409,92.2685 92.2559,92.2735 l 304.5078,0.029 c 51.1151,0 92.2705,-41.1409 92.2754,-92.2559 v -14.0371 z"/>\n` +
  `  <path fill="#14b8a6" d="m 167.7729,75.4675 c -51.1151,0 -92.2685,41.1408 -92.2735,92.2559 l -0.012,120.9921 h 190.5137 l -80.957,-63.289 38.5371,-49.2989 126.041,98.5333 v -131.0938 h 91.7441 l 123.1563,152.4121 0.012,-128.209 c 0,-51.115 -41.1428,-92.2685 -92.2578,-92.2734 z"/>\n` +
  `</svg>\n`;

// "Sponsored by CodeRabbit" — the light/dark logo follows the page's
// prefers-color-scheme palette (see PAGE_STYLE).
const SPONSOR_BADGE =
  `<a class="sponsor" href="https://www.coderabbit.ai" target="_blank" rel="sponsored noopener" ` +
    `title="NURL development is sponsored by CodeRabbit">Sponsored by ` +
    `<picture><source srcset="/sponsors/coderabbit-white.svg" media="(prefers-color-scheme: dark)">` +
    `<img src="/sponsors/coderabbit.svg" alt="CodeRabbit"></picture></a>`;

// Branded header injected on every registry page.
const SITE_HEAD =
  `<header class="site-head">` +
    `<a class="brand" href="/">` +
      `<span class="badge"><img src="/favicon.svg" width="32" height="32" alt="NURL"></span>` +
      `<span class="wm">NURL <b>registry</b></span>` +
    `</a>` +
    `<span class="spacer"></span>` +
    SPONSOR_BADGE +
    `<nav><a href="/">Packages</a><a href="/login">Publish</a>` +
      `<a class=ext href="https://nurl-lang.org/">nurl-lang.org</a></nav>` +
  `</header>`;

const SITE_FOOT =
  `<footer>NURL package registry · <a href="/sitemap.xml">sitemap</a> · ` +
    `<a href="/api/v1/catalog">catalog JSON</a> · <a href="https://nurl-lang.org/">nurl-lang.org</a>` +
    `<div>${SPONSOR_BADGE}</div></footer>`;

// The public origin every absolute URL (canonical, og:url, sitemap) is
// built on — REGISTRY_URL without its trailing slash.
function siteOrigin(env: Env): string {
  return (env.REGISTRY_URL || "https://reg.nurl-lang.org").replace(/\/+$/, "");
}

// The picture of a shared link, on every page. The site's build draws it
// (webdocs/lib/link-preview.ts): messengers take no SVG, and the size is
// stated because some leave the picture out of the first share without it.
const PREVIEW_IMAGE =
  `<meta property="og:image" content="https://nurl-lang.org/og/registry.png">` +
  `<meta property="og:image:type" content="image/png">` +
  `<meta property="og:image:width" content="1200"><meta property="og:image:height" content="630">` +
  `<meta property="og:image:alt" content="The NURL registry: packages for the NURL language">` +
  `<meta name="twitter:card" content="summary_large_image">`;

interface PageMeta {
  description?: string;   // <meta name=description> + og:description
  canonical?: string;     // absolute URL
  jsonLd?: unknown;       // structured data (schema.org)
}

// Every registry page is open to every crawler: robots.txt allows all,
// and each page says index,follow in both the meta tag and the header.
function htmlPage(title: string, bodyHtml: string, status = 200, meta: PageMeta = {}): Response {
  const desc = meta.description ? esc(meta.description.replace(/\s+/g, " ").trim().slice(0, 300)) : "";
  const head =
    `<!doctype html><html lang=en><head><meta charset=utf-8><title>${esc(title)}</title>` +
    `<meta name=viewport content="width=device-width,initial-scale=1">` +
    `<meta name=robots content="index,follow,max-image-preview:large,max-snippet:-1">` +
    (desc ? `<meta name=description content="${desc}">` : "") +
    (meta.canonical ? `<link rel=canonical href="${esc(meta.canonical)}">` : "") +
    `<meta property="og:type" content="website"><meta property="og:site_name" content="NURL registry">` +
    `<meta property="og:title" content="${esc(title)}">` +
    (desc ? `<meta property="og:description" content="${desc}">` : "") +
    (meta.canonical ? `<meta property="og:url" content="${esc(meta.canonical)}">` : "") +
    PREVIEW_IMAGE +
    `<meta name=color-scheme content="light dark">` +
    `<link rel="icon" type="image/svg+xml" href="/favicon.svg">` +
    (meta.jsonLd
      ? `<script type="application/ld+json">${JSON.stringify(meta.jsonLd).replace(/</g, "\\u003c")}</script>`
      : "") +
    `<style>${PAGE_STYLE}</style>` +
    `<script>document.documentElement.classList.add("js")</script></head>`;
  // Diagram / svg blocks and images to zoom bring their page script.
  const script = /class="codewrap|class=fileimg/.test(bodyHtml) ? `<script>${CODE_SCRIPT}</script>` : "";
  return new Response(
    `${head}<body>${SITE_HEAD}<main>${bodyHtml}</main>${SITE_FOOT}${script}</body></html>`,
    {
      status,
      headers: { "content-type": "text/html; charset=utf-8", "x-robots-tag": "all" },
    },
  );
}

function esc(s: string): string {
  return s.replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]!));
}

// ── Catalog UI + search ───────────────────────────────────────────────

interface CatalogRow { name: string; latest: string | null; description: string; symbols?: string; }

// Most-recently-published non-yanked committed version per package
// (display only).
const LATEST_SUBQUERY =
  `(SELECT v.version FROM versions v WHERE v.name = p.name AND v.yanked = 0 AND v.pending = 0
      ORDER BY v.published_at DESC LIMIT 1)`;

// A package matches a (lower-cased) query that occurs, literally, in its
// name, description or symbol index, ASCII-case-insensitively: SQLite's
// lower() folds exactly the letters LIKE's matching folds. instr, not
// LIKE: a LIKE pattern is capped at 50 bytes, so `%q%` made every query
// of 49+ characters fail with "LIKE or GLOB pattern too complex" (a 500),
// and `%` `_` `\` needed escaping. An empty query matches every package.
const MATCH_Q =
  `(instr(lower(p.name), ?1) > 0 OR instr(lower(p.description), ?1) > 0 OR instr(lower(p.symbols), ?1) > 0)`;

async function handleCatalog(url: URL, env: Env): Promise<Response> {
  const q = (url.searchParams.get("q") ?? "").toLowerCase().slice(0, 64);
  const rows = await env.REG_DB.prepare(
    `SELECT p.name AS name, ${LATEST_SUBQUERY} AS latest, p.description AS description
       FROM packages p WHERE ${MATCH_Q} ORDER BY p.name LIMIT 200`,
  ).bind(q).all<CatalogRow>();
  const items = rows.results ?? [];
  const list = items.length
    ? `<ul class=pkgs>${items.map((p) =>
        `<li><div class=top><a class=name href="/packages/${esc(p.name)}">${esc(p.name)}</a>` +
        (p.latest ? `<span class=ver>${esc(p.latest)}</span>` : `<em class=faint>all yanked</em>`) +
        `</div>` +
        (p.description ? `<p>${esc(p.description.slice(0, 200))}</p>` : "") +
        `</li>`).join("")}</ul>`
    : `<p>No packages${q ? ` matching “${esc(q)}”` : " published"} yet.</p>`;
  const origin = siteOrigin(env);
  return htmlPage(q ? `“${q}” — NURL registry` : "NURL registry — packages for the NURL language",
    `<h1>Packages</h1>` +
    `<p class=lead>Libraries and tools for the <a href="https://nurl-lang.org/">NURL</a> programming language.</p>` +
    `<form class=search method=get action="/"><input name=q type=search value="${esc(q)}" ` +
      `placeholder="Search by name, description or symbol…" aria-label="Search packages"> ` +
      `<button>Search</button></form>` +
    `<p class=muted>${items.length} package(s)${q ? ` matching “${esc(q)}” · <a href="/">show all</a>` : ""}</p>` +
    list,
    200,
    {
      description: "The NURL package registry: browse, search and install libraries for the NURL programming language.",
      // A search result page canonicalises to the catalog itself.
      canonical: `${origin}/`,
      jsonLd: {
        "@context": "https://schema.org", "@type": "WebSite", name: "NURL registry", url: `${origin}/`,
        potentialAction: {
          "@type": "SearchAction", target: `${origin}/?q={search_term_string}`,
          "query-input": "required name=search_term_string",
        },
      },
    });
}

async function handlePackageDetail(env: Env, name: string): Promise<Response> {
  if (!NAME_RE.test(name)) return htmlPage("not found", `<p>Invalid package name.</p>`, 404);
  const idx = await readIndex(env, name);
  if (idx.versions.length === 0) {
    return htmlPage("not found",
      `<p class=crumbs><a href="/">Packages</a> /</p><h1>${esc(name)}</h1><p>Not found.</p>`, 404);
  }
  const newestFirst = [...idx.versions].reverse();
  const latest = newestFirst.find((v) => !v.yanked);

  // Verified authorship, straight from the D1 identity tables (not any
  // self-declared manifest field): the package owner (first publisher) and
  // the GitHub login that published each version.
  const ownerRow = await env.REG_DB.prepare(
    `SELECT u.login AS login, p.description AS description
       FROM packages p JOIN users u ON u.id = p.owner_user_id
      WHERE p.name = ?`,
  ).bind(name).first<{ login: string; description: string | null }>();
  const pubRows = await env.REG_DB.prepare(
    `SELECT v.version AS version, u.login AS login, v.published_at AS published_at
       FROM versions v JOIN users u ON u.id = v.published_by
      WHERE v.name = ? AND v.pending = 0`,
  ).bind(name).all<{ version: string; login: string; published_at: number }>();
  const pubBy = new Map((pubRows.results ?? []).map((r) => [r.version, r]));
  const ghLink = (login: string) =>
    `<a href="https://github.com/${esc(login)}">@${esc(login)}</a>`;
  // published_at is epoch MILLISECONDS (server clock at publish; in the
  // schema since day one, so every version has an authoritative date).
  const dateOf = (v: string) => {
    const pub = pubBy.get(v);
    return pub ? new Date(pub.published_at).toISOString().slice(0, 10) : "";
  };
  const description = (ownerRow?.description ?? "").trim();

  // The version list is collapsed: a long release history should not push
  // the rest of the page down. It opens by itself only when it is short.
  const versionsHtml = newestFirst.map((v) => {
    const pub = pubBy.get(v.version);
    const date = dateOf(v.version);
    const base = `/packages/${esc(name)}/${esc(v.version)}`;
    return `<li><span class=v>${esc(v.version)}</span>` +
      (v.yanked ? `<span class=bad>yanked</span>` : "") +
      (date ? `<span class=faint>${date}</span>` : "") +
      (pub ? `<span class=faint>${ghLink(pub.login)}</span>` : "") +
      `<span class="links faint"><a href="${base}/api">api</a> · <a href="${base}/files">files</a></span>` +
      `</li>`;
  }).join("");
  const nVer = newestFirst.length;
  const versionsBlock =
    `<details class=versions${nVer <= 3 ? " open" : ""}>` +
      `<summary><span><b>${nVer}</b> version${nVer === 1 ? "" : "s"}</span></summary>` +
      `<ol>${versionsHtml}</ol></details>`;

  const depsHtml = latest && latest.deps.length
    ? `<ul class=plain>${latest.deps.map((d) =>
        `<li><a href="/packages/${esc(d.name)}">${esc(d.name)}</a> <code>${esc(d.req)}</code></li>`).join("")}</ul>`
    : `<p class=muted style="margin:0;font-size:.92rem">None.</p>`;
  const reqStr = latest ? `^${latest.version}` : "*";

  // The latest release's tarball, unpacked once for the repository link,
  // the README and the file list. Never let a missing/odd archive break
  // the page.
  let tar: Uint8Array | null = null;
  if (latest) {
    try {
      const obj = await env.REG_BUCKET.get(`pkgs/${name}/${name}-${latest.version}.tar.gz`);
      if (obj && obj.body) tar = await gunzipBounded(obj.body);
    } catch { /* no tarball to read */ }
  }

  // Repository link, read straight from the tarball's nurl.toml
  // ([package].repository). Only http(s) URLs are rendered as links.
  let repo = "";
  if (tar) {
    const r = manifestKeyInTar(tar, "repository");
    if (r && /^https?:\/\//i.test(r)) repo = r;
  }
  const latestFiles = tar ? listTarFiles(tar) : [];

  // README of the latest published version, rendered from its tarball.
  let readmeHtml = "";
  if (tar && latest) {
    try {
      const md = findReadmeInTar(tar);
      if (md && md.length <= 512 * 1024) {
        readmeHtml = `<div class="readme">${renderMarkdown(md, pkgResolver(name, latest.version, ""))}</div>`;
      }
    } catch { /* fall through with no README */ }
  }
  if (!readmeHtml) readmeHtml = `<p class=muted>This package has no README.</p>`;
  const changelog = changelogPath(latestFiles);

  const installText = `[dependencies]\n${name} = "${reqStr}"`;
  const latestBase = latest ? `/packages/${esc(name)}/${esc(latest.version)}` : "";
  const metaRows =
    (latest ? `<dt>Latest</dt><dd><code>${esc(latest.version)}</code>` +
      (dateOf(latest.version) ? ` <span class=faint>· ${dateOf(latest.version)}</span>` : "") + `</dd>` : "") +
    (ownerRow ? `<dt>Owner</dt><dd>${ghLink(ownerRow.login)}</dd>` : "") +
    (repo ? `<dt>Repository</dt><dd><a href="${esc(repo)}">${esc(repo.replace(/^https?:\/\//i, ""))}</a></dd>` : "") +
    (latest ? `<dt>Docs</dt><dd><a href="${latestBase}/api">API reference</a> · <a href="${latestBase}/files">files</a>` +
      (changelog ? ` · <a href="${latestBase}/files/${encPath(changelog)}">changelog</a>` : "") + `</dd>` : "");

  const aside =
    `<aside>` +
      `<h2 class=side style="margin-top:0">Install</h2>` +
      `<div class=install><pre id=inst>${esc(installText)}</pre>` +
        `<button class=copy type=button onclick="navigator.clipboard.writeText(document.getElementById('inst').innerText)` +
        `.then(()=>{this.textContent='copied';setTimeout(()=>this.textContent='copy',1500)})">copy</button></div>` +
      `<h2 class=side>About</h2><dl class=meta>${metaRows}</dl>` +
      `<h2 class=side>Dependencies</h2>${depsHtml}` +
      `<h2 class=side>Versions</h2>${versionsBlock}` +
    `</aside>`;

  const origin = siteOrigin(env);
  const canonical = `${origin}/packages/${name}`;
  const metaDesc = description ||
    `${name} — a package for the NURL programming language${latest ? `, version ${latest.version}` : ""}.`;
  return htmlPage(`${name}${latest ? ` ${latest.version}` : ""} — NURL registry`,
    `<p class=crumbs><a href="/">Packages</a> /</p>` +
    `<h1>${esc(name)} ${latest ? `<span class=ver>${esc(latest.version)}</span>` : `<span class=bad style="font-size:.5em">all versions yanked</span>`}</h1>` +
    (description ? `<p class=lead>${esc(description)}</p>` : "") +
    `<div class=layout><article>` +
      (latest ? pkgTabs(name, latest.version, "readme", { latest: true, changelog }) : "") +
      `${readmeHtml}</article>${aside}</div>`,
    200,
    {
      description: metaDesc,
      canonical,
      jsonLd: {
        "@context": "https://schema.org", "@type": "SoftwareSourceCode",
        name, url: canonical, description: metaDesc,
        programmingLanguage: "NURL",
        ...(latest ? { version: latest.version } : {}),
        ...(latest && dateOf(latest.version) ? { dateModified: dateOf(latest.version) } : {}),
        ...(repo ? { codeRepository: repo } : {}),
        ...(ownerRow ? { author: { "@type": "Person", name: ownerRow.login, url: `https://github.com/${ownerRow.login}` } } : {}),
      },
    });
}

// A tar member path as a URL path: each segment percent-encoded.
function encPath(p: string): string {
  return p.split("/").map(encodeURIComponent).join("/");
}

function unescHtml(s: string): string {
  return s.replace(/&(amp|lt|gt|quot);/g, (_m, e: string) => ({ amp: "&", lt: "<", gt: ">", quot: '"' }[e]!));
}

// The resolver for relative targets in a package's markdown file sitting in
// directory `dir` ("" = the root): images go to the raw-asset route, links
// to the file viewer, both version-pinned; absolute / scheme / fragment
// URLs are left alone. Gets (and returns) HTML-escaped URLs.
function pkgResolver(name: string, version: string, dir: string): UrlResolver {
  return (u, kind) => {
    if (/^[a-z][a-z0-9+.-]*:/i.test(u) || u.startsWith("/") || u.startsWith("#")) return u;
    // A monorepo sibling-package reference (`../onnx`, common in these
    // READMEs) maps to that package's page, not a file in the tarball.
    const sib = u.match(/^\.\.\/([a-z0-9][a-z0-9_-]*)\/?$/i);
    if (sib && dir === "") return `/packages/${sib[1].toLowerCase()}`;
    const raw = unescHtml(u);
    const cut = raw.search(/[?#]/);
    const rel = cut < 0 ? raw : raw.slice(0, cut);
    const frag = cut < 0 ? "" : raw.slice(cut);
    let joined: string | null;
    try { joined = joinRelPath(dir, decodeURIComponent(rel)); } catch { joined = null; }
    if (!joined) return u;
    const target = kind === "img"
      ? `/files/${encodeURIComponent(name)}/${encodeURIComponent(version)}/${encPath(joined)}`
      : `/packages/${encodeURIComponent(name)}/${encodeURIComponent(version)}/files/${encPath(joined)}${rel.endsWith("/") ? "/" : ""}`;
    return esc(target + (kind === "img" ? "" : frag));
  };
}

// The release's changelog at the archive root, if it has one.
const CHANGELOG_NAMES = ["changelog.md", "changelog.markdown", "changelog", "changelog.txt", "changes.md", "history.md", "news.md"];
function changelogPath(files: { path: string }[]): string | null {
  for (const n of CHANGELOG_NAMES) {
    const f = files.find((x) => x.path.toLowerCase() === n);
    if (f) return f.path;
  }
  return null;
}

// The release's README at the archive root, if it has one.
function readmePath(files: { path: string }[]): string | null {
  for (const n of ["readme.md", "readme.markdown", "readme"]) {
    const f = files.find((x) => x.path.toLowerCase() === n);
    if (f) return f.path;
  }
  return null;
}

// Readme · Changelog · Files · API — the tabs over every package page.
// `latest`: this is the package's current release, whose README is the
// package page itself; for an older release the README tab opens its file.
function pkgTabs(
  name: string,
  version: string,
  on: "readme" | "changelog" | "files" | "api",
  o: { latest?: boolean; changelog?: string | null; readme?: string | null },
): string {
  const base = `/packages/${esc(name)}/${esc(version)}`;
  const tab = (key: string, href: string, label: string) =>
    `<a${on === key ? " class=on" : ""} href="${href}">${label}</a>`;
  const readmeHref = o.latest ? `/packages/${esc(name)}` : o.readme ? `${base}/files/${encPath(o.readme)}` : "";
  return `<nav class=tabs>` +
    (readmeHref ? tab("readme", readmeHref, "Readme") : "") +
    (o.changelog ? tab("changelog", `${base}/files/${encPath(o.changelog)}`, "Changelog") : "") +
    tab("files", `${base}/files`, "Files") +
    tab("api", `${base}/api`, "API") +
    `</nav>`;
}

// Is this release the package's newest non-yanked one?
function isLatest(idx: PackageIndex, version: string): boolean {
  const latest = [...idx.versions].reverse().find((v) => !v.yanked);
  return latest?.version === version;
}

// "1.2 KB" / "3.4 MB" — display sizes for the files page.
function fmtSize(n: number): string {
  if (n < 1024) return `${n} B`;
  if (n < 1024 * 1024) return `${(n / 1024).toFixed(1)} KB`;
  return `${(n / (1024 * 1024)).toFixed(1)} MB`;
}

// GET /packages/<name>/<version>/files — every file in the published
// tarball (path + size). Version-pinned and versions are immutable, so
// the page is immutable-cacheable.
async function handlePackageFiles(env: Env, name: string, version: string): Promise<Response> {
  if (!NAME_RE.test(name) || !VERSION_RE.test(version)) {
    return htmlPage("not found", `<p>Invalid package or version.</p>`, 404);
  }
  const idx = await readIndex(env, name);
  const ver = idx.versions.find((v) => v.version === version);
  if (!ver) {
    return htmlPage("not found",
      `<p><a href="/packages/${esc(name)}">← ${esc(name)}</a></p><p>Version not found.</p>`, 404);
  }
  const obj = await env.REG_BUCKET.get(`pkgs/${name}/${name}-${version}.tar.gz`);
  if (!obj || !obj.body) {
    return htmlPage("not found",
      `<p><a href="/packages/${esc(name)}">← ${esc(name)}</a></p><p>Tarball missing.</p>`, 404);
  }
  let ab: Uint8Array;
  try {
    ab = await gunzipBounded(obj.body);
  } catch (e) {
    return htmlPage("too large", `<p>This release's archive is too large to list.</p>`, 413);
  }
  const files = listTarFiles(ab);
  const total = files.reduce((s, f) => s + f.size, 0);
  const base = `/packages/${esc(name)}/${esc(version)}/files`;
  const rows = files.map((f) =>
    `<tr><td><a href="${base}/${encPath(f.path)}">${esc(f.path)}</a></td>` +
    `<td class=muted style="text-align:right">${fmtSize(f.size)}</td></tr>`).join("");
  const res = htmlPage(`${name} ${version} — files — NURL registry`,
    `<p class=crumbs><a href="/">Packages</a> / <a href="/packages/${esc(name)}">${esc(name)}</a> /</p>` +
    `<h1>${esc(name)} <span class=ver>${esc(version)}</span> files</h1>` +
    `<p class=muted>${files.length} file(s) · ${fmtSize(total)} unpacked · ` +
    `<a href="/packages/${esc(name)}/${esc(version)}/api">API reference</a>` +
    (ver.yanked ? ` · <span class=bad>yanked</span>` : "") + `</p>` +
    pkgTabs(name, version, "files", { latest: isLatest(idx, version), changelog: changelogPath(files), readme: readmePath(files) }) +
    `<table class=files>${rows}</table>`,
    200,
    {
      description: `Files in ${name} ${version}, a package for the NURL programming language.`,
      canonical: `${siteOrigin(env)}/packages/${name}/${version}/files`,
    });
  res.headers.set("cache-control", "public, max-age=86400, immutable");
  return res;
}

// What the file viewer shows: past this a file is offered raw only.
const MAX_VIEW_BYTES = 1024 * 1024;

// The file's text, or null when it is binary (a NUL byte, or not UTF-8).
function asText(data: Uint8Array): string | null {
  if (data.subarray(0, 8192).includes(0)) return null;
  try { return new TextDecoder("utf-8", { fatal: true, ignoreBOM: false }).decode(data); } catch { return null; }
}

// GET /packages/<name>/<version>/files/<path> — one file of the release:
// markdown rendered (?view=source for its source), mermaid drawn, images
// shown, code highlighted with line numbers (#L<n> anchors). ?raw=1 serves
// the bytes (text/plain or an attachment, sandboxed). Immutable-cacheable.
async function handlePackageFileView(env: Env, url: URL, name: string, version: string, rel: string): Promise<Response> {
  const safe = normalizeRelPath(rel);
  if (!NAME_RE.test(name) || !VERSION_RE.test(version) || !safe) {
    return htmlPage("not found", `<p>Invalid package, version or path.</p>`, 404);
  }
  const idx = await readIndex(env, name);
  const ver = idx.versions.find((v) => v.version === version);
  if (!ver) {
    return htmlPage("not found",
      `<p><a href="/packages/${esc(name)}">← ${esc(name)}</a></p><p>Version not found.</p>`, 404);
  }
  const obj = await env.REG_BUCKET.get(`pkgs/${name}/${name}-${version}.tar.gz`);
  if (!obj || !obj.body) {
    return htmlPage("not found",
      `<p><a href="/packages/${esc(name)}">← ${esc(name)}</a></p><p>Tarball missing.</p>`, 404);
  }
  let ab: Uint8Array;
  try {
    ab = await gunzipBounded(obj.body);
  } catch {
    return htmlPage("too large", `<p>This release's archive is too large to read.</p>`, 413);
  }
  const filesBase = `/packages/${esc(name)}/${esc(version)}/files`;
  const crumbs =
    `<p class=crumbs><a href="/">Packages</a> / <a href="/packages/${esc(name)}">${esc(name)}</a> / ` +
    `<a href="${filesBase}">${esc(version)}</a> /</p>`;
  const files = listTarFiles(ab);
  const changelog = changelogPath(files);
  const readme = readmePath(files);
  const latest = isLatest(idx, version);
  const data = findTarMember(ab, safe);
  if (!data) {
    // A directory: its files, under the package tabs.
    const under = files.filter((f) => f.path.startsWith(safe + "/"));
    if (under.length) {
      const rows = under.map((f) =>
        `<tr><td><a href="${filesBase}/${encPath(f.path)}">${esc(f.path)}</a></td>` +
        `<td class=muted style="text-align:right">${fmtSize(f.size)}</td></tr>`).join("");
      const res = htmlPage(`${name} ${version} — ${safe}/ — NURL registry`,
        crumbs +
        `<h1>${esc(name)} <span class=ver>${esc(version)}</span></h1>` +
        pkgTabs(name, version, "files", { latest, changelog, readme }) +
        `<div class=filehead><code>${esc(safe)}/</code><span class=faint>${under.length} file(s)</span></div>` +
        `<table class=files>${rows}</table>`);
      res.headers.set("cache-control", "public, max-age=86400, immutable");
      return res;
    }
    return htmlPage("not found", crumbs + `<p>No file <code>${esc(safe)}</code> in ${esc(name)} ${esc(version)}.</p>`, 404);
  }

  const text = asText(data);
  const fileName = safe.split("/").pop()!;
  if (url.searchParams.has("raw")) {
    const headers = new Headers();
    headers.set("content-type", text !== null ? "text/plain; charset=utf-8" : "application/octet-stream");
    if (text === null) {
      headers.set("content-disposition", `attachment; filename="${fileName.replace(/[^\w.\-]/g, "_")}"`);
    }
    headers.set("cache-control", "public, max-age=31536000, immutable");
    headers.set("x-content-type-options", "nosniff");
    headers.set("content-security-policy", "default-src 'none'; sandbox");
    return new Response(data, { headers });
  }

  const tabs = pkgTabs(name, version,
    safe === changelog ? "changelog" : safe === readme && !latest ? "readme" : "files",
    { latest, changelog, readme });

  const ext = fileName.includes(".") ? fileName.split(".").pop()!.toLowerCase() : "";
  const isMd = ["md", "markdown", "mdown", "mkd"].includes(ext) || /^(readme|changelog|changes|history|news)$/i.test(fileName);
  const isMermaid = ext === "mmd" || ext === "mermaid";
  const isImage = !!ASSET_MIME[ext];
  const renderable = isMd || isMermaid || ext === "svg";
  const sourceView = url.searchParams.get("view") === "source";
  const self = `${filesBase}/${encPath(safe)}`;

  // Line endings normalised once (CRLF and lone CR files count and show
  // their lines as LF ones do); the final newline ends the last line.
  const src = text === null ? "" : text.replace(/\r\n?/g, "\n");
  const srcBody = src.endsWith("\n") ? src.slice(0, -1) : src;
  const lines = text === null ? 0 : src === "" ? 0 : srcBody.split("\n").length;
  const facts = text !== null ? `${lines} line${lines === 1 ? "" : "s"} · ${fmtSize(data.length)}` : fmtSize(data.length);
  const links: string[] = [];
  if (renderable && text !== null) {
    links.push(sourceView ? `<a href="${self}">${isMd ? "Rendered" : "Image"}</a>` : `<a href="${self}?view=source">Source</a>`);
  }
  links.push(`<a href="${self}?raw=1">Raw</a>`);
  const head = `<div class=filehead><code>${esc(safe)}</code><span class=faint>${facts}</span>` +
    `<span class=spacer></span>${links.join(" · ")}</div>`;

  let body: string;
  if (isImage && !(ext === "svg" && sourceView)) {
    const src = `/files/${esc(name)}/${esc(version)}/${encPath(safe)}`;
    body = `<div class=fileimg><img src="${src}" alt="${esc(fileName)}"></div>`;
  } else if (text === null) {
    body = `<div class=filebody><p class=muted>Binary file (${fmtSize(data.length)}) — <a href="${self}?raw=1">download</a>.</p></div>`;
  } else if (data.length > MAX_VIEW_BYTES) {
    body = `<div class=filebody><p class=muted>This file is too large to show here — <a href="${self}?raw=1">view it raw</a>.</p></div>`;
  } else if (isMd && !sourceView) {
    const dir = safe.includes("/") ? safe.slice(0, safe.lastIndexOf("/")) : "";
    body = `<div class="readme filebody">${renderMarkdown(text, pkgResolver(name, version, dir))}</div>`;
  } else if (isMermaid && !sourceView) {
    body = `<div class=filebody>${mermaidBlock(text)}</div>`;
  } else {
    const lang = isMd ? "markdown" : isMermaid ? null : languageForPath(safe);
    const hl = highlightLines(srcBody, lang);
    body = `<pre class=src><code>${hl.map((l, i) => `<span class=l id=L${i + 1}>${l}</span>`).join("")}</code></pre>`;
  }

  const res = htmlPage(`${safe} — ${name} ${version} — NURL registry`,
    crumbs +
    `<h1>${esc(name)} <span class=ver>${esc(version)}</span></h1>` +
    (ver.yanked ? `<p class=bad>This version is yanked.</p>` : "") +
    tabs + head + body,
    200,
    {
      description: `${safe} in ${name} ${version}, a package for the NURL programming language.`,
      canonical: `${siteOrigin(env)}/packages/${name}/${version}/files/${encPath(safe)}`,
    });
  res.headers.set("cache-control", "public, max-age=86400, immutable");
  return res;
}

// GET /packages/<name>/<version>/api — nurldoc-rendered API docs for the
// release's src/*.nu modules. Version-pinned → immutable-cacheable.
async function handlePackageApi(env: Env, name: string, version: string): Promise<Response> {
  if (!NAME_RE.test(name) || !VERSION_RE.test(version)) {
    return htmlPage("not found", `<p>Invalid package or version.</p>`, 404);
  }
  const idx = await readIndex(env, name);
  const ver = idx.versions.find((v) => v.version === version);
  if (!ver) {
    return htmlPage("not found",
      `<p><a href="/packages/${esc(name)}">← ${esc(name)}</a></p><p>Version not found.</p>`, 404);
  }
  const obj = await env.REG_BUCKET.get(`pkgs/${name}/${name}-${version}.tar.gz`);
  if (!obj || !obj.body) {
    return htmlPage("not found",
      `<p><a href="/packages/${esc(name)}">← ${esc(name)}</a></p><p>Tarball missing.</p>`, 404);
  }
  let ab: Uint8Array;
  try {
    ab = await gunzipBounded(obj.body);
  } catch (e) {
    return htmlPage("too large", `<p>This release's archive is too large to document.</p>`, 413);
  }
  const mods = listTarSrcModules(ab);
  const allFiles = listTarFiles(ab);
  let bodyHtml =
    `<p class=crumbs><a href="/">Packages</a> / <a href="/packages/${esc(name)}">${esc(name)}</a> /</p>` +
    `<h1>${esc(name)} <span class=ver>${esc(version)}</span> API</h1>` +
    `<p class=muted>${mods.length} module(s) · <a href="/packages/${esc(name)}/${esc(version)}/files">files</a>` +
    (ver.yanked ? ` · <span class=bad>yanked</span>` : "") + `</p>` +
    pkgTabs(name, version, "api", { latest: isLatest(idx, version), changelog: changelogPath(allFiles), readme: readmePath(allFiles) });
  if (mods.length === 0) {
    bodyHtml += `<p class=muted>No <code>src/*.nu</code> modules in this release.</p>`;
  } else {
    const md = mods.map((m) => renderNurldoc(m.text, m.path.replace(/^src\//, "")))
      .join("\n\n---\n\n");
    bodyHtml += `<div class="readme">${renderMarkdown(md)}</div>`;
  }
  const res = htmlPage(`${name} ${version} API — NURL registry`, bodyHtml, 200, {
    description: `API reference for ${name} ${version}: ${mods.map((m) => m.path.replace(/^src\//, "")).join(", ").slice(0, 200)}`,
    canonical: `${siteOrigin(env)}/packages/${name}/${version}/api`,
  });
  res.headers.set("cache-control", "public, max-age=86400, immutable");
  return res;
}

// GET /sitemap.xml — the catalog, every package page, and the latest
// release's API and files pages, so crawlers find all of them without
// following the search form.
async function handleSitemap(env: Env): Promise<Response> {
  const rows = await env.REG_DB.prepare(
    `SELECT p.name AS name, v.version AS version, v.published_at AS published_at
       FROM packages p
       LEFT JOIN versions v ON v.name = p.name AND v.yanked = 0 AND v.pending = 0
        AND v.published_at = (SELECT MAX(v2.published_at) FROM versions v2
                               WHERE v2.name = p.name AND v2.yanked = 0 AND v2.pending = 0)
      ORDER BY p.name`,
  ).all<{ name: string; version: string | null; published_at: number | null }>();
  const origin = siteOrigin(env);
  const xe = (s: string) => s.replace(/[&<>"']/g, (c) =>
    ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&apos;" }[c]!));
  const url = (loc: string, lastmod?: string, priority?: string) =>
    `<url><loc>${xe(loc)}</loc>${lastmod ? `<lastmod>${lastmod}</lastmod>` : ""}` +
    `${priority ? `<priority>${priority}</priority>` : ""}</url>`;
  let newest = 0;
  const seen = new Set<string>();
  const parts: string[] = [];
  for (const r of rows.results ?? []) {
    if (seen.has(r.name)) continue;
    seen.add(r.name);
    const lm = r.published_at ? new Date(r.published_at).toISOString().slice(0, 10) : undefined;
    if (r.published_at && r.published_at > newest) newest = r.published_at;
    parts.push(url(`${origin}/packages/${r.name}`, lm, "0.8"));
    if (r.version) {
      parts.push(url(`${origin}/packages/${r.name}/${r.version}/api`, lm, "0.5"));
      parts.push(url(`${origin}/packages/${r.name}/${r.version}/files`, lm, "0.3"));
    }
  }
  const body =
    `<?xml version="1.0" encoding="UTF-8"?>\n` +
    `<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">` +
    url(`${origin}/`, newest ? new Date(newest).toISOString().slice(0, 10) : undefined, "1.0") +
    parts.join("") + `</urlset>\n`;
  return new Response(body, {
    headers: { "content-type": "application/xml; charset=utf-8", "cache-control": "public, max-age=3600" },
  });
}

async function handleSearch(req: Request, url: URL, env: Env): Promise<Response> {
  if (!(await rateLimit(env, `search:${clientIp(req)}`, rlNum(env.RL_SEARCH_PER_MIN, 120), 60_000))) {
    return json({ error: "rate_limited" }, 429, { "retry-after": "60" });
  }
  const q = (url.searchParams.get("q") ?? "").toLowerCase().slice(0, 64);
  const rows = await env.REG_DB.prepare(
    `SELECT p.name AS name, ${LATEST_SUBQUERY} AS latest, p.description AS description, p.symbols AS symbols
       FROM packages p WHERE ${MATCH_Q} ORDER BY p.name LIMIT 50`,
  ).bind(q).all<CatalogRow>();
  return json({
    results: (rows.results ?? []).map((r) => {
      // Which of this package's symbols the query hit — so a caller that
      // searched "gqa attention" sees it matched via `nn_gqa_attention`,
      // not just that `nn` came back. (Only when the match wasn't on name.)
      const matched = q && r.symbols
        ? r.symbols.split(/\s+/).filter((sym) => sym.toLowerCase().includes(q)).slice(0, 12)
        : [];
      return { name: r.name, version: r.latest, description: r.description ?? "", matched_symbols: matched };
    }),
  });
}

// GET /api/v1/catalog — every package with the fields a search matches
// (name, description, the src/*.nu symbol index) and the latest version,
// in name order. A client that holds this answers /api/v1/search itself
// with no round trip per term: the playground's nurl_api / nurl_grep keep
// it warm and match exactly as handleSearch does (stdlib/ext/mcp_search.nu
// __ms_cat_search_locked). ~65 packages, symbols capped at 8000 chars each.
async function handleCatalogJson(req: Request, env: Env): Promise<Response> {
  if (!(await rateLimit(env, `catalog:${clientIp(req)}`, rlNum(env.RL_SEARCH_PER_MIN, 120), 60_000))) {
    return json({ error: "rate_limited" }, 429, { "retry-after": "60" });
  }
  const rows = await env.REG_DB.prepare(
    `SELECT p.name AS name, ${LATEST_SUBQUERY} AS latest, p.description AS description, p.symbols AS symbols
       FROM packages p ORDER BY p.name`,
  ).all<CatalogRow>();
  return json(
    {
      results: (rows.results ?? []).map((r) => ({
        name: r.name, version: r.latest, description: r.description ?? "", symbols: r.symbols ?? "",
      })),
    },
    200,
    { "cache-control": "public, max-age=60" },
  );
}

// Public counts — powers the "registry packages" figure on nurl-lang.org
// (injected at build time by tools/gen-site-facts.sh). CORS-open and briefly
// cached so it's also safe to read from a browser.
async function handleStats(env: Env): Promise<Response> {
  const pkgs = await env.REG_DB.prepare(`SELECT COUNT(*) AS n FROM packages`).first<{ n: number }>();
  const vers = await env.REG_DB.prepare(
    `SELECT COUNT(*) AS n FROM versions WHERE yanked = 0 AND pending = 0`,
  ).first<{ n: number }>();
  return json(
    { packages: pkgs?.n ?? 0, versions: vers?.n ?? 0 },
    200,
    { "access-control-allow-origin": "*", "cache-control": "public, max-age=300" },
  );
}

// ── Yank / unyank (owner-only) + token revoke ─────────────────────────

async function handleYank(req: Request, env: Env, yank: boolean): Promise<Response> {
  const user = await userFromAuth(req, env);
  if (!user) return json({ error: "unauthorized" }, 401);
  const name = (req.headers.get("x-nurl-package") ?? "").toLowerCase();
  const version = req.headers.get("x-nurl-version") ?? "";
  if (!NAME_RE.test(name)) return json({ error: "invalid_name" }, 400);
  if (!VERSION_RE.test(version)) return json({ error: "invalid_version" }, 400);
  if (user.tokenPkgs && !user.tokenPkgs.includes(name)) {
    return json({ error: "token_scope" }, 403);
  }
  const owner = await env.REG_DB.prepare(`SELECT owner_user_id FROM packages WHERE name = ?`)
    .bind(name).first<{ owner_user_id: number }>();
  if (!owner) return json({ error: "not_found" }, 404);
  if (owner.owner_user_id !== user.id) return json({ error: "not_owner" }, 403);
  const res = await env.REG_DB.prepare(
    `UPDATE versions SET yanked = ? WHERE name = ? AND version = ? AND pending = 0`,
  ).bind(yank ? 1 : 0, name, version).run();
  if ((res.meta?.changes ?? 0) === 0) return json({ error: "version_not_found" }, 404);
  await updateIndex(env, name, (idx) => {
    for (const v of idx.versions) if (v.version === version) v.yanked = yank;
  });
  return json({ ok: true, name, version, yanked: yank });
}

async function handleRevoke(req: Request, env: Env): Promise<Response> {
  const m = (req.headers.get("authorization") ?? "").match(/^Bearer\s+(.+)$/i);
  if (!m) return json({ error: "unauthorized" }, 401);
  const hash = await hashToken(m[1].trim(), env.TOKEN_PEPPER);
  const res = await env.REG_DB.prepare(`DELETE FROM tokens WHERE token_hash = ?`).bind(hash).run();
  if ((res.meta?.changes ?? 0) === 0) return json({ error: "unknown_token" }, 401);
  return json({ ok: true, revoked: true });
}

function handleLogin(env: Env): Response {
  const state = randomToken().slice(0, 24);
  const u = new URL("https://github.com/login/oauth/authorize");
  u.searchParams.set("client_id", env.GITHUB_CLIENT_ID);
  u.searchParams.set("scope", "read:user");
  u.searchParams.set("redirect_uri", `${env.REGISTRY_URL}/auth/callback`);
  u.searchParams.set("state", state);
  return new Response(null, {
    status: 302,
    headers: {
      location: u.toString(),
      "set-cookie": `nurlreg_state=${state}; HttpOnly; Secure; SameSite=Lax; Path=/; Max-Age=600`,
    },
  });
}

// Tokens minted via OAuth (and by default via /api/v1/token/new) live 90
// days — long enough that rotation isn't a nuisance, short enough that a
// leaked token doesn't work forever.
const TOKEN_TTL_MS = 90 * 24 * 3_600_000;

async function handleCallback(req: Request, env: Env): Promise<Response> {
  if (!(await rateLimit(env, `mint:${clientIp(req)}`, rlNum(env.RL_MINT_PER_HOUR, 10), 3_600_000))) {
    return json({ error: "rate_limited" }, 429, { "retry-after": "3600" });
  }
  const url = new URL(req.url);
  const code = url.searchParams.get("code");
  const state = url.searchParams.get("state");
  const cookie = (req.headers.get("cookie") ?? "").match(/nurlreg_state=([^;]+)/);
  if (!code || !state || !cookie || cookie[1] !== state) {
    return json({ error: "bad_oauth_state" }, 400);
  }

  const tokRes = await fetch("https://github.com/login/oauth/access_token", {
    method: "POST",
    headers: { "content-type": "application/json", accept: "application/json" },
    body: JSON.stringify({
      client_id: env.GITHUB_CLIENT_ID,
      client_secret: env.GITHUB_CLIENT_SECRET,
      code,
      redirect_uri: `${env.REGISTRY_URL}/auth/callback`,
    }),
  });
  const tok = (await tokRes.json()) as { access_token?: string };
  if (!tok.access_token) return json({ error: "oauth_exchange_failed" }, 502);

  const ghUser = (await (await fetch("https://api.github.com/user", {
    headers: { authorization: `Bearer ${tok.access_token}`, "user-agent": "nurl-registry" },
  })).json()) as { id: number; login: string };
  if (!ghUser.id) return json({ error: "github_user_failed" }, 502);

  const now = Date.now();
  await env.REG_DB.prepare(
    `INSERT INTO users (github_id, login, created_at) VALUES (?, ?, ?)
     ON CONFLICT(github_id) DO UPDATE SET login = excluded.login`,
  ).bind(ghUser.id, ghUser.login, now).run();
  const user = await env.REG_DB.prepare(`SELECT id FROM users WHERE github_id = ?`)
    .bind(ghUser.id).first<{ id: number }>();

  const token = randomToken();
  const expires = now + TOKEN_TTL_MS;
  await env.REG_DB.prepare(
    `INSERT INTO tokens (user_id, token_hash, name, created_at, expires_at) VALUES (?, ?, ?, ?, ?)`,
  ).bind(user!.id, await hashToken(token, env.TOKEN_PEPPER), "cli", now, expires).run();

  return htmlPage(
    "NURL registry — token",
    `<h1>Signed in as ${ghUser.login}</h1>` +
      `<p>Your publish token (shown once — store it now):</p>` +
      `<pre style="user-select:all">${token}</pre>` +
      `<p>Use it with nurlpkg:</p>` +
      `<pre>export NURL_TOKEN=${token}\nnurlpkg publish</pre>` +
      `<p>This token expires on <b>${new Date(expires).toISOString().slice(0, 10)}</b> ` +
      `(90 days) — sign in again to rotate it. For CI, mint a token restricted to ` +
      `specific packages with <code>POST /api/v1/token/new</code>.</p>`,
  );
}

// POST /api/v1/token/new — mint a scoped token from an existing full token.
// Body: { name?, pkgs?: string[], ttl_days?: number }. `pkgs` restricts the
// new token to those package names (the CI use case: a token that can
// publish exactly one package). Only an UNSCOPED token may mint (a scoped
// token minting a broader one would be privilege escalation). The plaintext
// is returned once and never stored.
async function handleTokenNew(req: Request, env: Env): Promise<Response> {
  const user = await userFromAuth(req, env);
  if (!user) return json({ error: "unauthorized" }, 401);
  if (user.tokenPkgs) return json({ error: "scoped_token_cannot_mint" }, 403);
  if (!(await rateLimit(env, `tok:${user.id}`, rlNum(env.RL_TOKEN_NEW_PER_HOUR, 10), 3_600_000))) {
    return json({ error: "rate_limited" }, 429, { "retry-after": "3600" });
  }
  let body: { name?: unknown; pkgs?: unknown; ttl_days?: unknown };
  try { body = await req.json(); } catch { return json({ error: "bad_json" }, 400); }
  const label = typeof body.name === "string" && body.name.length <= 64 ? body.name : "scoped";
  let pkgs: string[] | null = null;
  if (body.pkgs !== undefined) {
    if (!Array.isArray(body.pkgs) || body.pkgs.length === 0 || body.pkgs.length > 32 ||
        !body.pkgs.every((p) => typeof p === "string" && NAME_RE.test(p))) {
      return json({ error: "bad_pkgs" }, 400);
    }
    pkgs = body.pkgs as string[];
  }
  const ttlDays = typeof body.ttl_days === "number" && body.ttl_days >= 1 && body.ttl_days <= 365
    ? Math.floor(body.ttl_days) : 90;

  const now = Date.now();
  const expires = now + ttlDays * 24 * 3_600_000;
  const token = randomToken();
  await env.REG_DB.prepare(
    `INSERT INTO tokens (user_id, token_hash, name, created_at, expires_at, pkgs)
     VALUES (?, ?, ?, ?, ?, ?)`,
  ).bind(user.id, await hashToken(token, env.TOKEN_PEPPER), label, now, expires,
         pkgs ? pkgs.join(",") : null).run();
  return json({ ok: true, token, expires_at: expires, pkgs });
}

export default {
  async fetch(req: Request, env: Env): Promise<Response> {
    // HEAD is GET without the body — crawlers and link checkers probe with
    // it, and a 404 there reads as "this page does not exist".
    if (req.method === "HEAD") {
      const res = await route(new Request(req.url, { method: "GET", headers: req.headers }), env);
      return new Response(null, { status: res.status, headers: res.headers });
    }
    return route(req, env);
  },
} satisfies ExportedHandler<Env>;

async function route(req: Request, env: Env): Promise<Response> {
  const url = new URL(req.url);
  const path = url.pathname;

  if (req.method === "GET") {
    if (path === "/") return handleCatalog(url, env);
    if (path === "/favicon.svg" || path === "/favicon.ico") {
      return new Response(FAVICON_SVG, {
        headers: {
          "content-type": "image/svg+xml; charset=utf-8",
          "cache-control": "public, max-age=86400",
        },
      });
    }
    const sponsorLogo = SPONSOR_LOGOS[path];
    if (sponsorLogo) {
      return new Response(sponsorLogo, {
        headers: {
          "content-type": "image/svg+xml; charset=utf-8",
          "cache-control": "public, max-age=86400",
        },
      });
    }
    if (path === "/robots.txt") {
      // Every crawler — search engines and AI agents alike — may read
      // every page.
      return new Response(`User-agent: *\nAllow: /\n\nSitemap: ${siteOrigin(env)}/sitemap.xml\n`, {
        headers: { "content-type": "text/plain; charset=utf-8", "cache-control": "public, max-age=3600" },
      });
    }
    if (path === "/sitemap.xml") return handleSitemap(env);
    if (path === "/login") return handleLogin(env);
    if (path === "/auth/callback") return handleCallback(req, env);
    if (path === "/api/v1/search") return handleSearch(req, url, env);
    if (path === "/api/v1/catalog") return handleCatalogJson(req, env);
    if (path === "/api/v1/stats") return handleStats(env);
    if (path.startsWith("/packages/")) {
      let rest: string;
      try { rest = decodeURIComponent(path.slice("/packages/".length)); }
      catch { return htmlPage("not found", `<p>Invalid path.</p>`, 400); }
      // /packages/<name>/<version>/files — the tarball's file listing.
      const m = rest.match(/^([^/]+)\/([^/]+)\/files\/?$/);
      if (m) return handlePackageFiles(env, m[1].toLowerCase(), m[2]);
      // /packages/<name>/<version>/files/<path> — one file, viewed.
      const mf = rest.match(/^([^/]+)\/([^/]+)\/files\/(.+)$/);
      if (mf) return handlePackageFileView(env, url, mf[1].toLowerCase(), mf[2], mf[3]);
      // /packages/<name>/<version>/api — nurldoc API docs.
      const ma = rest.match(/^([^/]+)\/([^/]+)\/api$/);
      if (ma) return handlePackageApi(env, ma[1].toLowerCase(), ma[2]);
      return handlePackageDetail(env, rest.toLowerCase());
    }
    if (path.startsWith("/index/") && path.endsWith(".json")) {
      const name = path.slice("/index/".length, -".json".length).toLowerCase();
      if (!NAME_RE.test(name)) return json({ error: "invalid_name" }, 400);
      return serveR2(env, `index/${name}.json`, "application/json");
    }
    if (path.startsWith("/files/")) {
      // /files/<name>/<version>/<relpath> — a README image from the tarball.
      const rest = path.slice("/files/".length);
      const s1 = rest.indexOf("/");
      const s2 = s1 < 0 ? -1 : rest.indexOf("/", s1 + 1);
      if (s1 < 0 || s2 < 0) return json({ error: "bad_path" }, 400);
      const fname = decodeURIComponent(rest.slice(0, s1)).toLowerCase();
      const fver = decodeURIComponent(rest.slice(s1 + 1, s2));
      const frel = decodeURIComponent(rest.slice(s2 + 1));
      return handleFile(env, fname, fver, frel);
    }
    if (path.startsWith("/pkgs/")) {
      // pkgs/<name>/<file>.tar.gz (+ optional .minisig) — reject traversal.
      if (path.includes("..")) return json({ error: "bad_path" }, 400);
      if (path.endsWith(".tar.gz.minisig")) return serveR2(env, path.slice(1), "text/plain");
      if (path.endsWith(".tar.gz")) return serveR2(env, path.slice(1), "application/gzip");
      return json({ error: "bad_path" }, 400);
    }
    return json({ error: "not_found" }, 404);
  }

  if (req.method === "POST") {
    if (path === "/api/v1/publish") return handlePublish(req, env);
    if (path === "/api/v1/yank") return handleYank(req, env, true);
    if (path === "/api/v1/unyank") return handleYank(req, env, false);
    if (path === "/api/v1/revoke") return handleRevoke(req, env);
    if (path === "/api/v1/token/new") return handleTokenNew(req, env);
    if (path === "/api/v1/admin/sign-backfill") return handleSignBackfill(req, env);
    if (path === "/api/v1/admin/desc-backfill") return handleDescBackfill(req, env);
    if (path === "/api/v1/admin/symbols-backfill") return handleSymbolsBackfill(req, env);
  }
  return json({ error: "not_found" }, 404);
}
