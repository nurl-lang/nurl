// model3d/gltf_write.nu — a scene as glTF 2.0.
//
//   ( gltf_glb scene )        → ! ( Vec u ) String    one binary file (.glb)
//   ( gltf_pair scene name )  → ! GltfPair String     JSON, and the buffer it
//                                                     names `name`
//
// Vertex data goes out as the 32-bit floats it is. What the format forbids is
// put right on the way: normals and rotations are made unit length where they
// are not, weights add up to one, keys of an animation never fall together.
// A transform with shear, which a glTF node cannot have, becomes two nodes. A
// rectangular light becomes a surface that shines. Splats, volumes and the sky
// have no place in the format and are left out (model_lost says so).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/floatbits.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/image/src/image.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `files.nu`
$ `textscan.nu`

: GltfPair { String json ( Vec u ) bin }

// A list of JSON values being written.
: GwList { String text i n }

@ __list → GwList { ^ @ GwList { ( string_new ) 0 } }

// A comma where one belongs; the number of what comes next.
@ __next inout GwList l → i {
    ? > . l n 0 { ( string_push_char . l text 44 ) } {}
    = . l n + . l n 1
    ^ - . l n 1
}

: Gw { ( Vec u ) bin GwList views GwList accs String used String why }

@ __use inout Gw w s ext → v {
    ? ( string_contains . w used ext ) { ^ } {}
    ? > ( string_len . w used ) 0 { ( string_push_char . w used 44 ) } {}
    ( string_push_char . w used 34 ) ( string_push_str . w used ext ) ( string_push_char . w used 34 )
}

@ __no inout Gw w s why → v { ? == 0 ( string_len . w why ) { ( string_push_str . w why why ) } {} }

// ── JSON ──

@ __hex_digit i v → i { ^ ? < v 10 + 48 v + 87 v }

@ _json_text String o ( Slice u ) t0 → v {
    : String whole ( _tx_clean t0 )
    : ( Slice u ) t ( string_bytes whole )
    ( string_push_char o 34 )
    : ~ i k 0
    ~ < k ( slice_len [u] t ) {
        : i c ( slice_byte t k )
        ? | == c 34 == c 92 { ( string_push_char o 92 ) ( string_push_char o c ) } {
            ? < c 32 {
                ( string_push_str o `\\u00` ) ( string_push_char o ( __hex_digit >> c 4 ) ) ( string_push_char o ( __hex_digit & c 15 ) )
            } { ( string_push_char o c ) }
        }
        = k + k 1
    }
    ( string_push_char o 34 )
}

// `"key":`, after a comma unless it is an object's first.
@ __key String o s key → v {
    : i last ( string_get o - ( string_len o ) 1 )
    ? | == last 123 == last 91 {} { ( string_push_char o 44 ) }
    ( string_push_char o 34 ) ( string_push_str o key ) ( string_push_str o `":` )
}

@ __put_f String o f x → v { ? == 0.0 * 0.0 x { ( string_push_float o x ) } { ( string_push_char o 48 ) } }

@ __kf String o s key f x → v { ( __key o key ) ( __put_f o x ) }

@ __ki String o s key i x → v { ( __key o key ) ( string_push_int o x ) }

@ __ks String o s key String x → v {
    ? == 0 ( string_len x ) { ^ } {}
    ( __key o key ) ( _json_text o ( string_bytes x ) )
}

@ __kv3 String o s key V3 x → v {
    ( __key o key ) ( string_push_char o 91 )
    ( __put_f o . x x ) ( string_push_char o 44 ) ( __put_f o . x y ) ( string_push_char o 44 ) ( __put_f o . x z )
    ( string_push_char o 93 )
}

@ __klist String o s key GwList l → v {
    ? == 0 . l n { ^ } {}
    ( __key o key ) ( string_push_char o 91 ) ( string_append o . l text ) ( string_push_char o 93 )
}

@ __same3 V3 a V3 b → b { ^ & & == . a x . b x == . a y . b y == . a z . b z }

// ── the buffer ──

// Where the next `n` bytes go, on a boundary of four.
@ __room ( Vec u ) bin i n → i {
    : i at * 4 / + ( vec_len [u] bin ) 3 4
    ( vec_reserve [u] bin + at n )
    : b _r ( vec_resize_zeroed [u] bin + at n )
    ^ at
}

simd @ __f32_out ( Slice f32 ) v ( Slice u ) to → v {
    : i n ( slice_len [f32] v )
    : ( Slice u ) w ( slice_prefix [u] to * 4 n )
    : ~ i k 0
    ~ < k n { ( slice_put_u32_le w * 4 k ( f32_to_bits ( slice_at [f32] v k ) ) ) = k + k 1 }
}

simd @ __u32_out ( Slice u32 ) v ( Slice u ) to → v {
    : i n ( slice_len [u32] v )
    : ( Slice u ) w ( slice_prefix [u] to * 4 n )
    : ~ i k 0
    ~ < k n { ( slice_put_u32_le w * 4 k # i ( slice_at [u32] v k ) ) = k + k 1 }
}

simd @ __u16_out ( Slice u32 ) v ( Slice u ) to → v {
    : i n ( slice_len [u32] v )
    : ( Slice u ) w ( slice_prefix [u] to * 2 n )
    : ~ i k 0
    ~ < k n { ( slice_put_u16_le w * 2 k # i ( slice_at [u32] v k ) ) = k + k 1 }
}

simd @ __finite ( Slice f32 ) v → b {
    : ~ f32 s # f32 0.0
    : ~ i k 0
    ~ < k ( slice_len [f32] v ) { = s + s * # f32 0.0 ( slice_at [f32] v k ) = k + k 1 }
    ^ == # f s 0.0
}

@ __view inout Gw w i off i len i target → i {
    : i n ( __next . w views )
    ( string_push_char . . w views text 123 )
    ( __ki . . w views text `buffer` 0 )
    ( __ki . . w views text `byteOffset` off )
    ( __ki . . w views text `byteLength` len )
    ? > target 0 { ( __ki . . w views text `target` target ) } {}
    ( string_push_char . . w views text 125 )
    ^ n
}

// An accessor of `count` elements over view `view`; left open for what else it
// says when `bounds`.
@ __acc inout Gw w i view i kind i count s shape String bounds → i {
    : i n ( __next . w accs )
    ( string_push_char . . w accs text 123 )
    ? >= view 0 { ( __ki . . w accs text `bufferView` view ) } {}
    ( __ki . . w accs text `componentType` kind )
    ( __ki . . w accs text `count` count )
    ( __key . . w accs text `type` ) ( string_push_char . . w accs text 34 ) ( string_push_str . . w accs text shape ) ( string_push_char . . w accs text 34 )
    ( string_append . . w accs text bounds )
    ( string_push_char . . w accs text 125 )
    ^ n
}

@ __shape i wide → s { ^ ? == wide 1 `SCALAR` ? == wide 2 `VEC2` ? == wide 3 `VEC3` ? == wide 4 `VEC4` `MAT4` }

// The smallest and largest of each of the `wide` numbers.
@ __bounds ( Slice f32 ) v i wide → String {
    : ~ String lo ( string_from `,"min":[` )
    : ~ String hi ( string_from `,"max":[` )
    : i n ( slice_len [f32] v )
    : ~ i c 0
    ~ < c wide {
        : ~ f32 a ( slice_at [f32] v c )
        : ~ f32 b2 a
        : ~ i k c
        ~ < k n {
            : f32 x ( slice_at [f32] v k )
            = a ? < x a x a
            = b2 ? > x b2 x b2
            = k + k wide
        }
        ? > c 0 { ( string_push_char lo 44 ) ( string_push_char hi 44 ) } {}
        ( __put_f lo # f a ) ( __put_f hi # f b2 )
        = c + c 1
    }
    ( string_push_char lo 93 ) ( string_push_char hi 93 )
    ( string_append lo hi )
    ^ lo
}

// Floats, `wide` an element, as an accessor; -1 where there are none.
@ __floats inout Gw w ( Vec f32 ) v i wide i target b bounds → i {
    : ( Slice f32 ) s ( slice_from_vec [f32] v )
    : i n ( slice_len [f32] s )
    ? == n 0 { ^ -1 } {}
    ? ( __finite s ) {} { ( __no w `a number that is not finite` ) }
    : i at ( __room . w bin * 4 n )
    ( __f32_out s ( slice_window [u] ( slice_from_vec [u] . w bin ) at * 4 n ) )
    : i view ( __view w at * 4 n target )
    ^ ( __acc w view 5126 / n wide ( __shape wide ) ? bounds ( __bounds s wide ) ( string_new ) )
}

@ __indices inout Gw w ( Vec u32 ) idx i vertices → i {
    : ( Slice u32 ) s ( slice_from_vec [u32] idx )
    : i n ( slice_len [u32] s )
    // (the largest number of a type ends a strip: no vertex may have it)
    : b small < vertices 65536
    : i len ? small * 2 n * 4 n
    : i at ( __room . w bin len )
    {
        : ( Slice u ) to ( slice_window [u] ( slice_from_vec [u] . w bin ) at len )
        ? small { ( __u16_out s to ) } { ( __u32_out s to ) }
    }
    ^ ( __acc w ( __view w at len 34963 ) ? small 5123 5125 n `SCALAR` ( string_new ) )
}

// ── meshes ──

// Unit vectors, the ones that are off made so: `wide` numbers each, the first
// three the vector. The same list where all are right.
@ __units ( Vec f32 ) v i wide → ( Vec f32 ) {
    : i n / ( vec_len [f32] v ) wide
    : ( Slice f32 ) s ( slice_from_vec [f32] v )
    : ( Vec f32 ) out ( vec_clone [f32] v )
    : ( Slice f32 ) o ( slice_from_vec [f32] out )
    : ~ i k 0
    ~ < k n {
        : i at * k wide
        : V3 x @ V3 { # f ( slice_at [f32] s at ) # f ( slice_at [f32] s + at 1 ) # f ( slice_at [f32] s + at 2 ) }
        : f l ( v3_dot x x )
        ? & > l 0.9995 < l 1.0005 {} {
            : V3 y ( v3_unit x )
            ( slice_put [f32] o at # f32 . y x ) ( slice_put [f32] o + at 1 # f32 . y y ) ( slice_put [f32] o + at 2 # f32 . y z )
        }
        ? == wide 4 { ( slice_put [f32] o + at 3 # f32 ? < # f ( slice_at [f32] s + at 3 ) 0.0 -1.0 1.0 ) } {}
        = k + k 1
    }
    ^ out
}

// Four joints a vertex, each once, weighing one together.
@ __joints_out inout Gw w Part p String attrs → v {
    : i n ( part_vertices p )
    : ( Vec f32 ) wo ( vec_clone [f32] . p weights )
    : i at ( __room . w bin * 8 n )
    {
        : ( Slice u ) to ( slice_window [u] ( slice_from_vec [u] . w bin ) at * 8 n )
        : ~ i v 0
        ~ < v n {
            : ~ f sum 0.0
            : ~ i c 0
            ~ < c 4 {
                : i a + * 4 v c
                : i j # i ( vec_at [i32] . p joints a )
                : ~ f x # f ( vec_at [f32] wo a )
                ? | < j 0 > j 65535 { = x 0.0 } {}
                ? > x 0.0 {} { = x 0.0 }
                : ~ i q 0
                ~ < q c {
                    : i b2 + * 4 v q
                    ? & > # f ( vec_at [f32] wo b2 ) 0.0 == # i ( vec_at [i32] . p joints b2 ) j {
                        ( vec_put [f32] wo b2 # f32 + x # f ( vec_at [f32] wo b2 ) )
                        = sum + sum x
                        = x 0.0
                    } {}
                    = q + q 1
                }
                = sum + sum x
                ( vec_put [f32] wo a # f32 x )
                ( slice_put_u16_le to + * 8 v * 2 c ? > x 0.0 j 0 )
                = c + c 1
            }
            ? <= sum 0.0 {
                ( vec_put [f32] wo * 4 v # f32 1.0 )
            } ? < ( float_abs - sum 1.0 ) 2.0e-7 {} {
                = c 0
                ~ < c 4 { ( vec_put [f32] wo + * 4 v c # f32 / # f ( vec_at [f32] wo + * 4 v c ) sum ) = c + c 1 }
            }
            = v + v 1
        }
    }
    ( __ki attrs `JOINTS_0` ( __acc w ( __view w at * 8 n 34962 ) 5123 n `VEC4` ( string_new ) ) )
    ( __ki attrs `WEIGHTS_0` ( __floats w wo 4 34962 F ) )
}

@ __is_skinned Part p → b {
    : i n * 4 ( part_vertices p )
    ^ & > n 0 & == ( vec_len [i32] . p joints ) n == ( vec_len [f32] . p weights ) n
}

@ __part_out inout Gw w Part p i targets inout GwList prims → v {
    : i n ( part_vertices p )
    : ~ String o ( string_from `{"attributes":{` )
    ( __ki o `POSITION` ( __floats w . p pos 3 34962 T ) )
    ? > ( vec_len [f32] . p nrm ) 0 { ( __ki o `NORMAL` ( __floats w ( __units . p nrm 3 ) 3 34962 F ) ) } {}
    ? & > ( vec_len [f32] . p tan ) 0 > ( vec_len [f32] . p nrm ) 0 { ( __ki o `TANGENT` ( __floats w ( __units . p tan 4 ) 4 34962 F ) ) } {}
    ? > ( vec_len [f32] . p uv ) 0 { ( __ki o `TEXCOORD_0` ( __floats w . p uv 2 34962 F ) ) } {}
    ? > ( vec_len [f32] . p uv1 ) 0 {
        // (the second set does not stand without a first)
        ? == ( vec_len [f32] . p uv ) 0 { ( __ki o `TEXCOORD_0` ( __floats w . p uv1 2 34962 F ) ) } {}
        ( __ki o `TEXCOORD_1` ( __floats w . p uv1 2 34962 F ) )
    } {}
    ? > ( vec_len [f32] . p col ) 0 { ( __ki o `COLOR_0` ( __floats w . p col 4 34962 F ) ) } {}
    ? ( __is_skinned p ) { ( __joints_out w p o ) } {}
    ( string_push_char o 125 )
    ? > ( vec_len [u32] . p idx ) 0 { ( __ki o `indices` ( __indices w . p idx n ) ) } { ( __ki o `mode` 0 ) }
    ? >= . p material 0 { ( __ki o `material` . p material ) } {}
    ? > targets 0 {
        ( __key o `targets` )
        ( string_push_char o 91 )
        : ~ i k 0
        ~ < k targets {
            ? > k 0 { ( string_push_char o 44 ) } {}
            ( string_push_char o 123 )
            ?? ( vec_get [Morph] . p morphs k ) {
                T m → {
                    ? != ( vec_len [f32] . m pos ) * 3 n { ( __no w `a morph target without a number for every vertex` ) } {}
                    ( __ki o `POSITION` ( __floats w . m pos 3 34962 T ) )
                    ? == ( vec_len [f32] . m nrm ) * 3 n { ( __ki o `NORMAL` ( __floats w . m nrm 3 34962 F ) ) } {}
                }
                F → {
                    : String zero ( string_from `,"min":[0,0,0],"max":[0,0,0]` )
                    ( __ki o `POSITION` ( __acc w -1 5126 n `VEC3` zero ) )
                }
            }
            ( string_push_char o 125 )
            = k + k 1
        }
        ( string_push_char o 93 )
    } {}
    ( string_push_char o 125 )
    : i _n ( __next prims )
    ( string_append . prims text o )
}

@ _mesh_targets Mesh m → i {
    : ~ i t 0
    ~ p . m parts { ? > ( vec_len [Morph] . p morphs ) t { = t ( vec_len [Morph] . p morphs ) } {} }
    ^ t
}

// The mesh's number in the file, -1 for one with nothing in it. `which` of its
// parts: 0 all, 1 those that joints hold, 2 those that none holds.
@ __mesh_out inout Gw w Mesh m i which inout GwList meshes → i {
    : i targets ( _mesh_targets m )
    : ~ GwList prims ( __list )
    ~ p . m parts { ? & > ( part_vertices p ) 0 | == which 0 == ( __is_skinned p ) == which 1 { ( __part_out w p targets prims ) } {} }
    ? == . prims n 0 { ^ -1 } {}
    : ~ String o ( string_from `{` )
    ( __ks o `name` . m name )
    ( __klist o `primitives` prims )
    ? > targets 0 {
        ( __key o `weights` ) ( string_push_char o 91 )
        : ~ i k 0
        ~ < k targets {
            ? > k 0 { ( string_push_char o 44 ) } {}
            ( __put_f o ?? ( vec_get [f] . m weights k ) { T x → x F → 0.0 } )
            = k + k 1
        }
        ( string_push_char o 93 )
        : ~ String names ( string_new )
        : ~ b any F
        ~ p . m parts {
            ? & ! any == ( vec_len [Morph] . p morphs ) targets {
                ~ q . p morphs {
                    ? > ( string_len names ) 0 { ( string_push_char names 44 ) } {}
                    ( _json_text names ( string_bytes . q name ) )
                    ? > ( string_len . q name ) 0 { = any T } {}
                }
                ? any {} { ( string_clear names ) }
            } {}
        }
        ? any { ( __key o `extras` ) ( string_push_str o `{"targetNames":[` ) ( string_append o names ) ( string_push_str o `]}` ) } {}
    } {}
    ( string_push_char o 125 )
    : i n ( __next meshes )
    ( string_append . meshes text o )
    ^ n
}

// ── textures ──

: GwTex { ( Vec i ) number GwList textures GwList images GwList samplers }

@ __wrap_code Wrap x → i { ^ ?? x { Clamp → 33071 Mirror → 33648 Repeat → 10497 } }

@ __textures inout Gw w Scene sc → GwTex {
    : ~ GwTex t @ GwTex { ( vec_new [i] ) ( __list ) ( __list ) ( __list ) }
    : ~ ( Vec i ) image_of ( vec_new [i] )
    : ~ ( Vec i ) kinds ( vec_new [i] )
    : ~ i k 0
    ~ x . sc textures {
        : Image im . x img
        ? | < . im width 1 < . im height 1 { ( vec_push [i] . t number -1 ) ( vec_push [i] image_of -1 ) } {
            // one picture for textures that show the same
            : ~ i same -1
            : ~ i j 0
            ~ & < j k < same 0 {
                : Image o . ( vec_at [Texture] . sc textures j ) img
                ? & & == . o width . im width == . o height . im height == . o channels . im channels {
                    ? ( slice_bytes_eq ( slice_from_vec [u] . o data ) ( slice_from_vec [u] . im data ) ) { = same ( vec_at [i] image_of j ) } {}
                } {}
                = j + j 1
            }
            ? < same 0 {
                : ( Vec u ) png ( png_encode im )
                : i at ( __room . w bin ( vec_len [u] png ) )
                : i _c ( slice_copy [u] ( slice_window [u] ( slice_from_vec [u] . w bin ) at ( vec_len [u] png ) ) ( slice_from_vec [u] png ) )
                : i view ( __view w at ( vec_len [u] png ) 0 )
                = same ( __next . t images )
                ( string_push_char . . t images text 123 )
                ( __ks . . t images text `name` . x name )
                ( __ki . . t images text `bufferView` view )
                ( string_push_str . . t images text `,"mimeType":"image/png"}` )
            } {}
            ( vec_push [i] image_of same )
            : i kind + + * 100000 ( __wrap_code . x wrap_u ) * 2 ( __wrap_code . x wrap_v ) ? . x nearest 1 0
            : ~ i sampler -1
            = j 0
            ~ < j ( vec_len [i] kinds ) { ? == ( vec_at [i] kinds j ) kind { = sampler j } {} = j + j 1 }
            ? < sampler 0 {
                ( vec_push [i] kinds kind )
                = sampler ( __next . t samplers )
                ( string_push_char . . t samplers text 123 )
                ( __ki . . t samplers text `magFilter` ? . x nearest 9728 9729 )
                ( __ki . . t samplers text `minFilter` ? . x nearest 9728 9987 )
                ( __ki . . t samplers text `wrapS` ( __wrap_code . x wrap_u ) )
                ( __ki . . t samplers text `wrapT` ( __wrap_code . x wrap_v ) )
                ( string_push_char . . t samplers text 125 )
            } {}
            ( vec_push [i] . t number ( __next . t textures ) )
            ( string_push_char . . t textures text 123 )
            ( __ks . . t textures text `name` . x name )
            ( __ki . . t textures text `sampler` sampler )
            ( __ki . . t textures text `source` same )
            ( string_push_char . . t textures text 125 )
        }
        = k + k 1
    }
    ^ t
}

// `"key":{"index":…}`, with `more` inside it.
@ __tex_out inout Gw w String o s key TexRef r ( Vec i ) number s more → v {
    : i n ?? ( vec_get [i] number . r tex ) { T x → x F → -1 }
    ? < n 0 { ^ } {}
    ( __key o key )
    ( string_push_char o 123 )
    ( __ki o `index` n )
    ? != . r set 0 { ( __ki o `texCoord` . r set ) } {}
    ( string_push_str o more )
    ? & & & & == . r su 1.0 == . r sv 1.0 == . r ou 0.0 == . r ov 0.0 == . r rot 0.0 {} {
        ( __use w `KHR_texture_transform` )
        ( string_push_str o `,"extensions":{"KHR_texture_transform":{"offset":[` )
        ( __put_f o . r ou ) ( string_push_char o 44 ) ( __put_f o . r ov )
        ( string_push_str o `],"rotation":` ) ( __put_f o . r rot )
        ( string_push_str o `,"scale":[` )
        ( __put_f o . r su ) ( string_push_char o 44 ) ( __put_f o . r sv )
        ( string_push_str o `]}}` )
    }
    ( string_push_char o 125 )
}

// Opens the extension `name` among those of a material.
@ __ext inout Gw w String x s name → v {
    ( __use w name )
    ( __key x name )
    ( string_push_char x 123 )
}

@ __unit01 f x → f { ^ ? > x 0.0 ? < x 1.0 x 1.0 0.0 }

@ __unit3 V3 c → V3 { ^ @ V3 { ( __unit01 . c x ) ( __unit01 . c y ) ( __unit01 . c z ) } }

@ __material_out inout Gw w Material m ( Vec i ) number f thick inout GwList mats → v {
    : ~ String o ( string_from `{` )
    ( __ks o `name` . m name )
    ( __key o `pbrMetallicRoughness` )
    ( string_push_str o `{"baseColorFactor":[` )
    : V3 base ( __unit3 . m base )
    ( __put_f o . base x ) ( string_push_char o 44 ) ( __put_f o . base y ) ( string_push_char o 44 ) ( __put_f o . base z ) ( string_push_char o 44 )
    ( __put_f o ( __unit01 . m alpha ) ) ( string_push_char o 93 )
    ( __kf o `metallicFactor` ( __unit01 . m metallic ) )
    ( __kf o `roughnessFactor` ( __unit01 . m rough ) )
    ( __tex_out w o `baseColorTexture` . m base_tex number `` )
    ( __tex_out w o `metallicRoughnessTexture` . m mr_tex number `` )
    ( string_push_char o 125 )
    : ~ String sc ( string_new )
    ? != . m nrm_scale 1.0 { ( string_push_str sc `,"scale":` ) ( __put_f sc . m nrm_scale ) } {}
    ( __tex_out w o `normalTexture` . m nrm_tex number ( string_data sc ) )
    ( __tex_out w o `occlusionTexture` . m occ_tex number `` )
    // light above one goes into a factor of its own
    : f most ( f_max . . m emit x ( f_max . . m emit y . . m emit z ) )
    ? > most 0.0 { ( __kv3 o `emissiveFactor` ? > most 1.0 ( __unit3 ( v3_scale . m emit / 1.0 most ) ) ( __unit3 . m emit ) ) } {}
    ( __tex_out w o `emissiveTexture` . m emit_tex number `` )
    ?? . m mode {
        Opaque → {}
        Mask → { ( string_push_str o `,"alphaMode":"MASK"` ) ( __kf o `alphaCutoff` ( f_max 0.0 . m cutoff ) ) }
        Blend → { ( string_push_str o `,"alphaMode":"BLEND"` ) }
    }
    ? . m two_sided { ( string_push_str o `,"doubleSided":true` ) } {}
    : ~ String x ( string_from `{` )
    ? > most 1.0 { ( __ext w x `KHR_materials_emissive_strength` ) ( __kf x `emissiveStrength` most ) ( string_push_char x 125 ) } {}
    ? . m unlit { ( __ext w x `KHR_materials_unlit` ) ( string_push_char x 125 ) } {
        ? != . m ior 1.5 { ( __ext w x `KHR_materials_ior` ) ( __kf x `ior` ? & != . m ior 0.0 < . m ior 1.0 1.0 . m ior ) ( string_push_char x 125 ) } {}
        ? & == . m spec 1.0 ( __same3 . m spec_tint ( v3_all 1.0 ) ) {} {
            ( __ext w x `KHR_materials_specular` )
            ( __kf x `specularFactor` ( __unit01 . m spec ) )
            ( __kv3 x `specularColorFactor` ( v3_max . m spec_tint ( v3_zero ) ) )
            ( string_push_char x 125 )
        }
        : b clear > . m transmit 0.0
        ? clear {
            ( __ext w x `KHR_materials_transmission` )
            ( __kf x `transmissionFactor` ( __unit01 . m transmit ) )
            ( __tex_out w x `transmissionTexture` . m transmit_tex number `` )
            ( string_push_char x 125 )
        } {}
        ? > . m through 0.0 {
            ( __ext w x `KHR_materials_diffuse_transmission` )
            ( __kf x `diffuseTransmissionFactor` ( __unit01 . m through ) )
            ( __kv3 x `diffuseTransmissionColorFactor` ( __unit3 . m through_tint ) )
            ( string_push_char x 125 )
        } {}
        ? & ! . m thin | clear > . m through 0.0 {
            ( __ext w x `KHR_materials_volume` )
            ( __kf x `thicknessFactor` thick )
            : f a ( f_max . . m absorb x ( f_max . . m absorb y . . m absorb z ) )
            ? > a 0.0 {
                : f d / 1.0 a
                ( __kf x `attenuationDistance` d )
                ( __kv3 x `attenuationColor` @ V3 { ( float_exp - 0.0 * d . . m absorb x ) ( float_exp - 0.0 * d . . m absorb y ) ( float_exp - 0.0 * d . . m absorb z ) } )
            } {}
            ( string_push_char x 125 )
        } {}
        ? > . m coat 0.0 {
            ( __ext w x `KHR_materials_clearcoat` )
            ( __kf x `clearcoatFactor` ( __unit01 . m coat ) )
            ( __kf x `clearcoatRoughnessFactor` ( __unit01 . m coat_rough ) )
            ( string_push_char x 125 )
        } {}
        ? ( __same3 . m sheen ( v3_zero ) ) {} {
            ( __ext w x `KHR_materials_sheen` )
            ( __kv3 x `sheenColorFactor` ( __unit3 . m sheen ) )
            ( __kf x `sheenRoughnessFactor` ( __unit01 . m sheen_rough ) )
            ( string_push_char x 125 )
        }
        ? != . m aniso 0.0 {
            ( __ext w x `KHR_materials_anisotropy` )
            ( __kf x `anisotropyStrength` ( __unit01 ( float_abs . m aniso ) ) )
            ? < . m aniso 0.0 { ( __kf x `anisotropyRotation` 1.5707963267948966 ) } {}
            ( string_push_char x 125 )
        } {}
    }
    ? > ( string_len x ) 1 { ( __key o `extensions` ) ( string_append o x ) ( string_push_char o 125 ) } {}
    ( string_push_char o 125 )
    : i _n ( __next mats )
    ( string_append . mats text o )
}

// How thick the things of each material are: the shortest side of the box
// around the first part that has it.
@ __thickness Scene sc → ( Vec f ) {
    : ( Vec f ) out ( vec_zeroed [f] ( vec_len [Material] . sc materials ) )
    ~ m . sc meshes {
        ~ p . m parts {
            ? & & >= . p material 0 < . p material ( vec_len [f] out ) == 0.0 ( vec_at [f] out . p material ) {
                : Material mt ( vec_at [Material] . sc materials . p material )
                ? & ! . mt thin | > . mt transmit 0.0 > . mt through 0.0 {
                    : V3 s ( box3_size ( part_box p ) )
                    ( vec_put [f] out . p material ( f_min . s x ( f_min . s y . s z ) ) )
                } {}
            } {}
        }
    }
    : ~ i k 0
    ~ < k ( vec_len [f] out ) { ? > ( vec_at [f] out k ) 0.0 {} { ( vec_put [f] out k 1.0 ) } = k + k 1 }
    ^ out
}

// ── nodes ──

: GwNode { String own i above ( Vec i ) below }

@ __gnode String own i above → GwNode { ^ @ GwNode { own above ( vec_new [i] ) } }

@ __trs_out String o V3 t Quat r0 V3 s → v {
    ? ( __same3 t ( v3_zero ) ) {} { ( __kv3 o `translation` t ) }
    : f l ( quat_dot r0 r0 )
    : Quat r ? & > l 0.999999 < l 1.000001 r0 ( quat_unit r0 )
    ? & & == . r x 0.0 == . r y 0.0 == . r z 0.0 {} {
        ( __key o `rotation` ) ( string_push_char o 91 )
        ( __put_f o . r x ) ( string_push_char o 44 ) ( __put_f o . r y ) ( string_push_char o 44 ) ( __put_f o . r z ) ( string_push_char o 44 ) ( __put_f o . r w )
        ( string_push_char o 93 )
    }
    ? ( __same3 s ( v3_all 1.0 ) ) {} { ( __kv3 o `scale` s ) }
}

@ __aff_close Aff a Aff b → b {
    : f size + + + ( v3_len . a x ) ( v3_len . a y ) ( v3_len . a z ) 1.0e-300
    : f d + + ( v3_dist . a x . b x ) ( v3_dist . a y . b y ) ( v3_dist . a z . b z )
    ^ < d * 1.0e-6 size
}

// m as one move, turn and stretch after another turn: `first` is on the
// outside. (The singular values of m, by Jacobi's rotations of mᵀm.)
: TwoTrs { Trs first Quat then }

@ _aff_two Aff m → TwoTrs {
    : ~ Aff v ( aff_one )
    : ~ i round 0
    ~ < round 24 {
        : i k % round 3
        : V3 p ? == k 0 . v x ? == k 1 . v x . v y
        : V3 q ? == k 0 . v y . v z
        : V3 mp ( aff_dir m p )
        : V3 mq ( aff_dir m q )
        : f off ( v3_dot mp mq )
        ? != off 0.0 {
            : f a * 0.5 ( float_atan2 * 2.0 off - ( v3_dot mp mp ) ( v3_dot mq mq ) )
            : f c ( float_cos a )
            : f s ( float_sin a )
            : V3 p2 ( v3_mad ( v3_scale p c ) q s )
            : V3 q2 ( v3_mad ( v3_scale q c ) p - 0.0 s )
            ? == k 0 { = . v x p2 = . v y q2 } ? == k 1 { = . v x p2 = . v z q2 } { = . v y p2 = . v z q2 }
        } {}
        = round + round 1
    }
    ? < ( aff_det v ) 0.0 { = . v z ( v3_neg . v z ) } {}
    : V3 a ( aff_dir m . v x )
    : V3 b2 ( aff_dir m . v y )
    : V3 c ( aff_dir m . v z )
    // (the longest first, so that what is flat is made up from what is not)
    : V3 ux ( v3_unit_or a ( v3_unit_or ( v3_cross b2 c ) @ V3 { 1.0 0.0 0.0 } ) )
    : V3 uy0 ( v3_mad b2 ux - 0.0 ( v3_dot b2 ux ) )
    : V3 uy ( v3_unit_or uy0 ( v3_unit_or ( v3_cross c ux ) ( v3_basis_x ux ) ) )
    : V3 uz ( v3_cross ux uy )
    : Quat turn ( quat_of_axes ux uy uz )
    ^ @ TwoTrs { @ Trs { . m t turn @ V3 { ( v3_dot a ux ) ( v3_dot b2 uy ) ( v3_dot c uz ) } } ( quat_conj ( quat_of_axes . v x . v y . v z ) ) }
}

// Puts the place of something at m into `o`. Where m has shear, `o` gets the
// inner of two turns, and the number of a new node that has the rest comes back.
@ __place_out inout ( Vec GwNode ) nodes String o Aff m i above → i {
    : Trs r ( aff_split m )
    ? ( __aff_close m ( aff_trs . r t . r r . r s ) ) {
        : f d ( aff_det m )
        ? & > ( float_abs d ) 1.0e-30 ( __aff_close m m ) {
            ? ( __aff_same m ( aff_one ) ) { ^ above } {}
            ( __key o `matrix` )
            ( string_push_char o 91 )
            ( __column o . m x `0,` ) ( __column o . m y `0,` ) ( __column o . m z `0,` ) ( __column o . m t `1]` )
        } { ( __trs_out o . r t . r r . r s ) }
        ^ above
    } {}
    : TwoTrs t ( _aff_two m )
    ( __trs_out o ( v3_zero ) . t then ( v3_all 1.0 ) )
    : ~ String x ( string_from `{` )
    ( __trs_out x . . t first t . . t first r . . t first s )
    ( vec_push [GwNode] nodes ( __gnode x above ) )
    ^ - ( vec_len [GwNode] nodes ) 1
}

@ __aff_same Aff a Aff b → b { ^ & & & ( __same3 . a x . b x ) ( __same3 . a y . b y ) ( __same3 . a z . b z ) ( __same3 . a t . b t ) }

@ __column String o V3 c s last → v {
    ( __put_f o . c x ) ( string_push_char o 44 ) ( __put_f o . c y ) ( string_push_char o 44 ) ( __put_f o . c z ) ( string_push_char o 44 )
    ( string_push_str o last )
}

@ __camera_out Camera c inout GwList cams → v {
    : ~ String o ( string_from `{` )
    ( __ks o `name` . c name )
    : f near ( f_max 0.0 . c near )
    ? > . c half_height 0.0 {
        ( string_push_str o ? == 1 ( string_len o ) `"type":"orthographic","orthographic":{` `,"type":"orthographic","orthographic":{` )
        ( __kf o `xmag` * . c half_height ? > . c aspect 0.0 . c aspect 1.0 )
        ( __kf o `ymag` . c half_height )
        ( __kf o `znear` near )
        ( __kf o `zfar` ? > . c far near . c far + near 1000.0 )
    } {
        ( string_push_str o ? == 1 ( string_len o ) `"type":"perspective","perspective":{` `,"type":"perspective","perspective":{` )
        ( __kf o `yfov` ( f_clamp . c yfov 1.0e-4 3.1415 ) )
        ? > . c aspect 0.0 { ( __kf o `aspectRatio` . c aspect ) } {}
        : f n ? > near 0.0 near 0.001
        ( __kf o `znear` n )
        ? > . c far n { ( __kf o `zfar` . c far ) } {}
    }
    ( string_push_char o 125 )
    ? > . c lens 0.0 {
        ( __key o `extras` ) ( string_push_str o `{"scene3d":{` )
        ( __kf o `lens` . c lens ) ( __kf o `focus` . c focus ) ( __ki o `blades` . c blades )
        ( string_push_str o `}}` )
    } {}
    ( string_push_char o 125 )
    : i _n ( __next cams )
    ( string_append . cams text o )
}

// The light's number in the file, -1 for a rectangle.
@ __light_out Light l inout GwList lights → i {
    : s kind ?? . l kind { Sun → `"type":"directional"` Point → `"type":"point"` Spot → `"type":"spot"` Quad → `` }
    ? == 0 ( nurl_str_len kind ) { ^ -1 } {}
    : ~ String o ( string_from `{` )
    ( string_push_str o kind )
    ( __ks o `name` . l name )
    ( __kv3 o `color` ( __unit3 . l color ) )
    ( __kf o `intensity` ( f_max 0.0 . l power ) )
    : b spot ?? . l kind { Spot → T _ → F }
    ? spot {
        : f outer ( f_clamp . l outer 1.0e-4 1.5707963267948966 )
        ( __key o `spot` ) ( string_push_char o 123 )
        ( __kf o `innerConeAngle` ( f_clamp . l inner 0.0 * 0.999999 outer ) )
        ( __kf o `outerConeAngle` outer )
        ( string_push_char o 125 )
    } {}
    ? > . l size 0.0 { ( __key o `extras` ) ( string_push_str o `{"scene3d":{` ) ( __kf o `size` . l size ) ( string_push_str o `}}` ) } {}
    ( string_push_char o 125 )
    : i n ( __next lights )
    ( string_append . lights text o )
    ^ n
}

// ── the whole ──

// The scene with every rectangular light as a surface that shines.
@ _with_panels Scene sc → Scene {
    : ~ Scene o ( mem_dup sc )
    : ~ ( Vec i ) mesh_of ( vec_new [i] )
    ~ l . sc lights {
        : b quad ?? . l kind { Quad → T _ → F }
        ? quad {
            : i m ( scene_material o ( material_light ( string_data . l name ) ( v3_scale . l color . l power ) ) )
            : ~ Part p ( part_new m )
            : V3 n @ V3 { 0.0 0.0 -1.0 }
            : f x * 0.5 . l w
            : f y * 0.5 . l h
            : i a ( part_vertex p @ V3 { x - 0.0 y 0.0 } n 0.0 1.0 )
            : i b2 ( part_vertex p @ V3 { - 0.0 x - 0.0 y 0.0 } n 1.0 1.0 )
            : i c ( part_vertex p @ V3 { - 0.0 x y 0.0 } n 1.0 0.0 )
            : i d ( part_vertex p @ V3 { x y 0.0 } n 0.0 0.0 )
            ( part_quad p a b2 c d )
            ( vec_push [i] mesh_of ( scene_mesh o ( mesh_of_part ( string_data . l name ) p m ) ) )
        } { ( vec_push [i] mesh_of -1 ) }
    }
    : i n ( vec_len [SceneNode] . sc nodes )
    : ~ i k 0
    ~ < k n {
        : i l . ( vec_at [SceneNode] . sc nodes k ) light
        : i m ?? ( vec_get [i] mesh_of l ) { T x → x F → -1 }
        ? >= m 0 { : i _n ( scene_node o ( scene_node_new `` k ( mesh_at m ) ) ) } {}
        = k + k 1
    }
    ^ o
}

@ __has_panels Scene sc → b {
    ~ l . sc lights { : b quad ?? . l kind { Quad → T _ → F } ? quad { ^ T } {} }
    ^ F
}

// Which meshes does a node wear by joints, though these do not hold all parts?
@ __halved Scene sc → ( Vec b ) {
    : ( Vec b ) out ( vec_zeroed [b] ( vec_len [Mesh] . sc meshes ) )
    ~ n . sc nodes {
        ? & >= . n skin 0 & >= . n mesh 0 < . n mesh ( vec_len [b] out ) { ( vec_put [b] out . n mesh T ) } {}
    }
    : ~ i k 0
    ~ m . sc meshes {
        ? ( vec_at [b] out k ) {
            : ~ b held F
            : ~ b loose F
            ~ p . m parts { ? > ( part_vertices p ) 0 { ? ( __is_skinned p ) { = held T } { = loose T } } {} }
            ( vec_put [b] out k & held loose )
        } {}
        = k + k 1
    }
    ^ out
}

@ __weights_out String o SceneNode n i targets → v {
    ? & > targets 0 == ( vec_len [f] . n weights ) targets {} { ^ }
    ( __key o `weights` ) ( string_push_char o 91 )
    : ~ i j 0
    ~ < j targets { ? > j 0 { ( string_push_char o 44 ) } {} ( __put_f o ( vec_at [f] . n weights j ) ) = j + j 1 }
    ( string_push_char o 93 )
}

@ __json Scene sc s bin_name inout Gw w → String {
    : ~ GwList meshes ( __list )
    : ~ ( Vec i ) mesh_no ( vec_new [i] )
    // (a skin holds all of a mesh here: one that a node wears and that has parts
    // without joints is two, the second on a node of its own)
    : ( Vec b ) halved ( __halved sc )
    : ~ ( Vec i ) rest_no ( vec_new [i] )
    ~ m . sc meshes {
        : b two ( vec_at [b] halved ( vec_len [i] mesh_no ) )
        ( vec_push [i] mesh_no ( __mesh_out w m ? two 1 0 meshes ) )
        ( vec_push [i] rest_no ? two ( __mesh_out w m 2 meshes ) -1 )
    }
    : GwTex tex ( __textures w sc )
    : ~ GwList mats ( __list )
    : ( Vec f ) thick ( __thickness sc )
    : ~ i k 0
    ~ m . sc materials { ( __material_out w m . tex number ( vec_at [f] thick k ) mats ) = k + k 1 }
    : ~ GwList cams ( __list )
    ~ c . sc cameras { ( __camera_out c cams ) }
    : ~ GwList lights ( __list )
    : ~ ( Vec i ) light_no ( vec_new [i] )
    ~ l . sc lights { ( vec_push [i] light_no ( __light_out l lights ) ) }
    ? > . lights n 0 { ( __use w `KHR_lights_punctual` ) } {}

    // skins that a mesh can wear
    : i nn ( vec_len [SceneNode] . sc nodes )
    : ~ ( Vec i ) skin_no ( vec_new [i] )
    : ~ GwList skins ( __list )
    ~ s . sc skins { ( vec_push [i] skin_no ( __skin_out w s nn skins ) ) }
    : ( Vec b ) moved ( vec_zeroed [b] nn )
    // (weights move no node: one that has only those keeps its transform)
    ~ a . sc anims {
        ~ m . a motions {
            : b places ?? . m what { Shape → F _ → T }
            ? & places & >= . m node 0 < . m node nn { ( vec_put [b] moved . m node T ) } {}
        }
    }

    // nodes: the scene's by their numbers, those made for them after
    : ~ ( Vec GwNode ) nodes ( vec_with_cap [GwNode] nn )
    : ( Vec i ) twin ( vec_with_cap [i] nn )
    ~ n . sc nodes { ( vec_push [GwNode] nodes ( __gnode ( string_from `{` ) . n parent ) ) }
    = k 0
    ~ n . sc nodes {
        : ~ String o ( string_from `{` )
        ( __ks o `name` . n name )
        : ~ i above ? & >= . n parent 0 < . n parent nn . n parent -1
        ? . n trs { ( __trs_out o . n t . n r . n s ) } {
            ? ( vec_at [b] moved k ) { : Trs at ( aff_split . n m ) ( __trs_out o . at t . at r . at s ) } { = above ( __place_out nodes o . n m above ) }
        }
        : ~ i second -1
        : i mesh ?? ( vec_get [i] mesh_no . n mesh ) { T x → x F → -1 }
        ? >= mesh 0 {
            ( __ki o `mesh` mesh )
            : Mesh m ( vec_at [Mesh] . sc meshes . n mesh )
            : i skin ?? ( vec_get [i] skin_no . n skin ) { T x → x F → -1 }
            : i rest ( vec_at [i] rest_no . n mesh )
            : ~ b worn >= skin 0
            ? < rest 0 { ~ p . m parts { ? & > ( part_vertices p ) 0 ! ( __is_skinned p ) { = worn F } {} } } {}
            ? worn { ( __ki o `skin` skin ) } {}
            ( __weights_out o n ( _mesh_targets m ) )
            ? >= rest 0 {
                : ~ String o2 ( string_from `{` )
                ( __ki o2 `mesh` rest )
                ( __weights_out o2 n ( _mesh_targets m ) )
                = second ( vec_len [GwNode] nodes )
                ( vec_push [GwNode] nodes ( __gnode o2 k ) )
            } {}
        } {}
        ? & >= . n camera 0 < . n camera . cams n { ( __ki o `camera` . n camera ) } {}
        : ~ String x ( string_from `{` )
        : i light ?? ( vec_get [i] light_no . n light ) { T q → q F → -1 }
        ? >= light 0 { ( __key x `KHR_lights_punctual` ) ( string_push_str x `{"light":` ) ( string_push_int x light ) ( string_push_char x 125 ) } {}
        ? . n hidden { ( __use w `KHR_node_visibility` ) ( __key x `KHR_node_visibility` ) ( string_push_str x `{"visible":false}` ) } {}
        ? > ( string_len x ) 1 { ( __key o `extensions` ) ( string_append o x ) ( string_push_char o 125 ) } {}
        ( vec_put [GwNode] nodes k ( __gnode o above ) )
        ( vec_push [i] twin second )
        = k + k 1
    }
    ~ s . sc scatters {
        : i mesh ?? ( vec_get [i] mesh_no . s mesh ) { T x → x F → -1 }
        ? >= mesh 0 { ( __crowd_out w s mesh nodes ) } {}
        : i rest ?? ( vec_get [i] rest_no . s mesh ) { T x → x F → -1 }
        ? >= rest 0 { ( __crowd_out w s rest nodes ) } {}
    }
    ? & ( __torn sc ) > nn 0 {
        // the joints of a skin hang from one node
        : i top ( vec_len [GwNode] nodes )
        = k 0
        ~ < k top {
            : GwNode q ( vec_at [GwNode] nodes k )
            ? < . q above 0 { ( vec_put [GwNode] nodes k ( __gnode ( string_clone . q own ) top ) ) } {}
            = k + k 1
        }
        ( vec_push [GwNode] nodes ( __gnode ( string_from `{` ) -1 ) )
    } {}

    : ~ GwList anims ( __list )
    ~ a . sc anims { ( __anim_out w sc a mesh_no twin anims ) }

    : i total ( vec_len [GwNode] nodes )
    : ~ String roots ( string_new )
    = k 0
    ~ < k total {
        : i up . ( vec_at [GwNode] nodes k ) above
        ? >= up 0 { ( vec_push [i] . ( vec_at [GwNode] nodes up ) below k ) } {
            ? > ( string_len roots ) 0 { ( string_push_char roots 44 ) } {}
            ( string_push_int roots k )
        }
        = k + k 1
    }
    : ~ GwList all ( __list )
    ~ q nodes {
        : i _n ( __next all )
        ( string_append . all text . q own )
        ? > ( vec_len [i] . q below ) 0 {
            ( __key . all text `children` )
            : ~ i c 91
            ~ j . q below { ( string_push_char . all text c ) ( string_push_int . all text j ) = c 44 }
            ( string_push_char . all text 93 )
        } {}
        ( string_push_char . all text 125 )
    }

    : ~ String o ( string_from `{"asset":{"version":"2.0","generator":"NURL model3d"}` )
    ? > ( string_len . w used ) 0 { ( __key o `extensionsUsed` ) ( string_push_char o 91 ) ( string_append o . w used ) ( string_push_char o 93 ) } {}
    ? ( string_contains . w used `EXT_mesh_gpu_instancing` ) { ( string_push_str o `,"extensionsRequired":["EXT_mesh_gpu_instancing"]` ) } {}
    ( string_push_str o `,"scene":0,"scenes":[{` )
    ( __ks o `name` . sc name )
    ? > ( string_len roots ) 0 { ( __key o `nodes` ) ( string_push_char o 91 ) ( string_append o roots ) ( string_push_char o 93 ) } {}
    ( string_push_str o `}]` )
    ( __klist o `nodes` all )
    ( __klist o `meshes` meshes )
    ( __klist o `materials` mats )
    ( __klist o `textures` . tex textures )
    ( __klist o `images` . tex images )
    ( __klist o `samplers` . tex samplers )
    ( __klist o `cameras` cams )
    ( __klist o `skins` skins )
    ( __klist o `animations` anims )
    ( __klist o `accessors` . w accs )
    ( __klist o `bufferViews` . w views )
    ? > ( vec_len [u] . w bin ) 0 {
        ( __key o `buffers` )
        ( string_push_str o `[{"byteLength":` )
        ( string_push_int o ( vec_len [u] . w bin ) )
        ? > ( nurl_str_len bin_name ) 0 { ( string_push_str o `,"uri":` ) ( _json_text o ( string_bytes ( _uri_of bin_name ) ) ) } {}
        ( string_push_str o `}]` )
    } {}
    ? > . lights n 0 {
        ( __key o `extensions` ) ( string_push_str o `{"KHR_lights_punctual":{"lights":[` )
        ( string_append o . lights text ) ( string_push_str o `]}}` )
    } {}
    ( string_push_char o 125 )
    ^ o
}

// A file's name as a URI: what is no letter, digit or -._~/ as %XX.
@ _uri_of s name → String {
    : ( Slice u ) t ( slice_of_str name )
    : ~ String o ( string_new )
    : ~ i k 0
    ~ < k ( slice_len [u] t ) {
        : i c ( slice_byte t k )
        : i l | c 32
        ? | | & >= l 97 <= l 122 & >= c 45 <= c 57 | == c 95 == c 126 { ( string_push_char o c ) } {
            ( string_push_char o 37 ) ( string_push_char o ( __hex_digit >> c 4 ) ) ( string_push_char o ( __hex_digit & c 15 ) )
        }
        = k + k 1
    }
    ^ o
}

// Has a skin joints that hang from different roots?
@ __torn Scene sc → b {
    : i nn ( vec_len [SceneNode] . sc nodes )
    ~ s . sc skins {
        : ~ i root -1
        ~ j . s joints {
            : ~ i at j
            : ~ i steps 0
            ~ & & >= at 0 < at nn < steps nn {
                : i up . ( vec_at [SceneNode] . sc nodes at ) parent
                ? < up 0 { break } {}
                = at up
                = steps + steps 1
            }
            ? & >= root 0 != root at { ^ T } {}
            = root at
        }
    }
    ^ F
}

@ __skin_out inout Gw w Skin s i nodes inout GwList skins → i {
    : i n ( vec_len [i] . s joints )
    ? == n 0 { ^ -1 } {}
    : ~ String o ( string_from `{` )
    ( __ks o `name` . s name )
    ( __key o `joints` )
    : ~ i c 91
    ~ j . s joints {
        ? | < j 0 >= j nodes { ( __no w `a skin names a joint that is not there` ) } {}
        ( string_push_char o c ) ( string_push_int o j )
        = c 44
    }
    ( string_push_char o 93 )
    ? & >= . s root 0 < . s root nodes { ( __ki o `skeleton` . s root ) } {}
    ? >= ( vec_len [f32] . s bind ) * 12 n {
        : ( Vec f32 ) m ( vec_with_cap [f32] * 16 n )
        : ~ i k 0
        ~ < k * 4 n {
            ( push3 m ( at3 . s bind k ) )
            ( vec_push [f32] m # f32 ? == & k 3 3 1.0 0.0 )
            = k + k 1
        }
        ( __ki o `inverseBindMatrices` ( __floats w m 16 0 F ) )
    } {}
    ( string_push_char o 125 )
    : i at ( __next skins )
    ( string_append . skins text o )
    ^ at
}

@ __crowd_out inout Gw w Scatter s i mesh inout ( Vec GwNode ) nodes → v {
    : i n ( scatter_len s )
    ? == n 0 { ^ } {}
    : ( Vec f32 ) t ( vec_with_cap [f32] * 3 n )
    : ( Vec f32 ) r ( vec_with_cap [f32] * 4 n )
    : ( Vec f32 ) z ( vec_with_cap [f32] * 3 n )
    : ~ i k 0
    ~ < k n {
        : Aff m ( scatter_at s k )
        : Trs q ( aff_split m )
        : Aff back ( aff_trs . q t . q r . q s )
        : f size + + + ( v3_len . m x ) ( v3_len . m y ) ( v3_len . m z ) 1.0e-30
        : f off + + ( v3_dist . m x . back x ) ( v3_dist . m y . back y ) ( v3_dist . m z . back z )
        ? < off * 1.0e-4 size {
            ( push3 t . q t )
            ( vec_push [f32] r # f32 . . q r x ) ( vec_push [f32] r # f32 . . q r y ) ( vec_push [f32] r # f32 . . q r z ) ( vec_push [f32] r # f32 . . q r w )
            ( push3 z . q s )
        } {
            // one with shear is a node of its own
            : ~ String o ( string_from `{` )
            : i above ( __place_out nodes o m . s parent )
            ( __ki o `mesh` mesh )
            ( vec_push [GwNode] nodes ( __gnode o above ) )
        }
        = k + k 1
    }
    ? == ( vec_len [f32] t ) 0 { ^ } {}
    ( __use w `EXT_mesh_gpu_instancing` )
    : ~ String o ( string_from `{` )
    ( __ks o `name` . s name )
    ( __ki o `mesh` mesh )
    ( __key o `extensions` )
    ( string_push_str o `{"EXT_mesh_gpu_instancing":{"attributes":{` )
    ( __ki o `TRANSLATION` ( __floats w t 3 0 F ) )
    ( __ki o `ROTATION` ( __floats w r 4 0 F ) )
    ( __ki o `SCALE` ( __floats w z 3 0 F ) )
    ( string_push_str o `}}}` )
    ( vec_push [GwNode] nodes ( __gnode o . s parent ) )
}

// ── animations ──

// Keys as the format wants them: 32-bit, none before 0, each after the last.
@ __keys ( Vec f ) times f from → ( Vec f32 ) {
    : ( Vec f32 ) out ( vec_with_cap [f32] ( vec_len [f] times ) )
    : ~ f32 last # f32 -1.0
    ~ t times {
        : ~ f32 x # f32 - t from
        ? <= x last { = x ( bits_to_f32 + ( f32_to_bits last ) 1 ) } {}
        ( vec_push [f32] out x )
        = last x
    }
    ^ out
}

// (`twin`: the node that has the other half of a node's mesh, -1 for none)
@ __anim_out inout Gw w Scene sc Anim a ( Vec i ) mesh_no ( Vec i ) twin inout GwList anims → v {
    : i nn ( vec_len [SceneNode] . sc nodes )
    : ~ GwList samplers ( __list )
    : ~ GwList channels ( __list )
    : ~ f first 0.0
    ~ m . a motions { ~ t . m times { = first ( f_min first t ) } }
    : ~ ( Vec f ) last_times ( vec_new [f] )
    : ~ i last_input -1
    : i count ( vec_len [Motion] . a motions )
    : ~ i k 0
    // of two motions of one thing the last is the one that shows
    : ( Vec i ) shows ( vec_zeroed [i] * 4 nn )
    ~ m . a motions {
        ? & >= . m node 0 < . m node nn { ( vec_put [i] shows + * 4 . m node ?? . m what { Place → 0 Turn → 1 Size → 2 Shape → 3 } k ) } {}
        = k + k 1
    }
    = k 0
    ~ < k count {
        : Motion m ( vec_at [Motion] . a motions k )
        : i what ?? . m what { Place → 0 Turn → 1 Size → 2 Shape → 3 }
        : ~ b good & & >= . m node 0 < . m node nn > ( vec_len [f] . m times ) 0
        : ~ i wide ? == what 1 4 3
        ? & good == what 3 {
            : SceneNode n ( vec_at [SceneNode] . sc nodes . m node )
            = wide ( node_targets sc n )
            ? | == wide 0 > 0 ?? ( vec_get [i] mesh_no . n mesh ) { T x → x F → -1 } { = good F } {}
        } {}
        ? good { = good == k ( vec_at [i] shows + * 4 . m node what ) } {}
        : i per ?? . m how { Cubic → 3 _ → 1 }
        : i keys ( vec_len [f] . m times )
        ? & good != ( vec_len [f] . m values ) * * keys per wide {
            ( __no w `an animation whose keys and values do not match` )
            = good F
        } {}
        ? good {
            ? & >= last_input 0 ( vec_eq [f] last_times . m times \ f x f y → b { ^ == x y } ) {} {
                = last_times ( vec_clone [f] . m times )
                = last_input ( __floats w ( __keys . m times first ) 1 0 T )
            }
            : ( Vec f32 ) v ( vec_with_cap [f32] ( vec_len [f] . m values ) )
            ~ x . m values { ( vec_push [f32] v # f32 x ) }
            ? == what 1 { ( __unit_turns v per ) } {}
            : i output ( __floats w v ? == what 3 1 wide 0 F )
            : i sampler ( __next samplers )
            ( string_push_char . samplers text 123 )
            ( __ki . samplers text `input` last_input )
            ( string_push_str . samplers text ?? . m how { Step → `,"interpolation":"STEP"` Linear → `,"interpolation":"LINEAR"` Cubic → `,"interpolation":"CUBICSPLINE"` } )
            ( __ki . samplers text `output` output )
            ( string_push_char . samplers text 125 )
            : i _c ( __next channels )
            ( string_push_str . channels text `{"sampler":` ) ( string_push_int . channels text sampler )
            ( string_push_str . channels text `,"target":{"node":` ) ( string_push_int . channels text . m node )
            ( string_push_str . channels text ? == what 0 `,"path":"translation"}}` ? == what 1 `,"path":"rotation"}}` ? == what 2 `,"path":"scale"}}` `,"path":"weights"}}` )
            : i other ? == what 3 ( vec_at [i] twin . m node ) -1
            ? >= other 0 {
                : i _t ( __next channels )
                ( string_push_str . channels text `{"sampler":` ) ( string_push_int . channels text sampler )
                ( string_push_str . channels text `,"target":{"node":` ) ( string_push_int . channels text other )
                ( string_push_str . channels text `,"path":"weights"}}` )
            } {}
        } {}
        = k + k 1
    }
    ? == . channels n 0 { ^ } {}
    : i _a ( __next anims )
    ( string_push_char . anims text 123 )
    ( __ks . anims text `name` . a name )
    ( __klist . anims text `channels` channels )
    ( __klist . anims text `samplers` samplers )
    ( string_push_char . anims text 125 )
}

@ __unit_turns ( Vec f32 ) v i per → v {
    : i n / ( vec_len [f32] v ) * 4 per
    : ~ i k 0
    ~ < k n {
        : i at * 4 + * k per ? == per 3 1 0
        : Quat q @ Quat { # f ( vec_at [f32] v at ) # f ( vec_at [f32] v + at 1 ) # f ( vec_at [f32] v + at 2 ) # f ( vec_at [f32] v + at 3 ) }
        : f l ( quat_dot q q )
        ? & > l 0.999999 < l 1.000001 {} {
            : Quat r ( quat_unit q )
            ( vec_put [f32] v at # f32 . r x ) ( vec_put [f32] v + at 1 # f32 . r y ) ( vec_put [f32] v + at 2 # f32 . r z ) ( vec_put [f32] v + at 3 # f32 . r w )
        }
        = k + k 1
    }
}

// ── files ──

// The scene as JSON and one buffer, which the JSON calls `name` (nothing: it is
// the binary chunk of the same file).
@ gltf_pair Scene sc s name → !GltfPair String {
    : String wrong ( scene_problem sc )
    ? > ( string_len wrong ) 0 { ^ @ !GltfPair String { F ( model_error `glTF` ( string_data wrong ) ) } } {}
    : ~ Gw w @ Gw { ( vec_new [u] ) ( __list ) ( __list ) ( string_new ) ( string_new ) }
    : ~ String js ( string_new )
    ? ( __has_panels sc ) { = js ( __json ( _with_panels sc ) name w ) } { = js ( __json sc name w ) }
    ? > ( string_len . w why ) 0 { ^ @ !GltfPair String { F ( model_error `glTF` ( string_data . w why ) ) } } {}
    ~ != 0 % ( vec_len [u] . w bin ) 4 { ( vec_push [u] . w bin # u 0 ) }
    ^ @ !GltfPair String { T @ GltfPair { js . w bin } }
}

// What a GLB has before its binary data.
@ _glb_front GltfPair p → ( Vec u ) {
    : i pad % - 4 % ( string_len . p json ) 4 4
    : i jlen + ( string_len . p json ) pad
    : i blen ( vec_len [u] . p bin )
    : ( Vec u ) out ( vec_with_cap [u] + 28 jlen )
    ( bytes_push_u32_le out # u32 0x46546C67 )
    ( bytes_push_u32_le out # u32 2 )
    ( bytes_push_u32_le out # u32 + + 20 jlen ? > blen 0 + 8 blen 0 )
    ( bytes_push_u32_le out # u32 jlen )
    ( bytes_push_u32_le out # u32 0x4E4F534A )
    ( bytes_extend_slice out ( string_bytes . p json ) )
    : ~ i k 0
    ~ < k pad { ( vec_push [u] out # u 32 ) = k + k 1 }
    ? > blen 0 { ( bytes_push_u32_le out # u32 blen ) ( bytes_push_u32_le out # u32 0x004E4942 ) } {}
    ^ out
}

@ gltf_glb Scene sc → !( Vec u ) String {
    ?? ( gltf_pair sc `` ) {
        T p → {
            : ( Vec u ) out ( _glb_front p )
            ? > + ( vec_len [u] out ) ( vec_len [u] . p bin ) 4294967295 { ^ @ !( Vec u ) String { F ( model_error `glTF` `more than a GLB holds (4 GB)` ) } } {}
            ( vec_extend [u] out . p bin )
            ^ @ !( Vec u ) String { T out }
        }
        F e → { ^ @ !( Vec u ) String { F e } }
    }
}
