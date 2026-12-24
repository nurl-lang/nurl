// inout_vec_of_values_with_no_copy_handed_to_a_sink_and_made_anew_runs_clean: `@ renew inout ( Vec D ) z → v { ( eat z ) = z ( mk ) }`, D with a `% Drop` and no copy; the caller reads its Vec afterwards
// Guard: the Vec is emptied in the caller's place, whatever its elements are; tools/ncore took it for moved and refused the read.
// map: §7.6 | A1 | runs-clean | - | AGORA-1525: an owner of a buffer has an empty value whether or not it can be copied
// check: default-build (a stop at run time is an exit of 134)
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: D { i n }

% Drop D { @ drop D d → v { ( nurl_print `d` ) ( nurl_println_int . d n ) } }

@ mk → ( Vec D ) { ^ { : ( Vec D ) v ( vec_new [D] ) ( vec_push [D] v @ D { 1 } ) v } }

@ eat sink ( Vec D ) a → v {}

@ renew inout ( Vec D ) z → v { ( eat z ) = z ( mk ) }

@ half inout ( Vec D ) z i c → v { ? == c 1 { ( eat z ) = z ( mk ) } {} }

@ main → i {
    : ~ ( Vec D ) a ( mk )
    ( renew a )
    ( nurl_println_int ( vec_len [D] a ) )
    ( half a 1 )
    ( half a 0 )
    ( nurl_println_int ( vec_len [D] a ) )
    ^ 0
}
