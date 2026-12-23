// (AGORA-1618) A match's payload read after the call that took it over.
$ `stdlib/core/string.nu`

@ read b good → !i String {
    ? good { ^ @ !i String { T 1 } } {}
    ^ @ !i String { F ( string_from `no such file` ) }
}

@ main → i {
    : !i String a ( read F )
    ?? a { T _ → {} F e → { ( string_free e ) ( nurl_println ( string_data e ) ) } }
    ^ 0
}
