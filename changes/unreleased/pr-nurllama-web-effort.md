### Added

- **nurllama: the web chat sets the reasoning effort.** For a model whose
  template takes an effort, an Effort menu appears beside Think: Qwen4
  offers low, high and xhigh, and GLM-5.3 offers low, high and max. The
  menu applies while Think is on, and with Think off Qwen4 runs at effort
  off. The choice is kept per browser. `GET /web/models` now lists the
  default model's `efforts`, and `POST /web/chat/stream` takes an `effort`
  field.
