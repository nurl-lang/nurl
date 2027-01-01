// model3d/usd_prim.nu — a composed prim's properties: the strongest opinion on
// each, at a time; and its transform out of its ops.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `deps/vmath/src/vmath.nu`
$ `usd_names.nu`
$ `usd_layer.nu`
$ `usd_value.nu`
$ `usd_stage.nu`
$ `fbx_keys.nu`
$ `fbx_curves.nu`

// A prim on the stage: its index, its path, and the first of its sites that
// counts (what is said beside an instance about what is in it does not).
: UsPrim { i index i path i from }

@ us_prim_at inout UsStage s i path → UsPrim { ^ @ UsPrim { ( us_index s 0 path 0 ) path 0 } }

// bounded: the sites of one prim, which were asked for
@ us_sites UsStage s UsPrim p → ( Vec UsSite ) { ^ ( vec_clone [UsSite] . ( vec_at [UsIndex] . s indexes . p index ) sites ) }

// The prim's type: the strongest that is told.
@ us_type UsStage s UsPrim p → i {
    : UsIndex x ( vec_at [UsIndex] . s indexes . p index )
    : ~ i k . p from
    ~ < k ( vec_len [UsSite] . x sites ) {
        : UsSite a ( vec_at [UsSite] . x sites k )
        : i t . ( vec_at [UsSpec] . ( vec_at [UsLayer] . s layers . a layer ) specs . a spec ) type
        ? != t 0 { ^ t } {}
        = k + k 1
    }
    ^ 0
}

// Is it defined, or only spoken about (-1), or a class (0)?
@ us_defined UsStage s UsPrim p → i {
    : UsIndex x ( vec_at [UsIndex] . s indexes . p index )
    : ~ i k . p from
    ~ < k ( vec_len [UsSite] . x sites ) {
        : UsSite a ( vec_at [UsSite] . x sites k )
        ?? . ( vec_at [UsSpec] . ( vec_at [UsLayer] . s layers . a layer ) specs . a spec ) how {
            UsDef → { ^ 1 }
            // (an instance of a class is defined where it stands)
            UsClass → { ? < k . x own { ^ 0 } {} }
            _ → {}
        }
        = k + k 1
    }
    ^ -1
}

// ── attributes ──

// The strongest opinion: a value, or samples over the stage's time. layer < 0:
// there is none.
: UsAttr { i layer UsSite site i prop UsField value ( Vec f ) t ( Vec UsField ) v }

@ __no_attr → UsAttr {
    ^ @ UsAttr { -1 @ UsSite { 0 0 0.0 1.0 0 } -1 @ UsField { 0 0 0 -1 } ( vec_new [f] ) ( vec_new [UsField] ) }
}

@ us_has UsAttr a → b { ^ >= . a layer 0 }

@ us_attr inout UsStage s UsPrim p i name → UsAttr {
    : ( Vec UsSite ) sites . ( vec_at [UsIndex] . s indexes . p index ) sites
    : ~ i k . p from
    : i n ( vec_len [UsSite] sites )
    ~ < k n {
        : UsSite x ( vec_at [UsSite] sites k )
        : UsLayer l ( vec_at [UsLayer] . s layers . x layer )
        : i prop ( us_prop_of l . x spec name )
        ? >= prop 0 {
            : i fs ( us_prop_field l prop US_TIME_SAMPLES )
            ? >= fs 0 {
                : UsSamples sm ( us_samples ( us_layer_bytes s . x layer ) l ( vec_at [UsField] . l fields fs ) . s state )
                // bounded: the samples were asked for
                : ( Vec f ) t ( vec_with_cap [f] ( vec_len [f] . sm t ) )
                ~ y . sm t { ( vec_push [f] t + . x off * . x scale y ) }
                // bounded: the samples were asked for
                : ( Vec UsField ) v ( vec_clone [UsField] . sm v )
                // (a scale below 0 runs backwards)
                ? < . x scale 0.0 { ( vec_reverse [f] t ) ( vec_reverse [UsField] v ) } {}
                ? > ( vec_len [f] t ) 0 { ^ @ UsAttr { . x layer x prop @ UsField { 0 0 0 -1 } t v } } {}
            } {}
            : i fd ( us_prop_field l prop US_DEFAULT )
            ? >= fd 0 {
                : UsField f0 ( vec_at [UsField] . l fields fd )
                ? ( us_is_block ( us_layer_bytes s . x layer ) l f0 ) { ^ ( __no_attr ) } {}
                ^ @ UsAttr { . x layer x prop f0 ( vec_new [f] ) ( vec_new [UsField] ) }
            } {}
        } {}
        = k + k 1
    }
    ^ ( __no_attr )
}

@ us_animated UsAttr a → b { ^ > ( vec_len [f] . a t ) 1 }

@ us_field_at UsAttr a f t → UsField { ^ ? == 0 ( vec_len [f] . a t ) . a value ( vec_at [UsField] . a v ( keys_find . a t t ) ) }

@ us_nums_of inout UsStage s UsAttr a UsField fd → ( Vec f ) {
    ? < . a layer 0 { ^ ( vec_new [f] ) } {}
    ^ ( us_nums ( us_layer_bytes s . a layer ) ( vec_at [UsLayer] . s layers . a layer ) fd . s state )
}

@ us_quats_of inout UsStage s UsAttr a UsField fd → ( Vec f ) {
    ? < . a layer 0 { ^ ( vec_new [f] ) } {}
    ^ ( us_quats ( us_layer_bytes s . a layer ) ( vec_at [UsLayer] . s layers . a layer ) fd . s state )
}

// Is the attribute of whole numbers or yes and no? Those stay as they are up to
// the next sample.
@ __is_counted UsStage s UsAttr a → b {
    : i type . ( vec_at [UsProp] . ( vec_at [UsLayer] . s layers . a layer ) props . a prop ) type
    : String t ( us_text . s names type )
    ^ | ( string_starts_with t `int` ) | ( string_starts_with t `bool` ) | ( string_starts_with t `uint` ) ( string_starts_with t `uchar` )
}

// Does t lie between two samples?
@ us_between UsAttr a f t → b {
    : i n ( vec_len [f] . a t )
    ? < n 2 { ^ F } {}
    : i k ( keys_find . a t t )
    ^ & < + k 1 n > t ( vec_at [f] . a t k )
}

@ us_ints_at inout UsStage s UsAttr a f t → ( Vec i ) {
    ? < . a layer 0 { ^ ( vec_new [i] ) } {}
    ^ ( us_ints ( us_layer_bytes s . a layer ) ( vec_at [UsLayer] . s layers . a layer ) ( us_field_at a t ) . s state )
}

// The attribute's numbers at t, on a straight line between its samples.
@ us_nums_at inout UsStage s UsAttr a f t → ( Vec f ) { ^ ( __blend s a t F ) }

// …of rotations, on the arc between them.
@ us_quats_at inout UsStage s UsAttr a f t → ( Vec f ) { ^ ( __blend s a t T ) }

@ __one inout UsStage s UsAttr a UsField fd b quats → ( Vec f ) { ^ ? quats ( us_quats_of s a fd ) ( us_nums_of s a fd ) }

@ __blend inout UsStage s UsAttr a f t b quats → ( Vec f ) {
    ? == 0 ( vec_len [f] . a t ) { ^ ( __one s a . a value quats ) } {}
    : i k ( keys_find . a t t )
    : ( Vec f ) p ( __one s a ( vec_at [UsField] . a v k ) quats )
    : f t0 ( vec_at [f] . a t k )
    ? | <= t t0 >= + k 1 ( vec_len [f] . a t ) { ^ p } {}
    : f t1 ( vec_at [f] . a t + k 1 )
    ? | <= t1 t0 ( __is_counted s a ) { ^ p } {}
    : ( Vec f ) q ( __one s a ( vec_at [UsField] . a v + k 1 ) quats )
    : i n ( vec_len [f] p )
    ? != n ( vec_len [f] q ) { ^ p } {}
    : f u / - t t0 - t1 t0
    // bounded: as many as were read just now
    : ( Vec f ) out ( vec_with_cap [f] n )
    ? quats {
        : ~ i j 0
        ~ < + j 3 n {
            : Quat r ( quat_slerp ( _quat_from p j ) ( _quat_from q j ) u )
            ( vec_push [f] out . r x ) ( vec_push [f] out . r y ) ( vec_push [f] out . r z ) ( vec_push [f] out . r w )
            = j + j 4
        }
        ^ out
    } {}
    : ~ i j 0
    ~ < j n { ( vec_push [f] out ( f_lerp ( vec_at [f] p j ) ( vec_at [f] q j ) u ) ) = j + j 1 }
    ^ out
}

// One number of a prim, `or` where there is none.
@ us_number inout UsStage s UsPrim p i name f t f or → f {
    : UsAttr a ( us_attr s p name )
    ? ( us_has a ) {} { ^ or }
    : ( Vec f ) v ( us_nums_at s a t )
    : f x ? > ( vec_len [f] v ) 0 ( vec_at [f] v 0 ) or
    ^ ? == 0.0 * 0.0 x x or
}

@ us_flag inout UsStage s UsPrim p i name b or → b { ^ != 0.0 ( us_number s p name 0.0 ? or 1.0 0.0 ) }

@ us_word_of inout UsStage s UsAttr a f t → i {
    ? < . a layer 0 { ^ 0 } {}
    ^ ( us_word ( us_layer_bytes s . a layer ) ( vec_at [UsLayer] . s layers . a layer ) ( us_field_at a t ) . s names . s state )
}

@ us_token_at inout UsStage s UsPrim p i name f t → i { ^ ( us_word_of s ( us_attr s p name ) t ) }

@ us_words_of inout UsStage s UsAttr a f t → ( Vec i ) {
    ? < . a layer 0 { ^ ( vec_new [i] ) } {}
    ^ ( us_words ( us_layer_bytes s . a layer ) ( vec_at [UsLayer] . s layers . a layer ) ( us_field_at a t ) . s names . s state )
}

// ── what a prim's fields say ──

// The strongest site's field of that name, as a number.
@ us_meta_number inout UsStage s UsPrim p i name f or → f {
    : ( Vec UsSite ) sites . ( vec_at [UsIndex] . s indexes . p index ) sites
    : ~ i k . p from
    ~ < k ( vec_len [UsSite] sites ) {
        : UsSite x ( vec_at [UsSite] sites k )
        : UsLayer l ( vec_at [UsLayer] . s layers . x layer )
        : i f ( us_spec_field l . x spec name )
        ? >= f 0 {
            : ( Vec f ) v ( us_nums ( us_layer_bytes s . x layer ) l ( vec_at [UsField] . l fields f ) . s state )
            ^ ? > ( vec_len [f] v ) 0 ( vec_at [f] v 0 ) or
        } {}
        = k + k 1
    }
    ^ or
}

// A field of the property a value came from, or of a weaker opinion on it.
@ us_prop_word inout UsStage s UsPrim p i prop i name → i {
    : ( Vec UsSite ) sites . ( vec_at [UsIndex] . s indexes . p index ) sites
    : ~ i k . p from
    ~ < k ( vec_len [UsSite] sites ) {
        : UsSite x ( vec_at [UsSite] sites k )
        : UsLayer l ( vec_at [UsLayer] . s layers . x layer )
        : i pr ( us_prop_of l . x spec prop )
        ? >= pr 0 {
            : i f ( us_prop_field l pr name )
            ? >= f 0 { ^ ( us_word ( us_layer_bytes s . x layer ) l ( vec_at [UsField] . l fields f ) . s names . s state ) } {}
        } {}
        = k + k 1
    }
    ^ 0
}

@ us_prop_number inout UsStage s UsPrim p i prop i name f or → f {
    : ( Vec UsSite ) sites . ( vec_at [UsIndex] . s indexes . p index ) sites
    : ~ i k . p from
    ~ < k ( vec_len [UsSite] sites ) {
        : UsSite x ( vec_at [UsSite] sites k )
        : UsLayer l ( vec_at [UsLayer] . s layers . x layer )
        : i pr ( us_prop_of l . x spec prop )
        ? >= pr 0 {
            : i f ( us_prop_field l pr name )
            ? >= f 0 {
                : ( Vec f ) v ( us_nums ( us_layer_bytes s . x layer ) l ( vec_at [UsField] . l fields f ) . s state )
                ? > ( vec_len [f] v ) 0 { ^ ( vec_at [f] v 0 ) } {}
            } {}
        } {}
        = k + k 1
    }
    ^ or
}

// Where a relationship or a connection leads, as paths of the stage.
@ us_targets inout UsStage s UsPrim p i name → ( Vec i ) { ^ ( __leads s p name US_TARGET_PATHS ) }

@ us_connections inout UsStage s UsPrim p i name → ( Vec i ) { ^ ( __leads s p name US_CONNECTION_PATHS ) }

@ __leads inout UsStage s UsPrim p i name i field → ( Vec i ) {
    : ~ ( Vec i ) out ( vec_new [i] )
    : ( Vec UsSite ) sites ( us_sites s p )
    // the sites that say something, down to the first that says all there is
    : ( Vec UsSite ) who ( vec_new [UsSite] )
    : ( Vec ( Vec UsEdit ) ) said ( vec_new [( Vec UsEdit )] )
    : ~ i k . p from
    ~ < k ( vec_len [UsSite] sites ) {
        : UsSite x ( vec_at [UsSite] sites k )
        : UsLayer l ( vec_at [UsLayer] . s layers . x layer )
        : i pr ( us_prop_of l . x spec name )
        ? >= pr 0 {
            : i first . ( vec_at [UsProp] . l props pr ) field
            ? >= ( us_field l first field ) 0 {
                : ( Vec UsEdit ) ed ( us_edits ( us_layer_bytes s . x layer ) l first field . ( vec_at [UsSpec] . l specs . x spec ) path . s names . s state )
                ~ d ed { ? == . d op 0 { = k ( vec_len [UsSite] sites ) } {} }
                ( vec_push [UsSite] who x )
                ( vec_push [( Vec UsEdit )] said ed )
            } {}
        } {}
        = k + k 1
    }
    // from the weakest up
    = k - ( vec_len [UsSite] who ) 1
    ~ >= k 0 {
        : UsSite x ( vec_at [UsSite] who k )
        : ( Vec UsEdit ) ed ( vec_at [( Vec UsEdit )] said k )
        : ~ i step 0
        ~ < step 5 {
            : i op ( us_edit_order step )
            ~ d ed {
                ? == . d op op {
                    // bounded: one list, as the file writes it
                    : ( Vec i ) items ( vec_with_cap [i] ( vec_len [UsRef] . d items ) )
                    ~ r . d items { : i q ( us_stage_path s x . r path ) ? != q 0 { ( vec_push [i] items q ) } {} }
                    ? ( us_stage_may s + ( vec_len [i] out ) ( vec_len [i] items ) 8 ) {} { ^ ( vec_new [i] ) }
                    = out ( __edited out op items )
                } {}
            }
            = step + step 1
        }
        = k - k 1
    }
    ^ out
}

@ __has_i ( Vec i ) v i x → b {
    ~ y v { ? == y x { ^ T } {} }
    ^ F
}

// A list after an edit: what is put into it stands there once, where the edit
// puts it.
@ __edited ( Vec i ) had i op ( Vec i ) items → ( Vec i ) {
    : i n ( vec_len [i] items )
    // bounded: asked for by the caller
    : ( Vec i ) out ( vec_with_cap [i] + n ( vec_len [i] had ) )
    // (a look through a few is quicker than a table of them)
    : b few <= + n ( vec_len [i] had ) 16
    : ( HashMap i i ) in ( map_new [i i] )
    ? few {} { ? == op 1 { ~ x had { ( _us_keep in x 1 ) } } { ~ x items { ( _us_keep in x 1 ) } } }
    ? == op 1 {
        ( vec_extend [i] out had )
        ~ x items { ? ? few ( __has_i out x ) >= ( _us_find in x ) 0 {} { ( vec_push [i] out x ) ? few {} { ( _us_keep in x 1 ) } } }
        ^ out
    } {}
    ? | == op 0 == op 2 { ( __once out items few ) } {}
    ? != op 0 { ~ x had { ? ? few ( __has_i items x ) >= ( _us_find in x ) 0 {} { ( vec_push [i] out x ) } } } {}
    ? == op 3 { ( __once out items few ) } {}
    ^ out
}

@ __once ( Vec i ) into ( Vec i ) items b few → v {
    ? few { ~ x items { ? ( __has_i into x ) {} { ( vec_push [i] into x ) } } ^ } {}
    : ( HashMap i i ) in ( map_new [i i] )
    ~ x items { ? >= ( _us_find in x ) 0 {} { ( _us_keep in x 1 ) ( vec_push [i] into x ) } }
}

// The names of all properties the prim has, once each, that start with `head`.
@ us_props_like UsStage s UsPrim p s head → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : ( Vec UsSite ) sites . ( vec_at [UsIndex] . s indexes . p index ) sites
    : ~ i k . p from
    ~ < k ( vec_len [UsSite] sites ) {
        : UsSite x ( vec_at [UsSite] sites k )
        : UsLayer l ( vec_at [UsLayer] . s layers . x layer )
        : ~ i pr . ( vec_at [UsSpec] . l specs . x spec ) prop
        ~ >= pr 0 {
            : UsProp q ( vec_at [UsProp] . l props pr )
            ? ( string_starts_with ( vec_at [String] . . s names text . q name ) head ) {
                : ~ b there F
                ~ o out { ? == o . q name { = there T } {} }
                ? | there > ( vec_len [i] out ) 1000 {} { ( vec_push [i] out . q name ) }
            } {}
            = pr . q next
        }
        = k + k 1
    }
    ^ out
}

// The type a property is declared with, 0 for none.
@ us_prop_type UsStage s UsPrim p i name → i {
    : ( Vec UsSite ) sites . ( vec_at [UsIndex] . s indexes . p index ) sites
    : ~ i k . p from
    ~ < k ( vec_len [UsSite] sites ) {
        : UsSite x ( vec_at [UsSite] sites k )
        : UsLayer l ( vec_at [UsLayer] . s layers . x layer )
        : i pr ( us_prop_of l . x spec name )
        ? >= pr 0 { : i t . ( vec_at [UsProp] . l props pr ) type ? != t 0 { ^ t } {} } {}
        = k + k 1
    }
    ^ 0
}

// ── the prims below ──

// The names of the prims under p. `seen` is a list as long as there are names,
// to tell in one look whether one was there; `mark` is new for each call.
@ us_kids UsStage s UsPrim p ( Vec i ) seen i mark → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : ( Vec UsSite ) sites . ( vec_at [UsIndex] . s indexes . p index ) sites
    ? < ( vec_len [i] seen ) ( vec_len [String] . . s names text ) { : b _r ( vec_resize_zeroed [i] seen + 1024 * 2 ( vec_len [String] . . s names text ) ) } {}
    : ~ i k . p from
    ~ < k ( vec_len [UsSite] sites ) {
        : UsSite x ( vec_at [UsSite] sites k )
        : UsLayer l ( vec_at [UsLayer] . s layers . x layer )
        : ~ i c . ( vec_at [UsSpec] . l specs . x spec ) kid
        ~ >= c 0 {
            : UsSpec q ( vec_at [UsSpec] . l specs c )
            : b variant ?? . q how { UsVariant → T _ → F }
            : i name ( us_last . s names . q path )
            ? & ! variant != ( vec_at [i] seen name ) mark { ( vec_put [i] seen name mark ) ( vec_push [i] out name ) } {}
            = c . q next
        }
        = k + k 1
    }
    ^ out
}

// The same for a prim with a handful of them, at most a hundred.
@ us_kids_few UsStage s UsPrim p → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : ( Vec UsSite ) sites . ( vec_at [UsIndex] . s indexes . p index ) sites
    ~ x sites {
        : UsLayer l ( vec_at [UsLayer] . s layers . x layer )
        : ~ i c . ( vec_at [UsSpec] . l specs . x spec ) kid
        ~ >= c 0 {
            : UsSpec q ( vec_at [UsSpec] . l specs c )
            : i name ( us_last . s names . q path )
            : ~ b there ?? . q how { UsVariant → T _ → F }
            ~ o out { ? == o name { = there T } {} }
            ? | there > ( vec_len [i] out ) 100 {} { ( vec_push [i] out name ) }
            = c . q next
        }
    }
    ^ out
}

// The prim of that name under p. `apart`: p is an instance (or in one).
@ us_kid inout UsStage s UsPrim p i name b apart → UsPrim {
    : i path ( us_child . s names . p path name )
    : i ix ( us_index s 0 path 0 )
    ^ @ UsPrim { ix path ? apart . ( vec_at [UsIndex] . s indexes ix ) own 0 }
}

// ── transforms ──

// kind: 't' move, 's' scale, 'x' 'y' 'z' a turn about one axis, 'r' about three
// in `order`, 'q' a quaternion, 'm' a matrix; `back`: undone.
: UsOp { i kind i order b back UsAttr a }

: UsXform { ( Vec UsOp ) ops b reset }

@ us_xform inout UsStage s UsPrim p → UsXform {
    : ( Vec UsOp ) ops ( vec_new [UsOp] )
    : ~ b reset F
    : ( Vec i ) order ( us_words_of s ( us_attr s p US_XFORM_OP_ORDER ) 0.0 )
    ~ w order {
        : String t ( us_text . s names w )
        ? ( string_starts_with t `!resetXformStack!` ) { = reset T ( vec_clear [UsOp] ops ) } {
            : b back ( string_starts_with t `!invert!` )
            : String name ? back ( string_substr t 8 - ( string_len t ) 8 ) t
            : UsAttr a ( us_attr s p ( us_name . s names ( string_bytes name ) ) )
            ? & ( us_has a ) ( string_starts_with name `xformOp:` ) {
                : String rest ( string_substr name 8 - ( string_len name ) 8 )
                : ( Vec String ) parts ( string_split rest `:` )
                : String k ( vec_at [String] parts 0 )
                : UsOp none @ UsOp { 0 0 back a }
                : ~ UsOp o none
                ? ( __is k `translate` ) { = . o kind 116 } {}
                ? ( __is k `scale` ) { = . o kind 115 } {}
                ? ( __is k `orient` ) { = . o kind 113 } {}
                ? ( __is k `transform` ) { = . o kind 109 } {}
                ? ( __is k `rotateX` ) { = . o kind 120 } {}
                ? ( __is k `rotateY` ) { = . o kind 121 } {}
                ? ( __is k `rotateZ` ) { = . o kind 122 } {}
                ? ( __is k `rotateXYZ` ) { = . o kind 114 } {}
                ? ( __is k `rotateXZY` ) { = . o kind 114 = . o order 1 } {}
                ? ( __is k `rotateYZX` ) { = . o kind 114 = . o order 2 } {}
                ? ( __is k `rotateYXZ` ) { = . o kind 114 = . o order 3 } {}
                ? ( __is k `rotateZXY` ) { = . o kind 114 = . o order 4 } {}
                ? ( __is k `rotateZYX` ) { = . o kind 114 = . o order 5 } {}
                ? ( __is k `translateX` ) { = . o kind 97 } {}
                ? ( __is k `translateY` ) { = . o kind 98 } {}
                ? ( __is k `translateZ` ) { = . o kind 99 } {}
                ? ( __is k `scaleX` ) { = . o kind 100 } {}
                ? ( __is k `scaleY` ) { = . o kind 101 } {}
                ? ( __is k `scaleZ` ) { = . o kind 102 } {}
                ? & != . o kind 0 < ( vec_len [UsOp] ops ) 1000 { ( vec_push [UsOp] ops o ) } {}
            } {}
        }
    }
    ^ @ UsXform { ops reset }
}

@ __is String a s b → b { ^ != 0 ( nurl_str_eq ( string_data a ) b ) }

@ __n ( Vec f ) v i k f or → f { ^ ?? ( vec_get [f] v k ) { T x → ? == 0.0 * 0.0 x x or F → or } }

@ us_aff_of ( Vec f ) v i at → Aff {
    ? < ( vec_len [f] v ) + at 16 { ^ ( aff_one ) } {}
    ^ @ Aff {
        @ V3 { ( vec_at [f] v at ) ( vec_at [f] v + at 1 ) ( vec_at [f] v + at 2 ) }
        @ V3 { ( vec_at [f] v + at 4 ) ( vec_at [f] v + at 5 ) ( vec_at [f] v + at 6 ) }
        @ V3 { ( vec_at [f] v + at 8 ) ( vec_at [f] v + at 9 ) ( vec_at [f] v + at 10 ) }
        @ V3 { ( vec_at [f] v + at 12 ) ( vec_at [f] v + at 13 ) ( vec_at [f] v + at 14 ) }
    }
}

@ __op_at inout UsStage s UsOp o f t → Aff {
    : ( Vec f ) v ? == . o kind 113 ( us_quats_at s . o a t ) ( us_nums_at s . o a t )
    : f x ( __n v 0 0.0 )
    : V3 zero ( v3_zero )
    : V3 one ( v3_all 1.0 )
    : Aff m ?? . o kind {
        116 → ( aff_move ( v3 x ( __n v 1 0.0 ) ( __n v 2 0.0 ) ) )
        97 → ( aff_move ( v3 x 0.0 0.0 ) )
        98 → ( aff_move ( v3 0.0 x 0.0 ) )
        99 → ( aff_move ( v3 0.0 0.0 x ) )
        115 → ( aff_trs zero ( quat_one ) ( v3 ( __n v 0 1.0 ) ( __n v 1 1.0 ) ( __n v 2 1.0 ) ) )
        100 → ( aff_trs zero ( quat_one ) ( v3 ( __n v 0 1.0 ) 1.0 1.0 ) )
        101 → ( aff_trs zero ( quat_one ) ( v3 1.0 ( __n v 0 1.0 ) 1.0 ) )
        102 → ( aff_trs zero ( quat_one ) ( v3 1.0 1.0 ( __n v 0 1.0 ) ) )
        120 → ( aff_trs zero ( quat_euler ( v3 x 0.0 0.0 ) 0 ) one )
        121 → ( aff_trs zero ( quat_euler ( v3 0.0 x 0.0 ) 0 ) one )
        122 → ( aff_trs zero ( quat_euler ( v3 0.0 0.0 x ) 0 ) one )
        114 → ( aff_trs zero ( quat_euler ( v3 x ( __n v 1 0.0 ) ( __n v 2 0.0 ) ) . o order ) one )
        113 → ( aff_trs zero ( quat_unit @ Quat { x ( __n v 1 0.0 ) ( __n v 2 0.0 ) ( __n v 3 1.0 ) } ) one )
        _ → ( us_aff_of v 0 )
    }
    ^ ? . o back ?? ( aff_inverse m ) { T r → r F → ( aff_one ) } m
}

// The prim's place under its parent at t, in the file's own units.
@ us_place_at inout UsStage s UsXform x f t → Aff {
    : ~ Aff m ( aff_one )
    ~ o . x ops { = m ( aff_mul m ( __op_at s o t ) ) }
    ^ m
}

// The times of all samples of its ops, into `t`.
@ us_xform_times UsXform x ( Vec f ) t → v { ~ o . x ops { ? ( us_animated . o a ) { ( vec_extend [f] t . . o a t ) } {} } }
