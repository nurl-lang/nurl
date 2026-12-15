# Changelog

All notable changes to `ukcloud` are documented here.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.1.0] — 2026-12-15

### Added

- First version (AGORA-1247): `push`, `deploy` (`--port`, `--env`,
  `--memory`, guest arguments after `--`, `--wait` / `--timeout`),
  `logs`, `ls`, `rm`, `rmi`.
- Volumes (AGORA-1275): `volume create NAME --size MB`, `volume ls`,
  `volume rm NAME`, `volume import NAME DIR` (a one-off guest with the
  volume attached copies DIR in; the guest formats a blank volume ext4),
  and `deploy --volume NAME:/PATH[:ro]`.
