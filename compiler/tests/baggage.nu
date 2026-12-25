// baggage.nu — W3C Baggage (stdlib/std/baggage.nu): what a header holds and
// what goes into one, the limits, and whose it is. (That another
// implementation reads it alike is checked in packages/otel.)

$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/http.nu`
$ `stdlib/ext/http_trace.nu`
$ `stdlib/std/async.nu`
$ `stdlib/std/baggage.nu`
$ `stdlib/std/panic.nu`

@ show Baggage b → v {
    : String out ( string_from `[` )
    ( baggage_each b \ s key s value s meta → v {
        ? > ( string_len out ) 1 { ( string_push_str out ` | ` ) } {}
        ( string_push_str out key )
        ( string_push_str out ` = ` )
        ( string_push_str out value )
        ? != 0 ( nurl_str_len meta ) { ( string_push_str out ` ; ` ) ( string_push_str out meta ) } {}
    } )
    ( string_push_char out 93 )
    ( nurl_println ( string_data out ) )
}

@ parse s header → v {
    ( nurl_print header ) ( nurl_print ` → ` )
    ( show ( baggage_parse ( slice_of_str header ) ) )
}

@ times s text i n → String { ^ ( string_repeat ( string_from text ) n ) }

@ limits → v {
    : String many ( times `k=v,` 100 )
    ( nurl_println ( nurl_str_int ( baggage_count ( baggage_parse ( string_bytes many ) ) ) ) )
    : ~ Baggage b ( baggage_none )
    : ~ i k 0
    ~ < k 100 {
        = b ( baggage_set b ( nurl_str_int k ) `x` )
        = k + k 1
    }
    ( nurl_println ( nurl_str_int ( baggage_count b ) ) )
    ( nurl_println ( nurl_str_int ( baggage_count ( baggage_parse ( string_bytes ( baggage_text b ) ) ) ) ) )
    // A member that fits and one that does not.
    : ~ i n 8189
    ~ < n 8192 {
        : String whole ( string_concat ( string_from `a=` ) ( times `x` n ) )
        ( nurl_print ( nurl_str_int ( string_len whole ) ) )
        ( nurl_print `: in ` )
        ( nurl_print ( nurl_str_int ( baggage_count ( baggage_parse ( string_bytes whole ) ) ) ) )
        ( nurl_print `, out ` )
        : String long ( times `x` n )
        ( nurl_println ( nurl_str_int ( string_len ( baggage_text ( baggage_set ( baggage_none ) `a` ( string_data long ) ) ) ) ) )
        = n + n 1
    }
}

@ whose → v {
    : Baggage b ( baggage_set ( baggage_none ) `who` `me` )
    {
        : BaggageScope _b ( baggage_enter b )
        : Fiber f ( spawn_joinable \ → v {
            ( nurl_print `a fiber begins with ` ) ( show ( baggage_current ) )
            : BaggageScope _c ( baggage_enter ( baggage_none ) )
            ( nurl_print `and may leave it behind ` ) ( show ( baggage_current ) )
        } )
        ( fiber_join f )
        : !v PanicInfo _r ( recover \ → v {
            : BaggageScope _d ( baggage_enter ( baggage_set b `who` `another` ) )
            ( panic `here` )
        } )
        ( nurl_print `after a panic ` ) ( show ( baggage_current ) )
        ( baggage_with ( baggage_remove b `who` ) \ → v { ( nurl_print `removed ` ) ( show ( baggage_current ) ) } )
    }
    ( nurl_print `after its scope ` ) ( show ( baggage_current ) )
    ( nurl_print `the first one still ` ) ( show b )
}

@ headers → v {
    : ( Vec Header ) hs ( vec_new [Header] )
    ( vec_push [Header] hs ( header_new `Baggage` `a=1,b=2` ) )
    ( vec_push [Header] hs ( header_new `BAGGAGE` `b=3` ) )
    : Baggage b ( http_baggage hs )
    ( show b )
    ( baggage_with b \ → v {
        ( http_baggage_inject hs )
        ( nurl_println ( nurl_str_int ( vec_len [Header] hs ) ) )
        ( baggage_propagate T )
        ( http_baggage_inject hs )
        ( nurl_print ( nurl_str_int ( vec_len [Header] hs ) ) )
        ( nurl_print ` ` )
        ( nurl_println ( string_data . ( vec_at [Header] hs 0 ) value ) )
    } )
}

@ main → i {
    ( parse `` )
    ( parse `a=1` )
    ( parse ` a = 1 , b	=	2 ` )
    ( parse `a=1;p;q=2 ; r , b=2;` )
    ( parse `a=1,a=2;m` )
    ( parse `a=b=c` )
    ( parse `a=` )
    ( parse `a,=b,c d=e,f"=g,h=i` )
    ( parse `a=%41%zz%2C%2%` )
    ( parse `a=%C5%BB%ff%00` )
    : Baggage b ( baggage_set_with ( baggage_set ( baggage_none ) `odd` `ż " , ; \ % =&` ) `k` `v` `p=1;q` )
    ( nurl_println ( string_data ( baggage_text b ) ) )
    ( nurl_println ( string_data ( baggage_text ( baggage_set ( baggage_set_with b `k` `v` `x,evil=1` ) `no token` `x` ) ) ) )
    ( show ( baggage_set b `` `no key` ) )
    ?? ( baggage_get b `k` ) { T v → { ( nurl_println ( string_data v ) ) } F → { ( nurl_println `not there` ) } }
    ?? ( baggage_get b `K` ) { T v → { ( nurl_println ( string_data v ) ) } F → { ( nurl_println `not there` ) } }
    ( limits )
    ( whose )
    ( headers )
    ^ 0
}
