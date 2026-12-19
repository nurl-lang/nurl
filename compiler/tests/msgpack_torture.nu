// msgpack_torture.nu — exercises the msgpack codec over every format and
// error path: round-trips (encode -> decode -> encode identity), float32/
// float64 wire forms, big numbers, str/array/map width headers, nesting
// and the depth cap, and the decoder's error cases (truncated, 0xc1,
// bin/ext/fixext, non-string map key, trailing bytes).
// Golden: compiler/tests/outputs/msgpack_torture.txt, minted from the
// PRE-AGORA-1369 stdlib; must match byte-for-byte after the change.

$ `stdlib/ext/msgpack.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

// Print a byte vec as "len:b0,b1,..." (binary-exact).
@ dump s label ( Vec u ) v → v {
    ( nurl_print label )
    ( nurl_print ( nurl_str_int ( vec_len [u] v ) ) )
    ( nurl_print `:` )
    : ~ i k 0
    ~ < k ( vec_len [u] v ) {
        ? > k 0 { ( nurl_print `,` ) } {}
        ( nurl_print ( nurl_str_int & 255 # i ( vec_at [u] v k ) ) )
        = k + k 1
    }
    ( nurl_print `\n` )
}

// encode -> dump bytes; decode -> dump re-encoded bytes (identity) and
// the decoded value as JSON text.
@ rt s label Json j → v {
    ?? ( msgpack_encode j ) {
        T bytes → {
            ( dump label bytes )
            ?? ( msgpack_decode bytes ) {
                T back → {
                    ?? ( msgpack_encode back ) {
                        T bytes2 → ( dump `  re:` bytes2 )
                        F e2 → ( nurl_print `  re-ENC-ERR\n` )
                    }
                    ( nurl_print `  as-json: ` )
                    ( nurl_print ( string_data ( json_stringify back ) ) )
                    ( nurl_print `\n` )
                }
                F e → {
                    ( nurl_print `  DEC-ERR: ` )
                    ( nurl_print ( msgpack_err_name e ) )
                    ( nurl_print `\n` )
                }
            }
        }
        F e → {
            ( nurl_print label )
            ( nurl_print `ENC-ERR: ` )
            ( nurl_print ( msgpack_err_name e ) )
            ( nurl_print `\n` )
        }
    }
}

// decode a hand-built byte vec; print result or error
@ dec s label ( Vec u ) bytes → v {
    ?? ( msgpack_decode bytes ) {
        T j → {
            ( nurl_print label )
            ( nurl_print `ok: ` )
            ( nurl_print ( string_data ( json_stringify j ) ) )
            ( nurl_print `\n` )
        }
        F e → {
            ( nurl_print label )
            ( nurl_print `err: ` )
            ( nurl_print ( msgpack_err_name e ) )
            ( nurl_print `\n` )
        }
    }
}

@ main → i {
    // scalars across the int formats
    ( rt `nil: ` ( json_null ) )
    ( rt `true: ` ( json_bool T ) )
    ( rt `false: ` ( json_bool F ) )
    ( rt `i0: ` ( json_int 0 ) )
    ( rt `i127: ` ( json_int 127 ) )
    ( rt `in1: ` ( json_int -1 ) )
    ( rt `in32: ` ( json_int -32 ) )
    ( rt `i128: ` ( json_int 128 ) )
    ( rt `in33: ` ( json_int -33 ) )
    ( rt `i300: ` ( json_int 300 ) )
    ( rt `i70000: ` ( json_int 70000 ) )
    ( rt `i5000000000: ` ( json_int 5000000000 ) )
    ( rt `imax: ` ( json_int 9223372036854775807 ) )
    ( rt `imin: ` ( json_int -9223372036854775807 ) )
    // floats: f64 wire form
    ( rt `f1: ` ( json_float 3.14 ) )
    ( rt `f2: ` ( json_float -0.5 ) )
    ( rt `f3: ` ( json_float 85.0 ) )
    // strings across the str formats (fixstr <=31, str8 <=255, str16)
    ( rt `s0: ` ( json_str_lit `` ) )
    ( rt `s1: ` ( json_str_lit `hello` ) )
    : String s32 ( string_new )
    : ~ i k 0
    ~ < k 32 { ( string_push_char s32 97 ) = k + k 1 }
    ( rt `s32: ` @ Json { JStr s32 } )
    : String s300 ( string_new )
    : ~ i k2 0
    ~ < k2 300 { ( string_push_char s300 98 ) = k2 + k2 1 }
    ( rt `s300: ` @ Json { JStr s300 } )
    // string with embedded NUL and high bytes (binary-safe)
    : String sbin ( string_new )
    ( string_push_char sbin 65 ) ( string_push_char sbin 0 )
    ( string_push_char sbin 255 ) ( string_push_char sbin 66 )
    ( rt `sbin: ` @ Json { JStr sbin } )
    // arrays/maps across width headers + nesting
    ( rt `a0: ` ( json_arr_new ) )
    : Json a16 ( json_arr_new )
    : ~ i k3 0
    ~ < k3 20 { ( json_arr_push a16 ( json_int k3 ) ) = k3 + k3 1 }
    ( rt `a20: ` a16 )
    : Json m ( json_obj_new )
    ( json_obj_set m `x` ( json_int 1 ) )
    ( json_obj_set m `y` ( json_str_lit `z` ) )
    ( rt `map: ` m )
    // depth cap on encode: 300 wraps > MP_MAX_DEPTH 256
    : ~ Json deep ( json_int 7 )
    : ~ i k4 0
    ~ < k4 300 {
        : Json wrap ( json_arr_new )
        ( json_arr_push wrap deep )
        = deep wrap
        = k4 + k4 1
    }
    ( rt `deep300: ` deep )
    // float32 / float64 wire forms decoded from hand-built bytes
    : ( Vec u ) f32b ( vec_new [u] )
    ( vec_push [u] f32b # u 202 )  // float32
    ( vec_push [u] f32b # u 64 ) ( vec_push [u] f32b # u 72 )
    ( vec_push [u] f32b # u 245 ) ( vec_push [u] f32b # u 193 )  // ~3.14 f32 pattern
    ( dec `f32wire: ` f32b )
    : ( Vec u ) f64b ( vec_new [u] )
    ( vec_push [u] f64b # u 203 )  // float64
    : ~ i k5 0
    ~ < k5 8 { ( vec_push [u] f64b # u 0 ) = k5 + k5 1 }  // 0.0 bits
    ( dec `f64zero: ` f64b )
    // uint64 >= 2^63 decodes to its signed reinterpretation
    : ( Vec u ) u64b ( vec_new [u] )
    ( vec_push [u] u64b # u 207 )  // uint64
    ( vec_push [u] u64b # u 255 ) ( vec_push [u] u64b # u 255 )
    ( vec_push [u] u64b # u 255 ) ( vec_push [u] u64b # u 255 )
    ( vec_push [u] u64b # u 255 ) ( vec_push [u] u64b # u 255 )
    ( vec_push [u] u64b # u 255 ) ( vec_push [u] u64b # u 255 )
    ( dec `u64max: ` u64b )
    // error cases
    ( dec `empty: ` ( vec_new [u] ) )
    : ( Vec u ) trunc ( vec_new [u] )
    ( vec_push [u] trunc # u 217 ) ( vec_push [u] trunc # u 5 )  // str8 len 5, no bytes
    ( dec `trunc: ` trunc )
    : ( Vec u ) bad ( vec_new [u] ) ( vec_push [u] bad # u 193 )
    ( dec `c1: ` bad )
    : ( Vec u ) bin ( vec_new [u] )
    ( vec_push [u] bin # u 196 ) ( vec_push [u] bin # u 1 ) ( vec_push [u] bin # u 65 )
    ( dec `bin: ` bin )
    : ( Vec u ) ext ( vec_new [u] )
    ( vec_push [u] ext # u 212 ) ( vec_push [u] ext # u 1 ) ( vec_push [u] ext # u 0 )
    ( dec `fixext: ` ext )
    : ( Vec u ) nkey ( vec_new [u] )
    ( vec_push [u] nkey # u 129 )  // map(1)
    ( vec_push [u] nkey # u 1 )  // int key 1
    ( vec_push [u] nkey # u 192 )  // nil value
    ( dec `nonstrkey: ` nkey )
    : ( Vec u ) trail ( vec_new [u] )
    ( vec_push [u] trail # u 192 ) ( vec_push [u] trail # u 192 )
    ( dec `trailing: ` trail )
    // depth cap on decode: 257 nested fixarray(1) then nil
    : ( Vec u ) deepb ( vec_new [u] )
    : ~ i k6 0
    ~ < k6 257 { ( vec_push [u] deepb # u 145 ) = k6 + k6 1 }
    ( vec_push [u] deepb # u 192 )
    ( dec `deep257: ` deepb )
    ^ 0
}
