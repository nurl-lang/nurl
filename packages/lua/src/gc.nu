// gc.nu — what Lua says of garbage that counting handles does not: weak
// tables, finalizers, and the order of both.
//
// Memory needs none of this: a value goes with its last handle, and `Rc`
// collects cycles. But a weak table and `__gc` ask which values the
// program can still reach, so a round marks them from the roots, clears
// the entries of weak tables, and calls the finalizers of what was not
// reached. Rounds run at `collectgarbage`, and by themselves only in a
// program that has such tables or objects.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/rc.nu`
$ `value.nu`
$ `vm.nu`

: AddrSet {
    // A power of two of slots, 0 for an empty one.
    ( Vec i ) slots
    ( Vec i ) count
}

@ __addrs → AddrSet { ^ @ AddrSet { ( vec_zeroed [i] 1024 ) ( vec_zeroed [i] 1 ) } }

@ __addr_slot ( Vec i ) slots i a → i {
    : i mask - ( vec_len [i] slots ) 1
    : ~ i k & >> * a 0x9E3779B97F4A7C15 20 mask
    ~ T {
        : i x ( vec_at [i] slots k )
        ? | == x a == x 0 { ^ k } {}
        = k & + k 1 mask
    }
    ^ 0
}

@ __addr_has AddrSet s2 i a → b { ^ == a ( vec_at [i] . s2 slots ( __addr_slot . s2 slots a ) ) }

@ __addr_add AddrSet s2 i a → v {
    : i n + ( vec_at [i] . s2 count 0 ) 1
    ? > * n 2 ( vec_len [i] . s2 slots ) {
        : ( Vec i ) old ( vec_clone [i] . s2 slots )
        ( vec_clear [i] . s2 slots )
        ( vec_resize_zeroed [i] . s2 slots * 2 ( vec_len [i] old ) )
        ~ x old { ? != x 0 { ( vec_put [i] . s2 slots ( __addr_slot . s2 slots x ) x ) } {} }
    } {}
    ( vec_put [i] . s2 slots ( __addr_slot . s2 slots a ) a )
    ( vec_put [i] . s2 count 0 n )
}

: Marker {
    // Addresses of what has been reached.
    AddrSet seen
    ( Vec Value ) todo
    ( Vec ( Rc Table ) ) weak_values
    ( Vec ( Rc Table ) ) ephemerons
    // When the round only measures: the size of what it reached.
    b measures
    ( Vec i ) bytes
}

@ __new_marker b measures → Marker {
    ^ @ Marker { ( __addrs ) ( vec_new [Value] ) ( vec_new [( Rc Table )] ) ( vec_new [( Rc Table )] ) measures ( vec_zeroed [i] 1 ) }
}

// The address of a value the collector owns, 0 for the others: strings
// too, which are values and never leave a weak table.
@ __object Value v → i {
    ^ ?? v {
        Tab x → # i x
        Fun x → # i x
        NatC x → # i x
        Co x → # i x
        FileV x → # i x
        Ref x → # i x
        _ → 0
    }
}

@ __seen Marker m i a → b { ^ ( __addr_has . m seen a ) }

@ __weigh Marker m i n → v { ( vec_put [i] . m bytes 0 + ( vec_at [i] . m bytes 0 ) n ) }

@ __mark Marker m Value v → v {
    ? . m measures {
        ?? v {
            Str x → {
                : i a # i x
                ? ! ( __seen m a ) {
                    ( __addr_add . m seen a )
                    ( __weigh m + 72 ( string_len . ( rc_get [LStr] x ) text ) )
                } {}
            }
            _ → {}
        }
    } {}
    : i a ( __object v )
    ? | == a 0 ( __seen m a ) { ^ } {}
    ( __addr_add . m seen a )
    ( vec_push [Value] . m todo ( mem_dup v ) )
}

@ __reached Marker m Value v → b {
    : i a ( __object v )
    ^ | == a 0 ( __seen m a )
}

: i WEAK_KEYS 1
: i WEAK_VALUES 2

@ __mode_of Vm vm ( Rc Table ) t → i {
    ?? . ( rc_get [Table] t ) meta {
        F → { ^ 0 }
        T mt → {
            : Value mode ( find_table_mm vm mt EV_MODE )
            ?? mode {
                Str x → {
                    : String w . ( rc_get [LStr] x ) text
                    ^ | ? ( string_contains w `k` ) WEAK_KEYS 0 ? ( string_contains w `v` ) WEAK_VALUES 0
                }
                _ → { ^ 0 }
            }
        }
    }
}

@ __is_alone Value v → b {
    ^ ?? v {
        Str x → == 1 ( rc_strong [LStr] x )
        Tab x → == 1 ( rc_strong [Table] x )
        Fun x → == 1 ( rc_strong [Closure] x )
        _ → F
    }
}

@ __mark_entries Marker m Table t b keys b vals → v {
    ? vals { ~ v . t arr { ( __mark m v ) } } {}
    : i n / ( vec_len [Value] . t kv ) 2
    : ~ i k 0
    ~ < k n {
        // (An entry whose value is nil holds its key for a traversal only.)
        : Value v ( vec_at [Value] . t kv + * 2 k 1 )
        ? ! ( is_nil v ) {
            ? keys { ( __mark m ( vec_at [Value] . t kv * 2 k ) ) } {}
            ? vals { ( __mark m v ) } {}
        } {
            // … unless nobody else has the key.
            ? ( __is_alone ( vec_at [Value] . t kv * 2 k ) ) { ( vec_put [Value] . t kv * 2 k @ Value { Dead } ) } {}
        }
        = k + k 1
    }
}

@ __visit Marker m Vm vm Value v → v {
    ?? v {
        Tab t → {
            : Table tb ( rc_get [Table] t )
            ( __weigh m + + 136 * 16 + ( vec_len [Value] . tb arr ) ( vec_len [Value] . tb kv ) * 8 ( vec_len [i] . tb ix ) )
            ?? . tb meta { T mt → { ( __mark m @ Value { Tab ( rc_clone [Table] mt ) } ) } F → {} }
            // (To measure, a weak table is one like any other.)
            : i mode ? . m measures 0 ( __mode_of vm t )
            ? != 0 & mode WEAK_VALUES {
                ( vec_push [( Rc Table )] . m weak_values ( rc_clone [Table] t ) )
            } {}
            ? == mode WEAK_KEYS { ( vec_push [( Rc Table )] . m ephemerons ( rc_clone [Table] t ) ) } {
                ( __mark_entries m tb == 0 & mode WEAK_KEYS == 0 & mode WEAK_VALUES )
            }
        }
        Fun c → {
            ~ u . ( rc_get [Closure] c ) ups { ( __mark m @ Value { Ref ( rc_clone [Value] u ) } ) }
        }
        Ref r → {
            ( __weigh m 40 )
            : Value x ( mem_dup ( rc_get [Value] r ) )
            ( __mark m x )
        }
        NatC c → { ~ u . ( rc_get [NatClosure] c ) ups { ( __mark m u ) } }
        Co h → { ( __mark_coroutine m ( rc_get [Coroutine] h ) ) }
        _ → {}
    }
}

@ __mark_coroutine Marker m Coroutine co → v {
    // Up to the end of the running call's arguments; a coroutine that has
    // not begun holds its function.
    : i len ( vec_len [Value] . co st )
    : i top ? < ( co_get co CO_AT ) 0 len ( co_get co CO_TOP )
    // What dead calls left above the top is garbage.
    : ~ i k 0
    ~ < k len {
        ? < k top { ( __mark m ( vec_at [Value] . co st k ) ) } { ( vec_put [Value] . co st k @ Value { Nil } ) }
        = k + k 1
    }
    ~ v . co died { ( __mark m v ) }
    ~ v . co hookf { ( __mark m v ) }
}

@ __propagate Marker m Vm vm → v {
    : ~ b going T
    ~ going {
        ~ > ( vec_len [Value] . m todo ) 0 {
            ?? ( vec_pop [Value] . m todo ) { T v → { ( __visit m vm v ) } F → {} }
        }
        // A value under a weak key is reached when its key is.
        = going F
        : ~ i e 0
        ~ < e ( vec_len [( Rc Table )] . m ephemerons ) {
            : ( Rc Table ) t ( rc_clone [Table] ( vec_at [( Rc Table )] . m ephemerons e ) )
            = e + e 1
            : Table tb ( rc_get [Table] t )
            ~ v . tb arr { ( __mark m v ) }
            : i n / ( vec_len [Value] . tb kv ) 2
            : ~ i k 0
            ~ < k n {
                ? ( __reached m ( vec_at [Value] . tb kv * 2 k ) ) { ( __mark m ( vec_at [Value] . tb kv + * 2 k 1 ) ) } {}
                = k + k 1
            }
        }
        ? > ( vec_len [Value] . m todo ) 0 { = going T } {}
    }
}

@ __clear_values Marker m ( Vec ( Rc Table ) ) ts → v {
    ~ t ts {
        : Table tb ( rc_get [Table] t )
        : ~ i k 0
        ~ < k ( vec_len [Value] . tb arr ) {
            ? ! ( __reached m ( vec_at [Value] . tb arr k ) ) { ( vec_put [Value] . tb arr k @ Value { Nil } ) } {}
            = k + k 1
        }
        : i n / ( vec_len [Value] . tb kv ) 2
        = k 0
        ~ < k n {
            ? ! ( __reached m ( vec_at [Value] . tb kv + * 2 k 1 ) ) { ( __drop_entry tb k ) } {}
            = k + k 1
        }
    }
}

// The entry's value goes, and its key where nothing else needs it: a key
// that is no longer there must not be what keeps an object alive.
@ __drop_entry Table t i k → v {
    ( vec_put [Value] . t kv + * 2 k 1 @ Value { Nil } )
    ( vec_put [Value] . t kv * 2 k @ Value { Dead } )
}

@ __clear_keys Marker m ( Vec ( Rc Table ) ) ts → v {
    ~ t ts {
        : Table tb ( rc_get [Table] t )
        : i n / ( vec_len [Value] . tb kv ) 2
        : ~ i k 0
        ~ < k n {
            ? ! ( __reached m ( vec_at [Value] . tb kv * 2 k ) ) { ( __drop_entry tb k ) } {}
            = k + k 1
        }
    }
}

@ __mark_roots Marker m Vm vm → v {
    ( __mark m @ Value { Tab ( rc_clone [Table] . vm globals ) } )
    ( __mark m @ Value { Tab ( rc_clone [Table] . vm loaded ) } )
    ( __mark m @ Value { Tab ( rc_clone [Table] . vm registry ) } )
    ~ x . vm metas { ?? x { T t → { ( __mark m @ Value { Tab ( rc_clone [Table] t ) } ) } F → {} } }
    ~ v . vm rets { ( __mark m v ) }
    ~ h . vm running { ( __mark m @ Value { Co ( rc_clone [Coroutine] h ) } ) }
    ( __mark m . vm err )
    ( __mark m . vm input )
    ( __mark m . vm output )
}

// `collectgarbage("step", n)`: a round is as many steps as its heap has
// kilobytes, n of them at once. T when one has ended.
@ step inout Vm vm Coroutine co i n → b {
    : ( Vec i ) o . vm opts
    // (In generational mode a step is a whole young collection.)
    ? & == n 0 != 0 ( vec_at [i] o VO_GENERATIONAL ) { ( collect vm co ) ^ T } {}
    ? == 0 ( vec_at [i] o VO_DUE ) { ( vec_put [i] o VO_DUE + 1 / ( heap_size vm ) 1024 ) } {}
    : i left - ( vec_at [i] o VO_DUE ) ? > n 0 n 1
    ? > left 0 { ( vec_put [i] o VO_DUE left ) ^ F } {}
    ( vec_put [i] o VO_DUE 0 )
    ( collect vm co )
    ^ T
}

// The size of what the program can reach, and of what was made since the
// last round, in bytes. (Made objects are taken for small tables.)
@ heap_size Vm vm → i {
    : Marker m ( __new_marker T )
    ( __mark_roots m vm )
    ( __propagate m vm )
    ^ + ( vec_at [i] . m bytes 0 ) * 96 ( vec_at [i] . vm opts VO_MADE )
}

// One round. `co` is the running coroutine: finalizers run on it.
@ collect inout Vm vm Coroutine co → v {
    ? != 0 ( vec_at [i] . vm opts VO_COLLECTING ) { ^ } {}
    ( vec_put [i] . vm opts VO_COLLECTING 1 )
    : Marker m ( __new_marker F )
    ( __mark_roots m vm )
    ( __propagate m vm )
    ( __clear_values m . m weak_values )
    : i old ( vec_len [( Rc Table )] . m weak_values )
    // The objects with a finalizer that were not reached, last made
    // first; what they hold lives for their finalizers.
    : ( Vec ( Rc Table ) ) dying ( vec_new [( Rc Table )] )
    : ~ i k - ( vec_len [( Rc Table )] . vm finalize ) 1
    ~ >= k 0 {
        ? ! ( __seen m # i ( vec_at [( Rc Table )] . vm finalize k ) ) {
            ?? ( vec_remove [( Rc Table )] . vm finalize k ) { T t → { ( vec_push [( Rc Table )] dying t ) } F → {} }
        } {}
        = k - k 1
    }
    ~ t dying { ( __mark m @ Value { Tab ( rc_clone [Table] t ) } ) }
    ( __propagate m vm )
    ( __clear_keys m . m ephemerons )
    ( __clear_keys m . m weak_values )
    : ( Vec ( Rc Table ) ) late ( vec_new [( Rc Table )] )
    = k old
    ~ < k ( vec_len [( Rc Table )] . m weak_values ) {
        ( vec_push [( Rc Table )] late ( rc_clone [Table] ( vec_at [( Rc Table )] . m weak_values k ) ) )
        = k + k 1
    }
    ( __clear_values m late )
    ( vec_put [i] . vm opts VO_LIVE ( vec_at [i] . . m seen count 0 ) )
    ( vec_put [i] . vm opts VO_MADE 0 )
    ~ t dying { ( finalize_one vm co t ) }
    ( vec_put [i] . vm opts VO_COLLECTING 0 )
    ( sweep_files vm )
}

@ finalize_one inout Vm vm Coroutine co ( Rc Table ) t → v {
    : Value v @ Value { Tab ( rc_clone [Table] t ) }
    // (An object may be marked for finalization again from here on.)
    ( set_finalized t F )
    : Value f ( find_mm vm v EV_GC )
    ? ! ( is_function f ) { ^ } {}
    : ( Vec Value ) args ( vec_new [Value] )
    ( vec_push [Value] args v )
    // The values an open call left are above the top.
    : i open ( co_get co CO_OPEN )
    : i top ( co_get co CO_TOP )
    ? > open top { ( co_put co CO_TOP open ) } {}
    : ( Vec Value ) rets ( vec_new [Value] )
    ( vec_append [Value] rets ( vec_split_off_packed [Value] . vm rets 0 ) )
    : i depth ( co_get co CO_DEPTH )
    : i fnslot ( co_get co CO_FN )
    ?? ( call_unframed vm co f args 0 IN_GC ) {
        T _x → {}
        F e → {
            ( co_put co CO_DEPTH depth )
            = . vm handled F
            ? != 0 ( vec_at [i] . vm opts VO_WARN ) {
                ( nurl_eprint `Lua warning: error in __gc (` )
                : String t2 ( to_text e )
                ( nurl_eprint ( string_data t2 ) )
                ( nurl_eprint `)\n` )
            } {}
        }
    }
    ( vec_clear [Value] . vm rets )
    ( vec_append [Value] . vm rets rets )
    ( co_put co CO_FN fnslot )
    ( co_put co CO_TOP top )
    ( co_put co CO_OPEN open )
}

// A round when enough objects were made since the last one.
@ maybe_collect inout Vm vm Coroutine co → v {
    : ( Vec i ) o . vm opts
    : i made + ( vec_at [i] o VO_MADE ) 1
    ( vec_put [i] o VO_MADE made )
    ? | < made 2000 < made * 2 ( vec_at [i] o VO_LIVE ) { ^ } {}
    ? != 0 ( vec_at [i] o VO_STOPPED ) { ^ } {}
    ( collect vm co )
}

// Every object that still waits for its finalizer, at the end of the
// state.
@ finalize_all inout Vm vm Coroutine co → v {
    : ~ i rounds 0
    ~ & > ( vec_len [( Rc Table )] . vm finalize ) 0 < rounds 100000 {
        ?? ( vec_pop [( Rc Table )] . vm finalize ) { T t → { ( finalize_one vm co t ) } F → {} }
        = rounds + rounds 1
    }
}
