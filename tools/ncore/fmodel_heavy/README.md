# Heavy fmodel probes

Programs whose F equations prove, but too slowly for the certify corpus that `tools/ncore/fmodel.sh` and CI check by default. They are kept here so the proof keeps covering their shape, and are run on demand:

```sh
FMODEL_FILES=tools/ncore/fmodel_heavy/literal_in_a_branch_before_a_self_call.nu bash tools/ncore/fmodel.sh
```

| probe | shape | cost (2026-12-17) |
|---|---|---|
| `literal_in_a_branch_before_a_self_call.nu` | a literal bound in a branch of a function that calls itself (AGORA-1296, #2986) | 817 s, 6.9 GB |
