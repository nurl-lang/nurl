// packages/nproxy/src/static.nu — files from a root directory.
//
// The file goes from the page cache to the socket with sendfile(2) (on TLS
// with kTLS too; otherwise through one 64 KB buffer, std/net.nu): its
// bytes never pass through this process. The path is the normalised one
// the location was chosen by (ctx.nu), so `..` cannot leave the root;
// segments starting with `.` are not served (`.git`, `.env`), except
// `.well-known` (RFC 8615). A directory answers with its index file, or
// a redirect to its slash-terminated self.
//
// Conditional requests: an ETag of mtime and size, as nginx makes them,
// and Last-Modified; If-None-Match, else If-Modified-Since, answer 304.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/pfile.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/time.nu`
$ `head.nu`
$ `config.nu`
$ `ctx.nu`

// Content-Type for the extension of `p` (the path's last segment).
@ st_mime ( Slice u ) b → s {
    : i n ( slice_len [u] b )
    : ~ i k - n 1
    ~ & >= k 0 & != ( slice_byte b k ) 46 != ( slice_byte b k ) 47 { = k - k 1 }
    ? | < k 0 == ( slice_byte b k ) 47 { ^ `application/octet-stream` } {}
    : i s + k 1
    : i l - n s
    ? ( hd_ci_eq b s l `html` ) { ^ `text/html; charset=utf-8` } {}
    ? ( hd_ci_eq b s l `css` ) { ^ `text/css; charset=utf-8` } {}
    ? ( hd_ci_eq b s l `js` ) { ^ `text/javascript; charset=utf-8` } {}
    ? ( hd_ci_eq b s l `mjs` ) { ^ `text/javascript; charset=utf-8` } {}
    ? ( hd_ci_eq b s l `json` ) { ^ `application/json` } {}
    ? ( hd_ci_eq b s l `txt` ) { ^ `text/plain; charset=utf-8` } {}
    ? ( hd_ci_eq b s l `svg` ) { ^ `image/svg+xml` } {}
    ? ( hd_ci_eq b s l `png` ) { ^ `image/png` } {}
    ? ( hd_ci_eq b s l `jpg` ) { ^ `image/jpeg` } {}
    ? ( hd_ci_eq b s l `jpeg` ) { ^ `image/jpeg` } {}
    ? ( hd_ci_eq b s l `gif` ) { ^ `image/gif` } {}
    ? ( hd_ci_eq b s l `webp` ) { ^ `image/webp` } {}
    ? ( hd_ci_eq b s l `avif` ) { ^ `image/avif` } {}
    ? ( hd_ci_eq b s l `ico` ) { ^ `image/x-icon` } {}
    ? ( hd_ci_eq b s l `wasm` ) { ^ `application/wasm` } {}
    ? ( hd_ci_eq b s l `woff2` ) { ^ `font/woff2` } {}
    ? ( hd_ci_eq b s l `woff` ) { ^ `font/woff` } {}
    ? ( hd_ci_eq b s l `xml` ) { ^ `application/xml` } {}
    ? ( hd_ci_eq b s l `pdf` ) { ^ `application/pdf` } {}
    ? ( hd_ci_eq b s l `mp4` ) { ^ `video/mp4` } {}
    ? ( hd_ci_eq b s l `webm` ) { ^ `video/webm` } {}
    ? ( hd_ci_eq b s l `mp3` ) { ^ `audio/mpeg` } {}
    ? ( hd_ci_eq b s l `map` ) { ^ `application/json` } {}
    ? ( hd_ci_eq b s l `md` ) { ^ `text/markdown; charset=utf-8` } {}
    ^ `application/octet-stream`
}

// A segment of `p` that starts with `.` (other than .well-known).
@ st_hidden ( Vec u ) p → b {
    : ( Slice u ) b ( slice_from_vec [u] p )
    : i n ( slice_len [u] b )
    : ~ i k 0
    ~ < + k 1 n {
        ? & == ( slice_byte b k ) 47 == ( slice_byte b + k 1 ) 46 {
            ? ! ( hd_ci_eq b + k 2 ( __st_seg_len b + k 2 ) `well-known` ) { ^ T } {}
        } {}
        = k + k 1
    }
    ^ F
}

@ __st_seg_len ( Slice u ) b i from → i {
    : i n ( slice_len [u] b )
    : ~ i k from
    ~ & < k n != ( slice_byte b k ) 47 { = k + k 1 }
    ^ - k from
}

@ __st_hex ( Vec u ) o i v → v {
    ? >= v 16 { ( __st_hex o / v 16 ) } {}
    : i d % v 16
    ( vec_push [u] o # u ? < d 10 + 48 d + 87 d )
}

// The field `kind`'s value as a String (for the date parser).
@ __st_field ( Vec i ) hs ( Slice u ) b i kind → ?String {
    : i k ( hd_find hs kind )
    ? < k 0 { ^ @ ?String { F } } {}
    : String v ( string_new )
    ( string_push_window v b ( hd_value_off hs k ) ( hd_value_len hs k ) )
    ^ @ ?String { T v }
}

// Serve the request from `loc.root`. Returns T when the connection must
// close (a write failed).
@ st_serve inout Cx cx ( Slice u ) b ReqHead h Location loc → b {
    : i m . h method
    : b head_only == m ( hd_method_head )
    ? & != m ( hd_method_get ) ! head_only {
        ( sv_head_start cx 405 )
        ( bytes_extend_str . cx out `Allow: GET, HEAD\r\nContent-Length: 0\r\n\r\n` )
        = . cx status 405
        = . cx sent 0
        ?? ( tcp_write_all . cx c . cx out ) { T _ → { ^ . h close } F _ → { ^ T } }
    } {}
    ? ( st_hidden . cx npath ) { ^ ! ( sv_simple cx 404 `` `` . h close head_only ) } {}
    : String fp ( string_clone . loc root )
    : i pl ( vec_len [u] . cx npath )
    // root: the whole path below the directory; alias: what follows the
    // location's prefix
    : i from ? . loc alias ( string_len . loc path ) 0
    ? & . loc alias == ( vec_at [u] . cx npath - from 1 ) 47 { ( string_push_char fp 47 ) } {}
    ( string_push_window fp ( slice_from_vec [u] . cx npath ) from - pl from )
    : b dir_req == ( vec_at [u] . cx npath - pl 1 ) 47
    ? dir_req { ( string_append fp . loc index ) } {}
    : FileStat st ?? ( fs_stat ( string_data fp ) ) {
        T x → x
        F _ → { ^ ! ( sv_simple cx 404 `` `` . h close head_only ) }
    }
    : i kind & . st mode 61440
    ? == kind 16384 {
        // a directory asked for without its slash
        : String loc_v ( string_new )
        ( string_push_window loc_v ( slice_from_vec [u] . cx npath ) 0 pl )
        ( string_push_char loc_v 47 )
        ^ ! ( sv_simple cx 301 `` ( string_data loc_v ) . h close head_only )
    } {}
    ? != kind 32768 { ^ ! ( sv_simple cx 404 `` `` . h close head_only ) } {}

    // validators
    : ( Vec u ) etag ( vec_with_cap [u] 40 )
    ( vec_push [u] etag 34 )
    ( __st_hex etag . st mtime )
    ( vec_push [u] etag 45 )
    ( __st_hex etag . st size )
    ( vec_push [u] etag 34 )
    : ~ b not_modified F
    : i inm ( hd_find . cx hs ( hd_kind_if_none_match ) )
    ? >= inm 0 {
        : ( Slice u ) v ( slice_window [u] b ( hd_value_off . cx hs inm ) ( hd_value_len . cx hs inm ) )
        = not_modified | ( slice_bytes_eq v ( slice_from_vec [u] etag ) ) & == ( slice_len [u] v ) 1 == ( slice_byte v 0 ) 42
    } {
        ?? ( __st_field . cx hs b ( hd_kind_if_modified_since ) ) {
            T ims → {
                ?? ( http_date_parse ( string_data ims ) ) {
                    T t → { = not_modified >= t . st mtime }
                    F _ → {}
                }
            }
            F → {}
        }
    }
    : String lm ( time_format_http ( time_from_unix . st mtime ) )
    ? not_modified {
        ( sv_head_start cx 304 )
        : ( Vec u ) o . cx out
        ( bytes_extend_str o `ETag: ` )
        ( bytes_extend_bytes o etag )
        ( bytes_extend_str o `\r\nLast-Modified: ` )
        ( bytes_extend_slice o ( string_bytes lm ) )
        ( bytes_extend_str o ? . h close `\r\nConnection: close\r\n\r\n` `\r\n\r\n` )
        = . cx status 304
        = . cx sent 0
        ?? ( tcp_write_all . cx c o ) { T _ → { ^ . h close } F _ → { ^ T } }
    } {}
    : PFile f ?? ( pfile_open ( string_data fp ) PFILE_READ ) {
        T x → x
        F _ → { ^ ! ( sv_simple cx 403 `` `` . h close head_only ) }
    }
    ( sv_head_start cx 200 )
    : ( Vec u ) o . cx out
    ( bytes_extend_str o `Content-Type: ` )
    ( bytes_extend_str o ( st_mime ( string_bytes fp ) ) )
    ( bytes_extend_str o `\r\nContent-Length: ` )
    ( bytes_push_int o . st size )
    ( bytes_extend_str o `\r\nLast-Modified: ` )
    ( bytes_extend_slice o ( string_bytes lm ) )
    ( bytes_extend_str o `\r\nETag: ` )
    ( bytes_extend_bytes o etag )
    ( bytes_extend_str o ? . h close `\r\nConnection: close\r\n\r\n` `\r\n\r\n` )
    = . cx status 200
    = . cx sent 0
    ?? ( tcp_write_all . cx c o ) { T _ → {} F _ → { ^ T } }
    ? head_only { ^ . h close } {}
    ?? ( tcp_sendfile . cx c f 0 . st size ) {
        T n → {
            = . cx sent n
            // the file shrank under us: the promised length was not sent
            ? < n . st size { ^ T } {}
        }
        F _ → { ^ T }
    }
    ^ . h close
}
