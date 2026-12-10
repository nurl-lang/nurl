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
//
// Byte ranges (RFC 9110 §14, stdlib/ext/http_range.nu): a GET with one
// Range field gets a 206 of that range by sendfile, several ranges a
// multipart/byteranges body whose parts each go by sendfile too, and a
// set with nothing in the file a 416. If-Range must name the file as it
// is by its strong ETag, or the whole file goes (a date cannot: see
// st_serve). Overlapping or nearby ranges are merged, and a field
// with more than `max_ranges` of them is ignored, so a request cannot
// make the answer larger than the file plus its framing.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/pfile.nu`
$ `stdlib/std/net.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/random.nu`
$ `stdlib/ext/http_range.nu`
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

// A path the static handler does not serve: a segment of `p` that
// starts with `.` (other than .well-known), or a backslash anywhere. A
// decoded `%5c` is a separator to Windows' file API, which resolves `..`
// across it: `/assets\..\..\secret.txt` passes the segment check and
// reaches outside the root. Refused on every platform, so a tree serves
// the same files wherever it runs.
@ st_hidden ( Vec u ) p → b {
    : ( Slice u ) b ( slice_from_vec [u] p )
    : i n ( slice_len [u] b )
    ? & > n 0 == ( slice_byte b - n 1 ) 92 { ^ T } {}
    : ~ i k 0
    ~ < + k 1 n {
        ? == ( slice_byte b k ) 92 { ^ T } {}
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

@ __st_hex ( Vec u ) o i x → v {
    // (before 1970: a sign, then the magnitude — etagc, and no
    // separator's byte)
    ? < x 0 {
        ( vec_push [u] o 45 )
        ( __st_hex_neg o x )
        ^ v
    } {}
    ? >= x 16 { ( __st_hex o / x 16 ) } {}
    : i d % x 16
    ( vec_push [u] o # u ? < d 10 + 48 d + 87 d )
}

// The digits of -x, x ≤ 0, taken as negatives so the least i64 has its
// own too.
@ __st_hex_neg ( Vec u ) o i x → v {
    ? <= x - 0 16 { ( __st_hex_neg o / x 16 ) } {}
    : i d - 0 % x 16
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

// Does If-None-Match (or If-Match: `kind`) name `etag`, or is it `*`?
// The field is `"*" / #entity-tag` (RFC 9110 13.1.1, 13.1.2), every line
// of it: `*` stands alone in its line, a list is tags (`W/` maybe)
// between commas and whitespace, empty elements allowed. If-None-Match
// compares weakly (GET and HEAD), If-Match strongly (`strong`: a `W/`
// tag matches nothing). A field that does not parse, anywhere, matches
// nothing — the request is answered in full, or, for If-Match, refused.
@ __st_tag_match ( Slice u ) b ( Vec i ) hs i n ( Slice u ) etag i kind b strong → b {
    : ~ b hit F
    : ~ i k 0
    ~ < k n {
        ? == ( hd_kind hs k ) kind {
            : ~ i ve + ( hd_value_off hs k ) ( hd_value_len hs k )
            : ~ i p ( hd_value_off hs k )
            ~ & < p ve | == ( slice_byte b p ) 32 == ( slice_byte b p ) 9 { = p + p 1 }
            ~ & > ve p | == ( slice_byte b - ve 1 ) 32 == ( slice_byte b - ve 1 ) 9 { = ve - ve 1 }
            ? & == - ve p 1 == ( slice_byte b p ) 42 { = hit T } {
                // a tag, then whitespace, then a comma or the end
                : ~ b need_sep F
                ~ < p ve {
                    : i c ( slice_byte b p )
                    ? | == c 32 == c 9 { = p + p 1 continue } {}
                    ? == c 44 { = need_sep F = p + p 1 continue } {}
                    ? need_sep { ^ F } {}
                    : ~ b weak F
                    ? & == c 87 & < + p 1 ve == ( slice_byte b + p 1 ) 47 {
                        = p + p 2
                        = weak T
                    } {}
                    ? | >= p ve != ( slice_byte b p ) 34 { ^ F } {}
                    : i qs p
                    : ~ i q + p 1
                    ~ & < q ve != ( slice_byte b q ) 34 {
                        // etagc: %x21 / %x23-7E / obs-text
                        : i ec ( slice_byte b q )
                        ? | < ec 33 == ec 127 { ^ F } {}
                        = q + q 1
                    }
                    ? >= q ve { ^ F } {}
                    // the opaque tag, its quotes included
                    ? & ! & strong weak ( slice_bytes_eq ( slice_window [u] b qs - + q 1 qs ) etag ) { = hit T } {}
                    = p + q 1
                    = need_sep T
                }
            }
        } {}
        = k + k 1
    }
    ^ hit
}

// May byte `c` of a path go into a Location field as it is? (RFC 3986
// pchar and `/`, `%` excepted: the path is a decoded one.)
@ __st_path_safe i c → b {
    ? | & >= c 97 <= c 122 | & >= c 65 <= c 90 & >= c 48 <= c 57 { ^ T } {}
    // unreserved, then sub-delims, ':', '@' and '/'
    ? | | | == c 45 == c 46 == c 95 == c 126 { ^ T } {}
    ? | | | | | == c 33 == c 36 == c 38 == c 39 == c 40 == c 41 { ^ T } {}
    ? | | | | | == c 42 == c 43 == c 44 == c 59 == c 61 == c 58 { ^ T } {}
    ^ | == c 64 == c 47
}

// A directory: asked for without its slash, a redirect to its slash-
// terminated self, the query kept and the path escaped again; asked for
// with it, its index was a directory too (403: no listing is made).
@ __st_dir inout Cx cx ( Slice u ) b ReqHead h b dir_req b head_only → b {
    ? dir_req { ^ ! ( sv_simple cx 403 `` `` . h close head_only ) } {}
    : String lv ( string_new )
    : ( Vec u ) np . cx npath
    : i n ( vec_len [u] np )
    : ~ i k 0
    ~ < k n {
        : i c # i ( vec_at [u] np k )
        ? ( __st_path_safe c ) { ( string_push_char lv c ) } {
            ( string_push_char lv 37 )
            : i hi / c 16
            : i lo % c 16
            ( string_push_char lv ? < hi 10 + 48 hi + 55 hi )
            ( string_push_char lv ? < lo 10 + 48 lo + 55 lo )
        }
        = k + k 1
    }
    ( string_push_char lv 47 )
    // the query as it came (a target's bytes are visible ASCII)
    : i te + . h t_off . h t_len
    : ~ i q . h t_off
    ~ & < q te != ( slice_byte b q ) 63 { = q + q 1 }
    ? < q te { ( string_push_window lv b q - te q ) } {}
    ^ ! ( sv_simple cx 301 `` ( string_data lv ) . h close head_only )
}

// The one field of `kind` in the head: its index, -1 when there is
// none, -2 when there are several.
@ __st_only ( Vec i ) hs i n i kind → i {
    : ~ i at -1
    : ~ i k 0
    ~ < k n {
        ? == ( hd_kind hs k ) kind {
            ? >= at 0 { ^ -2 } {}
            = at k
        } {}
        = k + k 1
    }
    ^ at
}

@ __st_value ( Slice u ) b ( Vec i ) hs i k → ( Slice u ) {
    ^ ( slice_window [u] b ( hd_value_off hs k ) ( hd_value_len hs k ) )
}

// A multipart boundary nobody can guess (so file bytes cannot be made
// to look like a part's delimiter): 24 hex digits from the OS's
// random source.
@ __st_boundary ( Vec u ) bd → v {
    : ~ i x ( rand_u64 )
    : ~ i y ( rand_u64 )
    : ~ i k 0
    ~ < k 24 {
        : i d & ? < k 12 x y 15
        ( vec_push [u] bd # u ? < d 10 + 48 d + 87 d )
        ? < k 12 { = x >> x 4 } { = y >> y 4 }
        = k + k 1
    }
}

// Serve the request from `loc.root`. Returns T when the connection must
// close (a write failed).
@ st_serve inout Cx cx ( Slice u ) b ReqHead h Location loc i max_ranges → b {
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
    // location's prefix — from a segment's start: a prefix without its
    // slash (`/static`) does not reach `/staticfoo` (a sibling of the
    // alias directory)
    : i from ? . loc alias ( string_len . loc path ) 0
    ? & & . loc alias < from pl & != ( vec_at [u] . cx npath - from 1 ) 47 != ( vec_at [u] . cx npath from ) 47 {
        ^ ! ( sv_simple cx 404 `` `` . h close head_only )
    } {}
    ? & . loc alias == ( vec_at [u] . cx npath - from 1 ) 47 { ( string_push_char fp 47 ) } {}
    ( string_push_window fp ( slice_from_vec [u] . cx npath ) from - pl from )
    : b dir_req == ( vec_at [u] . cx npath - pl 1 ) 47
    ? dir_req { ( string_append fp . loc index ) } {}
    // Opened first, then described by its descriptor: the length and the
    // validators are those of the bytes that will be sent, even when a
    // deploy renames a new file over the path meanwhile.
    // (an open that never waits: a FIFO with no writer there would hold
    // the worker before the check below can refuse it)
    : PFile f ?? ( pfile_open ( string_data fp ) PFILE_READ_NOWAIT ) {
        T x → x
        F _ → {
            // a directory (where one cannot be opened), or nothing there,
            // or nothing this process may read
            ?? ( fs_stat ( string_data fp ) ) {
                T st → {
                    ? == & . st mode 61440 16384 { ^ ( __st_dir cx b h dir_req head_only ) } {}
                    ^ ! ( sv_simple cx 403 `` `` . h close head_only )
                }
                F _ → { ^ ! ( sv_simple cx 404 `` `` . h close head_only ) }
            }
        }
    }
    : FileStat st ?? ( pfile_stat f ) {
        T x → x
        F _ → { ^ ! ( sv_simple cx 403 `` `` . h close head_only ) }
    }
    : i kind & . st mode 61440
    ? == kind 16384 { ^ ( __st_dir cx b h dir_req head_only ) } {}
    ? != kind 32768 { ^ ! ( sv_simple cx 404 `` `` . h close head_only ) } {}

    // validators: the modification time to the nanosecond the file system
    // keeps, and the length — a file replaced with bytes of the same
    // length still gets a new tag unless both happen in one clock tick,
    // or the copy keeps the old timestamp (`cp -p`, `rsync -t`: see the
    // README; nginx uses whole seconds)
    : ( Vec u ) etag ( vec_with_cap [u] 40 )
    ( vec_push [u] etag 34 )
    ( __st_hex etag . st mtime )
    ( vec_push [u] etag 46 )
    ( __st_hex etag . st mtime_ns )
    ( vec_push [u] etag 45 )
    ( __st_hex etag . st size )
    ( vec_push [u] etag 34 )
    // the preconditions in RFC 9110 13.2.2's order: If-Match, else
    // If-Unmodified-Since (false: 412); then If-None-Match, else
    // If-Modified-Since (false: 304)
    : ~ b failed F
    ? >= ( hd_find . cx hs ( hd_kind_if_match ) ) 0 {
        = failed ! ( __st_tag_match b . cx hs . h nhdr ( slice_from_vec [u] etag ) ( hd_kind_if_match ) T )
    } {
        ?? ( __st_field . cx hs b ( hd_kind_if_unmodified_since ) ) {
            T ius → {
                ?? ( http_date_parse ( string_data ius ) ) {
                    T t → { = failed < t . st mtime }
                    F _ → {}
                }
            }
            F → {}
        }
    }
    ? failed { ^ ! ( sv_simple cx 412 `` `` . h close head_only ) } {}
    : ~ b not_modified F
    ? >= ( hd_find . cx hs ( hd_kind_if_none_match ) ) 0 {
        = not_modified ( __st_tag_match b . cx hs . h nhdr ( slice_from_vec [u] etag ) ( hd_kind_if_none_match ) F )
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
    // Range (RFC 9110 §14.2): GET only, one Range field (two cannot both
    // be meant), and If-Range, when sent once, naming this very
    // representation (§13.1.5) — else the whole file goes
    : ~ i verdict ( range_whole )
    ? & > max_ranges 0 == m ( hd_method_get ) {
        : i rk ( __st_only . cx hs . h nhdr ( hd_kind_range ) )
        : i ik ( __st_only . cx hs . h nhdr ( hd_kind_if_range ) )
        ? & >= rk 0 != ik -2 {
            ( cx_date cx )
            // a date never validates here: Last-Modified has whole
            // seconds, and nothing tells this server that the file did
            // not change twice within one (§8.8.2.2) — a client holding
            // the first version would be sent ranges of the second. The
            // ETag (modification time to the nanosecond, and length) is
            // the strong validator.
            : b ok | < ik 0 ( range_if_range_ok ( __st_value b . cx hs ik ) ( slice_from_vec [u] etag ) ( string_bytes lm ) F )
            ? ok { = verdict ( range_eval ( __st_value b . cx hs rk ) . st size max_ranges . cx rg ) } {}
        } {}
    } {}
    ? == verdict ( range_unsatisfiable ) {
        ( sv_head_start cx 416 )
        : ( Vec u ) o . cx out
        ( bytes_extend_str o `Content-Range: ` )
        ( range_content_range_unsat o . st size )
        ( bytes_extend_str o ? . h close `\r\nContent-Length: 0\r\nConnection: close\r\n\r\n` `\r\nContent-Length: 0\r\n\r\n` )
        = . cx status 416
        = . cx sent 0
        ?? ( tcp_write_all . cx c o ) { T _ → { ^ . h close } F _ → { ^ T } }
    } {}
    : s ctype ( st_mime ( string_bytes fp ) )
    : b partial == verdict ( range_partial )
    : i nr ( vec_len [ByteRange] . cx rg )
    : ( Vec u ) bd ( vec_new [u] )
    ? & partial > nr 1 { ( __st_boundary bd ) } {}
    ( sv_head_start cx ? partial 206 200 )
    : ( Vec u ) o . cx out
    ( bytes_extend_str o `Content-Type: ` )
    ? & partial > nr 1 {
        ( bytes_extend_str o `multipart/byteranges; boundary=` )
        ( bytes_extend_bytes o bd )
    } { ( bytes_extend_str o ctype ) }
    ( bytes_extend_str o `\r\nContent-Length: ` )
    : ~ i blen . st size
    ? partial {
        = blen ? == nr 1 . ( vec_at [ByteRange] . cx rg 0 ) len ( range_multipart_length . cx rg ( vec_len [u] bd ) ( nurl_str_len ctype ) . st size )
    } {}
    ( bytes_push_int o blen )
    ? & partial == nr 1 {
        : ByteRange r ( vec_at [ByteRange] . cx rg 0 )
        ( bytes_extend_str o `\r\nContent-Range: ` )
        ( range_content_range o . r start . r len . st size )
    } {}
    ? > max_ranges 0 { ( bytes_extend_str o `\r\nAccept-Ranges: bytes` ) } {}
    ( bytes_extend_str o `\r\nLast-Modified: ` )
    ( bytes_extend_slice o ( string_bytes lm ) )
    ( bytes_extend_str o `\r\nETag: ` )
    ( bytes_extend_bytes o etag )
    ( bytes_extend_str o ? . h close `\r\nConnection: close\r\n\r\n` `\r\n\r\n` )
    = . cx status ? partial 206 200
    = . cx sent 0
    ? & partial > nr 1 {
        // each part: its delimiter and fields (after the head, or after
        // the part before), then its bytes from the file
        : ( Slice u ) bs ( slice_from_vec [u] bd )
        : ~ i k 0
        ~ < k nr {
            : ByteRange r ( vec_at [ByteRange] . cx rg k )
            // (the first part's framing rides with the response head,
            // which the log does not count)
            : i hl ( vec_len [u] o )
            ( range_part_head o bs ctype r . st size )
            ?? ( tcp_write_all . cx c o ) { T _ → {} F _ → { ^ T } }
            = . cx sent + . cx sent - ( vec_len [u] o ) hl
            ( vec_clear [u] o )
            ?? ( tcp_sendfile . cx c f . r start . r len ) {
                T n → {
                    = . cx sent + . cx sent n
                    ? < n . r len { ^ T } {}
                }
                F _ → { ^ T }
            }
            = k + k 1
        }
        ( range_multipart_end o bs )
        ?? ( tcp_write_all . cx c o ) { T _ → {} F _ → { ^ T } }
        = . cx sent + . cx sent ( vec_len [u] o )
        ^ . h close
    } {}
    ?? ( tcp_write_all . cx c o ) { T _ → {} F _ → { ^ T } }
    ? head_only { ^ . h close } {}
    : i from ? partial . ( vec_at [ByteRange] . cx rg 0 ) start 0
    ?? ( tcp_sendfile . cx c f from blen ) {
        T n → {
            = . cx sent n
            // the file shrank under us: the promised length was not sent
            ? < n blen { ^ T } {}
        }
        F _ → { ^ T }
    }
    ^ . h close
}
