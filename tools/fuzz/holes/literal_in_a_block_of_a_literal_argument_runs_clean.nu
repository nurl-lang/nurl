// literal_in_a_block_of_a_literal_argument_runs_clean: `( size @ S { { : R c @ R { ( mk ) 1 } c } 1 } )`: what the inner literal was made of was released by c and again by the call, which took it for a field of its argument.
// map: §7.6 | A2 | runs-clean | - | AGORA-1809
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: R { String v i t }

: S { R c i k }

@ ms → String { ^ ( string_from `a text long enough to be on the heap` ) }

@ size S m → i { ^ ( string_len . . m c v ) }

@ keep S m → S { ^ m }

@ main → i {
    ( nurl_println_int ( size @ S { { : R c @ R { ( ms ) 1 } c } 1 } ) )
    : S s ( keep @ S { { : R c @ R { ( ms ) 1 } c } 1 } )
    ( nurl_println ( string_data . . s c v ) )
    ( nurl_println_int ( size @ S { ? == ( string_len . . s c v ) 1 { : R c @ R { ( ms ) 1 } c } @ R { ( ms ) 2 } 1 } ) )
    ^ 0
}
