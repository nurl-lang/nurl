// A result both of whose arms have a destructor and no copy has no value
// that drops nothing, so a place cannot be emptied of one: a function that
// hands on its `inout` parameter of such a type takes it over, as it does a
// `D` (AGORA-1525). Every D is dropped once, and none that nobody made.
$ `stdlib/core/string.nu`

: D { String s i n }

% Drop D { @ drop D d → v { ( nurl_println ( nurl_str_cat `  drop ` ( nurl_str_int . d n ) ) ) } }

@ mk i n → D { ^ @ D { ( string_from ( nurl_str_cat `a string long enough for the heap ` ( nurl_str_int n ) ) ) n } }

@ eat sink ! D D a → v { ( nurl_println `  eat` ) }

@ replaced inout ! D D z b c → v {
    ? c {
        ( eat z )
        = z @ !D D { F ( mk 3 ) }
    } {}
}

@ gone inout ! D D z b c → v {
    ? c { ( eat z ) } {}
}

@ run b c → v {
    ( nurl_println `replaced` )
    : ~ ! D D y @ !D D { T ( mk 1 ) }
    ( replaced y c )
    ( nurl_println `gone` )
    : ~ ! D D z @ !D D { T ( mk 2 ) }
    ( gone z c )
    = z @ !D D { T ( mk 4 ) }
    ( nurl_println `end` )
}

@ main → i {
    ( run T )
    ( run F )
    ^ 0
}
