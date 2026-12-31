// model3d/usd_stage.nu — a stage: every prim out of all that is said about it.
//
// A layer and the layers it is made of (sublayers) are a stack. What a prim is
// stands at its path in the root stack, and wherever its arcs lead: inherited
// classes, chosen variants, references, payloads, specialized classes, in this
// order of strength, each with arcs of its own. A `UsIndex` lists those places,
// strongest first; it is made once for each place in each stack.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/hash_keyed.nu`
$ `files.nu`
$ `usd_names.nu`
$ `usd_layer.nu`
$ `usd_value.nu`
$ `usd_files.nu`

// A layer in a stack: its time t is off + scale · t of the stack's.
: UsMember { i layer f off f scale }

// How paths that an arc's target names become paths of the prim that has the
// arc: what starts with `from` starts with `to`. `same`: the arc stays in its
// stack, so all other paths mean what they say; else they mean nothing.
: UsTurn { i from i to b same }

// What is said about a prim in one place. `turns` is a chain of UsTurn.
: UsSite { i layer i spec f off f scale i turns }

// An arc of a prim: where it leads. rank: 1 inherits, 2 a variant, 3 a
// reference, 4 a payload, 5 specializes.
: UsArc { i rank i stack i path i choices f off f scale i turn }

// `own`: how many of the sites are in the stack itself, `late`: where those
// begin that specialized classes give, weaker than all others.
: UsIndex { ( Vec UsSite ) sites i own i late ( Vec UsArc ) arcs }

// Choices of variants made by whoever refers to a prim; `above` are those for
// the prim's parent.
: UsChoices { i above ( Vec UsRef ) list }

: UsLink { i turn i next }

: UsStage {
    UsNames names
    UsOpen open
    ( Vec UsLayer ) layers
    ( Vec UsNamed ) origins
    ( Vec ( Vec UsMember ) ) stacks
    ( Vec i ) stack_of  // of a layer: its stack, -1 while it has none
    ( Vec UsChoices ) choices  // 0: none
    ( Vec UsTurn ) turns
    ( Vec UsLink ) links  // 0: the end of a chain
    ( HashMap i i ) link_of
    ( HashMap String i ) by_key  // choices and turns by what they are
    ( Vec UsIndex ) indexes  // 0: nothing
    ( HashMap i i ) index_of  // by a path and the number of its place
    ( HashMap i i ) place_of  // …a stack with choices
    UsState state
    f start  // the time at which the scene stands
}

// What the properties of a spec say, US_SAYS and the like. (Gone through once,
// however many prims refer to it.)
@ us_told UsStage s i layer i spec → i {
    : UsLayer l ( vec_at [UsLayer] . s layers layer )
    : i had ( us_known l spec )
    ? != 0 & had US_KNOWN { ^ had } {}
    : ~ i o US_KNOWN
    : ~ i k . ( vec_at [UsSpec] . l specs spec ) prop
    ~ >= k 0 {
        : UsProp q ( vec_at [UsProp] . l props k )
        : b timed >= ( us_prop_field l k US_TIME_SAMPLES ) 0
        : String t ( vec_at [String] . . s names text . q name )
        ? timed { = o | o US_SAMPLED } {}
        ? | ( string_starts_with t `xformOp` ) | == . q name US_VISIBILITY ( string_starts_with t `material:` ) {} { = o | o ? timed | US_SAYS US_TIMED US_SAYS }
        = k . q next
    }
    ( us_know l spec o )
    ^ ( us_known l spec )
}

@ _us_find_text ( HashMap String i ) m String key → i {
    ^ ?? ( map_get [String i] m key \ String x → i { ^ ( hash_untrusted_bytes ( string_bytes x ) ) } \ String x String y → b { ^ ( string_eq x y ) } ) { T v → v F → -1 }
}

@ _us_keep_text ( HashMap String i ) m String key i v → v {
    // bounded: asked for with what it leads to
    : ?i _o ( map_set [String i] m ( string_clone key ) v \ String x → i { ^ ( hash_untrusted_bytes ( string_bytes x ) ) } \ String x String y → b { ^ ( string_eq x y ) } )
}

@ _us_find ( HashMap i i ) m i key → i {
    ^ ?? ( map_get [i i] m key \ i x → i { ^ ( hash_untrusted_int x ) } \ i x i y → b { ^ == x y } ) { T v → v F → -1 }
}

@ _us_keep ( HashMap i i ) m i key i v → v {
    : ?i _o ( map_set [i i] m key v \ i x → i { ^ ( hash_untrusted_int x ) } \ i x i y → b { ^ == x y } )
}

@ us_stage ( Slice u ) bytes Around around → UsStage {
    : ~ UsStage s @ UsStage {
        ( us_names ) ( us_open bytes around ) ( vec_new [UsLayer] ) ( vec_new [UsNamed] ) ( vec_new [( Vec UsMember )] ) ( vec_new [i] )
        ( vec_new [UsChoices] ) ( vec_new [UsTurn] ) ( vec_new [UsLink] ) ( map_new [i i] ) ( map_new [String i] )
        ( vec_new [UsIndex] ) ( map_new [i i] ) ( map_new [i i] ) ( us_state ( slice_len [u] bytes ) ) 0.0
    }
    ( vec_push [UsChoices] . s choices @ UsChoices { 0 ( vec_new [UsRef] ) } )
    ( vec_push [UsLink] . s links @ UsLink { 0 0 } )
    ( vec_push [UsIndex] . s indexes @ UsIndex { ( vec_new [UsSite] ) 0 0 ( vec_new [UsArc] ) } )
    : i root ( us_add_layer s @ UsNamed { 0 -1 0 } )
    ? | < root 0 ( us_bad . s state ) { ^ s } {}
    : i _k ( us_stack s root )
    ^ s
}

@ us_layer_bytes UsStage s i layer → ( Slice u ) { ^ ( us_bytes . . s open files . ( vec_at [UsLayer] . s layers layer ) file ) }

// ── layers ──

// A layer more, -1 where it cannot be read. For the first one that is an error;
// one that others lead to is left out, as a file that is not there is.
@ us_add_layer inout UsStage s UsNamed from → i {
    : ~ UsNamed origin from
    : ~ UsState e ( us_state 0 )
    = . e ask . . s state ask
    : UsLayer l ( us_load . s open origin . s names e )
    ( __spend s . . e ask left )
    ? ( us_bad e ) {
        ? == 0 ( vec_len [UsLayer] . s layers ) { ( us_stage_fail s ( string_data . e why ) ) } {}
        ^ -1
    } {}
    // (what a file beside holds counts as what the first one does)
    ? > ( vec_len [UsLayer] . s layers ) 0 { ( __spend s + . . e ask left * BUDGET_TIMES ( slice_len [u] ( us_bytes . . s open files . l file ) ) ) } {}
    ( vec_push [UsLayer] . s layers l )
    ( vec_push [UsNamed] . s origins origin )
    ( vec_push [i] . s stack_of -1 )
    ^ - ( vec_len [UsLayer] . s layers ) 1
}

@ __spend inout UsStage s i left → v {
    : ~ UsState e ( us_state 0 )
    ( string_append . e why . . s state why )
    = . . e ask left left
    = . s state e
}

// The layer a name in layer `from` means, -1 where there is none.
@ us_layer_named inout UsStage s i from i asset → i {
    : UsNamed o ( vec_at [UsNamed] . s origins from )
    : String path ( us_joined ( us_text . s names . o name ) ( us_text . s names asset ) )
    : UsNamed f ( us_find . s open . o pack path . s names )
    ? < . f place 0 { ^ -1 } {}
    : ~ i k 0
    ~ < k ( vec_len [UsNamed] . s origins ) {
        : UsNamed x ( vec_at [UsNamed] . s origins k )
        // (an archive's first layer has a place of its own)
        ? | == . x place . f place == ( __outer s k ) . f place { ^ k } {}
        = k + k 1
    }
    ^ ( us_add_layer s f )
}

// The archive's own place, for a layer that is the first in it.
@ __outer UsStage s i layer → i {
    : UsNamed x ( vec_at [UsNamed] . s origins layer )
    ? < . x pack 0 { ^ -1 } {}
    : UsPlace p ( vec_at [UsPlace] . . . s open files places . x place )
    ? != . x place . ( vec_at [UsPack] . . s open packs . x pack ) first { ^ -1 } {}
    : ~ i k 0
    ~ < k . x place {
        : UsPlace q ( vec_at [UsPlace] . . . s open files places k )
        ? & == . q whole . p whole == . q from 0 { ^ k } {}
        = k + k 1
    }
    ^ -1
}

@ us_layer_number UsStage s i layer i name f or → f {
    : UsLayer l ( vec_at [UsLayer] . s layers layer )
    : i k ( us_spec_field l 0 name )
    ? < k 0 { ^ or } {}
    : ~ UsState quiet ( us_state 0 )
    : ( Vec f ) v ( us_nums ( us_layer_bytes s layer ) l ( vec_at [UsField] . l fields k ) quiet )
    ^ ? > ( vec_len [f] v ) 0 ( vec_at [f] v 0 ) or
}

@ us_layer_word inout UsStage s i layer i name → i {
    : UsLayer l ( vec_at [UsLayer] . s layers layer )
    : i k ( us_spec_field l 0 name )
    ^ ? < k 0 0 ( us_word ( us_layer_bytes s layer ) l ( vec_at [UsField] . l fields k ) . s names . s state )
}

// How many of a layer's time codes a second has.
@ us_rate UsStage s i layer → f {
    : f r ( us_layer_number s layer US_TIME_CODES_PER_SECOND ( us_layer_number s layer US_FRAMES_PER_SECOND 24.0 ) )
    ^ ? & > r 0.0 < r 1.0e9 r 24.0
}

// ── stacks ──

@ us_stack inout UsStage s i layer → i {
    : i had ( vec_at [i] . s stack_of layer )
    ? >= had 0 { ^ had } {}
    : ( Vec UsMember ) m ( vec_new [UsMember] )
    ( __members s layer 0.0 1.0 0 m )
    : i k ( vec_len [( Vec UsMember )] . s stacks )
    ( vec_push [( Vec UsMember )] . s stacks m )
    ( vec_put [i] . s stack_of layer k )
    ^ k
}

@ __members inout UsStage s i layer f off f scale i deep ( Vec UsMember ) into → v {
    // (a layer that is there already is not taken twice: circles end)
    ~ x into { ? == . x layer layer { ^ } {} }
    ? | > deep 64 >= ( vec_len [UsMember] into ) 4096 { ( us_stage_fail s `layers more than 64 deep in each other, or more than 4096 in one stack` ) ^ } {}
    ( vec_push [UsMember] into @ UsMember { layer off scale } )
    : ( Vec UsRef ) subs ( __sublayers s layer )
    ~ r subs {
        : i sub ( us_layer_named s layer . r asset )
        ? & >= sub 0 ! ( us_bad . s state ) {
            : f ratio / ( us_rate s layer ) ( us_rate s sub )
            ( __members s sub + off * scale . r off * * scale . r scale ratio + deep 1 into )
        } {}
    }
}

@ __sublayers inout UsStage s i layer → ( Vec UsRef ) {
    : UsLayer l ( vec_at [UsLayer] . s layers layer )
    : i k ( us_spec_field l 0 US_SUB_LAYERS )
    ? < k 0 { ^ ( vec_new [UsRef] ) } {}
    : ( Slice u ) b ( us_layer_bytes s layer )
    : ( Vec UsEdit ) ed ( us_edits b l . ( vec_at [UsSpec] . l specs 0 ) field US_SUB_LAYERS US_ROOT . s names . s state )
    ? == 0 ( vec_len [UsEdit] ed ) { ^ ( vec_new [UsRef] ) } {}
    // bounded: one list, as the file writes it
    : ( Vec UsRef ) out ( vec_clone [UsRef] . ( vec_at [UsEdit] ed 0 ) items )
    : i ko ( us_spec_field l 0 US_SUB_LAYER_OFFSETS )
    ? & . l crate >= ko 0 {
        : ( Vec f ) o ( us_offsets b . ( vec_at [UsField] . l fields ko ) rep )
        : ~ i j 0
        ~ & < j ( vec_len [UsRef] out ) <= + * 2 j 2 ( vec_len [f] o ) {
            : ~ UsRef r ( vec_at [UsRef] out j )
            = . r off ( vec_at [f] o * 2 j )
            = . r scale ( vec_at [f] o + * 2 j 1 )
            ( vec_put [UsRef] out j r )
            = j + j 1
        }
    } {}
    ^ out
}

// The prim a file stands for when a reference names none.
@ us_default_path inout UsStage s i layer → i {
    : i name ( us_layer_word s layer US_DEFAULT_PRIM )
    ? == name 0 {
        : UsLayer l ( vec_at [UsLayer] . s layers layer )
        : i kid . ( vec_at [UsSpec] . l specs 0 ) kid
        // (a file with one prim leaves no doubt)
        ? < kid 0 { ^ 0 } {}
        : UsSpec k ( vec_at [UsSpec] . l specs kid )
        ^ ? < . k next 0 . k path 0
    } {}
    ^ ( us_path . s names ( string_bytes ( us_text . s names name ) ) US_ROOT )
}

// ── chains of turns ──

@ __turn_of inout UsStage s UsTurn t → i {
    : ~ String key ( string_from `t` )
    ( string_push_int key . t from ) ( string_push_char key 32 ) ( string_push_int key . t to ) ( string_push_char key ? . t same 61 33 )
    : i had ( _us_find_text . s by_key key )
    ? >= had 0 { ^ had } {}
    : i k ( vec_len [UsTurn] . s turns )
    ( vec_push [UsTurn] . s turns t )
    ( _us_keep_text . s by_key key k )
    ^ k
}

@ __link inout UsStage s i turn i next → i {
    : i key | << turn 32 next
    ?? ( map_get [i i] . s link_of key \ i x → i { ^ ( hash_untrusted_int x ) } \ i x i y → b { ^ == x y } ) { T v → { ^ v } F → {} }
    : i k ( vec_len [UsLink] . s links )
    ( vec_push [UsLink] . s links @ UsLink { turn next } )
    : ?i _o ( map_set [i i] . s link_of key k \ i x → i { ^ ( hash_untrusted_int x ) } \ i x i y → b { ^ == x y } )
    ^ k
}

// The chain with one more turn at its end.
@ __then inout UsStage s i chain i turn → i {
    ? == chain 0 { ^ ( __link s turn 0 ) } {}
    : UsLink l ( vec_at [UsLink] . s links chain )
    : i rest ( __then s . l next turn )
    ^ ( __link s . l turn rest )
}

// What a path that a site names is on the stage, 0 for nothing.
@ us_stage_path inout UsStage s UsSite at i path → i {
    : ~ i p path
    : ~ i c . at turns
    ~ & != c 0 != p 0 {
        : UsLink l ( vec_at [UsLink] . s links c )
        : UsTurn t ( vec_at [UsTurn] . s turns . l turn )
        : i q ( us_moved . s names p . t from . t to )
        ? != q 0 { = p q } { ? . t same {} { = p 0 } }
        = c . l next
    }
    ^ ? == p 0 0 ( us_plain . s names p )
}

// ── choices ──

@ __choices_of inout UsStage s i above ( Vec UsRef ) list → i {
    ? & == above 0 == 0 ( vec_len [UsRef] list ) { ^ 0 } {}
    : ~ String key ( string_from `c` )
    ( string_push_int key above )
    ~ r list { ( string_push_char key 32 ) ( string_push_int key . r asset ) ( string_push_char key 61 ) ( string_push_int key . r path ) }
    : i had ( _us_find_text . s by_key key )
    ? >= had 0 { ^ had } {}
    // (the list, and its words by which it is found again)
    ? ( us_stage_may s + 1 ( vec_len [UsRef] list ) 96 ) {} { ^ 0 }
    : i k ( vec_len [UsChoices] . s choices )
    // bounded: asked for just now
    ( vec_push [UsChoices] . s choices @ UsChoices { above ( vec_clone [UsRef] list ) } )
    ( _us_keep_text . s by_key key k )
    ^ k
}

@ __choice ( Vec UsRef ) list i set → i {
    ~ r list { ? == . r asset set { ^ . r path } {} }
    ^ 0
}

// ── lists over the layers of a stack ──

// An entry with the site that names it. `file`: the file its name means there, by
// where it lies, as another layer may call it otherwise; 0 for none.
: UsNamedBy { UsRef r i layer f off f scale i file }

@ __same_ref UsNamedBy a UsNamedBy b → b {
    ^ & & & == . a file . b file == . . a r path . . b r path == . . a r off . . b r off == . . a r scale . . b r scale
}

@ __file_meant inout UsStage s i layer i asset → i {
    ? == asset 0 { ^ 0 } {}
    : UsNamed o ( vec_at [UsNamed] . s origins layer )
    : ~ String t ( string_new )
    ( string_push_int t . o pack )
    ( string_push_char t 58 )
    ( string_append t ( us_joined ( us_text . s names . o name ) ( us_text . s names asset ) ) )
    ^ ( us_name . s names ( string_bytes t ) )
}

@ __place_of_ref ( Vec UsNamedBy ) list UsNamedBy r → i {
    : ~ i k 0
    ~ < k ( vec_len [UsNamedBy] list ) { ? ( __same_ref ( vec_at [UsNamedBy] list k ) r ) { ^ k } {} = k + k 1 }
    ^ -1
}

// The order in which the edits of one place are made: all there is, taken out,
// added, in front, behind.
@ us_edit_order i step → i { ^ ?? step { 0 → 0 1 → 4 2 → 1 3 → 2 _ → 3 } }

// How many references, classes or variant sets one prim may have.
: i US_LIST_MOST 2000

// What the first `own` sites make of a list, from the weakest to the strongest.
@ __composed inout UsStage s ( Vec UsSite ) sites i name → ( Vec UsNamedBy ) {
    : ( Vec UsNamedBy ) out ( vec_new [UsNamedBy] )
    : ~ i k - ( vec_len [UsSite] sites ) 1
    ~ >= k 0 {
        : UsSite x ( vec_at [UsSite] sites k )
        : UsLayer l ( vec_at [UsLayer] . s layers . x layer )
        : UsSpec sp ( vec_at [UsSpec] . l specs . x spec )
        ? >= ( us_field l . sp field name ) 0 {
            : ( Vec UsEdit ) ed ( us_edits ( us_layer_bytes s . x layer ) l . sp field name . sp path . s names . s state )
            : ~ i step 0
            ~ < step 5 {
                : i op ( us_edit_order step )
                ~ d ed {
                    ? == . d op op {
                        ? == op 0 { ( vec_clear [UsNamedBy] out ) } {}
                        // (put in front one by one, so from the last)
                        : i many ( vec_len [UsRef] . d items )
                        : ~ i j 0
                        ~ < j many {
                            ? ( us_stage_may s + 1 ( vec_len [UsNamedBy] out ) 8 ) {} { ^ out }
                            : UsRef r ( vec_at [UsRef] . d items ? == op 2 - - many 1 j j )
                            : UsNamedBy y @ UsNamedBy { r . x layer . x off . x scale ( __file_meant s . x layer . r asset ) }
                            : i was ( __place_of_ref out y )
                            ? & >= was 0 != op 1 { : ?UsNamedBy _g ( vec_remove [UsNamedBy] out was ) } {}
                            ? | == op 4 & == op 1 >= was 0 {} {
                                ? == op 2 { : b _i ( vec_insert [UsNamedBy] out 0 y ) } { ( vec_push [UsNamedBy] out y ) }
                            }
                            ? > ( vec_len [UsNamedBy] out ) US_LIST_MOST { ( us_stage_fail s `a prim with more than 2000 references` ) ^ out } {}
                            = j + j 1
                        }
                    } {}
                }
                = step + step 1
            }
        } {}
        = k - k 1
    }
    ^ out
}

// ── the index of a prim ──

: i US_NEST 200

@ us_index inout UsStage s i stack i path i choices → i { ^ ( __index s stack path choices 0 ) }

@ __index inout UsStage s i stack i path i choices i deep → i {
    ? | == path 0 ( us_bad . s state ) { ^ 0 } {}
    ? > deep US_NEST { ( us_stage_fail s `references more than 200 deep in each other` ) ^ 0 } {}
    : i pair | << stack 32 choices
    : ~ i at ( _us_find . s place_of pair )
    ? < at 0 { = at ( map_len [i i] . s place_of ) ( _us_keep . s place_of pair at ) } {}
    : i key | << at 32 path
    : i had ( _us_find . s index_of key )
    ? >= had 0 { ^ had } {}
    // (whoever asks for it while it is made gets nothing: circles end)
    ( _us_keep . s index_of key 0 )
    : UsIndex x ( __made s stack path choices deep )
    ? & == 0 ( vec_len [UsSite] . x sites ) == 0 ( vec_len [UsArc] . x arcs ) { ^ 0 } {}
    ? ( us_stage_may s 1 512 ) {} { ^ 0 }
    ( vec_shrink_to_fit [UsSite] . x sites )
    ( vec_shrink_to_fit [UsArc] . x arcs )
    : i k ( vec_len [UsIndex] . s indexes )
    ( vec_push [UsIndex] . s indexes x )
    ( _us_keep . s index_of key k )
    ^ k
}

@ __made inout UsStage s i stack i path i choices i deep → UsIndex {
    : ( Vec UsSite ) own ( vec_new [UsSite] )
    // bounded: the layers of one stack, while one prim is made
    : ( Vec UsMember ) members ( vec_clone [UsMember] ( vec_at [( Vec UsMember )] . s stacks stack ) )
    ~ m members {
        : i spec ( us_spec_at ( vec_at [UsLayer] . s layers . m layer ) path )
        ? >= spec 0 { ( vec_push [UsSite] own @ UsSite { . m layer spec . m off . m scale 0 } ) } {}
    }
    // the choices: those made outside, then the prim's own
    : UsChoices given ( vec_at [UsChoices] . s choices choices )
    : i above . given above
    // bounded: one list of choices, while one prim is made
    : ( Vec UsRef ) picks ( vec_clone [UsRef] . given list )
    ~ x own {
        : UsLayer l ( vec_at [UsLayer] . s layers . x layer )
        : i f ( us_spec_field l . x spec US_VARIANT_SELECTION )
        ? >= f 0 {
            : ( Vec UsRef ) c ( us_choices ( us_layer_bytes s . x layer ) l ( vec_at [UsField] . l fields f ) . s names . s state )
            ~ r c { ? == ( __choice picks . r asset ) 0 { ( vec_push [UsRef] picks r ) } {} }
        } {}
    }
    : i mine ( __choices_of s above picks )
    : i outside ( __choices_of s 0 picks )
    : ( Vec UsArc ) arcs ( vec_new [UsArc] )
    ( __classes s own stack path outside US_INHERIT_PATHS 1 arcs )
    ( __variants_of s own stack path mine picks arcs )
    ( __references s own stack path outside US_REFERENCES 3 arcs )
    ( __references s own stack path outside US_PAYLOAD 4 arcs )
    ( __classes s own stack path outside US_SPECIALIZES 5 arcs )
    // the arcs of the prim above, one step further down
    : i up ( us_above . s names path )
    ? & > up US_ROOT ! ( us_is_variant . s names path ) {
        : i px ( __index s stack up above + deep 1 )
        : i name ( us_last . s names path )
        // bounded: the arcs of the prim above, while one prim is made
        : ( Vec UsArc ) pa ( vec_clone [UsArc] . ( vec_at [UsIndex] . s indexes px ) arcs )
        ~ a pa {
            : ~ UsArc y a
            = . y path ( us_child . s names . a path name )
            = . y choices ( __choices_of s . a choices picks )
            ? != . y path 0 { ( vec_push [UsArc] arcs y ) } {}
        }
    } {}
    // by rank, the prim's own arcs before those from above
    : ( Vec UsArc ) sorted ( vec_new [UsArc] )
    : ~ i rank 1
    ~ <= rank 5 {
        ~ a arcs { ? == . a rank rank { ( vec_push [UsArc] sorted a ) } {} }
        = rank + rank 1
    }
    // bounded: one for each layer that says something of the prim
    : ( Vec UsSite ) sites ( vec_clone [UsSite] own )
    : ( Vec UsSite ) late ( vec_new [UsSite] )
    : ( Vec UsArc ) good ( vec_new [UsArc] )
    ~ a sorted {
        : i ix ( __index s . a stack . a path . a choices + deep 1 )
        // bounded: asked for just below, one at a time
        : ( Vec UsSite ) in ( vec_clone [UsSite] . ( vec_at [UsIndex] . s indexes ix ) sites )
        : i from . ( vec_at [UsIndex] . s indexes ix ) late
        // (an arc that comes back to the prim or to one above it would never end)
        : b round ( __comes_back s in members path )
        ? round {} { ( vec_push [UsArc] good a ) }
        ? & ! round ( us_may . s state ( vec_len [UsSite] in ) 40 ) {
            : ~ i k 0
            ~ < k ( vec_len [UsSite] in ) {
                : UsSite x ( vec_at [UsSite] in k )
                : UsSite y @ UsSite { . x layer . x spec + . a off * . a scale . x off * . a scale . x scale ( __then s . x turns . a turn ) }
                ? | == . a rank 5 >= k from { ( vec_push [UsSite] late y ) } { ( vec_push [UsSite] sites y ) }
                = k + k 1
            }
        } {}
    }
    : i border ( vec_len [UsSite] sites )
    ( vec_extend [UsSite] sites late )
    ^ @ UsIndex { sites ( vec_len [UsSite] own ) border good }
}

// Does one of the sites stand, in this stack, at `path` or above it?
@ __comes_back UsStage s ( Vec UsSite ) sites ( Vec UsMember ) members i path → b {
    ~ x sites {
        ~ m members {
            ? == . m layer . x layer {
                : i at . ( vec_at [UsSpec] . ( vec_at [UsLayer] . s layers . x layer ) specs . x spec ) path
                : i d ( vec_at [i] . . s names deep at )
                : ~ i p path
                ~ > ( vec_at [i] . . s names deep p ) d { = p ( us_above . s names p ) }
                ? == p at { ^ T } {}
            } {}
        }
    }
    ^ F
}

@ __classes inout UsStage s ( Vec UsSite ) own i stack i path i choices i field i rank ( Vec UsArc ) into → v {
    : ( Vec UsNamedBy ) list ( __composed s own field )
    ~ x list {
        : i to . . x r path
        ? & != to 0 != to path { ( vec_push [UsArc] into @ UsArc { rank stack to choices 0.0 1.0 ( __turn_of s @ UsTurn { to path T } ) } ) } {}
    }
}

@ __variants_of inout UsStage s ( Vec UsSite ) own i stack i path i choices ( Vec UsRef ) picks ( Vec UsArc ) into → v {
    // the sets in their order, then those only the variants themselves tell of
    : ( Vec i ) sets ( vec_new [i] )
    : ( Vec UsNamedBy ) named ( __composed s own US_VARIANT_SET_NAMES )
    ~ x named { ( vec_push [i] sets . . x r asset ) }
    ~ p picks {
        : ~ b there F
        ~ x sets { ? == x . p asset { = there T } {} }
        ? there {} { ( vec_push [i] sets . p asset ) }
    }
    ~ set sets {
        : i pick ( __choice picks set )
        ? != pick 0 {
            : ~ String t ( string_from `{` )
            ( string_append t ( us_text . s names set ) )
            ( string_push_char t 61 )
            ( string_append t ( us_text . s names pick ) )
            ( string_push_char t 125 )
            : i to ( us_child . s names path ( us_name . s names ( string_bytes t ) ) )
            : ~ b there F
            ~ x own { ? >= ( us_spec_at ( vec_at [UsLayer] . s layers . x layer ) to ) 0 { = there T } {} }
            ? there { ( vec_push [UsArc] into @ UsArc { 2 stack to choices 0.0 1.0 ( __turn_of s @ UsTurn { to path T } ) } ) } {}
        } {}
    }
}

@ __references inout UsStage s ( Vec UsSite ) own i stack i path i choices i field i rank ( Vec UsArc ) into → v {
    : ( Vec UsNamedBy ) list ( __composed s own field )
    ~ x list {
        : ~ UsRef r . x r
        // (a shift or a stretch that is no number is none)
        ? < ( float_abs . r off ) 1.0e12 {} { = . r off 0.0 }
        ? & < ( float_abs . r scale ) 1.0e12 > ( float_abs . r scale ) 1.0e-12 {} { = . r scale 1.0 }
        : ~ i layer . ( vec_at [UsMember] ( vec_at [( Vec UsMember )] . s stacks stack ) 0 ) layer
        : ~ f ratio 1.0
        ? != . r asset 0 {
            = layer ( us_layer_named s . x layer . r asset )
            ? >= layer 0 { = ratio / ( us_rate s . x layer ) ( us_rate s layer ) } {}
        } {}
        ? >= layer 0 {
            : i to ? != . r path 0 . r path ( us_default_path s layer )
            : i st ? == . r asset 0 stack ( us_stack s layer )
            // (what a stack says is in its own time already, whichever layer says it)
            : b inside == . r asset 0
            ? | == to 0 & == st stack == to path {} {
                ( vec_push [UsArc] into @ UsArc {
                    rank st to choices ? inside . r off + . x off * . x scale . r off ? inside . r scale * * . x scale . r scale ratio
                    ( __turn_of s @ UsTurn { to path == st stack } )
                } )
            }
        } {}
    }
}

@ us_stage_may inout UsStage s i n i width → b { ^ ( us_may . s state n width ) }

// What movements ask for: a budget of their own while they are made, for the file is read
// meanwhile.
@ us_stage_lend UsStage s → Budget { ^ @ Budget { . . . s state ask left F } }

// …`had` was lent, `left` is what came back.
@ us_stage_back inout UsStage s i had Budget room s over → v {
    ? . room over { ( us_fail . s state over ) ^ } {}
    ? ( us_may . s state - had . room left 1 ) {} {}
}

@ us_stage_fail inout UsStage s s why → v { ( us_fail . s state why ) }
