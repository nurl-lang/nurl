// model3d/gltf_read.nu — a glTF 2.0 or GLB file as a scene.
//
//   ( gltf_read bytes around ) → ! Scene String
//
// Everything keeps the number it has in the file: mesh k is mesh k, node k is
// node k. Nodes outside the file's own scene are there and hidden.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/dict.nu`
$ `stdlib/std/float.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/image/src/image.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `files.nu`
$ `textscan.nu`
$ `gltf_doc.nu`
$ `gltf_draco.nu`
$ `gltf_gloss.nu`

@ gltf_read ( Slice u ) bytes Around around → !Scene String {
    : ~ GlTrouble e ( _gl_trouble )
    ?? ( _gl_open bytes around e ) {
        T g → {
            : ~ Scene sc ( scene_new `` )
            ( __scene g sc e )
            ? ( _gl_bad e ) {} { ^ @ !Scene String { T sc } }
        }
        F → {}
    }
    ^ @ !Scene String { F ( model_error `glTF` ( string_data . e why ) ) }
}

@ __scene Gltf g inout Scene sc inout GlTrouble e → v {
    : JsonAt root ( json_doc_root . g d )
    : GlPics pics ( __materials g root sc e )
    ( __meshes g root sc e )
    ? ( _gl_bad e ) { ^ } {}
    ( __cameras g root sc )
    ( __lights g root sc )
    ( __nodes g root sc e )
    ? ( _gl_bad e ) { ^ } {}
    ( __skins g root sc e )
    ( __anims g root sc e )
    ? ( _gl_bad e ) { ^ } {}
    ( __check_links sc e )
}

// ── numbers ──

@ __v3 JsonDoc d JsonAt v s key f or → V3 {
    : ( Vec f ) a ( _gl_nums d v key 3 or )
    ^ @ V3 { ( vec_at [f] a 0 ) ( vec_at [f] a 1 ) ( vec_at [f] a 2 ) }
}

// ── textures and materials ──

// The scene's textures made so far: `made` has, for the file's texture t, the
// scene's number of it read as colours (2 t) and as numbers (2 t + 1); -1: not
// asked for yet, -2: there is no picture. Textures of one picture, read the same
// way, are one: `known` has them by picture and way, and by picture alone the
// first that was made of it.
: GlPics { ( Vec JsonAt ) texs ( Vec JsonAt ) images ( Vec JsonAt ) samplers ( Vec i ) made ( Dict i ) known }

@ __image_bytes Gltf g JsonAt im inout GlTrouble e → ?( Vec u ) {
    ?? ( _gl_get . g d im `uri` ) {
        T uri → {
            : ( Slice u ) name ( json_doc_str . g d uri )
            ?? ( _gl_uri . g around name ) {
                T v → {
                    ? ( _tx_is name 0 `data:` ) {} { ( _gl_give_picture e ( slice_from_vec [u] v ) ) }
                    ^ @ ?( Vec u ) { T v }
                }
                F → { ^ @ ?( Vec u ) { F } }
            }
        }
        F → {}
    }
    : i view ( _gl_int . g d im `bufferView` -1 )
    ? < view 0 { ^ @ ?( Vec u ) { F } } {}
    : ( Slice u ) b ( _gl_view_bytes g view e )
    ? ( _gl_bad e ) { ^ @ ?( Vec u ) { F } } {}
    // bounded: asked for by whoever reads it (`_gl_take_pixels`), and one at a time
    ^ @ ?( Vec u ) { T ( slice_to_vec [u] b ) }
}

@ __file_name ( Slice u ) uri → String {
    ? ( _tx_is uri 0 `data:` ) { ^ ( string_new ) } {}
    : ~ i from 0
    : ~ i k 0
    ~ < k ( slice_len [u] uri ) { ? == ( slice_byte uri k ) 47 { = from + k 1 } {} = k + k 1 }
    // bounded: one name, for a picture that is new
    ^ ( _tx_name ( slice_window [u] uri from - ( slice_len [u] uri ) from ) )
}

// The scene's number of the file's texture t. A picture that cannot be had, or
// is of a kind the image package does not read, leaves a texture of that name
// with no pixels, and nothing that refers to it.
@ __texture Gltf g GlPics p i t b srgb inout Scene sc inout GlTrouble e → i {
    ? | < t 0 >= t ( vec_len [JsonAt] . p texs ) {
        ( _gl_fail_at e `texture` t `it is not there` )
        ^ -1
    } {}
    : i slot + * 2 t ? srgb 0 1
    : i had ( vec_at [i] . p made slot )
    ? != had -1 { ^ ? < had 0 -1 had } {}
    : JsonAt x ( vec_at [JsonAt] . p texs t )
    : JsonAt im ( _gl_nth . p images ( _gl_int . g d x `source` -1 ) )
    : ~ String name ( _gl_name . g d x )
    ? == 0 ( string_len name ) { = name ( _gl_name . g d im ) } {}
    : JsonAt sa ( _gl_nth . p samplers ( _gl_int . g d x `sampler` -1 ) )
    ( _gl_visit e im ) ( _gl_visit e sa )
    ? ( _gl_bad e ) { ^ -1 } {}
    : i across ( _gl_int . g d sa `wrapS` 10497 )
    : i down ( _gl_int . g d sa `wrapT` 10497 )
    : b nearest == ( _gl_int . g d sa `magFilter` 9729 ) 9728
    // the picture, by the view it is in, else by its number
    : i source ( _gl_int . g d x `source` -1 )
    : i view ? ( _gl_has . g d im `uri` ) -1 ( _gl_int . g d im `bufferView` -1 )
    : ~ String key ( string_from ? >= view 0 `view ` ? & >= source 0 < source ( vec_len [JsonAt] . p images ) `image ` `texture ` )
    ( string_push_int key ? >= view 0 view ? & >= source 0 < source ( vec_len [JsonAt] . p images ) source t )
    // bounded: a key of some twenty letters
    : ~ String way ( string_clone key )
    ( string_push_str way ? srgb ` c ` ` n ` ) ( string_push_int way across ) ( string_push_char way 32 ) ( string_push_int way down ) ( string_push_str way ? nearest ` near` `` )
    ?? ( dict_get [i] . p known ( string_data way ) ) {
        T n → { ( vec_put [i] . p made slot n ) ^ ? < n 0 -1 n }
        F → {}
    }
    : ~ Image pic ( image_new 0 0 4 )
    ?? ( dict_get [i] . p known ( string_data key ) ) {
        T n → {
            // (the same picture, read another way)
            ? >= n 0 {
                : Image o . ( vec_at [Texture] . sc textures n ) img
                // bounded: _gl_take_pixels has just asked for it
                ? ( _gl_take_pixels e ( _image_bytes o ) ) { = pic ( image_clone o ) } {}
            } {}
        }
        F → {
            ?? ( __image_bytes g im e ) {
                T v → {
                    ? ( _gl_take_pixels e ( vec_len [u] v ) ) {
                        ?? ( image_decode v ) { T o → { ? ( _gl_take_pixels e ( _image_bytes o ) ) { = pic o } {} } F → {} }
                    } {}
                }
                F → {}
            }
        }
    }
    : b there > . pic width 0
    ? == 0 ( string_len name ) { = name ( __file_name ( json_doc_str . g d ( _gl_at . g d im `uri` ) ) ) } {}
    : ~ Texture out ( texture_new ( string_data name ) pic srgb )
    = . out wrap_u ( __wrap across )
    = . out wrap_v ( __wrap down )
    = . out nearest nearest
    : i n ( scene_texture sc out )
    ( vec_put [i] . p made slot ? there n -2 )
    : b _w ( dict_set [i] . p known ( string_data way ) ? there n -2 )
    ? ( dict_has [i] . p known ( string_data key ) ) {} { : b _k ( dict_set [i] . p known ( string_data key ) ? there n -2 ) }
    ^ ? there n -1
}

@ __wrap i code → Wrap {
    ? == code 33071 { ^ @ Wrap { Clamp } } {}
    ? == code 33648 { ^ @ Wrap { Mirror } } {}
    ^ @ Wrap { Repeat }
}

// The texture under `key` and how it lies.
@ __tex_ref Gltf g GlPics p JsonAt at s key b srgb inout Scene sc inout GlTrouble e → TexRef {
    : ~ TexRef r ( tex_none )
    ?? ( _gl_get . g d at key ) {
        T x → {
            = . r tex ( __texture g p ( _gl_int . g d x `index` -1 ) srgb sc e )
            : ~ i set ( _gl_int . g d x `texCoord` 0 )
            ?? ( _gl_ext . g d x `KHR_texture_transform` ) {
                T t → {
                    : ( Vec f ) off ( _gl_nums . g d t `offset` 2 0.0 )
                    : ( Vec f ) size ( _gl_nums . g d t `scale` 2 1.0 )
                    = . r ou ( vec_at [f] off 0 )
                    = . r ov ( vec_at [f] off 1 )
                    = . r su ( vec_at [f] size 0 )
                    = . r sv ( vec_at [f] size 1 )
                    = . r rot ( _gl_num . g d t `rotation` 0.0 )
                    = set ( _gl_int . g d t `texCoord` set )
                }
                F → {}
            }
            = . r set ? > set 0 1 0
        }
        F → {}
    }
    ^ r
}

// The set of coordinates past the first that a material reads: 1 where it
// reads none.
@ __second_set Gltf g JsonAt m → i {
    : ~ i most 1
    : JsonAt pbr ( _gl_at . g d m `pbrMetallicRoughness` )
    = most ( __set_of g pbr `baseColorTexture` most )
    = most ( __set_of g pbr `metallicRoughnessTexture` most )
    = most ( __set_of g m `normalTexture` most )
    = most ( __set_of g m `occlusionTexture` most )
    ?? ( _gl_ext . g d m `KHR_materials_transmission` ) { T q → { = most ( __set_of g q `transmissionTexture` most ) } F → {} }
    ?? ( _gl_ext . g d m `KHR_materials_pbrSpecularGlossiness` ) {
        T q → { = most ( __set_of g q `diffuseTexture` most ) = most ( __set_of g q `specularGlossinessTexture` most ) }
        F → {}
    }
    ^ ( __set_of g m `emissiveTexture` most )
}

@ __set_of Gltf g JsonAt at s key i most → i {
    : JsonAt x ( _gl_at . g d at key )
    : ~ i set ( _gl_int . g d x `texCoord` 0 )
    ?? ( _gl_ext . g d x `KHR_texture_transform` ) { T t → { = set ( _gl_int . g d t `texCoord` set ) } F → {} }
    ^ ? > set most set most
}

@ __materials Gltf g JsonAt root inout Scene sc inout GlTrouble e → GlPics {
    : ( Vec JsonAt ) texs ( _gl_list . g d root `textures` )
    : ~ ( Vec i ) made ( vec_new [i] )
    : ~ i k 0
    ~ < k * 2 ( vec_len [JsonAt] texs ) { ( vec_push [i] made -1 ) = k + k 1 }
    : GlPics p @ GlPics { texs ( _gl_list . g d root `images` ) ( _gl_list . g d root `samplers` ) made ( dict_new [i] ) }
    : ( Vec JsonAt ) all_materials ( _gl_list . g d root `materials` )
    ~ x all_materials {
        : Material m ( __material g p x sc e )
        : i _k ( scene_material sc m )
        ? ( _gl_bad e ) { ^ p } {}
    }
    ^ p
}

@ __material Gltf g GlPics p JsonAt x inout Scene sc inout GlTrouble e → Material {
    : JsonDoc d . g d
    : String name ( _gl_name d x )
    : JsonAt pbr ( _gl_at d x `pbrMetallicRoughness` )
    : ( Vec f ) base ( _gl_nums d pbr `baseColorFactor` 4 1.0 )
    : ~ Material m ( material_new ( string_data name ) @ V3 { ( vec_at [f] base 0 ) ( vec_at [f] base 1 ) ( vec_at [f] base 2 ) } ( _gl_num d pbr `metallicFactor` 1.0 ) ( _gl_num d pbr `roughnessFactor` 1.0 ) )
    = . m alpha ( vec_at [f] base 3 )
    = . m base_tex ( __tex_ref g p pbr `baseColorTexture` T sc e )
    = . m mr_tex ( __tex_ref g p pbr `metallicRoughnessTexture` F sc e )
    = . m nrm_tex ( __tex_ref g p x `normalTexture` F sc e )
    = . m nrm_scale ( _gl_num d ( _gl_at d x `normalTexture` ) `scale` 1.0 )
    = . m occ_tex ( __tex_ref g p x `occlusionTexture` F sc e )
    = . m emit ( __v3 d x `emissiveFactor` 0.0 )
    = . m emit_tex ( __tex_ref g p x `emissiveTexture` T sc e )
    : ( Slice u ) mode ( json_doc_str d ( _gl_at d x `alphaMode` ) )
    ? ( _tx_eq mode `MASK` ) { = . m mode @ AlphaMode { Mask } } {}
    ? ( _tx_eq mode `BLEND` ) { = . m mode @ AlphaMode { Blend } } {}
    = . m cutoff ( _gl_num d x `alphaCutoff` 0.5 )
    = . m two_sided ( _gl_flag d x `doubleSided` F )
    ?? ( _gl_ext d x `KHR_materials_emissive_strength` ) { T q → { = . m emit ( v3_scale . m emit ( _gl_num d q `emissiveStrength` 1.0 ) ) } F → {} }
    ?? ( _gl_ext d x `KHR_materials_ior` ) { T q → { = . m ior ( _gl_num d q `ior` 1.5 ) } F → {} }
    ?? ( _gl_ext d x `KHR_materials_specular` ) {
        T q → { = . m spec ( _gl_num d q `specularFactor` 1.0 ) = . m spec_tint ( __v3 d q `specularColorFactor` 1.0 ) }
        F → {}
    }
    ?? ( _gl_ext d x `KHR_materials_transmission` ) {
        T q → {
            = . m transmit ( _gl_num d q `transmissionFactor` 0.0 )
            = . m transmit_tex ( __tex_ref g p q `transmissionTexture` F sc e )
        }
        F → {}
    }
    ?? ( _gl_ext d x `KHR_materials_diffuse_transmission` ) {
        T q → {
            = . m through ( _gl_num d q `diffuseTransmissionFactor` 0.0 )
            = . m through_tint ( __v3 d q `diffuseTransmissionColorFactor` 1.0 )
        }
        F → {}
    }
    : b lets | > . m transmit 0.0 > . m through 0.0
    = . m thin lets
    ?? ( _gl_ext d x `KHR_materials_volume` ) {
        T q → {
            = . m thin & lets <= ( _gl_num d q `thicknessFactor` 0.0 ) 0.0
            : f dist ( _gl_num d q `attenuationDistance` 0.0 )
            ? > dist 0.0 {
                : V3 c ( __v3 d q `attenuationColor` 1.0 )
                = . m absorb @ V3 { ( __absorbs . c x dist ) ( __absorbs . c y dist ) ( __absorbs . c z dist ) }
            } {}
        }
        F → {}
    }
    ?? ( _gl_ext d x `KHR_materials_clearcoat` ) {
        T q → { = . m coat ( _gl_num d q `clearcoatFactor` 0.0 ) = . m coat_rough ( _gl_num d q `clearcoatRoughnessFactor` 0.0 ) }
        F → {}
    }
    ?? ( _gl_ext d x `KHR_materials_sheen` ) {
        T q → { = . m sheen ( __v3 d q `sheenColorFactor` 0.0 ) = . m sheen_rough ( _gl_num d q `sheenRoughnessFactor` 0.0 ) }
        F → {}
    }
    ?? ( _gl_ext d x `KHR_materials_anisotropy` ) {
        // (a turn of the direction is kept as far as along and across go)
        T q → { = . m aniso * ( _gl_num d q `anisotropyStrength` 0.0 ) ( float_cos * 2.0 ( _gl_num d q `anisotropyRotation` 0.0 ) ) }
        F → {}
    }
    ? ( _gl_has d ( _gl_at d x `extensions` ) `KHR_materials_unlit` ) { = . m unlit T } {}
    ?? ( _gl_ext d x `KHR_materials_pbrSpecularGlossiness` ) {
        T q → {
            : ( Vec f ) diffuse ( _gl_nums d q `diffuseFactor` 4 1.0 )
            : TexRef dt ( __tex_ref g p q `diffuseTexture` T sc e )
            : TexRef st ( __tex_ref g p q `specularGlossinessTexture` T sc e )
            ? ( _gl_bad e ) { ^ m } {}
            ( _gl_gloss m sc diffuse ( __v3 d q `specularFactor` 1.0 ) ( _gl_num d q `glossinessFactor` 1.0 ) dt st e )
        }
        F → {}
    }
    ^ m
}

@ __absorbs f c f dist → f { ^ ? >= c 1.0 0.0 / - 0.0 ( float_log ( f_max 1.0e-9 c ) ) dist }

// ── meshes ──

@ __meshes Gltf g JsonAt root inout Scene sc inout GlTrouble e → v {
    : JsonDoc d . g d
    : ( Vec JsonAt ) mats ( _gl_list d root `materials` )
    // (each looked through once, however many primitives wear it)
    // bounded: as many as the file has materials
    : ( Vec i ) seconds ( vec_with_cap [i] ( vec_len [JsonAt] mats ) )
    ~ x mats { ( vec_push [i] seconds ( __second_set g x ) ) }
    // how many primitives use an accessor's vertices
    // bounded: as many as the file has accessors
    : ( Vec i ) uses ( vec_zeroed [i] ( vec_len [JsonAt] . g accs ) )
    : ( Vec JsonAt ) all ( _gl_list d root `meshes` )
    ~ x all {
        : ( Vec JsonAt ) all_primitives ( _gl_list d x `primitives` )
        ~ pr all_primitives {
            : i a ( _gl_int d ( _gl_at d pr `attributes` ) `POSITION` -1 )
            ? & >= a 0 < a ( vec_len [i] uses ) { ( vec_put [i] uses a + 1 ( vec_at [i] uses a ) ) } {}
        }
    }
    : ~ i k 0
    ~ x all {
        : String name ( _gl_name d x )
        : ~ Mesh m ( mesh_new ( string_data name ) )
        : ( Vec JsonAt ) all_weights ( _gl_list d x `weights` )
        ~ w all_weights { ( vec_push [f] . m weights ( _gl_f d w 0.0 ) ) }
        : ( Vec JsonAt ) names ( _gl_list d ( _gl_at d x `extras` ) `targetNames` )
        : ~ i targets -1
        : ( Vec JsonAt ) all_primitives ( _gl_list d x `primitives` )
        ~ pr all_primitives {
            : i mode ( _gl_int d pr `mode` 4 )
            ? | < mode 0 > mode 6 { ( _gl_fail_at e `mesh` k `a kind of primitive that there is not` ) } {}
            // (lines have no place in a scene)
            ? | == mode 0 >= mode 4 {
                : i mat ( _gl_int d pr `material` -1 )
                ? >= mat ( vec_len [JsonAt] mats ) { ( _gl_fail_at e `mesh` k `its material is not there` ) ^ } {}
                : ~ Part p ( __part g pr mode ? >= mat 0 ( vec_at [i] seconds mat ) 1 uses names e )
                ? ( _gl_bad e ) { ( string_push_str . e why ` (in mesh ` ) ( string_push_int . e why k ) ( string_push_str . e why `)` ) ^ } {}
                = . p material mat
                ? > ( part_vertices p ) 0 { ( vec_push [Part] . m parts p ) } {}
            } {}
            ? ( _gl_bad e ) { ^ } {}
        }
        : i _n ( scene_mesh sc m )
        = k + k 1
    }
}

// An attribute: one that Draco packed, or an accessor. Empty where there is
// none; `count` vertices of `comps` numbers each, or a failure.
@ __attribute Gltf g JsonAt attrs Draco dr s key i want i count inout GlTrouble e → ( Vec f32 ) {
    : ( Vec f32 ) none ( vec_new [f32] )
    : i k ( _gl_int . g d attrs key -1 )
    ? < k 0 { ^ none } {}
    : GlAcc a ( _gl_acc g k e )
    ? ( _gl_bad e ) { ^ none } {}
    ? | != . a count count & != . a comps want ! & == want 4 == . a comps 3 { ( _gl_fail_at e `accessor` k `not one for every vertex, or not of the size it should have` ) ^ none } {}
    ?? ( _draco_floats dr key . a comps . a kind . a norm ) {
        T v → {
            ? != ( vec_len [f32] v ) * count . a comps { ( _gl_fail_at e `accessor` k `not what Draco unpacks to` ) ^ none } {}
            ^ v
        }
        F → {}
    }
    ^ ( _gl_floats g a e )
}

@ __joints Gltf g JsonAt attrs Draco dr s key i count inout GlTrouble e → ( Vec u32 ) {
    : ( Vec u32 ) none ( vec_new [u32] )
    : i k ( _gl_int . g d attrs key -1 )
    ? < k 0 { ^ none } {}
    : GlAcc a ( _gl_acc g k e )
    ? ( _gl_bad e ) { ^ none } {}
    ? | != . a count count != . a comps 4 { ( _gl_fail_at e `accessor` k `not four joints for every vertex` ) ^ none } {}
    ?? ( _draco_ints dr key 4 ) {
        T v → {
            ? != ( vec_len [u32] v ) * count 4 { ( _gl_fail_at e `accessor` k `not what Draco unpacks to` ) ^ none } {}
            ^ v
        }
        F → {}
    }
    ^ ( _gl_ints g a e )
}

@ __part Gltf g JsonAt pr i mode i second ( Vec i ) uses ( Vec JsonAt ) names inout GlTrouble e → Part {
    : JsonDoc d . g d
    : ~ Part p ( part_new -1 )
    : JsonAt attrs ( _gl_at d pr `attributes` )
    : i kpos ( _gl_int d attrs `POSITION` -1 )
    ? < kpos 0 { ^ p } {}
    : GlAcc apos ( _gl_acc g kpos e )
    ? ( _gl_bad e ) { ^ p } {}
    ? != . apos comps 3 { ( _gl_fail_at e `accessor` kpos `positions are three numbers each` ) ^ p } {}
    : i n . apos count
    : ~ Draco dr ( _draco_none )
    ?? ( _gl_ext d pr `KHR_draco_mesh_compression` ) {
        T x → {
            : ( Slice u ) packed ( _gl_view_bytes g ( _gl_int d x `bufferView` -1 ) e )
            ? ( _gl_bad e ) { ^ p } {}
            = dr ( _draco_unpack packed d ( _gl_at d x `attributes` ) * 4 . . e budget left )
            ? != 0 ( nurl_str_len . dr why ) { ( _gl_fail e . dr why ) ^ p } {}
            // (Draco packs better than others: what it unfolds to counts a quarter)
            ? ( _gl_take e / ( _draco_bytes dr ) 4 ) {} { ^ p }
        }
        F → {}
    }
    = . p pos ( __attribute g attrs dr `POSITION` 3 n e )
    = . p nrm ( __attribute g attrs dr `NORMAL` 3 n e )
    = . p tan ( __attribute g attrs dr `TANGENT` 4 n e )
    ? & > n 0 != ( vec_len [f32] . p tan ) * 4 n { ( vec_clear [f32] . p tan ) } {}
    = . p uv ( __attribute g attrs dr `TEXCOORD_0` 2 n e )
    : ~ String key ( string_from `TEXCOORD_` )
    ( string_push_int key second )
    = . p uv1 ( __attribute g attrs dr ( string_data key ) 2 n e )
    = . p col ( __colours ( __attribute g attrs dr `COLOR_0` 4 n e ) n )
    ( __influences g attrs dr n p e )
    ? ( _gl_bad e ) { ^ p } {}
    // triangles
    : i kidx ( _gl_int d pr `indices` -1 )
    : ~ ( Vec u32 ) ix ( vec_new [u32] )
    : ~ b listed F
    ?? ( _draco_triangles dr ) {
        T v → { = ix v = listed T }
        F → {
            ? >= kidx 0 {
                : GlAcc a ( _gl_acc g kidx e )
                ? ( _gl_bad e ) { ^ p } {}
                ? | != . a comps 1 & & != . a kind 5121 != . a kind 5123 != . a kind 5125 { ( _gl_fail_at e `accessor` kidx `not vertex numbers` ) ^ p } {}
                = ix ( _gl_ints g a e )
                = listed T
            } {}
        }
    }
    ? ( _gl_bad e ) { ^ p } {}
    ? & listed ! ( _all_below ix n ) { ( _gl_fail e `a triangle names a vertex that is not there` ) ^ p } {}
    ( __targets g pr n names p e )
    ? ( _gl_bad e ) { ^ p } {}
    ? == mode 0 {
        ? listed {
            ? ( _gl_take e * ( __vertex_bytes p ) ( vec_len [u32] ix ) ) {} { ^ p }
            ^ ( _part_pick p ix )
        } {}
        ^ p
    } {}
    ? ! listed {
        = ix ( __iota ( _gl_u32s e n ) )
        ? ( _gl_bad e ) { ^ p } {}
    } {}
    ? == mode 4 {
        ? != 0 % ( vec_len [u32] ix ) 3 { : b _t ( vec_truncate [u32] ix * 3 / ( vec_len [u32] ix ) 3 ) } {}
    } {
        ? ! ( _gl_take e * 12 ( vec_len [u32] ix ) ) { ^ p } {}
        = ix ( __unroll ix == mode 5 )
    }
    // (without triangles it would be a cloud of points, which it is not)
    ? == 0 ( vec_len [u32] ix ) { ^ ( part_new -1 ) } {}
    = . p idx ix
    // of vertices that several primitives share, the ones this one uses
    ? & listed > ( vec_at [i] uses kpos ) 1 { ^ ( _part_used p ) } {}
    ^ p
}

// 0, 1, 2, … in v.
@ __iota sink ( Vec u32 ) v → ( Vec u32 ) {
    : i n ( vec_len [u32] v )
    : ( Slice u32 ) o ( slice_from_vec [u32] v )
    : ~ i k 0
    ~ < k n { ( slice_put [u32] o k # u32 k ) = k + k 1 }
    ^ v
}

simd @ __most ( Slice u32 ) v → i {
    : i n ( slice_len [u32] v )
    : ~ u32 m # u32 0
    : ~ i k 0
    ~ < k n { : u32 x ( slice_at [u32] v k ) = m ? > x m x m = k + k 1 }
    ^ # i m
}

@ _all_below ( Vec u32 ) v i n → b { ^ | == 0 ( vec_len [u32] v ) < ( __most ( slice_from_vec [u32] v ) ) n }

// A strip or a fan as triangles; those with two corners in one place are only
// turns of the strip.
@ __unroll ( Vec u32 ) ix b strip → ( Vec u32 ) {
    : ( Slice u32 ) v ( slice_from_vec [u32] ix )
    : i n ( slice_len [u32] v )
    // bounded: its caller has asked for three numbers for each of ix
    : ( Vec u32 ) out ( vec_with_cap [u32] ? > n 2 * 3 - n 2 0 )
    : ~ i k 2
    ~ < k n {
        : u32 a ( slice_at [u32] v ? strip - k 2 0 )
        : u32 b2 ( slice_at [u32] v - k 1 )
        : u32 c ( slice_at [u32] v k )
        ? | | == a b2 == b2 c == a c {} {
            : b odd & strip == & k 1 1
            ( vec_push [u32] out a )
            ( vec_push [u32] out ? odd c b2 )
            ( vec_push [u32] out ? odd b2 c )
        }
        = k + k 1
    }
    ^ out
}

// r g b as r g b 1.
@ __colours sink ( Vec f32 ) v i n → ( Vec f32 ) {
    ? | == n 0 != ( vec_len [f32] v ) * 3 n { ^ v } {}
    // bounded: a third more than v, which was asked for and goes
    : ( Vec f32 ) out ( vec_zeroed [f32] * 4 n )
    : ( Slice f32 ) from ( slice_from_vec [f32] v )
    : ( Slice f32 ) to ( slice_from_vec [f32] out )
    : ~ i k 0
    ~ < k n {
        ( slice_put [f32] to * 4 k ( slice_at [f32] from * 3 k ) )
        ( slice_put [f32] to + * 4 k 1 ( slice_at [f32] from + * 3 k 1 ) )
        ( slice_put [f32] to + * 4 k 2 ( slice_at [f32] from + * 3 k 2 ) )
        ( slice_put [f32] to + * 4 k 3 # f32 1.0 )
        = k + k 1
    }
    ^ out
}

// Four joints a vertex; of eight, the four that weigh most, made to weigh as
// much as all did.
@ __influences Gltf g JsonAt attrs Draco dr i n inout Part p inout GlTrouble e → v {
    : ( Vec u32 ) j0 ( __joints g attrs dr `JOINTS_0` n e )
    : ( Vec f32 ) w0 ( __attribute g attrs dr `WEIGHTS_0` 4 n e )
    ? | ( _gl_bad e ) | == 0 ( vec_len [u32] j0 ) != ( vec_len [f32] w0 ) ( vec_len [u32] j0 ) { ^ } {}
    : ( Vec u32 ) j1 ( __joints g attrs dr `JOINTS_1` n e )
    : ( Vec f32 ) w1 ( __attribute g attrs dr `WEIGHTS_1` 4 n e )
    ? ( _gl_bad e ) { ^ } {}
    : b more & > ( vec_len [u32] j1 ) 0 == ( vec_len [f32] w1 ) ( vec_len [u32] j1 )
    // bounded: as many as j0, which was asked for and goes
    : ( Vec i32 ) out ( vec_zeroed [i32] * 4 n )
    : ~ i k 0
    ~ < k * 4 n { ( vec_put [i32] out k # i32 # i ( vec_at [u32] j0 k ) ) = k + k 1 }
    ? more {
        : ~ i v 0
        ~ < v n {
            : ~ f sum 0.0
            : ~ i q 0
            ~ < q 4 { = sum + sum + # f ( vec_at [f32] w0 + * 4 v q ) # f ( vec_at [f32] w1 + * 4 v q ) = q + q 1 }
            = q 0
            ~ < q 4 {
                : f x # f ( vec_at [f32] w1 + * 4 v q )
                : ~ i low 0
                : ~ i r 1
                ~ < r 4 { ? < # f ( vec_at [f32] w0 + * 4 v r ) # f ( vec_at [f32] w0 + * 4 v low ) { = low r } {} = r + r 1 }
                ? > x # f ( vec_at [f32] w0 + * 4 v low ) {
                    ( vec_put [f32] w0 + * 4 v low # f32 x )
                    ( vec_put [i32] out + * 4 v low # i32 # i ( vec_at [u32] j1 + * 4 v q ) )
                } {}
                = q + q 1
            }
            : ~ f kept 0.0
            = q 0
            ~ < q 4 { = kept + kept # f ( vec_at [f32] w0 + * 4 v q ) = q + q 1 }
            ? & > kept 0.0 != kept sum {
                = q 0
                ~ < q 4 { ( vec_put [f32] w0 + * 4 v q # f32 * # f ( vec_at [f32] w0 + * 4 v q ) / sum kept ) = q + q 1 }
            } {}
            = v + v 1
        }
    } {}
    = . p joints out
    = . p weights w0
}

@ __targets Gltf g JsonAt pr i n ( Vec JsonAt ) names inout Part p inout GlTrouble e → v {
    : Draco none ( _draco_none )
    : ~ i k 0
    : ( Vec JsonAt ) all_targets ( _gl_list . g d pr `targets` )
    ~ t all_targets {
        : ( Slice u ) name ( json_doc_str . g d ( _gl_nth names k ) )
        : ~ Morph m @ Morph { ( budget_name . e budget name ) ( vec_new [f32] ) ( vec_new [f32] ) }
        = . m pos ( __attribute g t none `POSITION` 3 n e )
        = . m nrm ( __attribute g t none `NORMAL` 3 n e )
        ? ( _gl_bad e ) { ^ } {}
        // (one that moves nothing is there all the same: the weights count it)
        ? == 0 ( vec_len [f32] . m pos ) {
            = . m pos ( _gl_f32s e * 3 n )
            ? ( _gl_bad e ) { ^ } {}
        } {}
        ( vec_push [Morph] . p morphs m )
        = k + k 1
    }
}

@ __pick ( Vec f32 ) from ( Slice u32 ) which i wide → ( Vec f32 ) {
    : i n ( slice_len [u32] which )
    ? == 0 ( vec_len [f32] from ) { ^ ( vec_new [f32] ) } {}
    // bounded: its callers have asked for `which` times a vertex, or make no more than there was
    : ( Vec f32 ) out ( vec_zeroed [f32] * wide n )
    : ( Slice f32 ) a ( slice_from_vec [f32] from )
    : ( Slice f32 ) o ( slice_from_vec [f32] out )
    : ~ i k 0
    ~ < k n {
        : i at * wide # i ( slice_at [u32] which k )
        : ~ i c 0
        ~ < c wide { ( slice_put [f32] o + * wide k c ( slice_at [f32] a + at c ) ) = c + c 1 }
        = k + k 1
    }
    ^ out
}

// How many bytes a vertex of p has.
@ __vertex_bytes Part p → i {
    : i n ( part_vertices p )
    ? == n 0 { ^ 0 } {}
    : ~ i all + + + ( vec_len [f32] . p pos ) ( vec_len [f32] . p nrm ) ( vec_len [f32] . p tan ) ( vec_len [f32] . p uv )
    = all + + + + all ( vec_len [f32] . p uv1 ) ( vec_len [f32] . p col ) ( vec_len [i32] . p joints ) ( vec_len [f32] . p weights )
    ~ m . p morphs { = all + + all ( vec_len [f32] . m pos ) ( vec_len [f32] . m nrm ) }
    ^ / * 4 all n
}

// The vertices `which` of p, in that order, and no triangles.
@ _part_pick Part p ( Vec u32 ) which → Part {
    : ( Slice u32 ) w ( slice_from_vec [u32] which )
    : ~ Part q ( part_new . p material )
    = . q pos ( __pick . p pos w 3 )
    = . q nrm ( __pick . p nrm w 3 )
    = . q tan ( __pick . p tan w 4 )
    = . q uv ( __pick . p uv w 2 )
    = . q uv1 ( __pick . p uv1 w 2 )
    = . q col ( __pick . p col w 4 )
    = . q weights ( __pick . p weights w 4 )
    ? > ( vec_len [i32] . p joints ) 0 {
        ~ v which {
            : ~ i c 0
            ~ < c 4 { ( vec_push [i32] . q joints ( vec_at [i32] . p joints + * 4 # i v c ) ) = c + c 1 }
        }
    } {}
    // bounded: in the place of the part it is taken from, or asked for with its vertices
    ~ m . p morphs { ( vec_push [Morph] . q morphs @ Morph { ( string_clone . m name ) ( __pick . m pos w 3 ) ( __pick . m nrm w 3 ) } ) }
    ^ q
}

// p with only the vertices its triangles use, in the order they had.
@ _part_used sink Part p → Part {
    : i n ( part_vertices p )
    // bounded: one number for each vertex of p
    : ( Vec u32 ) to ( vec_zeroed [u32] n )
    : ( Slice u32 ) t ( slice_from_vec [u32] to )
    ~ v . p idx { ( slice_put [u32] t # i v # u32 1 ) }
    : ~ ( Vec u32 ) which ( vec_new [u32] )
    : ~ i k 0
    ~ < k n {
        ? != # i ( slice_at [u32] t k ) 0 { ( slice_put [u32] t k # u32 ( vec_len [u32] which ) ) ( vec_push [u32] which # u32 k ) } {}
        = k + k 1
    }
    ? == ( vec_len [u32] which ) n { ^ p } {}
    : ~ Part q ( _part_pick p which )
    : i ni ( vec_len [u32] . p idx )
    // bounded: as many as p has, in their place
    : ( Vec u32 ) ix ( vec_zeroed [u32] ni )
    = k 0
    ~ < k ni { ( vec_put [u32] ix k ( slice_at [u32] t # i ( vec_at [u32] . p idx k ) ) ) = k + k 1 }
    = . q idx ix
    ^ q
}

// ── cameras and lights ──

@ __cameras Gltf g JsonAt root inout Scene sc → v {
    : JsonDoc d . g d
    : ( Vec JsonAt ) all_cameras ( _gl_list d root `cameras` )
    ~ x all_cameras {
        : String name ( _gl_name d x )
        : JsonAt o ( _gl_at d x `orthographic` )
        : JsonAt p ( _gl_at d x `perspective` )
        : ~ Camera c ( camera_new ( string_data name ) ( _gl_num d p `yfov` 0.8 ) )
        ? ( _tx_eq ( json_doc_str d ( _gl_at d x `type` ) ) `orthographic` ) {
            : f h ( float_abs ( _gl_num d o `ymag` 1.0 ) )
            = . c half_height ? > h 0.0 h 1.0
            = . c aspect / ( float_abs ( _gl_num d o `xmag` h ) ) . c half_height
            = . c near ( _gl_num d o `znear` 0.0 )
            = . c far ( _gl_num d o `zfar` 0.0 )
        } {
            = . c aspect ( _gl_num d p `aspectRatio` 0.0 )
            = . c near ( _gl_num d p `znear` 0.1 )
            = . c far ( _gl_num d p `zfar` 0.0 )
        }
        : JsonAt own ( _gl_at d ( _gl_at d x `extras` ) `scene3d` )
        = . c lens ( _gl_num d own `lens` 0.0 )
        = . c focus ( _gl_num d own `focus` 10.0 )
        = . c blades ( _gl_int d own `blades` 0 )
        : i _n ( scene_camera sc c )
    }
}

@ __lights Gltf g JsonAt root inout Scene sc → v {
    : JsonDoc d . g d
    : ( Vec JsonAt ) all_lights ( _gl_list d ?? ( _gl_ext d root `KHR_lights_punctual` ) { T v → v F → ( _gl_no ) } `lights` )
    ~ x all_lights {
        : ( Slice u ) t ( json_doc_str d ( _gl_at d x `type` ) )
        : LightKind kind ? ( _tx_eq t `directional` ) @ LightKind { Sun } ? ( _tx_eq t `spot` ) @ LightKind { Spot } @ LightKind { Point }
        : String name ( _gl_name d x )
        : ~ Light l ( light_new ( string_data name ) kind ( __v3 d x `color` 1.0 ) ( _gl_num d x `intensity` 1.0 ) )
        : JsonAt sp ( _gl_at d x `spot` )
        = . l inner ( _gl_num d sp `innerConeAngle` 0.0 )
        = . l outer ( _gl_num d sp `outerConeAngle` 0.7853981633974483 )
        = . l size ( _gl_num d ( _gl_at d ( _gl_at d x `extras` ) `scene3d` ) `size` 0.0 )
        : i _n ( scene_light sc l )
    }
}

// ── nodes ──

@ __quat Quat q → Quat {
    : f l ( quat_dot q q )
    ^ ? & > l 0.999999 < l 1.000001 q ( quat_unit q )
}

@ __nodes Gltf g JsonAt root inout Scene sc inout GlTrouble e → v {
    : JsonDoc d . g d
    : ( Vec JsonAt ) all ( _gl_list d root `nodes` )
    : i n ( vec_len [JsonAt] all )
    // bounded: as many as the file has nodes
    : ( Vec i ) parent ( vec_zeroed [i] n )
    : ~ i k 0
    ~ < k n { ( vec_put [i] parent k -1 ) = k + k 1 }
    = k 0
    ~ x all {
        : ( Vec JsonAt ) all_children ( _gl_list d x `children` )
        ~ c all_children {
            : i j ( _gl_i d c -1 )
            ? | | < j 0 >= j n == j k { ( _gl_fail_at e `node` k `a child that is not there` ) ^ } {}
            ? != -1 ( vec_at [i] parent j ) { ( _gl_fail_at e `node` j `it has two parents` ) ^ } {}
            ( vec_put [i] parent j k )
        }
        = k + k 1
    }
    ? ! ( __is_forest parent ) { ( _gl_fail e `nodes that are their own ancestors` ) ^ } {}
    // what the file shows
    : ( Vec JsonAt ) scenes ( _gl_list d root `scenes` )
    // bounded: as many as the file has nodes
    : ( Vec b ) shown ( vec_zeroed [b] n )
    ? > ( vec_len [JsonAt] scenes ) 0 {
        : i which ( _gl_int d root `scene` 0 )
        ? | < which 0 >= which ( vec_len [JsonAt] scenes ) { ( _gl_fail e `the scene it shows is not there` ) ^ } {}
        : JsonAt s0 ( _gl_nth scenes which )
        = . sc name ( _gl_name d s0 )
        : ( Vec JsonAt ) all_nodes ( _gl_list d s0 `nodes` )
        ~ r all_nodes {
            : i j ( _gl_i d r -1 )
            ? | < j 0 >= j n { ( _gl_fail e `the scene has a node that is not there` ) ^ } {}
            ( vec_put [b] shown j T )
        }
    } { = k 0 ~ < k n { ( vec_put [b] shown k T ) = k + k 1 } }
    : ~ ( Vec Scatter ) crowds ( vec_new [Scatter] )
    = k 0
    ~ x all {
        : String name ( _gl_name d x )
        : ~ What w ( mesh_at ( _gl_int d x `mesh` -1 ) )
        = . w skin ( _gl_int d x `skin` -1 )
        = . w camera ( _gl_int d x `camera` -1 )
        ?? ( _gl_ext d x `KHR_lights_punctual` ) { T l → { = . w light ( _gl_int d l `light` -1 ) } F → {} }
        ? | < . w mesh -1 >= . w mesh ( vec_len [Mesh] . sc meshes ) { ( _gl_fail_at e `node` k `its mesh is not there` ) ^ } {}
        ?? ( _gl_ext d x `EXT_mesh_gpu_instancing` ) {
            T q → {
                ? >= . w mesh 0 {
                    : ~ Scatter s ( scatter_new ( string_data name ) . w mesh )
                    = . s parent k
                    ( __crowd g ( _gl_at d q `attributes` ) s e )
                    ? ( _gl_bad e ) { ^ } {}
                    : i _s ( scene_scatter sc s )
                    = . w mesh -1
                } {}
            }
            F → {}
        }
        : ~ SceneNode nd ( scene_node_new ( string_data name ) ( vec_at [i] parent k ) w )
        ?? ( _gl_get d x `matrix` ) {
            T _ → {
                : ( Vec f ) m ( _gl_nums d x `matrix` 16 0.0 )
                : Aff a @ Aff { ( __col m 0 ) ( __col m 4 ) ( __col m 8 ) ( __col m 12 ) }
                : Trs r ( aff_split a )
                = . nd m a
                = . nd trs F
                = . nd t . r t
                = . nd r . r r
                = . nd s . r s
            }
            F → {
                = . nd t ( __v3 d x `translation` 0.0 )
                = . nd s ( __v3 d x `scale` 1.0 )
                ? ( _gl_has d x `rotation` ) {
                    : ( Vec f ) q ( _gl_nums d x `rotation` 4 0.0 )
                    = . nd r ( __quat @ Quat { ( vec_at [f] q 0 ) ( vec_at [f] q 1 ) ( vec_at [f] q 2 ) ( vec_at [f] q 3 ) } )
                } {}
            }
        }
        : ( Vec JsonAt ) all_weights ( _gl_list d x `weights` )
        ~ v all_weights { ( vec_push [f] . nd weights ( _gl_f d v 0.0 ) ) }
        = . nd hidden & == -1 ( vec_at [i] parent k ) ! ( vec_at [b] shown k )
        ?? ( _gl_ext d x `KHR_node_visibility` ) { T v → { ? ( _gl_flag d v `visible` T ) {} { = . nd hidden T } } F → {} }
        : i _n ( scene_node sc nd )
        = k + k 1
    }
}

@ __col ( Vec f ) m i k → V3 { ^ @ V3 { ( vec_at [f] m k ) ( vec_at [f] m + k 1 ) ( vec_at [f] m + k 2 ) } }

// Does every chain of parents end?
@ __is_forest ( Vec i ) parent → b {
    : i n ( vec_len [i] parent )
    // bounded: as many as the file has nodes
    : ( Vec i ) seen ( vec_zeroed [i] n )
    : ~ i k 0
    ~ < k n {
        : ~ i at k
        ~ & >= at 0 == 0 ( vec_at [i] seen at ) {
            ( vec_put [i] seen at + k 1 )
            = at ( vec_at [i] parent at )
        }
        ? & >= at 0 == + k 1 ( vec_at [i] seen at ) { ^ F } {}
        = k + k 1
    }
    ^ T
}

@ __crowd Gltf g JsonAt attrs inout Scatter s inout GlTrouble e → v {
    // (as many as any attribute has: one that has none of the three moves nothing)
    : JsonAt some ( json_doc_first . g d attrs )
    ? > ( json_at_len attrs ) 0 {} { ^ }
    : i first ( _gl_i . g d some -1 )
    ? < first 0 { ^ } {}
    : i n . ( _gl_acc g first e ) count
    ? ( _gl_bad e ) { ^ } {}
    : Draco none ( _draco_none )
    : ( Vec f32 ) t ( __attribute g attrs none `TRANSLATION` 3 n e )
    : ( Vec f32 ) r ( __attribute g attrs none `ROTATION` 4 n e )
    : ( Vec f32 ) z ( __attribute g attrs none `SCALE` 3 n e )
    ? | ( _gl_bad e ) ! ( _gl_take e * 48 n ) { ^ } {}
    ? & > ( vec_len [f32] r ) 0 != ( vec_len [f32] r ) * 4 n { ( _gl_fail e `a rotation is four numbers` ) ^ } {}
    // bounded: asked for just above, 48 bytes each
    ( vec_reserve [f32] . s at * 12 n )
    : ~ i k 0
    ~ < k n {
        : V3 at ? > ( vec_len [f32] t ) 0 ( at3 t k ) ( v3_zero )
        : V3 size ? > ( vec_len [f32] z ) 0 ( at3 z k ) ( v3_all 1.0 )
        : Quat q ? > ( vec_len [f32] r ) 0
        ( quat_unit @ Quat { # f ( vec_at [f32] r * 4 k ) # f ( vec_at [f32] r + * 4 k 1 ) # f ( vec_at [f32] r + * 4 k 2 ) # f ( vec_at [f32] r + * 4 k 3 ) } )
        ( quat_one )
        ( scatter_push s ( aff_trs at q size ) )
        = k + k 1
    }
}

// ── skins and animations ──

@ __skins Gltf g JsonAt root inout Scene sc inout GlTrouble e → v {
    : JsonDoc d . g d
    : i nn ( vec_len [SceneNode] . sc nodes )
    : ~ i k 0
    : ( Vec JsonAt ) all_skins ( _gl_list d root `skins` )
    ~ x all_skins {
        : ~ Skin s @ Skin { ( _gl_name d x ) ( vec_new [i] ) ( vec_new [f32] ) ( _gl_int d x `skeleton` -1 ) }
        : ( Vec JsonAt ) all_joints ( _gl_list d x `joints` )
        ~ j all_joints {
            : i at ( _gl_i d j -1 )
            ? | < at 0 >= at nn { ( _gl_fail_at e `skin` k `a joint that is not there` ) ^ } {}
            ( vec_push [i] . s joints at )
        }
        ? | < . s root -1 >= . s root nn { ( _gl_fail_at e `skin` k `its skeleton is not there` ) ^ } {}
        : i nj ( vec_len [i] . s joints )
        : i kb ( _gl_int d x `inverseBindMatrices` -1 )
        ? >= kb 0 {
            : GlAcc a ( _gl_acc g kb e )
            ? ( _gl_bad e ) { ^ } {}
            ? | != . a comps 16 < . a count nj { ( _gl_fail_at e `skin` k `not a matrix for every joint` ) ^ } {}
            : ( Vec f32 ) m ( _gl_floats g a e )
            ? ( _gl_bad e ) { ^ } {}
            : ~ i j 0
            ~ < j * 4 nj {
                ( vec_push [f32] . s bind ( vec_at [f32] m * 4 j ) )
                ( vec_push [f32] . s bind ( vec_at [f32] m + * 4 j 1 ) )
                ( vec_push [f32] . s bind ( vec_at [f32] m + * 4 j 2 ) )
                = j + j 1
            }
        } {}
        : i _n ( scene_skin sc s )
        = k + k 1
    }
}

@ __doubles ( Vec f32 ) v → ( Vec f ) {
    : i n ( vec_len [f32] v )
    // bounded: twice as wide as v, which was asked for
    : ( Vec f ) out ( vec_zeroed [f] n )
    : ( Slice f32 ) a ( slice_from_vec [f32] v )
    : ( Slice f ) o ( slice_from_vec [f] out )
    : ~ i k 0
    ~ < k n { ( slice_put [f] o k # f ( slice_at [f32] a k ) ) = k + k 1 }
    ^ out
}

@ __anims Gltf g JsonAt root inout Scene sc inout GlTrouble e → v {
    : JsonDoc d . g d
    : i nn ( vec_len [SceneNode] . sc nodes )
    : ~ i k 0
    : ( Vec JsonAt ) all_animations ( _gl_list d root `animations` )
    : ( Vec i ) targets ( vec_new [i] )  // of each mesh, once they were asked for, and 1 more
    ~ _m . sc meshes { ( vec_push [i] targets 0 ) }
    ~ x all_animations {
        : ~ Anim an @ Anim { ( _gl_name d x ) ( vec_new [Motion] ) }
        : ( Vec JsonAt ) samplers ( _gl_list d x `samplers` )
        : ( Vec JsonAt ) all_channels ( _gl_list d x `channels` )
        ~ c all_channels {
            : JsonAt target ( _gl_at d c `target` )
            : i node ( _gl_int d target `node` -1 )
            : ( Slice u ) path ( json_doc_str d ( _gl_at d target `path` ) )
            : i width ? ( _tx_eq path `translation` ) 3 ? ( _tx_eq path `scale` ) 3 ? ( _tx_eq path `rotation` ) 4 ? ( _tx_eq path `weights` ) 1 0
            ? >= node nn { ( _gl_fail_at e `animation` k `it moves a node that is not there` ) ^ } {}
            // (what is no node's place, size or shape has nothing to move here)
            ? & >= node 0 > width 0 {
                : JsonAt sa ( _gl_nth samplers ( _gl_int d c `sampler` -1 ) )
                ( _gl_visit e sa )
                : GlAcc at ( _gl_acc g ( _gl_int d sa `input` -1 ) e )
                : GlAcc av ( _gl_acc g ( _gl_int d sa `output` -1 ) e )
                ? ( _gl_bad e ) { ^ } {}
                : ( Slice u ) kind ( json_doc_str d ( _gl_at d sa `interpolation` ) )
                : Between how ? ( _tx_eq kind `STEP` ) @ Between { Step } ? ( _tx_eq kind `CUBICSPLINE` ) @ Between { Cubic } @ Between { Linear }
                : i per ?? how { Cubic → 3 _ → 1 }
                : i wide ? ( _tx_eq path `weights` ) ( __targets_of sc node targets ) width
                ? | != . at comps 1 != * . av count . av comps * * . at count per wide {
                    ( _gl_fail_at e `animation` k `its keys and values do not match` )
                    ^
                } {}
                : ( Vec f ) times ( __doubles ( _gl_floats g at e ) )
                : ( Vec f ) values ( __doubles ( _gl_floats g av e ) )
                ? ( _gl_bad e ) { ^ } {}
                ? ! ( _in_order times ) { ( _gl_fail_at e `animation` k `its keys are not in order` ) ^ } {}
                : Moves what ? ( _tx_eq path `translation` ) @ Moves { Place } ? ( _tx_eq path `rotation` ) @ Moves { Turn } ? ( _tx_eq path `scale` ) @ Moves { Size } @ Moves { Shape }
                ? & > ( vec_len [f] times ) 0 > wide 0 { ( vec_push [Motion] . an motions @ Motion { node what how times values } ) } {}
            } {}
        }
        : i _n ( scene_anim sc an )
        = k + k 1
    }
}

// How many morph targets node k's mesh has; `known` keeps it for the next one.
@ __targets_of Scene sc i k ( Vec i ) known → i {
    : SceneNode nd ( vec_at [SceneNode] . sc nodes k )
    ? | < . nd mesh 0 >= . nd mesh ( vec_len [i] known ) { ^ 0 } {}
    ? == 0 ( vec_at [i] known . nd mesh ) { ( vec_put [i] known . nd mesh + 1 ( node_targets sc nd ) ) } {}
    ^ - ( vec_at [i] known . nd mesh ) 1
}

@ _in_order ( Vec f ) t → b {
    : ~ i k 1
    ~ < k ( vec_len [f] t ) {
        ? >= ( vec_at [f] t k ) ( vec_at [f] t - k 1 ) {} { ^ F }
        = k + k 1
    }
    ^ T
}

@ __check_links Scene sc inout GlTrouble e → v {
    : ~ i k 0
    ~ n . sc nodes {
        ? | | < . n skin -1 < . n camera -1 < . n light -1 { ( _gl_fail_at e `node` k `it names something that is not there` ) } {}
        = k + k 1
    }
    ? ( _gl_bad e ) { ^ } {}
    : String w ( scene_problem sc )
    ? > ( string_len w ) 0 { ( _gl_fail e ( string_data w ) ) } {}
}
