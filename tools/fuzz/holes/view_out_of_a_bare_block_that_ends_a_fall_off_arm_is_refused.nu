// view_out_of_a_bare_block_that_ends_a_fall_off_arm_is_refused: the core IR threw the block's value away, and the engine never saw what went back.
// map: §2.3 | A2 | rejected | - | AGORA-1846: a block that ends the block it stands in gives its value a temporary
$ `stdlib/core/string.nu`

: W { s v i k }

@ mk → String { ^ ( string_from `text of its own` ) }

@ vw String z → W { ^ @ W { ( string_data z ) 1 } }

@ g s nm b c → W { ? c { { : String a ( mk ) ( vw a ) } } { @ W { nm 2 } } }

@ main → i { ( nurl_println . ( g `outer` T ) v ) ^ 0 }
