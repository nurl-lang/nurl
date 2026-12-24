### Fixed

- **A struct's texts outlive the destructors of the fields that view them**
  (AGORA-1535). `: L { String buf Tk t }`, `t` viewing `buf` and `Tk` with a
  `% Drop` that reads the view, freed `buf` first: use after free in safe
  code. A field that runs no code of the program's own is released after
  the last field whose destructor may read a view, whatever the order they
  are declared in, and so are a variant's payloads. The destructors run in the
  order they always did.
- **A destructor never reads a part of its own value that is gone**
  (AGORA-1535, AGORA-1665). Where the viewed field has a destructor too, where
  a later closure field captured the viewer, where a trait object boxes it,
  where an element of a `Vec` views another element, or where a `~` loop hands
  the viewed part of its element on, the view was read after what it points
  into had been released. It is refused where the value gains the view or
  loses the part, with the way out in the message. Migration: declare the
  viewed field after the one that views it, or hold a copy.
- **An element with a destructor is not taken out of a `Vec` through
  `vec_get`** (AGORA-1489). `?? ( vec_get [H] v 0 ) { T x → ( eat x ) … }`, `H`
  with a `% Drop`, left zeros in the slot, and the `Vec` ran the destructor on
  them: once more than values were made. Such an element is lent, as a `~`
  loop's is. **Break:** handing it to a `sink`, back to the caller, or into a
  returned literal is refused. Migration: `vec_remove` or `vec_pop`.
- **A parameter's destructor is seen when a closure took the parameter over and
  did not run** (AGORA-1575). The function releases the parameter at its exit,
  and its summary said nothing of what the destructor changes: a view the
  caller held into a shared payload was read after it was freed. It is refused,
  as with a `sink` parameter.
- **A `% Drop` for a type of the standard library is refused** (AGORA-1463).
  `% Drop String { … }` ran in place of the library's release, for every
  `String` of the program, and each one leaked. **Break:** put the value in a
  struct of your own and give that one the `% Drop`; the library's release of
  the field runs after it.
