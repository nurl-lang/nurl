// tools/fuzz/libdiff.nu — the library's side of tools/fuzz/libdiff.py: one
// line in, the name of an operation and its arguments (bytes as hex,
// numbers in decimal); one line out, what the library made of them. The
// Python side makes the lines and knows the right answers.
//
//   =<hex> bytes   #<n> a number   f<bits> a float   T F a bool   ! an error

$ `stdlib/core/io.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bigint.nu`
$ `stdlib/std/btree.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/decimal.nu`
$ `stdlib/std/deflate.nu`
$ `stdlib/std/deque.nu`
$ `stdlib/std/encode.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/heap.nu`
$ `stdlib/std/int.nu`
$ `stdlib/std/ordmap.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/url.nu`
$ `stdlib/std/utf8.nu`
$ `stdlib/std/zstd.nu`
$ `stdlib/ext/cbor.nu`
$ `stdlib/ext/csv.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/ext/msgpack.nu`
$ `stdlib/ext/regex.nu`
$ `stdlib/ext/semver.nu`
$ `stdlib/ext/toml.nu`
$ `stdlib/ext/xml.nu`
$ `stdlib/ext/yaml.nu`

@ is s a s b → b { ^ != 0 ( nurl_str_eq a b ) }

// The arguments: number k, the bytes of argument k, the same as text.
@ int_at ( Vec String ) a i k → i { ^ ?? ( string_to_int ( vec_at [String] a k ) ) { T n → n F _ → 0 } }

@ b_of ( Vec String ) a i k → ( Vec u ) {
    ^ ?? ( bytes_from_hex ( string_data ( vec_at [String] a k ) ) ) { T v → v F _ → ( vec_new [u] ) }
}

@ arg ( Vec String ) a i k → String { ^ ( bytes_to_str ( b_of a k ) ) }

@ big s t → BigInt { ^ ?? ( bigint_from_string t ) { T x → x F _ → ( bigint_zero ) } }

@ dec s t → Decimal { ^ ?? ( dec_from_string t ) { T x → x F _ → ( dec_zero ) } }

// The answers.
@ out s t → v { ( nurl_println t ) }

@ hex_of String t → String {
    : ( Vec u ) v ( vec_new [u] )
    ( bytes_extend_slice v ( string_bytes t ) )
    ^ ( bytes_to_hex v )
}

@ hx ( Vec u ) v → v { ( nurl_print `=` ) ( out ( string_data ( bytes_to_hex v ) ) ) }

@ st String t → v { ( nurl_print `=` ) ( out ( string_data ( hex_of t ) ) ) }

@ num i n → v { ( nurl_print `#` ) ( nurl_println_int n ) }

@ bl b x → v { ( out ? x `T` `F` ) }

@ bad → v { ( out `!` ) }

@ fl f x → v { ( nurl_print `f` ) ( nurl_println_int ( nurl_f64_to_bits x ) ) }

@ cells ( Vec String ) v → v {
    ( nurl_print `[` )
    ~ c v { ( nurl_print ( string_data ( hex_of c ) ) ) ( nurl_print `,` ) }
    ( nurl_print `]` )
}

@ table CSVTable t → v {
    : ( Vec String ) hs ( csv_table_headers t ) ( nurl_print `[` ) ~ h hs { ( nurl_print ( string_data ( hex_of h ) ) ) ( nurl_print `,` ) } ( nurl_print `]` )
    : ~ i r 0
    ~ < r ( csv_table_n_rows t ) {
        ( nurl_print `[` )
        : ~ i c 0
        ~ < c ( csv_table_n_cells_in_row t r ) {
            ?? ( csv_table_get t r c ) { T x → { ( nurl_print ( string_data ( hex_of x ) ) ) } F → { ( nurl_print `?` ) } }
            ( nurl_print `,` )
            = c + c 1
        }
        ( nurl_print `]` )
        = r + r 1
    }
    ( nurl_println `` )
}

// (one of many on a line)
@ opt ? i o → v {
    ?? o { T x → { ( nurl_print_int x ) } F → { ( nurl_print `-` ) } }
    ( nurl_print ` ` )
}

: P { i k i at }

@ cmp i a i b → i { ^ - ? > a b 1 0 ? < a b 1 0 }

@ op s o ( Vec String ) a → v {
    : String x ? > ( vec_len [String] a ) 1 ( arg a 1 ) ( string_new )
    : s p ( string_data x )
    ? ( is o `fparse` ) { ?? ( float_parse p ) { T v → ( fl v ) F _ → ( bad ) } ^ v } {}
    ? ( is o `sfloat` ) { ?? ( string_to_float x ) { T v → ( fl v ) F → ( bad ) } ^ v } {}
    ? ( is o `ftos` ) { ( nurl_print `t` ) ( out ( float_to_string ( nurl_bits_to_f64 ( int_at a 1 ) ) ) ) ^ v } {}
    ? ( is o `jfloat` ) { ( nurl_print `t` ) ( out ( string_data ( json_stringify ( json_float ( nurl_bits_to_f64 ( int_at a 1 ) ) ) ) ) ) ^ v } {}
    ? ( is o `iparse` ) { ?? ( int_parse p ) { T v → ( num v ) F _ → ( bad ) } ^ v } {}
    ? ( is o `sint` ) { ?? ( string_to_int x ) { T v → ( num v ) F _ → ( bad ) } ^ v } {}
    ? ( is o `uvalid` ) { ( bl ( utf8_valid p ) ) ^ v } {}
    ? ( is o `ulen` ) { ( num ( utf8_len p ) ) ^ v } {}
    ? ( is o `urev` ) { ( st ( utf8_reverse p ) ) ^ v } {}
    ? ( is o `usub` ) { ( st ( utf8_substr p ( int_at a 2 ) ( int_at a 3 ) ) ) ^ v } {}
    ? ( is o `pdec` ) { ( st ( url_percent_decode p ) ) ^ v } {}
    ? ( is o `penc` ) { ( st ( url_percent_encode p ) ) ^ v } {}
    ? ( is o `b64e` ) { ( st ( b64_encode_vec ( b_of a 1 ) ) ) ^ v } {}
    ? ( is o `b64ue` ) { ( st ( b64_url_encode_vec ( b_of a 1 ) ) ) ^ v } {}
    ? ( is o `b64d` ) { ?? ( b64_decode_vec p ) { T v → ( hx v ) F _ → ( bad ) } ^ v } {}
    ? ( is o `b64ud` ) { ?? ( b64_url_decode_vec p ) { T v → ( hx v ) F _ → ( bad ) } ^ v } {}
    ? ( is o `b32e` ) { ( st ( b32_encode_vec ( b_of a 1 ) ) ) ^ v } {}
    ? ( is o `b32d` ) { ?? ( b32_decode p ) { T v → ( st v ) F _ → ( bad ) } ^ v } {}
    ? ( is o `hexd` ) { ?? ( bytes_from_hex p ) { T v → ( hx v ) F _ → ( bad ) } ^ v } {}
    : String y ? > ( vec_len [String] a ) 2 ( arg a 2 ) ( string_new )
    : s q ( string_data y )
    ? ( is o `badd` ) { ( st ( bigint_to_string ( bigint_add ( big p ) ( big q ) ) ) ) ^ v } {}
    ? ( is o `bsub` ) { ( st ( bigint_to_string ( bigint_sub ( big p ) ( big q ) ) ) ) ^ v } {}
    ? ( is o `bmul` ) { ( st ( bigint_to_string ( bigint_mul ( big p ) ( big q ) ) ) ) ^ v } {}
    ? ( is o `bdiv` ) { ( st ( bigint_to_string ( bigint_div ( big p ) ( big q ) ) ) ) ^ v } {}
    ? ( is o `brem` ) { ( st ( bigint_to_string ( bigint_rem ( big p ) ( big q ) ) ) ) ^ v } {}
    ? ( is o `bcmp` ) { ( num ( bigint_cmp ( big p ) ( big q ) ) ) ^ v } {}
    ? ( is o `bpow` ) { ( st ( bigint_to_string ( bigint_modpow ( big p ) ( big q ) ( big ( string_data ( arg a 3 ) ) ) ) ) ) ^ v } {}
    ? ( is o `binv` ) { ( st ( bigint_to_string ( bigint_modinv ( big p ) ( big q ) ) ) ) ^ v } {}
    ? ( is o `bparse` ) { ?? ( bigint_from_string p ) { T v → ( st ( bigint_to_string v ) ) F _ → ( bad ) } ^ v } {}
    ? ( is o `dparse` ) { ?? ( dec_from_string p ) { T v → ( st ( dec_to_string v ) ) F _ → ( bad ) } ^ v } {}
    ? ( is o `dadd` ) { ( st ( dec_to_string ( dec_add ( dec p ) ( dec q ) ) ) ) ^ v } {}
    ? ( is o `dsub` ) { ( st ( dec_to_string ( dec_sub ( dec p ) ( dec q ) ) ) ) ^ v } {}
    ? ( is o `dmul` ) { ( st ( dec_to_string ( dec_mul ( dec p ) ( dec q ) ) ) ) ^ v } {}
    ? ( is o `dcmp` ) { ( num ( dec_cmp ( dec p ) ( dec q ) ) ) ^ v } {}
    ? ( is o `dround` ) { ( st ( dec_to_string ( dec_round ( dec p ) ( int_at a 2 ) ) ) ) ^ v } {}
    ? ( is o `ddiv` ) { ?? ( dec_div ( dec p ) ( dec q ) ( int_at a 3 ) ) { T v → ( st ( dec_to_string v ) ) F _ → ( bad ) } ^ v } {}
    ? ( is o `dnorm` ) { ( st ( dec_to_string ( dec_normalize ( dec p ) ) ) ) ^ v } {}
    ? ( is o `tiso` ) { ( st ( time_format_iso ( time_from_unix ( int_at a 1 ) ) ) ) ^ v } {}
    ? ( is o `thttp` ) { ( st ( time_format_http ( time_from_unix ( int_at a 1 ) ) ) ) ^ v } {}
    ? ( is o `tfmt` ) { ( st ( time_format ( time_from_unix ( int_at a 2 ) ) p ) ) ^ v } {}
    ? ( is o `tyday` ) { ( num ( time_yday ( time_from_unix ( int_at a 1 ) ) ) ) ^ v } {}
    ? ( is o `tpiso` ) { ?? ( time_parse_iso p ) { T v → ( num v ) F _ → ( bad ) } ^ v } {}
    ? ( is o `tphttp` ) { ?? ( http_date_parse p ) { T v → ( num v ) F _ → ( bad ) } ^ v } {}
    ? ( is o `tp2822` ) { ?? ( rfc2822_parse p ) { T v → ( num v ) F _ → ( bad ) } ^ v } {}
    ? ( is o `norm` ) { ( st ( path_normalize p ) ) ^ v } {}
    ? ( is o `base` ) { ( st ( path_basename p ) ) ^ v } {}
    ? ( is o `dir` ) { ( st ( path_dirname p ) ) ^ v } {}
    ? ( is o `ext` ) { ( st ( path_extension p ) ) ^ v } {}
    ? ( is o `join` ) { ( st ( path_join p q ) ) ^ v } {}
    ? ( is o `trim` ) { ( st ( string_trim x ) ) ^ v } {}
    ? ( is o `split` ) { ( cells ( string_split x q ) ) ( out `` ) ^ v } {}
    ? ( is o `count` ) { ( num ( string_count x q ) ) ^ v } {}
    ? ( is o `index` ) { ?? ( string_index_of x q ) { T v → ( num v ) F → ( num -1 ) } ^ v } {}
    ? ( is o `repl` ) { ( st ( string_replace x q ( string_data ( arg a 3 ) ) ) ) ^ v } {}
    ? ( is o `lower` ) { ( st ( string_to_lower x ) ) ^ v } {}
    ? ( is o `json` ) { ?? ( json_parse_bytes ( b_of a 1 ) ) { T v → ( st ( json_stringify v ) ) F _ → ( bad ) } ^ v } {}
    ? ( is o `defl` ) { ( hx ( deflate ( b_of a 1 ) ) ) ^ v } {}
    ? ( is o `infl` ) { ?? ( inflate ( b_of a 1 ) ) { T v → ( hx v ) F _ → ( bad ) } ^ v } {}
    ? ( is o `zenc` ) { ( hx ( zstd_encode_at ( b_of a 1 ) ( int_at a 2 ) ) ) ^ v } {}
    ? ( is o `zrt` ) { : ( Vec u ) d ( b_of a 1 ) ?? ( zstd_decode ( zstd_encode_at d ( int_at a 2 ) ) ) { T v → ( bl ( bytes_eq v d ) ) F _ → ( bad ) } ^ v } {}
    ? ( is o `crc` ) { ( num ( crc32 ( b_of a 1 ) ) ) ^ v } {}
    ? ( is o `adler` ) { ( num ( adler32 ( b_of a 1 ) ) ) ^ v } {}
    ? ( is o `csv` ) {
        : CSVReader r ( csv_reader_new x )
        : ~ b more T
        ~ more { ?? ( csv_reader_next r ) { T row → { ( cells row ) } F → { = more F } } }
        ( out `` ) ^ v
    } {}
    ? ( is o `re` ) {
        ?? ( regex_compile p ) {
            T r → {
                ?? ( regex_find r q ) { T m → { ( nurl_print `m` ) ( nurl_print_int . m start ) ( nurl_print `,` ) ( nurl_println_int + . m start . m len ) } F → { ( out `none` ) } }
            }
            F _ → ( bad )
        }
        ^ v
    } {}
    ? ( is o `svcmp` ) {
        ?? ( semver_parse p ) { T u → ?? ( semver_parse q ) { T w → ( num ( semver_compare u w ) ) F _ → ( bad ) } F _ → ( bad ) }
        ^ v
    } {}
    ? ( is o `yrt` ) { ?? ( json_parse_bytes ( b_of a 1 ) ) { T j → {
                : String y ( yaml_stringify j )
                ?? ( yaml_parse ( string_data y ) ) { T k → ( st ( json_stringify k ) ) F _ → { ( nurl_print `?` ) ( st y ) } }
            } F _ → ( bad ) } } {}
    ? ( is o `yout` ) { ?? ( json_parse_bytes ( b_of a 1 ) ) { T j → ( st ( yaml_stringify j ) ) F _ → ( bad ) } } {}
    ? ( is o `yin` ) { ?? ( yaml_parse p ) { T k → ( st ( json_stringify k ) ) F _ → ( bad ) } } {}
    ? ( is o `toml` ) { ?? ( toml_parse p ) { T k → ( st ( toml_stringify k ) ) F _ → ( bad ) } } {}
    ? ( is o `cenc` ) { ?? ( json_parse_bytes ( b_of a 1 ) ) { T j → { ?? ( cbor_encode j ) { T v → ( hx v ) F _ → ( bad ) } } F _ → ( bad ) } } {}
    ? ( is o `cdec` ) { ?? ( cbor_decode ( b_of a 1 ) ) { T j → ( st ( json_stringify j ) ) F _ → ( bad ) } } {}
    ? ( is o `menc` ) { ?? ( json_parse_bytes ( b_of a 1 ) ) { T j → { ?? ( msgpack_encode j ) { T v → ( hx v ) F _ → ( bad ) } } F _ → ( bad ) } } {}
    ? ( is o `mdec` ) { ?? ( msgpack_decode ( b_of a 1 ) ) { T j → ( st ( json_stringify j ) ) F _ → ( bad ) } } {}
    ? ( is o `xml` ) { ?? ( xml_parse p ) { T x → ( st ( xml_stringify x ) ) F _ → ( bad ) } } {}
    ? ( is o `tz` ) { ?? ( tz_parse p ) { T z → { ( nurl_print `#` ) ( nurl_println_int ( tz_offset_at z ( int_at a 2 ) ) ) } F _ → ( bad ) } } {}
    ? ( is o `sort` ) {
        : ( Vec P ) v ( vec_new [P] )
        : ~ i k 1
        ~ < k ( vec_len [String] a ) { ( vec_push [P] v @ P { ( int_at a k ) k } ) = k + k 1 }
        ( sort_by [P] v \ P x P y → i { ^ ( cmp . x k . y k ) } )
        ~ p v { ( nurl_print_int . p k ) ( nurl_print `:` ) ( nurl_print_int . p at ) ( nurl_print ` ` ) }
        ( nurl_println `` )
    } {}
    ? | | ( is o `hmap` ) ( is o `bmap` ) ( is o `omap` ) {
        : i which ? ( is o `hmap` ) 0 ? ( is o `bmap` ) 1 2
        : ( HashMap i i ) h ( map_new [i i] )
        : ( BTree i i ) t ( btree_new [i i] )
        : ( OrdMap i i ) m ( ordmap_new [i i] )
        : ( @ i i i ) c \ i x i y → i { ^ ( cmp x y ) }
        : ( @ i i ) hf \ i x → i { ^ ( hash_int x ) }
        : ( @ b i i ) ef \ i x i y → b { ^ ( eq_int x y ) }
        : ~ i k 1
        ~ < + k 2 ( vec_len [String] a ) {
            : i w ( int_at a k )
            : i key ( int_at a + k 1 )
            : i val ( int_at a + k 2 )
            ? == w 0 { ( opt ? == which 0 ( map_set [i i] h key val hf ef ) ? == which 1 ( btree_set [i i] t key val c ) ( ordmap_set [i i] m key val c ) ) } {}
            ? == w 1 { ( opt ? == which 0 ( map_remove [i i] h key hf ef ) ? == which 1 ( btree_remove [i i] t key c ) ( ordmap_remove [i i] m key c ) ) } {}
            ? == w 2 { ( opt ? == which 0 ( map_get [i i] h key hf ef ) ? == which 1 ( btree_get [i i] t key c ) ( ordmap_get [i i] m key c ) ) } {}
            ? == w 3 { ( nurl_print_int ? == which 0 ( map_len [i i] h ) ? == which 1 ( btree_len [i i] t ) ( ordmap_len [i i] m ) ) ( nurl_print ` ` ) } {}
            ? & == w 4 != which 0 { ( opt ? == which 1 ( btree_key_at [i i] t key ) ( ordmap_key_at [i i] m key ) ) ( opt ? == which 1 ( btree_min_key [i i] t ) ( ordmap_min_key [i i] m ) ) ( opt ? == which 1 ( btree_max_key [i i] t ) ( ordmap_max_key [i i] m ) ) } {}
            = k + k 3
        }
        ( nurl_println `` )
    } {}
    ? ( is o `heap` ) {
        : ( Heap i ) h ( heap_new [i] )
        : ( @ i i i ) c \ i x i y → i { ^ ( cmp x y ) }
        : ~ i k 1
        ~ < k ( vec_len [String] a ) {
            ? ( is ( string_data ( vec_at [String] a k ) ) `p` ) { ( opt ( heap_pop [i] h c ) ) } { ( heap_push [i] h ( int_at a k ) c ) }
            = k + k 1
        }
        ( nurl_println `` )
    } {}
    ? ( is o `deque` ) {
        : ( Deque i ) d ( deque_new [i] )
        : ~ i k 1
        ~ < + k 1 ( vec_len [String] a ) {
            : i w ( int_at a k )
            : i x ( int_at a + k 1 )
            ? == w 0 { ( deque_push_back [i] d x ) } {}
            ? == w 1 { ( deque_push_front [i] d x ) } {}
            ? == w 2 { ( opt ( deque_pop_front [i] d ) ) } {}
            ? == w 3 { ( opt ( deque_pop_back [i] d ) ) } {}
            ? == w 4 { ( opt ( deque_get [i] d x ) ) } {}
            ? == w 5 { ( nurl_print_int ( deque_len [i] d ) ) ( nurl_print ` ` ) } {}
            = k + k 2
        }
        ( nurl_println `` )
    } {}
    ? ( is o `ctab` ) {
        : CSVTable t ( csv_table_from_string ( string_clone x ) )
        ? ! ( csv_table_ok t ) { ( bad ) } {
            ( table t )
        }
    } {}
    // (rows written into a text)
    ? ( is o `cout` ) {
        ?? ( csv_parse x ) { T rows → { ( st ( csv_write rows ) ) } F _ → { ( bad ) } }
    } {}
    // (the first column alone, twice)
    ? ( is o `csel` ) {
        : CSVTable t ( csv_table_from_string x )
        ? ! ( csv_table_ok t ) { ( bad ) } {
            : ( Vec String ) first ( vec_new [String] )
            ( vec_push [String] first ( vec_at [String] ( csv_table_headers t ) 0 ) )
            ( table ( csv_table_select_cols ( csv_table_select_cols t first ) first ) )
        }
    } {}
}

@ main → i {
    ~ ! ( stdin_eof ) {
        : String l ( read_line )
        ? > ( string_len l ) 0 {
            : ( Vec String ) a ( string_split l ` ` )
            ( op ( string_data ( vec_at [String] a 0 ) ) a )
        } {}
    }
    ^ 0
}
