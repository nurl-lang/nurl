// tablib.nu — the table, math and utf8 libraries.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/time.nu`
$ `value.nu`
$ `lex.nu`
$ `vm.nu`

// ── table ───────────────────────────────────────────────────────────

// A table argument, or a value whose metamethods make it do as one.
@ __arg_list inout Vm vm Coroutine co i b i n i k b reads b writes b len → !Value Value {
    : Value v ( arg co b n k )
    ?? v {
        Tab _t → {}
        _ → {
            ? | | & reads ( is_nil ( metamethod vm v EV_INDEX ) ) & writes ( is_nil ( metamethod vm v EV_NEWINDEX ) ) | ( is_nil_meta vm v ) & len ( is_nil ( metamethod vm v EV_LEN ) ) {
                ^ ( arg_type_error [Value] vm co b n k `table` )
            } {}
        }
    }
    ^ @ !Value Value { T ( mem_dup v ) }
}

@ is_nil_meta Vm vm Value v → b { ^ ?? ( meta_of vm v ) { T _m → F F → T } }

@ __len_of inout Vm vm Coroutine co Value v → !i Value {
    ?? v {
        Tab t → { ?? . ( rc_get [Table] t ) meta { F → { ^ @ !i Value { T ( tab_len ( rc_get [Table] t ) ) } } T _m → {} } }
        _ → {}
    }
    : Value r \ ( value_len vm co v )
    ?? r { Int x → { ^ @ !i Value { T x } } _ → {} }
    ?? ( to_int r ) { T x → { ^ @ !i Value { T x } } F → {} }
    ^ ( fail [i] co `object length is not an integer` )
}

// A table without a metatable: its elements move unseen.
@ __is_plain Value v → b {
    ^ ?? v {
        Tab t → ?? . ( rc_get [Table] t ) meta { T _m → F F → T }
        _ → F
    }
}

@ __geti inout Vm vm Coroutine co Value t i k → !Value Value { ^ ( get_index vm co t @ Value { Int k } ) }

@ __seti inout Vm vm Coroutine co Value t i k Value v → !i Value { ^ ( put_index vm co t @ Value { Int k } v ) }

@ table_lib inout Vm vm Coroutine co Fn fn i b i n → !Ret Value {
    ?? fn {
        TabInsert → {
            : Value t \ ( __arg_list vm co b n 1 T T T )
            : i e + 1 \ ( __len_of vm co t )
            ? == n 2 {
                : Value v ( mem_dup ( arg co b n 2 ) )
                : i _x \ ( __seti vm co t e v )
                ^ ( none )
            } {}
            ? != n 3 { ^ ( fail [Ret] co `wrong number of arguments to 'insert'` ) } {}
            : i pos \ ( arg_int vm co b n 2 )
            ? >= # u64 - pos 1 # u64 e { ^ ( arg_error [Ret] vm co 2 `position out of bounds` ) } {}
            : Value x ( mem_dup ( arg co b n 3 ) )
            ? && ! ( is_nil x ) ( __is_plain t ) {
                // (As one block, where nothing watches the elements move.)
                ?? t {
                    Tab r → {
                        : Table tb ( rc_get [Table] r )
                        ? <= e + 1 ( vec_len [Value] . tb arr ) {
                            ( tab_set_int tb e x )
                            ? ( tab_shift tb e pos ) { ^ ( none ) } {}
                        } {}
                    }
                    _ → {}
                }
            } {}
            : ~ i k e
            ~ > k pos {
                : Value v \ ( __geti vm co t - k 1 )
                : i _x \ ( __seti vm co t k v )
                = k - k 1
            }
            : Value v ( mem_dup ( arg co b n 3 ) )
            : i _x \ ( __seti vm co t pos v )
            ^ ( none )
        }
        TabRemove → {
            : Value t \ ( __arg_list vm co b n 1 T T T )
            : i size \ ( __len_of vm co t )
            : ~ i pos \ ( opt_int vm co b n 2 size )
            ? & >= n 2 >= # u64 - + size 1 pos # u64 + size 1 {
                // (Also size + 1, and 0 for an empty table.)
                ? ! | == pos + size 1 & == size 0 == pos 0 { ^ ( arg_error [Ret] vm co 2 `position out of bounds` ) } {}
            } {}
            : Value old \ ( __geti vm co t pos )
            ? & < pos size ( __is_plain t ) {
                ?? t {
                    Tab r → { ? ( tab_shift ( rc_get [Table] r ) pos size ) { = pos size } {} }
                    _ → {}
                }
            } {}
            ~ < pos size {
                : Value v \ ( __geti vm co t + pos 1 )
                : i _x \ ( __seti vm co t pos v )
                = pos + pos 1
            }
            : i _x \ ( __seti vm co t pos @ Value { Nil } )
            ^ ( one old )
        }
        TabConcat → {
            : Value t \ ( __arg_list vm co b n 1 T F T )
            : ~ String sep ( string_new )
            ? ! ( is_nil ( arg co b n 2 ) ) {
                : ( Rc LStr ) x \ ( arg_str vm co b n 2 )
                = sep ( string_clone . ( rc_get [LStr] x ) text )
            } {}
            : ~ i k \ ( opt_int vm co b n 3 1 )
            : ~ i last 0
            ? ( is_nil ( arg co b n 4 ) ) { = last \ ( __len_of vm co t ) } { = last \ ( arg_int vm co b n 4 ) }
            : String o ( string_new )
            ? > k last { ^ ( str_ret o ) } {}
            ~ T {
                : Value v \ ( __geti vm co t k )
                ?? v {
                    Str x → { ( string_append o . ( rc_get [LStr] x ) text ) }
                    Int x → { ( string_push_int o x ) }
                    Num _x → { ( string_append o ( to_text v ) ) }
                    _ → {
                        : String m ( string_from `invalid value (` )
                        ( string_push_str m ( type_name v ) )
                        ( string_push_str m `) at index ` )
                        ( string_push_int m k )
                        ( string_push_str m ` in table for 'concat'` )
                        ^ ( fail_str [Ret] co m )
                    }
                }
                ? >= k last { break } {}
                ( string_append o sep )
                = k + k 1
            }
            ^ ( str_ret o )
        }
        TabPack → {
            : ( Rc Table ) t ( tab_new n 1 )
            : Table tb ( rc_get [Table] t )
            : ~ i k 1
            ~ <= k n { ( tab_set_int tb k ( mem_dup ( arg co b n k ) ) ) = k + k 1 }
            ( tab_set tb ( str_lit `n` ) @ Value { Int n } )
            ^ ( one @ Value { Tab t } )
        }
        TabUnpack → {
            : Value t ( mem_dup ( arg co b n 1 ) )
            : ~ i k \ ( opt_int vm co b n 2 1 )
            : ~ i last 0
            ? ( is_nil ( arg co b n 3 ) ) { = last \ ( __len_of vm co t ) } { = last \ ( arg_int vm co b n 3 ) }
            ? > k last { ^ ( none ) } {}
            ? >= # u64 - last k # u64 999990 { ^ ( fail [Ret] co `too many results to unpack` ) } {}
            // (Kept apart from Vm.rets: a metamethod may use that.)
            : ( Vec Value ) out ( vec_new [Value] )
            ~ T {
                ( vec_push [Value] out \ ( __geti vm co t k ) )
                ? >= k last { break } {}
                = k + k 1
            }
            ~ v out { ( push_ret vm v ) }
            ^ ( many )
        }
        TabMove → {
            : Value a1 \ ( __arg_list vm co b n 1 T F F )
            : i f \ ( arg_int vm co b n 2 )
            : i e \ ( arg_int vm co b n 3 )
            : i t \ ( arg_int vm co b n 4 )
            : i tt ? ( is_nil ( arg co b n 5 ) ) 1 5
            : Value a2 \ ( __arg_list vm co b n tt F T F )
            ? >= e f {
                ? ! | > f 0 < e + 0x7FFFFFFFFFFFFFFF f { ^ ( arg_error [Ret] vm co 3 `too many elements to move` ) } {}
                : i count + - e f 1
                ? > t + - 0x7FFFFFFFFFFFFFFF count 1 { ^ ( arg_error [Ret] vm co 4 `destination wrap around` ) } {}
                ? | | > t e <= t f & == tt 5 ! ( raw_eq a1 a2 ) {
                    : ~ i k 0
                    ~ < k count {
                        : Value v \ ( __geti vm co a1 + f k )
                        : i _x \ ( __seti vm co a2 + t k v )
                        = k + k 1
                    }
                } {
                    : ~ i k - count 1
                    ~ >= k 0 {
                        : Value v \ ( __geti vm co a1 + f k )
                        : i _x \ ( __seti vm co a2 + t k v )
                        = k - k 1
                    }
                }
            } {}
            ^ ( one a2 )
        }
        TabSort → {
            : Value t \ ( __arg_list vm co b n 1 T T T )
            : i len \ ( __len_of vm co t )
            ? <= len 1 { ^ ( none ) } {}
            ? >= len 0x7FFFFFFF { ^ ( arg_error [Ret] vm co 1 `array too big` ) } {}
            : ~ Value cmp @ Value { Nil }
            ? ! ( is_nil ( arg co b n 2 ) ) { = cmp \ ( arg_fun vm co b n 2 ) } {}
            : ( Vec Value ) xs ( vec_with_cap [Value] len )
            : ~ i k 1
            ~ <= k len { ( vec_push [Value] xs \ ( __geti vm co t k ) ) = k + k 1 }
            : i _s \ ( __sort vm co xs 0 - len 1 cmp )
            = k 1
            ~ <= k len {
                : i _x \ ( __seti vm co t k ( vec_at [Value] xs - k 1 ) )
                = k + k 1
            }
            ^ ( none )
        }
        _ → { ^ ( none ) }
    }
}

@ __before inout Vm vm Coroutine co ( Vec Value ) xs i x i y Value cmp → !b Value {
    ? ( is_nil cmp ) { ^ ( lib_less vm co ( vec_at [Value] xs x ) ( vec_at [Value] xs y ) ) } {}
    ^ @ !b Value { T ( truthy \ ( call2 vm co cmp ( vec_at [Value] xs x ) ( vec_at [Value] xs y ) ) ) }
}

// Quicksort on xs[lo .. up], with the reference's choices, so an order
// function that is none is found out the same way.
@ __sort inout Vm vm Coroutine co ( Vec Value ) xs i lo0 i up0 Value cmp → !i Value {
    : ~ i lo lo0
    : ~ i up up0
    ~ < lo up {
        ? \ ( __before vm co xs up lo cmp ) { ( vec_swap [Value] xs lo up ) } {}
        ? == - up lo 1 { break } {}
        : i p + lo / - up lo 2
        ? \ ( __before vm co xs p lo cmp ) { ( vec_swap [Value] xs p lo ) } {
            ? \ ( __before vm co xs up p cmp ) { ( vec_swap [Value] xs p up ) } {}
        }
        ? == - up lo 2 { break } {}
        : i pivot - up 1
        ( vec_swap [Value] xs p pivot )
        : ~ i k lo
        : ~ i j pivot
        ~ T {
            = k + k 1
            ~ \ ( __before vm co xs k pivot cmp ) {
                ? == k pivot { ^ ( fail [i] co `invalid order function for sorting` ) } {}
                = k + k 1
            }
            = j - j 1
            ~ \ ( __before vm co xs pivot j cmp ) {
                ? | < j k == j 0 { ^ ( fail [i] co `invalid order function for sorting` ) } {}
                = j - j 1
            }
            ? < j k { break } {}
            ( vec_swap [Value] xs k j )
        }
        ( vec_swap [Value] xs pivot k )
        // The smaller half first, by recursion; the other one here.
        ? < - k lo - up k {
            : i _x \ ( __sort vm co xs lo - k 1 cmp )
            = lo + k 1
        } {
            : i _x \ ( __sort vm co xs + k 1 up cmp )
            = up - k 1
        }
    }
    ^ @ !i Value { T 0 }
}

// ── math ────────────────────────────────────────────────────────────

@ __rotl u64 x i n → u64 { ^ | << x n >> x - 64 n }

// xoshiro256**
@ __next_random ( Vec i ) sd → u64 {
    : u64 s0 # u64 ( vec_at [i] sd 0 )
    : u64 s1 # u64 ( vec_at [i] sd 1 )
    : u64 s2 ^^ # u64 ( vec_at [i] sd 2 ) s0
    : u64 s3 ^^ # u64 ( vec_at [i] sd 3 ) s1
    : u64 res * ( __rotl * s1 # u64 5 7 ) # u64 9
    ( vec_put [i] sd 0 # i ^^ s0 s3 )
    ( vec_put [i] sd 1 # i ^^ s1 s2 )
    ( vec_put [i] sd 2 # i ^^ s2 << s1 17 )
    ( vec_put [i] sd 3 # i ( __rotl s3 45 ) )
    ^ res
}

@ seed_random ( Vec i ) sd i n1 i n2 → v {
    ( vec_clear [i] sd )
    ( vec_push [i] sd n1 )
    ( vec_push [i] sd 0xff )
    ( vec_push [i] sd n2 )
    ( vec_push [i] sd 0 )
    : ~ i k 0
    ~ < k 16 { : u64 _x ( __next_random sd ) = k + k 1 }
}

@ __flt_or_int f x → Value {
    ?? ( float_as_int x ) { T n → { ^ @ Value { Int n } } F → { ^ @ Value { Num x } } }
}

@ math_lib inout Vm vm Coroutine co Fn fn i b i n → !Ret Value {
    ?? fn {
        MathAbs → {
            ?? ( arg co b n 1 ) {
                Int x → { ^ ( int_ret ? < x 0 - 0 x x ) }
                _ → {}
            }
            ^ ( flt_ret ( float_abs \ ( arg_flt vm co b n 1 ) ) )
        }
        MathFloor → {
            ?? ( arg co b n 1 ) { Int x → { ^ ( int_ret x ) } _ → {} }
            ^ ( one ( __flt_or_int ( float_floor \ ( arg_flt vm co b n 1 ) ) ) )
        }
        MathCeil → {
            ?? ( arg co b n 1 ) { Int x → { ^ ( int_ret x ) } _ → {} }
            ^ ( one ( __flt_or_int ( float_ceil \ ( arg_flt vm co b n 1 ) ) ) )
        }
        MathFmod → {
            ?? ( arg co b n 1 ) {
                Int x → ?? ( arg co b n 2 ) {
                    Int y → {
                        ? == y 0 { ^ ( arg_error [Ret] vm co 2 `zero` ) } {}
                        ^ ( int_ret ? == y -1 0 % x y )
                    }
                    _ → {}
                }
                _ → {}
            }
            : f x \ ( arg_flt vm co b n 1 )
            : f y \ ( arg_flt vm co b n 2 )
            ^ ( flt_ret % x y )
        }
        MathModf → {
            ?? ( arg co b n 1 ) {
                Int x → {
                    ( push_ret vm @ Value { Int x } )
                    ( push_ret vm @ Value { Num 0.0 } )
                    ^ ( many )
                }
                _ → {}
            }
            : f x \ ( arg_flt vm co b n 1 )
            : f w ? < x 0.0 ( float_ceil x ) ( float_floor x )
            ( push_ret vm ?? ( float_as_int w ) { T k → @ Value { Int k } F → @ Value { Num w } } )
            ( push_ret vm @ Value { Num ? ( float_is_inf x ) 0.0 - x w } )
            ^ ( many )
        }
        MathSqrt → { ^ ( flt_ret ( float_sqrt \ ( arg_flt vm co b n 1 ) ) ) }
        MathSin → { ^ ( flt_ret ( float_sin \ ( arg_flt vm co b n 1 ) ) ) }
        MathCos → { ^ ( flt_ret ( float_cos \ ( arg_flt vm co b n 1 ) ) ) }
        MathTan → { ^ ( flt_ret ( float_tan \ ( arg_flt vm co b n 1 ) ) ) }
        MathAsin → {
            : f x \ ( arg_flt vm co b n 1 )
            ^ ( flt_ret ( float_atan2 x ( float_sqrt * - 1.0 x + 1.0 x ) ) )
        }
        MathAcos → {
            : f x \ ( arg_flt vm co b n 1 )
            ^ ( flt_ret ( float_atan2 ( float_sqrt * - 1.0 x + 1.0 x ) x ) )
        }
        MathAtan → {
            : f y \ ( arg_flt vm co b n 1 )
            : f x ? ( is_nil ( arg co b n 2 ) ) 1.0 \ ( arg_flt vm co b n 2 )
            ^ ( flt_ret ( float_atan2 y x ) )
        }
        MathExp → { ^ ( flt_ret ( float_exp \ ( arg_flt vm co b n 1 ) ) ) }
        MathLog → {
            : f x \ ( arg_flt vm co b n 1 )
            ? ( is_nil ( arg co b n 2 ) ) { ^ ( flt_ret ( float_log x ) ) } {}
            : f radix \ ( arg_flt vm co b n 2 )
            ? == radix 2.0 { ^ ( flt_ret ( float_log2 x ) ) } {}
            ? == radix 10.0 { ^ ( flt_ret ( float_log10 x ) ) } {}
            ^ ( flt_ret / ( float_log x ) ( float_log radix ) )
        }
        MathDeg → { ^ ( flt_ret * \ ( arg_flt vm co b n 1 ) / 180.0 3.141592653589793 ) }
        MathRad → { ^ ( flt_ret * \ ( arg_flt vm co b n 1 ) / 3.141592653589793 180.0 ) }
        MathMax → { ^ ( __extreme vm co b n F ) }
        MathMin → { ^ ( __extreme vm co b n T ) }
        MathToInteger → {
            \ ( need_any vm co b n 1 )
            ?? ( arg co b n 1 ) {
                Int x → { ^ ( int_ret x ) }
                Num x → { ?? ( float_as_int x ) { T k → { ^ ( int_ret k ) } F → {} } }
                Str x → { ?? ( to_int ( arg co b n 1 ) ) { T k → { ^ ( int_ret k ) } F → {} } }
                _ → {}
            }
            ^ ( one @ Value { Nil } )
        }
        MathType → {
            \ ( need_any vm co b n 1 )
            ?? ( arg co b n 1 ) {
                Int _x → { ^ ( str_ret ( string_from `integer` ) ) }
                Num _x → { ^ ( str_ret ( string_from `float` ) ) }
                _ → { ^ ( one @ Value { Nil } ) }
            }
        }
        MathUlt → {
            : i x \ ( arg_int vm co b n 1 )
            : i y \ ( arg_int vm co b n 2 )
            ^ ( yes_no < # u64 x # u64 y )
        }
        MathRandom → {
            : u64 r ( __next_random . vm seed )
            : ~ i lo 1
            : ~ i up 0
            ? == n 0 { ^ ( flt_ret * # f # i >> r 11 ( bits_to_f64 << 970 52 ) ) } {}
            ? == n 1 {
                = up \ ( arg_int vm co b n 1 )
                ? == up 0 { ^ ( int_ret # i r ) } {}
            } {
                ? != n 2 { ^ ( fail [Ret] co `wrong number of arguments` ) } {}
                = lo \ ( arg_int vm co b n 1 )
                = up \ ( arg_int vm co b n 2 )
            }
            ? > lo up { ^ ( arg_error [Ret] vm co 1 `interval is empty` ) } {}
            ^ ( int_ret + lo # i ( __project . vm seed r - # u64 up # u64 lo ) )
        }
        MathRandomSeed → {
            : ~ i n1 0
            : ~ i n2 0
            ? == n 0 {
                = n1 ( monotonic_ns )
                = n2 ( now_ms )
            } {
                ?? ( arg co b n 1 ) {
                    Num x → { ?? ( float_as_int x ) { T k → { = n1 k } F → { = n1 ( f64_to_bits x ) } } }
                    _ → { = n1 \ ( arg_int vm co b n 1 ) }
                }
                = n2 \ ( opt_int vm co b n 2 0 )
            }
            ( seed_random . vm seed n1 n2 )
            ( push_ret vm @ Value { Int n1 } )
            ( push_ret vm @ Value { Int n2 } )
            ^ ( many )
        }
        _ → { ^ ( none ) }
    }
}

// A random number in [0, n], by cutting off the bits above n.
@ __project ( Vec i ) sd u64 first u64 n → u64 {
    ? == # i & n + n # u64 1 0 { ^ & first n } {}
    : ~ u64 lim n
    = lim | lim >> lim 1
    = lim | lim >> lim 2
    = lim | lim >> lim 4
    = lim | lim >> lim 8
    = lim | lim >> lim 16
    = lim | lim >> lim 32
    : ~ u64 r & first lim
    ~ > r n { = r & ( __next_random sd ) lim }
    ^ r
}

@ __extreme inout Vm vm Coroutine co i b i n b min → !Ret Value {
    ? < n 1 { ^ ( arg_error [Ret] vm co 1 `value expected` ) } {}
    : ~ i best 1
    : ~ i k 2
    ~ <= k n {
        : Value x ( mem_dup ( arg co b n ? min k best ) )
        : Value y ( mem_dup ( arg co b n ? min best k ) )
        ? \ ( lib_less vm co x y ) { = best k } {}
        = k + k 1
    }
    ^ ( one ( mem_dup ( arg co b n best ) ) )
}

// ── utf8 ────────────────────────────────────────────────────────────

: i MAX_UNICODE 0x10FFFF

: Decoded { i cp i len }

// The code point at p; len 0 when there is none.
@ __decode ( Slice u ) t i p b strict → Decoded {
    : i c ( slice_byte t p )
    ? < c 0x80 { ^ @ Decoded { c 1 } } {}
    : Decoded bad @ Decoded { 0 0 }
    ? < c 0xC0 { ^ bad } {}
    : ~ i more 1
    ~ & < more 6 != 0 & c >> 0x40 more { = more + more 1 }
    ? > more 5 { ^ bad } {}
    : ~ i v & c - >> 0x40 more 1
    : ~ i k 1
    ~ <= k more {
        : i d ( slice_byte t + p k )
        ? != 0x80 & d 0xC0 { ^ bad } {}
        = v | << v 6 & d 0x3F
        = k + k 1
    }
    : i least ? == more 1 0x80 ? == more 2 0x800 ? == more 3 0x10000 ? == more 4 0x200000 0x4000000
    ? < v least { ^ bad } {}
    ? & strict | > v MAX_UNICODE & >= v 0xD800 <= v 0xDFFF { ^ bad } {}
    ^ @ Decoded { v + more 1 }
}

@ __u_pos i pos i len → i {
    ? >= pos 0 { ^ pos } {}
    ? > - 0 pos len { ^ 0 } {}
    ^ + + len pos 1
}

@ __is_cont ( Slice u ) t i p → b { ^ == 0x80 & 0xC0 ( slice_byte t p ) }

@ utf8_lib inout Vm vm Coroutine co Fn fn i b i n → !Ret Value {
    ?? fn {
        Utf8Char → {
            : String o ( string_new )
            : ~ i k 1
            ~ <= k n {
                : i c \ ( arg_int vm co b n k )
                ? | < c 0 > c 0x7FFFFFFF { ^ ( arg_error [Ret] vm co k `value out of range` ) } {}
                ( push_utf8 o c )
                = k + k 1
            }
            ^ ( str_ret o )
        }
        Utf8Codepoint → {
            : ( Rc LStr ) x \ ( arg_str vm co b n 1 )
            : ( Slice u ) t ( text_of x )
            : i len ( slice_len [u] t )
            : i from ( __u_pos \ ( opt_int vm co b n 2 1 ) len )
            : i to ( __u_pos \ ( opt_int vm co b n 3 from ) len )
            : b lax ( truthy ( arg co b n 4 ) )
            ? < from 1 { ^ ( arg_error [Ret] vm co 2 `out of bounds` ) } {}
            ? > to len { ^ ( arg_error [Ret] vm co 3 `out of bounds` ) } {}
            : ~ i p - from 1
            ~ < p to {
                : Decoded d ( __decode t p ! lax )
                ? == . d len 0 { ^ ( fail [Ret] co `invalid UTF-8 code` ) } {}
                ( push_ret vm @ Value { Int . d cp } )
                = p + p . d len
            }
            ^ ( many )
        }
        Utf8Len → {
            : ( Rc LStr ) x \ ( arg_str vm co b n 1 )
            : ( Slice u ) t ( text_of x )
            : i len ( slice_len [u] t )
            : i from ( __u_pos \ ( opt_int vm co b n 2 1 ) len )
            : i to ( __u_pos \ ( opt_int vm co b n 3 -1 ) len )
            : b lax ( truthy ( arg co b n 4 ) )
            ? | < from 1 > from + len 1 { ^ ( arg_error [Ret] vm co 2 `initial position out of bounds` ) } {}
            ? > to len { ^ ( arg_error [Ret] vm co 3 `final position out of bounds` ) } {}
            : ~ i p - from 1
            : ~ i count 0
            ~ < p to {
                : Decoded d ( __decode t p ! lax )
                ? == . d len 0 {
                    ( push_ret vm @ Value { Nil } )
                    ( push_ret vm @ Value { Int + p 1 } )
                    ^ ( many )
                } {}
                = p + p . d len
                = count + count 1
            }
            ^ ( int_ret count )
        }
        Utf8Offset → {
            : ( Rc LStr ) x \ ( arg_str vm co b n 1 )
            : ( Slice u ) t ( text_of x )
            : i len ( slice_len [u] t )
            : ~ i k \ ( arg_int vm co b n 2 )
            : ~ i p - ( __u_pos \ ( opt_int vm co b n 3 ? >= k 0 1 + len 1 ) len ) 1
            ? | < p 0 > p len { ^ ( arg_error [Ret] vm co 3 `position out of bounds` ) } {}
            ? == k 0 {
                ~ & > p 0 ( __is_cont t p ) { = p - p 1 }
                ^ ( int_ret + p 1 )
            } {}
            ? ( __is_cont t p ) { ^ ( fail [Ret] co `initial position is a continuation byte` ) } {}
            ? < k 0 {
                ~ & < k 0 > p 0 {
                    = p - p 1
                    ~ & > p 0 ( __is_cont t p ) { = p - p 1 }
                    = k + k 1
                }
            } {
                = k - k 1
                ~ & > k 0 < p len {
                    = p + p 1
                    ~ ( __is_cont t p ) { = p + p 1 }
                    = k - k 1
                }
            }
            ? == k 0 { ^ ( int_ret + p 1 ) } {}
            ^ ( one @ Value { Nil } )
        }
        Utf8Codes → {
            : ( Rc LStr ) x \ ( arg_str vm co b n 1 )
            ? ( __is_cont ( text_of x ) 0 ) { ^ ( arg_error [Ret] vm co 1 `invalid UTF-8 code` ) } {}
            ( push_ret vm @ Value { Nat ? ( truthy ( arg co b n 2 ) ) @ Fn { Utf8CodesIterLax } @ Fn { Utf8CodesIter } } )
            ( push_ret vm @ Value { Str x } )
            ( push_ret vm @ Value { Int 0 } )
            ^ ( many )
        }
        Utf8CodesIter → { ^ ( __codes_next vm co b n T ) }
        Utf8CodesIterLax → { ^ ( __codes_next vm co b n F ) }
        _ → { ^ ( none ) }
    }
}

@ __codes_next inout Vm vm Coroutine co i b i n b strict → !Ret Value {
    : ( Rc LStr ) x \ ( arg_str vm co b n 1 )
    : ( Slice u ) t ( text_of x )
    : i len ( slice_len [u] t )
    : ~ i p \ ( arg_int vm co b n 2 )
    ? < # u64 p # u64 len { ~ ( __is_cont t p ) { = p + p 1 } } {}
    ? >= # u64 p # u64 len { ^ ( none ) } {}
    : Decoded d ( __decode t p strict )
    ? | == . d len 0 ( __is_cont t + p . d len ) { ^ ( fail [Ret] co `invalid UTF-8 code` ) } {}
    ( push_ret vm @ Value { Int + p 1 } )
    ( push_ret vm @ Value { Int . d cp } )
    ^ ( many )
}
