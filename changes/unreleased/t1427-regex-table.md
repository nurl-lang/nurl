### Performance

- **Regex: a search without groups goes over to a table** (AGORA-1427), a lazy DFA. After 200 positions of simulation each state of the search is worked out once, and is one load a byte from then on. Instructions for 40 000 bytes: `.*z` 8 %, `[a-z]+ [0-9]+x` 20 %, `\w+@\w+\.com` 23 %, every `[a-z]+` 42 % of what they were. Shorter texts take 2 to 6 % fewer than before, and the crossover is at about 250 bytes. The table is the call's own, at most 128 KB, and is given up where it does not pay.

### Added

- `RegexScan` in ext/regex.nu (AGORA-1427): `regex_scan` / `regex_scan_caps`, `regex_first`, `regex_next`, `regex_next_from`, `regex_groups`. The matches of a text one after another, with groups if asked for, in time linear in the text, and text after text on one table. `regex_expand_into` appends an expanded template to a String.
