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
| `invalidate-location` | 9111 §4.4 | The Location of an unsafe method's response is not invalidated (the RFC says MAY). |
| `invalidate-content-location` | 9111 §4.4 | The Content-Location of an unsafe method's response is not invalidated either (MAY). |

There is no disk tier yet, so no case tests one.

## Known bugs

None. The four this suite found when it was written are fixed: only-if-cached with a stale entry (§5.2.1.7), and a 304's fields replacing the stored ones, including Cache-Control and a stored Expires the 304 does not repeat (§4.3.4). A case listed here stays `KNOWN-BUG` until its fix lands, which keeps the suite green.
