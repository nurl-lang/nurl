// (AGORA-1187) A struct handed back that holds a view of a raw-text
// parameter it keeps there (nurlc's `keeps`, `rviews=:0`): the parameter a
// view, the result owned and holding that view; its callers keep the text
// alive while the struct lives. Every function proved.

: Pair {
    s key
    i value
}

@ mk_pair s k i x → Pair { ^ @ Pair { k x } }

@ main → i {
    : Pair p ( mk_pair `answer` 42 )
    ( puts . p key )
    ^ - . p value 42
}
