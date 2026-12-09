// inout_struct_beside_a_field_the_call_replaces: the control of inout_struct_beside_a_field_the_call_leaves_alone_runs_clean - the callee gives the field handed beside the struct a new value, which releases the String the other argument still reads.
// map: §2.4 | A2 | rejected | - | AGORA-877: an `inout` argument's changes, by path - control
$ `stdlib/core/string.nu`

: Buf { String s i n }
: M { Buf xd Buf yd i tag }

@ mk s t → Buf { ^ @ Buf { ( string_from t ) 1 } }

@ mv_bad inout M m Buf x → i {
    = . m xd ( mk `a new string long enough to live on the heap` )
    ^ ( string_len . x s )
}

@ main → i {
    : ~ M m @ M { ( mk `a string long enough to live on the heap, for sure` ) ( mk `another` ) 0 }
    : i a ( mv_bad m . m xd )
    ( nurl_println ( nurl_str_int a ) )
    ^ 0
}
