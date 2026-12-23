# dnsd

An authoritative DNS server in pure NURL. It answers for the zones it is
given; it never resolves, forwards or caches.

It is built so that its memory safety can be proved, not only tested: the
part that reads what strangers send is a function from bytes to bytes, over
flat vectors of numbers, and `nurl --certify` turns it into theorems that
Lean's kernel checks.

This version holds the first part of the engine: it reads a request and says
what is wrong with it, or REFUSED, since it holds no zone. There is no server
in it.

## What it does

`respond` (`src/answer.nu`) takes the bytes of a request and writes the
response:

| the request | the response |
|---|---|
| fewer than 12 bytes, or a response itself (QR set) | none |
| an opcode other than QUERY | NOTIMP |
| a question count other than 1 (RFC 9619), records in the answer or authority section, a question name that is malformed, longer than 255 bytes or compressed, another record's name that is malformed or longer than 255 bytes, a record that ends past the message, a second or malformed OPT record | FORMERR |
| an EDNS version other than 0 | BADVERS (RFC 6891) |
| anything else | REFUSED |

Another record's name is read for its form only: its labels and its length are
checked, and a compression pointer ends it. The engine does not follow the
pointer or check where it points, since it uses no name but the question's.

A question that could be read comes back byte for byte, so its case is kept; a
response to an opcode that is not served, or to a malformed question, holds
none. An OPT record that could be read gets one back, with the DO bit it had
(RFC 3225).

## What is proved

The certificate is about `src/engine.nu`, the engine as a program of its own:
requests in hex on standard input, responses on standard output.

| claim | status | what it says |
|---|---|---|
| `M.safe` | proved | on no run does it read or write memory it does not own: no use after free, no double free, no access out of bounds |
| `M.leak` | proved | a run that ends has released everything it allocated |
| `N.cap` | proved | it can read standard input, write to standard output and standard error, and stop with an error; it opens no file and no connection and starts no program |
| `Cert.elab` | proved | the term the theorems are about is the one Lean's kernel builds from the compiler's core IR |

`proved` means a theorem checked by Lean's kernel on Lean's three standard
axioms. All functions of the program are covered; none is `unsafe`, none is
assumed.

`nurl-cert panics` finds no point where the program can stop with an error,
except when the machine runs out of memory or stack. That is a list made by a
tool, not a theorem.

### What is not proved

- That the answers are right DNS. `tests/engine_test.py` tests that.
- That it answers in time. Its loops are bounded by the request's length;
  that is an argument, not a proof.
- What the certificate rests on and does not prove: Lean's kernel, that the
  compiler's core IR states the program, how that IR is read as the
  calculus, LLVM, the linker, the C runtime and the operating system. Every
  one is a row of the bundle's trust ledger;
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
- `tests/certify_test.sh`: the certificate.
