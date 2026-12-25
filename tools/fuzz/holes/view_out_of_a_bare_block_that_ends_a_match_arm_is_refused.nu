// view_out_of_a_bare_block_that_ends_a_match_arm_is_refused: the same in a `??` whose value a body falls off with.
// map: §2.3 | A2 | rejected | - | AGORA-1846
$ `stdlib/core/string.nu`

: W { s v i k }

@ mk → String { ^ ( string_from `text of its own` ) }

@ vw String z → W { ^ @ W { ( string_data z ) 1 } }

@ g s nm ? i q → W { ?? q { T e → { { : String a ( mk ) ( vw a ) } } F → { @ W { nm 2 } } } }

@ main → i { ( nurl_println . ( g `outer` @ ?i { T 1 } ) v ) ^ 0 }
