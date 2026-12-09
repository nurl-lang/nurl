### Added

- **Phase D ties a call's temporary to its core variable** (AGORA-1195). nurlc's `--slot-names` noted only named bindings and parameters (`; nurl.slot %rN name line`). The slot of a call's result held in a temporary was tied to no variable: `tv_slot_maps` numbered it past the term's `nvars`. A body that makes one in an `if` arm (`temporary_dropped_in_an_if_arm`) then stopped with "variable N is bound to a new value no slot of the graph makes".
  - Under `--slot-names`, nurlc now also builds the core IR beside the code, so it knows each temporary's id. After a call bound to one it notes `; nurl.slot %rN #<id> <line>`. A temporary has no name, and one line can hold several, so its id is the key, not its line. The generated code is unchanged: over the 86 certify programs, the IR with comments stripped is byte-identical.
  - tv now keys a register's own slot as `r%rN`, and `__tv_key_var` resolves `#<id>` to the core temporary of that id and line (`__tv_core_tmp_of`).
  - Over the certify corpus, embedded functions go from 34 to 35 (`temporary_dropped_in_an_if_arm`'s main), and no program's verdict or claims change.
  - nurl-cert_test.sh checks two String temporaries on one line, mapped to A2's variables below `nvars`.
  - Still open: the corpus's other "no slot of the graph makes" functions have other causes. A temporary of A2's own translation is not in the core IR (`chan_int_sent_and_received`). Raw runtime text needs the model decision this task names (`raw_strings_*`, `runtime_*`).
