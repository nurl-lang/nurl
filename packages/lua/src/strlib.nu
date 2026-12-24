// strlib.nu — the string library.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`
$ `value.nu`
$ `number.nu`
$ `vm.nu`
$ `pattern.nu`
$ `dump.nu`

: i MAX_STR 0x7FFFFFFF

// A position from the start, out of one that may count from the end.
@ __from_start i pos i len → i {
    ? > pos 0 { ^ pos } {}
    ? == pos 0 { ^ 1 } {}
    ? < pos - 0 len { ^ 1 } {}
    ^ + + len pos 1
}

@ __from_end i pos i len → i {
    ? > pos len { ^ len } {}
    ? >= pos 0 { ^ pos } {}
    ? < pos - 0 len { ^ 0 } {}
    ^ + + len pos 1
}

@ text_of ( Rc LStr ) x → ( Slice u ) { ^ ( string_bytes . ( rc_get [LStr] x ) text ) }

@ cut ( Slice u ) t i from i n → Value { ^ ( str_of ( string_from_slice t from n ) ) }

@ string_lib inout Vm vm Coroutine co Fn fn i b i n → !Ret Value {
    ?? fn {
        StrLen → {
            : ( Rc LStr ) x \ ( arg_str vm co b n 1 )
            ^ ( int_ret ( slice_len [u] ( text_of x ) ) )
        }
        StrSub → {
            : ( Rc LStr ) x \ ( arg_str vm co b n 1 )
            : ( Slice u ) t ( text_of x )
            : i len ( slice_len [u] t )
            : i from ( __from_start \ ( arg_int vm co b n 2 ) len )
            : i to ( __from_end \ ( opt_int vm co b n 3 -1 ) len )
            ? > from to { ^ ( str_ret ( string_new ) ) } {}
            ^ ( one ( cut t - from 1 + - to from 1 ) )
        }
        StrByte → {
            : ( Rc LStr ) x \ ( arg_str vm co b n 1 )
            : ( Slice u ) t ( text_of x )
            : i len ( slice_len [u] t )
            : i at \ ( opt_int vm co b n 2 1 )
            : ~ i from ( __from_start at len )
            : i to ( __from_end \ ( opt_int vm co b n 3 ? < at - 0 len 0 ? & < at 0 > + + len at 1 0 + + len at 1 at ) len )
            ? > from to { ^ ( none ) } {}
            ? == from to { ^ ( int_ret ( slice_byte t - from 1 ) ) } {}
            ? >= - to from 1000000 { ^ ( fail [Ret] co `string slice too long` ) } {}
            ~ <= from to { ( push_ret vm @ Value { Int ( slice_byte t - from 1 ) } ) = from + from 1 }
            ^ ( many )
        }
        StrChar → {
            : String o ( string_with_cap n )
            : ~ i k 1
            ~ <= k n {
                : i c \ ( arg_int vm co b n k )
                ? | < c 0 > c 255 { ^ ( arg_error [Ret] vm co k `value out of range` ) } {}
                ( string_push_char o c )
                = k + k 1
            }
            ^ ( str_ret o )
        }
        StrRep → { ^ ( __rep vm co b n ) }
        StrReverse → {
            : ( Rc LStr ) x \ ( arg_str vm co b n 1 )
            ^ ( str_ret ( string_reverse . ( rc_get [LStr] x ) text ) )
        }
        StrLower → {
            : ( Rc LStr ) x \ ( arg_str vm co b n 1 )
            ^ ( str_ret ( string_to_lower . ( rc_get [LStr] x ) text ) )
        }
        StrUpper → {
            : ( Rc LStr ) x \ ( arg_str vm co b n 1 )
            ^ ( str_ret ( string_to_upper . ( rc_get [LStr] x ) text ) )
        }
        StrFind → { ^ ( __find_match vm co b n T ) }
        StrMatch → { ^ ( __find_match vm co b n F ) }
        StrGmatch → {
            : ( Rc LStr ) x \ ( arg_str vm co b n 1 )
            : ( Rc LStr ) p \ ( arg_str vm co b n 2 )
            : i len ( slice_len [u] ( text_of x ) )
            : ~ i init ( __from_start \ ( opt_int vm co b n 3 1 ) len )
            ? > init + len 1 { = init + len 2 } {}
            : ( Vec Value ) ups ( vec_new [Value] )
            ( vec_push [Value] ups @ Value { Str x } )
            ( vec_push [Value] ups @ Value { Str p } )
            // Where to go on, and the end of the last match.
            ( vec_push [Value] ups @ Value { Int - init 1 } )
            ( vec_push [Value] ups @ Value { Int -1 } )
            ^ ( one @ Value { NatC ( rc_new [NatClosure] @ NatClosure { @ Fn { StrGmatchIter } ups } ) } )
        }
        StrGmatchIter → { ^ ( __gmatch_next vm co b ) }
        StrGsub → { ^ ( __gsub vm co b n ) }
        StrFormat → { ^ ( format vm co b n ) }
        StrPack → { ^ ( pack vm co b n ) }
        StrUnpack → { ^ ( unpack vm co b n ) }
        StrPackSize → { ^ ( pack_size vm co b n ) }
        StrDump → {
            : Value f \ ( arg_fun vm co b n 1 )
            ?? f {
                Fun c → { ^ ( str_ret ( dump_function . ( rc_get [Closure] c ) proto ( truthy ( arg co b n 2 ) ) ) ) }
                _ → { ^ ( fail [Ret] co `unable to dump given function` ) }
            }
        }
        StrArith → { ^ ( none ) }
        _ → { ^ ( none ) }
    }
}

@ __rep inout Vm vm Coroutine co i b i n → !Ret Value {
    : ( Rc LStr ) x \ ( arg_str vm co b n 1 )
    : i times \ ( arg_int vm co b n 2 )
    : ~ String sep ( string_new )
    ? ! ( is_nil ( arg co b n 3 ) ) {
        : ( Rc LStr ) y \ ( arg_str vm co b n 3 )
        = sep ( string_clone . ( rc_get [LStr] y ) text )
    } {}
    ? <= times 0 { ^ ( str_ret ( string_new ) ) } {}
    : String t . ( rc_get [LStr] x ) text
    : i each + ( string_len t ) ( string_len sep )
    ? & > each 0 > times / MAX_STR each { ^ ( fail [Ret] co `resulting string too large` ) } {}
    : String o ( string_with_cap * each times )
    : ~ i k 0
    ~ & < k times > each 0 {
        ( string_append o t )
        ? & < + k 1 times > ( string_len sep ) 0 { ( string_append o sep ) } {}
        = k + k 1
    }
    ^ ( str_ret o )
}

// ── Patterns ────────────────────────────────────────────────────────

// Capture k of a match of src[from .. to]: the whole match when the
// pattern has none.
@ __capture Matcher m Coroutine co i k i from i to → !Value Value {
    ? >= k ( vec_len [i] . m start ) {
        ? != k 0 {
            : String e ( string_from `invalid capture index %` )
            ( string_push_int e + k 1 )
            ^ ( fail_str [Value] co e )
        } {}
        ^ @ !Value Value { T ( cut . m src from - to from ) }
    } {}
    : i len ( vec_at [i] . m len k )
    ? == len CAP_UNFINISHED { ^ ( fail [Value] co `unfinished capture` ) } {}
    ? == len CAP_POSITION { ^ @ !Value Value { T @ Value { Int + ( vec_at [i] . m start k ) 1 } } } {}
    ^ @ !Value Value { T ( cut . m src ( vec_at [i] . m start k ) len ) }
}

@ __push_captures inout Vm vm Coroutine co Matcher m i from i to b whole → !v Value {
    : i nc ( vec_len [i] . m start )
    : i count ? & == nc 0 whole 1 nc
    : ~ i k 0
    ~ < k count {
        ( push_ret vm \ ( __capture m co k from to ) )
        = k + k 1
    }
    ^ @ !v Value { T 0 }
}

@ __find_match inout Vm vm Coroutine co i b i n b find → !Ret Value {
    : ( Rc LStr ) x \ ( arg_str vm co b n 1 )
    : ( Rc LStr ) y \ ( arg_str vm co b n 2 )
    : ( Slice u ) t ( text_of x )
    : ( Slice u ) p ( text_of y )
    : i len ( slice_len [u] t )
    : i init - ( __from_start \ ( opt_int vm co b n 3 1 ) len ) 1
    ? > init len { ^ ( one @ Value { Nil } ) } {}
    ? & find | ( truthy ( arg co b n 4 ) ) ( no_specials p ) {
        ? == 0 ( slice_len [u] p ) {
            ( push_ret vm @ Value { Int + init 1 } )
            ( push_ret vm @ Value { Int init } )
            ^ ( many )
        } {}
        : i at ( slice_find_bytes t init p )
        ? < at 0 { ^ ( one @ Value { Nil } ) } {}
        ( push_ret vm @ Value { Int + at 1 } )
        ( push_ret vm @ Value { Int + at ( slice_len [u] p ) } )
        ^ ( many )
    } {}
    : ~ Matcher m ( matcher_new t p )
    : b anchor == ( slice_byte p 0 ) 94
    : ~ i si init
    ~ T {
        : b _i ( interrupted vm )
        ( matcher_reset m )
        : i e ( do_match m si ? anchor 1 0 )
        ? > ( string_len . m err ) 0 { ^ ( fail [Ret] co ( string_data . m err ) ) } {}
        ? >= e 0 {
            ? find {
                ( push_ret vm @ Value { Int + si 1 } )
                ( push_ret vm @ Value { Int e } )
            } {}
            \ ( __push_captures vm co m si e ! find )
            ^ ( many )
        } {}
        = si + si 1
        ? | anchor > si len { ^ ( one @ Value { Nil } ) } {}
    }
    ^ ( none )
}

@ __up_int Coroutine co i b i k → i { ^ ?? ( upvalue co b k ) { Int x → x _ → 0 } }

@ __set_up_int Coroutine co i b i k i x → v {
    ?? ( slot co - b 1 ) {
        NatC c → { ( vec_put [Value] . ( rc_get [NatClosure] c ) ups k @ Value { Int x } ) }
        _ → {}
    }
}

@ __up_str Coroutine co i b i k → ( Rc LStr ) {
    ?? ( upvalue co b k ) {
        Str x → { ^ ( rc_clone [LStr] x ) }
        _ → { ^ ( lstr_new ( string_new ) ) }
    }
}

@ __gmatch_next inout Vm vm Coroutine co i b → !Ret Value {
    : ( Rc LStr ) x ( __up_str co b 0 )
    : ( Rc LStr ) y ( __up_str co b 1 )
    : ( Slice u ) t ( text_of x )
    : i len ( slice_len [u] t )
    : i last ( __up_int co b 3 )
    : ~ Matcher m ( matcher_new t ( text_of y ) )
    : ~ i si ( __up_int co b 2 )
    ~ <= si len {
        : b _i ( interrupted vm )
        ( matcher_reset m )
        : i e ( do_match m si 0 )
        ? > ( string_len . m err ) 0 { ^ ( fail [Ret] co ( string_data . m err ) ) } {}
        ? & >= e 0 != e last {
            ( __set_up_int co b 2 e )
            ( __set_up_int co b 3 e )
            \ ( __push_captures vm co m si e T )
            ^ ( many )
        } {}
        = si + si 1
    }
    ( __set_up_int co b 2 + len 1 )
    ^ ( one @ Value { Nil } )
}

@ __gsub inout Vm vm Coroutine co i b i n → !Ret Value {
    : ( Rc LStr ) x \ ( arg_str vm co b n 1 )
    : ( Rc LStr ) y \ ( arg_str vm co b n 2 )
    : Value repl ( mem_dup ( arg co b n 3 ) )
    ?? repl {
        Int _x → {}
        Num _x → {}
        Str _x → {}
        Tab _x → {}
        _ → { ? ! ( is_function repl ) { ^ ( arg_type_error [Ret] vm co b n 3 `string/function/table` ) } {} }
    }
    : ( Slice u ) t ( text_of x )
    : ( Slice u ) p ( text_of y )
    : i len ( slice_len [u] t )
    : i max \ ( opt_int vm co b n 4 + len 1 )
    : b anchor == ( slice_byte p 0 ) 94
    : ~ Matcher m ( matcher_new t p )
    : String o ( string_with_cap len )
    : String rtext ( to_text repl )
    : ~ i si 0
    : ~ i last -1
    : ~ i count 0
    : ~ b changed F
    ~ < count max {
        : b _i ( interrupted vm )
        ( matcher_reset m )
        : i e ( do_match m si ? anchor 1 0 )
        ? > ( string_len . m err ) 0 { ^ ( fail [Ret] co ( string_data . m err ) ) } {}
        ? & >= e 0 != e last {
            = count + count 1
            : Value r \ ( __replacement vm co m repl rtext si e )
            ?? r {
                Str z → { = changed T ( string_append o . ( rc_get [LStr] z ) text ) }
                Int _z → { = changed T ( string_append o ( to_text r ) ) }
                Num _z → { = changed T ( string_append o ( to_text r ) ) }
                _ → {
                    ? ( truthy r ) {
                        : String e2 ( string_from `invalid replacement value (a ` )
                        ( string_append e2 ( type_text vm r ) )
                        ( string_push_char e2 41 )
                        ^ ( fail_str [Ret] co e2 )
                    } {}
                    ( string_push_window o t si - e si )
                }
            }
            = si e
            = last e
        } {
            ? >= si len { break } {}
            ( string_push_char o ( slice_byte t si ) )
            = si + si 1
        }
        ? anchor { break } {}
    }
    ( string_push_window o t si - len si )
    ? ! changed { ( push_ret vm @ Value { Str x } ) } { ( push_ret vm ( str_of o ) ) }
    ( push_ret vm @ Value { Int count } )
    ^ ( many )
}

@ __replacement inout Vm vm Coroutine co Matcher m Value repl String rtext i from i to → !Value Value {
    ?? repl {
        Tab _t → {
            : Value k \ ( __capture m co 0 from to )
            ^ ( get_index vm co repl k )
        }
        Str _s → {}
        Int _s → {}
        Num _s → {}
        _ → {
            : ( Vec Value ) args ( vec_new [Value] )
            : i nc ( vec_len [i] . m start )
            : ~ i k 0
            ~ < k ? == nc 0 1 nc {
                ( vec_push [Value] args \ ( __capture m co k from to ) )
                = k + k 1
            }
            : i at \ ( call_value vm co repl args 1 )
            ^ @ !Value Value { T ( mem_dup ( slot co at ) ) }
        }
    }
    : ( Slice u ) r ( string_bytes rtext )
    : i len ( slice_len [u] r )
    : String o ( string_new )
    : ~ i k 0
    ~ < k len {
        : i c ( slice_byte r k )
        ? != c 37 { ( string_push_char o c ) = k + k 1 continue } {}
        : i d ( slice_byte r + k 1 )
        ? == d 37 { ( string_push_char o 37 ) } {
            ? ! ( ch_digit d ) { ^ ( fail [Value] co `invalid use of '%' in replacement string` ) } {}
            ? == d 48 { ( string_push_window o . m src from - to from ) } {
                ?? ( __capture m co - d 49 from to ) {
                    T v → { ( string_append o ( to_text v ) ) }
                    F e → {
                        ?? e { Str x → {
                                ? ( string_contains . ( rc_get [LStr] x ) text `invalid capture index` ) {
                                    : String e2 ( string_from `invalid capture index %` )
                                    ( string_push_int e2 - d 48 )
                                    ( string_push_str e2 ` in replacement string` )
                                    ^ ( fail_str [Value] co e2 )
                                } {}
                            } _ → {} }
                        ^ @ !Value Value { F e }
                    }
                }
            }
        }
        = k + k 2
    }
    ^ @ !Value Value { T ( str_of o ) }
}

// ── string.format ───────────────────────────────────────────────────

: Spec {
    b left
    b plus
    b space
    b alt
    b zero
    i width
    i prec
    i conv
    i end
}

// Read a conversion: at most twenty characters of flags, width and
// precision, then its letter. What each letter allows is `__check_spec`'s.
@ __spec Coroutine co ( Slice u ) f i from → !Spec Value {
    : ~ Spec x @ Spec { F F F F F 0 -1 0 0 }
    : ~ i n 0
    ~ T {
        : i c ( slice_byte f + from n )
        ? ! | | ( ch_digit c ) == c 45 | == c 43 | == c 32 | == c 35 == c 46 { break } {}
        = n + n 1
    }
    ? >= + n 1 22 { ^ ( fail [Spec] co `invalid format (too long)` ) } {}
    : ~ i k from
    ~ T {
        : i c ( slice_byte f k )
        ? == c 45 { = . x left T } {
            ? == c 43 { = . x plus T } {
                ? == c 32 { = . x space T } {
                    ? == c 35 { = . x alt T } {
                        ? == c 48 { = . x zero T } { break }
                    } } } }
        = k + k 1
    }
    ~ ( ch_digit ( slice_byte f k ) ) {
        = . x width + * 10 . x width - ( slice_byte f k ) 48
        = k + k 1
    }
    ? == ( slice_byte f k ) 46 {
        = k + k 1
        = . x prec 0
        ~ ( ch_digit ( slice_byte f k ) ) {
            = . x prec + * 10 . x prec - ( slice_byte f k ) 48
            = k + k 1
        }
    } {}
    = . x conv ( slice_byte f + from n )
    = . x end + + from n 1
    // (What stands after the precision is no part of a conversion.)
    ? != k + from n { = . x width 1000 } {}
    ^ @ !Spec Value { T x }
}

// The flags a conversion's letter takes, and whether a precision.
@ __check_spec Coroutine co ( Slice u ) f i from Spec x s flags b precision → !v Value {
    : ~ b ok & < . x width 100 < . x prec 100
    ? & >= . x prec 0 ! precision { = ok F } {}
    : ~ i k from
    ~ T {
        : i c ( slice_byte f k )
        ? ! | | == c 45 == c 43 | | == c 32 == c 35 == c 48 { break } {}
        : ~ b found F
        : ( Slice u ) fl ( slice_of_str flags )
        : ~ i j 0
        ~ < j ( slice_len [u] fl ) { ? == c ( slice_byte fl j ) { = found T } {} = j + j 1 }
        ? ! found { = ok F } {}
        = k + k 1
    }
    ? ok { ^ @ !v Value { T 0 } } {}
    ^ ( __bad_spec [v] co f from . x end )
}

@ __bad_spec [A] Coroutine co ( Slice u ) f i from i to → !A Value {
    : i len ( slice_len [u] f )
    : String m ( string_from `invalid conversion '%` )
    ( string_push_window m f from - ? > to len len to from )
    ( string_push_str m `' to 'format'` )
    ^ ( fail_str [A] co m )
}

// Put a converted text into its field: sign and prefix, then zeros, then
// the digits.
@ __field String o Spec x s sign String body b zeros → v {
    : i n + ( nurl_str_len sign ) ( string_len body )
    : ~ i pad - . x width n
    ? & ! . x left ! zeros { ~ > pad 0 { ( string_push_char o 32 ) = pad - pad 1 } } {}
    ( string_push_str o sign )
    ? & ! . x left zeros { ~ > pad 0 { ( string_push_char o 48 ) = pad - pad 1 } } {}
    ( string_append o body )
    ~ > pad 0 { ( string_push_char o 32 ) = pad - pad 1 }
}

@ __sign Spec x b neg → s { ^ ? neg `-` ? . x plus `+` ? . x space ` ` `` }

@ __format_int String o Spec x i v → v {
    : i c . x conv
    : String body ( string_new )
    : ~ s sign ``
    ? | == c 100 == c 105 {
        = sign ( __sign x < v 0 )
        ? ! & == v 0 == . x prec 0 {
            ? < v 0 {
                : String t ( string_new )
                ( string_push_int t v )
                ( string_push_window body ( string_bytes t ) 1 - ( string_len t ) 1 )
            } { ( string_push_int body v ) }
        } {}
    } {
        ? == c 117 { ? ! & == v 0 == . x prec 0 { ( __push_unsigned body v 10 F ) } {} } {
            ? ! & == v 0 == . x prec 0 { ( __push_unsigned body v ? == c 111 8 16 == c 88 ) } {}
            ? & . x alt != v 0 { ? == c 120 { = sign `0x` } { ? == c 88 { = sign `0X` } { ( string_reserve_front body 48 ) } } } {}
        }
    }
    ? > . x prec ( string_len body ) {
        : String t ( string_new )
        : ~ i k - . x prec ( string_len body )
        ~ > k 0 { ( string_push_char t 48 ) = k - k 1 }
        ( string_append t body )
        ( __field o x sign t F )
        ^
    } {}
    ( __field o x sign body & . x zero < . x prec 0 )
}

@ string_reserve_front String t i c → v {
    : String old ( string_clone t )
    ( string_clear t )
    ( string_push_char t c )
    ( string_append t old )
}

@ __push_unsigned String o i v i radix b upper → v {
    : String back ( string_new )
    : ~ u64 x # u64 v
    ~ T {
        : i d # i % x # u64 radix
        ( string_push_char back ? < d 10 + 48 d + ? upper 55 87 d )
        = x / x # u64 radix
        ? == # i x 0 { break } {}
    }
    ( string_append o ( string_reverse back ) )
}

@ __format_flt String o Spec x f v → v {
    : i c . x conv
    : i lc | c 32
    : b upper != c lc
    : f a ( float_abs v )
    : String body ( string_new )
    : i prec ? < . x prec 0 6 . x prec
    ? == lc 102 { ( push_f body a prec . x alt ) } {
        ? == lc 101 { ( push_e body a prec . x alt upper ) } {
            ? == lc 103 { ( push_g body a prec . x alt upper ) } {
                ( push_a body a . x prec . x alt upper )
            } } }
    : b finite ! | ( float_is_nan v ) ( float_is_inf v )
    ? & & == lc 97 finite & . x zero ! . x left {
        // The zeros of a padded %a go after its 0x.
        : String t ( string_from ( __sign x ( is_neg v ) ) )
        ( string_push_window t ( string_bytes body ) 0 2 )
        : String rest ( string_substr body 2 - ( string_len body ) 2 )
        ( __field o x ( string_data t ) rest T )
        ^
    } {}
    ( __field o x ( __sign x ( is_neg v ) ) body & . x zero finite )
}

@ __quote_into String o ( Slice u ) t → v {
    ( string_push_char o 34 )
    : i n ( slice_len [u] t )
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte t k )
        ? | == c 34 | == c 92 == c 10 {
            ( string_push_char o 92 )
            ( string_push_char o c )
        } {
            ? | < c 32 == c 127 {
                ( string_push_char o 92 )
                ? ( ch_digit ( slice_byte t + k 1 ) ) {
                    ? < c 100 { ( string_push_char o 48 ) } {}
                    ? < c 10 { ( string_push_char o 48 ) } {}
                } {}
                ( string_push_int o c )
            } { ( string_push_char o c ) }
        }
        = k + k 1
    }
    ( string_push_char o 34 )
}

@ format inout Vm vm Coroutine co i b i n → !Ret Value {
    : ( Rc LStr ) fx \ ( arg_str vm co b n 1 )
    : ( Slice u ) f ( text_of fx )
    : i len ( slice_len [u] f )
    : String o ( string_with_cap + len 16 )
    : ~ i k 0
    : ~ i at 1
    ~ < k len {
        : i c ( slice_byte f k )
        ? != c 37 { ( string_push_char o c ) = k + k 1 continue } {}
        ? == ( slice_byte f + k 1 ) 37 { ( string_push_char o 37 ) = k + k 2 continue } {}
        : Spec x \ ( __spec co f + k 1 )
        = at + at 1
        : i cv . x conv
        ? > at n { ^ ( arg_error [Ret] vm co at `no value` ) } {}
        ? == cv 99 {
            : i v \ ( arg_int vm co b n at )
            \ ( __check_spec co f + k 1 x `-` F )
            : String body ( string_new )
            ( string_push_char body & v 255 )
            ( __field o x `` body F )
        } {
            ? | == cv 100 == cv 105 {
                : i v \ ( arg_int vm co b n at )
                \ ( __check_spec co f + k 1 x `-+0 ` T )
                ( __format_int o x v )
            } {
                ? | | == cv 117 == cv 111 | == cv 120 == cv 88 {
                    : i v \ ( arg_int vm co b n at )
                    \ ( __check_spec co f + k 1 x ? == cv 117 `-0` `-#0` T )
                    ( __format_int o x v )
                } {
                    ? | == | cv 32 97 | == cv 102 | == | cv 32 101 == | cv 32 103 {
                        : f v \ ( arg_flt vm co b n at )
                        \ ( __check_spec co f + k 1 x `-+#0 ` T )
                        ( __format_flt o x v )
                    } {
                        ? == cv 112 {
                            : Value v ( arg co b n at )
                            \ ( __check_spec co f + k 1 x `-` F )
                            : i p ( identity v )
                            : String body ( string_new )
                            ? == p 0 { ( string_push_str body `(null)` ) } { ( string_push_str body `0x` ) ( push_hex body p 14 F ) }
                            ( __field o x `` body F )
                        } {
                            ? == cv 113 {
                                ? != . x end + k 2 { ^ ( fail [Ret] co `specifier '%q' cannot have modifiers` ) } {}
                                : Value v ( arg co b n at )
                                ?? v {
                                    Str t → { ( __quote_into o ( text_of t ) ) }
                                    Int t → {
                                        ? == t << 1 63 { ( string_push_str o `0x8000000000000000` ) } { ( string_push_int o t ) }
                                    }
                                    Num t → {
                                        ? ( float_is_nan t ) { ( string_push_str o `(0/0)` ) } {
                                            ? ( float_is_inf t ) { ( string_push_str o ? > t 0.0 `1e9999` `-1e9999` ) } {
                                                ?? ( float_as_int t ) {
                                                    T w → { ( string_push_int o w ) ( string_push_str o `e0` ) }
                                                    F → {
                                                        ? ( is_neg t ) { ( string_push_char o 45 ) } {}
                                                        ( push_a o ( float_abs t ) -1 F F )
                                                    }
                                                }
                                            } }
                                    }
                                    Nil → { ( string_push_str o `nil` ) }
                                    Bool t → { ( string_push_str o ? t `true` `false` ) }
                                    _ → { ^ ( arg_error [Ret] vm co at `value has no literal form` ) }
                                }
                            } {
                                ? == cv 115 {
                                    : Value v ( mem_dup ( arg co b n at ) )
                                    : String t \ ( tostring vm co v )
                                    \ ( __check_spec co f + k 1 x `-` T )
                                    ? & == . x width 0 < . x prec 0 { ( string_append o t ) } {
                                        ? != ( nurl_str_len ( string_data t ) ) ( string_len t ) {
                                            ^ ( arg_error [Ret] vm co at `string contains zeros` )
                                        } {}
                                        : String body ? & >= . x prec 0 < . x prec ( string_len t ) ( string_substr t 0 . x prec ) ( string_clone t )
                                        ( __field o x `` body F )
                                    }
                                } {
                                    ^ ( __bad_spec [Ret] co f + k 1 . x end )
                                } } } } } } }
        = k . x end
    }
    ^ ( str_ret o )
}

// The address of a value that has one.
@ identity Value v → i {
    ^ ?? v {
        // Equal short strings are to look like one object.
        Str x → ? <= ( slice_len [u] ( text_of x ) ) 40 & . ( rc_get [LStr] x ) hash 0xFFFFFFFFFFF0 # i x
        Tab x → # i x
        Fun x → # i x
        NatC x → # i x
        Nat x → + 1 # i x
        Co x → # i x
        FileV x → # i x
        Light x → x
        _ → 0
    }
}

// ── string.pack ─────────────────────────────────────────────────────

: | PackKind { PInt8 PUint PFloat PDouble PChar PString PZstr PPad PAlign PNop PEnd }

// The options of a pack format, read one at a time.
: Packer {
    ( Slice u ) f
    i at
    b little
    i maxalign
    // The current option.
    PackKind kind
    i size
    i align
}

@ __digits inout Packer p i other → i {
    ? ! ( ch_digit ( slice_byte . p f . p at ) ) { ^ other } {}
    : ~ i v 0
    ~ & ( ch_digit ( slice_byte . p f . p at ) ) < v / - MAX_STR 9 10 {
        = v + * v 10 - ( slice_byte . p f . p at ) 48
        = . p at + . p at 1
    }
    ^ v
}

@ __int_size inout Packer p Coroutine co i other → !i Value {
    : i n ( __digits p other )
    ? | < n 1 > n 16 {
        : String m ( string_from `integral size (` )
        ( string_push_int m n )
        ( string_push_str m `) out of limits [1,16]` )
        ^ ( fail_str [i] co m )
    } {}
    ^ @ !i Value { T n }
}

// Read an option: its kind and size.
@ __option inout Packer p Coroutine co → !v Value {
    : i c ( slice_byte . p f . p at )
    = . p at + . p at 1
    = . p size 0
    = . p kind @ PackKind { PNop }
    ? | == c 98 == c 66 { = . p size 1 = . p kind ? == c 98 @ PackKind { PInt8 } @ PackKind { PUint } ^ @ !v Value { T 0 } } {}
    ? | == c 104 == c 72 { = . p size 2 = . p kind ? == c 104 @ PackKind { PInt8 } @ PackKind { PUint } ^ @ !v Value { T 0 } } {}
    ? | == c 105 == c 73 {
        = . p size \ ( __int_size p co 4 )
        = . p kind ? == c 105 @ PackKind { PInt8 } @ PackKind { PUint }
        ^ @ !v Value { T 0 }
    } {}
    ? | == c 108 == c 106 { = . p size 8 = . p kind @ PackKind { PInt8 } ^ @ !v Value { T 0 } } {}
    ? | == c 76 | == c 74 == c 84 { = . p size 8 = . p kind @ PackKind { PUint } ^ @ !v Value { T 0 } } {}
    ? == c 102 { = . p size 4 = . p kind @ PackKind { PFloat } ^ @ !v Value { T 0 } } {}
    ? | == c 100 == c 110 { = . p size 8 = . p kind @ PackKind { PDouble } ^ @ !v Value { T 0 } } {}
    ? == c 115 { = . p size \ ( __int_size p co 8 ) = . p kind @ PackKind { PString } ^ @ !v Value { T 0 } } {}
    ? == c 99 {
        = . p size ( __digits p -1 )
        ? < . p size 0 { ^ ( fail [v] co `missing size for format option 'c'` ) } {}
        = . p kind @ PackKind { PChar }
        ^ @ !v Value { T 0 }
    } {}
    ? == c 122 { = . p kind @ PackKind { PZstr } ^ @ !v Value { T 0 } } {}
    ? == c 120 { = . p size 1 = . p kind @ PackKind { PPad } ^ @ !v Value { T 0 } } {}
    ? == c 88 { = . p kind @ PackKind { PAlign } ^ @ !v Value { T 0 } } {}
    ? == c 32 { ^ @ !v Value { T 0 } } {}
    ? == c 60 { = . p little T ^ @ !v Value { T 0 } } {}
    ? == c 62 { = . p little F ^ @ !v Value { T 0 } } {}
    ? == c 61 { = . p little T ^ @ !v Value { T 0 } } {}
    ? == c 33 { = . p maxalign \ ( __int_size p co 8 ) ^ @ !v Value { T 0 } } {}
    : String m ( string_from `invalid format option '` )
    ( string_push_char m c )
    ( string_push_char m 39 )
    ^ ( fail_str [v] co m )
}

// Read the next option and how many bytes align it at position `pos`.
@ __next_option inout Packer p Vm vm Coroutine co i pos → !v Value {
    = . p align 0
    ? >= . p at ( slice_len [u] . p f ) {
        = . p kind @ PackKind { PEnd }
        = . p size 0
        ^ @ !v Value { T 0 }
    } {}
    \ ( __option p co )
    : ~ i to . p size
    ?? . p kind {
        PAlign → {
            ? >= . p at ( slice_len [u] . p f ) { ^ ( arg_error [v] vm co 1 `invalid next option for option 'X'` ) } {}
            \ ( __option p co )
            = to . p size
            : b plain ?? . p kind { PChar → T _ → F }
            = . p kind @ PackKind { PAlign }
            = . p size 0
            ? | plain == to 0 { ^ ( arg_error [v] vm co 1 `invalid next option for option 'X'` ) } {}
        }
        PInt8 | PUint | PFloat | PDouble | PString → {}
        _ → { ^ @ !v Value { T 0 } }
    }
    ? <= to 1 { ^ @ !v Value { T 0 } } {}
    ? > to . p maxalign { = to . p maxalign } {}
    ? != 0 & to - to 1 { ^ ( arg_error [v] vm co 1 `format asks for alignment not power of 2` ) } {}
    = . p align & - to & pos - to 1 - to 1
    ^ @ !v Value { T 0 }
}

@ __packer ( Slice u ) f → Packer { ^ @ Packer { f 0 T 1 @ PackKind { PNop } 0 0 } }

@ __push_bytes String o i v i size b little b neg → v {
    : ~ i k 0
    ~ < k size {
        : i at ? little k - - size 1 k
        : i byte ? < at 8 & 255 # i >> # u64 v * 8 at ? neg 255 0
        ( string_push_char o byte )
        = k + k 1
    }
}

@ pack inout Vm vm Coroutine co i b i n → !Ret Value {
    : ( Rc LStr ) fx \ ( arg_str vm co b n 1 )
    : ~ Packer p ( __packer ( text_of fx ) )
    : String o ( string_new )
    : ~ i at 1
    ~ T {
        \ ( __next_option p vm co ( string_len o ) )
        : ~ i pad . p align
        ~ > pad 0 { ( string_push_char o 0 ) = pad - pad 1 }
        : i size . p size
        ?? . p kind {
            PEnd → { break }
            PInt8 → {
                = at + at 1
                : i v \ ( arg_int vm co b n at )
                ? < size 8 {
                    : i lim << 1 - * size 8 1
                    ? | < v - 0 lim >= v lim { ^ ( arg_error [Ret] vm co at `integer overflow` ) } {}
                } {}
                ( __push_bytes o v size . p little < v 0 )
            }
            PUint → {
                = at + at 1
                : i v \ ( arg_int vm co b n at )
                ? & < size 8 != 0 >> # u64 v * size 8 { ^ ( arg_error [Ret] vm co at `unsigned overflow` ) } {}
                ( __push_bytes o v size . p little F )
            }
            PFloat → {
                = at + at 1
                : f v \ ( arg_flt vm co b n at )
                ( __push_bytes o ( f32_to_bits # f32 v ) 4 . p little F )
            }
            PDouble → {
                = at + at 1
                : f v \ ( arg_flt vm co b n at )
                ( __push_bytes o ( f64_to_bits v ) 8 . p little F )
            }
            PChar → {
                = at + at 1
                : ( Rc LStr ) x \ ( arg_str vm co b n at )
                : ( Slice u ) t ( text_of x )
                ? > ( slice_len [u] t ) size { ^ ( arg_error [Ret] vm co at `string longer than given size` ) } {}
                ( string_push_window o t 0 ( slice_len [u] t ) )
                : ~ i k ( slice_len [u] t )
                ~ < k size { ( string_push_char o 0 ) = k + k 1 }
            }
            PString → {
                = at + at 1
                : ( Rc LStr ) x \ ( arg_str vm co b n at )
                : ( Slice u ) t ( text_of x )
                : i len ( slice_len [u] t )
                ? & < size 8 != 0 >> len * size 8 { ^ ( arg_error [Ret] vm co at `string length does not fit in given size` ) } {}
                ( __push_bytes o len size . p little F )
                ( string_push_window o t 0 len )
            }
            PZstr → {
                = at + at 1
                : ( Rc LStr ) x \ ( arg_str vm co b n at )
                : String t . ( rc_get [LStr] x ) text
                ? != ( nurl_str_len ( string_data t ) ) ( string_len t ) { ^ ( arg_error [Ret] vm co at `string contains zeros` ) } {}
                ( string_append o t )
                ( string_push_char o 0 )
            }
            PPad → { ( string_push_char o 0 ) }
            _ → {}
        }
    }
    ^ ( str_ret o )
}

@ pack_size inout Vm vm Coroutine co i b i n → !Ret Value {
    : ( Rc LStr ) fx \ ( arg_str vm co b n 1 )
    : ~ Packer p ( __packer ( text_of fx ) )
    : ~ i total 0
    ~ T {
        \ ( __next_option p vm co total )
        ?? . p kind {
            PEnd → { break }
            PString | PZstr → { ^ ( arg_error [Ret] vm co 1 `variable-length format` ) }
            _ → {}
        }
        : i more + . p size . p align
        ? > total - MAX_STR more { ^ ( arg_error [Ret] vm co 1 `format result too large` ) } {}
        = total + total more
    }
    ^ ( int_ret total )
}

@ __read_int Coroutine co ( Slice u ) t i at i size b little b signed → !i Value {
    : ~ i v 0
    : ~ i k ? > size 8 8 size
    ~ > k 0 {
        = k - k 1
        = v | << v 8 ( slice_byte t + at ? little k - - size 1 k )
    }
    ? < size 8 {
        ? signed {
            : i top << 1 - * size 8 1
            = v - ^^ v top top
        } {}
    } {
        // The bytes past the eighth only repeat the sign.
        : i fill ? & signed < v 0 255 0
        = k 8
        ~ < k size {
            ? != fill ( slice_byte t + at ? little k - - size 1 k ) {
                : String m ( string_new )
                ( string_push_int m size )
                ( string_push_str m `-byte integer does not fit into Lua Integer` )
                ^ ( fail_str [i] co m )
            } {}
            = k + k 1
        }
    }
    ^ @ !i Value { T v }
}

@ unpack inout Vm vm Coroutine co i b i n → !Ret Value {
    : ( Rc LStr ) fx \ ( arg_str vm co b n 1 )
    : ( Rc LStr ) x \ ( arg_str vm co b n 2 )
    : ( Slice u ) t ( text_of x )
    : i len ( slice_len [u] t )
    : ~ i at - ( __from_start \ ( opt_int vm co b n 3 1 ) len ) 1
    ? > at len { ^ ( arg_error [Ret] vm co 3 `initial position out of string` ) } {}
    : ~ Packer p ( __packer ( text_of fx ) )
    ~ T {
        \ ( __next_option p vm co at )
        : i size . p size
        ? > + . p align size - len at { ^ ( arg_error [Ret] vm co 2 `data string too short` ) } {}
        = at + at . p align
        ?? . p kind {
            PEnd → { break }
            PInt8 → { ( push_ret vm @ Value { Int \ ( __read_int co t at size . p little T ) } ) }
            PUint → { ( push_ret vm @ Value { Int \ ( __read_int co t at size . p little F ) } ) }
            PFloat → { ( push_ret vm @ Value { Num # f ( bits_to_f32 \ ( __read_int co t at 4 . p little F ) ) } ) }
            PDouble → { ( push_ret vm @ Value { Num ( bits_to_f64 \ ( __read_int co t at 8 . p little F ) ) } ) }
            PChar → { ( push_ret vm ( cut t at size ) ) }
            PString → {
                : i sl \ ( __read_int co t at size . p little F )
                ? | < sl 0 > sl - - len at size { ^ ( arg_error [Ret] vm co 2 `data string too short` ) } {}
                ( push_ret vm ( cut t + at size sl ) )
                = at + at sl
            }
            PZstr → {
                : ~ i e at
                ~ & < e len != 0 ( slice_byte t e ) { = e + e 1 }
                ? >= e len { ^ ( arg_error [Ret] vm co 2 `unfinished string for format 'z'` ) } {}
                ( push_ret vm ( cut t at - e at ) )
                = at + e 1
            }
            _ → {}
        }
        = at + at size
    }
    ( push_ret vm @ Value { Int + at 1 } )
    ^ ( many )
}
