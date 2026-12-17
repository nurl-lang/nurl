### Performance

- **nurlc: a binding given a call's value again and again grows its lend pairs in place** (AGORA-1330). A binding keeps what its value may be a lend of as two `\n`-separated lists: the calls (`__pljk`) and their arguments' roots (`__pljr`), one pair a line. At an `=` that keeps the old pairs (the value handed to the call itself, `= a ( f a )`, or an `=` in an arm or a loop body), `mem_note_assign_lend` zipped the two lists into one, added the new pairs, unzipped them, and set both lists anew. The zip and unzip copied the rest of each list at every line, and each new list was interned for the rest of the compile. That is O(n²) per statement, O(n³) per function, and O(n²) in memory. A function of 4 000 `= a ( sK a )` took 46 s and 167 MB.

  The new pairs are now checked against the lists where they are, and appended to both in place (`nurl_sym_append_line`), wherever in the scopes the lists live. This applies when the lists are in the form the zip and unzip give back unchanged: keys not empty, no tab, no trailing line break, as many lines of keys as of roots. Lists in any other form take the old path, so the lists, and the output, are the same.

  4 000 such statements: 46 s → 1.1 s and 167 MB → 63 MB. 8 000: 2.3 s; instructions grow ×2.2 per doubling. With two arguments per call, 2 000 statements: 6.1 s → 0.76 s.

  The output is byte-identical over the corpus, and the bootstrap reaches its fixed point. The unsafe-function count does not grow (753): `nurl_sym_append_line` is new, and `__clo_node_new`, which writes no global since AGORA-1268, is safe now.
