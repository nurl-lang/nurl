// A `?` choosing between two literals for raw text: nurlc's core IR declares the join (`let x none`) and shows no arm's value, which is static text, not an owner's. It is not taken as an owner declared before its value (AGORA-1257), so the program is not refused for a read of a join it never saw given: `pb` is left to a stub (review of AGORA-1187's reason table).
@ pb b v → v {
    ( nurl_print ? v `T` `F` )
}

@ main → i {
    ( pb T )
    ^ 0
}
