# Changelog

## [0.6.2] — 2026-12-29

- The server's certificate is checked in 4 GB of memory and two thirds of the
  time, with nurl-cert 0.29.0 (AGORA-1407). The program is the same.

## [0.6.1] — 2026-12-24

- `tests/differential.py` compares zones that have a child on the same server,
  too.
- The README says on which systems it runs.

## [0.6.0] — 2026-12-24

- `--share-port`: several processes serve on one port, one for each core.
- `tests/bench.py` compares speed, latency and memory with NSD and Knot.
- A referral has the address of a name server that only a wildcard below the
  zone cut holds. The generated zones of `tests/differential.py` have such
  servers now.
- `--rate` lets as many responses go at once as it says, not one more.

## [0.5.0] — 2026-12-24

- Response rate limiting (`--rate`): over UDP a network gets so many responses
  a second of one kind; of the others every second one is sent cut, so that a
  real client can ask over TCP.
- SIGHUP reads the zone files again. The new zones are served if all of them
  are good, else the old ones stay.

## [0.4.0] — 2026-12-24

Requires NURL 0.106.0 (`stdlib/std/hostio.nu`).

- `src/main.nu`, the server: UDP in batches of up to 64, and TCP (RFC 7766)
  with limits on connections, connections of one network, size and time.
- It opens its sockets, becomes the user of `--user` for good, and then reads
  its zones. `--check` only reads them.
- The server has a certificate of its own: `N.cap` proved (it starts no
  program, writes no file, opens no connection), `M.safe` and `M.leak`
  conditional on 14 runtime calls that the README lists.
- Tests of the sockets, a load test with floods, slow clients and packet loss,
  and TCP streams in the fuzz test.

## [0.3.0] — 2026-12-24

- The engine answers for all that a zone says: NXDOMAIN and NODATA with the SOA
  record (RFC 2308), wildcards and empty non-terminals (RFC 4592), CNAME chains
  within the zone, referrals with glue (RFC 9471), the parent's DS records, and
  one record set for ANY (RFC 8482).
- `tests/answer_test.py`, and `tests/differential.py`, which compares the
  answers with NSD's and Knot's on generated zones.
- `tests/mutants.py`: memory mistakes put into the engine on purpose are
  refused.
- The package's workflow ships the engine with its certificate and verifies
  both on another machine.

## [0.2.0] — 2026-12-23

- Zone files (RFC 1035 §5): `$ORIGIN`, `$TTL`, 25 record types in their text
  form and any type by RFC 3597. A zone that is not good is refused with its
  line and the reason.
- The engine answers for the names and types its zones hold, with compressed
  names and truncation. What a zone does not hold, aliases, wildcards and
  referrals get SERVFAIL.
- `src/engine.nu` takes its zones as arguments, so its certificate says that it
  reads its command line and files.
- `tests/zone_test.py` and `tests/fuzz.py`.

## [0.1.0] — 2026-12-23

Requires NURL 0.106.0 (`stdlib/net/dnswire.nu`).

- The engine's first part: it reads a request's header, question and EDNS
  record and answers FORMERR, NOTIMP, BADVERS or REFUSED. It holds no zone.
- `src/engine.nu`, the engine as a program of its own (requests in hex on
  standard input), with a certificate: no memory it does not own is read or
  written, everything allocated is released, and no input stops it with an
  error.
