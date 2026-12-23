### Added

- **`uc_is_upper` and `uc_is_lower`** (stdlib/std/unicat.nu, AGORA-1480): is a
  codepoint an upper-case or title-case letter (general categories Lu, Lt), a
  lower-case one (Ll)? Mistral's pre-tokenizer splits words by them.

### Performance

- **A program that imports stdlib/std/unicat.nu links in under a second, not in
  minutes** (AGORA-1513). Its tables were thousands of `vec_push` calls in one
  function, which the linker's optimiser took over three minutes for. They are
  text now, read once at start. Every program with a tokenizer gains.
