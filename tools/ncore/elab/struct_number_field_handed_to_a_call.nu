// A struct's number field handed to a call: its projection, read through the pairs into a temporary bound around the call (C.Elab's `argsS`, the translator's `__field_temp`; AGORA-1187).
$ `stdlib/core/vec.nu`

: Item {
    i size
    ( Vec i ) data
}

@ twice i n → i { ^ * n 2 }

@ show Item it → i {
    ^ ( twice . it size )
}

@ main → i {
    : Item it @ Item { 4 ( vec_new [i] ) }
    ^ - ( show it ) 8
}
