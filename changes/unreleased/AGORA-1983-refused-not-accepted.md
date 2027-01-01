### Changed

- **nurl-cert 0.33.36 accepts no program that `nurlc` refuses** (AGORA-1983).
  `certify` said `accepted` of a program whose core IR the checker takes, though
  there was no binary. It is `unsupported` now, with `nurlc`'s error;
  `--core-only` judges the core IR alone.
