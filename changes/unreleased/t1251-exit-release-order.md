### Changed

- **A function's exit releases its owners last bound first, across kinds** (AGORA-1251, part 2). Before, nurlc released a scope's owners kind by kind: owned slices, then raw texts, then structs' owned fields, then values with a destructor. Each kind went in its own order, so a raw text bound before a `Vec` was released before it. A2 releases a scope's owners last bound first whatever their kind, so nurl-cert's embedding could not place such a function (`raw_strings_held_in_a_vec`'s main).
  - nurlc now merges the four kinds at each function exit by their slots' binding order (`mem_drop_exit_all`). The defer marks still run first. A binding handed back keeps its journal registration past the others' drops. A function whose owners are all of one kind, or one with a slot of no numbered register, releases as before.
  - The order of frees changes nothing a program computes. Destructors still run last bound first among themselves, now interleaved with the other releases by binding order.
  - `raw_strings_held_in_a_vec`'s main is now placed in its graph (`Cert.drops_embedded`, 1/1).
  - nurlc self-compile: 25,746.5M → 25,726.0M Ir (−0.08%), peak memory 185.8 → 185.7 MB. jira_manager compiled by the new nurlc runs in the same instruction count, with the same output.
