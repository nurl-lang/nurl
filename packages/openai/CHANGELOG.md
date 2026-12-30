# Changelog

All notable changes to this package are documented here.

## [0.2.2] — 2026-12-30

### Performance

- **What is left of a piece of the stream is not copied for every event in it**
  (AGORA-2070): a streamed reply takes 31 % fewer instructions.

## [0.2.1] — 2026-12-23

### Performance

- **A streamed event that comes in many pieces is searched for its end once**
  (AGORA-1426), not from its start after every piece.

## [0.2.0] — 2026-12-18

Requires NURL 0.100.0.

### Added

- `openai_set_header c name value`: one more header every request
  carries from then on (a value of "" takes it away again); refused (F,
  nothing changed) for a name or value a line break would split into
  headers of their own. ncode marks its model requests with the
  `/remote` session they belong to, so the server can stop them
  (AGORA-1352). The `OpenAI` struct gains the `extra` field it is kept in.

## [0.1.1] — 2026-12-10

Requires NURL 0.100.0.

### Changed

- A request whose header the HTTP client refuses (a line break or control
  byte in a value, which would add a header of its own) fails as
  `invalid request header`, not `invalid URL`: the toolchain's `HttpErr`
  names it now (`HttpInvalidHeader`). Like an invalid URL it is not sent
  again.

## [0.1.0] — 2026-12-02

Requires NURL 0.96.0.

### Added

- First release: a client for OpenAI-compatible chat APIs — chat
  completions with tool calling, streaming (server-sent events assembled
  back into the shape of a whole reply; a server that answers a stream
  request with whole JSON is read as one piece), the model list, errors
  that carry the server's own message, and requests sent again after a
  passing failure — no connection, 408, 429, 5xx — as OpenAI's own SDKs
  do (AGORA-1113).
