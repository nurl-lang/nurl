// tree_popped_off_a_parser_holds_none_of_its_view.nu — a parser state that
// holds a view of the text beside a Vec of owned trees (AGORA-1364).
// A tree popped off that Vec owns all it holds: the result a parse hands
// back holds nothing of the text, so it outlives the text. Before, the
// pop's result held "what the parameter holds", the view included, and
// the caller returning the tree after the text was released was refused.
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: | Tree { Leaf String Node ( Vec Tree ) }

: P { ( Slice u ) src i pos ( Vec Tree ) stack }

@ step inout P p → v {
    ( vec_push [Tree] . p stack @ Tree { Leaf ( string_from_slice . p src . p pos 2 ) } )
    = . p pos + . p pos 2
}

@ root inout P p → !Tree i {
    ( step p )
    ?? ( vec_pop [Tree] . p stack ) {
        T j → { ^ @ !Tree i { T j } }
        F → {}
    }
    ^ @ !Tree i { F 1 }
}

@ parse ( Slice u ) text → !Tree i {
    : ~ P p @ P { text 0 ( vec_new [Tree] ) }
    ^ ( root p )
}

@ src → ?String { ^ @ ?String { T ( string_from `hello` ) } }

// The text is released when `line` ends; the tree goes on.
@ get → ?Tree {
    : ?String line_o ( src )
    ?? line_o {
        T line → {
            : !Tree i r ( parse ( slice_of_str ( string_data line ) ) )
            ?? r {
                T t → { ^ @ ?Tree { T t } }
                F e → {}
            }
        }
        F _ → {}
    }
    ^ @ ?Tree { F }
}

@ main → i {
    ?? ( get ) {
        T t → {
            ?? t {
                Leaf s → { ( nurl_print ( string_data s ) ) ( nurl_print `\n` ) }
                Node _ → { ( nurl_print `node\n` ) }
            }
            ^ 0
        }
        F → { ^ 1 }
    }
}
