// model3d/fbx_material.nu — FBX materials as scene3d's: Lambert and Phong by
// their own properties, and the shaders of Maya and 3ds Max (Stingray and
// ShaderFX, Arnold's and Autodesk's standard surface, OpenPBR, the physical
// material, the glTF and the PBR ones) by the names they give theirs.
//
// Those shaders put their properties under a path: `Maya|TEX_color_map`,
// `3dsMax|Parameters|base_color`. A property is known here by the end of its
// path in small letters, without `_`, `tex` before it and `map` behind it.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/encode.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `files.nu`
$ `fbx_tree.nu`
$ `fbx_objects.nu`
$ `fbx_textures.nu`

// What a material's reading needs: the pictures, where files come from, and the
// names of the two sets of coordinates its mesh has. `asked`: the sets that the
// textures read so far name.
: FbLook { TexPool pool Around around b blender ( Vec String ) uv_names ( Vec String ) asked }

// Which set of coordinates a name means on the mesh at hand: 0 or 1.
@ fb_set_of FbLook l String want → i {
    ? & > ( vec_len [String] . l uv_names ) 1 ( string_eq want ( vec_at [String] . l uv_names 1 ) ) {
        ? ( string_eq want ( vec_at [String] . l uv_names 0 ) ) {} { ^ 1 }
    } {}
    ^ 0
}

// ── pictures ──

// The bytes a Video holds; none where it only names a file.
@ __content FbFile w i video → ?( Vec u ) {
    : i c ( fb_child . w d . ( fb_obj w video ) rec `Content` )
    : i n ( fb_nprops . w d c )
    ? ! . . w d ascii {
        : ( Slice u ) b ( fb_bytes . w d c 0 )
        // bounded: bytes of the file, one picture at a time; the pool of textures keeps the pixels alone
        ? > ( slice_len [u] b ) 16 { ^ @ ?( Vec u ) { T ( slice_to_vec [u] b ) } } {}
        ^ @ ?( Vec u ) { F }
    } {}
    : ( Vec u ) out ( vec_new [u] )
    : ~ i k 0
    ~ < k n {
        : String t ( fb_text . w d c k )
        ?? ( b64_decode_vec ( string_data t ) ) { T v → { ( vec_extend [u] out v ) } F _ → {} }
        = k + k 1
    }
    ? > ( vec_len [u] out ) 16 { ^ @ ?( Vec u ) { T out } } {}
    ^ @ ?( Vec u ) { F }
}

// The picture of a Texture, as a source; -1 for none.
@ __source FbFile w i texture inout FbLook l → i {
    : i rec . ( fb_obj w texture ) rec
    : i video ( fb_in_of w texture @ FbKind { FbVideo } )
    : i vrec ? < video 0 -1 . ( fb_obj w video ) rec
    : ~ String name ( fb_text . w d ( fb_child . w d rec `RelativeFilename` ) 0 )
    ? == 0 ( string_len name ) { = name ( fb_text . w d ( fb_child . w d vrec `RelativeFilename` ) 0 ) } {}
    ? == 0 ( string_len name ) { = name ( fb_text . w d ( fb_child . w d rec `FileName` ) 0 ) } {}
    ? == 0 ( string_len name ) { = name ( fb_text . w d ( fb_child . w d vrec `Filename` ) 0 ) } {}
    ? == 0 ( string_len name ) {
        ? < video 0 { ^ -1 } {}
        = name ( fb_name w video )
        ( string_push_char name 35 )
        ( string_push_int name video )
    } {}
    : i had ( tex_known . l pool name )
    ? >= had 0 { ^ had } {}
    ? >= video 0 {
        : ?( Vec u ) c ( __content w video )
        ?? c { T v → { ^ ( tex_add . l pool name @ ?( Vec u ) { T v } ) } F → {} }
    } {}
    ^ ( tex_add . l pool name ( tex_open . l around name ) )
}

// A Texture (or the lowest of a layered one) as it is used by a material.
: FbPic { i source i object }

@ __pic FbFile w i object inout FbLook l → FbPic {
    : ~ i o object
    : ~ i deep 0
    ~ & ( fb_is_kind w o @ FbKind { FbLayered } ) < deep 8 {
        = o ( fb_in_of w o @ FbKind { FbTexture } )
        ? < o 0 { ^ @ FbPic { -1 -1 } } {}
        = deep + deep 1
    }
    ? ( fb_is_kind w o @ FbKind { FbTexture } ) {} { ^ @ FbPic { -1 -1 } }
    ^ @ FbPic { ( __source w o l ) o }
}

@ __way FbFile w i texture → TexWay {
    : ~ TexWay y ( tex_way )
    ? < texture 0 { ^ y } {}
    : FbObj o ( fb_obj w texture )
    ? != 0 ( fb_i w o `WrapModeU` 0 ) { = . y u @ Wrap { Clamp } } {}
    ? != 0 ( fb_i w o `WrapModeV` 0 ) { = . y v @ Wrap { Clamp } } {}
    ^ y
}

// Where the texture lies: FBX tells how the picture is moved over the surface,
// so the coordinates are moved the other way.
@ __place FbFile w i texture i tex FbLook l → TexRef {
    ? | < tex 0 < texture 0 { ^ ( tex_ref tex ) } {}
    : FbObj o ( fb_obj w texture )
    : V3 t ( fb_v3 w o `Translation` ( v3_zero ) )
    : V3 r ( fb_v3 w o `Rotation` ( v3_zero ) )
    : V3 s ( fb_v3 w o `Scaling` ( v3_all 1.0 ) )
    : V3 rp ( fb_v3 w o `TextureRotationPivot` ( v3_zero ) )
    : V3 sp ( fb_v3 w o `TextureScalingPivot` ( v3_zero ) )
    : f sx ? == . s x 0.0 1.0 . s x
    : f sy ? == . s y 0.0 1.0 . s y
    : f a * . r z -0.017453292519943295
    // (0, 1) the other way through: move, turn, scale
    : f x - - 0.0 . t x . rp x
    : f y - - 1.0 . t y . rp y
    : f x1 + . rp x - * x ( float_cos a ) * y ( float_sin a )
    : f y1 + . rp y + * x ( float_sin a ) * y ( float_cos a )
    : V2 c ( v2 + . sp x / - x1 . sp x sx + . sp y / - y1 . sp y sy )
    : i r0 ( fb_find_own w o `UVSet` )
    : String want ( fb_text . w d r0 4 )
    : i set ( fb_set_of l want )
    ( vec_push [String] . l asked want )
    ^ ( tex_placed tex set / 1.0 sx / 1.0 sy a c )
}

// ── a material's properties ──

// One property or texture of a shader: the end of its name, how many numbers it
// has, and the first three; `object` is a texture, -1 for none.
: FbSlot { String key i n V3 v i object }

// The end of a path in small letters, without `_`; `tex` before and `map`
// behind are left out.
@ __key ( Slice u ) name → String {
    : i len ( slice_len [u] name )
    : ~ i from 0
    : ~ i k 0
    ~ < k len { ? == ( slice_byte name k ) 124 { = from + k 1 } {} = k + k 1 }
    : String o ( string_new )
    = k from
    ~ < k len {
        : i c ( slice_byte name k )
        ? != c 95 { ( string_push_char o ? & >= c 65 <= c 90 + c 32 c ) } {}
        = k + k 1
    }
    : b tex & > ( string_len o ) 3 ( string_starts_with o `tex` )
    : ~ String r ? tex ( string_substr o 3 - ( string_len o ) 3 ) o
    ? & > ( string_len r ) 3 ( string_ends_with r `map` ) { = r ( string_substr r 0 - ( string_len r ) 3 ) } {}
    ^ r
}

@ __slots FbFile w i material → ( Vec FbSlot ) {
    : ( Vec FbSlot ) out ( vec_new [FbSlot] )
    : ~ i r ( fb_first . w d . ( fb_obj w material ) list )
    ~ >= r 0 {
        : ( Slice u ) name ( fb_bytes . w d r 0 )
        ? < ( _slice_index_byte name 0 ( slice_len [u] name ) 124 ) ( slice_len [u] name ) {
            : i n - ( fb_nprops . w d r ) 4
            ( vec_push [FbSlot] out @ FbSlot { ( __key name ) n @ V3 { ( fb_num . w d r 4 0.0 ) ( fb_num . w d r 5 0.0 ) ( fb_num . w d r 6 0.0 ) } -1 } )
        } {}
        = r ( fb_next . w d r )
    }
    : i n ( fb_ins w material )
    : ~ i k 0
    ~ < k n {
        : FbConn c ( fb_in w material k )
        ? | ( fb_is_kind w . c src @ FbKind { FbTexture } ) ( fb_is_kind w . c src @ FbKind { FbLayered } ) {
            ( vec_push [FbSlot] out @ FbSlot { ( __key ( fb_conn_prop w c ) ) 0 ( v3_zero ) . c src } )
        } {}
        = k + k 1
    }
    ^ out
}

@ __slot ( Vec FbSlot ) all s names b texture b color → i {
    : ( Vec String ) ns ( string_split ( string_from names ) ` ` )
    ~ want ns {
        : ~ i k 0
        ~ < k ( vec_len [FbSlot] all ) {
            : FbSlot x ( vec_at [FbSlot] all k )
            ? & == texture >= . x object 0 ( string_eq . x key want ) {
                ? | texture | ! color >= . x n 3 { ^ k } {}
            } {}
            = k + k 1
        }
    }
    ^ -1
}

// The first of these names that is a number, a colour, a texture.
@ __number ( Vec FbSlot ) all s names f or → f {
    : i k ( __slot all names F F )
    ? < k 0 { ^ or } {}
    : FbSlot x ( vec_at [FbSlot] all k )
    // (`emission` is a colour with some and a number with others)
    ^ ? >= . x n 3 or . . x v x
}

@ __color ( Vec FbSlot ) all s names V3 or → V3 {
    : i k ( __slot all names F T )
    ^ ? < k 0 or ( v3_max ( v3_zero ) . ( vec_at [FbSlot] all k ) v )
}

@ __texture ( Vec FbSlot ) all s names → i {
    : i k ( __slot all names T F )
    ^ ? < k 0 -1 . ( vec_at [FbSlot] all k ) object
}

// ── the materials ──

@ __unit f x → f { ^ ( f_clamp x 0.0 1.0 ) }

// A colour's texture; the colour itself is what is multiplied by it.
@ __color_tex FbFile w i object inout FbLook l inout Scene sc → TexRef {
    ? < object 0 { ^ ( tex_none ) } {}
    : FbPic p ( __pic w object l )
    : i t ( tex_plain . l pool sc . p source T ( __way w . p object ) )
    ^ ? < t 0 ( tex_none ) ( __place w . p object t l )
}

@ __normal_tex FbFile w i object b sure inout FbLook l inout Scene sc → TexRef {
    ? < object 0 { ^ ( tex_none ) } {}
    : FbPic p ( __pic w object l )
    ? | sure ( tex_is_normals . l pool . p source ) {} { ^ ( tex_none ) }
    : i t ( tex_plain . l pool sc . p source F ( __way w . p object ) )
    ^ ? < t 0 ( tex_none ) ( __place w . p object t l )
}

// A picture and how it lies on the surface.
@ __lay FbFile w FbPic p FbLook l → TexLay { ^ @ TexLay { ( __place w . p object 0 l ) ( __way w . p object ) } }

// Coverage from a picture of its own (or the alpha of the colour's), put into
// the colour's fourth channel. A picture that cannot be used leaves the number
// the material has, but for a 0: that is what some write beside a picture, which
// says it all.
@ __cover FbFile w i color i cover b through inout FbLook l inout Scene sc inout Material m → v {
    ? < cover 0 { ^ } {}
    : FbPic c ( __pic w cover l )
    ? <= . m alpha 0.0 { = . m alpha 1.0 = . m mode @ AlphaMode { Opaque } } {}
    ? ( tex_there . l pool . c source ) {} { ^ }
    : FbPic b0 ? < color 0 @ FbPic { -1 -1 } ( __pic w color l )
    // (a picture with an alpha is read by it, one without by how light it is)
    : b own != 0 ( tex_alpha . l pool ( tex_channel . c source 3 ) )
    : ~ TexChannel a ( tex_channel . c source ? own 3 4 )
    ? & through ! own { = . a scale -1.0 = . a bias 1.0 } {}
    : i kind ( tex_alpha . l pool a )
    ? == kind 0 { = . m alpha 1.0 = . m mode @ AlphaMode { Opaque } ^ } {}
    : i s . b0 source
    : b has ( tex_there . l pool s )
    : TexLay two ( __lay w c l )
    : TexRef t ( tex_join . l pool sc
    ? has ( tex_channel s 0 ) ( tex_channel_of 1.0 )
    ? has ( tex_channel s 1 ) ( tex_channel_of 1.0 )
    ? has ( tex_channel s 2 ) ( tex_channel_of 1.0 )
    a 4 T ? has ( __lay w b0 l ) two two 8 )
    ? < . t tex 0 { ( tex_lose . l pool . c source ) ^ } {}
    = . m base_tex t
    = . m alpha 1.0
    = . m mode ? == kind 1 @ AlphaMode { Mask } @ AlphaMode { Blend }
}

// Roughness and metalness, each from a picture or not, into one.
@ __rough_metal FbFile w i rough i metal b gloss inout FbLook l inout Scene sc inout Material m → v {
    ? & < rough 0 < metal 0 { ^ } {}
    : FbPic r ? < rough 0 @ FbPic { -1 -1 } ( __pic w rough l )
    : FbPic e ? < metal 0 @ FbPic { -1 -1 } ( __pic w metal l )
    : b hr ( tex_there . l pool . r source )
    : b he ( tex_there . l pool . e source )
    ? | hr he {} { ^ }
    // (one picture for both is packed the way glTF packs it)
    : b one & & hr he == . r source . e source
    : ~ TexChannel g ( tex_channel . r source ? one 1 4 )
    ? gloss { = . g scale -1.0 = . g bias 1.0 } {}
    : TexChannel rc ? hr g ( tex_channel_of . m rough )
    : TexChannel none ( tex_channel_of 1.0 )
    : TexLay lr ? hr ( __lay w r l ) ( __lay w e l )
    : ~ TexRef t ( tex_join . l pool sc none rc ? he ( tex_channel . e source ? one 2 4 ) ( tex_channel_of . m metallic ) none 3 F
    lr ? he ( __lay w e l ) lr 4 )
    : ~ f metallic 1.0
    ? & < . t tex 0 & hr he {
        // (no tile holds both: the metalness stays a number)
        ( tex_lose . l pool . e source )
        = t ( tex_join . l pool sc none rc none none 3 F lr lr 0 )
        = metallic . m metallic
    } {}
    ? < . t tex 0 { ( tex_lose . l pool ? hr . r source . e source ) ^ } {}
    = . m mr_tex t
    = . m rough 1.0
    = . m metallic metallic
}

@ fb_material FbFile w i material inout FbLook l inout Scene sc → Material {
    : FbObj o ( fb_obj w material )
    : String name ( fb_name w material )
    : ( Vec FbSlot ) all ( __slots w material )
    : i base ( __slot all `basecolor color` F T )
    : i base_pic ( __texture all `basecolor color` )
    ? & | >= base 0 >= base_pic 0
    >= ( __slot all `metalness metallic basemetalness specularroughness roughness glossiness transcolor` F F ) 0 {
        ^ ( __shader w all ( string_data name ) l sc )
    } {}
    ^ ( __phong w o material ( string_data name ) l sc )
}

@ __shader FbFile w ( Vec FbSlot ) all s name inout FbLook l inout Scene sc → Material {
    : b gloss | >= ( __slot all `glossiness` F F ) 0 | > ( __number all `roughnessinv` 0.0 ) 0.5 == ( __number all `useglossiness` 0.0 ) 1.0
    : i base_pic ( __used all `basecolor color` `usecolor` )
    : f weight ( __number all `base baseweight` 1.0 )
    : ~ f rough ( __number all `specularroughness roughness glossiness` 0.5 )
    ? gloss { = rough - 1.0 rough } {}
    : ~ Material m ( material_new name
    ( v3_scale ? >= base_pic 0 ( v3_all 1.0 ) ( __color all `basecolor color` ( v3_all 0.8 ) ) weight )
    ( __unit ( __number all `metalness metallic basemetalness` 0.0 ) ) ( __unit rough ) )
    = . m base_tex ( __color_tex w base_pic l sc )
    // (a picture that cannot be had leaves the colour)
    ? & >= base_pic 0 < . . m base_tex tex 0 { = . m base ( v3_scale ( __color all `basecolor color` ( v3_all 0.8 ) ) weight ) } {}
    ( __rough_metal w ( __used all `specularroughness roughness glossiness` `useroughness` ) ( __used all `metalness metallic basemetalness` `usemetallic` ) gloss l sc m )
    = . m ior ( __number all `specularior transior indexofrefraction` 1.5 )
    ? & >= . m ior 1.0 <= . m ior 4.0 {} { = . m ior 1.5 }
    = . m spec ( __unit ( __number all `specularweight specular reflectivity` 1.0 ) )
    = . m spec_tint ( __color all `specularcolor reflcolor` ( v3_all 1.0 ) )
    // light through it
    : f through ( __unit ( __number all `transmissionweight transmission transparency` 0.0 ) )
    = . m transmit through
    = . m thin > ( __number all `thinwalled geometrythinwalled` 0.0 ) 0.5
    ? > through 0.0 {
        : V3 tint ( __color all `transmissioncolor transcolor` ( v3_all 1.0 ) )
        : f depth ( __number all `transmissiondepth transdepth` 0.0 )
        ? & > depth 0.0 ! . m thin {
            : f k / -1.0 depth
            = . m absorb @ V3 { * k ( __log . tint x ) * k ( __log . tint y ) * k ( __log . tint z ) }
        } { = . m base ( v3_mul . m base tint ) }
    } {}
    // light from it
    : f glow ( __number all `emissionweight emission emissiveintensity` ? >= ( __slot all `emissionluminance` F F ) 0 0.0 1.0 )
    : f lum ( __number all `emissionluminance` 1.0 )
    : i glow_pic ( __used all `emissioncolor emitcolor emissive emission` `useemissive` )
    = . m emit_tex ( __color_tex w glow_pic l sc )
    = . m emit ( v3_scale ? >= . . m emit_tex tex 0 ( v3_all 1.0 ) ( __color all `emissioncolor emitcolor emissive emission` ( v3_zero ) ) * glow lum )
    // coat, sheen
    = . m coat ( __unit ( __number all `coatweight coat coating clearcoat` 0.0 ) )
    = . m coat_rough ( __unit ( __number all `coatroughness coatrough clearcoatroughness` 0.0 ) )
    : f sheen ( __number all `sheenweight sheen fuzzweight` ? >= ( __slot all `sheencolor` F T ) 0 1.0 0.0 )
    = . m sheen ( v3_scale ( __color all `sheencolor fuzzcolor` ( v3_all 1.0 ) ) ( __unit sheen ) )
    = . m sheen_rough ( __unit ( __number all `sheenroughness fuzzroughness` 0.5 ) )
    = . m aniso ( f_clamp ( __number all `specularanisotropy specularroughnessanisotropy` 0.0 ) -1.0 1.0 )
    // coverage
    : i op ( __slot all `opacity geometryopacity cutout alpha` F F )
    ? >= op 0 {
        : FbSlot x ( vec_at [FbSlot] all op )
        = . m alpha ( __unit ? >= . x n 3 / + + . . x v x . . x v y . . x v z 3.0 . . x v x )
        ? < . m alpha 0.999 { = . m mode @ AlphaMode { Blend } } {}
    } {}
    : i cover ( __texture all `opacity geometryopacity cutout alpha` )
    ( __cover w base_pic cover F l sc m )
    // the surface's shape
    : i np ( __used all `normalcamera normal norm geometrynormal` `usenormal` )
    = . m nrm_tex ( __normal_tex w np T l sc )
    ? < . . m nrm_tex tex 0 { = . m nrm_tex ( __normal_tex w ( __texture all `bump` ) F l sc ) } {}
    : i ao ( __used all `ao ambientocclusion occlusion` `useao` )
    ? >= ao 0 {
        : FbPic p ( __pic w ao l )
        : i t ( tex_plain . l pool sc . p source F ( __way w . p object ) )
        ? >= t 0 { = . m occ_tex ( __place w . p object t l ) } {}
    } {}
    ^ m
}

// A texture, unless the switch beside it is off.
@ __used ( Vec FbSlot ) all s names s switch → i {
    ? == ( __number all switch 1.0 ) 0.0 { ^ -1 } {}
    ^ ( __texture all names )
}

@ __log f x → f { ^ ( float_log ( f_clamp x 1.0e-4 1.0 ) ) }

// ── Lambert and Phong ──

@ __tex_to FbFile w i material s a s b → i {
    : i n ( fb_ins w material )
    : ~ i k 0
    ~ < k n {
        : FbConn c ( fb_in w material k )
        : ( Slice u ) p ( fb_conn_prop w c )
        ? | ( slice_bytes_eq p ( slice_of_str a ) ) ( slice_bytes_eq p ( slice_of_str b ) ) {
            ? | ( fb_is_kind w . c src @ FbKind { FbTexture } ) ( fb_is_kind w . c src @ FbKind { FbLayered } ) { ^ . c src } {}
        } {}
        = k + k 1
    }
    ^ -1
}

@ __phong FbFile w FbObj o i material s name inout FbLook l inout Scene sc → Material {
    : V3 diffuse ( v3_max ( v3_zero ) ( fb_v3 w o `DiffuseColor` ( fb_v3 w o `Diffuse` ( v3_all 0.8 ) ) ) )
    : f df ( fb_f w o `DiffuseFactor` 1.0 )
    : ( Slice u ) model ( fb_bytes . w d ( fb_child . w d . o rec `ShadingModel` ) 0 )
    : b shiny | . l blender ! | ( slice_bytes_eq model ( slice_of_str `lambert` ) ) ( slice_bytes_eq model ( slice_of_str `Lambert` ) )
    : f ns ( f_max 0.0 ( fb_f w o `ShininessExponent` ( fb_f w o `Shininess` 20.0 ) ) )
    : V3 sc0 ( v3_max ( v3_zero ) ( fb_v3 w o `SpecularColor` ( fb_v3 w o `Specular` ( v3_all 0.2 ) ) ) )
    : f sf ( fb_f w o `SpecularFactor` 1.0 )
    : i base_pic ( __tex_to w material `DiffuseColor` `Diffuse` )
    : ~ Material m ( material_new name ( v3_scale diffuse df ) 0.0 1.0 )
    = . m base_tex ( __color_tex w base_pic l sc )
    ? >= . . m base_tex tex 0 { = . m base ( v3_all df ) } {}
    ? . l blender {
        // (what its exporter made of roughness, metalness and specular)
        = . m rough ( __unit - 1.0 * 0.1 ( float_sqrt ns ) )
        = . m metallic ( __unit ( fb_f w o `ReflectionFactor` 0.0 ) )
        = . m spec ( __unit * 4.0 sf )
        ( __rough_metal w ( __tex_to w material `Shininess` `ShininessExponent` ) ( __tex_to w material `ReflectionFactor` `ReflectionFactor` ) F l sc m )
    } {
        ? shiny {
            // (as wide a highlight as cos^ns gives)
            = . m rough ( __unit ( float_sqrt ( float_sqrt / 2.0 + ns 2.0 ) ) )
            = . m spec ( __unit * * 2.0 sf ( f_max . sc0 x ( f_max . sc0 y . sc0 z ) ) )
        } { = . m spec 0.0 }
    }
    // coverage
    : V3 tc ( fb_v3 w o `TransparentColor` ( v3_zero ) )
    : f tf ( fb_f w o `TransparencyFactor` 0.0 )
    : ~ f alpha - 1.0 * tf / + + . tc x . tc y . tc z 3.0
    : i own ( fb_find_own w o `Opacity` )
    ? & ! . l blender >= own 0 { = alpha ( fb_num . w d own 4 1.0 ) } {}
    ? . l blender { = alpha - 1.0 tf } {}
    // (a colour and a factor that leave nothing to see are written by those who
    // mean the opposite; an opacity of 0 says what it is)
    ? & & <= alpha 0.0 ! . l blender < own 0 { = alpha 1.0 } {}
    = . m alpha ( __unit alpha )
    ? < . m alpha 0.999 { = . m mode @ AlphaMode { Blend } } {}
    : i cover ( __tex_to w material `TransparentColor` `TransparencyFactor` )
    ( __cover w base_pic cover ! . l blender l sc m )
    // light from it
    : i glow ( __tex_to w material `EmissiveColor` `EmissiveFactor` )
    : f ef ( fb_f w o `EmissiveFactor` 1.0 )
    = . m emit_tex ( __color_tex w glow l sc )
    = . m emit ( v3_scale ? >= . . m emit_tex tex 0 ( v3_all 1.0 ) ( v3_max ( v3_zero ) ( fb_v3 w o `EmissiveColor` ( fb_v3 w o `Emissive` ( v3_zero ) ) ) ) ( f_max 0.0 ef ) )
    // the surface's shape
    = . m nrm_tex ( __normal_tex w ( __tex_to w material `NormalMap` `NormalMap` ) T l sc )
    ? < . . m nrm_tex tex 0 { = . m nrm_tex ( __normal_tex w ( __tex_to w material `Bump` `BumpFactor` ) F l sc ) } {}
    ^ m
}
