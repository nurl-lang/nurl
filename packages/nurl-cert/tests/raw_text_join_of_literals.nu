// A `?` or `??` choosing between literals for raw text: nurlc joins the literals' static text (a phi of their constants) and copies none. Its core IR shows each arm's literal (`assign vJ use c`), so the join is a view of static text, as an immutable binding of a literal is: `pb` prints one, `name` hands one back, `name2` hands back a binding of one. Each is proved, where until AGORA-1187 the core IR showed no arm's value and the functions were left to stubs.
@ pb b v → v {
    ( nurl_print ? v `T` `F` )
}

@ name ? i o → s {
    ^ ?? o {
        T x → `some`
        F → `none`
    }
}

@ name2 i k → s {
    : s r ? == k 1 `one` `other`
    ^ r
}

@ main → i {
    ( pb T )
    ( nurl_print ( name @ ?i { T 3 } ) )
    ( nurl_print ( name2 1 ) )
    ^ 0
}
