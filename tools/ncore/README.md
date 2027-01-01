# tools/ncore: certificate corpora and the reference checker

Development tooling over nurlc's core IR (`nurlc --emit-core`,
[docs/dev/CORE_IR.md](../../docs/dev/CORE_IR.md)). Nothing here is on a
path a NURL user runs. It holds two things:

- the corpora and harnesses that test the certificate tool
  (`packages/nurl-cert`, [docs/dev/CERTIFICATE.md](../../docs/dev/CERTIFICATE.md))
  in CI;
- the reference checker, a second implementation in Python of the
  ownership rules nurlc's engine applies (`nurlc --engine`, CORE_IR.md §7),
  each rule listed in [RULES.md](RULES.md).

## Certificate corpora and harnesses

Run by `.github/workflows/certify.yml` (the step named in the last column)
unless marked "on demand".

| path | what it does | run |
|---|---|---|
| `certify/` | the certify programs: `*_refused.nu` must be refused, every other one certified; `packages/nurl-cert/tests/nurl-cert_test.sh` certifies and verifies each | CI |
| `elab/` | programs written for `elab_parity.sh`, each in `C.Elab.elabIR`'s subset, so that rules the certify programs do not reach are compared too | CI |
| `elab_parity.sh` | `C.Elab.elabIR` (formal/C/Elab.lean) against the translator (`nurl-cert translate`) over every certify program, every hole probe and `elab/`: the same term wherever `elabIR` answers one, and the same answer on the words as on every line of the core IR. Helpers: `elab_parity_run.lean` (runs `elabIR` over many IRs in one Lean process, one of `JOBS`), `elab_parity_json.py` (`nurl-cert words`' literal to JSON), `elab_parity_full.py` (a core IR's full words, no line left out) | CI |
| `tv/` | Phase D's programs and `tv/selftest.sh`: `nurl-cert tv` must catch each wrong drop insertion, and every positive control's `Drops.lean` must check in Lean (`NURL_TV_REQUIRE_LEAN=1` in CI) | CI |
| `values_parity.sh` | over every certify program, the values IR (`nurlc --emit-core=values`) reads as the plain IR does for ownership: the same translation outcome and the same checker verdict | CI |
| `interp.sh` | the values IR run by nurl-cert's interpreter (`nurl-cert interp`): the same output and status as the program. `INTERP_CORPUS=tests` compares with the compiler tests' goldens (`compiler/tests/outputs/`), `examples` with the examples built and run, `all` (the default) both | CI (`tests`); examples on demand |
| `fmodel.sh` | `F.model` over a corpus: each program's Lean model (`nurl-cert fmodel`), checked by Lean, with a mutation selftest, each model run against the binary, and `main_defined`; `FMODEL_FILES` names programs, `FMODEL_CORPUS=all` adds examples/ | CI (the `F.model` job) |
| `fmodel_heavy/` | programs whose F equations prove but too slowly for CI ([README](fmodel_heavy/README.md)) | on demand |
| `certify.sh prog.nu` | one program through `--emit-core`, `nurl-cert translate` and the verified checker by `#eval`: prints `accepted`, `refused` or `unsupported: …`, for sweeps that read that one word | on demand |
| `tv.sh prog.nu` | one program's LLVM drops validated by `nurl-cert tv`: prints `validated N, unsupported U, mismatch M` | on demand |
| `trust/measure.sh [prog.nu]` | times the kernel reading a core IR as text (`String.splitOn`, a structural scan) against reading it as words; the reason `C.Elab` reads words | on demand |

`tvdrops.py` and `tvir.py` are the Python forms of `nurl-cert tv` and
`nurl-cert tvir`; nothing runs them.

## The reference checker

| file | what it does |
|---|---|
| `check.py` | the checker: places, loans, effects, formal/A2's `Eff.kills` lifted to places, summaries by a whole-program fixpoint |
| `ir.py` | the core IR's forms (`FnIR`, `Var`, `Program`) and the type facts the checker asks (`Types`); `Unsupported` for a construct it does not model |
| `fromnurlc.py` | nurlc's core IR read into the form `check.py` checks |
| `derive.py` | the summary of a library function whose body crosses the raw boundary, from the walk's `sum` lines, where nurlc declares none |
| `RULES.md` | the rules `check.py` checks and the engine applies, each with where docs/MEMORY.md states it |
| `run.py` | runs hole probes (`tools/fuzz/holes/`) and compares each verdict with the probe's `// map:` line (all of them nightly) |
| `disagree.tsv` | the probes whose `// map:` verdict the rules do not give, and how (false reject, false accept) |
| `subset.txt` | the probes with no closures, traits, threads, `Rc` or generic definitions |
| `show.py` | one program: its verdict, errors and summaries; `--trace FN` the state after each statement |
| `engcmp.py` | the engine in nurlc against this checker: verdicts over the probes, and how each reads every type (the verdicts nightly) |
| `sumcmp.py` | the core IR's `sum` lines, which nurl-cert reads, against what the engine in nurlc says of the same functions: 0 words missing (AGORA-1830; nightly) |
| `diagcmp.py` | the engine's diagnostics against the walk's goldens (compiler/tests): the same line, another, none |

`check.py` is on the build's test path: `compiler/tests/engine_end_line.sh`
(run by `build.sh`, through `show.py` when python3 is there) checks, in the
engine and in `check.py`, that the line a use of an ended loan names as
where the loan ended is on a path that reaches the use. The other scripts
run on demand, and those marked so nightly (certify-coverage.yml):

```
cd tools/ncore
PYTHONUTF8=1 python run.py --jobs 8 --all             # every probe (NURLC=<binary>; NCORE_CACHE=<dir> keeps the IR between runs)
PYTHONUTF8=1 python run.py --list subset.txt          # the probes of subset.txt
PYTHONUTF8=1 python run.py <probe>.nu                 # one probe, with its errors
PYTHONUTF8=1 python run.py --clean --list files.txt   # programs nurlc accepts: each one refused is a rule too coarse
PYTHONUTF8=1 python show.py --trace main <probe>.nu   # the state after each statement
PYTHONUTF8=1 python engcmp.py --verdicts --jobs 8     # the engine's verdict on every probe of results_nurlc.tsv (written by run.py --all)
PYTHONUTF8=1 python engcmp.py --list files.txt        # the engine's reading of every type against this checker's (paths from the repository root)
PYTHONUTF8=1 python diagcmp.py --jobs 8 --tsv out.tsv # is the engine's first finding on the walk's line?
```

`run.py --list` takes probe names under `tools/fuzz/holes/` (as
`subset.txt` holds them); `engcmp.py --list` takes program paths relative to
the repository root (`tools/fuzz/holes/<name>`).

`--all` ends by comparing with `disagree.tsv`: a probe that agrees now is
progress, and one that joined the list, or disagrees in another way than
listed, is named and fails the run.
`--write-list` rewrites the whole list from that run, new disagreements
included, without reporting them: read a run without it first. A false
accept there is not always a rule that is missing here: nurlc refuses some
programs for what its code generation cannot release, after the engine has
accepted them (a raw string a closure makes for a library function to keep, a
part lent out of a temporary), and then the engine and this checker agree. A rule changed here is changed in the
engine, and the other way round: `engcmp.py` is what says they are still
one table.

The checker reads the core IR nurlc builds; it has no front end of its
own. It checks the program's own functions and does not decide drops or
generate code. A library function whose body stays inside the raw
boundary is walked for its summary; one that crosses it is answered by
nurlc's declared summary (its `eng_prims` table, printed by `--emit-core`
as a `prim` line for each function the IR calls or defines) or by
`derive.py`. What it has no rule or summary for is reported as skipped,
never guessed; a program nurlc stops with a diagnostic that is no
ownership rule (typing, the raw boundary) counts as decided by the walk.
