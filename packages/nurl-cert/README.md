# nurl-cert — memory-safety certificates for NURL programs

**Review the certificate, not the code.** `nurl-cert` turns a NURL program
into a bundle of Lean theorems about that program: it never touches memory
it does not own, and it frees everything it allocates, also when a panic
ends it. It also says what the program can do outside its memory, and what
it never does (`N.cap`): which of its functions a run can enter is a
theorem, and what those functions reach is read off their calls through a
capability table. The Lean kernel checks the proofs. Anyone can check the bundle
again, without the compiler.

```sh
nurl --certify prog.nu prog            # build prog, then write prog.cert/
nurl verify prog.cert --binary prog    # check it again

nurl-cert certify prog.nu              # the same, by hand
nurl-cert certify prog.nu --profile fast
nurl-cert verify prog.cert
nurl-cert coverage bundles/             # the coverage table of bundles/*.cert
nurl-cert report prog.cert              # the review document of a bundle (report.md)
```

```
accepted
  M.safe proved
  M.leak proved
  N.cap proved
  term: Cert.elab (the kernel built it from the core IR's words)
```

`prog.cert/` holds:
- `Program.lean`, the program as a term of the formal model;
- `Claims.lean`, the theorems;
- `Program.core`, the compiler's core IR;
- `Elab.lean`, only when Lean proves `Cert.elab` on the standard axioms:
  the proof that the term is the one the Lean kernel builds from the core
  IR, so the translator is not trusted for it (`nurlc --emit-core` and
  the core IR's conversion to words, `words.nu`, still are: the
  `core-ir-words` ledger row names them, in place of `translation`, with
  one `enc-…` row per encoding of the core IR the term uses). Certify tries it for an
  accepted program whose term `elabIR` could build (numbers, raw text,
  Strings, Vecs of numbers and of raw strings, views, slices of Vecs of
  numbers, slices of numbers (`[i`) made, returned, joined, looped over,
  viewed and taken over by a `sink`, `foreach` over a Vec of numbers, closures over numbers and
  buffers of numbers, options and structs of those types, read and built
  field by field, and structs with a `% Drop` of the program's own of
  those fields but closures, raw text a view, each value bound in a function's
  destructor frame and not handed back, assigned, returned by a call,
  given to a `sink` or `inout` parameter or held in another value, and
  channels of numbers, Strings or Vecs of numbers, made, shared, sent on,
  received from and closed, and threads: spawned closures holding numbers,
  buffers of numbers and channel shares by value, joined, their results
  matched);
  when the proof fails, there is no Elab.lean and the bundle keeps the
  translator's ledger row;
- `Caps.lean` and `caps.tsv`, when Lean proves `Cert.n_cap`: the list of
  functions a run can enter, the kernel's check that it is closed under
  the program's names, and the theorem that a program with the same
  functions there has the same runs; and the capability table
  (`stdlib/caps.tsv`) the classes were read with. The manifest's
  `capabilities` gives each class with a chain of calls to the runtime
  function that has it, and N.cap's sentence lists what the program can do
  and what it never does;
- `manifest.json`, with:
  - each claim's status, read off `#print axioms`;
  - the program's functions;
  - the hashes of every source file, of the core and LLVM IR, and of the
    binary;
  - the toolchain versions;
  - a trust ledger of everything the claims rest on and do not prove.

The format is [`docs/dev/CERTIFICATE.md`](../../docs/dev/CERTIFICATE.md).

What the statuses mean:

| status | |
|---|---|
| `proved` | a theorem about this program, kernel-checked, the three standard axioms only |
| `validated` | decided by compiled code (`--profile fast`) |
| `assumed` | rests on a ledger row (`M.unsafe`: the compiler's `--unsafe-report`) |
| `open` | not proved: the checker refuses the program, or the translation does not cover it yet |

Coverage is per function: the manifest gives each of the program's own
functions its own status, `unsupported` with its reason where the
translation does not cover it, and `open` where it does but the program is
not covered whole. `nurl-cert coverage DIR` sums bundles into one table,
and `tests/coverage.sh` runs it over the repository's corpora (the table in
`formal/README.md`).

`nurl-cert report prog.cert` writes the bundle's review document
(`report.md`, AGORA-1012): the verdict on one screen — the weakest status
and the coverage first, then *Memory safety* / *What it does* / *What it
does not do*, each sentence with its claim id and status — then the
coverage table with the hand-vouched count, the hashes, the whole trust
ledger, and how to check the bundle herself. English first, then Finnish;
the same bundle gives the same bytes. On stdout, or `--out FILE`.

Fail closed:
- a program the checker refuses (exit 3) gets no proved claim;
- so does one the translation does not cover yet (exit 2), and the
  reason is in the manifest;
- one whose check was killed, for want of memory as a rule, is undecided
  (exit 4), and a bundle that was there stays.

Today the translation covers integers, `Vec`, strings, options, structs,
closures, channels and threads in part (every certify program; the kernel
builds each one's term, `Elab.lean`). Globals are not covered yet.

The toolchain's release archives carry `nurl-cert`, with `formal/`'s
sources: `install.sh`, `install.ps1` and `nurl upgrade` put it beside
`nurlc`, and `nurl --certify prog.nu` and `nurl verify prog.cert` run it.

Lean 4 is the one thing to install yourself: [elan](https://github.com/leanprover/elan)
gets the version `formal/lean-toolchain` names. Without elan, put that
version's `lean` and `lake` on `PATH`, or give `--lean PATH` / `$LEAN`. The
first run builds the parts of `formal/` it uses, which takes minutes; later
runs find them built.

`certify` also needs `nurlc`; `verify` needs only Lean. On Windows, both run
from any shell (cmd, PowerShell or Git Bash).
