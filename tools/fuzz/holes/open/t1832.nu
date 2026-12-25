$ `stdlib/core/string.nu`

: K { i n String t }

% Drop K { @ drop K h → v { ( nurl_print `d` ) ( nurl_println_int . h n ) } }

@ mk i n → K { ^ @ K { n ( string_from `a text long enough for the heap` ) } }

@ eat sink K h → i { ^ . h n }

@ pick ? K w b c → ?K { ? c { ^ w } {} ^ @ ?K { T ( mk 2 ) } }

@ q b c → i {
    : ?K w @ ?K { T ( mk 1 ) }
    : K y ?? ( pick w c ) { T e → e F → ( mk 7 ) }
    ^ ( eat y )
}

@ main → i { ( nurl_println_int ( q T ) ) ( nurl_println_int ( q F ) ) ^ 0 }
