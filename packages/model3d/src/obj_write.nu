// model3d/obj_write.nu — a scene as Wavefront OBJ.
//
//   ( obj_write scene name ) → ! ModelFiles String
//
// `name`.mtl and the pictures it names, in the folder `name`_textures, are the
// files beside. Every node that
// shows a mesh is an object, in the world's place and bent as the scene stands;
// a point cloud is points. A number is written so that it reads back as the same
// 32-bit float. The format has no tree, no cameras and lights, no animation.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/dict.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/image/src/image.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `files.nu`
$ `flat.nu`
$ `pics.nu`
$ `textscan.nu`

// `name` on one line, and unlike every one before.
@ _own_name inout ( Dict i ) taken s name s or → String {
    : ( Slice u ) b ( slice_of_str name )
    : ~ String o ( string_new )
    : ~ i k 0
    ~ < k ( slice_len [u] b ) { : i c ( slice_byte b k ) ( string_push_char o ? < c 32 32 c ) = k + k 1 }
    = o ( string_trim o )
    ? == 0 ( string_len o ) { ( string_push_str o or ) } {}
    ? ( dict_has [i] taken ( string_data o ) ) {} { : b _s ( dict_set [i] taken ( string_data o ) 1 ) ^ o }
    : ~ i n + 1 ?? ( dict_get [i] taken ( string_data o ) ) { T v → v F → 1 }
    ~ T {
        : ~ String t ( string_clone o )
        ( string_push_char t 95 ) ( string_push_int t n )
        ? ( dict_has [i] taken ( string_data t ) ) { = n + n 1 } {
            : b _a ( dict_set [i] taken ( string_data o ) n )
            : b _b ( dict_set [i] taken ( string_data t ) 1 )
            ^ t
        }
    }
    ^ o
}

@ __num String o f x → v { ( string_push_char o 32 ) ? == 0.0 * 0.0 x { ( string_push_float o x ) } { ( string_push_char o 48 ) } }

@ __f String o s key f x → v { ( string_push_str o key ) ( __num o x ) ( string_push_char o 10 ) }

@ __v3 String o s key V3 x → v { ( string_push_str o key ) ( __num o . x x ) ( __num o . x y ) ( __num o . x z ) ( string_push_char o 10 ) }

// A texture as a file beside, one channel of it alone where `channel` is not
// -1; its name in the folder `model`. (Small letters: some systems take a name
// for the same in either. A number gets a letter, for a USD text of that name
// calls its pictures so.)
@ __picture Scene sc s model i tex i channel s suffix inout ( Dict i ) taken ( Vec SideFile ) beside → String {
    : Texture t ( vec_at [Texture] . sc textures tex )
    : String stem ( string_to_lower ( _own_stem . t name ) )
    : ~ String base ( string_from ? ( _tx_digit ( string_get stem 0 ) ) `t` `` )
    ( string_append base stem )
    ( string_push_str base suffix )
    : ~ String key ( string_from `=` )
    ( string_push_int key tex ) ( string_push_char key 32 ) ( string_push_int key channel )
    ?? ( dict_get [i] taken ( string_data key ) ) { T at → { ^ ( string_clone . ( vec_at [SideFile] beside at ) name ) } F → {} }
    : ~ String name ( string_from model )
    ( string_append name ( _own_name taken ( string_data base ) `picture` ) )
    ( string_push_str name `.png` )
    ? < channel 0 { ( vec_push [SideFile] beside @ SideFile { ( string_clone name ) ( png_encode . t img ) } ) } {
        : i n * . . t img width . . t img height
        : i ch . . t img channels
        : Image one ( image_new . . t img width . . t img height 1 )
        : ( Slice u ) o ( slice_from_vec [u] . one data )
        : ( Slice u ) d ( slice_from_vec [u] . . t img data )
        : ~ i k 0
        ~ < k n { ( slice_put [u] o k # u ( slice_byte d + * k ch ? < channel ch channel 0 ) ) = k + k 1 }
        ( vec_push [SideFile] beside @ SideFile { ( string_clone name ) ( png_encode one ) } )
    }
    : b _s ( dict_set [i] taken ( string_data key ) - ( vec_len [SideFile] beside ) 1 )
    ^ name
}

// A texture's name as that of a file: no folders, no extension, no blanks.
@ _own_stem String name → String {
    : ~ String o ( string_new )
    : i n ( string_len name )
    : ~ i from 0
    : ~ i to n
    : ~ i k 0
    ~ < k n {
        : i c ( string_get name k )
        ? | == c 47 == c 92 { = from + k 1 = to n } {}
        ? & == c 46 > k from { = to k } {}
        = k + k 1
    }
    = k from
    ~ < k to {
        : i c ( string_get name k )
        : i l | c 32
        ( string_push_char o ? | | & >= l 97 <= l 122 & >= c 48 <= c 57 | == c 45 >= c 128 c 95 )
        = k + k 1
    }
    ? == 0 ( string_len o ) { ( string_push_str o `picture` ) } {}
    ^ o
}

@ __is_clamp Wrap x → b { ^ ?? x { Clamp → T _ → F } }

@ __map_line String o s key Scene sc s model TexRef r f strength i channel s suffix inout ( Dict i ) taken ( Vec SideFile ) beside → v {
    ?? ( vec_get [Texture] . sc textures . r tex ) {
        T t → {
            ? == 0 . . t img width { ^ } {}
            ( string_push_str o key )
            ? != strength 1.0 { ( string_push_str o ` -bm` ) ( __num o strength ) } {}
            ? & == . r su 1.0 == . r sv 1.0 {} { ( string_push_str o ` -s` ) ( __num o . r su ) ( __num o . r sv ) ( string_push_str o ` 1` ) }
            : f ov - - 1.0 . r sv . r ov
            ? & == . r ou 0.0 == ov 0.0 {} { ( string_push_str o ` -o` ) ( __num o . r ou ) ( __num o ov ) ( string_push_str o ` 0` ) }
            ? & ( __is_clamp . t wrap_u ) ( __is_clamp . t wrap_v ) { ( string_push_str o ` -clamp on` ) } {}
            ( string_push_char o 32 )
            ( string_append o ( __picture sc model . r tex channel suffix taken beside ) )
            ( string_push_char o 10 )
        }
        F → {}
    }
}

@ __material_text Scene sc s model Material m String name inout ( Dict i ) taken ( Vec SideFile ) beside String o → v {
    ( string_push_str o `newmtl ` ) ( string_append o name ) ( string_push_char o 10 )
    ( __v3 o `Kd` . m base )
    : f sp * 0.5 . m spec
    ( __v3 o `Ks` ( v3_scale . m spec_tint sp ) )
    : f r2 ( f_max 1.0e-4 * . m rough . m rough )
    ( __f o `Ns` ( f_max 0.0 - / 2.0 r2 2.0 ) )
    ( __f o `Ni` . m ior )
    ( __f o `d` . m alpha )
    ( string_push_str o ? > . m transmit 0.0 `illum 7\n` `illum 2\n` )
    ( __f o `Pr` . m rough )
    ( __f o `Pm` . m metallic )
    ? > . m coat 0.0 { ( __f o `Pc` . m coat ) ( __f o `Pcr` . m coat_rough ) } {}
    ? > ( v3_len . m sheen ) 0.0 { ( __v3 o `Ps` . m sheen ) } {}
    ? != . m aniso 0.0 { ( __f o `aniso` . m aniso ) } {}
    ? | > ( v3_len . m emit ) 0.0 >= . . m emit_tex tex 0 { ( __v3 o `Ke` . m emit ) } {}
    ( __map_line o `map_Kd` sc model . m base_tex 1.0 -1 `` taken beside )
    ( __map_line o `map_Pr` sc model . m mr_tex 1.0 1 `_rough` taken beside )
    ( __map_line o `map_Pm` sc model . m mr_tex 1.0 2 `_metal` taken beside )
    ( __map_line o `norm` sc model . m nrm_tex . m nrm_scale -1 `` taken beside )
    ( __map_line o `map_Ke` sc model . m emit_tex 1.0 -1 `` taken beside )
    : b sheer ?? . m mode { Opaque → F _ → T }
    ? & sheer >= . . m base_tex tex 0 {
        : i cover ?? ( vec_get [Texture] . sc textures . . m base_tex tex ) { T t → ( _pic_cover . t img ) F → -1 }
        ? >= cover 0 { ( __map_line o `map_d` sc model . m base_tex 1.0 cover `_alpha` taken beside ) } {}
    } {}
    ( string_push_char o 10 )
}

// The material of what follows, or that it has none.
@ __use String o ( Vec String ) mats i material → v {
    ( string_push_str o `usemtl` )
    ? >= material 0 { ( string_push_char o 32 ) ( string_append o ( vec_at [String] mats material ) ) } {}
    ( string_push_char o 10 )
}

// 1 - x, as the fewest digits from which 1 - … gives x again.
@ __flipped String o f32 x TxTens t → v {
    : f y - 1.0 # f x
    : f a ( float_abs y )
    ? < a 100.0 {
        : ~ i places 5
        ~ <= places 9 {
            : f ten ( vec_at [f] . t real places )
            : f m / ( float_round * y ten ) ten
            ? == # f # f32 - 1.0 m # f x { ( string_push_float o m ) ^ } {}
            = places + places 1
        }
    } {}
    ( string_push_float o y )
}

@ obj_write Scene sc s name → !ModelFiles String {
    : String wrong ( scene_problem sc )
    ? > ( string_len wrong ) 0 { ^ @ !ModelFiles String { F ( model_error `OBJ` ( string_data wrong ) ) } } {}
    ? ( _is_wild sc ) { ^ @ !ModelFiles String { F ( model_error `OBJ` `a vertex that is not finite` ) } } {}
    : TxTens t ( _tx_tens )
    : ~ String folder ( string_from name )
    ( string_push_str folder `_textures/` )
    : ~ ( Vec SideFile ) beside ( vec_new [SideFile] )
    : ~ ( Dict i ) files ( dict_new [i] )
    : ~ ( Dict i ) taken ( dict_new [i] )
    : ~ ( Vec String ) mats ( vec_new [String] )
    : ~ String o ( string_from `# NURL model3d\n` )
    ? > ( vec_len [Material] . sc materials ) 0 {
        : ~ String lib ( string_from `# NURL model3d\n\n` )
        ~ m . sc materials {
            : String own ( _own_name taken ( string_data . m name ) `material` )
            ( __material_text sc ( string_data folder ) m own files beside lib )
            ( vec_push [String] mats own )
        }
        : ~ String file ( string_from name )
        ( string_push_str file `.mtl` )
        ( string_push_str o `mtllib ` ) ( string_append o file ) ( string_push_char o 10 )
        ( vec_push [SideFile] beside @ SideFile { file ( slice_to_vec [u] ( string_bytes lib ) ) } )
    } {}
    : Pose pose ( pose_at sc -1 0.0 )
    : ~ ( Dict i ) objects ( dict_new [i] )
    : ~ i v0 1
    : ~ i t0 1
    : ~ i n0 1
    : ~ i node -2
    : ~ i mesh -1
    : ( Vec FlatPart ) all ( _flat_parts sc pose )
    ~ f all {
        : Part p ( _flat_part sc pose f )
        : i n ( part_vertices p )
        // the parts of one node are one object
        ? | | != . f node node == . f part 0 != . f mesh mesh {
            ( string_push_str o `o ` ) ( string_append o ( _own_name objects ( string_data ( _flat_name sc f ) ) `object` ) ) ( string_push_char o 10 )
            = node . f node
            = mesh . f mesh
        } {}
        : ( Slice f32 ) pos ( slice_from_vec [f32] . p pos )
        : ( Slice f32 ) col ( slice_from_vec [f32] . p col )
        : b coloured > ( slice_len [f32] col ) 0
        : ~ i k 0
        ~ < k n {
            ( string_push_char o 118 )
            : ~ i c 0
            ~ < c 3 { ( string_push_char o 32 ) ( _tx_push_f32 o ( slice_at [f32] pos + * 3 k c ) t ) = c + c 1 }
            ? coloured { = c 0 ~ < c 3 { ( string_push_char o 32 ) ( _tx_push_f32 o # f32 ( linear_to_srgb # f ( slice_at [f32] col + * 4 k c ) ) t ) = c + c 1 } } {}
            ( string_push_char o 10 )
            = k + k 1
        }
        ? == ( vec_len [u32] . p idx ) 0 {
            ( __use o mats . p material )
            = k 0
            ~ < k n { ( string_push_str o `p ` ) ( string_push_int o + v0 k ) ( string_push_char o 10 ) = k + k 1 }
        } {
            : b uv > ( vec_len [f32] . p uv ) 0
            : b nrm > ( vec_len [f32] . p nrm ) 0
            ? uv {
                = k 0
                ~ < k n {
                    ( string_push_str o `vt ` ) ( _tx_push_f32 o ( vec_at [f32] . p uv * 2 k ) t ) ( string_push_char o 32 )
                    ( __flipped o ( vec_at [f32] . p uv + * 2 k 1 ) t ) ( string_push_char o 10 )
                    = k + k 1
                }
            } {}
            ? nrm {
                = k 0
                ~ < k n {
                    ( string_push_str o `vn` )
                    : ~ i c 0
                    ~ < c 3 { ( string_push_char o 32 ) ( _tx_push_f32 o ( vec_at [f32] . p nrm + * 3 k c ) t ) = c + c 1 }
                    ( string_push_char o 10 )
                    = k + k 1
                }
            } {}
            ( __use o mats . p material )
            = k 0
            ~ < k ( part_triangles p ) {
                ( string_push_char o 102 )
                : ~ i c 0
                ~ < c 3 {
                    : i v # i ( vec_at [u32] . p idx + * 3 k c )
                    ( string_push_char o 32 ) ( string_push_int o + v0 v )
                    ? | uv nrm { ( string_push_char o 47 ) } {}
                    ? uv { ( string_push_int o + t0 v ) } {}
                    ? nrm { ( string_push_char o 47 ) ( string_push_int o + n0 v ) } {}
                    = c + c 1
                }
                ( string_push_char o 10 )
                = k + k 1
            }
            ? uv { = t0 + t0 n } {}
            ? nrm { = n0 + n0 n } {}
        }
        = v0 + v0 n
    }
    ^ @ !ModelFiles String { T @ ModelFiles { ( slice_to_vec [u] ( string_bytes o ) ) beside } }
}
