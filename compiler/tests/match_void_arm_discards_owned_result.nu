$ `stdlib/core/string.nu`

: Notice { String message }

% Drop Notice {
    @ drop Notice notice → v { ( nurl_println ( string_data . notice message ) ) }
}

@ make s message → Notice { ^ @ Notice { ( string_from message ) } }

@ maybe → ?Notice { ^ @ ?Notice { T ( make `drop optional match result` ) } }

@ probe b choose → i {
    : ~ i stored 0
    ?? choose {
        T → { ( make `drop mixed match result` ) }
        F → { = stored 1 }
    }
    ^ stored
}

@ main → i {
    ( nurl_println_int ( probe T ) )
    ( nurl_println_int ( probe F ) )
    ?? T {
        T → ( make `drop ordinary match result` )
        F → ( make `unused` )
    }
    ?? T {
        T → ( maybe )
        F → {}
    }
    ^ 0
}
