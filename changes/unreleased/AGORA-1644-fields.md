### Added

- **`nurl --certify`: a struct may hold a view beside the buffers it fills**
  (AGORA-1644). A parser with the slice it reads and the `Vec`s it writes was refused;
  the proof of the memory model now says what each field depends on, not what the whole
  struct does (`formal/A2`, re-proven). With this and six smaller shapes the checker
  now reads, packages gguf, image, ncode, pki-server, psql, redis and torchpt have
  their first certificate (nurl-cert 0.24.0).
