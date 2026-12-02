### Added

- **Each bundle's drop graphs are read through a slot map toward A2's variable numbering, with the renaming proved harmless** (AGORA-1100, step 2b of formal D's simulation). The extractor numbers a function's slots in the order it meets them in the LLVM IR. A2 numbers its variables as the core IR does, and the D simulation relates a slot to the A2 variable of the same number (`D.Tie.FrameRel`). So a graph has to be read through a map.
  - **nurlc `--slot-names`**: each binding's and each spilled parameter's slot is named in a comment, `; nurl.slot %rN name line` or `; nurl.slot %rN name param`. The line is the one the core IR records for the binding. The comments are the only change: the code is the same, and without the flag the IR is byte-identical.
  - **certify passes the flag on the run that writes Program.ll, and so does `nurl.sh --certify` on its build**, so the binary is still compiled from the IR the drops are checked on. Other compiles are untouched.
  - **Breaking (`certify --llvm-ir`)**: IR given with `--llvm-ir` must now be built with `--slot-names`, as certify's own run is. Otherwise certify refuses it with "the LLVM IR given with --llvm-ir differs from nurlc's output". Migration: `nurl.sh --certify` does this itself. A hand-built IR adds the flag to its nurlc command (as packages/nurl-cert/tests/nurl-cert_test.sh's B.bind target-switch check now does).
  - **nurl-cert ties each slot to its core variable** (`tv_slot_maps`): an alloca through its note, an owning parameter through its name. A slot tied to no variable gets a number past the function's variables, one of its own: a register, or a note that names no single variable.
  - **Drops.lean gains `dropMaps : List D.SlotMap` and `Cert.drops_lowered`**: every checked graph, renamed by its map, runs safely and leak-free on every path to a return, and no finite execution of it fails. Lean checks only that each map is injective (`D.Lowers`). That a number below `nv` is the variable the slot stands for is nurl-cert's claim, not checked yet: the simulation (AGORA-1100 steps 2c and 3) is what will tie it to A2's frame.
  - **Breaking (bundle format)**: Drops.lean now imports `D.Rename`, which imports `D.Path`. `verify` refuses a bundle made before this change, whose Drops.lean imports `D.Path` ("Drops.lean's imports are not the template's"). Migration: certify the program again. No bundle is kept in the repository.
- **formal/D/Rename.lean** (new, `D` library):
  - An injective renaming of slots changes no run (`D.runJC_ren`, `D.runJCPre_ren`). The renamed graph's paths are the renamed paths (`D.PathIn_ren`, `D.PathPre_ren`).
  - So what `D.checkCFGs` proved holds of every renamed graph (`D.safe_ren`, `D.checkCFGs_lowered`), with no second check in the kernel.
  - `D.Lowers` checks that a map has no repeats, which makes it injective (`D.SlotMap.inj`).
  - No axiom beyond Lean's standard three, no `sorry`.

  On the certify corpus every slot the drop checker tracks carries a note (91 of 91 released slots). Kernel time and memory of whole `certify` runs are unchanged within noise, and nurlc compiles as fast as before without the flag.
