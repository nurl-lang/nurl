# dnsd

An authoritative DNS server in pure NURL. It answers for the zones it is
given; it never resolves, forwards or caches.

It is built so that its memory safety can be proved, not only tested: the
part that reads what strangers send is a function from bytes to bytes, over
flat vectors of numbers, and `nurl --certify` turns it into theorems that
Lean's kernel checks.

This version holds a part of the engine: it reads zone files, and answers for
the names and types they hold. It has no server, and no answers for what a
zone does not hold or holds as an alias, a wildcard or a referral.

## What it does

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
| a name and a type the zone holds | the records; with AA set, unless the class is ANY (RFC 1035 §6.2) |
| any other name or type in a zone, and all from a zone cut down | SERVFAIL |

Names in a response are compressed. A response larger than the client takes,
and over UDP than 1232 bytes, is cut to its question and has TC set.

Another record's name is read for its form only: its labels and its length are
checked, and a compression pointer ends it. The engine does not follow the
pointer or check where it points, since it uses no name but the question's.

A question that could be read comes back byte for byte, so its case is kept; a
response to an opcode that is not served, or to a malformed question, holds
none. An OPT record that could be read gets one back, with the DO bit it had
(RFC 3225).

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

`src/engine.nu` reads a zone file up to its first zero byte.

## What is proved

The certificate is about `src/engine.nu`, the engine as a program of its own:
zones from the files its arguments name, requests in hex on standard input,
responses on standard output.

| claim | status | what it says |
|---|---|---|
| `M.safe` | proved | on no run does it read or write memory it does not own: no use after free, no double free, no access out of bounds |
| `M.leak` | proved | a run that ends has released everything it allocated |
| `N.cap` | proved | it can read its arguments, files and standard input, write to standard output and standard error, and stop with an error; it writes no file, opens no connection and starts no program |
| `Cert.elab` | proved | the term the theorems are about is the one Lean's kernel builds from the compiler's core IR |

`proved` means a theorem checked by Lean's kernel on Lean's three standard
axioms. All functions of the program are covered; none is `unsafe`, none is
assumed. For each of them Lean's kernel also checks that the LLVM IR nurlc
wrote releases on every path what the model releases (`Drops.lean`).

`nurl-cert panics` finds no point where the program can stop with an error,
except when the machine runs out of memory or stack. That is a list made by a
tool, not a theorem.

### What is not proved

- That the answers are right DNS, and that a zone file is read as it was
  meant. `tests/engine_test.py` and `tests/zone_test.py` test that.
- That it answers in time. Its loops are bounded by the length of the request
  and of the records it sends; that is an argument, not a proof.
- What the certificate rests on and does not prove: Lean's kernel, that the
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

It builds the engine, writes its certificate, holds every status to the table
above, and runs `nurl verify` on the bundle and the binary.

## Tests

- `tests/engine_test.py`: requests and the responses they must get, byte for
  byte.
- `tests/zone_test.py`: zone files: the data of every type byte for byte,
  names and TTLs, and what is refused, at which line and why.
- `tests/fuzz.py`: requests and zone files broken at random, best against an
  engine built with `NURL_SAN=1` (needs dnspython).
- `tests/certify_test.sh`: the certificate.
