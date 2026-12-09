// inout_struct_beside_a_field_the_call_leaves_alone_runs_clean: a struct handed `inout` to a callee that writes only a number field of it, beside one of its other fields read for the call (`( mv m . m xd )`). The call ends nothing the field holds; the ownership engine (mode B) and the reference checker refused it as if the call changed all of `m`.
// map: §2.4 | A2 | runs-clean | - | AGORA-877: an `inout` argument's changes, by path
$ `stdlib/core/string.nu`

: Buf { String s i n }
: M { Buf xd Buf yd i tag }

@ mk s t → Buf { ^ @ Buf { ( string_from t ) 1 } }

@ mv inout M m Buf x → i {
    = . m tag + ( string_len . x s ) . x n
    ^ . m tag
}

@ main → i {
    : ~ M m @ M { ( mk `a string long enough to live on the heap, for sure` ) ( mk `another` ) 0 }
    : i a ( mv m . m xd )
    : i b ( mv m . m yd )
    ( nurl_println ( nurl_str_int + a b ) )
    ( nurl_println ( string_data . . m xd s ) )
    ^ 0
}
