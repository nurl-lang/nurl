### Fixed

- **A `: ~` name of a value that cannot be copied borrows it** (AGORA-1503,
  AGORA-1579). `: ~ Conn c a  = c ( open )` ran the destructor of `a`'s value
  while `a` was still read, in safe code. It releases nothing of `a` now, as a
  `: ~` name of a String never did. Handed `inout` to a function that gives it
  another value, the name takes the value over at that call, and only there; a
  field of it handed so, or to `mem_replace`, does the same.
- **An enum that cannot be copied may go on under another name out of a `sink`
  parameter** (AGORA-1503). `@ f sink Msg m → i { : Msg k m  ^ ( send k ) }`
  released the enum twice, and a push of `k`, a literal with it and `^ k` were
  refused. All four hand it on, as they do a struct.
- **A second name of a name that borrows on some paths borrows there, too**
  (AGORA-1503). After `: ~ H a o  ? c { = a ( mk ) } {}  : H z a  ( eat z )`,
  `o` could be read though its destructor had run. It is refused now, as after
  `( eat a )`. So is a closure that gives `z` away, or that is handed back
  holding it: hand `z` over outside the closure.
- **`= z p` releases what `z` held where `p` is a parameter of an enum type**
  (AGORA-1503). It leaked, as did `= z ( f p )` where `f` hands its argument
  back.
- **`= z { a }` moves a `sink` parameter `a`, as `= z a` does** (AGORA-1503).
  `a` could be read after `z` had released its value.
- **What a call lends on some runs, assigned to a name, goes to no `sink`**
  (AGORA-1503). `: H b ( pick c a )  = v b  ( eat v )` released what `a` held.
  Refused, as `( eat b )` is.
- **A payload that a match takes out of a call's option is released when its arm
  panics** (AGORA-1503). `?? ( vec_pop v ) { T a → … }`, `a` an enum or a struct
  that holds a value with no copy, lost it.
- **`: ~ H v p  = v p` of a parameter that the function takes over** releases
  nothing (AGORA-1503): the assignment ran the destructor of the value it stored.
- **A field stored through a second name lets the old value go with its owner**
  (AGORA-1503). `: ~ Job j from  = . j w x`: `j` borrows, `from` may still be read,
  and what the field held is released where `from` ends. `j` took the value over
  before, and the store released it at once.
- **A closure may give away a name of a name that borrows** (AGORA-1503).
  `: ~ H v p  : H z v  : ( @ i ) g \ → i { ^ ( eat z ) }`: `z` takes the value from
  the local or the parameter `p`. With a local it was refused.
