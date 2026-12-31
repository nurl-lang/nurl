// Test: `: H q h  ^ q`, h a parameter, is `^ h`: q is h under another name. The caller's
// value comes back lent where the function keeps nothing, and it is the caller's own where
// the function takes h over on another path. Each value says so when it goes: once.
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Lock { i n }

% Drop Lock { @ drop Lock l → v { ( nurl_print ` ~` ) ( nurl_print_int . l n ) } }

: H { Lock l i k }

@ mkh i n → H { ^ @ H { @ Lock { n } n } }

@ part H h → Lock { ^ . h l }

// Lent on every run: the result may be read in part.
@ named H h → H { : H q h ^ q }

@ twice H h → H { : H q h : H r q ^ r }

// One of its own on some runs.
@ or_new H h b c → H { : H q h ? c { ^ ( mkh 90 ) } {} ^ q }

// Taken over on some runs.
@ or_kept ( Vec H ) v H h b c → H { : H q h ? c { ( vec_push [H] v q ) ^ ( mkh 91 ) } {} ^ q }

@ text_or_kept ( Vec String ) v String h b c → String {
    : String q h
    ? c { ( vec_push [String] v q ) ^ ( string_from `another` ) } {}
    ^ q
}

// (…in code that the compiler does not check.)
// SAFETY: reads the first byte of a text, which has its end mark at least.
unsafe @ text_or_kept_u ( Vec String ) v String h b c → String {
    : String q h
    : i first # i . # *u ( string_data h ) 0
    ? & c != first 0 { ( vec_push [String] v q ) ^ ( string_from `another` ) } {}
    ^ q
}

// A name that changes is no second name.
@ turned H h b c → H { : ~ H q h ? c { = q ( mkh 92 ) } {} ^ q }

@ show s what i n → v { ( nurl_print what ) ( nurl_print ` ` ) ( nurl_print_int n ) }

@ end → v { ( nurl_print `\n` ) }

@ lent → v {
    : H a ( mkh 1 )
    ( show `named` . ( named a ) k )
    ( show ` part` . ( part ( named a ) ) n )
    ( show ` of the part` . ( part ( twice ( named a ) ) ) n )
    ( show ` temporary` . ( named ( mkh 2 ) ) k )
}

@ some_new → v {
    : H a ( mkh 3 )
    ( show `kept` . ( or_new a F ) k )
    ( show ` new` . ( or_new a T ) k )
    ( show ` turned` . ( turned a F ) k )
    ( show ` new` . ( turned a T ) k )
}

@ some_kept → v {
    : ( Vec H ) v ( vec_new [H] )
    : H a ( or_kept v ( mkh 4 ) F )
    : H b ( or_kept v ( mkh 5 ) T )
    ( show `back` . a k ) ( show ` other` . b k ) ( show ` in the Vec` ( vec_len [H] v ) )
}

@ texts → v {
    : ( Vec String ) v ( vec_new [String] )
    : String a ( text_or_kept v ( string_from `one` ) F )
    : String b ( text_or_kept v ( string_from `two` ) T )
    : String c ( text_or_kept_u v ( string_from `three` ) F )
    : String d ( text_or_kept_u v ( string_from `four` ) T )
    ( nurl_print ( string_data a ) ) ( nurl_print ` ` ) ( nurl_print ( string_data b ) ) ( nurl_print ` ` )
    ( nurl_print ( string_data c ) ) ( nurl_print ` ` ) ( nurl_print ( string_data d ) )
    ( show ` in the Vec` ( vec_len [String] v ) )
}

@ main → i {
    ( lent ) ( end )
    ( some_new ) ( end )
    ( some_kept ) ( end )
    ( texts ) ( end )
    ^ 0
}
