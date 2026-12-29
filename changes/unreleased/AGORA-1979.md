### Fixed

- **A field read out of the value of a block, a `?`, a `??`, a `\` or a slice's literal releases that value** (AGORA-1979). `. ? c { ( mk 1 ) } { ( mk 2 ) } n` and `. { ( mk k ) } n` leaked it, and its destructor never ran; `. ( mk k ) n` was right.
- **A block that ends in a slice's literal gives a value of its own** (AGORA-1979). `: [i z { [i | 1 2] }`, `= z { … }` and `( len { [i | 1 2] } )` leaked the slice.
- **A call that names its arguments in another order than they are declared in leaves nothing behind** (AGORA-1979). In `( len k: 1 x: { ( mk ) } )` an argument made by a block, a `?` or a `??` leaked, and so did the environment of a closure that such a call hands back. Handed back by the call in a loop, `: H r ( same k: 1 x: ? c { a } { ( mk ) } )`, the value was released twice: use after free in safe code.
