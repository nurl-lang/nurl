### Fixed

- **A closure that a closure hands back owns what it reads** (AGORA-1989). `: ( @ ( @ i ) ) g \ → ( @ i ) { ^ ( lens ( vec_at [String] c 0 ) ) }`: what `( g )` gave still read the element after `c` was given another, or after the function that owned `c` returned. Use after free in safe code. Where what is handed back views something the body captured, it has its own copy of it now, as a closure stored in a struct does. One over an argument of the call alone stays a closure over the caller's value, as before.

### Changed

- **Breaking: a closure may not hand back a closure that changes part of what it captured** (AGORA-1989). `g \ → ( @ v ) { ^ ( mk . c f ) }`, where what `mk` makes pushes into its argument, changed `c.f`, or read freed memory once `c.f` was given another value. It would change a copy now, so it is refused. Migration: hand the value to the outer closure as an argument, `g \ ( Vec i ) p → ( @ v ) { ^ ( mk p ) }`, `( g . c f )`, which works as before.
- **Breaking: a closure may not hand back a closure over the raw text of a `: ~` binding it captured** (AGORA-1989). `\ → ( @ i ) { : s t ( string_data . c a )  ^ \ → i { ^ ( nurl_str_len t ) } }` read freed memory once `c` was given another value; of a binding that is not `: ~` it was refused already. Migration: give the inner closure a copy with a name, `: String q ( mem_dup . c a )  ^ \ → i { ^ ( string_len q ) }`.
