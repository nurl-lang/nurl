// field_replaced_in_a_copy_written_back_through_a_pointer_leaked: `: ~ RecE c . p 0  = . c r ( me 7 )  = . p 0 c`: the old value, one with a destructor and no copy, was released by nobody.
// map: §7.6 | A2 | runs-clean | - | AGORA-1749: a write-back releases what the copy's new field replaced, whatever its type
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: P { i n }

% Drop P { @ drop P e → v {} }

: E { String s P p }
: RecE { E r i k }

@ me i n → E { ^ @ E { ( string_from `on the heap, long enough to be there` ) @ P { n } } }

unsafe @ g ( Vec RecE ) a → v {
    : *RecE p ( vec_data [RecE] a )
    : ~ RecE c . p 0
    = . c r ( me 7 )
    ? > . c k 0 { = . c r ( me 8 ) } {}
    = . p 0 c
}

@ main → i {
    : ( Vec RecE ) a ( vec_new [RecE] )
    ( vec_push [RecE] a @ RecE { ( me 5 ) 1 } )
    ( g a )
    : RecE z ( vec_at [RecE] a 0 )
    ( nurl_println_int . . . z r p n )
    ^ 0
}
