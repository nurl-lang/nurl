// model3d/fbx_curves.nu — FBX animation: curves with their tangents, the layers
// they are in, and an object's property at a moment.
//
// Between two keys a curve is a Bézier segment in time and value: its handles
// reach a share (the weight, a third unless told otherwise) of the way to the
// next key, as high as the slope takes them.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/floatbits.nu`
$ `deps/vmath/src/vmath.nu`
$ `fbx_tree.nu`
$ `fbx_objects.nu`
$ `fbx_keys.nu`

: | FbHow { FbHold FbHoldNext FbLine FbBezier }

// What a curve does outside its keys: 'C' stays, 'R' starts over, 'M' goes back
// and forth, 'A' starts over from where it is, 'K' goes on straight.
: FbOut { i how i times }

// Key k has the time t[k] (seconds), the value v[k], and up to the next key the
// way how[k], with the slopes and weights at both ends of that way.
: FbCurveKeys {
    ( Vec f ) t
    ( Vec f ) v
    ( Vec FbHow ) how
    ( Vec f ) s0
    ( Vec f ) w0
    ( Vec f ) s1
    ( Vec f ) w1
    FbOut before
    FbOut after
}

: i FB_CONST 2
: i FB_CUBIC 8
: i FB_TCB 0x200
: i FB_USER 0x400
: i FB_CLAMP 0x1000
: i FB_SAME_PACE 0x2000
: i FB_CLAMP_MORE 0x4000
: i FB_WEIGHT_RIGHT 0x1000000
: i FB_WEIGHT_LEFT 0x2000000

@ __out FbDoc d i rec s name → FbOut {
    : i r ( fb_child d rec name )
    : i t ( fb_child d r `Type` )
    : ( Slice u ) w ( fb_bytes d t 0 )
    ^ @ FbOut { ? > ( slice_len [u] w ) 0 ( slice_byte w 0 ) ( fb_int d t 0 67 ) ( fb_int d ( fb_child d r `Repetition` ) 0 -1 ) }
}

// Ticks a second.
@ fb_ticks FbDoc d → f {
    : i h ( fb_child d 0 `FBXHeaderExtension` )
    : i tc ( fb_child d ( fb_child d h `OtherFlags` ) `TCDefinition` )
    ? & >= tc 0 >= ( fb_int d ( fb_child d h `FBXHeaderVersion` ) 0 0 ) 1004 {
        ? != 127 ( fb_int d tc 0 127 ) { ^ 141120000.0 } {}
    } {}
    ^ 46186158000.0
}

@ fb_curve FbDoc d i rec f ticks inout FbState e → FbCurveKeys {
    : ( Vec i ) kt ( fb_ints d ( fb_child d rec `KeyTime` ) e )
    : ( Vec f ) v ( fb_floats d ( fb_child d rec `KeyValueFloat` ) e )
    : ( Vec i ) flags ( fb_ints d ( fb_child d rec `KeyAttrFlags` ) e )
    : ( Vec i ) data ( fb_float_bits d ( fb_child d rec `KeyAttrDataFloat` ) e )
    : ( Vec i ) refs ( fb_ints d ( fb_child d rec `KeyAttrRefCount` ) e )
    : i m ? < ( vec_len [i] kt ) ( vec_len [f] v ) ( vec_len [i] kt ) ( vec_len [f] v )
    // bounded: as many keys as the arrays that were asked for
    : ( Vec f ) t ( vec_with_cap [f] m )
    // bounded: as many keys
    : ( Vec f ) vals ( vec_with_cap [f] m )
    // bounded: as many keys
    : ( Vec i ) attr ( vec_with_cap [i] m )
    : ~ i at 0
    : ~ i left ? > ( vec_len [i] refs ) 0 ( vec_at [i] refs 0 ) 0
    : ~ i k 0
    ~ < k m {
        ~ & <= left 0 < + at 1 ( vec_len [i] refs ) { = at + at 1 = left ( vec_at [i] refs at ) }
        : f x / # f ( vec_at [i] kt k ) ticks
        // (a key that does not come after the one before it is left out)
        : i have ( vec_len [f] t )
        ? | == have 0 > x ( vec_at [f] t - ? > have 0 have 1 1 ) {
            ( vec_push [f] t x )
            ( vec_push [f] vals ( vec_at [f] v k ) )
            ( vec_push [i] attr at )
        } {}
        = left - left 1
        = k + k 1
    }
    : i n ( vec_len [f] t )
    // bounded: as many keys as the curve has
    : ( Vec FbHow ) how ( vec_with_cap [FbHow] n )
    // bounded: as many keys
    : ( Vec f ) s0 ( vec_with_cap [f] n )
    // bounded: as many keys
    : ( Vec f ) w0 ( vec_with_cap [f] n )
    // bounded: as many keys
    : ( Vec f ) s1 ( vec_zeroed [f] n )
    // bounded: as many keys
    : ( Vec f ) w1 ( vec_zeroed [f] n )
    // `sl`, `wl`: what the key before says about this key's left side
    : ~ f sl 0.0
    : ~ f wl 0.333333
    = k 0
    ~ < k n {
        : i a ( vec_at [i] attr k )
        : i fl ?? ( vec_get [i] flags a ) { T x → x F → FB_CUBIC }
        : f d0 ( __data data a 0 )
        : f d1 ( __data data a 1 )
        : i packed ?? ( vec_get [i] data + * 4 a 2 ) { T x → x F → 0 }
        : ~ f sr d0
        : ~ f wr 0.333333
        : ~ f next_sl d1
        : ~ f next_wl 0.333333
        ? != 0 & fl FB_WEIGHT_RIGHT { = wr * 0.0001 # f & packed 65535 } {}
        ? != 0 & fl FB_WEIGHT_LEFT { = next_wl * 0.0001 # f & >> packed 16 65535 } {}
        : f span ? < + k 1 n - ( vec_at [f] t + k 1 ) ( vec_at [f] t k ) 0.0
        : f rise ? < + k 1 n - ( vec_at [f] vals + k 1 ) ( vec_at [f] vals k ) 0.0
        : f span0 ? > k 0 - ( vec_at [f] t k ) ( vec_at [f] t - k 1 ) 0.0
        : f rise0 ? > k 0 - ( vec_at [f] vals k ) ( vec_at [f] vals - k 1 ) 0.0
        ? != 0 & fl FB_CONST {
            ( vec_push [FbHow] how ? != 0 & fl 0x100 @ FbHow { FbHoldNext } @ FbHow { FbHold } )
            = sr 0.0
            = next_sl 0.0
            = wr 0.333333
            = next_wl 0.333333
        } {
            ? != 0 & fl FB_CUBIC {
                ( vec_push [FbHow] how @ FbHow { FbBezier } )
                : f before ? > span0 0.0 / rise0 span0 0.0
                : f after ? > span 0.0 / rise span 0.0
                ? != 0 & fl FB_TCB {
                    : f c ? & > span0 0.0 > span 0.0 0.5 1.0
                    : f d2 # f ( bits_to_f32 & packed 0xFFFFFFFF )
                    : f p * c * - 1.0 d0 + 1.0 d2
                    : f q * c * - 1.0 d0 - 1.0 d2
                    = sl + * * p - 1.0 d1 before * * q + 1.0 d1 after
                    = sr + * * p + 1.0 d1 before * * q - 1.0 d1 after
                    = next_sl 0.0
                    = next_wl 0.333333
                } {
                    ? != 0 & fl FB_USER {} {
                        ? & > span0 0.0 > span 0.0 {
                            : b even <= ( float_abs + sl sr ) 0.0001
                            : f bias ? even sr - 0.0 sl
                            : f right ( __auto span0 rise0 span rise wl wr sr fl )
                            = sl ? even right ( __auto span0 rise0 span rise wl wr bias fl )
                            = sr right
                        } {
                            : b first == span0 0.0
                            = sl ( __auto_end ? first rise rise0 ? first span span0 ? first sr - 0.0 sl fl )
                            = sr sl
                        }
                    }
                }
            } {
                ( vec_push [FbHow] how @ FbHow { FbLine } )
                = sr ? > span 0.0 / rise span 0.0
                = next_sl sr
                = wr 0.333333
                = next_wl 0.333333
            }
        }
        ? > k 0 { ( vec_put [f] s1 - k 1 sl ) ( vec_put [f] w1 - k 1 wl ) } {}
        ( vec_push [f] s0 sr )
        ( vec_push [f] w0 wr )
        = sl next_sl
        = wl next_wl
        = k + k 1
    }
    ^ @ FbCurveKeys { t vals how s0 w0 s1 w1 ( __out d rec `Pre-Extrapolation` ) ( __out d rec `Post-Extrapolation` ) }
}

@ __data ( Vec i ) data i a i k → f {
    : f x ?? ( vec_get [i] data + * 4 a k ) { T w → # f ( bits_to_f32 & w 0xFFFFFFFF ) F → 0.0 }
    ^ ? == 0.0 * 0.0 x x 0.0
}

// The slope the file leaves to the reader, at a key between two others: the way
// between those two mixed with the ways to each, leaning to one by the bias.
@ __auto f span0 f rise0 f span1 f rise1 f w0 f w1 f bias i fl → f {
    ? & != 0 & fl FB_CLAMP <= ( f_min ( float_abs rise0 ) ( float_abs rise1 ) ) 0.001 { ^ 0.0 } {}
    : ~ f s / + rise0 rise1 + span0 span1
    : f a / rise0 span0
    : f b / rise1 span1
    ? == 0 & fl FB_SAME_PACE {
        : f x / span0 + span0 span1
        = s + * 0.5 s * 0.5 + * a - 1.0 x * b x
        : f lean / ( float_abs bias ) 100.0
        ? > lean 0.0001 {
            : f goal ? > bias 0.0 b a
            : f way - goal s
            = s + * s - 1.0 lean * goal lean
            = s + s ( __lean_more lean ? > ( float_abs way ) 0.00001 way bias )
        } {}
    } {}
    ? != 0 & fl FB_CLAMP_MORE {
        // no higher or lower than the keys beside it
        : f sg ? >= s 0.0 1.0 -1.0
        : f reach0 * w0 span0
        : f reach1 * w1 span1
        : f most0 ? > reach0 0.0 ( f_max 0.0 / * sg rise0 reach0 ) 0.0
        : f most1 ? > reach1 0.0 ( f_max 0.0 / * sg rise1 reach1 ) 0.0
        = s * sg ( f_min * sg s ( f_min most0 most1 ) )
    } {}
    ^ s
}

@ __lean_more f lean f way → f {
    : f x - lean 5.0
    ? > x 0.0 {} { ^ 0.0 }
    ^ * * * x x 40.0 ? > way 0.0 1.0 -1.0
}

// The same at the first and the last key.
@ __auto_end f rise f span f bias i fl → f {
    ? | <= span 0.0 != 0 & fl FB_CLAMP_MORE { ^ 0.0 } {}
    ? & != 0 & fl FB_CLAMP <= ( float_abs rise ) 0.001 { ^ 0.0 } {}
    : f s / rise span
    ? != 0 & fl FB_SAME_PACE { ^ s } {}
    ^ + s ( __lean_more / ( float_abs bias ) 100.0 bias )
}

// Where on the segment the time is x of the way: its handles are at a and b.
// The time only ever grows, so halving finds it where Newton's step would not.
@ __solve f a f b f x → f {
    : f c3 + - * 3.0 a * 3.0 b 1.0
    : f c2 - * 3.0 b * 6.0 a
    : f c1 * 3.0 a
    : ~ f lo 0.0
    : ~ f hi 1.0
    : ~ f u x
    : ~ i k 0
    ~ < k 60 {
        : f y - * + * + * c3 u c2 u c1 u x
        ? < ( float_abs y ) 1.0e-15 { ^ u } {}
        ? > y 0.0 { = hi u } { = lo u }
        : f dy + * + * * 3.0 c3 u * 2.0 c2 u c1
        : f step ? != dy 0.0 - u / y dy -1.0
        : f to ? & > step lo < step hi step * 0.5 + lo hi
        ? == to u { ^ u } {}
        = u to
        = k + k 1
    }
    ^ u
}

@ __inside_keys FbCurveKeys c f t → f {
    : i n ( vec_len [f] . c t )
    : i k ( keys_find . c t t )
    : f t0 ( vec_at [f] . c t k )
    : f v0 ( vec_at [f] . c v k )
    ? | <= t t0 >= + k 1 n { ^ v0 } {}
    : f d - ( vec_at [f] . c t + k 1 ) t0
    : f v1 ( vec_at [f] . c v + k 1 )
    : f x / - t t0 d
    ^ ?? ( vec_at [FbHow] . c how k ) {
        FbHold → v0
        FbHoldNext → v1
        FbLine → ( f_lerp v0 v1 x )
        FbBezier → {
            : f wa ( vec_at [f] . c w0 k )
            : f wb ( vec_at [f] . c w1 k )
            : f u ( __solve wa - 1.0 wb x )
            : f q - 1.0 u
            : f h0 + v0 * * wa d ( vec_at [f] . c s0 k )
            : f h1 - v1 * * wb d ( vec_at [f] . c s1 k )
            + + * * * q q q v0 * * 3.0 * q u + * q h0 * u h1 * * * u u u v1
        }
    }
}

@ fb_curve_at FbCurveKeys c f t f or → f {
    : i n ( vec_len [f] . c t )
    ? == n 0 { ^ or } {}
    : f first ( vec_at [f] . c t 0 )
    : f last ( vec_at [f] . c t - n 1 )
    ? & >= t first <= t last { ^ ( __inside_keys c t ) } {}
    : b pre < t first
    : FbOut o ? pre . c before . c after
    : f edge ( vec_at [f] . c v ? pre 0 - n 1 )
    : f d - last first
    ? | == . o how 67 | == . o times 0 <= d 0.0 { ^ edge } {}
    ? == . o how 75 { ^ + edge * - t ? pre first last ? pre ( vec_at [f] . c s0 0 ) ( vec_at [f] . c s1 - ? > n 1 n 2 2 ) } {}
    : f away ? pre - first t - t last
    : ~ f rounds ( float_floor / away d )
    : ~ f part - away * rounds d
    ? & > . o times 0 >= rounds # f . o times { = rounds # f - . o times 1 = part d } {}
    ? & == . o how 77 == 0.0 - rounds * 2.0 ( float_floor * 0.5 rounds ) { = part - d part } {}
    : f v ( __inside_keys c + first ? pre - d part part )
    ? == . o how 65 { ^ + v * + rounds 1.0 * ? pre -1.0 1.0 - ( vec_at [f] . c v - n 1 ) ( vec_at [f] . c v 0 ) } {}
    ^ v
}

// ── properties over time ──

// Three curves (or one) on one property, in one layer; a curve that is not
// there is a number.
: FbTrack { i layer i curve_x i curve_y i curve_z V3 or }

: FbLayers { ( Vec f ) weight ( Vec i ) weight_curve ( Vec i ) mode ( Vec b ) turn_by_channel ( Vec b ) scale_by_sum }

// One animation stack, its curves read, and which tracks each property has:
// the key is the object's number times 4096 and the property's.
: FbTake {
    String name
    f start
    f end
    FbLayers layers
    ( Vec FbCurveKeys ) curves
    ( Vec FbTrack ) tracks
    ( HashMap i i ) first  // the first track of a property
    ( Vec i ) next  // the next track of the same property
}

: i FB_MOVE 0
: i FB_TURN 1
: i FB_SIZE 2
: i FB_PERCENT 3
: i FB_SHAPES 4  // how much of a Geometry's own shape 0, 1, … (7.1 files)
: i FB_SHAPES_MOST 4000

// The number of a Geometry's own shape of that name, -1 for none.
@ __shape_number FbFile w i object ( Slice u ) name → i {
    : ~ i r ( fb_named . w d ( fb_first . w d . ( fb_obj w object ) rec ) `Shape` )
    : ~ i k 0
    ~ & >= r 0 < k FB_SHAPES_MOST {
        ? ( slice_bytes_eq ( fb_bytes . w d r 0 ) name ) { ^ k } {}
        = r ( fb_named . w d ( fb_next . w d r ) `Shape` )
        = k + k 1
    }
    ^ -1
}

@ __prop_number ( Slice u ) name → i {
    ? ( slice_bytes_eq name ( slice_of_str `Lcl Translation` ) ) { ^ FB_MOVE } {}
    ? ( slice_bytes_eq name ( slice_of_str `Lcl Rotation` ) ) { ^ FB_TURN } {}
    ? ( slice_bytes_eq name ( slice_of_str `Lcl Scaling` ) ) { ^ FB_SIZE } {}
    ? ( slice_bytes_eq name ( slice_of_str `DeformPercent` ) ) { ^ FB_PERCENT } {}
    ^ -1
}

@ __curve_into FbFile w i node s channel ( Vec FbCurveKeys ) curves f ticks inout FbState e → i {
    : i n ( fb_ins w node )
    : ~ i k 0
    ~ < k n {
        : FbConn c ( fb_in w node k )
        ? & ( fb_is_kind w . c src @ FbKind { FbCurve } ) ( slice_bytes_eq ( fb_conn_prop w c ) ( slice_of_str channel ) ) {
            ( vec_push [FbCurveKeys] curves ( fb_curve . w d . ( fb_obj w . c src ) rec ticks e ) )
            ^ - ( vec_len [FbCurveKeys] curves ) 1
        } {}
        = k + k 1
    }
    ^ -1
}

// The layers that count: those that are soloed where any is, and none that is
// muted.
@ __heard FbFile w ( Vec i ) layers → ( Vec i ) {
    : ~ b solo F
    ~ l layers { ? != 0 ( fb_i w ( fb_obj w l ) `Solo` 0 ) { = solo T } {} }
    // bounded: the layers of one take: connections of the file
    : ( Vec i ) out ( vec_with_cap [i] ( vec_len [i] layers ) )
    ~ l layers {
        : FbObj o ( fb_obj w l )
        ? & | ! solo != 0 ( fb_i w o `Solo` 0 ) == 0 ( fb_i w o `Mute` 0 ) { ( vec_push [i] out l ) } {}
    }
    ^ out
}

@ fb_take FbFile w i stack f ticks inout FbState e → FbTake {
    : FbObj so ( fb_obj w stack )
    : ( Vec FbCurveKeys ) curves ( vec_new [FbCurveKeys] )
    : ( Vec FbTrack ) tracks ( vec_new [FbTrack] )
    : ( Vec i ) next ( vec_new [i] )
    : ~ ( HashMap i i ) first ( map_new [i i] )
    // of each first track the last one of its property
    : ( Vec i ) tail ( vec_new [i] )
    : FbLayers ly @ FbLayers { ( vec_new [f] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_new [b] ) ( vec_new [b] ) }
    : ( Vec i ) layers ( __heard w ( fb_all_in w stack @ FbKind { FbLayer } ) )
    : ~ i l 0
    ~ < l ( vec_len [i] layers ) {
        : i lo ( vec_at [i] layers l )
        : FbObj o ( fb_obj w lo )
        ( vec_push [f] . ly weight / ( fb_f w o `Weight` 100.0 ) 100.0 )
        ( vec_push [i] . ly mode ( fb_i w o `BlendMode` 0 ) )
        ( vec_push [b] . ly turn_by_channel != 0 ( fb_i w o `RotationAccumulationMode` 0 ) )
        ( vec_push [b] . ly scale_by_sum != 0 ( fb_i w o `ScaleAccumulationMode` 0 ) )
        : ~ i weight_curve -1
        : i n ( fb_ins w lo )
        : ~ i k 0
        ~ < k n {
            : FbConn c ( fb_in w lo k )
            ? ( fb_is_kind w . c src @ FbKind { FbCurveNode } ) {
                : i cn . c src
                ? ( slice_bytes_eq ( fb_conn_prop w c ) ( slice_of_str `Weight` ) ) {
                    = weight_curve ( __curve_into w cn `d|Weight` curves ticks e )
                } {}
                : i outs ( fb_outs w cn )
                : ~ i j 0
                ~ & < j outs ( fb_link e ) {
                    : FbConn to ( fb_out w cn j )
                    : ( Slice u ) pname ( fb_conn_prop w to )
                    : ~ i pn ? < . to prop 0 -1 ( __prop_number pname )
                    ? & & < pn 0 >= . to prop 0 ( fb_is_kind w . to dst @ FbKind { FbGeometry } ) {
                        : i sn ( __shape_number w . to dst pname )
                        ? >= sn 0 { = pn + FB_SHAPES sn } {}
                    } {}
                    ? >= pn 0 {
                        : FbObj co ( fb_obj w cn )
                        : b one >= pn FB_PERCENT
                        : ~ String ch ( string_from `d|` )
                        ? one { ( string_push_window ch pname 0 ( slice_len [u] pname ) ) } { ( string_push_str ch `X` ) }
                        : f dx ( fb_f w co ( string_data ch ) 0.0 )
                        : i cx ( __curve_into w cn ( string_data ch ) curves ticks e )
                        : i cy ? one -1 ( __curve_into w cn `d|Y` curves ticks e )
                        : i cz ? one -1 ( __curve_into w cn `d|Z` curves ticks e )
                        : i at ( vec_len [FbTrack] tracks )
                        ( vec_push [FbTrack] tracks @ FbTrack { l cx cy cz @ V3 { dx ( fb_f w co `d|Y` 0.0 ) ( fb_f w co `d|Z` 0.0 ) } } )
                        ( vec_push [i] next -1 )
                        ( vec_push [i] tail at )
                        : i key + * 4096 . to dst pn
                        : i head ( _fb_get first key )
                        ? < head 0 { ( _fb_put first key at ) } {
                            // (one track of a property in a layer; the layers come in
                            // order, so that one of this layer is the last)
                            : i was ( vec_at [i] tail head )
                            ? == . ( vec_at [FbTrack] tracks was ) layer l {} { ( vec_put [i] next was at ) ( vec_put [i] tail head at ) }
                        }
                    } {}
                    = j + j 1
                }
            } {}
            = k + k 1
        }
        ( vec_push [i] . ly weight_curve weight_curve )
        = l + l 1
    }
    : ~ f lo 1.0e300
    : ~ f hi -1.0e300
    ~ c curves {
        : i n ( vec_len [f] . c t )
        ? > n 0 { = lo ( f_min lo ( vec_at [f] . c t 0 ) ) = hi ( f_max hi ( vec_at [f] . c t - n 1 ) ) } {}
    }
    : f a / # f ( fb_i w so `LocalStart` 0 ) ticks
    : f z / # f ( fb_i w so `LocalStop` 0 ) ticks
    ? > z a { = lo a = hi z } { ? > lo hi { = lo 0.0 = hi 0.0 } {} }
    ^ @ FbTake { ( fb_name w stack ) lo hi ly curves tracks first next }
}

@ fb_track_of FbTake a i object i prop → i { ^ ( _fb_get . a first + * 4096 object prop ) }

// Does something say where the property is during the take, a curve or a number?
@ fb_is_told FbTake a i object i prop → b { ^ >= ( fb_track_of a object prop ) 0 }

// The times of every key a property has, within the take, into `t`.
@ fb_times_of FbTake a i object i prop inout Budget room ( Vec f ) t → v {
    : ~ i k ( fb_track_of a object prop )
    ~ >= k 0 {
        : FbTrack r ( vec_at [FbTrack] . a tracks k )
        ( __times_in a . r curve_x room t )
        ( __times_in a . r curve_y room t )
        ( __times_in a . r curve_z room t )
        ( __times_in a ( vec_at [i] . . a layers weight_curve . r layer ) room t )
        = k ( vec_at [i] . a next k )
    }
}

// Does a curve start over beyond its keys? (One that stays or goes straight on
// needs no keys there.)
@ __repeats FbOut o → b { ^ & != . o how 67 != . o how 75 }

@ __times_in FbTake a i curve inout Budget room ( Vec f ) t → v {
    ? < curve 0 { ^ } {}
    : FbCurveKeys c ( vec_at [FbCurveKeys] . a curves curve )
    : i n ( vec_len [f] . c t )
    ? ( key_may room n ) {} { ^ }
    : ~ i k 0
    ~ < k n {
        : f x ( vec_at [f] . c t k )
        ? & >= x . a start <= x . a end {
            ( vec_push [f] t x )
            // (a value that jumps at a key stays until just before it)
            : i way # i ( vec_at [FbHow] . c how ? > k 0 - k 1 0 )
            ? & > k 0 == way 0 { ( vec_push [f] t ( f_max . a start - x 2.0e-6 ) ) } {}
            ? & < + k 1 n == # i ( vec_at [FbHow] . c how k ) 1 { ( vec_push [f] t ( f_min . a end + x 2.0e-6 ) ) } {}
        } {}
        = k + k 1
    }
    // (beyond the last key what repeats has keys of its own)
    ? & > n 1 | ( __repeats . c after ) ( __repeats . c before ) {
        : f t0 ( vec_at [f] . c t 0 )
        : f d - ( vec_at [f] . c t - n 1 ) t0
        : ~ f shift * d ( float_floor / - . a start t0 d )
        // (each round is paid for, so a short one in a long take ends too)
        ~ & < + t0 shift . a end ( key_may room * 2 n ) {
            ? != shift 0.0 {
                : ~ i j 0
                ~ < j n {
                    : f o - ( vec_at [f] . c t j ) t0
                    : f x + + t0 shift o
                    : f y + + t0 shift - d o
                    ? & >= x . a start <= x . a end { ( vec_push [f] t x ) } {}
                    ? & >= y . a start <= y . a end { ( vec_push [f] t y ) } {}
                    = j + j 1
                }
            } {}
            = shift + shift d
        }
    } {}
}

@ __track_at FbTake a FbTrack r f t → V3 {
    ^ @ V3 { ( __value a . r curve_x t . . r or x ) ( __value a . r curve_y t . . r or y ) ( __value a . r curve_z t . . r or z ) }
}

@ __value FbTake a i curve f t f or → f { ^ ? < curve 0 or ( fb_curve_at ( vec_at [FbCurveKeys] . a curves curve ) t or ) }

@ __weight FbTake a i layer f t → f {
    : i c ( vec_at [i] . . a layers weight_curve layer )
    : f w ? < c 0 ( vec_at [f] . . a layers weight layer ) / ( __value a c t 100.0 ) 100.0
    ^ ( f_clamp w 0.0 1.0 )
}

// A scale's share of w (0 … 1); a mirroring one mirrors as soon as it counts.
@ __power f x f w → f {
    ? <= w 0.0 { ^ 1.0 } {}
    ? >= w 1.0 { ^ x } {}
    ^ ? == x 0.0 0.0 ? < x 0.0 - 0.0 ( float_pow - 0.0 x w ) ( float_pow x w )
}

// A property (not a rotation) at a moment.
@ fb_value_at FbTake a i object i prop f t V3 or → V3 {
    : ~ V3 v or
    : ~ i k ( fb_track_of a object prop )
    ~ >= k 0 {
        : FbTrack r ( vec_at [FbTrack] . a tracks k )
        : V3 x ( __track_at a r t )
        : i mode ( vec_at [i] . . a layers mode . r layer )
        ? | == . r layer 0 == mode 1 { = v x } {
            : f w ( __weight a . r layer t )
            : f keep ? == mode 0 1.0 - 1.0 w
            ? & == prop FB_SIZE ! ( vec_at [b] . . a layers scale_by_sum . r layer ) {
                ? == mode 0 { = v ( v3_mul v @ V3 { ( __power . x x w ) ( __power . x y w ) ( __power . x z w ) } ) } {
                    = v @ V3 {
                        * ( __power . v x keep ) ( __power . x x w )
                        * ( __power . v y keep ) ( __power . x y w )
                        * ( __power . v z keep ) ( __power . x z w )
                    }
                }
            } { = v ( v3_mad ( v3_scale v keep ) x w ) }
        }
        = k ( vec_at [i] . a next k )
    }
    ^ v
}

// A rotation at a moment.
@ fb_turn_at FbTake a i object f t V3 or i order → Quat {
    : ~ V3 v or
    : ~ Quat q ( quat_one )
    : ~ b made F
    : ~ i k ( fb_track_of a object FB_TURN )
    ~ >= k 0 {
        : FbTrack r ( vec_at [FbTrack] . a tracks k )
        : V3 x ( __track_at a r t )
        : i mode ( vec_at [i] . . a layers mode . r layer )
        ? | == . r layer 0 == mode 1 { = v x = made F } {
            : f w ( __weight a . r layer t )
            ? ( vec_at [b] . . a layers turn_by_channel . r layer ) {
                // (angles are added to angles, whatever the layers below did)
                ? made { = v ( quat_degrees q order ) = made F } {}
                = v ( v3_mad ( v3_scale v ? == mode 0 1.0 - 1.0 w ) x w )
            } {
                ? made {} { = q ( quat_euler v order ) = made T }
                : Quat p ( quat_euler x order )
                = q ? == mode 0 ( quat_mul q ( quat_slerp ( quat_one ) p w ) ) ( quat_slerp q p w )
            }
        }
        = k ( vec_at [i] . a next k )
    }
    ^ ? made q ( quat_euler v order )
}

// The angles that quat_euler makes q of. (Where the second turns the first axis
// onto the third, the third is 0.)
@ quat_degrees Quat q i order → V3 {
    // which axis is first, second and third, and do they go round as x y z do?
    : i a ?? order { 2 → 1 3 → 1 4 → 2 5 → 2 _ → 0 }
    : i b0 ?? order { 1 → 2 2 → 2 3 → 0 4 → 0 _ → 1 }
    : i c - - 3 a b0
    : f s0 ? == b0 % + a 1 3 1.0 -1.0
    : V3 va ( quat_rotate q ( __axis a ) )
    : V3 vb ( quat_rotate q ( __axis b0 ) )
    : V3 vc ( quat_rotate q ( __axis c ) )
    : f up - 0.0 * s0 ( __along va c )
    : f flat ( float_sqrt + * ( __along va a ) ( __along va a ) * ( __along va b0 ) ( __along va b0 ) )
    : b free > flat 1.0e-7
    : f h 57.29577951308232
    : f ta * h ? free ( float_atan2 * s0 ( __along vb c ) ( __along vc c ) ) ( float_atan2 - 0.0 * s0 ( __along vc b0 ) ( __along vb b0 ) )
    : f tb * h ( float_atan2 up flat )
    : f tc ? free * h ( float_atan2 * s0 ( __along va b0 ) ( __along va a ) ) 0.0
    ^ @ V3 { ? == a 0 ta ? == b0 0 tb tc ? == a 1 ta ? == b0 1 tb tc ? == a 2 ta ? == b0 2 tb tc }
}

@ __axis i k → V3 { ^ @ V3 { ? == k 0 1.0 0.0 ? == k 1 1.0 0.0 ? == k 2 1.0 0.0 } }

@ __along V3 v i k → f { ^ ? == k 0 . v x ? == k 1 . v y . v z }

// Degrees about the axes, one after the other: order 0 is x, then y, then z;
// 1 xzy, 2 yzx, 3 yxz, 4 zxy, 5 zyx.
@ quat_euler V3 deg i order → Quat {
    : f h 0.008726646259971648
    : Quat x @ Quat { ( float_sin * h . deg x ) 0.0 0.0 ( float_cos * h . deg x ) }
    : Quat y @ Quat { 0.0 ( float_sin * h . deg y ) 0.0 ( float_cos * h . deg y ) }
    : Quat z @ Quat { 0.0 0.0 ( float_sin * h . deg z ) ( float_cos * h . deg z ) }
    ^ ?? order {
        1 → ( quat_mul y ( quat_mul z x ) )
        2 → ( quat_mul x ( quat_mul z y ) )
        3 → ( quat_mul z ( quat_mul x y ) )
        4 → ( quat_mul y ( quat_mul x z ) )
        5 → ( quat_mul x ( quat_mul y z ) )
        _ → ( quat_mul z ( quat_mul y x ) )
    }
}
