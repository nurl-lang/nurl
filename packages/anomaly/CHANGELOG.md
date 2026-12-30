# Changelog

## [0.37.0] — 2026-12-30

### Changed

- **A text column has a bounded number of features** (AGORA-2066). It had one for every different value it ever held, so a column of ids or comments cost the square of the points in time and memory: a file of 2 000 rows with an id took 3.3 GB and 17 s to import, and one of 5 000 did not fit a machine of 16 GB. It takes 31 MB and 0.2 s. Each train settles the categories by the points it holds:
  - up to 256 values, a feature each, as before: the scores are the same to the bit;
  - of more, the most frequent have theirs, and the rest share `<column>_(other)`;
  - a column whose values do not repeat has none. The metadata and `describe_model` name it under `left_out`, and a point need not carry it.

  A model that was trained before scores as it did until its next train, which settles its categories.
- A model whose every column is such a text says so when it is asked to train, where it said that there was not enough data.

### Fixed

- **`range_guard` flagged every point of a model with a text column of 17 or more values that are about as common as each other** (AGORA-2152): stations, machines, times of day. Each of them is rare, and the guard asked how rare the value is. It asks now how rare values are that are at most twice as common. One rare value among common ones counts as it did. A stored scan is made again.

### Performance

- **Training and scans read the ring where it stands** (AGORA-2066). `timevector` was trained on a copy of every window of 100 points, 100 times the ring, and the other versions on a copy of their part of it. A full ring of 150 000 points, scores the same to the bit:

  | columns | memory | time of an import with its train |
  |---|---|---|
  | 3 numbers and a text of 1 value | 727 → 289 MB | 2.5 → 2.0 s |
  | 3 numbers and a text of 10 | 1 902 → 296 MB | 3.5 → 1.6 s |

## [0.36.15] — 2026-12-29

### Changed

- Helpers the tests call too are named with one underscore, as the next NURL
  release asks. No behaviour changed.

## [0.36.14] — 2026-12-25

### Fixed

- The autoencoder test gives the model the measurements whose correlation is
  broken. A `?` with no second block took the line that ingests them for its
  else branch, and every twentieth one was left out.

## [0.36.13] — 2026-12-25

Requires NURL 0.106.0.

### Fixed

- The dashboard and the program that runs an analysis task are found on every platform: both looked for the program's own path in `/proc`, which only Linux has (AGORA-1825). anomaly installs on Windows, whose own SQLite it uses (AGORA-1793).

## [0.36.12] — 2026-12-24

### Performance

- **Putting a point into a model's feature order takes time in proportion to its
  features** (AGORA-1426), where each feature searched the point's names from the
  start: a column of 500 categories took 125 000 comparisons a row.

## [0.36.11] — 2026-12-19

Requires NURL 0.91.0, through the `gpu` 0.19 dependency (`nurl-version` said 0.73.0; 0.36.7 already needed 0.86.0).

### Changed

- Documentation rewritten and cut to what a user needs: README.md (how a model works, tuning, the CLI, configuration, the store, the library), docs/service.md (HTTP routes, metadata editing, import, analysis, the folder, data sources, MCP tools, the dashboard) and docs/sign-in.md (modes, organisations, roles, API keys, identity-provider setup). SPEC.md is removed; what it described of shipped behaviour is in those pages.
- Corrected statements: the store is one SQLite database per organisation (not per-model files); a `versions` key naming a version the model does not have is refused (it does not add one); `votes` and `clock` are editable; the flatline reference is the 0.9 quantile of run lengths with each run capped at 1 % of the ring; `auth.open_ingest` defaults to false; `service.webroot` is used only when no web root is found beside the binary; `batch -m` is the margin; `POST /models/dynamic/<m>/fork` is listed.
- Source comments that pointed at SPEC.md or named per-model files point at the README and docs pages. No code changed.

## [0.36.10] — 2026-12-07

### Changed

- Requires gpu 0.19 and gpukit 0.13 (a CUDA graph capture no longer
  nests inside an open stream capture). No code changed in this package.
- Requires arima 0.6.5, the release on the same gpu and gpukit.

## [0.36.9] — 2026-12-02

### Fixed

- **The published manifest asks for oauth `^0.3`**, as the source has since 0.36.8's release: 0.36.8's tarball still named `^0.2`, so an install resolved the oauth 0.2 line instead of the 0.3 line the tree builds and tests against.

## [0.36.8] — 2026-11-11

### Fixed

- **Builds with NURL 0.91.1**, which knows that what `json_obj_get` and `json_arr_get` answer is read in place out of the value they were given (Agora #594). Two places wrote a JSON value while they still read a part of it, which the compiler now refuses: a source column's summary counted a distinct value before it kept the value's text (the two are swapped), and the forecast backtest walked the answer's `features` while it wrote each one (each round reads its entry out of the answer). No behaviour change.

### Changed

- No `unsafe` (Agora #470): the service's configuration setters (`analyze_set_exe`, `anomaly_authz_set_root`, `anomaly_service_set_root`, `anomaly_service_set_webroot`) kept the caller's strings as raw string globals, which takes an `unsafe` setter. The configuration is now a `Locked` value made at start and set before serving. Each string is the configuration's own copy, read whole by any worker, and a global set at start and changed only through its lock is what the proof's A3.6 and A3.2 cover. The public functions keep their names and arguments.

## [0.36.7] — 2026-11-03

Requires NURL 0.86.0.

### Changed

- Builds with NURL 0.86.0, which refuses a view of a caller's string kept in a module global (Agora #422): the service's configuration setters (`analyze_set_exe`, `anomaly_authz_set_root`, `anomaly_service_set_root`, `anomaly_service_set_webroot`) keep copies of their own, and the current action is assigned as a literal where each operation starts (`_an_set_action` is gone).

## [0.36.6] — 2026-10-27

### Fixed

- The file importer counted a column through a mutable binding of the
  payload it took out of the column list. That binding only borrowed the
  column, and counting gives the column's `sample` a new value, which
  released the string the payload still held. NURL now refuses the shape
  (agora #135). The column is bound out of the match as a value of its
  own, counted, and put back.

## [0.36.5] — 2026-10-21

### Fixed

- Installable as a dependency: the sources in `src/` imported their siblings as
  `src/<name>.nu`, which resolves only with the package root as the working
  directory, not under a consumer's `deps/anomaly/`. They are written relative to
  the importing file (`<name>.nu`) now, which resolves in both layouts.

## [0.36.4] — 2026-10-15

### Fixed

- The audit log's actor was a string global that each request's gate replaced. The analyze handler lets go of the service lock while it waits, so a gate could free the actor's name while an audit line was being written. The actor is now a `( Locked String )`, read as a copy when the line is written.

## [0.36.3] — 2026-10-15

Requires gpukit 0.11.7 (`gk_run_checked_dev`).

### Changed

- The autoencoder's device trainer (`aegpu.nu`) is written in gpukit's checked subset: forward, backward, gradient, Adam and the validation diff, with the forward and backward barriers as `SYNC()`s the subset proves every thread reaches. The state lives in `GkBuf`s, with no raw device pointers and no `vec_data`. The package has no `unsafe` left (2 before).
- Training is bit-identical to `mlp_fit` (weights, biases, Adam state, epochs, both losses). It runs no slower: the device phase on the gpu package's CPU backend takes 105.9 s vs 113.5 s before (3 runs each, 6000 × 12 rows, 3 restarts).
- `ANOMALY_AEGPU_CPU=1` trains through the device kernels on the CPU backend, and `tests/aegpu_smoke.sh` uses it when there is no NVIDIA GPU. The parity gate is now part of `tests/anomaly_test.sh`.

## [0.36.2] — 2026-10-15

Requires gpukit 0.11.6 (`gk_call_view_f` / `gk_call_view_i`).

### Changed

- The accelerated scorer's kernel is written in gpukit's checked subset and launched with `gk_run_checked` over views of the forest and the matrix, so `anom_scores_gpu` is no longer `unsafe` (2 left, in the autoencoder trainer). It reads both children and keeps one by a mask instead of branching on the data. Scores are bit-identical on CUDA and on the CPU backend, and the CPU backend scores 200 000 rows × 300 trees 13 % faster (29.2 s to 25.1 s for 20 runs).

## [0.36.1] — 2026-10-15

### Performance

- The pure scoring path (no accelerator, or under the GPU minimum) is
  iforest 0.1.9's batch scorer over every core: 5.4x faster on a large
  matrix (200 000 rows: 9.5 s to 1.8 s), bit-identical, and within 10 %
  of the OpenMP kernel on the same cores. Requires iforest 0.1.9.

## [0.36.0] — 2026-10-15

### Changed

- Without `unsafe` but the three functions that compile and launch the GPU
  kernels (`_aeg_open`, `_aeg_train`, `anom_scores_gpu`) — 248 before.
  `Model`, `Meta`, `FcModel` and `Hist` are plain values: a model is
  passed `inout` where it changes, a history window is shared read-only
  as an `( Arc Hist )`.
- The process-wide state — the authorization strings and cached OIDC
  provider, the organisation-files root and link secret, the MCP wiring,
  the sources in flight, the GPU kit — lives in start-time `Locked`
  globals, and the service lock is a start-time `Mutex`. The getters for
  the configured issuer, client id, audience, owner tenant, allowed
  tenants and last verification error return an owned `String`.
- The forecast fits run through `par_map_index` over a frozen share of
  the jobs, each returning its result, instead of lanes writing through
  raw pointers into the jobs Vec.
- An import counts each cell into its column taken out of the Vec and
  put back, and WFS local names are cut with `string_substr`.
- Instruction count of the dynamic suite 6 % lower (blob writing goes
  through the stdlib word push); wall times at parity.

## [0.35.3] — 2026-10-14

### Fixed

- `imp_span_of_text` (a source's span text, "90s", "15m", …) handed its
  text pointer where its digit helpers take a byte view: the helpers read
  the address as the view and whatever followed it as its length, and
  indexed that far past a short string. The compiler accepted the
  ill-typed call; it rejects it now (h268), and the helpers get the view.

### Changed

- Requires gpukit 0.11.

## [0.35.2] — 2026-10-14

Requires NURL 0.73.0 (`slice_at`, `slice_put`, `rc_take`, `locked_take`).

### Changed

- Loops that read or wrote through `vec_data` pointers index slices (`slice_at` / `slice_put`, as fast as the pointers), and functions with nothing raw in them are no longer marked `unsafe`.
- 18 fewer functions are `unsafe` than in 0.35.1 (248 left).
- Requires gpu 0.17, whose kernel compile and launch are `raw` (the callers here were already `unsafe`).
- Requires arima 0.6 (a `Locked` model handle; fits 23% fewer instructions); nothing here changed.

## [0.35.1] — 2026-10-12

Requires NURL 0.73.0, in which a field written through a raw pointer
drops what it held, a mutable module global may own a `String`, a `Vec`
or a handle, and a foreign function may take an `inout` parameter.
The published 0.35.0 does not compile under it.

### Changed

- The authorization strings and the OpenID provider, the MCP wiring, the
  organisation files state, the service lock, the GPU kit (still released
  early by `anom_gpu_close`) and the set of sources mid-run are module
  globals that own what they hold, where each was raw memory or a handle
  kept as a word. Nothing of them is allocated or released by hand.
- `anomaly_set_actor` is safe code.
- Fields replaced through a pointer drop what they held; the `mem_take`
  before each such store is gone.
- Requires gpu 0.16.

### Fixed

- Reconfiguring the OpenID provider leaked the one it replaced.
- The set of running sources was handed to its readers as an owned
  `Vec` while the module still held its address: the readers' scope end
  released it under the module.

## [0.35.0] — 2026-10-11

Requires NURL 0.73.0, which allows `mem_forget`, `mem_take` and the
`rcbox` primitives only in `unsafe` code and reads a null library-handle
literal as raw memory. The published 0.34.2 does not compile under it.

### Changed

- `FcModel`, `Hist`, `Meta` and `Model` keep their state in an `Arc`
  (stdlib/std/arc.nu) instead of an `rcbox`. The share and drop hooks are
  ordinary safe functions — the Arc does the counting — and so are the
  constructors that build one from a whole value; every copy is still the
  same state, and its last owner releases it.
- One fewer function is `unsafe` than in 0.34.2.
- Its `--version` (or the version it reports) is read from `nurl.toml`
  with `( pkg_version )` instead of being written by hand, so it can no
  longer drift from the manifest.
- Requires gpu 0.15 and gpukit 0.10.
- `model_forecast_model` returns `?ArimaModel` (F for a feature without a
  model), where it handed back a null handle. A forecast job's model, the
  scoring path's history and the provider and kit kept in globals are
  options or owned words now, not null handles.

### Fixed

- The report of a per-version fine-tune left its `note` a zero `String`; a
  client that read it read through a null block. It is the empty string.
- Changing the tenancy mode, or caching a newly discovered OpenID
  provider, released nothing of the provider cached before: its share
  leaked. The cached share is released when it is replaced or forgotten.

## [0.34.2] — 2026-10-09

Requires NURL 0.72.0, which draws the raw-memory boundary at every call:
only an `unsafe` function may call one taking or handing back a raw
pointer (`*T`), build a library handle (a `Slice`, a `Vec`, …) field by
field, or call a C primitive that reads as far as its caller says. The
published 0.34.1 does not compile under 0.72.0. The functions that do
are declared `unsafe`.

### Fixed

- **The multi-tenant issuer check read freed memory.** The issuer
  template a provider's discovery document gives (`…/{tenantid}/…`) was
  kept as a view of the discovery reader's String, which was freed when
  the reader returned: every later token's `iss` was compared against
  freed memory. The authorisation state owns the template now, beside
  the configured strings.

### Changed

- `g_az_iss_tmpl` is an accessor, `( g_az_iss_tmpl )`, and
  `anomaly_authz_set_iss_tmpl` sets the template; the global is gone.
- Timestamps, file names, organisation ids and record fields are scanned
  through a bounds-checked `Slice` of their bytes (`slice_of_str`,
  `slice_byte`), where `nurl_str_at` trusted the length its caller
  passed.

Loops that walked a string with `nurl_str_get` — which measures the
string from its start on every call, so a scan is quadratic in the
string's length, and nurlc 0.72 warns about the shape — read through a
view measured once (`slice_of_str` + `slice_byte`). No change in
behaviour.

## [0.34.1] — 2026-10-07

Requires NURL 0.71.0, whose ownership rules are on by default: the
functions that work with raw pointers are declared `unsafe`, and values
are read before they move rather than after. The published 0.34.0 does
not compile under 0.71.0. A point committed from a streamed line read
that line after it had moved into the model's ring; it is read from the
ring now.

## [0.34.0] — 2026-10-03

Nothing in the package is released by hand any more. Needs toolchain 0.69.0.

### Changed (API)

- `Model`, `Meta` and `FcModel` are self-releasing handles instead of heap
  pointers: every copy is the same state and the last copy releases it.
  - `model_open` / `model_open_at`: `→ *Model` → `→ Model`
    (`: Model mo ( model_open st name )`); every `model_*` function takes
    `Model` instead of `* Model`.
  - `model_metadata`: `→ *Meta` → `→ Meta`; `meta_new`, `meta_from_json`,
    `meta_from_json_str`, `store_load_meta` return `Meta` / `?Meta`; every
    `meta_*` function and `store_save_meta` / `store_commit_point` take `Meta`.
  - `model_forecast`: `→ *FcModel` → `→ FcModel`; `fc_new`,
    `fc_from_json_str`, `store_load_fc` return `FcModel` / `?FcModel`; every
    `fc_*` function and `store_save_fc` take `FcModel`.
  - `model_forecast_model`: `→ *ArimaModel` → `→ ArimaModel` (the arima
    package's handle); `fc_replay_begin` returns `( Vec ArimaModel )` instead
    of `( Vec i )`, and `fc_replay_step` takes it.
  - `anom_gpu_kit`: `→ *GpuKit` → `→ GpuKit` (gpukit 0.9's handle).
- `model_free` and `scaler_free` remain as optional early releases.
- Removed — their values release themselves: `verdict_free`, `meta_free`,
  `fc_free`, `fc_forecast_free`, `fc_out_free`, `fc_replay_end`, `cal_free`,
  `finetune_free`, `whole_train_free`, `scan_free`, `scan_runs_free`,
  `scorecache_free`, `import_report_free`, `import_parse_free`,
  `imp_plan_free`, `imp_time_result_free`, `labels_free`, `label_free`,
  `store_free`, `config_free`, `principal_free`, `key_issue_free`,
  `key_parts_free`, `orgfiles_free`, `sources_free`, `wfs_pivot_free`,
  `anom_csv_free`, `anom_vermodel_free`, `anomaly_report_free`, `ae_free`,
  `ae_contrib_free`, `enc_free`. Delete the calls.
- Requires the self-releasing handles of its dependencies: gpu 0.14,
  gpukit 0.9 (`GpuKit`), cli 0.4 (`Cli`), http 0.7 (`HttpApp`), http-client
  0.3 (`HttpClient`), oauth 0.2 (`OidcProvider`), arima 0.5 (`ArimaModel`),
  mlp 0.3.8 and iforest 0.1.5 (`mlp_free` / `iforest_free` are no longer
  called).

### Fixed

- The MCP wiring released the router copy it replaces only the first time a
  service router was attached; a second `anomaly_service_router` kept the
  first router's whole route table alive. It is released every time now.
- The service lock is a one-word `Mutex` handle that `anomaly serve`'s own
  binding releases when the server returns (it used to reach into the
  Mutex's former `Cell`, which no longer exists).

### Internal

- The forecast version keeps its per-feature ARIMA models as handles in a
  Vec and its fit jobs as values; the forest-blob reader, the GPU trainer's
  failure flag and the encoded scan history no longer use hand-allocated
  memory. `Rng`, `Router` and a child process's `Output` release themselves.
  No change to scores, verdicts, the HTTP/MCP surface or the stored format.

## 0.33.4

0.33.3 carried five test databases left by local test runs (`anomaly_*_test/orgs/public.db`); the package's own `.gitignore` now excludes them, which is the file `nurlpkg pack` reads. No code change.

## 0.33.3

Adapted to NURL 0.67.0's auto-drop (#1141–#1143): the import column counter updates its column in place instead of storing a copy back over it, and the frees that the compiler now performs itself are gone.

## 0.33.2

`--version` reported 0.33.0 while the manifest said 0.33.1.

The string is a literal in the source and nothing derives it from `nurl.toml`,
so the bump to 0.33.1 moved one and not the other. A published version cannot be
replaced, only superseded — which is what this is.

## 0.33.1

`ae_contrib_free`, `ae_free`, `anom_csv_free`, `anom_vermodel_free`, `anomaly_report_free`, `cal_free` and 36 more now take a **`sink`** parameter.

The compiler-ownership hardening in toolchain 0.65.0 (#1107) reached these
signatures: a free function must consume the handle it releases, so the
checker can prove the caller cannot use it again. The change landed in the
monorepo at the time and this package was never republished, so the registry
has been serving 0.33.0 with different source ever since. That is what this
release closes.

For a caller the effect is the ownership rule, not the call: the value is
gone after the free, and using it again is now a compile error instead of a
use-after-free. Code that already treated it that way needs no edit.

## 0.33.0

A data source can be a file, and a model can require agreement.

### A source that answers with a CSV file

`kind: "csv"` fetches a URL and reads the answer as a CSV file — a header
row, then one row per record. Not a parser of its own: it is the reader the
import route and `analyze_data` already use, so a file that imports cleanly
fetches cleanly, with the same delimiter sniffing, the same missing-value
rules, the same cell typing and the same quoted-field handling. The clock is
a column, named or detected, exactly as in the JSON and WFS pivots, and a
file with no readable stamp is a snapshot of the moment it was fetched.

Everything else a source has, it has: the schedule, the headers, the columns
tapped as features or as categories, the first run's calibration, the span
already fetched. A rolling feed that republishes the same window on every
request — `https://earthquake.usgs.gov/earthquakes/feed/v1.0/summary/2.5_day.csv`
— can be polled as often as you like: each run keeps only the rows newer
than the newest one already stored.

### A model can require more than one version to agree

`votes` is a model setting now, beside the versions it counts. One — the
default, and every model that has never touched it — is the rule this
package has always had: any enabled version flagging is enough, which is
what a guard is for, since a single reading at ten sigma is an anomaly
whether or not the forests concur. Above one, the versions have to agree,
and the number decides everywhere the answer is used: what a detect
returns, what the ring scan stores, what calibration counts, what fine-tune
aims at. `anomalies?votes=N` still narrows on top of it — the model says
what an anomaly IS, a reader may ask for stricter agreement within that.

**Fine-tune understands the rule.** At one vote `rate` stays what it has
always been: the share of the window each version flags on its own. Above
one that would be an answer to a question nobody asked — three versions
each flagging 1 % of a window agree on far less than 1 % of it, and often
on none of it at all — so the target becomes the MODEL's share and the knob
becomes shared: every tunable version is placed at the same quantile of its
own scores, and that quantile is found by bisection so that `votes` of them
together flag the rate asked for. Bisection is right here because the
consensus count rises monotonically with the quantile: a looser margin can
only add rows to a version's hit set, so it can only add agreements.

Measured on a 1500-row model with seven versions, asking for 5 %:

| votes | each version flags | the model flags |
| --- | --- | --- |
| 2 | 3.9 % | 4.6 % |
| 3 | 5.2 % | 4.9 % |
| 4 | 10.9 % | 4.9 % |
| 5 | 14.6 % | 5.0 % |

The answer carries both numbers and says which is which. A consensus the
window cannot reach — more agreement asked for than the versions ever
manage — is reported rather than approximated in silence, and `votes` past
the number of enabled versions is refused when it is set, since no point
could ever reach it.

The flatline guard's margin is left alone by fine-tune as it always was (it
is a fraction of each column's own reference run, not a rate) — but it
counts towards the consensus like any other version, and the tunable ones
absorb what it contributes.

### Also

- `anomaly --version` and the MCP handshake report 0.33.0. They said 0.31.0
  in the 0.32.0 release: the number lives in one constant and the manifest
  bump did not reach it. `tools/check_package_version_strings.sh` could not
  see a constant — every rule it had reads the call site, and a call site
  that names a constant hides the number from all of them — and now can.
- A detect's verdict says `versions_flagged` and `votes_required` beside
  `anomaly`, so the aggregate can be read rather than trusted.
- `describe_model` and the metadata carry `votes`; `list_models` shows it
  when it is not 1. The dashboard has it next to the version table, with
  the count of versions that are on beside it.

## 0.32.0

Every version answers for its own column, every answer says what it is
worth, and the tools stop keeping two spellings of the same thing.

This release is one review's worth of findings, worked back to their
roots. A language model was given the MCP endpoint, synthetic data with
faults it knew about, and no other instructions. Where its diagnosis was
right the cause is fixed here; where the diagnosis was wrong but the
surprise was real, what surprised it is fixed instead; and two findings
were neither, and are answered in the docs.

### The flatline guard learns each column, not the model

**A stuck column could not be caught and an ordinary one could not stop
being suspected — for the same reason.** The guard scored a column's run
of identical readings as `run / max(window, 2·reference_run)`, one
model-wide window (60 rows) standing in for every column. Two consequences,
both fatal, both invisible:

- The run is counted over the window, so its fraction can never exceed 1.
  A column whose own reference run passed half the window — a temperature
  quantised to whole degrees, sampled every minute, which legitimately
  repeats for half an hour — had a bar it could **never** reach, at any
  margin. The guard was on, the column was listed, and nothing that
  happened to it could ever be flagged.
- Every other column needed `0.9 × 60` = 54 identical rows in a 60-row
  window before it counted. A sensor that freezes for twenty-five rows —
  the commonest single fault in a sensor stream — went unremarked, and the
  only way to catch it was a margin so low that the coarse column beside
  it in the same bundle screamed on every ordinary step.

The reference is now read per column and the score is `run /
max(2·reference_run, 20 rows)`. One margin, and it asks proportionally
more of a coarse column than of a smooth one, which is what a reader means
by "this channel is stuck". The look-back grows with the longest reference
so no watched column has an unreachable bar, and a column whose reference
outruns the look-back entirely is listed as unwatched instead of pretending.

**And the reference no longer learns the fault.** It was the longest run in
the training rows, so a single freeze inside the ring taught the guard that
freezing was normal — the guard immunising itself against the fault it
exists to catch. Now every maximal run votes `min(length, 1 % of the ring)`
times and the reference is the 0.9 quantile of that sample: longer runs
weigh more, because a rain gauge's dry stretches *are* its normal, but no
single stretch can outvote the rest of the ring. A column's reference is
set by what RECURS. A sensor that legitimately sits still for half an hour
does it again and again; a fault does it once.

`describe_model` publishes the fitted reference per column with the run
each one is flagged at, the unwatched columns listed apart with the reason;
`calibration` adds the same lines in minutes, where the ring has a step to
read them by. `calibration` no longer prints a `margin_for_rate` table for
the flatline: its margin is not a rate, the same answer's `reading` said
so in words, and two contradicting halves of one answer are worse than
either.

### A file can be wrong in more places than the margins expect

`analyze_data` sets its margins from the file itself, so about 1 % of any
file is flagged and only `separation` says whether that 1 % means anything.
Separation was one ratio — the worst row against the row at twice the
target rate — which can only see a fault SMALLER than 1 % of the file. A
twenty-row collapse in a fifteen-hundred-row file put fault rows on both
sides of that single ratio, which then read ~1, and the answer said
"nothing stands out … the tail of the file rather than a fault" over a
column that had dropped by a factor of twenty.

Separation is now the largest step anywhere in the sorted scores: for every
block size, the block's worst row against the row at twice that depth, and
the answer is the biggest of those with the block size that produced it
(`stands_apart_rows`). A tail thins gradually and every ratio stays near 1;
a fault has one block size where the ratio jumps, wherever it is.

### The forecast says what it is worth

- **The default margin was four of the model's own standard errors, and
  those standard errors are optimistic.** A backtest routinely finds the
  95 % interval covering three readings in four; judging a stream at four
  of them is not "four sigma" but "however loud this model's optimism makes
  it", and on a real feed it was a version flagging several percent of every
  window from the moment it was switched on. `train_forecast` now sets the
  margin from the stream's own z-scores, the way an import calibrates the
  forests it has just trained. A margin a reader has moved is left alone.
- **`season: 144` beside ARIMA(0,1,0) with s = 0.** The number was the
  period the order search was OFFERED, not one anything modelled. Every
  forecast answer now says how many features' chosen forms actually use it,
  and says plainly when the answer is none.
- **`forecast_backtest` reads its own numbers.** Per feature: whether the
  fit beats carrying the last value forward, and whether the 95 % band
  covers what it claims. For the model: a verdict, including the case where
  no feature beats persistence and the version is adding noise to the
  ensemble. `skill_vs_seasonal_naive` flatters when the seasonal naive is
  dreadful, and the reading says to compare the baselines' errors first.
- **`forecast` is readable on a wide model.** One ARIMA per numeric feature
  times loglik/aic/aicc/bic/phi/theta/standard errors is a page of
  diagnostics per column; on a thirty-column model the values a reader came
  for were buried in it. The order is now one line, the chosen form is
  named, and `detail: true` brings the rest back; `features` narrows to the
  columns asked for.

### The metadata patch

- **A version name the model does not have is refused.** It used to create
  one, silently, with default geometry — so `{"autoenocder": {"enabled":
  false}}` answered success while the real autoencoder stayed on. Adding a
  version is still one flag away: `replace_versions: true` makes the object
  the whole list, which is what the dashboard's JSON editor sends and where
  unknown names are the point.
- **A margin moved by an edit is in the audit trail.** The tool promises
  "every change of a version's alert line — by a person's edit or
  finetune", and only fine-tune was writing. Every door now goes through
  one function.
- **What the config could not hold is reported.** `step_size: 0` under a
  seasonal window becomes 1, a forest of no trees becomes one tree: rules
  that have always existed and always applied in silence, so a caller read
  back a value it never sent and blamed the nearest flag. The answer now
  lists every field the patch named and the config did not keep.
- `editable_fields` and the error message agreed on five fields and six.
  `replace_versions` is not a field but a flag on the patch, and the
  message says so.

### One shape for one thing

- `describe_model` and `edit_model` answer with the same record. The write
  tool used to hand back the raw metadata — the scaler, the score epoch,
  the positional flatline arrays — while the read tool showed less than it,
  so a reader had to edit a model to see what it held. Both now carry the
  flatline references, the forecast summary and the absurd readings; neither
  carries the internals.
- **Times are ISO-8601 UTC wherever they are a wall clock.** `list_models`
  has always promised it; `sources`, `list_tasks`, `task`, `audit` and the
  forecast's `trained_at` were answering in Unix seconds, so one session
  held two spellings of a moment with no rule for which was which. Row
  stamps are untouched: on a count clock they are ordinals, and the tools
  that carry them say so.
- **A window reports both its bounds.** `to: null` meant "the newest stored
  point", which is a moment the service knows and the reader does not.
- **`by_version` counts every version, including the zeros.** Leaving them
  out made "this version flagged nothing" and "there is no such version"
  the same answer.
- **A source record written before a field existed gets that field.** An
  old source answered with eight fewer keys than a new one and every reader
  had to know which absences meant "not set". An analysis result cannot be
  rewritten — it was produced once — so an old one now says so instead.
- The margin a score was compared against is rounded like the score. It is
  derived from the stored setting, not the setting itself (which stays
  verbatim: a rounded setting is a different setting), and at seventeen
  digits it was the one unrounded figure in the answer.

### Answers a reader can act on

- **`import_data` says why the margins were or were not set.** `calibrated:
  false` covered four different situations, one of them the normal case —
  a model already trained keeps the margins its owner left it. It now says
  which, and takes the same `rate` knob `fork_model` and a data source have.
- **`fork_model` reports both alert rates.** `rate` is what EACH version is
  set to flag; a point is anomalous if any of them does. Asking for 1 % and
  reading back 3.9 % with nothing to explain it looks like a broken knob.
- **A filter that cannot match is refused.** `min_votes: 99` on a
  nine-version model answered "0 anomalies", which reads as good news. A
  `count` past the 200-row cap now says it was cut.
- **`calibration`'s "on target" means on target.** A version flagging six
  rows in ten thousand — a seventeenth of what a 1 % margin aims for — read
  as on target, because the rule was in effect "flagged > 0".
- **`false_positive` needs a verdict to dispute.** The label could be
  attached to any stored row, and calibration leaves labelled rows out — a
  way to move a margin with no audit entry.
- **A column sent as `null` is named as null**, not merely as missing.
- **Errors carry a next step.** Successful answers have named their
  follow-up tool for several releases; failures named none, and a 404 or a
  403 is exactly where a caller needs one.
- **The blame for a broken relation names the pair.** The autoencoder's
  attribution is reconstruction error per field, and a broken relation puts
  error on both ends: when a temperature freezes, the humidity the net
  predicts FROM it goes wrong too and can carry the larger share. Where the
  top two shares are of the same order, the finding is reported as the pair.

### Sending less

- **`analyze_data` and `import_data` take a file the organisation's folder
  already holds**, by the name `list_files` gives. Inlining a five-kilobyte
  CSV into a tool call costs its whole size in the conversation, twice —
  and every analysis and import this service runs leaves its input right
  there in the folder.
- **`list_models` is an orientation, not a dump.** A dozen thirty-column
  models cost four thousand tokens of column names and margins before a
  reader had asked about any one of them. The default is a column count and
  the versions that judge; `detail: true` is the old shape.

### Not bugs

- **`Authorization` headers were never leaked.** A header whose name
  carries a credential — authorization, cookie, key, token, secret,
  password — has always been masked, and `Digitraffic-User` is shown
  deliberately: knowing what is being sent is the point of reading the
  record. The tool description said "Header values are masked" without
  qualification, and that is what was wrong.
- **`true` reads as 1 on purpose.** A status flag is a 0/1 channel and one
  of the things a stream watches; a boolean landing in a column of real
  measurements is judged like any other reading far outside that column's
  range. The schema said "must be a finite number", which is not what the
  service does.
- **`replace_versions` resets nothing.** The `step_size` that came back as
  1 was the version-config sanity rule above, which has nothing to do with
  the flag; the flatline margin that survived is `replace_versions` working
  exactly as documented. The surprise was the silent normalisation, and
  that is what is fixed.

## 0.31.0

A reading that cannot be a measurement is flagged, stored, and left out
of every fit.

- **One reading of `1e200` used to make its feature stop being watched.**
  0.29.0 stopped it crashing the service; it did not stop it poisoning
  the model. The scaler's std became 9e198, every real reading
  standardised to nought, and the feature was blind until the reading
  left the ring — fourteen weeks at a minute's step and the default cap.
  The forests were no better off (a split is drawn uniformly between a
  column's min and max) and neither was the forecast (one such reading
  sets the innovation variance so high that every later reading is nought
  sigma from the forecast, which reads as a perfect hit).
  Now the point is stored and flagged like any other — flagged HARDER,
  because the range guard sees it against a scale it did not move — and
  marked absent for fitting only. The scaler, the forests, the flatline
  reference, the autoencoder and the forecast all skip it, each through
  the "absent reading" path 0.29.0 already built. Judged against the
  feature's own median and 1.4826·MAD over a bounded sample, past 1000 of
  those; a column with too few readings, or no spread, is left alone.
  The metadata reports what was left out per feature under
  `absurd_readings`, and a retrain says so on the log. An existing
  poisoned model heals on its next retrain.
- **A forecast fit with a non-finite innovation variance is not
  converged.** The check was `sigma2 > 0`, and `inf > 0` is true, so such
  a fit was kept and then answered every reading with a standard error of
  infinity.
- **A feature the forecast cannot score is absent, not 0.0.** Dividing by
  an infinite standard error answered zero, which reads as "the reading
  landed exactly on the forecast" — the loudest way to say nothing, and
  the same silent false coverage as the `se = 0` case fixed in 0.27.0,
  by a different route. It is now left out of the verdict and out of the
  maximum, like a reading nobody sent.
- **The forecast's z-score is capped at ±1e6**, like every other
  standardised value, so a reading of `1e308` gives a number instead of
  the `null` a non-finite score serialises as.

## 0.30.0

A model belongs to an organisation, and an organisation is a database.

- **The flat store is gone.** Every model was a directory under one root
  shared by every tenant, with ownership recorded on the side. So a name
  was global: the first organisation to use `boiler` took it, and the
  second got a 403 that told it the name exists and could never create
  its own. Everything a model is — metadata, the ring of raw points, the
  forests, the autoencoder, the forecast, labels, the audit trail — now
  lives in `<root>/orgs/<org>.db`, the same SQLite file that already held
  the members and the keys. A name is unique WITHIN an organisation and
  means nothing outside it, and a name another tenant uses answers 404.
- **Evicting the oldest point is one DELETE.** At the cap the old store
  appended the line and then rewrote the whole log — 15 ms at 14 700
  points and linear in the cap, so a model at the 150 000-point default
  spent about 300 ms per point rewriting. It is now a range delete over
  an index, and the point, the eviction and the counter that says how
  many points there are go in as ONE transaction: a crash between them
  used to leave the ring and `n_seen` disagreeing.
- **Thread-safe by construction.** A `Store` holds no connection — one is
  opened for an operation and closed with it — so it never leaves the
  thread that made it, and `Database`/`Statement` are now `% NotSend` in
  the stdlib binding so the compiler enforces that instead of a comment.
  Threads share the file: WAL for concurrent reads beside one writer,
  `busy_timeout` so a second writer waits, and `BEGIN IMMEDIATE` for
  every multi-statement write, which is the form the busy handler is
  allowed to retry. A new suite (`storeconc_test`) runs four threads
  writing into one database and checks every ring afterwards.
- **Adoption moves the model.** A point that arrives without a credential
  naming an owner still waits in `public`, and the home organisation may
  still adopt it — but a model is rows in a file now, so adopting it
  carries them across and removes them from `public`.
- **Migration is automatic and reversible.** The first run of any command
  moves each leftover model directory into the database of the
  organisation whose `models` row claims it (`public` when none does) and
  moves the directory aside under `<root>/migrated-<time>/`. Nothing is
  deleted. 12 models and 116 MB migrated in 1.5 s here.
- **`anomaly --org <id>`** picks which organisation the CLI works in;
  without it the CLI sees `public`, the organisation a store with no
  sign-in collects into.

Two leaks ASan found on the way, both older than this change: an HTTP
source built two Strings per header of every fetch and freed neither, and
every source run leaked its own id.

## 0.29.0

An agent's third session found the reading that took the service down.

- **`ingest_point {y: 1e200}` then `retrain` killed the whole service.**
  Not the retrain: the score after it. The scaler's sum of squared
  deviations overflowed to infinity, the persisted std became a JSON
  `null`, the metadata no longer parsed, `model_open_at` replaced it
  with a fresh one (0 features, 0 points) and saved that over the model,
  the old two-column forests loaded anyway, and the next point — of no
  columns — sent the forest walking off address zero. Every link is
  fixed at its root:
  - the scaler's arithmetic cannot overflow on finite input (mean as a
    sum of `v/m`, deviations halved and scaled by the largest before
    squaring): `{1e200, 0, 0, 0}` has a std of 4.3e199, not infinity;
  - a reading that is not a finite number (`1e999` parses to one) is
    refused, named, on every path that encodes a point;
  - a metadata file that does not parse is set aside as
    `metadata.json.corrupt-<time>` and logged, never overwritten; a
    forest whose width is not the metadata's feature count (or a window
    of it) is not loaded;
  - `iforest` 0.1.3: a point of the wrong length scores 0.5 ("no
    information") instead of being read past its end;
  - a standardised value is capped at ±1e6 sigma, and the autoencoder's
    normalised input likewise, so a reading of 1e308 gives a score that
    is a number, not `null`;
  - the persisted scaler never carries a non-finite mean or std.
- **A column the point leaves out is scored at its training mean.** It
  was a raw 0 for every forest and the range guard, which after
  standardisation is however many sigma zero lies from the mean: a
  sensor that skipped a tick read as a reading of nothing, and the
  guard blamed a value nobody sent (`katoksen_ilmanpaine` at ~1000 hPa
  missed the margin by 3e-4). Absent is now NaN through the projection,
  the scaler standardises it to 0 (the mean, the one value that says
  nothing), the forecast reads it as a gap, and the autoencoder fills it
  with the midpoint of its training range. The verdict still lists the
  columns under `missing`.
- **A patch key the service does not read is refused with its name.**
  `edit_model {schedule: {forecast: 500}, versions: {forecast:
  {window_size: 48}}}` answered success and applied half of it. Unknown
  keys are now named at every level (`patch.bogus`, `schedule.forecast`,
  `versions.daily.window`), and a version value that is not an object
  is refused too.

## 0.28.0

The findings of an agent's second session — synthetic data through MCP —
and the visualiser it asked for.

- **A drift form, and the tie goes to the simpler form.** An exact ramp
  chose a Fourier form with near-unit roots that tracked it twelve steps
  and then ran away (forecast 48 where the truth was 120; skill −14),
  because the plain ARIMA has no drift and could only climb with a unit
  root. `arima` 0.4.0 puts a linear drift among the regressors; `drift`
  and `fourier4+drift` are candidates; the candidates are tried simplest
  first and a richer form takes over only when its holdout error is 5 %
  smaller. On a ramp with noise the drift form beats the naive forecast
  by half twelve steps ahead (test); an exact ramp is deterministic and
  skipped.
- **An exact forecast that is wrong is an infinite surprise**, never a
  silent zero: with no scale to floor the sigma (a model from before the
  floor, a feature the fit reproduced exactly) a reading off the forecast
  now scores ±1e6, so the feature cannot drop out of the verdict unseen.
- **A point may carry its own clock.** `/detect` and `/forecast` read a
  `timestamp` field (unix seconds or ISO-8601) as the time the point is
  stored under, provided it is not older than the newest stored point —
  a stream is a sequence, history has the import route. The forecast's
  answer warns when the newest gap is unlike the ring's step: the models
  forecast by row, and the times are the step counted from the newest
  point.
- **The forecast from any stored row.** `GET …/forecast?origin=R` and the
  MCP tool's `origin` replay copies of the models up to row R and answer
  with the forecast made there, to put beside what followed. The
  visualiser draws it: a slider under the chart moves the origin, the
  forecast and its bands lie over the actual rows that came after, a
  drag across the chart zooms into a stretch (so a forecast is never a
  few pixels wide at the end of a long ring), double-click restores,
  `?origin=<row>` links to a view.
- **Backtest:** the rows before the first origin now cover a season, so
  the seasonal-naive baseline exists for a 1 440-row season; the answer
  says that the coefficients are in-sample and the skill optimistic (the
  form was chosen out of sample).
- **`anomalies` under a `versions` / `min_votes` filter** says the filter
  kept N of the window's M, instead of asking for a larger count.

## 0.27.0

- **The forecast verdict has a floor.** A calendar sine fed as data had a
  standard error near zero, so a deviation invisible on its own scale was
  a thousand sigma and one such feature set the version's line for the
  whole model (margins of 180 and 2 700 on live models). A reading is now
  judged against the larger of the forecast's standard error and 2 % of
  the feature's own spread (1.4826 × the median absolute deviation of the
  fit window), recorded per feature as `spread`.
- **Features that are not readings are not forecast.** A two-valued flag,
  a counter that rises by a step and resets (an uptime, a "seconds since"),
  and a signal the chosen form reproduces exactly (holdout error under a
  millionth of the spread) are left out, each named with its reason in
  `skipped`; the temperature next to them is watched alone. An exact fit
  (σ² = 0) is judged on the holdout like any other form instead of being
  discarded, which is what lets the deterministic case be seen.

## 0.26.0

The findings of an agent that ran the service through MCP alone, in the
order they mattered.

- **Margins someone set stay set.** A fork's metadata began untuned, so
  the next scheduled train ran the first-train calibration over margins a
  person had just fine-tuned, silently. A margin set by a person, a key or
  a finetune now marks the model tuned (`tuned_at`), the calibration never
  runs over it, and a fork inherits it from its source.
- **An audit log of margin changes.** Every change of a version's alert
  line is appended to `audit.jsonl` — when, by whom (`actor`: an e-mail or
  subject, `key:<id>`, `source:<id>`, `cli`), how (`edit`, `finetune`,
  `autotune`), which version, from what to what — and read back by
  `GET /models/dynamic/<m>/audit` and the MCP tool `audit`.
- **Fine-tune says when it could not do what was asked.** On a coarse
  feed the forests' scores tie in runs and the cut takes or leaves a run
  whole: 0.18 flagged nothing, 0.17 flagged 9.6 % of the window. The
  report now carries a `warning` per version when the achieved count is
  under half or over twice the one asked, and a margin of 0 — which flags
  every row whose score is at or below 0 — is never written: when no
  margin at or above 0 flags this few, the version is left as it was and
  the report says so. `applied` per version.
- **A source moved to another model starts its span over.** The span said
  what the old model had seen; the new one had seen none of it, and the
  history between the old span's ends never arrived. A changed `model` now
  resets `first_time` / `last_time` like a changed query does.
- **Backtest cells with nothing to compare are `null`**, not a 0 that reads
  as a perfect forecast: `seasonal_naive_mae` when the season does not fit
  the window, `mape` on zero readings, the skills without a baseline.
- **`season: -1` is no season.** The 0.24.0 change made 0 mean "from the
  step" and left no way to say none.
- **`train_forecast` names what it left out and why** (`skipped`: a constant
  feature, too few readings in the fit window, no fit).
- **The persistence forecast is a candidate.** ARIMA(0,1,0) — the last
  value carried forward — stands beside the other forms in the holdout
  selection, and is what a feature gets when nothing beats it.

## 0.25.0

- **The form of each feature's forecast model is chosen on a holdout.**
  A minute-step temperature got a Fourier day it did not have, and the
  naive forecast beat it an hour ahead. Now every candidate form — a plain
  ARIMA, the seasonal polynomial where the season fits a state, Fourier
  terms of the season with two, four or six harmonics, the week added
  where the window holds three — is fitted on the fit window's first part
  and judged on its last fifth by the mean absolute error of its
  forecasts up to twelve steps ahead; the best is refitted on the whole
  window; the metadata records the form (`selected`), its holdout error
  and the naive forecast's beside it (`holdout_skill`), and the drawer
  shows them per feature.
- **A NaN in a JSON answer no longer takes the whole listing down.** A
  model whose forecast state held a NaN standard error made
  `/models/dynamic` an invalid document (`nan`), and the dashboard, unable
  to parse it, failed to open any model ("Cannot read properties of null
  (reading 'alias')"). The stdlib's `json_float` now writes `null` for a
  NaN or an infinity, as JSON requires.

## 0.24.0

- **A long season no longer hangs the server.** A minute's step made the
  forecast version's season 1 440 rows, and a SARIMA polynomial at that
  lag is a 2 880-wide state with an 8-million-cell covariance per feature
  — training it ate the memory and the service with it. A season past 168
  rows is now Fourier terms (`arima` 0.3.0: four harmonics, least squares,
  a plain ARIMA on the residuals), and the week is added as Fourier terms
  whenever the fit window holds three of them, so a daily polynomial gets
  its weekend too. The same three features over 5 700 minute points fit
  in 1.2 s and 36 MB; thirteen features over 18 000 rows in 0.6 s, and
  their backtest skill against the naive forecast went from 0.42 to 0.95
  on the commit rate once the day was modelled. A version whose season
  is 0 takes it from the ring's step on every explicit train, not only on
  the first `/forecast`. The replays a scan and a backtest make keep the
  regressors' phase (the fit window's first row is remembered as a
  sequence number).

## 0.23.0

- **Proper forecasts.** `POST /forecast/<m>?horizon=H` is `/detect`'s twin:
  the point goes in under the same rights and the answer carries the
  verdict and the forecast from it — the next H values of every watched
  feature with 80 % and 95 % intervals and the time of each step, the
  newest point's plus the ring's step. A model without a trained forecast
  version gets one fitted on the first call once it has trained, the
  season from the step (144 rows at ten minutes, 24 at an hour, 7 daily).
  `GET …/forecast` answers the same shape from the newest stored point.
- **Measured, not assumed.** `GET /models/dynamic/<m>/forecast/backtest`
  (`anomaly backtest`, MCP `forecast_backtest`, the drawer's Backtest
  button) replays copies of the models over the newest N stored rows and
  reports, per feature and step, MAE, MAPE, the 95 % interval's coverage
  and the skill against carrying the last value forward and against the
  value one season earlier. The test pins it: on a 24-row rhythm the
  seasonal model removes over 30 % of the naive error and the 95 %
  interval holds over 70 % of one-step readings.
- MCP `forecast_point` (ingest rights, like `ingest_point`) and
  `forecast_backtest` (every member); forty tools. The visualiser draws
  the forecast and its bands past the end of the trace.

## 0.22.0

- **The first train calibrates.** A model fed by a data source or a file
  arrived as a whole with its default margins, and nothing ever set them:
  on ten-minute weather they flagged a third of the ring. The run — or the
  import — that first trains a model now fine-tunes it to `finetune_rate`
  of the ring (a source's field, default 0.01; `?finetune=R` on the import
  route), sets the forecast version's season from the points' step (144
  rows at ten minutes, 24 at an hour, 7 for daily data), and remembers it
  in the metadata (`tuned_at`). Later runs never touch the margins — a
  calibration repeated on every run would fold the real anomalies into
  the rate — and `finetune` does, on request. A ring too small for the
  rate to flag one row is left untuned until a run brings enough.
- **Nothing from the future.** A feature type or an http answer is fetched
  whole, and its window ran to a far future: a price list published a day
  ahead landed as points dated tomorrow, and the span, the calendar
  features and the forecast moved ahead of the clock. The window now stops
  at the fetch time (`allow_future: true` opens it for a source where the
  future is the point) and the first run honours `history_hours` for these
  kinds too. `history_hours` defaults to 168 — a week, so a daily rhythm is
  seen seven times.
- **A second date column is not a feature.** A record's interval end or
  publication time, taken as text, was a category per row. Unless named in
  `features`, a string that reads as a date is left out.
- **Only a credential is masked.** `Authorization`, `Cookie`, and any
  header with key, token, secret or password in its name are shown as
  `••••••••`; a header that only names the caller (`Digitraffic-User`) is
  shown.
- **The preview says what a person choosing features should know:** per
  column `constant` (never moves), `sparse` (present in under half the
  rows) and `used_as_feature` (a date column or the identity is not taken
  unless named).
- **The catalogue, sized for a context window.** The MCP tool
  `source_catalog` answers with id, kind and title per entry, `filter`
  narrows by a substring of id or title, and `query` shows one entry in
  full with its parameters, instead of the whole 300 kB.
- `create_source` / `update_source` take `allow_future` and `finetune_rate`.

## 0.21.0

- **Data sources through MCP.** An agent acting for an administrator can
  now do what the Sources page does: `create_source` adds a source — a WFS
  stored query or feature type, or a URL answering JSON — with its kind
  and every setting the record takes (URL, query, mode, parameters,
  features, categorical columns, clock, model, schedule, method, headers,
  body, path); `update_source` changes any field, the kind included;
  `delete_source` removes one (`confirm: true`); `run_source` fetches now
  or backfills; `source_catalog` and `source_preview` browse a service and
  show a query's columns first. Every member (not an ingest key) reads
  them with `sources` and `source`, header values masked, as the HTTP API
  masks them. The rights are the API's own: the tools call the routes in
  process under the caller's principal, so an ingest key is refused and a
  viewer does not see the writing tools at all. Thirty-eight tools.

## 0.20.0

- **The forecast version: a seasonal ARIMA per feature.** The forests see
  a point as a whole and the guards one reading at a time; neither sees
  order beyond the timevector's window, so a temperature that reads an
  ordinary trough value at the top of its daily cycle passed every one of
  them. The new `forecast` version (`src/forecast.nu`, on `packages/arima`)
  fits one SARIMA per numeric feature at each retrain — `arima_auto`'s
  stepwise order search, the season the version's `window_size` gives, the
  features fitted on the machine's threads, gaps bridged for the fit —
  keeps each model's Kalman state current point by point, and judges every
  reading by how many standard errors of its own forecast it landed from
  it: the decision value is `−max|z|`, the margin a sigma count (4 by
  default), and the verdict names the feature. A reading a point leaves
  out is a gap to the model, not a zero. The states are persisted with the
  ring sequence number they stand at and caught up from the ring's stored
  rows when a request opens the model, so a service restart loses nothing;
  a scan replays a copy of the models from 500 rows before its window.
  Off by default: `anomaly train-fc <model> [--season S]`,
  `POST /train/forecast/<m>` (`{"season": S, "window_points": N}`), the
  dashboard's Forecast section, or the MCP tool `train_forecast` fit it
  and switch it on; `GET /models/dynamic/<m>/forecast?horizon=H`,
  `anomaly forecast <model>` and the MCP tool `forecast` read the next H
  values per feature with standard errors. The rights are the
  autoencoder's: training is a write, reading is membership. The test
  (`tests/forecast_test.nu`, 48 checks) feeds a 24-row rhythm and shows the
  contextual point flagged and named by the forecast and passed by the
  forests, the gap, detect_only leaving the states alone, the scan
  agreeing with the stream, a reopen carrying on from the file, the mute.
- `packages/arima` 0.2.0 underneath: the exact likelihood by the
  Chandrasekhar recursions (a weekly-season fit 30× faster, the order
  search 80×), a fair CSS screening, the streaming step O(r) once the
  covariance has converged, `arima_restart`, `arima_clone`, gaps.

## 0.19.0

- **HTTP sources: a URL answering JSON, polled with headers.** Most of
  what a service publishes is not a WFS but a URL that answers JSON — a
  REST API behind a key, a device's status page. A source of `kind:
  "http"` is the URL as given (query string and all), a `method` (GET,
  POST or PUT), `headers` (an `Authorization`, a `Digitraffic-User`), a
  `body` for POST, and a `path` to the records in the answer (dotted,
  indexes allowed: `data.items`, `stations.0.values`; empty = the whole
  answer). An array gives one record per element, an object one record;
  nested objects are flattened (`current_temperature_2m`), numbers and
  booleans are numbers, short strings are text, arrays and nulls are left
  out; the clock is read as for a feature type (`time_field`, detected, or
  `none` for a snapshot series). Header values are an administrator's
  secrets: the API shows them masked (`••••••••`), and the mask sent back
  on an edit keeps the stored value. The Sources page gained the kind
  switch, a header editor and a body field. Verified against Open-Meteo
  (no headers; the forecast time is the clock, so a second poll lands
  nothing) and Digitraffic (the `Digitraffic-User` header the service
  requires; 107 sensors of one station, their names categorical).

## 0.18.0

- **Any WFS: feature types, not only stored queries.** A GeoServer or a
  MapServer — the City of Helsinki's open data, the Finnish Transport
  Infrastructure Agency's, SYKE's, the German weather service's two — has
  no stored queries worth the name but publishes feature types, and a
  GetFeature by type name answers in wide form: one feature per member, a
  property per element, a geometry. The catalogue now reads
  `GetCapabilities` (every feature type, `kind: "type"`) and, where the
  service offers them, `DescribeStoredQueries` (`kind: "stored"`); a
  feature-type source is fetched whole on every run (at most `count`
  features, `bbox` / `cql_filter` / `sortBy` passed through, WGS 84
  latitude-first asked for by URN), pivoted one record per feature — every
  simple property a number or a text, nested ones flattened, `NaN` dropped,
  `gml_id`, `lat`/`lon` from the geometry's first coordinate — and its clock
  read from a chosen or detected date property (`time_field`; `none` stamps
  each fetch with its own time, a snapshot series). Its span moves only
  with the clocks of features that landed, so the same features never land
  twice and a reading published late is not skipped.
- **Categorical columns.** A source's `categorical` list names the chosen
  columns to store as text — a coordinate, a station code — so the model's
  one-hot encoding makes an identity of them and an anomaly is judged per
  place. The preprocessing gained `meta_declare_column`: a column declared
  categorical before its first value keeps that kind, where a
  numeric-looking string would have been judged a number. The preview
  reports each column's kind (number, text, time, mixed), its distinct
  values, and the Sources page has a number/category toggle per column and
  a clock selector.
- **Fixed in the toolchain on the way.** `stdlib/ext/xml.nu` ended an
  element inside a comment that stood right before its closing tag, losing
  every later sibling (a MapServer `GetCapabilities` parsed to one child).
  `stdlib/std/tls.nu` never read the ALPN a TLS 1.2 ServerHello selects,
  so a load balancer that chose h2 there (avoinapi.vaylapilvi.fi) was
  spoken to in HTTP/1.1 and every request to it failed.

## 0.17.1

- **The Sources page lays out.** The list was a ten-column table: on a
  1200 px card the action buttons ran off the right edge and a long feature
  list stacked the row twenty lines high. Each source is now a two-line
  card — name, state and model on the first line, the query, parameters,
  schedule, last run, row count and features on the second, the actions
  beside them — and the actions drop under the name below 900 px. The
  failure reason of the last run reads under the card.
- **Features are chosen by tapping, not typing.** In the Sources editor a
  preview row is the control — tap it to take the column or leave it — and
  the chosen features show as chips under the table, each a tap to toggle;
  a saved source opened for editing shows its chips straight away, so a
  feature can be dropped without a preview. A stored query's `parameters`
  list (a comma-separated list of names nobody knows by heart) is marked
  optional: left empty, the service answers with its default set and the
  columns are picked from the preview.
- **The Models page at every width.** `main` was pinned to 1200 px, so a
  narrower window cut the action buttons off the right edge; the created
  date broke in the middle of its ISO string; the six buttons stacked one
  per line. The page now takes the viewport up to 1500 px, a long name or
  alias wraps in its own column, dates read `2026-09-07 08:34` and never
  break, the buttons sit on one line from 1300 px and on two below it,
  and under 1000 px the features, created and versions columns step aside
  so the table fits. Checked at 1000, 1200, 1400 and 1920 px.
- **The header wraps on a phone.** Six navigation links and the sign-in
  chip made every page 650 px wide on a 412 px screen; the header and
  its navigation now wrap, and the Sources page fits a phone with no
  sideways scroll (the column table scrolls inside its own box).

## 0.17.0

- **Data sources: a WFS fetched on a schedule.** An administrator can
  point the service at an OGC WFS 2.0 endpoint — `https://opendata.fmi.fi/wfs`
  is the one it was built against — browse its stored queries, pick one,
  fill in where (`place`, `fmisid`, `bbox`…), preview what the last hours
  pivot into and tick the columns that become features, then say which
  model to feed and every how many minutes. The record lives at
  `orgs/<org>/sources/<id>.json`; a scheduler thread runs every enabled
  source when its interval has passed, asking only for the observations it
  has not seen yet, so nothing lands twice, and reaching back before the
  first fetch on request (`?backfill_hours=N`). The answer's long form —
  one `(location, time, parameter, value)` per member — is pivoted into one
  record per location and time with the observation's own clock, `NaN`
  readings dropped, and imported the way a file of history is. The network
  wait happens with the service lock released. New: `src/wfs.nu`,
  `src/sources.nu`, the `/api/org/sources` routes (list, create, change,
  delete, run, catalogue, preview), the *Sources* dashboard page,
  `[sources] enabled` / `ANOMALY_SOURCES`, and a suite of 143 checks over
  recorded answers — no network in the tests.

## 0.16.1

- **The Models page centres on a wide screen.** `main` was a 1200 px box
  with `margin: 0 auto`; when the model table needed more — hash names
  with an alias under them, six action buttons — the table ran out of the
  box to the right and the page read as off-centre. The page now widens
  with its table up to the viewport (`width: fit-content`, at least 1200
  px) and stays centred; below that the action buttons wrap and the table
  scrolls inside its own wrapper instead of being cut off.

## 0.16.0

- **The ring's fill, beside the lifetime count.** `n_points_seen` never
  stops climbing — it is the retrain schedule's clock and counts every
  point the model ever accepted — so once the ring was full the dashboard's
  *Points seen* read far above `max_data_points` and looked like a cap
  that did not bite. It did: the metadata now also carries
  `n_points_stored`, the rows in the ring right now, kept in step at every
  ingest, import, cap change and reset (and derived as
  `min(n_points_seen, max_data_points)` for metadata written before it
  existed, which is what the ring held by construction). The Models page
  leads with it — *Stored 150,000 · seen 1,203,411* — and the drawer says
  which count the schedule follows. The MCP model briefs carry it too.

- **Export.** `GET /models/dynamic/<m>/export?format=csv|jsonl` is the
  stored points as a download: the whole ring by default, or the same
  `from`/`to`/`last` window, `fields` projection and `limit` that `/data`
  takes — the two share one row selection now, so they cannot disagree
  about a window. CSV has one column per field any exported row carries,
  `timestamp` first, so a field a sensor sent only sometimes is a column
  with gaps and not a ragged file; text is quoted per RFC 4180, null is
  empty, a nested value is its JSON text. JSONL is the records line for
  line, which `POST /import?format=jsonl` takes back unchanged. The
  response is `Content-Disposition: attachment` with `X-Rows`. The Models
  drawer exports a model, the Anomalies page the selected range; both go
  through `fetch`, because with sign-in on a plain link would carry no
  token. A viewer may export: it is reading.

- **A retrain keeps the layout.** `POST /train/autoencoder/<m>` with no
  `hidden` (and the CLI and library with an empty layout) now retrains a
  trained net with the layers it has, and only a first train falls back to
  64-32-64: the dashboard's *Retrain autoencoder* with the box left empty
  used to quietly replace a 64-16-64 net with the default. The box is
  prefilled with the trained layers, and the training response reports
  `layer_sizes`.

- **Models page.** Every row has *Anomalies* and *Visualize* buttons that
  open that model, and a *Features* column (the frozen feature count, or
  the columns seen before the first train).

- **Anomalies page.** *Max points* defaults to 50 000 and is documented as
  what it is: the newest N of the range, biting only when the range holds
  more. Stepping through points with the arrows no longer tears the popup
  down and rebuilds it — the last point's tables stay, dimmed and at
  their height, until the next one's are ready, and the record and the
  verdict are fetched in one round trip when the scan knows the time.

- **Sign out signs out.** The button now reloads the page after
  forgetting the session, so what the page had fetched for the signed-in
  person leaves the screen with them; the sign-in card also hides the
  page's `main` rather than covering it. The Organization page drops the
  notice above its model list that said nothing the list did not.

- **A logo.** `static/favicon.svg` — six petals and the one that is not,
  with the arrow that leaves the cluster — is every page's tab icon and
  header mark.

## 0.15.0

- **A flatline guard.** A sensor that has stopped moving hides from every
  per-point check: a gauge frozen at an ordinary reading sits inside its
  training range for as long as it likes, and the forests, the range
  guard and the autoencoder all stay quiet. The new forestless `flatline`
  version watches each numeric column's recent run — how long it has
  repeated one value, or, when it dithers in its last digit instead, how
  far its spread over the window has collapsed against the stream's own
  quietest windows in training — and flags when the run fills the window
  (`window_size`, 60 rows) or twice the longest run training held,
  whichever is longer, so a rain gauge that reads zero for hours has to be
  quieter than it ever was before it counts. The references are fitted at
  every retrain and stored under `flatline` in the metadata; the decision
  value is minus the largest stuck fraction over the columns, the margin
  is that fraction (0.9 by default, `units: fraction`), and the verdict
  names the column, as the range guard does. Fine-tune leaves its margin
  alone — a rate target would only ever loosen it — and calibration
  reports it; `edit_model` sets it. A model from before it gains it at its
  next retrain. `meta_default_versions` now has seven entries.

- **Only the calendar cycles the training data has been round.** A cycle
  the rows have not covered twice is not a cycle the forests can learn,
  it is a date: eight days straddling a month boundary carried a month
  feature that split them into "before" and "after", and every point on
  the rare side scored as unusual for the day it was taken. A retrain
  keeps the hour features once the training rows span two days, weekday
  once they span two weeks, month once they span two years (`train_span`
  in the metadata; an unknown span keeps every cycle), and a later,
  longer retrain brings the rest in.

- **A stale autoencoder does not score.** A net whose input names
  features the current encoding no longer makes — a cycle dropped by the
  rule above, or the encoding bump of 0.14.0 — projected them as 0, a
  reconstruction error thousands of times the threshold on every point,
  so the model flagged everything. Such a net is now stale: it gives no
  verdict, the model reports `retrain_required`, and the next forest
  retrain replaces it whether the schedule says so or not.

- **Missing columns are said, and a bare question refuses them.** A stored
  point that leaves out columns the model knows — a sensor that skipped a
  tick — is still a point in the stream, scored with those columns at 0
  (the training mean); the verdict now lists them under `missing`.
  `/detect_only` and `score_point`, a question about a hypothetical
  point, refuse with the columns named: a question about a point carries
  the whole point.

- **The scan judges the window, not only its flagged rows.** `anomalies`
  answers with `flagged_by_version` (each version's count over the whole
  window) and `window { from, to, one_time }`; `anomaly_summary` over MCP
  turns them into `warnings` — no row flagged (margins may be loose for
  this data), a version flagging a tenth or more (a margin too tight, or a
  version trained on data unlike this window), every row on one stamp (a
  file imported without its time column named, so the time windows all
  see one instant) — and `calibration` gives each version a `reading`
  (quiet, loud, on target) and the model a `verdict`.

- **An analysis says whether its anomalies mean anything.** The margins of
  `POST /api/analyze` are fitted to the file, so ~1 % of any file is
  flagged whatever it holds. The result now carries `worst_severity`,
  `separation` — the range guard's `|z|` of the worst row over the row at
  twice the cut, a linear magnitude where a forest's decision function
  saturates and the autoencoder's error is heavy-tailed — and a
  one-sentence `reading`: the flagged rows stand apart from the file, or
  they are its tail.

- **MCP: a model by its alias, a description that fits a context window.**
  A tool given a name the organisation has no model under looks it up as
  an alias among the models the caller may see and proceeds under the
  real name. `describe_model` gives a categorical column with more than
  twelve levels as its count, a sample and a note (a time-of-day or an id
  read as text is one feature per value — better dropped or encoded as a
  number), a long feature order as its count and first forty names, and
  the model's warnings — most of the ring evicted, a stale autoencoder —
  at the top. The calibration reading and the server instructions explain
  the flatline guard's units beside the others.

- **The importer takes `format: "fmi"` and cleans JSON rows.** The weather
  service's export is a CSV under its own name; `fmi` is accepted as one
  (an unknown format is 400 naming the four). A JSON or JSONL row is
  normalised the way a CSV row is: `null` and the missing markers (`-`,
  `NA`, `N/A`, …) are dropped rather than stored as text, and a number
  quoted as a string is a number, so a file exported by another tool no
  longer turns a numeric column into a categorical one.

## 0.14.1

- **The accelerator binds the calling thread.** A CUDA context is current
  only on the thread that opened it, and since 0.12.0 `anomaly serve`
  scores and trains from a worker pool: the first accelerated call from a
  worker failed, the process logged "gpu scoring failed, falling back to
  the pure path" and "autoencoder GPU setup failed, training on the CPU"
  once, and every scan and autoencoder fit after that ran on the CPU —
  35 s per fit against 1.7 s on the device. The one gate every
  accelerated path goes through now binds the calling thread to the live
  device before use; gpu_test checks the accelerated scores from a thread
  the device was not opened on, bit for bit.

- **A scan encodes its rows once and the forests score them in bulk.**
  Scoring one stored row parsed and encoded its whole timevector window
  again — 99 JSON lines per row — so a scan or calibration over 10 000
  rows took 23 s with or without the device. A scan now builds an encoded
  history once (each ring row in range parsed, projected and scaled a
  single time, the autoencoder projection kept alongside) and each
  forest's decisions come from the bulk scorer over the whole range —
  point-wide forests in one call, timevector forests in window batches —
  so the per-row verdict only reads. Output is byte-identical to 0.14.0;
  the same 10 000-row calibration takes 0.7 s accelerated and 2.6 s on
  the CPU.

## 0.14.0

- **Labels: a reader's word on a stored point.** `POST
  /models/dynamic/<model>/labels` with `{index, label, note}` marks a
  point `false_positive` or `confirmed` (`none` withdraws the label);
  `GET` lists them. Labels live in `labels.jsonl` beside the model and
  are keyed by the point's lifetime sequence, so a ring eviction never
  moves a label onto another row — an evicted label lists as such.
  Calibration and fine-tune skip rows labelled `false_positive` and
  report how many they left out (`window.excluded`), so a reader's
  correction loosens the margin instead of paying for it forever. Labels
  never bump the score epoch: the scan cache stays valid. Scan rows
  carry `label`. MCP: `label_anomaly` (member, a write) and `labels`
  (member, read-only); `anomaly_summary` counts `labelled` points.
  Twenty-eight tools now.

- **Consecutive anomalous rows are one event.** A calibrated 1 % is a
  marginal rate; it does not say whether the rows came singly or as
  three bursts, and a burst is one event to whoever reads the list. The
  scan groups consecutive agreed rows into runs (`scan_runs`, honouring
  the votes rule): the anomalies route always reports `runs` and each
  row's `run`, and `group=runs` lists them as `events` with their span,
  worst row and the union of their versions. The MCP tools speak of
  events — rows carry `event`, both scan tools count
  `events_in_window`, `anomaly_summary` lists the newest ten (with a
  note when there are more) and counts event starts per timeline
  bucket — and the server instructions tell the agent to count events,
  not rows, when saying how often something went wrong.

- **A range guard version.** The forests and the autoencoder judge a
  point against the shape of the training data; a single feature ten
  standard deviations out can still land in a populated region of the
  tree space and pass. `range_guard` is a forestless sixth version: its
  score is minus the largest |z| over the scaled features, its margin is
  a sigma count (default 4.0, units `standard_deviations`), and the
  verdict names the feature that tripped it. It is ensured at every
  retrain, can be muted and re-margined like any version, and
  calibration and fine-tune see it through the same verdict as the
  others.

- **`votes=N`.** The scan route flags a row only when at least N enabled
  versions flagged it, reported per row and in the anomalies count; the
  MCP `anomalies` and `anomaly_summary` tools expose it as `min_votes`.

- **The aggregate score is the most severe version's.** Aggregation took
  the minimum decision value over versions, but the versions do not share
  a scale — a forest scores around 1e-1, the autoencoder around 1e-4 — so
  the forest's number always won and the joint model's alarm never reached
  the aggregate. Severity (−score / margin, 1.0 exactly on the alert line)
  is now computed once in the scorer; the aggregate carries the most
  severe version's score and that severity, the scan rows carry both, and
  the score cache stores both (magic `ANOMSCR2`, so a cache written under
  the old rule is a miss rather than a wrong number). The MCP summary's
  worst row is the highest severity; the instructions say to rank by
  severity, never by raw score.

- **Every margin says its units.** The same number was called "margin"
  in three meanings. `threshold_info` now carries the absolute band the
  score was compared to (`margin`), the stored setting
  (`decision_margin`) and `units` — `absolute` for a forest,
  `relative_to_threshold` for the autoencoder, whose setting is a
  fraction of its reconstruction threshold, `standard_deviations` for
  the range guard. Calibration and fine-tune tag each version with
  `units`; the metadata's autoencoder block adds `effective_margin`.

- **Calibration answers a tied cut with the nearer edge, and says which
  rate it reached.** When the k-th decision value is one of a run of
  ties — a stuck sensor, a forest giving one path length to whole days
  of identical points — the old cut flagged the whole run: 1 % over 1000
  rows answered with 230. Now the run's two edges are the achievable
  counts, the nearer to k wins (on a tie the run is taken, so the request
  is at least met), and the readable-digits rounding leans to the chosen
  side. Every `margin_for_rate` entry carries `requested_rate`,
  `achieved_rate` and `exact`; fine-tune marks each version `exact` or
  not and adds a `note` naming the versions whose scores tied at the cut.

- **MCP verdicts, training and fine-tune are readers' reports.**
  `score_point`, `ingest_point`, `retrain`, `train_autoencoder` and
  `finetune` no longer pass the route's body through: a verdict is the
  aggregate and each version's score, severity and `threshold_info`
  (margins verbatim), without the echo of the submitted values; a
  fine-tune report is the window as stamps and each version's old/new
  margin, flagged counts and rates. A `points`/`point` row is `{index,
  time, values: {…}}`, so a column called `time` or `index` can no
  longer overwrite the stamp. The span vocabulary gains `all` (every
  stored point, `last=all` on the API) on every windowed tool; `finetune`
  keeps `own` beside it. The `calibration` tool shows margins verbatim
  and states the verdict rule correctly (flagged when score ≤ −margin).

- **Calendar features read the clock the stamp was written in, as
  sin/cos pairs.** Hour, weekday and month were taken from the UTC
  fields after the offset was folded away, so a model fed local-offset
  stamps learned a day shifted by the offset with a step at every DST
  change. The encoder now reads the stamp's own offset, and the features
  are (sin, cos) pairs so 23:00 sits next to 00:00 and Sunday next to
  Monday; day-of-month is gone. Metadata carries `feature_encoding`: a
  model stored under encoding 1 keeps encoding its points the old way
  until its next retrain and reports `retrain_required` until then.
  Metadata also records `last_trained_time`, the wall clock of the last
  train — `last_trained_at` was always a point count.

- **A fork inherits its source's configuration.** `fork_model` copied
  the source's points and clock and nothing else. It now takes the
  source's version configuration, retrain schedule and autoencoder
  layout; the whole-slice training that follows opens the windows for
  that one training only, so a fork that goes on receiving points
  retrains like its source. `describe_model` shows `last_trained`,
  `points_since_training` and `retrain_required`.

- **iforest 0.1.2.** A node that drew a feature every row of its
  subsample agrees on used to become a leaf holding all rows, so with a
  few constant columns (one-hot categories nobody sends, a sensor stuck
  at one value) the forest could no longer tell an outlier from the
  crowd. The node now redraws among all columns until one varies; only
  identical rows end a subtree. Existing forests keep their blobs; the
  next retrain uses the new rule.

## 0.13.0

- **An MCP endpoint for agents.** `POST /mcp` (Streamable HTTP, JSON-RPC)
  is the whole API for a language model, authenticated exactly like the
  REST routes — a bearer token from the organisation's OIDC provider or
  an API key — and acting with that user's rights: a viewer's client
  sees the read tools, an administrator's the whole surface, and a tool
  the caller may not use is not listed and is "unknown" when called, so
  an agent is never shown a door it cannot open. A client with no token
  gets the RFC 9728 challenge (`WWW-Authenticate: Bearer
  resource_metadata=…`) and `GET /.well-known/oauth-protected-resource[/mcp]`
  names the authorization server, so Claude Code, the MCP inspector and
  any spec-following agent discover the login on their own.

  Twenty-six tools, described for an agent, sized for a context window:
  `whoami`, `list_models`, `describe_model`, `anomalies` (the newest
  flagged rows of a model over `last`/`from`/`to`, each with the
  features that caused it), `anomaly_summary` (counts, an hourly or
  daily timeline, the features blamed most, the worst point),
  `points`/`point` (rows in full, `fields` to project), `calibration`,
  `score_point`, `analyze_data` (a file scored without creating a
  model), `list_tasks`/`task`, `list_files`; `fork_model`, `retrain`,
  `train_autoencoder`, `finetune`, `edit_model`, `reset_model`,
  `delete_model`; `ingest_point`, `import_data`; `claim_model`,
  `org_users`, `set_role`, `org_keys`. Times are ISO-8601 UTC, numbers
  are rounded to what a reader can use, and every error says what to do
  instead. Resetting and deleting a model take `confirm: true`. There is no
  tool that creates or revokes an API key: a secret must not land in a
  model's context.

- **Scratch models: `llm_…`.** Every member — a viewer too — may create,
  train, tune, edit and delete a model whose name starts with `llm_`, so
  an agent can test a hypothesis on a slice of history without touching
  a production model or needing an administrator. `POST
  /models/dynamic/<model>/fork` builds one from another model's stored
  points (`from`/`to`/`last`, `fields` for fewer columns) and trains
  every version over the whole slice at once. The rule lives in the
  authorization gate (`az_is_scratch_model`, `az_may_write`), so the
  REST routes and the MCP tools agree by construction.

- **Windows and projections on the data routes.** `GET
  /models/dynamic/<model>/data` takes `from`, `to`, `last` (anchored to
  the newest stored point, never to the server's clock) and `fields`
  (`*` = every field); `/anomalies` takes `rows=N` and `fields` to carry
  the rows that survive its filters. `POST /api/analyze` is what the
  `analyze_data` tool calls.

- **`service.public_url`** — the origin agents reach the service at, for
  a deployment behind a reverse proxy that rewrites `Host`; the 401
  challenge and the protected-resource document name it. Unset, the
  origin is derived per request from `Host` and
  `X-Forwarded-Proto/Host`.

- **Fixed: a viewer's model listing was empty.** The listing filtered by
  ownership while `az_may_see` grants every member of the organisation
  read access to its models, so a viewer was told "no models" about
  models it could read by name. The listing is now the organisation's
  set for every role.

- **Fixed: leaks.** Every request handler that opened the organisation
  database through a `?? ( sqlite_open … )` arm leaked the connection
  (a compiler bug — a `% Drop` value in an arm whose tail assigns was
  never dropped; fixed in the compiler, see the root CHANGELOG), the
  task runner leaked one thread closure per analysis
  (`thread_spawn_owned`), the organisation-files module held its root
  and signing secret in a way LeakSanitizer could not see, the MCP
  summary rounded through a temporary Json it never freed, and the
  autoencoder training route never freed its response object.
  `NURL_SAN=1 ./tests/anomaly_test.sh` is clean end to end.

- **Tests.** `tests/mcp_test.nu` drives every tool through the server
  as a viewer, an administrator and an ingest key — the visible set per
  role, the scratch namespace, the challenge and the metadata document
  — and `tests/authflow_test.sh` has a viewer and an administrator
  driving `/mcp` with real tokens from `oauth`'s signing test provider,
  which can now sign in a second user for the second role.

## 0.12.0

- **Analyse a file in one call.** `POST /api/analyze` takes a CSV / JSON /
  JSONL file as the body (the import route's `format=`, `time=`, `tz=`,
  `calendar=`, `clock=` apply), trains a throwaway model on it — every
  forest version over the whole file, the autoencoder as 64-16-64, every
  margin fine-tuned to a 1 % alert rate — and answers with the anomalies:
  each point's index, stamp, score, the versions that flagged it (and how
  many, `votes`), its top contributors with value and expectation, and the
  full record. Up to 10 000 points come inline; the result file always
  lands in the organisation's folder, and the answer carries a signed
  `download_url` anyone holding it can fetch, for seven days. `?votes=N`
  keeps only the points at least N versions agreed on — each version is
  calibrated to 1 % on its own, so their union runs above it.
- **Long analyses become tasks.** The call waits `wait=` seconds (default
  10, at most 60); when the job has not finished by then it answers 202
  with a `task_id` and `task_url`, and `GET /api/org/tasks[/<id>]` lets
  the organisation's members list their tasks and read the result — the
  same answer the call would have given — whenever it is done. Admins
  `DELETE` a task. A failed job (unreadable file, too few rows) says why,
  as a 400 when the call was still waiting and as the task's `message`
  later. `wait=0` returns at once.
- **An organisation folder.** `GET /api/org/files` lists it, `GET
  /api/org/files/<name>` downloads a file (members: viewer or admin), `POST
  /api/org/files/<name>/link?ttl=` mints a pre-authenticated link (default
  seven days, at most thirty), `DELETE` removes a file (admin). Links are
  HMAC-signed with a per-store secret and bound to the organisation, the
  file and the expiry; a tampered or expired one is a 403.
- **Walk the points from the popup.** The point popup on the anomalies page
  has `<<  <  >  >>` — ten back, previous, next, ten forward — and the
  arrow keys do the same (Shift for ten).
- The service now runs four worker threads behind one service lock, so a
  waiting analysis no longer holds up live `/detect` traffic; every other
  route still runs one at a time, as before. The request body cap is
  64 MiB. Analyses run in a child process (`anomaly analyze-job <dir>`,
  not for hand use) so a crash in one cannot take the service down, and the
  service's GPU and models stay untouched.

## 0.11.1

- **Contributors say what the value was.** An autoencoder contribution in
  the anomalies route carries `value` and `expected` — the value the point
  had and the one the net reconstructed from the other features. The
  anomalies page shows them next to the share (`12.6 ≈ 13.20 · 60%`); for a
  point only the forests flagged, which have no attribution of their own,
  it lists the point's most extreme values in standard deviations over the
  scan.
- **Zoom by dragging.** Drag across any chart on the anomalies page to zoom
  into that stretch of points — the counters and the flagged list follow;
  double-click or *reset zoom* shows the whole range again.
- **Click a point for all of it.** A click on a chart point or a row of the
  flagged table opens a popup with the stored record (every column, strings
  and stamp included) and every feature as the model saw it — one-hot and
  time features among them — with, for an autoencoder verdict, the
  reconstruction and error share of each. `GET …/data?at=<index>` fetches
  one stored row by the index a scan point carries.
- Fixed: the service served one connection at a time *and* kept it alive,
  so a browser's second parallel request waited the whole 5 s idle
  timeout — every page load and every pair of fetches stalled. The service
  now closes after each response; parallel requests are served in arrival
  order.
- Fixed: string query parameters (`fields=`, `versions=`, `only=` …) were
  taken verbatim, so a feature name with a space or a non-ASCII character
  — every FMI column — could not be asked for from a browser, and the
  feature trace on the anomalies page stayed empty for such models.

## 0.11.0

- **The importer finds the time.** `POST /models/dynamic/<m>/import` reads
  the columns before a row lands: a column whose values parse as a stamp
  under any name (ISO 8601 / RFC 3339, Postgres and MySQL `TIMESTAMP` and
  `TIMESTAMPTZ`, compact `YYYYMMDDTHHMMSS`, Unix s/ms/µs/ns, a bare date),
  or year / month / day plus clock / hour / minute / second parts under
  English or Finnish names — an FMI export (`Vuosi, Kuukausi, Päivä, Aika`)
  imports as is. `?inspect=1` returns the proposal with a confidence and a
  sample, without creating the model; `?time=<plan>` confirms or overrides
  it, `?tz=` says which zone naive stamps are in, `?calendar=1` keeps an
  ISO `time` column for calendar features. Consumed columns are dropped so
  a year never becomes a feature; `-`, `NA`, `null` and their kin are
  missing values. The trainer page inspects on file pick and shows the
  guess to confirm, change, or import without a time.

- **A model without timestamps counts points.** Unstamped rows make a
  count-clock model (`"clock": "count"`): the n-th point is #n, every
  window is a number of points (`window_minutes: 1440` = the last 1,440
  points, `last=100` = the newest hundred, also on the CLI), and the
  dashboards label points by ordinal. No time is ever invented. The clock
  can change only while the model is empty; later rows conform to it and
  the import notes when it ignored or supplied stamps.

- **Fine-tune on each version's own period.** `last: "own"` (`--last own`)
  tunes every version over the window it trains on — 3 h for `short_term`,
  90 d for `seasonal`, its point window for `timevector` — and the report
  says per version how many rows it saw. The dashboard's window picker is
  now the versions' periods (`3 h · short_term`, `24 h · daily`, …, `own`).

- **The model panel is a panel.** The per-model drawer opens as a centred
  1,100-px view instead of a side sheet; it shows the model's clock, and
  the fine-tune table has a per-version window column.

## 0.10.0

- **Margins you can read.** `GET /models/dynamic/<m>/calibration` (and
  `anomaly calibrate`) says, per version, what the current margin flags over
  a window of stored data (default the last 24 h, `last=all` the ring) and
  which margin would flag 0.1 / 0.5 / 1 / 2 / 5 / 10 % — plus a 110-point
  rate→margin curve so a dashboard can estimate the alert rate of a typed
  margin without a round trip. Read-only; about a millisecond per row.

- **Fine-tune sets a rate, not 95 % of the worst score.** The old rule
  followed one outlier: whatever the ring's most anomalous point was, the
  margin moved so it was just inside the band, and it wrote eight-decimal
  values with no more meaning than the first two digits. `model_finetune`
  now picks, per version, the margin that flags 1 % of the last 24 h
  (anchored on the newest stored point), rounded to the fewest significant
  digits that keep the count within a tenth of the target. `POST
  /api/dynamic/<m>/finetune` takes `rate`, the window (`last: 86400 |
  "all"`, `from`, `to`), `dry_run` and a `versions` filter, and reports the
  flagged count and rate before and after for every version. The CLI grew
  `finetune [--rate R] [--last S|all] [--dry-run]`.

- **A ghost `autoencoder` forest.** The retrain loop treated the
  `autoencoder` version config as a forest: it trained and stored a
  zero-tree `version_autoencoder.forest`, and the loader scored it as a
  second "autoencoder" verdict that read the AE's *relative* margin as an
  absolute one. The loop skips it, deletes the stale blob, and the loader
  ignores one.

- **The autoencoder can retrain with the forests.** `schedule.autoencoder:
  true` (dashboard checkbox, `PUT /api/dynamic/<m>/schedule`) retrains the
  net on every forest retrain with the hidden layers and pre-filter
  contamination it was first trained with — both are now persisted
  (`prefilter_contamination`, `trained_at`, `retrain_with_forests` in the
  AE JSON) instead of being lost after the first training call. Off by
  default: a drifting AE at margin 0 is the one detector that tells you the
  feed moved, and retraining it silently would hide that.

- **`severity` in every verdict.** `−score / margin`, per version and as
  the maximum in the aggregate: 1.0 is the alert line, 2.0 twice as far
  past it, negative comfortably normal. The one unit-free number an
  operator — or an agent — can compare across versions and models.

- **Dashboard.** Every setting has a tooltip that says what it means, which
  way to move it for fewer or more alerts, and when it takes effect. The
  drawer shows the calibration of the chosen window (1 h … all) next to
  each margin, estimates the alert rate live as you type one, and has a
  fine-tune section with a target rate, a preview table and an apply
  button. Contamination is editable (`auto` or a share), margins accept any
  precision, and the AE row spells out its rule (`flags error ≥ thr ×
  (1 + m)`). The trainer shows severity.

- `anomaly serve` prints the model store it opened: a mistyped `--store`
  or `$ANOMALY_HOME` otherwise served (and wrote) the default store without
  a word. Note the variable is `ANOMALY_HOME`; `ANOMALY_STORE` is nothing.

## 0.9.1

- **The public organization could take the home marker, and then nobody
  could adopt anything.** A fix for a trap on the exact deployment path the
  README recommends.

  `public` is the organization that credential-less points land in while
  `auth.open_ingest` is open — the migration window. On a fresh deployment
  that window is open *before anybody has signed in*, so the first producer
  to send a point created `orgs/public.db`, and the home marker — "the first
  organization this store ever created" — was written to `public`.

  The marker is written once and never revised. So the operator who signed
  in afterwards was not the home organization, and adoption is reserved to
  the home organization: they could never claim a single model that predated
  them. One anonymous point, and the store was unadministrable.

  `public` is now never home. It is not an operator; it is the bucket
  ownerless data waits in, and the first *real* organization takes the
  marker however many points arrived first.

- **The home organization can adopt a model held by `public`.** Adoption
  used to require a model no organization had claimed at all, which left
  everything the open window collected stranded: `public` held it, and
  `public` is not an organization anyone can sign in to. A model gets there
  because a point arrived without a credential naming an owner — the same
  condition adoption exists for — so it is released from `public` and taken
  into the adopting organization.

- Simple mode still records no ownership, and that is deliberate rather than
  an oversight. Claiming into `public` there would strand the models on the
  simple → oidc transition: `public` would hold them, the operator's
  organization would not, and only the home organization can adopt. Leaving
  them unclaimed is what lets the first organization to sign in become home
  and take them.

## 0.9.0

- **A model can have a nickname.** `alias` is ordinary editable metadata:
  `PUT /models/dynamic/<m>/metadata {"alias": "boiler room"}`, or the field
  beside the model's name in the dashboard drawer. The pickers lead with it
  and sort by it, keeping the real name beside it — a model's own name is
  whatever created it, which here is a 32-character hash, and every route and
  every log stays keyed on that. The alias never reaches a file path or the
  feature order, so unlike the name it is free to be edited, hold spaces, and
  be cleared back to empty.

- **Sign-in, organizations, roles, ownership and API keys** (`src/authz.nu`).
  The service was single-user by construction: every route reached every model
  in one flat store. It now has an identity, a tenant and an owner — without
  moving a single stored model.

  **Off by default.** With `ANOMALY_AUTH` unset the resolver hands every
  request an authenticated admin and the service behaves exactly as it did
  before this file existed. A deployment upgrades the binary first and turns
  authentication on when its identity provider is configured, not at the same
  instant. `ANOMALY_AUTH=1` without both an issuer and a client id stays off
  and says so: half-configured, it would refuse every request rather than
  protect anything.

  - **An organization is an OIDC tenant** — the `tid` claim, or the issuer for
    a provider that publishes none. One SQLite database per organization at
    `<store>/orgs/<org>.db`, so the org is *implicit in the file*: no query in
    `authz.nu` carries an org column and none can forget one. An org id
    becomes a filename, so anything that is not a plain GUID is replaced by a
    digest of itself — no input can produce a separator, a `..`, or an empty
    name.
  - **Two roles.** `admin` manages the organization's models, users and keys;
    `viewer` sees only what it owns. The first subject to authenticate from an
    organization becomes its admin — nobody else could have granted it — and
    the last admin cannot be demoted, because an organization with no admin
    can never appoint one.
  - **A model has an owner:** whoever created it. A model with no row is
    *unowned* — what everything predating this release looks like — and stays
    visible to admins so somebody can claim it (`POST
    /models/dynamic/<m>/claim`) rather than being absorbed by whoever signed
    in first. A model created through the open ingest window stays unowned,
    because nobody was there to own it.
  - **API keys** for producers that cannot do an interactive sign-in. A key
    carries the identity and role of its creator, so "you see only your own
    models" holds for a key exactly as it holds for that user's browser.
    Stored as a SHA-256 of the secret: the plaintext exists once, in the
    response that creates it.
  - **A migration window.** `ANOMALY_OPEN_INGEST` (on by default) keeps
    `/detect` and `/detect_only` reachable without credentials while deployed
    producers are moved onto keys, so turning authentication on does not drop
    a single data point. It is a window, not a design.

  Verification is `packages/oauth`: its own JWKS fetch, signature and claim
  checks. `guard.nu`'s `with_oidc_bearer` returns a handler shape the router
  here does not take, and every route needs its own ownership decision anyway,
  so the routes use `oidc_request_identity` behind one `Gate` — the gate
  answers *may this request proceed*, so no handler assembles a policy
  decision out of parts and a route added later cannot forget half of one.

  Two audiences are tried: the configured API audience and then the client id.
  A dashboard that sends either token from the same sign-in is a dashboard
  that works; the alternative is a 401 whose only clue is which of two GUIDs
  the token happened to name.

- **`/admin.html` and browser sign-in.** `static/auth.js` runs the
  authorization-code flow with PKCE in the browser and wraps `fetch` once, so
  every existing page calls the API exactly as before — a page's only new
  obligation is `await Auth.ready()` before its first request. The new page
  manages users and their roles, API keys, and model ownership.

- **Azure AD (Entra ID) app registration**, created with `az` for this
  deployment. Reproducing it elsewhere:

  ```
  az ad app create --display-name anomaly --sign-in-audience AzureADMyOrg
  # then PATCH the pieces `az ad app create` has no flags for:
  #   spa.redirectUris        <origin>/oauth/callback   (SPA + PKCE, no secret)
  #   identifierUris          api://<appId>
  #   api.oauth2PermissionScopes  access_as_user
  #   api.preAuthorizedApplications  the app itself, so its own scope needs
  #                                  no consent prompt
  #   api.requestedAccessTokenVersion 2
  az ad sp create --id <appId>
  ```

  `requestedAccessTokenVersion: 2` is the one that bites: a v1 access token is
  signed by `sts.windows.net`, not by the issuer OIDC discovery advertises, so
  it fails the issuer check for no visible reason.

  README's *Signing in* section carries the whole sequence, with the values
  a deployment fills in for itself.

- **An admin of one organization could see every organization's models.**
  A tenancy bug with the tenancy layer working correctly: a second tenant
  signing in got its own database with nothing in it, exactly as designed —
  and then the listing showed it the whole store anyway.

  The model store is one FLAT directory shared by every organization; only
  the per-organization claim tables say who a model belongs to. The listing
  and `az_may_see` treated `admin` as "no filter", which in a single-tenant
  deployment is the same thing and in a multi-tenant one is every other
  tenant's data. An admin's world is now the set its organization has
  CLAIMED, never the directory listing.

  A model no organization has claimed is now visible to nobody through the
  ordinary path, and adopting one is reserved to the **home organization** —
  the first this store ever created, recorded in `<store>/orgs/.home`.
  Nothing in an unowned model says whose it is, so any admin being able to
  adopt one would let a stranger who signed in from their own tenant, and so
  became an admin of it, take the operator's data.

  `test_cross_org` is the test that would have caught it: one organization's
  admin against another's models, including a name it could guess.

- **Multi-tenant sign-in** (`auth.multi_tenant`, `auth.allowed_tenants`).
  A single-tenant application has one issuer and a token either carries it or
  is refused. A multi-tenant one does not: every organization signs with its
  own, and the provider's discovery document publishes a *template* —
  Entra's multi-tenant authority literally returns
  `"issuer": "https://login.microsoftonline.com/{tenantid}/v2.0"`.

  So there is nothing to pin, and `oidc_discover` refuses it: it cross-checks
  the document's issuer against the one asked for, correctly, and a template
  never matches. The multi-tenant path therefore reads the discovery document
  itself and takes two fields from it — the issuer template and the JWKS URI
  — so nothing about any particular provider is hardcoded. Each token is then
  verified against that template with its own `tid` substituted, which is what
  the provider documents. Both claims sit inside the same signature, so a
  token cannot be moved between tenants.

  The trade is that anyone with a work account anywhere can sign in and have
  an organization created for them. `allowed_tenants` restricts it; empty
  admits any, which is what multi-tenant asks for and is checked twice — once
  to choose which issuer to demand, and again on the verified `tid`, because
  only the second reading has a signature behind it.

- **Two gate mistakes the new tests caught.** The read/write split was applied
  to the route handlers by a positional pass over the file, and the order was
  not the one assumed: `force_train` was classified as a READ — a retrain
  within a viewer's reach — and `anomalies` as a WRITE, closing the one page a
  viewer most needs. The classification is now keyed on the handler's NAME,
  which is a mistake a name-keyed table cannot make.

  And `allow_create` short-circuited the role check: a missing model returned
  "allowed" before any role was consulted, so an ingest key could invent
  models. The flag says a missing model may be brought into being *here*, not
  that anyone may bring it.

- **Import a file of history** (`src/importer.nu`, `POST
  /models/dynamic/<m>/import`, and a file picker on the Trainer page). CSV
  with a guessed delimiter and quoted cells, a JSON array or one wrapped
  under `data`/`points`/`rows`, or JSONL — which is what this service's own
  `/data` route emits, so a model can be moved by exporting and importing it.
  `format=auto` sniffs.

  It is a separate path from ingest rather than a loop over it, and each
  difference is the reason it exists. **Points keep the timestamp the file
  gives them**, because history that all lands at "now" is not history: every
  time window would see one instant and `seasonal` would be as blind as
  `short_term`. Keeping those timestamps means the batch cannot simply be
  appended — the ring is read as a time sequence by every window filter — so
  the two sorted sides are merged, and a file of last year's data lands
  before this morning's points. **The log is written once and the model
  trains once**, at the end; replaying ten thousand points through the
  streaming path would retrain two hundred times.

  A row that cannot be read is counted and named by line rather than failing
  the file, and a file bigger than the ring is a file whose tail the model
  keeps. Importing creates a model, which is a structural act, so it is an
  admin's — and what it creates belongs to the organization exactly like one
  grown from a stream. There is no third kind of model.

  `tests/import_test.nu` (49 checks) covers the parsers and the ordering;
  the auth-flow suite drives a CSV and a JSONL file over a socket and checks
  that an ingest key can import one and still cannot retrain or delete it.

- **A model belongs to the organization, not to a person.** A colleague
  leaving must not take a production model with them, so everyone in an
  organization sees the same models and the *role* decides what may be done to
  one. `models` has no owner column any more — only the database it sits in —
  and `owner_sub` survives as an audit trail of who first sent a point, blanked
  when they leave. Membership is row EXISTENCE, not a non-empty creator: the
  two are different questions, and conflating them meant forgetting a person
  also forgot which organization their models belonged to.

- **A viewer views.** Reading the organization's models, their collected data
  and the charts is what the role is for; creating a model, training,
  finetuning, resetting, deleting and editing metadata are an admin's.

- **Sending points is the organization's act, not a person's.** It is done by
  the organization's key, so it is not on the role axis at all: keys carry an
  `ingest` capability of their own. An ingest key can feed the models its
  organization already has and can do nothing else — not retrain them, not
  delete what it feeds, not create a new model, not even learn that another
  key exists. A producer credential that could delete a production model is a
  hazard, and one that has to be an admin to send a number is a blunt
  instrument. Keys issued before the distinction existed are migrated to
  `ingest`: every one of them was made to feed a model.

- **Keys belong to the organization, and only its admins see them.** There is
  no per-person view of a key because there is no per-person ownership: the
  listing, creation and revocation routes are admin-only, `az_keys_json` has
  no owner filter, and revoking takes no owner check — whoever pressed the
  button that made a key has no more claim on it than any other admin. The controls
  are not disabled in the dashboard, they are absent, with one line saying why.

- **Nothing is created or collected without a credential.** `POST /detect`
  from an unauthenticated caller is now refused: without a credential naming
  an organization there is nothing a point could belong to, and a model made
  from one would be owned by nobody — exactly the shape the ownership rules
  refuse. `auth.open_ingest` stays as the migration window, defaulting to
  **off**, and even open it routes those points into the `public`
  organization rather than conjuring an ownerless model.

- **`auth.mode`: `simple` or `oidc`.** Simple mode is the service as it was
  before sign-in existed — anyone who opens the page sees every model — kept
  as a mode rather than as a fallback, so a deployment that wants it says so.
  What it collects lands in one `public` organization, a real organization
  with a real database, so the two modes share one shape and turning sign-in
  on later does not have to move anything. (`auth.enabled` is still read.)

- **A tenant registry, and an owner tenant.** An organization that signs in
  and has not been approved is recorded as **pending** and refused;
  provisioning one for whoever knocks is how a multi-tenant service fills a
  disk with strangers. Approving, blocking and un-approving happen in the
  dashboard, because the answer changes at runtime and a config key cannot be
  edited by the person doing the approving — `allowed_tenants` in the config
  only ever ADDS, so a decision made in the dashboard survives a restart.

  `auth.owner_tenant` names the organization whose admins administer the
  service itself: the registry, and any organization's members. It is set in
  the configuration file and nowhere else — a tenant that could grant itself
  that from the dashboard would not be an anchor — and it is always allowed to
  sign in, because one that could be locked out would leave nobody able to
  unlock anything. It exists for the repair an organization cannot do for
  itself: when its last admin has left, promoting somebody is an admin's act
  and there is no admin left.

- **The right to be forgotten.** `DELETE /api/me`. The person's row goes and
  with it the personal identifier on anything they made; the organization
  keeps what is the organization's — its models, and the keys that feed them,
  which is why a key now records the role it was issued with rather than
  reading it from a creator who may no longer exist. If they were the last
  member, the organization goes too: its models are deleted from the store,
  then its database. In that order — a crash between the two leaves models
  nobody claims, which an admin can adopt, while the reverse leaves a database
  pointing at models that are gone.

- **Two things that made a working sign-in look like a broken one**, found
  by minting a real token and following it:

  The multi-tenant issuer was derived and then not used. `__az_token_principal`
  still measured every token against the *configured* value, which for a
  multi-tenant deployment is an authority (`.../organizations/v2.0`) that no
  token ever carries — so every token was refused. The derivation existed and
  its helpers were tested; the wiring between them was not, and
  `test_tenancy_wiring` is now the test that would have caught it.

  And `auth.js` booted on the callback page. That page has no token yet —
  that is the entire reason it exists — so `boot()` raised the sign-in card
  over an exchange already in flight, and clicking it started a second
  sign-in that raced the first. The symptom is a sign-in screen that keeps
  coming back while the sign-in itself succeeds every time. The page now sets
  `__AUTH_CALLBACK__` before loading auth.js, and auth.js leaves it alone.

  Both were invisible because a refused token produced a bare 401. It now
  carries the reason, in the body and in an RFC 6750 `WWW-Authenticate`
  challenge (sanitized — part of it is copied from a token, and a CR LF in
  there is response splitting, not a diagnostic), and the sign-in card shows
  it instead of reappearing with nothing to say. The tenant allowlist is
  also checked before the provider is contacted: whether a tenant is admitted
  needs no network round trip.

- **A configuration file.** Everything the service can be told now layers
  `flag > environment > file > default`. The file is TOML (the project's own
  format), found at `--config FILE` / `$ANOMALY_CONFIG`, else
  `<store>/anomaly.toml`, else `/etc/anomaly/anomaly.toml`; the environment
  overlays only where a variable is actually set, so an unset one lets the
  file show through rather than blanking it. `anomaly.toml.example` ships
  beside the README.

  The store directory is deliberately not settable in the file: the file is
  looked for inside the store, so a `store` key would be a file relocating the
  directory it was just found in. A file that does not exist is fine — most
  deployments have none — but one that exists and does not parse stops the
  service with exit 2, because coming up unconfigured because a config file
  was quietly ignored is the failure nobody can see.

- **`tests/authflow_test.sh`** drives the whole path over a socket against
  `packages/oauth`'s signing test provider: no credentials, a real ES256
  token, first-user-becomes-admin, ownership following its creator, keys
  issued/used/revoked, and every deliberately broken token the provider can
  mint — expired, tampered, wrong audience, unpublished kid, `alg: none`,
  HS256 signed with the public key, a CRLF kid — refused. 28 assertions;
  `tests/authz_test.nu` covers the tenancy rules with 69 more.

## 0.8.0

- **The autoencoder's decision margin is relative to its own threshold.**
  This is a correctness fix, and it is the reason a trained autoencoder
  looked like it was doing nothing.

  Every forest version's `decision_margin` is an absolute offset on a
  `decision_function` whose scale sklearn fixes: normal near 0, anomalies
  below, so `0.06` travels between models. The autoencoder's score is
  `reconstruction_threshold − mse`, and MSE has no fixed scale — it is the
  mean squared error of MinMax-scaled features and lands wherever the data
  puts it (~1e-3 on one model here, ~2e-4 on another).

  The Python reference applies its absolute rule to the autoencoder anyway.
  `model_training.py` sets `is_anomaly = mse > reconstruction_threshold`
  inside the autoencoder branch, then — thirty lines later, at the same
  indentation as the branch itself, so unconditionally — overwrites it with
  `is_anomaly = bool(score <= -decision_margin)` using the autoencoder
  default `0.05`. Against a threshold of ~5e-4 that demands a
  reconstruction error a *hundred times* the p95 of the training errors.
  The one version that models the joint distribution was, in practice,
  off. The reference ships it `"enabled": False`, which is why nobody hit
  it. We had ported the arithmetic faithfully, bug included.

  `decision_margin` for the `autoencoder` version is now a **fraction** of
  that model's reconstruction threshold:
  `anomaly ⇔ mse >= threshold · (1 + decision_margin)`. The stored default
  `0.05` reads "5 % above the p95 training error" — the documented intent —
  and needs no migration: the value that was mute becomes the value that
  works. Measured on a 32-feature home-sensor model, on points whose every
  reading is real but whose clock was rotated 12 h so only the *relations*
  are wrong: the autoencoder went from 1/150 to 150/150. The forests, which
  cannot see relations at all, stayed at 15/150 either way.

  `VerVerdict` now carries both `margin` (the effective band, so
  `score <= -margin ⇒ anomaly` holds for every version without exception)
  and `cfg_margin` (the stored number).

- **`model_finetune` reaches the autoencoder.** It iterated `mo.forests`,
  so the one version whose margin is hardest to guess by hand — because
  the error scale is data-dependent — was the one version it skipped. It
  now calibrates the autoencoder on the same rule as the forests
  (`0.95 · |worst score over the ring|`), expressed in relative units.

- **Anomaly attribution: which relationship broke.** `ae_feature_errors`
  exposes the per-feature squared reconstruction error that `ae_mse`
  already computed and threw away, and `model_ae_contrib` ranks it. A
  feature's share is the amount by which it failed to be predictable from
  all the others, so the top entries name the *relationship* that broke
  rather than the largest number in the record. (The reference's
  `feature_importance` is a z-score from the column mean, which can only
  ever point at the value that was already extreme.)

- **`GET /models/dynamic/<model>/anomalies`: scan the stored ring, cached.**
  The dashboard used to re-score stored history one `POST /detect_only` at
  a time, and every one of those loads the whole model — metadata, ring and
  all five forest blobs — to score a single point. On a 7 271-point model
  that is 45 ms each, 329 s for the ring, which is why the page capped
  itself at 500 points.

  The new route does one model load and one pass, filtered by `from`/`to`/
  `last`, `limit`, `only=anomalies`, `versions=`, with `fields=` attaching
  feature values and `contrib=N` the attribution above. Verdicts are cached
  on disk in `scores.bin`. **14 s cold, 0.1 s warm** for the same ring.

  Invalidation is by epoch, not by rule: `Meta.score_epoch` is bumped by
  anything that can change a verdict — retrain, new autoencoder, margin
  edit, version toggle, metadata patch, reset — and an entry stamped with
  an older epoch is stale by construction. Cache rows are keyed on the
  lifetime point counter rather than the ring index, so ring eviction
  shifts nothing; the suite asserts that a point keeps its verdict across
  an eviction.

  A replayed verdict must not see the future, so `__an_score_enc_upto`
  scores a stored point as though it sat at its own ring position: a
  timevector window is built from the points *before* it. A scan therefore
  reproduces `detect_only` exactly, which the suite checks point by point.

- **The Anomalies dashboard is about the joint verdict now.** The old page
  had one feature picker, which was only ever the chart's y-axis but read
  as "interpret this one feature" — a fair reading, since with the
  autoencoder muted the forests really were the whole verdict, and forests
  really are per-feature detectors.

  It now opens on a time range (last hour … everything stored, or a custom
  window), and shows: the score timeline; a **version ribbon** — one row
  per version, a mark wherever it flagged — which makes "the forests
  flagged these spikes, the autoencoder flagged this whole regime" a
  glance rather than a spreadsheet; any feature's own trace for context;
  and a table naming the features whose relationship broke, with bars.
  Filter chips toggle versions, and **only joint** switches every forest
  off to leave exactly the points that are anomalous because of how the
  features relate. A model with no trained autoencoder now says so in
  place, instead of quietly showing only per-feature anomalies. The status
  line reports how much of the scan came from cache.

## 0.7.0

- **The ring size is metadata, not a constant.** `max_data_points` — how
  many raw points a model keeps — was `MAX_DATA_POINTS = 150000` compiled
  in, so a model that should keep a thousand points kept a hundred and
  fifty thousand and there was no way to say otherwise. It is now a
  per-model field: persisted in `metadata.json`, reported by every
  metadata response, and patchable through `PUT
  /models/dynamic/<model>/metadata`. It must be positive and at least
  `min_data_points`, since a ring smaller than the warm-up threshold
  could never train the model at all.

  Lowering it below the current fill evicts the oldest points and
  rewrites the log **before the call returns**. The alternative — let the
  ordinary per-ingest eviction converge on the new cap — means a model
  told to keep 25 points keeps 60 until 35 more arrive, which is not what
  the setting says.

- **The Advanced metadata editor is generated from the metadata.** It
  used to hard-code the editable half as `{schedule, versions}`. So when
  `max_data_points` became patchable through the API it was invisible in
  the one editor that exists to reach it — the editor kept its own copy
  of a list that lives in `model_apply_meta_patch`, and the copy went
  stale the moment the list changed.

  The list is now published: every metadata response carries
  `editable_fields`, built by `meta_editable_fields` beside the code that
  reads the patch. The drawer's Advanced box has two views over exactly
  those keys — **Fields**, a form generated by walking the metadata's own
  shape (one typed input per leaf, checkboxes for booleans, every version
  and every one of its fields, including the geometry and forest sizes no
  hand-written form ever showed), and **JSON**, the raw document. Neither
  view names a field, so the next editable key will appear on its own.
  Switching views carries the edits across; an emptied box is an omitted
  field, and a number that is typed as a word stays a word, because
  `contamination` is legitimately either `0.05` or `"auto"`.

  The Overview also shows the model's own ring size, and the header stat
  is labelled the service *default* now that each model carries its own.

- `tests/dashboard_test.js` covers the generated editor (the slice follows
  `editable_fields`, every leaf becomes one field, an untouched form
  round-trips to the JSON it came from, coercion and omission, and a key
  the service adds later needs no dashboard change). It is skipped when
  node is not installed. `metaedit_test` and `service_test` cover the new
  field and the published key list; the live HTTP pass asserts both.

- A `.gitignore` for the package's build products. `nurlpkg pack` already
  left them out of the tarball — verified, the dry-run manifest is
  byte-identical with and without the file — but the 800 KB extensionless
  `anomaly` executable sat in `git status` as untracked, one `git add -A`
  away from the history.

## 0.6.0

- **The metadata is editable from the dashboard.** `PUT
  /models/dynamic/<model>/metadata` takes the editable half of the
  metadata — the retrain schedule and the per-version configs — as a
  patch in which every field is optional: what the body omits keeps its
  value, an unknown version name adds a version, and
  `"replace_versions": true` deletes the ones the body omits. Values are
  clamped into a trainable range rather than rejected, so a hand-written
  JSON edit cannot produce a version that fails to train. The learned
  half (column kinds, categories, feature order, scaler) is still never
  accepted from a client: it is refitted at every train and a
  hand-written copy would silently desync every forest. Library:
  `model_apply_meta_patch`, `model_set_version_enabled`,
  `meta_apply_versions_json`, `meta_find_version`,
  `meta_version_enabled`, `meta_version_margin`.
- The Model Manager drawer now edits what it used to only print: a
  checkbox and a margin field per version (the two settings that bite at
  the very next detect), and an *Advanced · edit metadata as JSON* box
  holding the same document the route takes, for the geometry and forest
  sizes that take effect at the next retrain. The retrain-schedule form
  goes through the same route.
- **The autoencoder is visible.** It has been trainable since 0.4.0
  (`anomaly train-ae`, `POST /train/autoencoder/<model>`) and its verdict
  has ridden along in every detect, but nothing in the dashboard ever
  said so, so a model's most interesting version was invisible unless you
  read the JSON. `GET .../metadata` now carries an `autoencoder` block
  (trained, enabled, threshold, points trained on, anomalies filtered,
  margin, feature names, layer sizes) — its state lives in
  `autoencoder.json`, not the metadata, which is why it had no place in
  `meta_to_json` — and the drawer has an Autoencoder section that shows
  it and trains or retrains it, hidden geometry and contamination
  included. `POST /train/autoencoder/<model>` accepts an optional
  `{"hidden": [..], "contamination": x}` body instead of always using
  64-32-64 and automatic contamination.
- Disabling the `autoencoder` version now actually mutes it. The verdict
  was gated on the trained net alone and ignored the `enabled` flag its
  own `VerCfg` has carried since 0.4.0, so the one version you could not
  turn off was the one the UI never showed. Disabling it keeps the net —
  unlike a forest version, whose blob is deleted, because a resurrected
  forest would be scoring against a feature order and scaler the model
  has since moved past, and the autoencoder's net carries its own frozen
  feature order.
- Every path dependency is pinned on the major (`^0`) instead of the
  minor, the way `http` already was since 0.5.6. A 0.x minor release of
  `iforest`, `gpu`, `gpukit`, `cli` or `mlp` no longer leaves this
  package resolving an older copy from the registry than the one it is
  built and tested against here.
- Internal: `__an_margin_of` moved to `src/prep.nu` as the shared
  `meta_version_margin`, and `__an_jarr_of_strs` took the
  single-underscore shared spelling — both were about to be called across
  files, which is the compiler's obsolete `__` path.
- `tests/anomaly_test.sh` gained the `metaedit` unit suite (55 checks)
  and live-HTTP coverage of the metadata route; its CLI batch check now
  sorts under `LC_ALL=C`, because `sort -g` reads `0.15` as `0` in a
  comma-decimal locale and silently ranked every row equal.

## 0.5.6

- Requires `http ^0` instead of `^0.3`. http has been 0.4.0 since #1014
  and 0.4.0 is what this package is built and tested against in the
  repo, but the manifest still asked for `^0.3` — so an install from the
  registry resolved http 0.3.2 and compiled against different code than
  anything here was tested on. `nurlpkg publish` refuses on exactly that
  mismatch, which is how it surfaced. The caret sits on the major so a
  0.x minor release of http cannot silently re-open the same gap in
  every consumer.
- `--version` reports the manifest version.

## 0.5.5

- `anomaly --version` reports the version the package actually is. The
  string passed to `cli_new` is hand-written and nothing derived it from
  `nurl.toml`, so it had been answering `0.5.2` through the 0.5.3 and
  0.5.4 releases. `tools/check_package_version_strings.sh` now fails the
  build on that drift, so it cannot happen again silently.

## 0.5.4

- Internal rename, no API change: `_an_vercfg_of_json` was `__`-private
  to `src/prep.nu` and called from `tests/timevector_test.nu`. A `__`
  name is file-scoped, so that call went through the compiler's obsolete
  cross-file compatibility path and warned on every build. It now carries
  the single-underscore shared-internal spelling.

## 0.5.3

- Requirements widened to gpu `^0.11` / gpukit `^0.6`. No source change:
  the published 0.5.2 asked for versions that predate them.

## 0.5.0

**The autoencoder trains on the GPU when one is present — bit-exactly.**
Training was the autoencoder's whole cost (~20 s for 20 k rows on the CPU;
the scoring passes are milliseconds), and it now runs on a CUDA device by
default, with the package's standing guarantee intact: **backend choice can
never change a result**. The GPU-trained network is bit-for-bit identical to
the CPU-trained one — same weights, same threshold, same verdicts — so GPU is
pure speed: **~34× faster** end-to-end on the parity benchmark (6 k × 12,
64-32-64, 3 restarts: 7.6 s → 0.22 s).

- `src/aegpu.nu`: a bit-exact device mirror of `mlp_fit`. Control flow (the
  seeded shuffles, validation split, early stopping, best-weights restore,
  restarts, Adam scalars via host `pow`/`sqrt`) stays on the host; five
  kernels (forward / backprop / gradient / Adam / eval-diff) reproduce the
  CPU's rounding and accumulation order exactly — explicit `__dadd_rn`/
  `__dmul_rn` (no FMA contraction), serial dot products in the CPU's k-order,
  per-weight gradient sums in the CPU's row order. Weights and Adam state
  stay device-resident across the whole run.
- Selection: CUDA present → GPU; otherwise (no device, `ANOMALY_GPU=0`, or
  any mid-setup failure) the pure `mlp_fit` — identical results either way.
  The gpu package's host-C++ backend is deliberately not used for training:
  native `mlp_fit` already is the optimised CPU path.
- `tests/aegpu_parity_test.nu` (+ `tests/aegpu_smoke.sh`) pins the guarantee:
  weights, biases, the full Adam state, epoch count and both loss figures
  are asserted BIT-IDENTICAL between `mlp_fit` and `aegpu_fit`.
- Requires `mlp` ≥ 0.2 — whose frozen-Adam-bias-correction fix this parity
  work uncovered (a scalar step-counter field on a by-value struct never
  advanced; see the mlp changelog).

## 0.4.1

- Widen the gpu requirement to ^0.9 (device-specific CUBIN kernel cache =
  faster process start; pinned-staged uploads). No API change.

## 0.4.0

**The timevector is a real sliding window, and the autoencoder version
arrives.**

- **timevector = sliding window.** Previously the version trained a plain
  point-based forest on the last 100 ring points. Now `window_size`
  consecutive points flatten to ONE window vector (stepped by `step_size`
  during training, both configurable and persisted), the forest trains on
  the window vectors, and detection scores the window ENDING at the
  incoming point — the version that sees ORDER. A reversed pattern or a
  stuck sensor whose every reading is individually in range scores
  anomalous while the point-based versions stay blind. A ring shorter
  than the window yields NO timevector verdict (absent, never silently
  wrong); detection derives the live window from the trained forest's
  width, so a config change can never desync scoring before the retrain.
  Legacy metadata upgrades in place (timevector 100/1).
- **autoencoder version** (over the new [`mlp`](../mlp) package): an
  explicitly-trained reconstruction detector. Training follows the
  reference recipe — a temporary Isolation Forest (contamination 10 %)
  drops the ring's anomalies first, the surviving rows are MinMax-scaled,
  an MLP autoencoder (64-32-64 default, Adam, early stopping,
  deterministic restarts) learns to reconstruct them, and the threshold
  is the 95th percentile of the training errors. Detection reports
  `threshold − mse` in the standard decision_function orientation, so
  the any-version aggregation and margin tuning need no special case.
  It catches CORRELATION breaks the marginals hide (a pressure/flow pair
  that is individually normal but jointly impossible). Train with
  `anomaly train-ae <model>` or `POST /train/autoencoder/<model>`;
  never part of the automatic retrain schedule. Persisted per model
  (`autoencoder.json`, bit-exact weights) and loaded on model open.
- `model_set_version_window` — library-level window configuration.
- Tests: `timevector_test.nu` (19 checks — order-blindness made visible:
  the reversed run scores WORSE on timevector and BETTER on short_term),
  `autoencoder_test.nu` (15 checks — detect/persist/errors), live HTTP
  train + version-in-detect checks. Full suite 30/0; ASan + LSan clean.

## 0.3.6

- The `serve` dashboard now works out of the box after a registry install.
  Declares `[install] assets = ["static"]`, so `nurlpkg install anomaly`
  stages the dashboard HTML into `$NURL_HOME/share/anomaly/static`, which
  `serve` already resolves relative to its own executable
  (`<exe-dir>/../share/anomaly/static`). Before this, only the binary was
  installed and `anomaly serve` silently fell back to API-only unless you
  pointed `--webroot` at a source checkout. Now `anomaly serve --addr
  0.0.0.0:8080` serves the dashboard with no extra flags.

## 0.3.5

- Fix a broken registry install. 0.3.4 bumped the `gpu` requirement to
  `^0.4` but left `gpukit` pinned at `^0.2`; since `^0.2` selects gpukit
  0.2.0 (which itself requires `gpu 0.2`), the two constraints could not
  share a `gpu` version and resolution failed with `ResolveConflict`.
  Bumps `gpukit` to `^0.3` (gpukit 0.3.2 requires `gpu ^0.4`), so the whole
  graph agrees on `gpu 0.4.x`. No code or behaviour change.

## 0.3.3

- Internal: the GPU bulk-scoring path now runs on the [`gpukit`](../gpukit)
  facade — `anom_scores_gpu` drops from ~65 lines of hand-written device
  marshalling to one `gk_run`, and the singleton holds a `*GpuKit` (device +
  cached kernel). Output stays **bit-identical** across CUDA / CPU-backend /
  pure (gpu_test's equality checks still pass on both backends). Adds a
  `gpukit` dependency.

## 0.3.2

- Internal: the command line is now assembled with the [`cli`](../cli)
  package — `main()` drops from ~150 lines of hand-rolled argument parsing +
  dispatch to a declarative Cli. Command behaviour is unchanged; `--help` is
  now auto-generated and colour-aware. Adds a `cli` dependency.

## 0.3.1

- Internal: `anomaly serve` now runs on the [`http`](../http) package's
  `HttpApp` facade instead of a hand-wired listener + server loop. No API or
  behaviour change to the routes; the service additionally gains graceful
  SIGINT/SIGTERM shutdown and handler-panic→500 for free. Adds an `http`
  dependency.

## 0.3.0

- **Web dashboard.** `anomaly serve` now serves a small, self-contained
  dashboard (plain HTML/CSS/JS — no CDN, no build step) alongside the JSON
  API, all pages talking only to the server's own routes:
  - `/` · `/modelmanager.html` — list models; train / finetune / reset /
    delete; edit the retrain schedule; inspect metadata.
  - `/modeltrainer.html` — feed points (`/detect`, `/detect_only`) singly or
    in bulk (paste JSON lines / generate synthetic); force-train.
  - `/visualize.html` — plot any numeric feature of a model's stored points.
  - `/anomalies.html` — re-score stored points via `/detect_only` and
    highlight the anomalies (chart + table with the flagging versions).
- **`--webroot DIR`** for `serve`, auto-located via `$ANOMALY_WEBROOT`,
  `<exe>/static`, `<exe>/../share/anomaly/static`, then `./static`. With no
  web root the dashboard routes 404 and serving is API-only (unchanged).

## 0.2.0

- Streaming self-training models, per-version time windows, fine-tune,
  schedule control, CLI + HTTP/JSON service, GPU-accelerated bulk scoring
  (CUDA / CPU-backend / pure — bit-identical).
