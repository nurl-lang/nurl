// Test: a field read out of what a call, a `?` or a block made there: the loop over it,
// the match on it and the call that is given it have what it was read out of, and what
// that one views, until they are done. Each value says so when it goes: once, after its
// last use, whichever way is taken out.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/panic.nu`

: Leaf { i n String t }

% Drop Leaf { @ drop Leaf l → v { ( nurl_print ` ~` ) ( nurl_print_int . l n ) } }

: Tree { ( Vec Leaf ) leaves ( Vec i ) marks Leaf root }

@ leaf i n → Leaf { ^ @ Leaf { n ( string_from `a text that is long enough for the heap` ) } }

@ tree i n → Tree {
    : ~ Tree t @ Tree { ( vec_new [Leaf] ) ( vec_new [i] ) ( leaf * 10 n ) }
    ( vec_push [Leaf] . t leaves ( leaf n ) )
    ( vec_push [Leaf] . t leaves ( leaf + n 1 ) )
    ( vec_push [i] . t marks n )
    ^ t
}

// A view of a text, and what a text says of itself by its number.
: View { s text i size }

: Names { ( Vec s ) all }

: Maybe { ? s text }

: Text { String t Leaf l }

@ text i n → Text { ^ @ Text { ( string_from `a text for its reader` ) ( leaf n ) } }

@ view Text x → View { ^ @ View { ( string_data . x t ) ( string_len . x t ) } }

@ names Text x → Names { : ~ Names r @ Names { ( vec_new [s] ) } ( vec_push [s] . r all ( string_data . x t ) ) ^ r }

@ maybe Text x → Maybe { ^ @ Maybe { @ ?s { T ( string_data . x t ) } } }

@ second i a Text x → s { ^ ( string_data . x t ) }

@ line s what → v { ( nurl_println `` ) ( nurl_print what ) ( nurl_print `:` ) }

@ found i n → i { ~ l . ( tree n ) leaves { ? > . l n n { ^ . l n } {} } ^ 0 }

@ refuse i n → !i s { ^ @ !i s { F `no` } }

@ tried i n → !i s { ~ l . ( tree n ) leaves { : i k \ ( refuse . l n ) ( nurl_print_int k ) } ^ @ !i s { T 0 } }

@ shown i n → v { ?? . ( maybe ( text n ) ) text { T x → { ( nurl_print ` ` ) ( nurl_print x ) } F → {} } }

@ main → i {
    ( line `to the end` )
    ~ l . ( tree 1 ) leaves { ( nurl_print ` ` ) ( nurl_print_int . l n ) }
    ( line `numbers` )
    ~ m . ( tree 1 ) marks { ( nurl_print ` ` ) ( nurl_print_int m ) }
    ( line `break` )
    ~ l . ( tree 1 ) leaves { ( nurl_print ` ` ) ( nurl_print_int . l n ) break }
    ( line `continue` )
    ~ l . ( tree 1 ) leaves { ? == . l n 1 { continue } {} ( nurl_print ` ` ) ( nurl_print_int . l n ) }
    ( line `return` )
    : i got ( found 1 )
    ( nurl_print ` got ` ) ( nurl_print_int got )
    ( line `try` )
    ?? ( tried 1 ) { T _ → {} F e → { ( nurl_print ` ` ) ( nurl_print e ) } }
    ( line `panic` )
    : !v PanicInfo r ( recover \ → v { ~ l . ( tree 1 ) leaves { ? == . l n 2 { ( nurl_panic `stop` ) } {} } } )
    ?? r { T _ → {} F _ → { ( nurl_print ` recovered` ) } }
    ( line `each round its own` )
    : ~ i k 1
    ~ < k 3 { ~ m . ( tree k ) marks { ( nurl_print ` ` ) ( nurl_print_int m ) } = k + k 1 }
    ( line `one of two` )
    ~ m . ? > k 1 ( tree 5 ) ( tree 6 ) marks { ( nurl_print ` ` ) ( nurl_print_int m ) }
    ( line `a block's` )
    ~ m . { : i z 7 ( tree z ) } marks { ( nurl_print ` ` ) ( nurl_print_int m ) }
    ( line `a view in a call` )
    ( nurl_print ` ` ) ( nurl_print . ( view ( text 1 ) ) text )
    ( line `its number` )
    ( nurl_print ` ` ) ( nurl_print_int . ( view ( text 1 ) ) size )
    ( line `a view out of one of two` )
    ( nurl_print ` ` ) ( nurl_print . ? > k 1 ( view ( text 1 ) ) ( view ( text 2 ) ) text )
    ( line `a view out of a block` )
    ( nurl_print ` ` ) ( nurl_print { : i z 1 . ( view ( text z ) ) text } )
    ( line `views in a loop` )
    ~ n . ( names ( text 1 ) ) all { ( nurl_print ` ` ) ( nurl_print n ) }
    ( line `a view in a match` )
    ( shown 1 )
    ( line `named in another order` )
    ( nurl_print ` ` ) ( nurl_print ( second x : ( text 1 ) a : 2 ) )
    ( nurl_println `` )
    ^ 0
}
