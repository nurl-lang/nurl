### Changed

- **`docs/LIMITATIONS.md` lists every soundness hole known open** (AGORA-1514). It named one. Each entry says how to stay clear of the hole. A program stands beside each note (`tools/fuzz/holes/open/t<N>.nu`), and CI runs them (`tools/fuzz/holes/open_check.sh`): a change that closes a hole and leaves it listed fails.
