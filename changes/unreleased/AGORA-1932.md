### Fixed

- **An argument that is a name is read when the call runs in every instance of a generic function** (AGORA-1932). `( eat x ( put x 1 ) )`, where `put` gives `x` a new value, read `x` before `put` released what it held when the instance was compiled right after another generic's: use after free in safe code. The compiler kept an answer about the first instance's text and gave it for the second's. For the same reason the module it wrote could depend on the directory the source is in.
- **A panic in an argument releases the arguments before it when it comes from a slice that the argument binds itself**, `( eat x { : [i y w  . y 9 } )`, or from a payload read by its number, `( eat x . o 1 )` (AGORA-1932). The value of `x` leaked.
- **A slice in a literal made for a call is released when the callee panics**, `( f @ O { [i | 1 2] 1 } )`, as a `String` or a `Vec` there is (AGORA-1932). It leaked.
- **A suggestion in an error names a function through its import's alias whole** (`m::name`): `( x::String s )` was answered with a call that does not compile.
