// name_given_a_parameter_on_one_path_handed_back: `: ~ String r l  ? c { = r a } {}  ^ r`, `l` a local and `a` a parameter: on the runs `r` kept `l`, the caller was told it was lent, and no one released it.
// Told by which value `r` holds: by its name, by a second name of it, over a field, and of a type with no copy.
// map: §7.6 | A2 | runs-clean | - | AGORA-1577: a returned name that `=` may have pointed elsewhere answers per run
$ `stdlib/core/string.nu`

: Bx { String s i n }

: N { i n }

% Drop N { @ drop sink N x → v { ( nurl_print `d` ) ( nurl_println_int . x n ) } }

@ mk → String { ^ ( string_from `a text long enough for a block of its own` ) }

@ plain b c String a → String { : ~ String l ( mk ) : ~ String r l ? c { = r a } {} ^ r }

@ second b c String a → String { : String l ( mk ) : ~ String r l ? c { = r a } {} : String q r ^ q }

@ field b c Bx p → String { : ~ String r . p s ? c {} { = r ( mk ) } ^ r }

@ payload b c String a → String {
    : ?String o @ ?String { T ( mk ) }
    ?? o { T v → { : ~ String r a ? c { = r v } {} ^ r } F → {} }
    ^ a
}

@ joined b c N a → N { : N l @ N { 7 } : N r ? c a l ^ r }

@ show String t → v { ( nurl_println ( string_data t ) ) }

@ main → i {
    : String a ( mk )
    : Bx p @ Bx { ( mk ) 1 }
    ( show ( plain T a ) ) ( show ( plain F a ) )
    ( show ( second T a ) ) ( show ( second F a ) )
    ( show ( field T p ) ) ( show ( field F p ) )
    ( show ( payload T a ) ) ( show ( payload F a ) )
    : N n @ N { 5 }
    { : N r ( joined T n ) ( nurl_println_int . r n ) }
    { : N r ( joined F n ) ( nurl_println_int . r n ) }
    ^ 0
}
