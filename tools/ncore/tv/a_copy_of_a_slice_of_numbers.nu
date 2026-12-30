// (AGORA-2059) The copy that nurlc writes of an owned slice of numbers: a new block, the bytes
// and the count. selftest.sh has it hand back a slice of its argument's block, and copy fewer
// bytes than there are.
: Row { [i cells i n }

@ again Row r → Row { ^ ( mem_dup r ) }

@ main → i {
    : Row a @ Row { [i | 1 2 3] 1 }
    : Row b ( again a )
    ( nurl_print ( nurl_str_int + . . b cells 2 . b n ) )
    ^ 0
}
