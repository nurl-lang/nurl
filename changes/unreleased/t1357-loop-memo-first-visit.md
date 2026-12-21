### Performance

- **n loops in one function compile in linear memory** (AGORA-1357). The
  ownership engine's loop memo interned the whole engine state as a key,
  and the states the loop left and settled on as values, at every loop
  it met — also at a loop outside every other loop's rounds, which is met
  once and can never hit. With each loop after a new variable the store
  kept O(n · variables) words for the rest of the function. Such a loop
  now gets no key the first time it is met; it keys as before if a way
  out runs it again. Output is byte-identical. One function with n
  top-level loops, each after a new variable: peak RSS 91 / 307 / 1 140 MB
  → 24 / 42 / 77 MB and 0.28 / 0.83 / 2.77 s → 0.17 / 0.39 / 1.02 s at
  n = 4 000 / 8 000 / 16 000 — the same as n `if` statements.
