### Performance

- **A growing graph of `Rc` values is no longer walked again and again by
  the cycle collector** (AGORA-1787). A collection started every 4 096 roots
  walked everything that those roots reached, however much that was, so
  building a graph took time that grew with the square of its size. The next
  collection now waits for at least as many roots as the last one walked
  handles to values that live on. A list of 800 000 small nodes under one
  root is built in 0.6 s instead of 11 s, and the peak memory of a program
  that makes only cyclic garbage is as before.
