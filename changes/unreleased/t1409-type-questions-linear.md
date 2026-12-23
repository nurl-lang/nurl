### Performance

- **Deeply nested types and wide enums compile in linear time** (AGORA-1432,
  AGORA-1409). What the compiler asks about a type (does dropping it run code,
  does it hold a view, an `Rc`, a closure) was answered by walking everything it
  holds, again at each level, and a `??` over a large enum read the whole
  variant list at every arm. 1,000 structs nested around a `String` took 7.1
  billion instructions to compile and take 0.26 billion; 800 nested through
  `Vec`s, each with a function, took 41 billion and take 0.6. A match of 16,000
  arms takes 9 % fewer, a large program 1.5 % fewer. Programs compile to the
  same code.
