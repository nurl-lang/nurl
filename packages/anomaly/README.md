# anomaly

A streaming anomaly-detection service: named models that are created on
first use, take one JSON point at a time, train themselves once enough
history has accumulated, and judge each point with several detectors at
once — isolation forests over different time windows, a range guard, a
flatline guard, an optional autoencoder and an optional seasonal forecast.

**Status:** stable. **Requires:** NURL 0.106.0 or later.

`anomaly` is a library, a CLI, an HTTP/JSON service with a web dashboard,
and an MCP endpoint (`/mcp`) through which an agent uses the same API under
the signed-in user's rights. The [`iforest`](../iforest) package is the
forest kernel; this package is everything around it.

| Document | Content |
| --- | --- |
| this README | how a model works, tuning, the CLI, configuration, the library |
| [docs/service.md](docs/service.md) | the HTTP routes, file import and analysis, data sources, the MCP tools, the dashboard |
| [docs/sign-in.md](docs/sign-in.md) | the two modes, organisations, roles, API keys, identity-provider setup |

## Install

As a program:

```sh
nurlpkg install anomaly
anomaly serve                 # HTTP service and dashboard on 127.0.0.1:8811
```

As a library:

```toml
[dependencies]
anomaly = "^0.36"
```

```nurl
$ `deps/anomaly/src/dynamic.nu`
```

Dependencies: `iforest`, `gpu`, `gpukit`, `mlp`, `arima`, `http`, `cli`,
`oauth`, `http-client`; NURL built with SQLite (`ext/sqlite`).
`nurlpkg install` stages the dashboard under
`$NURL_HOME/share/anomaly/static`.

## Example

```text
$ anomaly detect boiler temp=78.2 pressure=1.4 state=heating
{"status":"collecting","min_data_points":50,"data_points":1}
        … 50 points later the model trains itself …
$ anomaly detect boiler temp=78.4 pressure=1.41 state=heating
{"status":"success","anomaly":false,"score":…,"severity":…,"versions":{"short_term":{"anomaly":false,…},…},…}
$ anomaly detect boiler temp=712 pressure=9.9 state=fault
{"status":"success","anomaly":true,…,"versions":{…,"range_guard":{"anomaly":true,…,"feature":"state_heating"}},…}
```

The same over HTTP:

```sh
curl -s localhost:8811/detect/boiler -d '{"temp": 78.4, "pressure": 1.41, "state": "heating"}'
```

As a library:

```nurl params="Json point_json"
$ `deps/anomaly/src/dynamic.nu`

: Store st ( store_open `/var/lib/anomaly` )
: ~ Model mo ( model_open st `boiler` )   // created on first use; released by its last owner
: !Verdict String vr ( model_ingest mo point_json )   // or model_detect_only
```

## What a model does

- **Features are encoded automatically.** Numbers pass through. Strings
  become one-hot categories (kept sorted, so the encoding is
  deterministic), as many as say something: see the next point. ISO-8601 stamps become calendar features — hour, weekday
  and month as `(sin, cos)` pairs, read in the clock the stamp was written
  in (its own offset). A column's type is detected on first sight and kept.
- **A bounded number of categories.** Each train settles them by the
  points it holds. Up to 256 values of a text column have a feature each.
  Of more, the 256 most frequent do, if they are on at least one point in
  1 000, and the rest share `<column>_(other)`. A column of ids or
  comments, whose values do not repeat, has no feature: the metadata names
  it under `left_out`, points keep it, and a point may leave it out. Drop
  such a column yourself, or send it as a number, where it does mean
  something.
- **Only the cycles the training data has covered twice.** The hour
  features are used once the training rows span two days, weekday once
  they span two weeks, month once they span two years; the span is
  reported as `train_span`.
- **A fixed feature order.** The feature names are fixed at each train,
  and every point is projected onto exactly them (unknown extras are
  dropped), so one-hot columns never move between retrains. A known
  column a point leaves out is stored as absent, scored at its training
  mean and listed under `missing`; `detect_only` refuses such a point,
  naming the column. A reading must be a finite number.
- **Readings that cannot be measurements do not set the scale.** A
  reading more than 1 000 robust standard deviations (1.4826 × MAD) from
  its feature's median is stored and scored, but left out of fitting the
  scaler, the forests, the flatline reference, the autoencoder and the
  forecast. The metadata reports them per feature under `absurd_readings`.
- **Standardisation.** A scaler (zero mean, unit variance; a feature
  without variance passes through) is refitted over the whole ring at
  each train and shared by every version.
- **A ring of raw points.** The newest `max_data_points` (default
  150 000) points are kept as raw JSON records, so a retrain can learn
  categories and columns that appeared since the last one.
- **Self-training.** Until 50 points the verdict is `collecting`. Then
  every version retrains every 50 points, and every 1 000 once the ring
  is full (the schedule is editable). Retraining is keyed on the lifetime
  point count, keeps the margins, and retrains a trained autoencoder only
  when `schedule.autoencoder` is true or the autoencoder is stale.
- **Persistence.** Metadata, raw points and trained versions live in the
  organisation's SQLite database and survive restarts; a corrupt or
  truncated forest loads as an error. Forests use a fixed seed (42), so
  scores are reproducible across runs and platforms.

### Versions

Each model judges a point with several versions. A version **flags** a
point when its score is at or below `−decision_margin`; the model calls the
point an **anomaly** when `votes` enabled versions flag it (default 1: any
one). Every verdict carries `severity = −score / margin` — 1.0 on the alert
line, 2.0 twice as far past it, negative comfortably normal — and the
model's `score` and `severity` are those of its most severe version.

| Version | Default | Judges | Margin |
| --- | --- | --- | --- |
| `short_term` | on | a forest over the last 180 min | 0.16 |
| `daily` | on | a forest over the last 24 h | 0.12 |
| `weekly` | on | a forest over the last 7 d | 0.06 |
| `seasonal` | on | a forest over the last 90 d | 0.08 |
| `timevector` | on | a forest over windows of 100 consecutive points | 0.10 |
| `range_guard` | on | each feature alone: `−max\|z\|` over the standardised features; names the feature. A category counts for how rare the values are that are at most twice as common as it is: their share p of the points gives z = √((1 − p) / p) | 4 (standard deviations) |
| `flatline` | on | a numeric column that has stopped moving; names the column | 0.9 (a fraction) |
| `autoencoder` | after training | the features jointly: reconstruction error | 0.05 (relative to its threshold) |
| `forecast` | off | each numeric feature against its own seasonal ARIMA forecast; names the feature | 4 (standard errors) |

- **Forests.** `score` is scikit-learn's `decision_function`:
  `−iforest_score − offset`, with `offset = −0.5` for
  `contamination = "auto"` (the default), else the 100·c percentile of the
  training scores. Trees: 200, 300, 350, 400 and 200; `max_samples` 256.
  A forest splits one feature at a time, so it scores how extreme a point
  is on single features.
- **timevector** flattens `window_size` consecutive points into one vector
  and scores the window ending at the point, so it sees order: a reversed
  pattern of individually normal readings.
- **range_guard** uses the scaler alone; it needs no training of its own.
- **flatline.** Each retrain measures, per numeric column, the run length
  of identical values that column reaches in training (the row-weighted
  0.9 quantile, each run weighted by at most 1 % of the ring, so a single
  long freeze cannot set the reference). A column is flagged when its
  current run reaches `margin` of twice that reference (at least 20 rows),
  or when the spread over the last `window_size` (60) rows collapses
  against the 5 % quietest training windows. A column whose doubled
  reference (twice the quantile) exceeds 600 rows is not watched. Fine-tune leaves this margin alone.
- **autoencoder** (`anomaly train-ae`, `POST /train/autoencoder/<m>`). A
  temporary forest first drops the ring's anomalies (contamination 10 %
  unless given); an MLP autoencoder (the [`mlp`](../mlp) package, default
  64-32-64) learns to reconstruct the rest; the threshold is the 95th
  percentile of the training reconstruction errors. Score is
  `threshold − mse`, and the margin is a fraction of the threshold: it
  flags when `mse ≥ threshold × (1 + margin)`. It is the only version
  that judges features jointly, and its per-feature error says which
  relationship broke (see *Explanations*). An autoencoder whose input names
  features the current encoding does not make is stale: it does not
  score, `retrain_required` says so, and the next forest retrain replaces
  it. Disabling it mutes it; disabling a forest version deletes its forest.
- **forecast** (`anomaly train-fc`, `POST /train/forecast/<m>`, or the first
  `POST /forecast/<m>` once the model has trained). One seasonal ARIMA per
  numeric feature from the [`arima`](../arima) package, fitted over the
  last 2 000 points on the machine's threads. The season is the version's
  `window_size` in rows: 0 takes it from the ring's step (the day at a step
  up to twelve hours, the week at a daily step), −1 means none. Each
  feature's form is chosen on a holdout (the window's last fifth, forecasts
  up to 12 steps ahead), simplest first, a richer form winning only when it
  is 5 % better: persistence (ARIMA(0,1,0)), a linear drift, a plain ARIMA,
  a seasonal polynomial (seasons up to 168 rows), Fourier terms of the
  season with two, four or six harmonics, and the week as Fourier terms
  when the window holds three weeks. A reading is judged by how many
  standard errors it lands from its one-step forecast, the standard error
  floored at 2 % of the feature's own spread. A feature that is constant,
  two-valued, a reset counter, reproduced exactly by its model, or has too
  few readings is skipped and named under `skipped` with the reason.

### Clocks

A model runs on one of two clocks (`clock` in its metadata):

- **`time`**: points carry Unix-second stamps — the point's own
  `timestamp` (Unix seconds or ISO-8601, not older than the newest stored
  point), else the arrival time. Windows are durations.
- **`count`**: the data has no timestamps. The n-th point is point n, every
  window is a number of points (`window_minutes: 1440` is the last 1 440
  points, `last=100` the newest hundred), and no calendar features are
  made.

The clock is set by the first points (an import of unstamped rows makes a
count-clock model) and can change only while the model is empty.

## Tuning the alert rate

A margin is the alert line: **raise** it for fewer alerts, **lower** it for
more. `contamination` moves a forest's zero line instead, at the next
retrain. What a margin means in alerts per day depends on the data, so the
service measures it:

```text
$ anomaly calibrate boiler            # the last 24 h; --last 604800, --last all
```

`calibrate` (`GET /models/dynamic/<m>/calibration`) scores a window of the
stored ring through the live verdict path and reports, per version, the
current margin, what it flags, and the margin that would flag 0.1 %,
0.5 %, 1 %, 2 %, 5 % or 10 % of the window; the JSON adds a `(rate,
margin)` curve. The window counts back from the newest stored point, not
the clock.

`finetune` writes margins for a target rate:

```text
$ anomaly finetune boiler --rate 0.01 --dry-run   # preview
$ anomaly finetune boiler --rate 0.01             # write
```

- With `votes` = 1 every tunable version gets the margin that flags `rate`
  of the window **on its own**, so the model as a whole flags the union —
  several times `rate`. `calibration`'s `aggregate.rate` is that number.
- With `votes` > 1 the target is the model's share: every tunable version
  is placed at the same quantile of its own scores, chosen so that `votes`
  of them together flag `rate`. When even the loosest margins cannot reach
  the rate at that consensus, the loosest margins the window allows are
  still written (unless it is a dry run). For a single window the report
  says so: `FineTuneReport.note` in the library, `consensus.note` over HTTP
  and in the MCP `finetune` result. The CLI does not print it, and
  `last: "own"` drops it.
- `--last own` (`"last": "own"`) tunes each version over its own training
  period (3 h, 24 h, 7 d, 90 d, the timevector window).
- A written margin is rounded to the fewest significant digits that keep
  the flagged count (`0.13`, not `0.12994712`). When scores tie at the cut
  the nearer edge of the tie is taken and the report says so (`exact:
  false`). A margin of 0 or less is never written: the margin stays and
  the version's `warning` says why. When ties put the flagged count under
  half or over twice the target, the margin is written with a `warning`.
- Every margin change goes to the audit log (`GET
  /models/dynamic/<m>/audit`).

**Labels.** A flagged row that was nothing is labelled `false_positive`
(`POST /models/dynamic/<m>/labels {"index": 411, "label":
"false_positive"}`; `confirmed` for the real thing, `none` to withdraw).
Calibration and fine-tune leave labelled false positives out
(`window.excluded`). Labels are keyed by the point's lifetime sequence
number, so ring eviction does not move them, and they change no verdict.

The first train of a model fed by a data source or a file import
fine-tunes it to 1 % of the ring (`finetune_rate`, `?finetune=`), once;
afterwards margins change only on request. A model whose margins someone
set is marked tuned (`tuned_at`).

## Explanations

The autoencoder's reconstruction error is per feature: a feature's share
of the total is how badly it failed to be predicted from all the others,
so the top contributors name the relationship that broke:

```text
$ curl 'localhost:8811/models/dynamic/boiler/anomalies?last=86400&only=anomalies'
{"points":[{"index":6771,"timestamp":1788496324,"score":-0.121,"anomaly":true,
  "versions":["weekly","autoencoder"],
  "contributions":[{"feature":"flow","share":0.41,"value":5.0,"expected":3.02}, …]}], …}
```

Each contributor carries the point's value and the value the autoencoder
reconstructed for it. The range guard, flatline guard and forecast name
their one feature in `feature`.

`GET /models/dynamic/<m>/anomalies` re-scores the stored ring in one
request and caches the verdicts in the model's database. The cache is
stamped with the model's scoring epoch, which anything that can change a
verdict moves (a retrain, a new autoencoder, a margin edit, a version
toggled, a metadata patch, a reset), and keyed on the lifetime point
counter, so eviction shifts nothing. Consecutive anomalous rows form one
event (`runs`, `group=runs`).

## GPU

Bulk scoring (batch CSVs, the contamination percentile at training, scans,
calibration and fine-tune) goes through the [`gpu`](../gpu) package when a
batch has at least 128 rows: a CUDA kernel on a CUDA machine, else the gpu
package's CPU backend (host C++ with OpenMP), else the pure-NURL loop. The
kernel walks the trees and sums path lengths in the same order as the NURL
loop and the nonlinear finish runs in NURL, so all three give identical
verdicts; the tests compare them element for element. Autoencoder training
runs on a CUDA device when one is present, with the CPU's rounding and
accumulation order, so the trained network is bit-for-bit the CPU's
(`tests/aegpu_parity_test.nu`). `ANOMALY_GPU=0` disables the accelerator;
`NURL_GPU=cpu` forces the CPU backend.

## CLI

```text
anomaly detect <model> key=val ...      ingest one point, print the verdict
anomaly score <model> key=val ...       score only; never ingests or retrains
anomaly batch [-f FILE] [-H] [-m M]     stateless: train a forest on a CSV and print index<TAB>score
anomaly train <model>                   retrain now
anomaly train-ae <model>                train the autoencoder version
anomaly train-fc <model> [--season S]   train the forecast version and switch it on
anomaly forecast <model> [--horizon H]  the next H values per watched feature
anomaly backtest <model> [--horizon H] [--points N]   forecast accuracy against naive baselines
anomaly calibrate <model> [--last S|all] [--from T] [--to T]
anomaly finetune <model> [--rate R] [--last S|all|own] [-n|--dry-run]
anomaly reset <model>                   drop points, forests, forecast and labels (see the reset route in docs/service.md)
anomaly rm <model>                      delete the model
anomaly ls                              list models
anomaly info <model>                    print the metadata
anomaly serve [--addr HOST:PORT] [--webroot DIR]   the HTTP service and dashboard
anomaly analyze-job <task-dir>          run one analysis task (started by the service)
```

`key=val` values that look like numbers are numbers; the rest are strings.
`batch` reads standard input unless `-f`; `-H` skips a header line; `-m` is
the decision margin (default 0). Every command takes `--store DIR` and
`--org ID` (default `public`).

## Configuration

Settings layer as: command-line flag, then environment variable, then the
config file, then the default. The config file is TOML, found at
`--config FILE` or `$ANOMALY_CONFIG`, else `<store>/anomaly.toml`, else
`/etc/anomaly/anomaly.toml`; `anomaly.toml.example` is a template. A
missing file is fine; a file that does not parse stops the service with
exit 2.

```toml
[auth]
mode        = "oidc"                      # or "simple" (the default)
issuer      = "https://login.example.com/<tenant>/v2.0"
client_id   = "<application (client) id>"
audience    = "https://<your-host>/mcp"   # default api://<client id>
open_ingest = false

[service]
addr       = "0.0.0.0:8811"
webroot    = "/usr/share/anomaly/static"
public_url = "https://anomaly.example.com"   # behind a proxy that rewrites Host

[sources]
enabled = true
```

| Key | Environment | Flag |
| --- | --- | --- |
| `auth.mode` (`simple` / `oidc`; `auth.enabled = true` also means `oidc`) | `ANOMALY_MODE` (`ANOMALY_AUTH=1`) | — |
| `auth.issuer` | `ANOMALY_OIDC_ISSUER` | — |
| `auth.client_id` | `ANOMALY_OIDC_CLIENT_ID` | — |
| `auth.audience` | `ANOMALY_OIDC_AUDIENCE` | — |
| `auth.multi_tenant` | `ANOMALY_OIDC_MULTI_TENANT` | — |
| `auth.allowed_tenants` | `ANOMALY_OIDC_ALLOWED_TENANTS` | — |
| `auth.owner_tenant` | `ANOMALY_OIDC_OWNER_TENANT` | — |
| `auth.open_ingest` (default false) | `ANOMALY_OPEN_INGEST` | — |
| `service.addr` (default `127.0.0.1:8811`) | `ANOMALY_ADDR` | `--addr` |
| `service.webroot` | `ANOMALY_WEBROOT` | `--webroot` |
| `service.public_url` | — | — |
| `sources.enabled` | `ANOMALY_SOURCES` (`0` = off) | — |
| — | `ANOMALY_HOME` (default `~/.anomaly`) | `--store` |
| — | `ANOMALY_ORG` | `--org` |
| — | `ANOMALY_CONFIG` | `--config` |
| — | `ANOMALY_GPU` (`0` = no accelerator) | — |

The store directory is not a config-file key, because the file is looked
for inside it. The dashboard's web root is `--webroot` or `$ANOMALY_WEBROOT`
when that directory exists, else `<exe-dir>/static`, else
`<exe-dir>/../share/anomaly/static`, else `./static`, and only then
`service.webroot`; with none the service runs API-only. `oidc` mode needs an
issuer and a client id; without them sign-in stays off and `serve` says so.
See [docs/sign-in.md](docs/sign-in.md).

The store:

```text
<store>/anomaly.toml           the config file (optional)
<store>/orgs/<org>.db          one SQLite database per organisation: members, API keys,
                               and every model's metadata, points, trained versions,
                               labels, score cache and audit log
<store>/orgs/_root.db          the organisations that asked to sign in (oidc mode)
<store>/orgs/<org>/files/      the organisation's folder (analysis results, imports)
<store>/orgs/<org>/tasks/      analysis jobs
<store>/orgs/<org>/sources/    data-source records
<store>/orgs/link.secret       the key that signs pre-authenticated file links
```

A model name matches `^[a-zA-Z0-9_]+$` and is unique within its
organisation; another organisation's model of the same name is a 404.

## Library

`src/dynamic.nu` is the entry point:

```text
model_open / model_ingest / model_detect_only / model_scan / model_ae_contrib /
model_point_json / model_force_train / model_reset / model_delete /
model_calibrate / model_finetune / model_finetune_at / model_label_point /
model_labels / model_train_autoencoder / model_train_forecast / model_forecast /
model_set_schedule / model_set_margin / model_set_version_enabled /
model_set_version_window / model_apply_meta_patch / model_metadata
```

A `Model` is a handle released by its last owner (`model_free` releases it
early). Every mutating call has an `_at` variant taking `now` in Unix
seconds, for reproducible windows in tests. The layers beneath:
preprocessing and the scaler (`prep.nu`), the per-version decision core
over `iforest` (`model.nu`), bulk scoring and training with the GPU path
(`score.nu`), the autoencoder (`autoenc.nu`, `aegpu.nu`), the forecast
version (`forecast.nu`), persistence (`store.nu`), batch CSV (`csvdata.nu`)
and the HTTP surface (`service.nu`, `mcp.nu`).

## Limits

- The service runs four worker threads behind one lock: requests are
  handled one at a time (an analysis waits with the lock released).
- A model's ring holds at most `max_data_points` raw points; older history
  is evicted, and a file larger than the ring keeps its tail. An import
  body is at most 64 MiB and 1 000 000 rows.
- `/detect` refuses a `timestamp` older than the newest stored point; older
  history goes in through an import.
- The forecast version models each numeric feature on its own; the
  autoencoder is the only joint model.
- Storage is SQLite only.

## Tests

`./tests/anomaly_test.sh` builds and runs the unit suites
(preprocessing, decision values, blob round trips and
corrupt-file rejection, streaming, windows, calibration and fine-tune,
every HTTP route, organisations, roles, ownership and API keys,
configuration layering, imports, the MCP endpoint, GPU/CPU parity), a CLI
pass and a served-over-curl smoke test. `tests/authflow_test.sh` drives the
authentication path over a socket against the `oauth` package's signing
test provider, including every malformed token it can mint, and a viewer
and an administrator using `/mcp` with real tokens. `NURL_SAN=1` builds
them with AddressSanitizer.
