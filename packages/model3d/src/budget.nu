// model3d/budget.nu — how much a file may ask for.
//
//   : ~ Budget b ( budget_new ( slice_len [u] bytes ) )
//   : ( Vec f32 ) pos ( budget_vec [f32] b * 3 n 4 )    // zeroes; empty, and `over`, where there is no room
//
// A small file can name one large thing thousands of times, so what a reader makes is bounded
// by the file's own size: 16 MB, and 64 bytes for each byte of it. Whatever the file decides the
// size of is made here and nowhere else. A line in a reader that makes a vector or a copy by
// itself says why it needs no asking, in a comment that begins with "bounded:"
// (tests/bounded.sh finds those that do not).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/cmp.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `textscan.nu`

: i BUDGET_LEAST 16777216

: i BUDGET_TIMES 64

// Where a file's arrays or movements are packed, a small one may unfold to a quarter of a GB.
: i PACKED_LEAST 268435456

// `left` bytes may still be made; `over`: more was asked for, so what was made is not all.
: Budget { i left b over }

// …`least` bytes, and as many for each of the file's.
@ budget_from i least i bytes → Budget { ^ @ Budget { + least * BUDGET_TIMES bytes F } }

@ budget_new i bytes → Budget { ^ @ Budget { + BUDGET_LEAST * BUDGET_TIMES bytes F } }

// The file holds so many bytes more (one beside it was read).
@ budget_give inout Budget b i bytes → v { = . b left + . b left * BUDGET_TIMES bytes }

// Room for `n` bytes more; F when the file has asked for too much, and from then on.
@ budget_take inout Budget b i n → b {
    ? | | . b over < n 0 > n . b left { = . b over T ^ F } {}
    = . b left - . b left n
    ^ T
}

// …for n things of `each` bytes (n may be any number a file can say).
@ budget_may inout Budget b i n i each → b {
    ? | < n 0 > n / . b left ( max_i 1 each ) { = . b over T ^ F } {}
    ^ ( budget_take b * n each )
}

// n zeroes of `each` bytes.
@ budget_vec [A] inout Budget b i n i each → ( Vec A ) { ^ ? ( budget_may b n each ) ( vec_zeroed [A] n ) ( vec_new [A] ) }

// A copy of a list.
@ budget_copy [A] inout Budget b ( Vec A ) v i each → ( Vec A ) { ^ ? ( budget_may b ( vec_len [A] v ) each ) ( vec_clone [A] v ) ( vec_new [A] ) }

// A name as a scene keeps it.
@ budget_name inout Budget b ( Slice u ) name → String { ^ ? ( budget_take b ( _tx_name_room ( slice_len [u] name ) ) ) ( _tx_name name ) ( string_new ) }

// What a part takes: its numbers, and the names of its shapes.
@ part_bytes Part p → i {
    : ~ i n * 4 + + + + ( vec_len [f32] . p pos ) ( vec_len [f32] . p nrm ) ( vec_len [f32] . p tan ) ( vec_len [f32] . p uv ) ( vec_len [f32] . p uv1 )
    = n + n * 4 + + + ( vec_len [f32] . p col ) ( vec_len [u32] . p idx ) ( vec_len [i32] . p joints ) ( vec_len [f32] . p weights )
    ~ m . p morphs { = n + + n ( _tx_name_room ( string_len . m name ) ) * 4 + ( vec_len [f32] . m pos ) ( vec_len [f32] . m nrm ) }
    ^ n
}
