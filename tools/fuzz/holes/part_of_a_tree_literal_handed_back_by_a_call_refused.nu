// part_of_a_tree_literal_handed_back_by_a_call_refused: `( us ( left @ T3 { Two … … } ) )`, `left` hands back one of the two nodes: the other one is nobody's.
// Closed: the literal went into the result, and the node that was not handed back was released by nobody. A literal handed back whole, by a second name too, `: T3 q t  ^ q`, is right.
// AGORA-1921. ASan: leak.
// map: §7.6 | A2 | rejected | - | a literal that a call hands a part of back is bound to a name first, where it owns more than that part
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

: | T3 { Leaf H Two T3 T3 }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ left T3 t → T3 { ^ ?? t { Two l r → l Leaf h → t } }

@ us T3 t → i { ^ ?? t { Two l r → ( us l ) Leaf h → . h n } }

@ main → i {
    ( nurl_println_int ( us ( left @ T3 { Two @ T3 { Leaf ( mk 1 ) } @ T3 { Leaf ( mk 2 ) } } ) ) )
    ^ 0
}
