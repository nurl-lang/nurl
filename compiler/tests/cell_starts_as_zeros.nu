// cell_starts_as_zeros.nu — a Cell is safe code's way to look at raw bytes,
// so its bytes start as zeros: not what an earlier owner of the memory left
// there. A Vec's buffer is filled, released and its memory asked for again,
// at sizes the runtime's cache of small blocks serves and past them.

$ `stdlib/core/vec.nu`
$ `stdlib/core/cell.nu`

@ fill_and_release i n → i {
    : ~ ( Vec u ) v ( vec_new [u] )
    : ~ i k 0
    ~ < k n { ( vec_push [u] v # u 165 ) = k + k 1 }
    ^ ( vec_len [u] v )
}

@ left_in Cell c → i {
    : ~ i seen 0
    : ~ i k 0
    ~ < k ( cell_size c ) {
        ? != 0 ( cell_read_u8 c k ) { = seen + seen 1 } {}
        = k + k 1
    }
    ^ seen
}

@ main → i {
    : ~ i bad 0
    : ~ i n 8
    ~ < n 100000 {
        : ~ i round 0
        ~ < round 4 {
            ? != n ( fill_and_release n ) { = bad + bad 1 } {}
            : Cell a ( cell_new n )
            : Cell b ( cell_zero n )
            = bad + bad + ( left_in a ) ( left_in b )
            = round + round 1
        }
        = n * n 2
    }
    ( nurl_print `bytes of an earlier owner seen: ` )
    ( nurl_println_int bad )
    ^ 0
}
