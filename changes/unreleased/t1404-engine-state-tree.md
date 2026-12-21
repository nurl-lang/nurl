### Performance

- **A function's branches, loops and ways out no longer cost the
  ownership engine a word per variable each** (AGORA-1404, AGORA-1401).
  The engine kept a state as one word per variable up to the highest one
  given a value: every `if`, `??` arm and loop round copied it, every
  join compared it word by word, and every way out of the function
  walked it to find what to drop. n
  variables and n branches cost O(n²). A state's values are now a
  persistent tree (64 words a node, shared between the states copied from
  it until one of them changes it): a copy costs no word per variable, a
  join walks only the nodes the two paths do not share, and a walk over
  the values passes a node of empty ones in one step. (A way out still
  keeps a word per parameter, which the function's summary reads.)
  Output is byte-identical over the whole tree. nurlc instructions at n = 4 000 /
  16 000: n variables each followed by an `if` 1.09 / 6.27 G → 0.97 /
  3.90 G; the same with loops 1.43 / 11.51 G → 1.00 / 4.03 G; an n-arm
  match whose arms each bind and return 0.99 / 8.13 G → 0.68 / 2.95 G —
  each of these shapes now grows linearly. Self-compile: 26.414 → 26.393 G instructions,
  allocations and peak RSS unchanged.
