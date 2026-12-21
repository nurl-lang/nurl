// regex_class_escapes.nu — a class escape inside brackets adds the bytes
// it stands for, negated ones (`\D`, `\W`, `\S`) included, beside whatever
// else the brackets hold (stdlib/ext/regex.nu). Each class is tested over
// every byte 1..255 and printed as the ranges it accepts.

$ `stdlib/core/io.nu`
$ `stdlib/ext/regex.nu`

@ accepts Regex r i c → b {
    : String t ( string_new )
    ( string_push_char t c )
    ^ ( regex_match r ( string_data t ) )
}

@ show s pat → v {
    ( nurl_print pat )
    ( nurl_print ` =` )
    ?? ( regex_compile pat ) {
        T r → {
            : ~ i c 1
            ~ < c 256 {
                ? ( accepts r c ) {
                    : i lo c
                    ~ & < c 255 ( accepts r + c 1 ) { = c + c 1 }
                    ( nurl_print ` ` )
                    ( nurl_print ( nurl_str_int lo ) )
                    ? > c lo {
                        ( nurl_print `-` )
                        ( nurl_print ( nurl_str_int c ) )
                    } {}
                } {}
                = c + c 1
            }
        }
        F _ → { ( nurl_print ` malformed` ) }
    }
    ( nurl_print `\n` )
}

@ main → i {
    ( show `\\d` )
    ( show `[\\d]` )
    ( show `[a\\d]` )
    ( show `[\\da]` )
    ( show `[\\w.-]` )
    ( show `[_\\s]` )
    ( show `[^\\s"]` )
    ( show `[\\D]` )
    ( show `[^\\D]` )
    ( show `[\\W_]` )
    ( show `[^\\W_]` )
    ( show `[\\d\\s]` )
    ( show `[\\S\\s]` )
    ( show `[\\n-\\r]` )
    ( show `[z-a]` )
    ( show `[+--]` )
    ( show `[a-\\d]` )
    ( show `[]` )
    ( show `.` )
    ^ 0
}
