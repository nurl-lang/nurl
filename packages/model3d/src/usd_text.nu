// model3d/usd_text.nu — a USD text file (usda) made into a `UsLayer`. Values are
// passed over, not read: a field keeps where its value starts.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `textscan.nu`
$ `usd_names.nu`
$ `usd_layer.nu`

@ us_is_text ( Slice u ) b → b { ^ ( _tx_is b 0 `#usda` ) }

// Past blanks, ends of lines, comments and semicolons.
@ us_gap ( Slice u ) b inout i at → v {
    ~ T {
        : i c ( slice_byte b at )
        ? | | == c 32 & >= c 9 <= c 13 == c 59 { = at + at 1 } {
            ? == c 35 { = at ( _tx_next_line b at ) } { ^ }
        }
    }
}

inline @ us_word_byte i c → b { ^ | | | & >= | c 32 97 <= | c 32 122 ( _tx_digit c ) == c 95 >= c 128 }

// A word, `:` within it too; empty where there is none.
@ __word ( Slice u ) b inout i at → ( Slice u ) {
    : i from at
    ~ | ( us_word_byte ( slice_byte b at ) ) & == ( slice_byte b at ) 58 > at from { = at + at 1 }
    ^ ( slice_window [u] b from - at from )
}

// Past a text in quotes, single or threefold; `into` gets where its inside is.
: UsQuote { i from i to }

@ us_quoted ( Slice u ) b inout i at inout UsState e → UsQuote {
    : i q ( slice_byte b at )
    : i n ( slice_len [u] b )
    : i start at
    ? & == ( slice_byte b + at 1 ) q == ( slice_byte b + at 2 ) q {
        : ~ i k + at 3
        ~ < k n {
            : i c ( slice_byte b k )
            ? == c 92 { = k + k 2 } {
                ? & & == c q == ( slice_byte b + k 1 ) q == ( slice_byte b + k 2 ) q {
                    = at + k 3
                    ^ @ UsQuote { + start 3 k }
                } { = k + k 1 }
            }
        }
    } {
        : ~ i k + at 1
        ~ < k n {
            : i c ( slice_byte b k )
            ? == c 92 { = k + k 2 } {
                ? == c q { = at + k 1 ^ @ UsQuote { + start 1 k } } {}
                ? == c 10 { ( us_fail_at e `a text is not closed` start ) ^ @ UsQuote { start start } } {}
                = k + k 1
            }
        }
    }
    ( us_fail_at e `a text is not closed` start )
    ^ @ UsQuote { start start }
}

// Past an asset's name, @name@ or @@@name@@@.
@ us_asset ( Slice u ) b inout i at inout UsState e → UsQuote {
    : i n ( slice_len [u] b )
    : i start at
    ? & == ( slice_byte b + at 1 ) 64 == ( slice_byte b + at 2 ) 64 {
        : ~ i k + at 3
        ~ < k n {
            ? & & == ( slice_byte b k ) 64 == ( slice_byte b + k 1 ) 64 == ( slice_byte b + k 2 ) 64 {
                = at + k 3
                ^ @ UsQuote { + start 3 k }
            } {}
            = k + k 1
        }
    } {
        : i k ? < + at 1 n ( _slice_index_byte b + at 1 n 64 ) n
        ? < k n { = at + k 1 ^ @ UsQuote { + start 1 k } } {}
    }
    ( us_fail_at e `an asset's name is not closed` start )
    ^ @ UsQuote { start start }
}

// Past a path in < and >.
@ us_angled ( Slice u ) b inout i at inout UsState e → UsQuote {
    : i n ( slice_len [u] b )
    : i start at
    : i k ( _slice_index_byte b at n 62 )
    ? >= k n { ( us_fail_at e `a path is not closed` start ) = at n ^ @ UsQuote { start start } } {}
    = at + k 1
    ^ @ UsQuote { + start 1 k }
}

// Past a list of nothing but numbers and tuples, from its [ on; `at` stays where
// there is anything else in it.
@ __pass_numbers ( Slice u ) b inout i at → v {
    : i n ( slice_len [u] b )
    : ~ i k + at 1
    ~ < k n {
        : i c ( slice_byte b k )
        ? | & >= c 40 <= c 57 | | == c 32 == c 10 == c 101 { = k + k 1 } {
            ? == c 93 { = at + k 1 } {}
            ^
        }
    }
}

// Past a value: a number, a word, a text, an asset, a path, a list, a tuple, a
// dictionary. `refs`: an asset may have a path and an offset behind it.
@ us_pass ( Slice u ) b inout i at b refs inout UsState e → v {
    : i n ( slice_len [u] b )
    : i start at
    : ~ i deep 0
    ~ T {
        ( us_gap b at )
        ? >= at n { ( us_fail_at e `a value is not closed` start ) ^ } {}
        : i c ( slice_byte b at )
        : i before at
        ? == c 91 { ( __pass_numbers b at ) } {}
        ? > at before {} { ? | == c 34 == c 39 { : UsQuote _q ( us_quoted b at e ) } {
                ? == c 64 {
                    : UsQuote _a ( us_asset b at e )
                    ? refs { ( __pass_tail b at e ) } {}
                } {
                    ? == c 60 {
                        : UsQuote _p ( us_angled b at e )
                        ? & refs == deep 0 { ( __pass_offset b at e ) } {}
                    } {
                        ? | | == c 91 == c 40 == c 123 { = deep + deep 1 = at + at 1 } {
                            ? | | == c 93 == c 41 == c 125 {
                                ? == deep 0 { ( us_fail_at e `a value should stand here` at ) ^ } {}
                                = deep - deep 1
                                = at + at 1
                            } {
                                ? | | == c 44 == c 58 == c 61 {
                                    ? == deep 0 { ( us_fail_at e `a value should stand here` at ) ^ } {}
                                    = at + at 1
                                } {
                                    // a number or a word
                                    : i from at
                                    ~ | | ( us_word_byte ( slice_byte b at ) ) == ( slice_byte b at ) 46 | == ( slice_byte b at ) 45 == ( slice_byte b at ) 43 { = at + at 1 }
                                    ? == at from { ( us_fail_at e `a value should stand here` at ) ^ } {}
                                }
                            }
                        }
                    }
                }
            } }
        ? | ( us_bad e ) == deep 0 { ^ } {}
    }
}

@ __pass_tail ( Slice u ) b inout i at inout UsState e → v {
    : ~ i k at
    ( us_gap b k )
    ? == ( slice_byte b k ) 60 { : UsQuote _p ( us_angled b k e ) = at k } {}
    ( __pass_offset b at e )
}

@ __pass_offset ( Slice u ) b inout i at inout UsState e → v {
    : ~ i k at
    ( us_gap b k )
    ? == ( slice_byte b k ) 40 { ( us_pass b k F e ) = at k } {}
}

// ── the layer ──

@ us_read_text ( Slice u ) b i file inout UsNames n inout UsState e → UsLayer {
    : ~ UsLayer l ( us_layer file F )
    : ~ i at ( _tx_next_line b 0 )
    ( us_gap b at )
    ? == ( slice_byte b at ) 40 { ( __metadata b at l 0 -1 n e ) } {}
    ( __body b at l 0 0 n e )
    ^ l
}

@ __op ( Slice u ) w → i {
    ^ ? ( slice_bytes_eq w ( slice_of_str `add` ) ) 1
    ? ( slice_bytes_eq w ( slice_of_str `prepend` ) ) 2
    ? ( slice_bytes_eq w ( slice_of_str `append` ) ) 3
    ? ( slice_bytes_eq w ( slice_of_str `delete` ) ) 4
    ? ( slice_bytes_eq w ( slice_of_str `reorder` ) ) 5 0
}

// The name the crate form has for a field.
@ __field_name ( Slice u ) w inout UsNames n → i {
    ? ( slice_bytes_eq w ( slice_of_str `inherits` ) ) { ^ US_INHERIT_PATHS } {}
    ? ( slice_bytes_eq w ( slice_of_str `variants` ) ) { ^ US_VARIANT_SELECTION } {}
    ? ( slice_bytes_eq w ( slice_of_str `variantSets` ) ) { ^ US_VARIANT_SET_NAMES } {}
    ^ ( us_name n w )
}

// ( key = value … ) on a property or (prop < 0) on a spec.
@ __metadata ( Slice u ) b inout i at inout UsLayer l i spec i prop inout UsNames n inout UsState e → v {
    = at + at 1
    ~ ! ( us_bad e ) {
        ( us_gap b at )
        : i c ( slice_byte b at )
        ? == c 41 { = at + at 1 ^ } {}
        ? | == c 34 == c 39 { : UsQuote _q ( us_quoted b at e ) } {
            : i start at
            : ~ ( Slice u ) w ( __word b at )
            : i op ( __op w )
            ? > op 0 { ( us_gap b at ) = w ( __word b at ) } {}
            ( us_gap b at )
            ? | == 0 ( slice_len [u] w ) != ( slice_byte b at ) 61 { ( us_fail_at e `a name and an = should stand here` start ) ^ } {}
            = at + at 1
            ( us_gap b at )
            : i name ( __field_name w n )
            ? >= prop 0 { ( us_add_prop_field l prop name op at ) } { ( us_add_field l spec name op at ) }
            ( us_pass b at T e )
        }
    }
}

@ __body ( Slice u ) b inout i at inout UsLayer l i spec i deep inout UsNames n inout UsState e → v {
    ~ ! ( us_bad e ) {
        ( us_gap b at )
        ? >= at ( slice_len [u] b ) { ? > deep 0 { ( us_fail_at e `a brace is not closed` at ) } {} ^ } {}
        ? == ( slice_byte b at ) 125 {
            ? == deep 0 { ( us_fail_at e `a brace that closes nothing` at ) } {}
            = at + at 1
            ^
        } {}
        ( __statement b at l spec deep n e )
    }
}

@ __statement ( Slice u ) b inout i at inout UsLayer l i spec i deep inout UsNames n inout UsState e → v {
    : i start at
    : ~ ( Slice u ) w ( __word b at )
    ? ( slice_bytes_eq w ( slice_of_str `def` ) ) { ( __prim b at l spec @ UsHow { UsDef } deep n e ) ^ } {}
    ? ( slice_bytes_eq w ( slice_of_str `over` ) ) { ( __prim b at l spec @ UsHow { UsOver } deep n e ) ^ } {}
    ? ( slice_bytes_eq w ( slice_of_str `class` ) ) { ( __prim b at l spec @ UsHow { UsClass } deep n e ) ^ } {}
    ? ( slice_bytes_eq w ( slice_of_str `variantSet` ) ) { ( __variants b at l spec deep n e ) ^ } {}
    : i op ( __op w )
    ? > op 0 {
        ( us_gap b at )
        = w ( __word b at )
        ? == op 5 {
            ? ( slice_bytes_eq w ( slice_of_str `rel` ) ) { ( us_gap b at ) : ( Slice u ) _r ( __word b at ) } {}
            ( __equals b at e )
            ( us_pass b at F e )
            ^
        } {}
    } {}
    ~ | | ( slice_bytes_eq w ( slice_of_str `custom` ) ) ( slice_bytes_eq w ( slice_of_str `uniform` ) ) | ( slice_bytes_eq w ( slice_of_str `varying` ) ) ( slice_bytes_eq w ( slice_of_str `config` ) ) {
        ( us_gap b at )
        = w ( __word b at )
    }
    ? == 0 ( slice_len [u] w ) { ( us_fail_at e `a prim, a property or a brace should stand here` start ) ^ } {}
    ? == spec 0 { ( us_fail_at e `a property outside a prim` start ) ^ } {}
    : b rel ( slice_bytes_eq w ( slice_of_str `rel` ) )
    : ~ i type 0
    ? ! rel {
        // the type with its brackets
        : i from at
        ? & == ( slice_byte b at ) 91 == ( slice_byte b + at 1 ) 93 { = at + at 2 } {}
        : i wn + ( slice_len [u] w ) - at from
        = type ( us_name n ( slice_window [u] b - at wn wn ) )
    } {}
    ( us_gap b at )
    : ( Slice u ) pw ( __word b at )
    : i name ( us_name n pw )
    ? == name 0 { ( us_fail_at e `a property's name should stand here` at ) ^ } {}
    : i path ( us_property n . ( vec_at [UsSpec] . l specs spec ) path name )
    : i had ( us_spec_at l path )
    : i prop ? >= had 0 had ( us_add_prop l spec name rel type )
    ? < had 0 {
        : ?i _o ( map_set [i i] . l by_path path prop \ i x → i { ^ ( hash_untrusted_int x ) } \ i x i y → b { ^ == x y } )
    } {}
    : ~ i field ? rel US_TARGET_PATHS US_DEFAULT
    ? == ( slice_byte b at ) 46 {
        = at + at 1
        : ( Slice u ) what ( __word b at )
        = field ? ( slice_bytes_eq what ( slice_of_str `timeSamples` ) ) US_TIME_SAMPLES ? ( slice_bytes_eq what ( slice_of_str `connect` ) ) US_CONNECTION_PATHS ( us_name n what )
    } {}
    ( us_gap b at )
    ? == ( slice_byte b at ) 61 {
        = at + at 1
        ( us_gap b at )
        ( us_add_prop_field l prop field op at )
        ( us_pass b at F e )
        ( us_gap b at )
    } {}
    ? == ( slice_byte b at ) 40 { ( __metadata b at l spec prop n e ) } {}
}

@ __equals ( Slice u ) b inout i at inout UsState e → v {
    ( us_gap b at )
    ? != ( slice_byte b at ) 61 { ( us_fail_at e `an = should stand here` at ) ^ } {}
    = at + at 1
    ( us_gap b at )
}

@ __prim ( Slice u ) b inout i at inout UsLayer l i parent UsHow how i deep inout UsNames n inout UsState e → v {
    ( us_gap b at )
    : i type ( us_name n ( __word b at ) )
    ( us_gap b at )
    ? & != ( slice_byte b at ) 34 != ( slice_byte b at ) 39 { ( us_fail_at e `a prim's name should stand here` at ) ^ } {}
    : i start at
    : UsQuote q ( us_quoted b at e )
    : i path ( us_child n . ( vec_at [UsSpec] . l specs parent ) path ( us_name n ( slice_window [u] b . q from - . q to . q from ) ) )
    ? == path 0 { ( us_fail_at e `a prim without a name, or too deep` start ) ^ } {}
    : i spec ( __open_spec l parent path how type )
    ( __block b at l spec deep n e )
}

// The spec of a prim or a variant; one that is there already is gone on with.
@ __open_spec inout UsLayer l i parent i path UsHow how i type → i {
    : i had ( us_spec_at l path )
    : i spec ( us_spec l path )
    ? < had 0 { ( us_add_kid l parent spec ) } {}
    : ~ UsSpec s ( vec_at [UsSpec] . l specs spec )
    = . s how how
    ? != type 0 { = . s type type } {}
    ( vec_put [UsSpec] . l specs spec s )
    ^ spec
}

// ( metadata ) { body }
@ __block ( Slice u ) b inout i at inout UsLayer l i spec i deep inout UsNames n inout UsState e → v {
    ( us_gap b at )
    ? == ( slice_byte b at ) 40 { ( __metadata b at l spec -1 n e ) ( us_gap b at ) } {}
    ? != ( slice_byte b at ) 123 { ( us_fail_at e `a brace should stand here` at ) ^ } {}
    = at + at 1
    ( __body b at l spec + deep 1 n e )
}

@ __variants ( Slice u ) b inout i at inout UsLayer l i spec i deep inout UsNames n inout UsState e → v {
    ( us_gap b at )
    ? & != ( slice_byte b at ) 34 != ( slice_byte b at ) 39 { ( us_fail_at e `a variant set's name should stand here` at ) ^ } {}
    : UsQuote set ( us_quoted b at e )
    ( __equals b at e )
    ? | ( us_bad e ) != ( slice_byte b at ) 123 { ( us_fail_at e `a brace should stand here` at ) ^ } {}
    = at + at 1
    ~ ! ( us_bad e ) {
        ( us_gap b at )
        : i c ( slice_byte b at )
        ? == c 125 { = at + at 1 ^ } {}
        ? & != c 34 != c 39 { ( us_fail_at e `a variant's name should stand here` at ) ^ } {}
        : UsQuote q ( us_quoted b at e )
        : ~ String name ( string_from `{` )
        ( string_push_window name b . set from - . set to . set from )
        ( string_push_char name 61 )
        ( string_push_window name b . q from - . q to . q from )
        ( string_push_char name 125 )
        : i path ( us_child n . ( vec_at [UsSpec] . l specs spec ) path ( us_name n ( string_bytes name ) ) )
        ? == path 0 { ( us_fail_at e `variants inside variants too deep` at ) ^ } {}
        : i v ( __open_spec l spec path @ UsHow { UsVariant } 0 )
        ( __block b at l v deep n e )
    }
}
