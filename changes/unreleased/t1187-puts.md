### Added

- **libc's `puts` is a proved primitive** (AGORA-1187). It writes the text's bytes and a newline on stdout, as `nurl_println` does (`B.puts_refines`, the same model). nurl-cert and C.Elab translate the call; C.Elab has a family of its own for it.

### Fixed

- **A print's bound result is bound** (AGORA-1187). For `let X call puts …` (and `nurl_println`, `nurl_print`, `nurl_eprint`, `nurl_eprintln` and their `_int` forms) whose `X` is a number, nurl-cert now binds `X` to an untracked number after the text read. Before, the call fell back to a retry with no result, which left `X` unbound. Any other result stays unsupported. nurlc itself writes `eval call puts` and drops the result; `translate_test.sh` makes the bound form by an edit. C.Elab still refuses a bound print (stricter).

### Changed

- **BREAKING: F.model's sentence says each write completes** (AGORA-1187). The functional model's claim (en and fi) now says each write of the output is taken to complete. The runtime's printers discard what their writes answer. libc's `puts` answers `EOF` on a write error it detects, but the translation drops that answer, and output stdio buffers past the call is checked by no one. The model has no such outcome. `formal/CLAIM.md` and `docs/dev/CERTIFICATE.md` say the same. A bundle with a proved F.model issued before this change carries the old sentences, so `nurl-cert verify` now refuses it, as it refuses any claim whose sentence is not its own. Migration: certify the program again (`nurl-cert certify prog.nu --model`). No bundle in the repository has a proved F.model.
