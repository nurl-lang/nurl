// slice_returned_past_a_destructor_that_panics_runs_clean: `^ [String | …]` with a local whose destructor panics on the way out, under a `recover`: the slice is released
// main ec5b67431: it leaked.
// map: §7.4 | A2 | runs-clean | - | AGORA-1776 (its slice half), AGORA-1512: an owned slice returned past a destructor that panics
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

: B { i n }

% Drop B { @ drop B b → v { ( panic `stop` ) } }

@ mk → String { ^ ( string_from `text` ) }

@ f → [String { : B b @ B { 1 } ^ [String | ( mk ) ( mk )] }
@ main → i { ?? ( recover \ → v { : [String d ( f ) } ) { T _ → {} F e → {} } ^ 0 }
