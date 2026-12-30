### Changed

- `./build.sh --no-corpus` runs the checks beside the test corpus and not the corpus, and `tools/ncore/fmodel.sh` with `FMODEL_EQ=0` leaves out the equations it only reports (AGORA-2063). Both are for CI shards.
