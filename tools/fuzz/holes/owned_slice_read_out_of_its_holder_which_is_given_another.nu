// owned_slice_read_out_of_its_holder_which_is_given_another: an owned slice read out of its holder is a borrow of it: `: [String row . b s  = . b s [String | …]`, row read after
// main ec5b67431: the slice row still read was freed. The binding that reads the field is handed the old value now, as for a String.
// map: §7.6 | A1 | runs-clean | - | AGORA-1428: an owned slice read out of its holder, the field replaced
$ `stdlib/core/string.nu`

: Box { [String s i n }
@ main → i {
    : i z 0
    : ~ Box b @ Box { [String | ( string_from `a long string on the heap` )] 1 }
    : [String row . b s
    = . b s [String | ( string_from `n long string on the heap` )]
    ( nurl_println ( string_data . row z ) )
    ^ 0
}
