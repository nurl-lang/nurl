// (AGORA-1314) A Response holds its finished request by value: the body
// http_body_str hands back is a borrow of the Response it came from, not
// a view of state a share could change. The program certifies,
// conditionally on the network calls and accessors it assumes.
$ `stdlib/ext/http.nu`

@ show Response r → v {
    : i blen ( nurl_str_len ( http_body_str r ) )
    ( nurl_print ( nurl_str_int blen ) )
    ( nurl_print ( nurl_str_int ( http_status r ) ) )
}

@ main → i {
    : !Response HttpErr g ( http_get `https://example.org/` )
    ?? g {
        T r → { ( show r ) }
        F _e → { ( nurl_print `error\n` ) }
    }
    ^ 0
}
