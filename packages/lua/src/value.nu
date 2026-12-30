// value.nu — Lua values: strings, tables, functions, and how they are
// compared, hashed and turned into text.
//
// A value that Lua shares by reference (a string, a table, a function, a
// coroutine) is an `Rc`: copying the value copies the handle, and the
// cycles a Lua program makes are collected by `Rc` itself.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/rc.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/float.nu`
$ `number.nu`
$ `code.nu`
$ `natives.nu`

// Bytes that never change, with their hash.
: LStr {
    i hash
    String text
}

: | Value {
    Nil
    Bool b
    Int i
    Num f
    Str ( Rc LStr )
    Tab ( Rc Table )
    Fun ( Rc Closure )
    // A library function, and one that carries values of its own.
    Nat Fn
    NatC ( Rc NatClosure )
    Co ( Rc Coroutine )
    FileV ( Rc LuaFile )
    // A register that holds a local variable some closure captured: the
    // variable lives in the box, which the closure shares.
    Ref ( Rc Value )
    // What `debug.upvalueid` gives: equal to itself only.
    Light i
    // The key of an entry that a collection emptied: equal to nothing.
    Dead
}

// The array part holds the keys 1 .. len. The hash part is `kv`, the
// entries in the order they were made (key, value, key, value …), and
// `ix`: the first entry of each of m chains, then the entry after each
// entry. An index is stored plus one, 0 is the end. A key whose value is
// nil keeps its entry until the part is rebuilt, so a traversal may
// clear the fields it visits.
: Table {
    ( Vec Value ) arr
    ( Vec Value ) kv
    ( Vec i ) ix
    ? ( Rc Table ) meta
    // 1 while the table waits for its finalizer (gc.nu).
    i flags
}

: Closure {
    ( Rc Proto ) proto
    ( Vec ( Rc Value ) ) ups
}

: NatClosure {
    Fn fn
    ( Vec Value ) ups
}

// A coroutine is a stack of its own. The interpreter keeps no part of a
// Lua call on the native stack, so to switch is to run another of these.
: Coroutine {
    ( Vec Value ) st
    // The frames, FRAME numbers each (vm.nu).
    ( Vec i ) fr
    // The stack slots of the live to-be-closed variables.
    ( Vec i ) tbc
    // The numbers that change: see CO_* in vm.nu.
    ( Vec i ) reg
    // The error it died of, if any.
    ( Vec Value ) died
    // What `debug.sethook` asked for (HK_* in vm.nu), and the function it
    // calls.
    ( Vec i ) hook
    ( Vec Value ) hookf
}

// An open file is known by its place in the state's list (file.nu).
: LuaFile {
    i id
}

// ── Strings ─────────────────────────────────────────────────────────

// Of a long string only some words count: the text that `..` makes in a
// loop would be read whole each time, and it is seldom a key.
@ hash_bytes ( Slice u ) b → i {
    : i n ( slice_len [u] b )
    : ~ i h ^^ n 0x1f3d5b79
    : i step ? > n 1024 * 8 / n 256 8
    : ~ i k 0
    ~ <= + k 8 n {
        = h * ^^ h ( slice_u64_le b k ) 0x9E3779B97F4A7C15
        = h ^^ h >> # u64 h 29
        = k + k step
    }
    // The end always counts.
    = k ? > n 8 - n 8 0
    ~ < k n {
        = h * ^^ h # i ( slice_at [u] b k ) 0x100000001B3
        = k + k 1
    }
    ^ # i ^^ # u64 h >> # u64 h 32
}

@ lstr_new sink String t → ( Rc LStr ) {
    : i h ( hash_bytes ( string_bytes t ) )
    ^ ( rc_new [LStr] @ LStr { h t } )
}

@ lstr_eq ( Rc LStr ) a ( Rc LStr ) b → b {
    ? == # i a # i b { ^ T } {}
    : LStr x ( rc_get [LStr] a )
    : LStr y ( rc_get [LStr] b )
    ? != . x hash . y hash { ^ F } {}
    ^ ( string_eq . x text . y text )
}

@ str_of sink String t → Value { ^ @ Value { Str ( lstr_new t ) } }

@ str_lit s t → Value { ^ ( str_of ( string_from t ) ) }

// ── Tables ──────────────────────────────────────────────────────────

@ tab_new i narr i nhash → ( Rc Table ) {
    : ( Rc Table ) t ( rc_new [Table] @ Table {
        ( vec_with_cap [Value] narr ) ( vec_new [Value] ) ( vec_new [i] ) @ ?( Rc Table ) { F } 0
    } )
    ? > nhash 0 { ( __ix_size ( rc_get [Table] t ) nhash ) } {}
    ^ t
}

// Room for n entries: chains and links, all empty.
@ __ix_size Table t i n → v {
    : ~ i m 1
    ~ < m n { = m * m 2 }
    ( vec_clear [i] . t ix )
    ( vec_resize_zeroed [i] . t ix * 2 m )
}

@ is_nil Value v → b { ?? v { Nil → T _ → F } }

@ truthy Value v → b { ?? v { Nil → F Bool x → x _ → T } }

// Integers in a row fall into buckets in a row. What has bits above the low 32
// is mixed whole: keys that are all multiples of a large power of two, as
// `x << 32 | y` and the bits of short fractions are, differ there alone.
@ __hash_int i k → i { ^ ? == 0 >> k 32 ^^ k >> k 21 ( __mix k ) }

@ __mix i k → i {
    : i h * ^^ k >> k 32 0x9E3779B97F4A7C15
    ^ ^^ h >> h 32
}

@ __hash_of Value k → i {
    ?? k {
        Str x → . ( rc_get [LStr] x ) hash
        Int x → ( __hash_int x )
        Num x → ( __mix ( f64_to_bits x ) )
        Bool x → ? x 1 2
        Tab x → >> # i x 4
        Fun x → >> # i x 4
        Nat x → # i x
        NatC x → >> # i x 4
        Co x → >> # i x 4
        FileV x → >> # i x 4
        Ref x → >> # i x 4
        Light x → >> x 4
        Nil | Dead → 0
    }
}

// Same type and same value: what a table key is found by. A float key
// with an integer value never gets here (`key_norm`).
@ raw_same Value a Value b → b {
    ?? a {
        Nil → ?? b { Nil → T _ → F }
        Bool x → ?? b { Bool y → == x y _ → F }
        Int x → ?? b { Int y → == x y _ → F }
        Num x → ?? b { Num y → == x y _ → F }
        Str x → ?? b { Str y → ( lstr_eq x y ) _ → F }
        Tab x → ?? b { Tab y → == # i x # i y _ → F }
        Fun x → ?? b { Fun y → == # i x # i y _ → F }
        Nat x → ?? b { Nat y → == # i x # i y _ → F }
        NatC x → ?? b { NatC y → == # i x # i y _ → F }
        Co x → ?? b { Co y → == # i x # i y _ → F }
        FileV x → ?? b { FileV y → == # i x # i y _ → F }
        Ref x → ?? b { Ref y → == # i x # i y _ → F }
        Light x → ?? b { Light y → == x y _ → F }
        Dead → F
    }
}

@ __int_is i x f y → b { ^ ?? ( float_as_int y ) { T n → == n x F → F } }

// Lua's `==` without metamethods.
@ raw_eq Value a Value b → b {
    ?? a {
        Int x → ?? b { Num y → ( __int_is x y ) _ → ( raw_same a b ) }
        Num x → ?? b { Int y → ( __int_is y x ) _ → ( raw_same a b ) }
        _ → ( raw_same a b )
    }
}

// The entry that holds key k, or -1.
@ __find Table t Value k → i {
    : i m / ( vec_len [i] . t ix ) 2
    ? == m 0 { ^ -1 } {}
    : ~ i e ( vec_at [i] . t ix & ( __hash_of k ) - m 1 )
    ~ != e 0 {
        ? ( raw_same ( vec_at [Value] . t kv * 2 - e 1 ) k ) { ^ - e 1 } {}
        = e ( vec_at [i] . t ix + m - e 1 )
    }
    ^ -1
}

@ __find_int Table t i k → i {
    : i m / ( vec_len [i] . t ix ) 2
    ? == m 0 { ^ -1 } {}
    : ~ i e ( vec_at [i] . t ix & ( __hash_int k ) - m 1 )
    ~ != e 0 {
        ?? ( vec_at [Value] . t kv * 2 - e 1 ) {
            Int x → { ? == x k { ^ - e 1 } {} }
            _ → {}
        }
        = e ( vec_at [i] . t ix + m - e 1 )
    }
    ^ -1
}

@ __find_str Table t ( Rc LStr ) k → i {
    : i m / ( vec_len [i] . t ix ) 2
    ? == m 0 { ^ -1 } {}
    : ~ i e ( vec_at [i] . t ix & . ( rc_get [LStr] k ) hash - m 1 )
    ~ != e 0 {
        ?? ( vec_at [Value] . t kv * 2 - e 1 ) {
            Str x → { ? ( lstr_eq x k ) { ^ - e 1 } {} }
            _ → {}
        }
        = e ( vec_at [i] . t ix + m - e 1 )
    }
    ^ -1
}

// The string of these bytes that is a key of the table; none when there is none.
@ tab_key Table t ( Slice u ) text → ?( Rc LStr ) {
    : i m / ( vec_len [i] . t ix ) 2
    ? == m 0 { ^ @ ?( Rc LStr ) { F } } {}
    : i h ( hash_bytes text )
    : ~ i e ( vec_at [i] . t ix & h - m 1 )
    ~ != e 0 {
        ?? ( vec_at [Value] . t kv * 2 - e 1 ) {
            Str x → {
                : LStr have ( rc_get [LStr] x )
                ? & == . have hash h ( slice_bytes_eq ( string_bytes . have text ) text ) { ^ @ ?( Rc LStr ) { T ( rc_clone [LStr] x ) } } {}
            }
            _ → {}
        }
        = e ( vec_at [i] . t ix + m - e 1 )
    }
    ^ @ ?( Rc LStr ) { F }
}

@ tab_get_int Table t i k → Value {
    ? & >= k 1 <= k ( vec_len [Value] . t arr ) { ^ ( vec_at [Value] . t arr - k 1 ) } {}
    : i e ( __find_int t k )
    ? < e 0 { ^ @ Value { Nil } } {}
    ^ ( vec_at [Value] . t kv + * 2 e 1 )
}

@ tab_get_str Table t ( Rc LStr ) k → Value {
    : i e ( __find_str t k )
    ? < e 0 { ^ @ Value { Nil } } {}
    ^ ( vec_at [Value] . t kv + * 2 e 1 )
}

@ tab_get Table t Value k → Value {
    ?? k {
        Int x → { ^ ( tab_get_int t x ) }
        Str x → { ^ ( tab_get_str t x ) }
        Num x → { ?? ( float_as_int x ) { T n → { ^ ( tab_get_int t n ) } F → {} } }
        Nil → { ^ @ Value { Nil } }
        _ → {}
    }
    : i e ( __find t k )
    ? < e 0 { ^ @ Value { Nil } } {}
    ^ ( vec_at [Value] . t kv + * 2 e 1 )
}

// Store under a key that is neither nil nor NaN (the caller has seen to
// it).
@ tab_set Table t Value k Value v → v {
    ?? k {
        Int x → { ( tab_set_int t x v ) }
        Num x → { ?? ( float_as_int x ) { T n → { ( tab_set_int t n v ) } F → { ( __set_hash t k v ) } } }
        _ → { ( __set_hash t k v ) }
    }
}

@ tab_set_int Table t i k Value v → v {
    : i n ( vec_len [Value] . t arr )
    ? & >= k 1 <= k n { ( vec_put [Value] . t arr - k 1 v ) ^ } {}
    ? == k + n 1 {
        ? ( is_nil v ) { ( __clear_int t k ) ^ } {}
        ( vec_push [Value] . t arr v )
        ? > ( vec_len [Value] . t kv ) 0 { ( __clear_int t k ) ( __migrate t ) } {}
        ^
    } {}
    ( __set_hash t @ Value { Int k } v )
}

// The value at key `from` goes to key `to`, and each between them one key on:
// F, and nothing done, where the array part does not hold them all.
// (Taken out and put back in, everything behind it moves twice, as one block:
// eight times as fast an element as a swap. So a few in front of many are swapped.)
@ tab_shift Table t i from i to → b {
    : i n ( vec_len [Value] . t arr )
    ? | | < from 1 > from n | < to 1 > to n { ^ F } {}
    : i way ? < from to - to from - from to
    ? < * way 8 - n ? < from to from to {
        : i step ? < from to 1 -1
        : ~ i k - from 1
        ~ != k - to 1 {
            ( vec_swap [Value] . t arr k + k step )
            = k + k step
        }
        ^ T
    } {}
    ?? ( vec_remove [Value] . t arr - from 1 ) {
        T x → { ^ ( vec_insert [Value] . t arr - to 1 x ) }
        F → { ^ F }
    }
}

@ tab_set_str Table t ( Rc LStr ) k Value v → v {
    : i e ( __find_str t k )
    ? >= e 0 { ( vec_put [Value] . t kv + * 2 e 1 v ) ^ } {}
    ? ( is_nil v ) { ^ } {}
    ( __insert t @ Value { Str ( rc_clone [LStr] k ) } v )
}

@ __set_hash Table t Value k Value v → v {
    : i e ( __find t k )
    ? >= e 0 { ( vec_put [Value] . t kv + * 2 e 1 v ) ^ } {}
    ? ( is_nil v ) { ^ } {}
    ( __insert t k v )
}

@ __clear_int Table t i k → v {
    : i e ( __find_int t k )
    ? >= e 0 { ( vec_put [Value] . t kv + * 2 e 1 @ Value { Nil } ) } {}
}

// The keys that follow the array part move into it.
@ __migrate Table t → v {
    ~ T {
        : i e ( __find_int t + ( vec_len [Value] . t arr ) 1 )
        ? < e 0 { ^ } {}
        ?? ( vec_replace [Value] . t kv + * 2 e 1 @ Value { Nil } ) {
            T v → {
                ? ( is_nil v ) { ^ } {}
                ( vec_push [Value] . t arr v )
            }
            F → { ^ }
        }
    }
}

// A new entry for a key the table does not hold.
@ __insert Table t Value k Value v → v {
    : i m / ( vec_len [i] . t ix ) 2
    ? >= ( vec_len [Value] . t kv ) * 2 m {
        ( __rehash t k )
        ( tab_set t k v )
        ^
    } {}
    ( vec_push [Value] . t kv k )
    ( vec_push [Value] . t kv v )
    ( __link t m - / ( vec_len [Value] . t kv ) 2 1 )
}

@ __link Table t i m i e → v {
    : i c & ( __hash_of ( vec_at [Value] . t kv * 2 e ) ) - m 1
    ( vec_put [i] . t ix + m e ( vec_at [i] . t ix c ) )
    ( vec_put [i] . t ix c + e 1 )
}

@ __log2_ceil i k → i {
    : ~ i n 0
    : ~ i p 1
    ~ < p k { = p * p 2 = n + n 1 }
    ^ n
}

// The hash part is full: drop the entries whose value is nil, move into
// the array part what more than half fills it, and make room for at least
// one more entry.
@ __rehash Table t Value extra → v {
    : ( Vec i ) bins ( vec_zeroed [i] 64 )
    : i na ( vec_len [Value] . t arr )
    : ~ i ints 0
    : ~ i k 0
    ~ < k na {
        ? ! ( is_nil ( vec_at [Value] . t arr k ) ) {
            : i g ( __log2_ceil + k 1 )
            ( vec_put [i] bins g + ( vec_at [i] bins g ) 1 )
            = ints + ints 1
        } {}
        = k + k 1
    }
    : i entries / ( vec_len [Value] . t kv ) 2
    : ~ i live 0
    = k 0
    ~ < k entries {
        ? ! ( is_nil ( vec_at [Value] . t kv + * 2 k 1 ) ) {
            ?? ( vec_at [Value] . t kv * 2 k ) {
                Int x → {
                    ? & > x 0 <= x 0x100000000 {
                        : i g ( __log2_ceil x )
                        ( vec_put [i] bins g + ( vec_at [i] bins g ) 1 )
                        = ints + ints 1
                    } {}
                }
                _ → {}
            }
            ( vec_swap [Value] . t kv * 2 k * 2 live )
            ( vec_swap [Value] . t kv + * 2 k 1 + * 2 live 1 )
            = live + live 1
        } {}
        = k + k 1
    }
    ( vec_truncate [Value] . t kv * 2 live )
    ?? extra {
        Int x → {
            ? & > x 0 <= x 0x100000000 {
                : i g ( __log2_ceil x )
                ( vec_put [i] bins g + ( vec_at [i] bins g ) 1 )
                = ints + ints 1
            } {}
        }
        _ → {}
    }
    // The largest n such that more than half of 1 .. n is in use.
    : ~ i best 0
    : ~ i sum 0
    : ~ i p 1
    = k 0
    ~ & < k 33 < / p 2 ints {
        = sum + sum ( vec_at [i] bins k )
        ? > sum / p 2 { = best p } {}
        = p * p 2
        = k + k 1
    }
    ? > best na {
        ( vec_reserve [Value] . t arr - best na )
        ~ < ( vec_len [Value] . t arr ) best { ( vec_push [Value] . t arr @ Value { Nil } ) }
        : ~ i w 0
        = k 0
        ~ < k live {
            : ~ b moved F
            ?? ( vec_at [Value] . t kv * 2 k ) {
                Int x → {
                    ? & > x na <= x best {
                        ( vec_put [Value] . t arr - x 1 ( vec_at [Value] . t kv + * 2 k 1 ) )
                        = moved T
                    } {}
                }
                _ → {}
            }
            ? ! moved {
                ( vec_swap [Value] . t kv * 2 k * 2 w )
                ( vec_swap [Value] . t kv + * 2 k 1 + * 2 w 1 )
                = w + w 1
            } {}
            = k + k 1
        }
        ( vec_truncate [Value] . t kv * 2 w )
        = live w
    } {}
    ( __ix_size t + live 1 )
    : i m / ( vec_len [i] . t ix ) 2
    = k 0
    ~ < k live { ( __link t m k ) = k + k 1 }
}

// Lua's `#` without metamethods: a border.
@ tab_len Table t → i {
    : i n ( vec_len [Value] . t arr )
    ? > n 0 {
        ? ( is_nil ( vec_at [Value] . t arr - n 1 ) ) {
            // arr[hi] is nil, arr[lo] is not (or lo is before the first).
            : ~ i lo 0
            : ~ i hi n
            ~ > - hi lo 1 {
                : i mid / + lo hi 2
                ? ( is_nil ( vec_at [Value] . t arr - mid 1 ) ) { = hi mid } { = lo mid }
            }
            ^ lo
        } {}
    } {}
    ? == 0 ( vec_len [Value] . t kv ) { ^ n } {}
    ? ( is_nil ( tab_get_int t + n 1 ) ) { ^ n } {}
    : ~ i lo + n 1
    : ~ i hi * 2 lo
    ~ ! ( is_nil ( tab_get_int t hi ) ) {
        = lo hi
        ? > hi 0x3FFFFFFFFFFFFFFF {
            : ~ i k 1
            ~ ! ( is_nil ( tab_get_int t k ) ) { = k + k 1 }
            ^ - k 1
        } {}
        = hi * 2 hi
    }
    ~ > - hi lo 1 {
        : i mid + lo / - hi lo 2
        ? ( is_nil ( tab_get_int t mid ) ) { = hi mid } { = lo mid }
    }
    ^ lo
}

// The place after key k in a traversal, counted over the array part and
// then the entries: 0 for nil, -1 when the table has no such key.
@ tab_after Table t Value k → i {
    : i n ( vec_len [Value] . t arr )
    : ~ i x 0
    ?? k {
        Nil → { ^ 0 }
        Int y → { = x y }
        Num y → { ?? ( float_as_int y ) { T z → { = x z } F → {} } }
        _ → {}
    }
    ? & >= x 1 <= x n { ^ x } {}
    : i e ? == x 0 ( __find t k ) ( __find_int t x )
    ? < e 0 { ^ -1 } {}
    ^ + n + e 1
}

// The first place at or after p that holds a value, or -1.
@ tab_scan Table t i p → i {
    : i n ( vec_len [Value] . t arr )
    : ~ i k p
    ~ < k n {
        ? ! ( is_nil ( vec_at [Value] . t arr k ) ) { ^ k } {}
        = k + k 1
    }
    : i m / ( vec_len [Value] . t kv ) 2
    ~ < - k n m {
        ? ! ( is_nil ( vec_at [Value] . t kv + * 2 - k n 1 ) ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

@ tab_key_at Table t i p → Value {
    : i n ( vec_len [Value] . t arr )
    ? < p n { ^ @ Value { Int + p 1 } } {}
    ^ ( vec_at [Value] . t kv * 2 - p n )
}

@ tab_val_at Table t i p → Value {
    : i n ( vec_len [Value] . t arr )
    ? < p n { ^ ( vec_at [Value] . t arr p ) } {}
    ^ ( vec_at [Value] . t kv + * 2 - p n 1 )
}

// (AGORA-1798: without the `sink` a literal in the argument is taken for a
// view of the caller.)
@ tab_set_meta ( Rc Table ) t sink ? ( Rc Table ) m → v {
    : ~ Table x ( rc_take [Table] t )
    = . x meta m
    ( rc_restore [Table] t x )
}

// ── Text and numbers ────────────────────────────────────────────────

@ type_name Value v → s {
    ?? v {
        Nil → `nil`
        Bool _x → `boolean`
        Int _x → `number`
        Num _x → `number`
        Str _x → `string`
        Tab _x → `table`
        Fun _x → `function`
        Nat _x → `function`
        NatC _x → `function`
        Co _x → `thread`
        FileV _x → `userdata`
        Ref _x → `upvalue`
        Light _x → `userdata`
        Dead → `nil`
    }
}

@ __addr s kind i p → String {
    : String o ( string_from kind )
    ( string_push_str o `: 0x` )
    ( push_hex o p 14 F )
    ^ o
}

// `tostring` without metamethods.
@ to_text Value v → String {
    ?? v {
        Nil → ( string_from `nil` )
        Bool x → ( string_from ? x `true` `false` )
        Int x → { : String o ( string_new ) ( string_push_int o x ) o }
        Num x → ( num_text x )
        Str x → ( string_clone . ( rc_get [LStr] x ) text )
        Tab x → ( __addr `table` # i x )
        Fun x → ( __addr `function` # i x )
        Nat x → ( __addr `function: builtin` # i x )
        NatC x → ( __addr `function: builtin` # i x )
        Co x → ( __addr `thread` # i x )
        FileV x → ( __addr `file` # i x )
        Ref x → ( __addr `upvalue` # i x )
        Light x → ( __addr `userdata` x )
        Dead → ( string_from `nil` )
    }
}

// The number a string stands for, as arithmetic and `tonumber` read it.
@ str_to_num ( Rc LStr ) x → Value {
    ?? ( parse_num ( string_bytes . ( rc_get [LStr] x ) text ) ) {
        NoNum → @ Value { Nil }
        IntNum n → @ Value { Int n }
        FltNum d → @ Value { Num d }
    }
}

// An integer, from a number with an integer value or a string of one.
@ to_int Value v → ?i {
    ?? v {
        Int x → @ ?i { T x }
        Num x → ( float_as_int x )
        Str x → ?? ( str_to_num x ) {
            Int y → @ ?i { T y }
            Num y → ( float_as_int y )
            _ → @ ?i { F }
        }
        _ → @ ?i { F }
    }
}

@ to_num Value v → ?f {
    ?? v {
        Int x → @ ?f { T # f x }
        Num x → @ ?f { T x }
        Str x → ?? ( str_to_num x ) {
            Int y → @ ?f { T # f y }
            Num y → @ ?f { T y }
            _ → @ ?f { F }
        }
        _ → @ ?f { F }
    }
}

@ set_finalized ( Rc Table ) t b on → v {
    : ~ Table x ( rc_take [Table] t )
    = . x flags ? on 1 0
    ( rc_restore [Table] t x )
}
