// match_on_tried_call_owns.nu — `?? \ ( f ) { … }` is the last owner of what
// f hands over, and an error passed on by `\` belongs to the caller
// (AGORA-1610).
//
// Every shape runs 50 times between two readings of the runtime's counters:
// what was allocated has to be freed. The shapes: a payload read, moved on
// and joined; an enum; an option that is only lent, which must not be
// freed; `continue` out of the arm; the error of a result whose value is an
// option of numbers, bound to a name on the way (`T got`).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

& `libc` @ nurl_alloc_count → i

& `libc` @ nurl_free_count → i

: Item { String name i id }

: Spot { i x i y }

: | Shape { Dot Named String }

: | Err { Bad String }

@ no s m → Err { ^ @ Err { Bad ( string_from m ) } }

@ item i n → !?Item Err {
    ? == n 0 { ^ @ !?Item Err { F ( no `zero` ) } } {}
    ? == n 1 { ^ @ !?Item Err { T @ ?Item { F } } } {}
    ^ @ !?Item Err { T @ ?Item { T @ Item { ( string_from `item` ) n } } }
}

@ shape i n → !Shape Err {
    ? == n 0 { ^ @ !Shape Err { F ( no `zero` ) } } {}
    ? == n 1 { ^ @ !Shape Err { T @ Shape { Dot } } } {}
    ^ @ !Shape Err { T @ Shape { Named ( string_from `round` ) } }
}

// Lent: the item stays in the Vec.
@ held ( Vec Item ) all i k → !?Item Err {
    ? < k 0 { ^ @ !?Item Err { F ( no `below` ) } } {}
    ^ @ !?Item Err { T ( vec_get [Item] all k ) }
}

@ read i n → !i Err {
    ?? \ ( item n ) { F → { ^ @ !i Err { T 0 } } T t → { ^ @ !i Err { T + . t id ( string_len . t name ) } } }
}

@ kept i n → !i Err {
    : ( Vec Item ) all ( vec_new [Item] )
    ?? \ ( item n ) { F → {} T t → { ( vec_push [Item] all t ) } }
    ?? \ ( held all 0 ) { F → {} T t → { ^ @ !i Err { T ( string_len . t name ) } } }
    ^ @ !i Err { T 0 }
}

@ joined i n → !i Err {
    : String s ?? \ ( item n ) { T t → ( string_clone . t name ) F → ( string_new ) }
    ^ @ !i Err { T ( string_len s ) }
}

@ enums i n → !i Err {
    ?? \ ( shape n ) { Dot → { ^ @ !i Err { T 1 } } Named m → { ^ @ !i Err { T ( string_len m ) } } }
}

@ looped i n → !i Err {
    : ~ i sum 0
    : ~ i k 1
    ~ < k 4 {
        ?? \ ( item ? == k 3 n k ) {
            F → {}
            T t → {
                = k + k 1
                = sum + sum . t id
                continue
            }
        }
        = k + k 1
    }
    ^ @ !i Err { T sum }
}

@ spot i n → !?Spot Err {
    ? == n 0 { ^ @ !?Spot Err { F ( no `zero` ) } } {}
    ^ @ !?Spot Err { T @ ?Spot { T @ Spot { n n } } }
}

// `got` owns nothing, which says nothing of the error beside it.
@ passed i n → !?Spot Err {
    : ?Spot got \ ( spot n )
    ^ @ !?Spot Err { T got }
}

@ number i n → !?i Err {
    ? == n 0 { ^ @ !?i Err { F ( no `zero` ) } } {}
    ^ @ !?i Err { T @ ?i { T n } }
}

@ passed_number i n → !?i Err {
    : ?i got \ ( number n )
    ^ @ !?i Err { T got }
}

@ value ! i Err r → i { ^ ?? r { T n → n F _ → -1 } }

@ all_of i n → i {
    : i a ( value ( read n ) )
    : i b ( value ( kept n ) )
    : i c ( value ( joined n ) )
    : i d ( value ( enums n ) )
    : i e ( value ( looped n ) )
    : i f ?? ( passed n ) { T o → ?? o { T p → . p x F → 0 } F _ → -1 }
    : i g ?? ( passed_number n ) { T o → ?? o { T x → x F → 0 } F _ → -1 }
    ^ + + + a * b 10 + * c 100 * d 1000 + + * e 10000 * f 100000 * g 1000000
}

unsafe @ main → i {
    : ~ i n 0
    ~ < n 3 {
        : i first ( all_of n )
        : i a0 ( nurl_alloc_count )
        : i f0 ( nurl_free_count )
        : ~ i k 0
        ~ < k 50 { ? != first ( all_of n ) { ( nurl_print `another answer\n` ) } {} = k + k 1 }
        : i left - - ( nurl_alloc_count ) a0 - ( nurl_free_count ) f0
        ( nurl_print ( nurl_str_int first ) )
        ( nurl_print ? == left 0 ` nothing left\n` ? > left 0 ` leaked\n` ` freed twice\n` )
        = n + n 1
    }
    ^ 0
}
