// A match on an enum whose variants carry nothing (a number, its tag): each arm one of the choices, the translation telling no tag apart (`.ite .any`, in variant order), with a default arm run where a variant has none. Every function proved, where until AGORA-1187 such a match was refused ("match arms").
: | Lamp { Red Green Off }

@ name Lamp l → s {
    ^ ?? l {
        Red → `red`
        Green → `green`
        Off → `off`
    }
}

@ code Lamp l → i {
    : ~ i c 0
    ?? l {
        Red → { = c 1 }
        _ → { = c 2 }
    }
    ^ c
}

@ main → i {
    ( nurl_print ( name @ Lamp { Green } ) )
    ^ - ( code @ Lamp { Red } ) 1
}
