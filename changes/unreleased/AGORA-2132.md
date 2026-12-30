### Performance

- **A method of a `%Trait` object is called by name where the program makes objects
  of four types at most** (AGORA-2132). A program that is compiled whole compares the
  object's vtable with the few there are; it loads nothing between the object and
  the jump, and the method may be inlined. `bench/dynamic_method_mix` takes 0.86 of
  the time.
