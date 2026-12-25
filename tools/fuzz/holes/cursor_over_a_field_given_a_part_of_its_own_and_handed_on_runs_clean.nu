// cursor_over_a_field_given_a_part_of_its_own_and_handed_on_runs_clean: `: ~ K k . h k  = . k a ( tx 3 )  ( eat k )`: `k` is told from the field by the first pointer it owns, and the store had changed that. The rest of the struct was released with `k` and with `h`.
// Given to a `sink`, a push, a literal, a store, a second name and `^`; of a field, a nested one, a local whole, an `inout` parameter's field; the part given on one run only, and one that is not the first.
// map: §2.2, §7.6 | A2 | runs-clean | - | AGORA-1692
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: K { String a String b i n }

: H { i i K k }

: G { i j H h }

@ tx i n → String { ^ ( string_from ( nurl_str_cat `a text long enough for the heap ` ( nurl_str_int n ) ) ) }

@ mk i n → K { ^ @ K { ( tx n ) ( tx + n 1 ) n } }

@ is String s i n → v {
    ? == 0 ( nurl_str_eq ( string_data s ) ( nurl_str_cat `a text long enough for the heap ` ( nurl_str_int n ) ) ) { ( nurl_eprintln ( nurl_str_cat `probe check failed: not text ` ( nurl_str_int n ) ) ) } {}
}

@ holds K k i a i b → v { ( is . k a a ) ( is . k b b ) }

@ eat sink K x i a i b → v { ( holds x a b ) }

@ keep K x inout ( Vec K ) w → v { ( vec_push [K] w x ) }

@ to_a_sink b c → v {
    : ~ H h @ H { 1 ( mk 10 ) }
    : ~ K k . h k
    ? c { = . k a ( tx 20 ) } {}
    ( eat k ? c 20 10 11 )
    = . h k ( mk 30 )
    ( holds . h k 30 31 )
}

@ second_part → v {
    : ~ G g @ G { 1 @ H { 1 ( mk 10 ) } }
    : ~ K k . . g h k
    = . k b ( tx 21 )
    : K m k
    ( holds m 10 21 )
    = . . g h k ( mk 30 )
    ( holds . . g h k 30 31 )
}

@ to_a_vec inout H h → v {
    : ~ K k . h k
    = . k b ( tx 21 )
    : ~ ( Vec K ) w ( vec_new [K] )
    ( keep k w )
    ( holds ( vec_at [K] w 0 ) 10 21 )
}

@ whole b c → v {
    : ~ K q ( mk 10 )
    : ~ K k q
    ? c { = . k a ( tx 20 ) } {}
    : ~ ( Vec K ) w ( vec_new [K] )
    ( vec_push [K] w k )
    ( holds ( vec_at [K] w 0 ) ? c 20 10 11 )
}

@ into_a_literal → v {
    : ~ K q ( mk 10 )
    : ~ K k q
    = . k a ( tx 20 )
    : ~ H m @ H { 2 k }
    ( holds . m k 20 11 )
    : ~ K r ( mk 40 )
    : ~ K l r
    = . l a ( tx 50 )
    = . m k l
    ( holds . m k 50 41 )
}

@ back b c → K {
    : ~ H h @ H { 1 ( mk 10 ) }
    : ~ K k . h k
    ? c { = . k a ( tx 20 ) } {}
    ^ k
}

@ back_in_a_literal H y → H {
    : ~ K k . y k
    = . k b ( tx 21 )
    ^ @ H { 2 k }
}

@ element → K {
    : ~ ( Vec K ) v ( vec_new [K] )
    ( vec_push [K] v ( mk 10 ) )
    : ~ K k ( vec_at [K] v 0 )
    = . k a ( tx 20 )
    ^ k
}

@ main → i {
    ( to_a_sink T ) ( to_a_sink F )
    ( second_part )
    : ~ H h @ H { 1 ( mk 10 ) }
    ( to_a_vec h )
    ( holds . h k 10 11 )
    ( whole T ) ( whole F )
    ( into_a_literal )
    : K x ( back T ) ( holds x 20 11 )
    : K y ( back F ) ( holds y 10 11 )
    : H z ( back_in_a_literal h ) ( holds . z k 10 21 )
    ( holds . h k 10 11 )
    : K e ( element ) ( holds e 20 11 )
    ^ 0
}
