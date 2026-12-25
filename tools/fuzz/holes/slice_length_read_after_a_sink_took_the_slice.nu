// slice_length_read_after_a_sink_took_the_slice: a slice is given to a `sink` parameter, on one path alone, and its length is read after. The length was a number to the ownership engine, read from nothing; it is a read of the slice, as `. a 0` is.
// No freed memory is read, since the length is in the caller's own copy of the pair; but a value given away is dead (docs/MEMORY.md §2.1), and the certificate's checker refused what nurlc accepted.
// main 4552f6ad9: accepted.
// map: §2.1 | A2 | rejected | - | AGORA-1587: a slice's length is a read of the slice
@ last sink [i xs → i { ^ . xs 0 }

@ main → i {
    : [i a [i | 1 2 3]
    : ~ i n 0
    ? > ( nurl_argc ) 0 { = n ( last a ) } {}
    ( nurl_println_int + n . a length )
    ^ 0
}
