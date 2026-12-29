// The library rows: `lib ROW FILE REPS` does one row's work REPS times and
// prints `checksum best_ns out_bytes`. A row's timer covers the work alone:
// the input is read, the numbers drawn and the result checked outside it.
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/deflate.nu`
$ `stdlib/std/encode.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/hash_sha256.nu`
$ `stdlib/std/hash_blake3.nu`
$ `stdlib/std/hash_xxh64.nu`
$ `stdlib/ext/compress.nu`
$ `stdlib/ext/csv.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/ext/json_doc.nu`
$ `stdlib/ext/regex.nu`
$ `packages/image/src/image.nu`

: Walk { f sum i bytes i nodes }

// What one run of a row leaves: its time, checksum and output size.
: Shot { i ns i sum i out }

@ die s what → v {
    ( nurl_eprintln what )
    ( nurl_exit 1 )
}

@ walk Json j inout Walk w → v {
    = . w nodes + . w nodes 1
    ?? j {
        JNum _ → { = . w sum + . w sum ?? ( json_num_as_f j ) { T x → x F → 0.0 } }
        JStr t → { = . w bytes + . w bytes ( string_len t ) }
        JArr v → {
            : i n ( vec_len [Json] v )
            : ~ i k 0
            ~ < k n { ( walk ( vec_at [Json] v k ) w ) = k + k 1 }
        }
        JObj d → {
            : i n ( dict_len [Json] d )
            : ~ i k 0
            ~ < k n {
                : ( DictEntry Json ) e ( dict_entry_at [Json] d k )
                = . w bytes + . w bytes ( string_len . e key )
                ( walk . e val w )
                = k + k 1
            }
        }
        _ → {}
    }
}

@ walk_sum Json j → i {
    : ~ Walk w @ Walk { 0.0 0 0 }
    ( walk j w )
    ^ ^^ ( f64_to_bits . w sum ) + * . w nodes 1000003 . w bytes
}

@ walk_doc JsonDoc d JsonAt v inout Walk w → v {
    = . w nodes + . w nodes 1
    ?? ( json_at_kind v ) {
        JkNum → { = . w sum + . w sum ?? ( json_doc_num d v ) { T x → x F → 0.0 } }
        JkStr → { = . w bytes + . w bytes ( slice_len [u] ( json_doc_str d v ) ) }
        JkArr → {
            : i n ( json_at_len v )
            : ~ JsonAt m ( json_doc_first d v )
            : ~ i k 0
            ~ < k n {
                ( walk_doc d m w )
                = m ( json_doc_next d m )
                = k + k 1
            }
        }
        JkObj → {
            : i n ( json_at_len v )
            : ~ JsonAt m ( json_doc_first d v )
            : ~ i k 0
            ~ < k n {
                = . w bytes + . w bytes ( slice_len [u] ( json_doc_key d m ) )
                ( walk_doc d m w )
                = m ( json_doc_next d m )
                = k + k 1
            }
        }
        _ → {}
    }
}

@ le8 ( Vec u ) d → i {
    : ~ i v 0
    : ~ i k 7
    ~ >= k 0 { = v | << v 8 # i ( vec_at [u] d k ) = k - k 1 }
    ^ v
}

@ is_word u c → b { ^ | & >= c 97 <= c 122 & >= c 48 <= c 57 }

@ word_freq ( Vec u ) data → ( HashMap String i ) {
    : ( @ i String ) hash \ String k → i { ^ ( hash_bytes ( string_bytes k ) ) }
    : ( @ b String String ) eq \ String a String b → b { ^ ( string_eq a b ) }
    : ( HashMap String i ) counts ( map_new [String i] )
    : i n ( vec_len [u] data )
    : ( Vec u ) low ( vec_with_cap [u] n )
    : ~ i at 0
    ~ < at n {
        : u c ( vec_at [u] data at )
        ( vec_push [u] low ? & >= c 65 <= c 90 + c # u 32 c )
        = at + at 1
    }
    : ( Slice u ) text ( slice_from_vec [u] low )
    = at 0
    ~ < at n {
        ~ & < at n ! ( is_word ( vec_at [u] low at ) ) { = at + at 1 }
        : i from at
        ~ & < at n ( is_word ( vec_at [u] low at ) ) { = at + at 1 }
        ? > at from {
            : String w ( string_from_slice text from - at from )
            : i seen ?? ( map_get [String i] counts w hash eq ) { T k → k F → 0 }
            ( map_set [String i] counts w + seen 1 hash eq )
        } {}
    }
    ^ counts
}

// (The matches go into the same Vec every time: its growth is not the regex's.)
@ regex_row s pattern ( Vec u ) data ( Vec Match ) spans → Shot {
    : Regex re ?? ( regex_compile pattern ) { T r → r F _ → { ( die `regex` ) ^ @ Shot { 0 0 0 } } }
    ( vec_clear [Match] spans )
    : i t0 ( monotonic_ns )
    ( regex_find_all_in re ( slice_from_vec [u] data ) spans )
    : i ns - ( monotonic_ns ) t0
    : i n ( vec_len [Match] spans )
    : ~ i sum 0
    : ~ i k 0
    ~ < k n {
        : Match x ( vec_at [Match] spans k )
        = sum + sum + * . x start 2 . x len
        = k + k 1
    }
    ^ @ Shot { ns sum n }
}

@ json_of String text → Json {
    ^ ?? ( json_parse_slice ( string_bytes text ) ) {
        T j → j
        F _ → { ( die `json` ) ^ ( json_null ) }
    }
}

@ row s name ( Vec u ) data String text ( Vec ( Slice u ) ) lines ( Vec i ) ints ( Vec Match ) spans → Shot {
    ? != 0 ( nurl_str_eq name `re_literal` ) { ^ ( regex_row `ERROR parser` data spans ) } {}
    ? != 0 ( nurl_str_eq name `re_mixed` ) { ^ ( regex_row `took [0-9]+ms user=[a-z]+[0-9]+@` data spans ) } {}
    ? != 0 ( nurl_str_eq name `re_class` ) { ^ ( regex_row `[0-9]+\\.[0-9]+\\.[0-9]+\\.[0-9]+` data spans ) } {}
    ? != 0 ( nurl_str_eq name `re_alt` ) {
        ^ ( regex_row `(kernel|compiler|protocol) (cache|thread|index)` data spans )
    } {}
    ? != 0 ( nurl_str_eq name `re_words` ) { ^ ( regex_row `[A-Za-z]+` data spans ) } {}
    : i t0 ( monotonic_ns )
    ? != 0 ( nurl_str_eq name `json_parse` ) {
        : Json j ( json_of text )
        : i ns - ( monotonic_ns ) t0
        ^ @ Shot { ns ( walk_sum j ) 0 }
    } {}
    ? != 0 ( nurl_str_eq name `json_walk` ) {
        : ~ i sum 0
        {
            : Json j ( json_of text )
            = sum ( walk_sum j )
        }
        ^ @ Shot { - ( monotonic_ns ) t0 sum 0 }
    } {}
    ? != 0 ( nurl_str_eq name `json_doc` ) {
        : ~ Walk w @ Walk { 0.0 0 0 }
        ?? ( json_doc ( slice_from_vec [u] data ) ) {
            T doc → { ( walk_doc doc ( json_doc_root doc ) w ) }
            F _ → { ( die `json` ) }
        }
        ^ @ Shot { - ( monotonic_ns ) t0 ^^ ( f64_to_bits . w sum ) + * . w nodes 1000003 . w bytes 0 }
    } {}
    ? != 0 ( nurl_str_eq name `json_filter` ) {
        : ( Vec u ) out ( vec_new [u] )
        {
            : Json j ( json_of text )
            : i n ( json_arr_len j )
            : ~ i k 0
            ~ < k n {
                ?? ( json_arr_get j k ) {
                    T e → {
                        ?? ( json_obj_get e `level` ) {
                            T l → {
                                ? != 0 ( nurl_str_eq ( json_str_data l ) `error` ) {
                                    ( json_write out e )
                                    ( vec_push [u] out # u 10 )
                                } {}
                            }
                            F → {}
                        }
                    }
                    F → {}
                }
                = k + k 1
            }
        }
        : i ns - ( monotonic_ns ) t0
        ^ @ Shot { ns ( crc32 out ) ( vec_len [u] out ) }
    } {}
    ? != 0 ( nurl_str_eq name `deflate` ) {
        : ( Vec u ) z ( deflate data )
        : i ns - ( monotonic_ns ) t0
        : ( Vec u ) back ?? ( inflate z ) { T b → b F _ → { ( die `inflate` ) ^ @ Shot { 0 0 0 } } }
        ^ @ Shot { ns ( crc32 back ) ( vec_len [u] z ) }
    } {}
    ? != 0 ( nurl_str_eq name `deflate1` ) {
        : ( Vec u ) z ( deflate_at data 1 )
        : i ns - ( monotonic_ns ) t0
        : ( Vec u ) back ?? ( inflate z ) { T b → b F _ → { ( die `inflate` ) ^ @ Shot { 0 0 0 } } }
        ^ @ Shot { ns ( crc32 back ) ( vec_len [u] z ) }
    } {}
    ? != 0 ( nurl_str_eq name `deflate9` ) {
        : ( Vec u ) z ( deflate_at data 9 )
        : i ns - ( monotonic_ns ) t0
        : ( Vec u ) back ?? ( inflate z ) { T b → b F _ → { ( die `inflate` ) ^ @ Shot { 0 0 0 } } }
        ^ @ Shot { ns ( crc32 back ) ( vec_len [u] z ) }
    } {}
    ? != 0 ( nurl_str_eq name `inflate` ) {
        : ( Vec u ) back ?? ( inflate data ) { T b → b F _ → { ( die `inflate` ) ^ @ Shot { 0 0 0 } } }
        : i ns - ( monotonic_ns ) t0
        ^ @ Shot { ns ( crc32 back ) ( vec_len [u] back ) }
    } {}
    ? != 0 ( nurl_str_eq name `zstd_c` ) {
        : ( Vec u ) z ?? ( zstd_compress data ) { T b → b F _ → { ( die `zstd` ) ^ @ Shot { 0 0 0 } } }
        : i ns - ( monotonic_ns ) t0
        : ( Vec u ) back ?? ( zstd_decompress z ) { T b → b F _ → { ( die `zstd` ) ^ @ Shot { 0 0 0 } } }
        ^ @ Shot { ns ( crc32 back ) ( vec_len [u] z ) }
    } {}
    ? != 0 ( nurl_str_eq name `zstd_d` ) {
        : ( Vec u ) back ?? ( zstd_decompress data ) { T b → b F _ → { ( die `zstd` ) ^ @ Shot { 0 0 0 } } }
        : i ns - ( monotonic_ns ) t0
        ^ @ Shot { ns ( crc32 back ) ( vec_len [u] back ) }
    } {}
    ? != 0 ( nurl_str_eq name `floats` ) {
        : ~ f acc 0.0
        : i n ( vec_len [( Slice u )] lines )
        : ~ i k 0
        ~ < k n {
            = acc + acc ( slice_parse_float ( vec_at [( Slice u )] lines k ) )
            = k + k 1
        }
        ^ @ Shot { - ( monotonic_ns ) t0 ( f64_to_bits acc ) 0 }
    } {}
    ? != 0 ( nurl_str_eq name `csv_sum` ) {
        : ~ f acc 0.0
        : ~ i n -1
        : ~ CSVRows rows ( csv_rows ( string_bytes text ) ( csv_dialect_default ) )
        ~ ( csv_rows_next rows ) {
            ? >= n 0 { = acc + acc ( slice_parse_float ( csv_rows_cell rows 4 ) ) } {}
            = n + n 1
        }
        ^ @ Shot { - ( monotonic_ns ) t0 ^^ ( f64_to_bits acc ) n 0 }
    } {}
    ? != 0 ( nurl_str_eq name `csv_table` ) {
        : ~ f acc 0.0
        : ~ i n 0
        {
            : CSVTable t ( csv_table_from_string ( string_clone text ) )
            = n ( csv_table_n_rows t )
            : ~ i k 0
            ~ < k n {
                = acc + acc ( slice_parse_float ( csv_table_view t k 4 ) )
                = k + k 1
            }
        }
        ^ @ Shot { - ( monotonic_ns ) t0 ^^ ( f64_to_bits acc ) n 0 }
    } {}
    ? != 0 ( nurl_str_eq name `image` ) {
        : Image im ?? ( image_decode data ) { T p → p F → { ( die `image` ) ^ @ Shot { 0 0 0 } } }
        : i ns - ( monotonic_ns ) t0
        : i size + * ( image_width im ) 65536 ( image_height im )
        ^ @ Shot { ns ^^ << ( crc32 . im data ) 30 size ( vec_len [u] . im data ) }
    } {}
    : ~ i sum 0
    ? != 0 ( nurl_str_eq name `sha256` ) { = sum ( le8 ( sha256_pure data ) ) } {}
    ? != 0 ( nurl_str_eq name `blake3` ) { = sum ( le8 ( blake3_pure data ) ) } {}
    ? != 0 ( nurl_str_eq name `crc32` ) { = sum ( crc32 data ) } {}
    ? != 0 ( nurl_str_eq name `xxh64` ) { = sum ( xxh64 data ) } {}
    ? != 0 ( nurl_str_eq name `base64` ) {
        : String t ( b64_encode_vec data )
        : i ns - ( monotonic_ns ) t0
        ^ @ Shot { ns ( crc32 ( slice_to_vec [u] ( string_bytes t ) ) ) ( string_len t ) }
    } {}
    ? != 0 ( nurl_str_eq name `wordfreq` ) {
        : ( HashMap String i ) counts ( word_freq data )
        : i ns - ( monotonic_ns ) t0
        = sum ( map_fold [String i i] counts ( map_len [String i] counts ) \ i acc String k i v → i {
            ^ + acc * * v v ( string_len k )
        } )
        ^ @ Shot { ns sum 0 }
    } {}
    ? != 0 ( nurl_str_starts name `sort_` ) {
        ( sort_by [i] ints \ i a i b → i { ^ ? < a b -1 ? > a b 1 0 } )
        : i ns - ( monotonic_ns ) t0
        : ~ u64 h 0
        : ~ i k 0
        ~ < k 1000000 { = h * ^^ h # u64 ( vec_at [i] ints k ) 1099511628211 = k + k 100 }
        ^ @ Shot { ns # i h 0 }
    } {}
    ? != 0 ( nurl_str_eq name `map_int` ) {
        : ( @ i i ) hi \ i x → i { ^ ( hash_int x ) }
        : ( @ b i i ) ei \ i a i b → b { ^ ( eq_int a b ) }
        : ( HashMap i i ) m ( map_new [i i] )
        : i n ( vec_len [i] ints )
        : ~ i k 0
        ~ < k n {
            : i key & ( vec_at [i] ints k ) 1048575
            : i old ?? ( map_get [i i] m key hi ei ) { T v → v F → 0 }
            ( map_set [i i] m key + old 1 hi ei )
            = k + k 1
        }
        : ~ i hits 0
        = k 0
        ~ < k 2000000 {
            ?? ( map_get [i i] m k hi ei ) { T v → { = hits + hits v } F → {} }
            = k + k 1
        }
        = sum + * ( map_len [i i] m ) 1000003 hits
    } {}
    ^ @ Shot { - ( monotonic_ns ) t0 sum 0 }
}

@ main → i {
    ? != ( nurl_argv_count ) 4 { ^ 2 } {}
    : s name ( nurl_argv_get 1 )
    : ( Vec u ) data ?? ( read_file_bytes ( nurl_argv_get 2 ) ) { T b → b F _ → { ( die `cannot read` ) ^ 1 } }
    : i reps ( nurl_str_to_int ( nurl_argv_get 3 ) )
    : String text ? | != 0 ( nurl_str_starts name `json` ) | != 0 ( nurl_str_starts name `csv` ) != 0 ( nurl_str_eq name `floats` )
    ( string_from_vec ( vec_clone [u] data ) )
    ( string_new )
    : String trimmed ? != 0 ( nurl_str_eq name `floats` ) ( string_trim text ) ( string_new )
    : ( Vec ( Slice u ) ) lines ( bytes_split ( string_bytes trimmed ) 10 )
    : ~ Shot best @ Shot { 0 0 0 }
    : ( Vec Match ) spans ( vec_new [Match] )
    : ~ i r 0
    ~ < r reps {
        : ( Vec i ) ints ( vec_new [i] )
        ? | != 0 ( nurl_str_starts name `sort_` ) != 0 ( nurl_str_eq name `map_int` ) {
            ( vec_reserve [i] ints 1000000 )
            : ~ u64 x 7
            : ~ i k 0
            ~ < k 1000000 {
                = x + * x 6364136223846793005 1442695040888963407
                ( vec_push [i] ints # i >> x 20 )
                = k + k 1
            }
        } {}
        : Shot one ( row name data text lines ints spans )
        ? | == r 0 < . one ns . best ns { = best one } {}
        = r + r 1
    }
    ( nurl_print_int & . best sum 0x7fffffffffffffff )
    ( nurl_print ` ` )
    ( nurl_print_int . best ns )
    ( nurl_print ` ` )
    ( nurl_println_int . best out )
    ^ 0
}
