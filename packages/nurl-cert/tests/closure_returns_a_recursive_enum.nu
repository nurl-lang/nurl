// (AGORA-1324) A closure handing back a recursive enum its callee makes
// fresh: `^ ( leaf n u )`. nurlc's core IR records the return's copy of
// what the callee may lend (`nurl_strdup`), but `leaf` lends on no run,
// so the copy is never made (nurlc's own code drops it): a use of the
// answer. The closure type's interface makes a fresh `Tree` for its
// result: the unfolding's first variant, folded (A2's `.fold`). Every
// function is proved.
$ `stdlib/core/vec.nu`

: | Tree {
    Leaf i
    Node ( Vec Tree )
}

@ leaf i n Tree t → Tree { ^ @ Tree { Leaf n } }

@ apply ( @ Tree i Tree ) f Tree t → i {
    : Tree r ( f 7 t )
    ^ ?? r { Leaf n → n Node _ → 0 }
}

@ main → i {
    : Tree t @ Tree { Leaf 1 }
    ^ - ( apply \ i n Tree u → Tree { ^ ( leaf n u ) } t ) 7
}
