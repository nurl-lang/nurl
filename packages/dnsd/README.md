# dnsd

An authoritative DNS server in pure NURL. It answers for the zones it is
given; it never resolves, forwards or caches.

It is built so that its memory safety can be proved, not only tested: the
part that reads what strangers send is a function from bytes to bytes, over
flat vectors of numbers, and `nurl --certify` turns it into theorems that
Lean's kernel checks.

## Run it

```sh
nurl install dnsd
dnsd --check example.com example.com.zone      # read the zone, say what is wrong
sudo dnsd --user nobody example.com example.com.zone example.org example.org.zone
```

| option | |
|---|---|
| `--listen <address>` | a numeric address to serve on; may be given again. Default: every address, IPv6 and IPv4 |
| `--port <n>` | default 53, UDP and TCP |
| `--user <name>` | become this user once the sockets are open |
| `--rate <n>` | UDP responses a second of one kind to one network; default 200, 0 is no limit |
| `--tcp-connections <n>` | TCP connections at once; default 100. Each takes 70 KB from the start |
| `--tcp-per-network <n>` | of one network; default 20 |
| `--tcp-idle <seconds>` | for a request to be here whole, or a response taken; default 10 |
| `--share-port` | let other processes serve on the port too (SO_REUSEPORT); see Speed |
| `--check` | read the zones and end; exit code 1 if one is not good |

It is written for Linux, macOS and FreeBSD and tested on Linux; of the other two
the module its sockets come from (`stdlib/std/hostio.nu`) is tested there. On
Windows it builds, but every call that opens a socket or a file fails.

SIGHUP reads every zone file again; the new zones are served if all of them
are good, else the old ones stay and standard error says why. There is one
thread, so requests wait while it reads: 0.01 s for a zone of 10,000 hosts,
0.9 s for one of a million, and in that time both images are in memory.
SIGTERM and SIGINT end the server.

**Its rights.** It opens its sockets first, then becomes the user of `--user`
for good (user, group and no other groups; on Linux it also sets
`no_new_privs`), and only then reads the zone files. So that user must be able
to read them, and a reload does. It never writes a file. Without `--user` it
stays who it was started as; do not leave it root.

## What it does

### Requests

`respond` (`src/answer.nu`) takes the zones and the bytes of a request, and
writes the response:

| the request | the response |
|---|---|
| fewer than 12 bytes, or a response itself (QR set) | none |
| an opcode other than QUERY | NOTIMP |
| a question count other than 1 (RFC 9619), records in the answer or authority section, a question name that is malformed, longer than 255 bytes or compressed, another record's name that is malformed or longer than 255 bytes, a record that ends past the message, a second or malformed OPT record | FORMERR |
| an EDNS version other than 0 | BADVERS (RFC 6891) |
| a name in no zone, a class other than IN and ANY, a zone transfer (AXFR, IXFR) | REFUSED |
| a question type that is none: OPT, TKEY, TSIG | FORMERR |
| MAILA, MAILB | NOTIMP |
| a name in a zone | the answer |

The answer is what RFC 1034 §4.3.2 says, with these points:

- **No such name, or nothing of the type**: NXDOMAIN or NOERROR with the zone's
  SOA record, its TTL the lesser of its own and its last field (RFC 2308). A
  name that exists only as a part of others exists.
- **Wildcards** as RFC 4592 has them.
- **Aliases**: a CNAME record is followed while its target lies in the same
  zone, at most 16 times. The last name's code counts (RFC 6604).
- **Delegation**: the NS records of the zone cut, without AA, and the addresses
  this zone has for the servers. Those below the cut must fit, or TC is set
  (RFC 9471); the others are left out when there is no room. The DS record of
  a child is answered by its parent.
- **ANY** gets one record set (RFC 8482). An answer to class ANY never has AA
  (RFC 1035 §6.2).
- A response has no additional records but those of a referral and OPT.

Names in a response are compressed. A response larger than the client takes,
and over UDP than 1232 bytes, is cut to its question and has TC set.

Another record's name is read for its form only: its labels and its length are
checked, and a compression pointer ends it. The engine does not follow the
pointer or check where it points, since it uses no name but the question's.

A question that could be read comes back byte for byte, so its case is kept; a
response to an opcode that is not served, or to a malformed question, holds
none. An OPT record that could be read gets one back, with the DO bit it had
(RFC 3225).

### UDP and TCP

- One thread waits for all sockets (`src/main.nu`). UDP requests are taken up
  to 64 at once and their responses sent the same way (`src/udp.nu`).
- An answer goes from the address that was asked. A request from port 0 gets
  none.
- UDP responses have at most 1232 bytes, so that the network need not cut them
  into pieces (RFC 9715), and the system is told not to act on a reported
  smaller path.
- TCP (RFC 7766): requests on a connection are answered in order, any number of
  them. A request may have 4096 bytes. A connection whose request is not here
  whole, or whose response is not taken, within `--tcp-idle` is closed, however
  many single bytes come or go in that time. When all rows are taken the
  connection that is due first makes room for a new one, and a network with
  `--tcp-per-network` connections makes room among its own.
- **Response rate limiting** (`src/rate.nu`): over UDP a network (/24 of IPv4,
  /56 of IPv6) gets `--rate` responses a second of one kind: the records of one
  name, NXDOMAIN of one zone, or any error. After a quiet second as many can go
  at once, so no second has more than twice that many. Of those over the limit
  every second one is sent cut with TC, no longer than its request, so that a
  real client can ask over TCP, and the others not at all. The table has 65,536
  rows and never grows. New zones start with new limits.

## Zone files

`zone_add` (`src/load.nu`) reads one zone from the text of its file (RFC 1035
§5) into the image all lookups use: flat vectors, records as they are sent, a
hash table of names. A lookup's cost depends on the length of the name, not on
the size of the zone.

- `$ORIGIN` and `$TTL` are read; TTLs may have parts (`1h30m`). `$INCLUDE` and
  other directives are refused.
- Types with a text form of their own: A, NS, CNAME, SOA, PTR, HINFO, MX, TXT,
  RP, AFSDB, AAAA, SRV, NAPTR, KX, DS, SSHFP, DNSKEY, TLSA, SMIMEA, CDS,
  CDNSKEY, OPENPGPKEY, SPF, URI, CAA. Data of any type can be written
  `\# <length> <hex>` (RFC 3597), and a type without a name here
  `TYPE<number>`.
- The class is IN.
- A zone is refused, with the line and the reason, when a record is not well
  formed or lies outside it, when it has no SOA or NS record, or when a name
  has a CNAME record and another one. So are signed zones (RRSIG, NSEC, NSEC3),
  DNAME records, NS records at a wildcard, and record sets larger than a
  response.
- An address part with a leading zero (`192.0.2.01`) is refused: programs do
  not agree on what it means.

`src/engine.nu` reads a zone file up to its first zero byte; the server reads
all of it.

## What is proved

There are two certificates, each about a whole program.

**The engine** (`src/engine.nu`): zones from the files its arguments name,
requests in hex on standard input, responses on standard output. Everything
that reads what strangers send, and the zone parser, is in it.

| claim | status | what it says |
|---|---|---|
| `M.safe` | proved | on no run does it read or write memory it does not own: no use after free, no double free, no access out of bounds |
| `M.leak` | proved | a run that ends has released everything it allocated |
| `N.cap` | proved | it can read its arguments, files and standard input, write to standard output and standard error, and stop with an error; it writes no file, opens no connection and starts no program |
| `Cert.elab` | proved | the term the theorems are about is the one Lean's kernel builds from the compiler's core IR |

**The server** (`src/main.nu`): the same engine with its sockets.

| claim | status | what it says |
|---|---|---|
| `M.safe`, `M.leak` | **conditional** | the same two sentences, if the 15 runtime calls below do what the table there says of them |
| `N.cap` | proved | outside its own memory it can write to standard output and standard error, read files, accept network connections and use them, close descriptors it holds, handle signals, change the user it runs as, read its command line, the clock and the system's randomness. It never starts a program, writes a file or opens a connection |
| `Cert.elab` | proved | as above |

nurl-cert writes `proved` for the server's `M.safe` and `M.leak` too, with the
15 calls among their premises: the theorem is checked, its premises are not. So
here it is called conditional.

`proved` means a theorem checked by Lean's kernel on Lean's three standard
axioms. All functions of both programs are covered; none is `unsafe`. For each
of them Lean's kernel also checks that the LLVM IR nurlc wrote releases on
every path what the model releases (`Drops.lean`).

### What the server's certificate assumes

Sockets, files, signals and the clock are C, and Lean does not see C. The
server reaches them by 15 calls and no others: 14 of `stdlib/std/hostio.nu`,
and the clock. A certificate over them is conditional: these are the
conditions. Each is a row `lib-summary:… [assumed]` of the bundle's ledger. In
all of them the C code keeps no pointer it was handed, and a number that names
no open socket or file is an error.

| call | what it is trusted for |
|---|---|
| `host_udp_open`, `host_tcp_open` | read the address text, bind a socket, answer a number |
| `host_udp_recv` | writes datagrams, their lengths and their senders over three buffers, inside the lengths it is given |
| `host_udp_reply` | reads the responses and their lengths inside the lengths it is given; sends only to the senders of the last batch |
| `host_accept` | writes the peer's 24 bytes inside its buffer |
| `host_file_open` | reads the path text, opens a file to be read |
| `host_read` | writes inside the part of the buffer it is given |
| `host_write` | reads inside the part of the buffer it is given |
| `host_close` | closes what the number names, once |
| `host_poll` | reads one Vec and writes over another inside their lengths |
| `host_catch_signals`, `host_signal` | the handler touches only a flag and a pipe of the runtime's |
| `host_run_as` | reads the name text; answers 0 only when the rights are gone |
| `host_random` | answers a number |
| `nurl_monotonic_ns` | answers a number |

`compiler/tests/hostio_basic.nu` tests these calls with wrong numbers and
lengths too, and the server's tests run them under AddressSanitizer.

### Where it could stop with an error

`nurl-cert panics` finds no point in either program where it can stop with an
error, except when the machine runs out of memory or stack. That is a list made
by a tool, not a theorem.

### What is not proved

- That the answers are right DNS, and that a zone file is read as it was
  meant. The tests below test that, against NSD and Knot among others.
- That it answers in time, or at all. The engine's loops are bounded by the
  length of the request and of the records it sends, and the server's by the
  number of its connections; that is an argument, not a proof.
- What other programs do with its answers, or its privacy: DNS over UDP and TCP
  is in the clear, and its answers are not signed.
- What the certificates rest on and do not prove: Lean's kernel, that the
  compiler's core IR states the program, how that IR is read as the
  calculus, LLVM, the linker, the C runtime and the operating system. So of
  the program the claims are proved, and of the binary they are assumed (the
  manifest's `effective_status`). Every one is a row of the bundle's trust
  ledger;
  [`docs/dev/CERTIFICATE.md`](https://github.com/nurl-lang/nurl/blob/main/docs/dev/CERTIFICATE.md)
  explains them.

### Check it yourself

In a checkout of the repository, with Lean installed
([`packages/nurl-cert/README.md`](https://github.com/nurl-lang/nurl/blob/main/packages/nurl-cert/README.md)
says which):

```sh
./build.sh --no-tests
(cd formal && lake build C.Cert C.Cert3 C.Elab C.Complete C.Complete3 C.Caps C.Caps3 D.Drops D.Path D.Rename D.EmbCert)
(cd packages/nurl-cert && NURL_STDLIB="$PWD/../.." ../../nurl.sh src/main.nu ../../build/nurl-cert)
packages/dnsd/tests/certify_test.sh
```

It builds both programs, writes their certificates, holds every status and the
list of assumptions to the tables above, and runs `nurl verify` on the bundles
and the binaries. The server's certificate needs 14 GB of memory.

The package's workflow keeps the binaries and their bundles as
`dnsd-certificate`, and a second machine, which did not make them, verifies
them as anybody can:

```sh
tar -xzf dnsd-certificate.tar.gz -C /tmp
cd packages/dnsd   # of the commit they were made from
export NURL_CERT=../../build/nurl-cert NURL_FORMAL=../../formal
../../nurl.sh verify /tmp/server.cert --binary /tmp/server
../../nurl.sh verify /tmp/engine.cert --binary /tmp/engine
```

## Speed

dnsd answers on one thread. With `--share-port` several processes can serve on
one address, one for each core, and the system spreads the clients over them;
each has its own copy of the zones, its own rate limits and its own TCP
connections.

`tests/bench.py` compares it with NSD and Knot on one core each. On a virtual
machine with 4 cores of a 2.1 GHz Xeon (dnsperf on the other three, response
rate limiting off, the median of three runs):

| | queries a second | mean latency | memory |
|---|---:|---:|---:|
| **10,000 hosts** | | | |
| dnsd 0.6.0 | 305,000 | 3.9 ms | 12 MiB |
| NSD 4.8.0, built with `--enable-recvmmsg` | 264,000 | 4.5 ms | 10 MiB |
| Knot 3.3.4 | 192,000 | 1.0 ms | 10 MiB |
| **1,000,000 hosts** | | | |
| dnsd 0.6.0 | 243,000 | 4.9 ms | 231 MiB |
| NSD 4.8.0, built with `--enable-recvmmsg` | 218,000 | 5.4 ms | 168 MiB |
| Knot 3.3.4 | 170,000 | 1.1 ms | 338 MiB |

The latency is that of 1,200 queries under way at once. Knot dropped 0.1% of
them, the others none. Ubuntu 24.04's own NSD, built without recvmmsg, answers
269,000 a second with 10,000 hosts.

A zone of a million names loads in about a second.

## Tests

- `tests/engine_test.py`: requests and the responses they must get, byte for
  byte.
- `tests/zone_test.py`: zone files: the data of every type byte for byte,
  names and TTLs, and what is refused, at which line and why.
- `tests/answer_test.py`: what is answered for names a zone holds, does not
  hold, aliases, delegates or covers with a wildcard; the example zone of
  RFC 4592 with that document's own questions.
- `tests/differential.py`: zones and queries generated together, in which
  wildcards, delegations, aliases and empty non-terminals meet in every way,
  asked of dnsd, NSD and Knot; an answer that differs from both is a failure
  (needs nsd, knotd and dnspython). Many a zone comes with a child, a zone that
  begins below it. There NSD 4.8.0 differs from dnsd and Knot in a few answers:
  a name that only one of its zones has exists in the other for it too, while
  RFC 4592 §3.3.1 speaks of the zone's own tree. With `--zone` it asks all three
  about a real zone: for the root zone's 1,400 top-level domains the answers are
  the same in all three.
- `tests/fuzz.py`: requests, zone files and TCP streams broken at random, best
  against programs built with `NURL_SAN=1` (needs dnspython).
- `tests/server_test.py`: the server's sockets: TCP limits, slow and rude
  clients, reload, rate limiting, signals, `--user`, a request from port 0.
- `tests/load_test.py`: floods, slow clients, reloads and packet loss at once:
  memory stays flat, well-behaved clients are answered.
- `tests/certify_test.sh`: the certificates.
- `tests/ci_setup.sh`: what they need, on a fresh Ubuntu machine.
- `tests/mutants.py`: the engine with a memory mistake put in (a use after
  free, a leak, an unchecked index, a view of a buffer that has moved), which
  nurlc must refuse, or the certificate must not call proved.
