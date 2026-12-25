$ `stdlib/core/string.nu`

: R { String v i t }

@ keep ? R m → ?R { ^ m }

@ main → i {
    : R c @ R { ( string_from `a text long enough to be on the heap` ) 1 }
    ?? ( keep @ ?R { T c } ) {
        T r → { ( nurl_println ( string_data . r v ) ) }
        F → {}
    }
    ^ 0
}
