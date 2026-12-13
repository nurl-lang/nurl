# nproxy response cache: RFC 9111 conformance

`tests/cache_conformance.sh` runs a ported subset of the shared-cache
tests of [cache-tests.fyi](https://github.com/http-tests/cache-tests)
through nproxy's response cache. The cases port the semantics of those
tests, not their code. The origin is `tests/support/conformance_origin.nu`:
each case writes the responses it wants into its request target, and the
origin counts the requests for each case and checks the conditional
fields they carry.

```sh
packages/nproxy/tests/cache_conformance.sh             # every case
packages/nproxy/tests/cache_conformance.sh reval-etag  # named cases
```

The script prints one line per case and a summary: `ok`, `DEVIATION`
(listed below), `KNOWN-BUG` (listed below until it is fixed) or `FAIL`.
It exits 1 on a `FAIL`. That covers a case that fails and is not listed,
and also a listed case that passes now, which means its entry should
come off the list. CI runs it in the `build-gates-2` job.

## What it covers

144 cases:

- **Freshness** (§4.2): max-age, s-maxage (it wins over max-age either
  way), Expires against Date, an invalid Expires, max-age over Expires,
  invalid, negative, quoted, duplicated and huge max-age values,
  directive case, unknown directives, heuristic freshness by status
  code and `public`.
- **Age** (§4.2.3, §5.1): Age on a hit, the stored Age, Age growing
  while stored, invalid, negative and list-valued Age, apparent age
  from Date.
- **Storability** (§3): no-store, private, Authorization (and the
  public / s-maxage / must-revalidate exceptions), Vary: \*, no-cache
  with and without a validator, hop-by-hop fields, and 14 status codes
  with explicit freshness.
- **Request directives** (§5.2.1): max-age, min-fresh, max-stale (and
  must-revalidate / proxy-revalidate / s-maxage overriding it),
  no-cache, Pragma, no-store, only-if-cached.
- **Revalidation** (§4.3): If-None-Match (strong and weak) and
  If-Modified-Since sent upstream, a 304 freshening the entry and
  updating its fields, a 200 replacing it, and the client's own
  conditionals answered from a fresh entry.
- **Vary** (§4.1): match, mismatch, an absent field, whitespace
  around values, name case, two fields, two field lines, two variants
  kept at once, a request field on two lines.
- **Invalidation** (§4.4): POST, PUT, DELETE and PATCH. A POST answered
  500 does not invalidate, nor does a HEAD or a POST to another URL.
  Location and Content-Location are also checked.
- **RFC 5861**: stale-while-revalidate inside and past its window, and
  stale-if-error for 500/502/503/504, past its window, as a request
  directive, under must-revalidate, and when the origin succeeds.
- **Other**: HEAD answered from a GET entry, the cache key (path, host
  case), Cache-Status (RFC 9211).

## Deviations

Each case asserts the full behaviour as cache-tests counts it. These are
the cases where nproxy does otherwise, either by choice or because the
feature is not there yet:

| case | RFC | nproxy |
|------|-----|--------|
| `store-set-cookie` | 9111 §3, §7.3 | A response with Set-Cookie is never stored. This is a choice: a shared cache must not hand one client's cookie to another. |
| `store-private-qualified` | 9111 §5.2.2.7 | `private="f"` is treated as unqualified `private`, so the response is not stored. This is a choice. |
| `nocache-qualified` | 9111 §5.2.2.4 | `no-cache="f"` is treated as unqualified `no-cache`, so the response is revalidated before every reuse. This is a choice, and the RFC notes that caches commonly do this. |
| `head-stored` | 9110 §9.3.2 | A HEAD response is never stored itself. A HEAD is answered from a stored GET. This is a choice. |
| `range-from-stored` | 9111 §3.4, 9110 §14 | A Range request goes to the upstream and is not answered from a stored complete response. Not implemented yet. |
| `swr-background-refresh` | RFC 5861 §3 | Inside the stale-while-revalidate window the stale entry is served, but no background revalidation starts. Not implemented yet. |
| `invalidate-location` | 9111 §4.4 | The Location of an unsafe method's response is not invalidated (the RFC says MAY). |
| `invalidate-content-location` | 9111 §4.4 | The Content-Location of an unsafe method's response is not invalidated either (MAY). |
| `req-max-age-0` | 9111 §5.2.1.1 | A request with `max-age=0` is answered by an entry whose age is 0, because 0 ≤ 0 under the RFC's literal reading. cache-tests' check `ccreq-ma0` (kind `check`, not required) expects a revalidation instead. |

There is no disk tier yet, so no case tests one.

## Known bugs

These are real bugs, not choices. Each stays listed as `KNOWN-BUG` until
it is fixed, which keeps the suite green.

| case | RFC | observed |
|------|-----|----------|
| `req-only-if-cached-stale` | 9111 §5.2.1.7 | With a stale entry stored, an `only-if-cached` request goes upstream as a revalidation. It should get a 504, or the stale entry where max-stale allows it. |
| `reval-304-updates-fields` | 9111 §4.3.4 | A 304's header fields do not replace the stored ones. After the 304, the client still sees the old values. |
| `reval-304-updates-cc` | 9111 §4.3.4 | The same bug seen on Cache-Control: the 304's Cache-Control sets the new freshness, but the client is served the old field. |
| `reval-304-keeps-expires` | 9111 §4.3.4, §4.2.1 | After a 304, freshness is computed from the 304's Expires alone. A stored Expires that the 304 does not repeat is lost. |
