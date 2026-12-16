// A struct's String field handed to a function that only reads it: lent through the pairs (`.fst`), as a read of it is (AGORA-1187). Handed from a parameter (`show`) and from a local (`main`); every function proved.
$ `stdlib/core/string.nu`

: Item { String name i size }

@ measure String s → i { ^ ( string_len s ) }

@ show Item it → i { ^ ( measure . it name ) }

@ main → i {
    : Item it @ Item { ( string_from `four` ) 4 }
    : i a ( show it )
    : i b ( measure . it name )
    ^ - + a b 8
}
