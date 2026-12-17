### Added

- **`tools/ncore/fmodel_heavy/`: probes whose F equations prove, but too slowly for the certify corpus** (AGORA-1296). The first one is `literal_in_a_branch_before_a_self_call.nu`, a literal bound in a branch of a function that calls itself (#2986): 817 s and 6.9 GB. It is run on demand with `FMODEL_FILES`; the README lists each probe's cost.
