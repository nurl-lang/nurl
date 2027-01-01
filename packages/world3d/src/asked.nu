// world3d/asked.nu — who may ask the servers of this package.

$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `deps/http/src/http.nu`

// The names a server answers to: the address it serves on, and those of `more`, with
// commas between them (a proxy in front of it has a name of its own).
@ asked_names s host s more → String {
    : ~ String o ( string_from host )
    ? > ( nurl_str_len more ) 0 { ( string_push_str o `,` ) ( string_push_str o more ) } {}
    ^ o
}

// `names`: what `asked_names` gives.
// Does the browser ask for a page of ours? One of another site may name this machine in a
// picture's address, or have a name of its own lead here: then the browser says so.
// A link that somebody follows to the page itself (`page`) is no harm.
@ from_us HttpRequest rq s names b page → b {
    : b opened & page ?? ( header_get . rq headers `Sec-Fetch-Dest` ) { T w → != 0 ( nurl_str_eq ( string_data w ) `document` ) F → F }
    ? opened {} { ?? ( header_get . rq headers `Sec-Fetch-Site` ) {
            T w → { ? | != 0 ( nurl_str_eq ( string_data w ) `same-origin` ) != 0 ( nurl_str_eq ( string_data w ) `none` ) {} { ^ F } }
            F → {}
        } }
    ^ ?? ( header_get . rq headers `Host` ) {
        T h → {
            : ( Slice u ) b ( string_bytes h )
            : i n ( slice_len [u] b )
            // without its port
            : ~ i end n
            ~ & > end 0 & >= ( slice_byte b - end 1 ) 48 <= ( slice_byte b - end 1 ) 57 { = end - end 1 }
            = end ? & > end 0 == ( slice_byte b ? > end 0 - end 1 0 ) 58 - end 1 n
            : ( Slice u ) name ( slice_window [u] b 0 end )
            | | ( slice_bytes_eq name ( slice_of_str `localhost` ) ) ( __is_named name names ) ( __is_address name )
        }
        F → F
    }
}

@ __is_named ( Slice u ) name s names → b {
    : ( Vec ( Slice u ) ) all ( bytes_split ( slice_of_str names ) 44 )
    ~ n all { ? & > ( slice_len [u] n ) 0 ( slice_bytes_eq n name ) { ^ T } {} }
    ^ F
}

// An address in numbers, which no name server gives out: 192.168.0.7 or [::1].
@ __is_address ( Slice u ) t → b {
    : i n ( slice_len [u] t )
    ? == n 0 { ^ F } {}
    ? == ( slice_byte t 0 ) 91 { ^ T } {}
    : ~ i k 0
    ~ < k n { : i c ( slice_byte t k ) ? | == c 46 & >= c 48 <= c 57 {} { ^ F } = k + k 1 }
    ^ T
}
