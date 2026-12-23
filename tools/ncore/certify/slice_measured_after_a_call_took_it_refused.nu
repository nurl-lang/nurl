// (AGORA-1573) A slice handed to a `sink` parameter is the callee's: its
// length is not read afterwards.
@ last sink [i xs → i {
    : i k - . xs length 1
    ^ . xs k
}

@ main → i {
    : [i a [i | 1 2 3]
    : i n ( last a )
    ^ - + n . a length 6
}
