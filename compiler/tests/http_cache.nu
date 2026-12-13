// http_cache.nu — stdlib/ext/http_cache.nu: Cache-Control parsing,
// storability, freshness, age and the reuse decision (RFC 9111, RFC
// 5861), cache keys and Cache-Status (RFC 9211). Pure, offline. Prints
// each case and its verdict; main returns the failure count.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/ext/http_cache.nu`

@ cc s v → CacheCtl {
    : ~ CacheCtl c ( cc_new )
    ( cc_parse c ( slice_of_str v ) )
    ^ c
}

@ eq s what i got i want → i {
    ( nurl_print `  ` )
    ( nurl_print what )
    ( nurl_print ` = ` )
    ( nurl_print_int got )
    ? == got want { ( nurl_println `` ) ^ 0 } {}
    ( nurl_print `   FAIL, want ` )
    ( nurl_println_int want )
    ^ 1
}

@ bit b x → i { ^ ? x 1 0 }

@ eqs s what ( Vec u ) got s want → i {
    : String g ( bytes_to_str got )
    ( nurl_print `  ` )
    ( nurl_print what )
    ( nurl_print ` = ` )
    ( nurl_print ( string_data g ) )
    ? ( nurl_str_eq ( string_data g ) want ) { ( nurl_println `` ) ^ 0 } {}
    ( nurl_print `   FAIL, want ` )
    ( nurl_println want )
    ^ 1
}

@ main → i {
    : ~ i f 0
    ( nurl_println `Cache-Control parsing (§5.2):` )
    : CacheCtl a ( cc `public, max-age=60, s-maxage="120"` )
    = f + f ( eq `max-age` . a max_age 60 )
    = f + f ( eq `s-maxage (quoted)` . a s_maxage 120 )
    = f + f ( eq `public` ( bit . a public ) 1 )
    : CacheCtl b ( cc `MAX-AGE=5 , No-Store,private="Set-Cookie"` )
    = f + f ( eq `case-insensitive max-age` . b max_age 5 )
    = f + f ( eq `no-store` ( bit . b no_store ) 1 )
    = f + f ( eq `qualified private` ( bit . b private ) 1 )
    = f + f ( eq `invalid max-age is stale` . ( cc `max-age=ten` ) max_age 0 )
    = f + f ( eq `first max-age wins` . ( cc `max-age=10, max-age=99` ) max_age 10 )
    = f + f ( eq `max-age saturates` . ( cc `max-age=99999999999999999999` ) max_age ( hc_forever ) )
    = f + f ( eq `max-stale with no value` . ( cc `max-stale` ) max_stale ( hc_forever ) )
    = f + f ( eq `max-stale=30` . ( cc `max-stale=30` ) max_stale 30 )
    = f + f ( eq `unknown directive ignored` . ( cc `foo="a,b", max-age=7` ) max_age 7 )
    = f + f ( eq `stale-while-revalidate` . ( cc `max-age=1, stale-while-revalidate=30` ) swr 30 )
    = f + f ( eq `stale-if-error` . ( cc `stale-if-error=600` ) sie 600 )
    = f + f ( eq `an empty field is present` ( bit . ( cc `` ) present ) 1 )
    = f + f ( eq `no field: absent` ( bit . ( cc_new ) present ) 0 )
    = f + f ( eq `an invalid first stale-while-revalidate stands` . ( cc `stale-while-revalidate=bad, stale-while-revalidate=60` ) swr -1 )
    = f + f ( eq `an invalid first max-age stands (stale)` . ( cc `max-age=x, max-age=60` ) max_age 0 )
    = f + f ( eq `a quoted-pair is decoded` . ( cc `max-age="6\\0"` ) max_age 60 )
    = f + f ( eq `junk after a value: invalid` . ( cc `max-age=3600/invalid` ) max_age 0 )
    = f + f ( eq `space before the comma is fine` . ( cc `max-age=3600 , public` ) max_age 3600 )
    = f + f ( eq `an unterminated quote: invalid` . ( cc `max-age="60` ) max_age 0 )
    = f + f ( eq `a malformed public grants nothing` ( bit . ( cc `max-age=60, public/x` ) public ) 0 )
    = f + f ( eq `public with a value grants nothing` ( bit . ( cc `public=1` ) public ) 0 )

    ( nurl_println `Storable (§3, §3.5):` )
    : CacheCtl none ( cc_new )
    = f + f ( eq `200, no directives` ( bit ( cache_storable T 200 none none F F F F ) ) 1 )
    = f + f ( eq `POST` ( bit ( cache_storable F 200 none none F F F F ) ) 0 )
    = f + f ( eq `302 without freshness` ( bit ( cache_storable T 302 none none F F F F ) ) 0 )
    = f + f ( eq `302 with max-age` ( bit ( cache_storable T 302 none ( cc `max-age=5` ) F F F F ) ) 1 )
    = f + f ( eq `307 with Expires` ( bit ( cache_storable T 307 none none T F F F ) ) 1 )
    = f + f ( eq `206 never` ( bit ( cache_storable T 206 none ( cc `max-age=5` ) F F F F ) ) 0 )
    = f + f ( eq `response no-store` ( bit ( cache_storable T 200 none ( cc `no-store` ) F F F F ) ) 0 )
    = f + f ( eq `request no-store` ( bit ( cache_storable T 200 ( cc `no-store` ) none F F F F ) ) 0 )
    = f + f ( eq `private (shared cache)` ( bit ( cache_storable T 200 none ( cc `private, max-age=60` ) F F F F ) ) 0 )
    = f + f ( eq `Authorization` ( bit ( cache_storable T 200 none ( cc `max-age=60` ) F T F F ) ) 0 )
    = f + f ( eq `Authorization + public` ( bit ( cache_storable T 200 none ( cc `public, max-age=60` ) F T F F ) ) 1 )
    = f + f ( eq `Authorization + s-maxage` ( bit ( cache_storable T 200 none ( cc `s-maxage=60` ) F T F F ) ) 1 )
    = f + f ( eq `Authorization + an invalid s-maxage` ( bit ( cache_storable T 200 none ( cc `s-maxage="60` ) F T F F ) ) 0 )
    = f + f ( eq `Authorization + s-maxage=0` ( bit ( cache_storable T 200 none ( cc `s-maxage=0` ) F T F F ) ) 1 )
    = f + f ( eq `Set-Cookie` ( bit ( cache_storable T 200 none ( cc `max-age=60` ) F F T F ) ) 0 )
    = f + f ( eq `Vary: *` ( bit ( cache_storable T 200 none ( cc `max-age=60` ) F F F T ) ) 0 )
    = f + f ( eq `no-cache alone does not allow a 302` ( bit ( cache_storable T 302 none ( cc `no-cache` ) F F F F ) ) 0 )
    = f + f ( eq `no-cache on a 200: stored, validated on reuse` ( bit ( cache_storable T 200 none ( cc `no-cache` ) F F F F ) ) 1 )

    ( nurl_println `Freshness lifetime (§4.2.1, §4.2.2):` )
    = f + f ( eq `s-maxage over max-age` ( cache_lifetime ( cc `max-age=10, s-maxage=20` ) 200 1000 -1 -1 3600 ) 20 )
    = f + f ( eq `max-age over Expires` ( cache_lifetime ( cc `max-age=10` ) 200 1000 5000 -1 3600 ) 10 )
    = f + f ( eq `Expires - Date` ( cache_lifetime none 200 1000 1300 -1 3600 ) 300 )
    = f + f ( eq `Expires before Date` ( cache_lifetime none 200 1000 900 -1 3600 ) 0 )
    = f + f ( eq `invalid Expires` ( cache_lifetime none 200 1000 -2 -1 3600 ) 0 )
    = f + f ( eq `heuristic: 10 % of age` ( cache_lifetime none 200 1000 -1 0 3600 ) 100 )
    = f + f ( eq `heuristic capped` ( cache_lifetime none 200 1000000 -1 0 3600 ) 3600 )
    = f + f ( eq `no heuristic for 302` ( cache_lifetime none 302 1000 -1 0 3600 ) 0 )
    = f + f ( eq `heuristic for public 302` ( cache_lifetime ( cc `public` ) 302 1000 -1 0 3600 ) 100 )

    ( nurl_println `Age (§4.2.3):` )
    = f + f ( eq `resident only` ( cache_age 100 -1 100 100 160 ) 60 )
    = f + f ( eq `Age field + delay` ( cache_age 100 30 100 102 102 ) 32 )
    = f + f ( eq `apparent age wins` ( cache_age 50 -1 100 100 100 ) 50 )
    = f + f ( eq `clock skew: no negative` ( cache_age 200 -1 100 100 100 ) 0 )

    ( nurl_println `Reuse (§4, RFC 5861):` )
    : CacheCtl r60 ( cc `max-age=60` )
    = f + f ( eq `fresh` ( cache_decide none r60 60 10 F ) ( hc_fresh ) )
    = f + f ( eq `stale` ( cache_decide none r60 60 61 F ) ( hc_validate ) )
    = f + f ( eq `response no-cache` ( cache_decide none ( cc `no-cache, max-age=60` ) 60 1 F ) ( hc_validate ) )
    = f + f ( eq `request no-cache` ( cache_decide ( cc `no-cache` ) r60 60 1 F ) ( hc_validate ) )
    = f + f ( eq `Pragma: no-cache` ( cache_decide none r60 60 1 T ) ( hc_validate ) )
    = f + f ( eq `Pragma beside Cache-Control` ( cache_decide ( cc `max-stale` ) r60 60 1 T ) ( hc_fresh ) )
    = f + f ( eq `Pragma beside an empty Cache-Control` ( cache_decide ( cc `` ) r60 60 1 T ) ( hc_fresh ) )
    = f + f ( eq `request max-age` ( cache_decide ( cc `max-age=5` ) r60 60 10 F ) ( hc_validate ) )
    = f + f ( eq `request max-age=0 always validates` ( cache_decide ( cc `max-age=0` ) r60 60 0 F ) ( hc_validate ) )
    = f + f ( eq `request min-fresh` ( cache_decide ( cc `min-fresh=55` ) r60 60 10 F ) ( hc_validate ) )
    = f + f ( eq `request max-stale` ( cache_decide ( cc `max-stale=30` ) r60 60 80 F ) ( hc_stale ) )
    = f + f ( eq `max-stale too short` ( cache_decide ( cc `max-stale=10` ) r60 60 80 F ) ( hc_validate ) )
    = f + f ( eq `must-revalidate beats max-stale` ( cache_decide ( cc `max-stale` ) ( cc `max-age=60, must-revalidate` ) 60 80 F ) ( hc_validate ) )
    = f + f ( eq `s-maxage beats max-stale` ( cache_decide ( cc `max-stale` ) ( cc `s-maxage=60` ) 60 80 F ) ( hc_validate ) )
    : CacheCtl swr ( cc `max-age=60, stale-while-revalidate=30` )
    = f + f ( eq `stale-while-revalidate` ( cache_decide none swr 60 80 F ) ( hc_swr ) )
    = f + f ( eq `past stale-while-revalidate` ( cache_decide none swr 60 100 F ) ( hc_validate ) )
    = f + f ( eq `stale-if-error (response)` ( bit ( cache_stale_if_error none ( cc `stale-if-error=60` ) 30 ) ) 1 )
    = f + f ( eq `stale-if-error (request)` ( bit ( cache_stale_if_error ( cc `stale-if-error=60` ) none 30 ) ) 1 )
    = f + f ( eq `stale-if-error too stale` ( bit ( cache_stale_if_error none ( cc `stale-if-error=10` ) 30 ) ) 0 )
    = f + f ( eq `stale-if-error vs must-revalidate` ( bit ( cache_stale_if_error none ( cc `must-revalidate, stale-if-error=60` ) 30 ) ) 0 )
    = f + f ( eq `stale-if-error vs no-cache` ( bit ( cache_stale_if_error none ( cc `max-age=60, no-cache, stale-if-error=60` ) 30 ) ) 0 )

    ( nurl_println `Keys and Cache-Status:` )
    : ( Vec u ) k ( vec_new [u] )
    ( cache_key_base k T ( slice_of_str `Example.COM` ) ( slice_of_str `/a?b=1` ) )
    ( cache_key_field k ( slice_of_str `Accept-Encoding` ) ( slice_of_str `  gzip,   br ` ) )
    = f + f ( eqs `key` k `https://example.com/a?b=1\naccept-encoding:gzip,   br` )
    : ( Vec i ) names ( vec_new [i] )
    ( cache_vary_names ( slice_of_str `Accept-Encoding, , User-Agent` ) names )
    = f + f ( eq `vary names` / ( vec_len [i] names ) 2 2 )
    = f + f ( eq `second name at` ( vec_at [i] names 2 ) 19 )
    = f + f ( eq `Vary: *` ( bit ( cache_vary_star ( slice_of_str `Accept, *` ) ) ) 1 )
    = f + f ( eq `a*b is a field name` ( bit ( cache_vary_star ( slice_of_str `a*b` ) ) ) 0 )
    : ( Vec u ) st ( vec_new [u] )
    ( cache_status_hit st `nproxy` 42 )
    = f + f ( eqs `hit` st `nproxy; hit; ttl=42` )
    : ( Vec u ) st2 ( vec_new [u] )
    ( cache_status_fwd st2 `nproxy` `uri-miss` T F )
    = f + f ( eqs `miss` st2 `nproxy; fwd=uri-miss; stored` )
    = f + f ( eq `date` ( cache_date ( slice_of_str `Sun, 06 Nov 1994 08:49:37 GMT` ) ) 784111777 )
    = f + f ( eq `bad date` ( cache_date ( slice_of_str `soon` ) ) -2 )

    ( nurl_print `failures: ` )
    ( nurl_println_int f )
    ^ f
}
