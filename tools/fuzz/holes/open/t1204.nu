$ `stdlib/core/string.nu`

: Bomb { String t }

@ row s a → [Bomb { ^ [Bomb | @ Bomb { ( string_from a ) }] }
@ main → i {
    : [[Bomb xss [[Bomb | ( row `one long string on the heap` ) ( row `two long string on the heap` )]
    ^ - . xss length 2
}
