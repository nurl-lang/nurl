// A field that holds a number, handed to a call: its projection, read where it is handed on (AGORA-1187). `show` hands on a number field and an enum of numbers (its tag); both functions are proved. A field holding a buffer handed on whole is still left out.
$ `stdlib/core/vec.nu`

: | Kind { Small Big }

: Item {
    i size
    Kind kind
    ( Vec i ) data
}

@ weight i n Kind k → i {
    ^ ?? k {
        Small → n
        Big → * n 10
    }
}

@ show Item it → i {
    ^ ( weight . it size . it kind )
}

@ main → i {
    : ( Vec i ) d ( vec_new [i] )
    : Item it @ Item { 3 @ Kind { Big } d }
    ^ - ( show it ) 30
}
