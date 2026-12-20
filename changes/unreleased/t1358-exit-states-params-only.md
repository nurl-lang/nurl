### Performance

- **A function with many ways out no longer keeps a full engine state per
  way out** (AGORA-1358). The ownership engine kept a copy of the whole
  state at every `^` and every fall-off until the function's summary was
  made, but the summary reads only the state's own words and the
  parameters' values. It now keeps only those (`st_exit_copy`), so an
  n-arm match whose arms each bind a payload and return costs memory
  linear in n. The drops at a way out (`exit_drops`) scan the variables
  the state reaches, not every variable of the function. On
  `: | E { V0 i … }` with `?? e { V0 x → { ^ + x 0 } … }`, peak memory of
  nurlc at n = 4 000 / 8 000 / 16 000 variants goes from 78 / 271 /
  1 023 MB to 17 / 27 / 46 MB, and compile time from 0.21 / 0.69 / 2.52 s
  to 0.16 / 0.49 / 1.76 s. The output is byte-identical; self-compile and
  the large examples are unchanged in time and peak memory.
