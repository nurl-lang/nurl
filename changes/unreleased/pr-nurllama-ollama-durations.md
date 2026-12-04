### Added

- **nurllama: ollama's timing fields in `/api/generate` and `/api/chat`**. The final frame carries `prompt_eval_duration`, `eval_duration`, `load_duration` and `total_duration` in nanoseconds, as ollama's do; `total_duration` includes a cold request's model load. Clients that read the speed from them (the ollama CLI's `--verbose`, benchmarks written for ollama) now work against nurllama unchanged.
