### Performance

- **The compiler holds less memory.** An edge of the graph that follows where
  an owner may go takes half the room where it carries no condition, as most
  do, and a node a word less: 2 % less memory at the peak on the compiler
  itself and on the larger packages, with the same output.
- **What a function drops is closed over its calls by what changed.** After the
  first round only the calls whose callee's summary grew are asked again: up to
  1 % fewer instructions a compile.
