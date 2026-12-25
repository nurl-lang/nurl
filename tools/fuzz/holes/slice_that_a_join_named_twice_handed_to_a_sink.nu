// slice_that_a_join_named_twice_handed_to_a_sink: `: ~ [i zz ? c0 h h  ^ ( eat zz )`: zz borrows h, so a `sink` is not given it, as with a Vec
// main ec5b67431: accepted, h released twice.
// map: §7.6 | A1 | rejected | - | AGORA-1512: a join of one slice twice, then a `sink`
@ eat sink [i a → i { ^ . a length }
@ f b c0 → i {
    : [i h [i | 1 2 3]
    : ~ [i zz ? c0 h h
    ^ ( eat zz )
}
@ main → i { ( nurl_println_int + ( f T ) ( f F ) ) ^ 0 }
