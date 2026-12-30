# anomaly: the HTTP service, MCP endpoint and dashboard

`anomaly serve` exposes the HTTP routes below, the MCP endpoint at `/mcp`
and the dashboard. How models work, tuning, the CLI and configuration are in
the [README](../README.md); sign-in, organisations, roles and API keys in
[sign-in.md](sign-in.md). Every route checks the caller's rights first; in
`simple` mode every caller is an administrator of the `public`
organisation.

## Routes

Points and models:

| Route | Meaning |
| --- | --- |
| `POST /detect/<model>` | ingest one point, train if due, answer the verdict (202 while collecting). A `timestamp` field (Unix seconds or ISO-8601) is the point's time; one older than the newest stored point is a 400. Without one the server's clock stamps it |
| `POST /detect_only/<model>` | score a point; nothing is stored or trained |
| `POST /forecast/<model>?horizon=H` | as `/detect`, and the answer adds the forecast from the point (fits the forecast version on first use once the model has trained) |
| `GET\|POST /force_train/<model>` | retrain now |
| `POST /detect_anomalies` | stateless: train on a CSV file and score it (`{"file_path": …, "has_header": …}`) |
| `GET /models/dynamic` | the models with their metadata |
| `GET /models/dynamic/<m>/metadata` | the metadata, with the autoencoder's and forecast version's state and `editable_fields` |
| `PUT /models/dynamic/<m>/metadata` | edit the editable metadata (below) |
| `GET /models/dynamic/<m>/data?limit=N\|all&fields=…` | recent raw points |
| `GET /models/dynamic/<m>/export?format=csv\|jsonl` | the stored points as a download, the whole ring or a `from` / `to` / `last` window, optionally only `fields`. CSV has a column per field, `timestamp` first; JSONL is the records line for line, which `import?format=jsonl` takes back |
| `GET /models/dynamic/<m>/anomalies` | re-score the stored ring (cached): `from`, `to`, `last`, `limit`, `only=anomalies`, `votes=N`, `versions=a,b`, `fields=x,y`, `contrib=N`, `group=runs`, `refresh=1` |
| `GET /models/dynamic/<m>/calibration?last=&from=&to=&curve=` | alert rates against margins over a window (read-only) |
| `POST /api/dynamic/<m>/finetune` | set margins from a target rate: `{"rate": 0.01, "last": 86400 \| "all" \| "own", "dry_run": false, "versions": […]}` |
| `PUT /api/dynamic/<m>/schedule` | `{"below_max_retrain_frequency": N, "at_max_retrain_frequency": N}` |
| `POST\|GET /models/dynamic/<m>/labels` | record a label (`{"index": N, "label": "false_positive" \| "confirmed" \| "none", "note": "…"}`); list the labels in force. `false_positive` is refused on a row the model does not flag |
| `GET /models/dynamic/<m>/audit?limit=N` | margin changes, newest first: when, `actor` (an e-mail, `key:<id>`, `source:<id>`, `cli`), `action` (`edit`, `finetune`, `autotune`), version, from and to |
| `POST /train/autoencoder/<m>` | train the autoencoder; optional `{"hidden": [64, 32, 64], "contamination": 0.1}` |
| `POST /train/forecast/<m>` | train the forecast version and switch it on; optional `{"season": S, "window_points": N, "window_minutes": M}` |
| `GET /models/dynamic/<m>/forecast?horizon=H&origin=R` | the next H values of every watched feature with standard errors, 80 % and 95 % intervals and times; `origin=<row>` replays the models up to a stored row and forecasts from there |
| `GET /models/dynamic/<m>/forecast/backtest?horizon=H&points=N` | a rolling-origin backtest over the newest N rows: MAE, MAPE, 95 % coverage, and skill against the last value and the value one season earlier (1 perfect, 0 no better, negative worse) |
| `POST /models/dynamic/<m>/fork` | a new model trained on a window of this one's history: `{"name": "llm_…", "from", "to", "last", "fields": […], "rate"}`; the target must not exist |
| `POST /models/dynamic/<m>/import` | import a file of history (below) |
| `POST /models/dynamic/<m>/claim` | adopt an unclaimed model into the caller's organisation |
| `POST /models/dynamic/<m>/reset` | drop the points, forests, forecast, labels and learned metadata; keep the name, the schedule, the clock, the version configurations and a trained autoencoder. `alias`, `votes` and `max_data_points` return to their defaults |
| `DELETE\|GET /delete_model/<m>` | delete the model |

Organisation, files, analyses and sources:

| Route | Meaning |
| --- | --- |
| `POST /api/analyze?wait=&votes=&name=&format=&time=&tz=&calendar=&clock=&file=` | analyse a file (below) |
| `GET /api/org/tasks[/<id>]`, `DELETE /api/org/tasks/<id>` | the organisation's analyses and their results |
| `GET /api/org/files[/<name>]`, `POST /api/org/files/<name>/link?ttl=`, `DELETE /api/org/files/<name>` | the organisation's folder (below) |
| `GET /api/org/sources[/<id>]`, `POST /api/org/sources`, `PUT\|DELETE /api/org/sources/<id>`, `POST /api/org/sources/<id>/run[?backfill_hours=N]`, `POST /api/org/sources/catalog`, `POST /api/org/sources/preview` | data sources (below) |

Identity (see [sign-in.md](sign-in.md)):

| Route | Meaning |
| --- | --- |
| `GET /api/auth/config` | what a browser needs to start a sign-in (public) |
| `GET /api/me`, `DELETE /api/me` | the caller's identity, organisation and role; delete the caller's account |
| `GET /api/org/users`, `PUT /api/org/users/<sub>/role` | the organisation's members (admin) |
| `GET\|POST /api/org/keys`, `DELETE /api/org/keys/<id>` | API keys |
| `GET /api/tenants`, `PUT /api/tenants/<tid>` | approve organisations (owner tenant) |
| `GET /api/orgs`, `GET /api/orgs/<org>/users`, `PUT /api/orgs/<org>/users/<sub>/role`, `DELETE /api/orgs/<org>/users/<sub>` | administer any organisation (owner tenant) |
| `POST /mcp` (and GET, DELETE) | the MCP endpoint |
| `GET /.well-known/oauth-protected-resource[/mcp]` | where `/mcp` callers get a token (RFC 9728) |

The router is a plain function over `HttpRequest`; the tests drive every
route without a socket.

## Editing the metadata

`PUT /models/dynamic/<m>/metadata` takes the editable fields — `alias`,
`clock`, `schedule`, `max_data_points`, `versions`, `votes` — every one
optional but at least one present; inside, what the patch omits keeps its
value. Every metadata response lists them as `editable_fields`.

```jsonc
{
  "alias": "boiler room",                          // a display name; "" clears it
  "schedule": { "below_max": 50, "at_max": 1000,
                "autoencoder": false },            // true: the autoencoder retrains with the forests
  "max_data_points": 50000,                        // ring size
  "votes": 2,                                      // versions that must agree
  "versions": {
    "weekly":   { "enabled": false },              // stop scoring, drop the forest
    "daily":    { "decision_margin": 0.2 },        // effective at the next detect
    "seasonal": { "n_estimators": 500 }            // effective at the next retrain
  }
}
```

- A version name the model does not have is a 400 listing the names it
  has. To add or remove versions send the whole list with
  `"replace_versions": true`; versions the object omits are deleted.
- `enabled` and `decision_margin` take effect at the next detect; the
  window fields (`window_minutes`, `window_points`, `window_size`,
  `step_size`) and the forest fields (`n_estimators`, `max_samples`,
  `contamination`) at the next retrain. Values are clamped into a trainable
  range, and the response lists any field it changed under `adjusted`.
- Disabling a forest version deletes its forest; re-enabling costs a
  retrain. The autoencoder, guards and forecast are only muted.
- `max_data_points` must be at least `min_data_points`; lowering it below
  the current fill evicts the oldest points before the call returns.
- `clock` (`"time"` or `"count"`) can change only while the model holds no
  points.
- The learned metadata — column kinds, categories, feature order, scaler —
  is never accepted from a client. `left_out` names the text columns that
  have no feature, as their values do not repeat, and `with_rest` those and
  the columns whose less frequent values share `<column>_(other)`
  (README.md, "What a model does").
- A margin the patch moves is written to the audit log (`edit`).

## Importing a file of history

`POST /models/dynamic/<m>/import` (or the file picker on
`/modeltrainer.html`) takes the file as the request body:

| `format` | Shape |
| --- | --- |
| `csv` | a header row, one row per point; delimiter guessed from `,` `;` tab; quoted cells honoured; cells that parse as numbers are numbers |
| `json` | an array of objects, or an object with the array under `data`, `points` or `rows` |
| `jsonl` | one object per line, as `/export?format=jsonl` writes |
| `fmi` | the CSV reader, under the name the Finnish Meteorological Institute's export uses |
| `auto` (default) | a body starting with `[` is JSON, one starting with `{` is JSONL when later lines also start objects, anything else CSV |

- Points keep the timestamps the file gives them and are merged into the
  ring in time order, so last year's data lands before this morning's.
- The model is written and trained once, at the end. The first train
  fine-tunes the margins to `finetune` of the ring (default 0.01; 0 =
  none).
- A row that cannot be read is counted and the first few are named by
  line. A file larger than the ring keeps its tail.
- `-`, `--`, `NA`, `N/A`, `n/a`, `#N/A`, `NaN`, `nan`, `null`, `NULL` and
  `None` are missing values, in a JSON row as in a CSV cell; a number
  quoted as a string is a number.
- `?file=<name>` imports a file the organisation's folder already holds.

**Finding the time.** The importer proposes where the time is: a column
whose values parse as stamps under any name (ISO 8601 / RFC 3339, the
Postgres and MySQL `TIMESTAMP` forms, compact `20260829T001000`, Unix
seconds, milliseconds, microseconds or nanoseconds, a bare date); or parts —
year, month, day plus a clock or hour, minute, second — under English or
Finnish names (`Vuosi`, `Kuukausi`, `Päivä`, `Aika`, …); or none.
`?inspect=1` returns the proposal with its confidence, the columns and a
sample, and creates nothing. The import takes the plan back as
`?time=<json>` (`{"mode":"auto"}` is the proposal; also
`{"mode":"column","column":"ts"}`, `{"mode":"parts","parts":{…}}`,
`{"mode":"none"}`), `?tz=local|utc|+03:00` for stamps without an offset,
`?calendar=1` to keep an ISO `time` column for calendar features, and
`?clock=time|count` for a new model. The columns the plan consumes are
dropped, so a year never becomes a feature.

Importing creates or changes a model, so it needs an administrator, an
`llm_` scratch model, or an ingest key; the model belongs to the
organisation.

## Analysing a file

`POST /api/analyze` sends a CSV, JSON or JSONL file (or names one in the
folder with `?file=`) and gets its anomalies without keeping a model. A
child process (`anomaly analyze-job`) imports the rows, opens every forest
version's window to the whole file, trains the autoencoder (64-16-64),
fine-tunes every margin to flag 1 % of the file, scans it and writes the
result to the organisation's folder:

```text
curl --data-binary @week.csv "https://host/api/analyze?name=week%2036&wait=30"
{ "status": "success", "state": "done", "task_id": "…", "task_url": "/api/org/tasks/…",
  "rows": 10080, "anomalies": 143, "target_rate": 0.01, "votes": 1,
  "model_versions": ["short_term", …, "autoencoder"], "margins": { … },
  "separation": …, "stands_apart_rows": …, "reading": "…",
  "file": { "name": "week_36-….json", "size": …, "url": "/api/org/files/…",
            "download_url": "/api/org/files/…?org=…&exp=…&sig=…", "expires": … },
  "inline": true,
  "points": [ { "index": 411, "timestamp": …, "score": -0.113, "votes": 4,
                "versions": ["short_term", "daily", "weekly", "seasonal"],
                "contributions": [ { "feature": "rh", "share": 0.6, "value": 47.9, "expected": 48.4 }, … ],
                "values": { … } }, … ] }
```

- Up to 10 000 points come inline; the full result is always in the
  folder, and `download_url` opens it without sign-in until `expires`
  (seven days).
- Each version flags 1 % of the file on its own, so the union is above 1 %;
  `votes=2` keeps the points two or more versions agree on.
- `separation` measures whether some block of rows stands apart from the
  rest (the largest ratio between the range guard's `j`-th and `2j`-th
  worst rows; `stands_apart_rows` is that `j`), and `reading` says in a
  sentence whether a block stands apart (`separation` ≥ 3) or the flagged
  rows are the file's tail.
- The call waits `wait` seconds (default 10, at most 60). A job still
  running answers 202 with `state` `queued` or `running`, and
  `GET /api/org/tasks/<id>` gives the same answer once it is done. A job
  that fails (nothing parses, fewer than ten rows) answers 400 while the
  call waits, and `state: "failed"` with a `message` afterwards.
- Members see their organisation's tasks; admins delete them.

## The organisation's folder

Each organisation has a folder, `<store>/orgs/<org>/files`.
`GET /api/org/files` lists it (`name`, `size`, `modified`, `url`) and
`GET /api/org/files/<name>` downloads a file, for any member.
`POST /api/org/files/<name>/link?ttl=<seconds>` makes a pre-authenticated
link (default seven days, at most thirty): the file's URL with `org`, `exp`
and an HMAC-SHA256 signature over them, keyed by `orgs/link.secret`; a
tampered or expired link is a 403. Admins delete files. Names are
`[A-Za-z0-9._-]`, no leading dot, at most 128 characters.

## Data sources

A source fetches a public feed on a schedule into a model. It is kept at
`<store>/orgs/<org>/sources/<id>.json`:

```json
{ "id": "3f9a1c0b7e2d", "name": "Helsinki weather", "kind": "wfs",
  "url": "https://opendata.fmi.fi/wfs",
  "query": "fmi::observations::weather::simple",
  "params": { "place": "Helsinki", "timestep": "60" },
  "mode": "stored", "features": ["t2m", "ws_10min", "rh", "p_sea"],
  "categorical": [], "time_field": "",
  "model": "helsinki_weather", "interval_minutes": 10, "history_hours": 168,
  "calendar": true, "enabled": true, "allow_future": false, "finetune_rate": 0.01,
  "first_time": 1788670800, "last_time": 1788757200,
  "last_run": 1788757260, "last_status": "ok", "last_error": "",
  "last_rows": 1, "runs": 144, "total_rows": 168 }
```

Kinds:

- **`wfs`, `mode: "stored"`**: an OGC WFS 2.0 stored query. The `::simple`
  family answers one `(location, time, parameter, value)` per member, which
  is pivoted into one record per location and time. A run asks for the
  window it has not fetched, one day per request.
- **`wfs`, `mode: "type"`**: a feature type (GeoServer, MapServer). A run
  fetches it whole — at most `params.count` features (default 1 000),
  `bbox`, `cql_filter` and `sortBy` passed through, WGS 84 latitude-first —
  and makes one record per feature: simple properties as numbers or text,
  nested ones flattened, `NaN` dropped, `gml_id`, and `lat` / `lon` from the
  geometry's first coordinate.
- **`csv`**: a URL answering a CSV file, read by the import parser.
- **`http`**: a URL answering JSON, with a `method` (GET, POST or PUT),
  `headers`, a `body` for POST, and a `path` to the records (`data.items`,
  `stations.0.values`; empty for the whole answer). An array gives a record
  per element, an object one record; nested objects are flattened, numbers
  and booleans are numbers, short strings are text, arrays and nulls are
  left out. A header that carries a credential (`Authorization`, `Cookie`,
  or a name containing key, token, secret or password) is shown masked, and
  the mask sent back in a `PUT` keeps the stored value.

The clock of a feature type, CSV or JSON record is `time_field`: a named
column, `""` for the first that reads as a date, or `none` to stamp every
record with the fetch time (a snapshot series). Each run keeps only records
newer than what was seen, no older than `history_hours` on the first run
(168 by default), and not dated after the fetch time unless `allow_future`
is true. Columns named in `features` are kept (an empty list keeps every
column but `gml_id`); those in `categorical` are stored as text, so a
station or a coordinate becomes a one-hot identity.

The first run that trains the model fine-tunes it to `finetune_rate` of the
ring (0 keeps the defaults) and sets the forecast version's season from the
points' step (144 rows for ten minutes, 24 for an hour, 7 for a day). Runs
are imported as a file is. `POST /api/org/sources/<id>/run` runs a source
now; `?backfill_hours=N` reaches N hours back before `first_time`. Changing
`url`, `query` or `params` restarts the span from `history_hours` back.

`POST /api/org/sources/catalog {"url": …}` lists a WFS service's feature
types (`GetCapabilities`) and stored queries (`DescribeStoredQueries`).
`POST /api/org/sources/preview {"url", "query", "mode", "params", "hours",
"time_field"}` fetches recent data and answers with the columns it would
give (`name`, `kind` — `number`, `text`, `time`, `mixed` — `count`,
`distinct`, sample `values`, `min`, `max`, `last`) and sample rows.

The scheduler is one thread started by `serve`. It wakes every 15 s, runs
every enabled source whose `interval_minutes` have passed, and holds the
service lock only while it writes the store. A failed fetch sets
`last_status: "error"` and `last_error`, and is retried at the next
interval. `[sources] enabled = false` or `ANOMALY_SOURCES=0` turns the
scheduler off; sources then run only by hand. Members list and read
sources; creating, changing, deleting, running, the catalogue and the
preview are an administrator's. A model a source creates belongs to the
source's organisation.

## MCP: the service for an agent

`/mcp` is the same service for a language model: Model Context Protocol
over Streamable HTTP, built on the standard library's `mcp_server`,
`mcp_http` and `mcp_auth`. Every tool is a view of an API route, and every
call runs as the signed-in user, inside their organisation, with their
role.

```sh
claude mcp add --transport http anomaly https://anomaly.example.com/mcp
```

In `oidc` mode an unauthenticated call gets `401` with
`WWW-Authenticate: Bearer resource_metadata=".../.well-known/oauth-protected-resource/mcp"`,
and an MCP client that speaks OAuth signs the person in against the same
identity provider as the dashboard (the registration needs the client's
redirect URI and the `/mcp` resource: see [sign-in.md](sign-in.md)). A
machine uses an API key (`X-API-Key: anok_…`). In `simple` mode every call
is an administrator's. Behind a proxy that rewrites `Host`, set
`service.public_url`.

`tools/list` shows only the tools the caller may use; another tool is
unknown, not forbidden. A visible tool that refuses something says why.

| Tool | Who | What |
| --- | --- | --- |
| `whoami` | every member | organisation, role, and what the role allows |
| `list_models` | every member | every model: columns watched, points seen, last training, versions (`detail: true` for column names and margins) |
| `describe_model` | every member | how a model is built and which fields `edit_model` changes |
| `anomalies` | every member | the newest flagged points of a window with the features blamed |
| `anomaly_summary` | every member | a window in one screen: counts, rate, per-version counts, worst point, events, timeline, most-blamed features, warnings |
| `points`, `point` | every member | the stored rows of a window; one row in full |
| `calibration` | every member | how each margin sits against a window |
| `score_point` | every member | the verdict for a hypothetical point, not stored |
| `analyze_data` | every member | a one-off analysis of a file (CSV text, rows, or a folder file name) |
| `list_tasks`, `task`, `list_files` | every member | background jobs and the folder |
| `fork_model` | every member | a new model trained on a slice of another's history; `llm_…` is scratch |
| `labels` | every member | the labels on a model's rows |
| `label_anomaly` | member on `llm_…`, admin on any | label a flagged row `false_positive`, `confirmed` or `none` |
| `forecast`, `forecast_backtest` | every member | the forecast version's next values; how good its forecasts have been |
| `audit` | every member | who set which margin to what, when |
| `sources`, `source` | every member (not an ingest key) | data sources; credential headers masked |
| `retrain`, `train_autoencoder`, `train_forecast`, `finetune`, `edit_model`, `reset_model`, `delete_model` | member on `llm_…`, admin on any | the model's lifecycle; destructive ones need `confirm: true` |
| `ingest_point`, `forecast_point`, `import_data` | ingest key, admin | send a point; send a point and get the forecast; load a file |
| `claim_model`, `org_users`, `set_role`, `org_keys` | admin | ownership, members, roles, the key list |
| `create_source`, `update_source`, `delete_source`, `run_source`, `source_catalog`, `source_preview` | admin | data sources |

API keys are listed but never created or revoked through MCP: a key's
secret appears once, and a conversation is not where it should land.

Answers are shaped for a reader: stamps are ISO-8601 UTC (or the point's
ordinal on a count clock), readings have four significant digits, margins
are never rounded, and a row is `{ index, time, values: {…} }`. A window is
`from` / `to`, or `last` in seconds or `90s` / `15m` / `24h` / `7d` / `2w`,
or `"all"`; `finetune` also takes `"own"`. `anomalies` and
`anomaly_summary` take `min_votes`. Consecutive anomalous rows are one
event: each row in `anomalies` carries its `event` number and
`anomaly_summary` lists the newest ten events. A model may be named by its
`alias`. `describe_model` abbreviates categorical columns with more than
twelve levels and long feature orders, and names the columns that are
`left_out`. `anomaly_summary`, `calibration`,
`analyze_data` and `forecast_backtest` add one-word readings and warnings
(no row flagged, a version flagging a tenth of the window, a window whose
rows all share one timestamp, a forecast with no skill over persistence).

## Dashboard

Plain HTML, CSS and JavaScript served from the web root (no CDN, no build
step); `static/auth.js` signs in with PKCE in the browser.

| Page | What it does |
| --- | --- |
| `/`, `/modelmanager.html` | list models; train, fine-tune, reset, delete, export; per model: toggle versions, edit margins with a live *flags in window* column from the calibration, preview and apply a fine-tune, train the autoencoder and the forecast version, edit the schedule, or edit the whole editable metadata as a form or raw JSON |
| `/modeltrainer.html` | import a file of history (inspect first, confirm or change where the time is); feed points one at a time or in bulk; force a train |
| `/visualize.html` | plot a feature's stored points with the forecast and its 80 % / 95 % bands; zoom; forecast from an earlier row (`?origin=<row>`) |
| `/anomalies.html` | scan stored history: score timeline, which version flagged when, a feature's trace, a table of the features that broke with their expected values; zoom; click a point for its record; export |
| `/sources.html` | data sources: add one from a WFS catalogue, preview, choose columns; each run's outcome |
| `/admin.html` | the organisation's members, roles, API keys and model ownership; the owner tenant approves organisations |
