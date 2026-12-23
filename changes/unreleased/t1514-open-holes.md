### Changed

- **`docs/LIMITATIONS.md` lists every soundness hole known open** (AGORA-1514). It named one; 49 reproduce, each with how to stay clear of it. Each listed hole now has a program beside its note (`tools/fuzz/holes/open/t<N>.nu`), and CI runs them (`tools/fuzz/holes/open_check.sh`): a change that closes a hole and leaves it listed fails.
