// (AGORA-1127) `f`'s cursor given a value of its own has no one slot map (as
// in slot_map_none_for_a_split_cursor.nu), so Drops.lean states no
// `drops_lowered`. `sum` has a map and embeds: Drops.lean still states its
// record, with `f`'s graph given a map with no slot that no record reads,
// and lists `f` with its reason.

$ `stdlib/core/vec.nu`

@ mk → ( Vec i ) {
    : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v 7 )
    ^ v
}

@ f ( Vec i ) v → i {
    : ~ ( Vec i ) y v
    : i a ( vec_len [i] y )
    = y ( mk )
    ^ + a ( vec_len [i] y )
}

@ sum → i {
    : ~ i n 0
    : ~ i acc 0
    ~ < n 10 {
        = acc + acc n
        = n + n 1
    }
    ^ acc
}

@ main → i {
    : ( Vec i ) w ( mk )
    ^ + ( f w ) ( sum )
}
