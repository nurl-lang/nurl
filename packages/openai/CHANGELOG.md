# Changelog

All notable changes to this package are documented here.

## [0.1.0] — unreleased

Requires NURL 0.96.0.

### Added

- First release: a client for OpenAI-compatible chat APIs — chat
  completions with tool calling, streaming (server-sent events assembled
  back into the shape of a whole reply; a server that answers a stream
  request with whole JSON is read as one piece), the model list, errors
  that carry the server's own message, and requests sent again after a
  passing failure — no connection, 408, 429, 5xx — as OpenAI's own SDKs
  do (AGORA-1113).
