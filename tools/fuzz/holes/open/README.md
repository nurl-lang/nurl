# tools/fuzz/holes/open — soundness holes known open

**One note per hole known open**, `t<N>.md` after its Agora task: one
paragraph, `**agora #N: <shape>.** <what happens>. Until the fix ships,
<how to stay clear of it>.` Beside it the hole as a safe program, `t<N>.nu`,
and further shapes of it as `t<N>_2.nu`, `t<N>_3.nu`. A program whose fault
no sanitizer sees (a destructor run twice, or on a value nobody made) says on
its first line what it should print: `// right: drop 1 | 1`.

A program that would show how to corrupt memory in a release people run may stay
in its Agora task (tagged `security`): the note then ends with "The program is
withheld until the fix ships.", and the change that closes the hole adds it as a
probe.

A PR that finds a hole it does not fix adds the files, and the PR that closes
the hole deletes them, so no two PRs edit the same file.
`open_list.py --write` turns the notes into the list in
[`docs/LIMITATIONS.md`](../../../../docs/LIMITATIONS.md) at release time
(RELEASING.md step 2), and release.yml checks the list on the tag.

## Is a hole still open?

```
tools/fuzz/holes/open_check.sh          # every program here; CI runs this
tools/fuzz/holes/open_check.sh 1503     # one task's
```

- `OPEN`: a sanitizer stops the program, or it ran to its end and printed
  something else than its `// right:` line.
- `CLOSED`: the compiler refuses it, or it runs clean and prints what is
  right. The run fails until its files are gone.
- `WITHHELD`: the note says that its program is withheld. No failure, and no
  check either: whoever closes it deletes the note.
- `UNCHECKED`: the program was not built, or did not run to its end, and no
  sanitizer said why.

[`../check.sh`](../check.sh) with no arguments does not read this directory,
and does not read `// right:`.

## Closing one

The change that closes a hole deletes its program here, and the note with the
last one, and adds a probe to `tools/fuzz/holes/` under a name that says what
broke (`lower_snake_case.nu`). Its leading comment block ends with
`// map: <rule> | <phase> | <nurlc> | - | <note>`, its row of
`formal/corpus/map.tsv`; `tools/fuzz/holes/map.py --lint` checks the line.
`check.sh` then holds it. `check.sh` compares no output, so a probe that runs
clean and whose fault was in what it printed checks that itself: it records
each event (which destructor, on which value, in what order), compares the
record with the right one, and prints `probe check failed: …` to stderr where
they differ.

## Elaborated twins

`check.sh` also runs each probe's elaborated twin (`elab.py`): its producer
form bound by `:` first, and the consumer reading the binding. A twin known to
fault is listed in [`twins.txt`](twins.txt) with its reason, and is not run.
[`lsan_strict.txt`](lsan_strict.txt) lists the probes that keep LSan's default
scan, each with its task.
