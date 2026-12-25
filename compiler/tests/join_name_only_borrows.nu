// A name given a `?` or `??` (`: T a ? c e f`) only borrows from an owner
// that outlives it. The owner keeps its value: what stores `a` is handed a
// copy, a second name of `a` borrows on, and the owner is read and released
// as before (AGORA-1835). Handing `a` itself on (`sink`) takes the value.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: W { String s }

: N { D d String s }

: D { i n }

% Drop D { @ drop D d → v { ( nurl_print `drop ` ) ( nurl_println_int . d n ) } }

@ text i n → String { ^ ( string_from ( nurl_str_cat `a text that is on the heap ` ( nurl_str_int n ) ) ) }

@ len String x → i { ^ ( string_len x ) }

@ eat sink String x → i { ^ ( string_len x ) }

@ eat_w sink W x → i { ^ ( string_len . x s ) }

@ maybe W x b c → W { ? c { ^ x } {} ^ @ W { ( text 5 ) } }

@ show s what String e → v { ( nurl_print what ) ( nurl_print `: ` ) ( nurl_println ( string_data e ) ) }

@ literal b c → v {
    : String e ( text 1 )
    : String f ( text 2 )
    ? T {
        : String a ? c e f
        : W r @ W { a }
        ( nurl_println_int ( eat_w r ) )
    } {}
    ( show `literal` ? c e f )
}

@ in_a_call sink String e b c b d → v {
    ? T {
        : String a ? c e e
        : W r ( maybe @ W { a } d )
        ( nurl_println_int ( len . r s ) )
    } {}
    ( show `in a call` e )
}

@ second_name b c → v {
    : String e ( text 1 )
    ? T {
        : String a ? c e e
        : ~ String q ( text 3 )
        { : String r a ( nurl_println_int ( len r ) ) }
        = q a
        = q ( text 4 )
        ( nurl_println_int ( len a ) )
    } {}
    ( show `second name` e )
}

@ stores inout W out b c → v {
    : ~ String e ( text 1 )
    : String f ( text 2 )
    ? T {
        : String a ? c e f
        : ( Vec String ) v ( vec_new [String] )
        ( vec_push [String] v a )
        : ~ W w @ W { ( text 6 ) }
        = . w s a
        = . out s a
        : ?String o @ ?String { T a }
        ?? o { T x → { ( nurl_println_int ( len x ) ) } F → {} }
    } {}
    = e ( string_from ( string_data e ) )
    ( show `stores` e )
}

// Handed on, the name takes the value; a second name of a second name too.
@ handed_on b c → v {
    : W e @ W { ( text 1 ) }
    ? T {
        : W a ? c e e
        : W r a
        : W q r
        ( nurl_println_int ( eat_w q ) )
    } {}
}

// A field handed on leaves the rest with the name, for good.
@ field b c → v {
    : N e @ N { @ D { 1 } ( text 1 ) }
    : N f @ N { @ D { 2 } ( text 2 ) }
    ? T {
        : N a ? c e f
        ( nurl_println_int ( eat . a s ) )
    } {}
    ( nurl_println `field` )
}

// A type with no copy: a second name borrows, the owner's destructor runs once.
@ no_copy b c → v {
    : N e @ N { @ D { 3 } ( text 1 ) }
    ? T {
        : N a ? c e e
        : N r a
        ( nurl_println_int ( len . r s ) )
    } {}
    ( show `no copy` . e s )
}

// A name that may be given another value lends a `sink` parameter, as a local.
@ may_change sink String e b c → v {
    ? T {
        : ~ String a ? c e ( text 3 )
        ( nurl_println_int ( len a ) )
    } {}
    ( nurl_println_int ( eat e ) )
}

@ main → i {
    ( literal T )
    ( literal F )
    ( in_a_call ( text 1 ) T T )
    ( in_a_call ( text 1 ) F F )
    ( second_name T )
    : ~ W out @ W { ( text 9 ) }
    ( stores out T )
    ( show `out` . out s )
    ( stores out F )
    ( show `out` . out s )
    ( handed_on T )
    ( field T )
    ( field F )
    ( no_copy T )
    ( may_change ( text 1 ) T )
    ( may_change ( text 1 ) F )
    ^ 0
}
