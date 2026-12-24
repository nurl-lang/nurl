// The order a request's cookies go in (RFC 6265 §5.4): the longer path first,
// and of two paths of one length the cookie the jar had first. A cookie given
// again keeps its place; one deleted, or run out, and given again goes behind.

$ `stdlib/core/string.nu`
$ `stdlib/ext/cookies.nu`

@ set CookieJar j s cookie → v { ? ( cookie_jar_set j cookie `Shop.Example` `/` 1000 ) {} { ( nurl_println `refused` ) } }

@ show CookieJar j s host s path → v {
    ( nurl_println ( string_data ( cookie_jar_header j host path T 1000 ) ) )
}

@ main → i {
    : CookieJar j ( cookie_jar_new )
    ( set j `a=1; Path=/` )
    ( set j `b=2; Path=/shop/cart` )
    ( set j `c=3; Path=/` )
    ( set j `d=4; Path=/shop` )
    ( set j `e=5; Path=/shop/cart` )
    ( set j `f=6; Path=/` )
    ( show j `shop.example` `/shop/cart/7` )
    ( set j `c=33; Path=/` )
    ( set j `b=22; Path=/shop/cart` )
    ( show j `SHOP.example` `/shop/cart` )
    ( set j `a=; Path=/; Max-Age=0` )
    ( show j `shop.example` `/` )
    ( set j `a=111; Path=/` )
    ( show j `shop.example` `/shopping` )
    // one more domain: its own cookies, and the parent's when it asked for it
    ( set j `g=7; Path=/; Domain=example` )
    ( show j `news.example` `/` )
    ( show j `shop.example` `/` )
    ( show j `badexample` `/` )
    ( nurl_println_int ( cookie_jar_count j ) )
    // a cookie that ran out is no longer there when it is given again
    : CookieJar k ( cookie_jar_new )
    ( set k `a=1; Path=/; Max-Age=1` )
    ( set k `b=2; Path=/` )
    ? ( cookie_jar_set k `a=3; Path=/` `Shop.Example` `/` 1002 ) {} { ( nurl_println `refused` ) }
    ( show k `shop.example` `/` )
    ( nurl_println_int ( cookie_jar_count k ) )
    ^ 0
}
