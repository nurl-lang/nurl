// (AGORA-1187) An owner of a recursive type declared before its value (a
// join of `??` arms): `.undef` of the recursive type (`.mus`, its `.rv`
// inside), A2's `StmtT.letu`, as for any other owner of parts that own and
// hold no view.

$ `stdlib/core/vec.nu`

: | Tree {
    Leaf i
    Node ( Vec Tree )
}

@ pick i n → Tree {
    : ?i o ? > n 0 @ ?i { T n } @ ?i { F }
    : Tree t ?? o {
        T k → @ Tree { Leaf k }
        F → @ Tree { Node ( vec_new [Tree] ) }
    }
    ^ t
}

@ size Tree t → i {
    ^ ?? t {
        Leaf k → 1
        Node v → ( vec_len [Tree] v )
    }
}

@ main → i { ^ ( size ( pick 3 ) ) }
