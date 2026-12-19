# Heavy fmodel probes

Programs whose F equations prove, but too slowly for the certify corpus
that `tools/ncore/fmodel.sh` and CI check by default. They keep the proof
covering their shape, and run on demand:

```sh
FMODEL_FILES=tools/ncore/fmodel_heavy/literal_in_a_branch_before_a_self_call.nu bash tools/ncore/fmodel.sh
```

| probe | shape | cost |
|---|---|---|
| `literal_in_a_branch_before_a_self_call.nu` | a literal bound in a branch of a function that calls itself | about 820 s and 6.9 GB |
