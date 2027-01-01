// model3d/usd_look.nu — USD materials: UsdPreviewSurface with its textures, the
// coordinates they are read by and how those are moved, as scene3d's Material.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/hashmap.nu`
$ `deps/vmath/src/vmath.nu`
$ `deps/image/src/image.nu`
$ `deps/scene3d/src/scene3d.nu`
$ `files.nu`
$ `fbx_textures.nu`
$ `fbx_objects.nu`
$ `usd_names.nu`
$ `usd_layer.nu`
$ `usd_files.nu`
$ `usd_stage.nu`
$ `usd_prim.nu`

// A material in the scene, and the names of the coordinates its textures are
// read by: set 0 and set 1 of the meshes that wear it (0: none asked for).
// `color`: it takes the mesh's own colour.
: UsWorn { i number i set0 i set1 b color }

// A material is found again by its path and, in another instance of the same
// file, by the places that say what it is.
// `left`: how many bytes the pictures in each archive may still be counted with,
// the first being the model's own.
: UsLooks { TexPool pool ( Vec UsWorn ) made ( HashMap i i ) by_path ( HashMap String i ) by_what ( Vec i ) left }

@ us_looks → UsLooks { ^ @ UsLooks { ( tex_pool ) ( vec_new [UsWorn] ) ( map_new [i i] ) ( map_new [String i] ) ( vec_new [i] ) } }

// ── along connections ──

// Where an input's value comes from: the prim and property that holds it, or
// (`shader`) a shader's output.
: UsEnd { UsPrim p i name b shader }

@ __source inout UsStage s UsPrim p i name → UsEnd {
    : ~ UsPrim at p
    : ~ i n name
    : ~ i steps 0
    ~ < steps 32 {
        : ( Vec i ) c ( us_connections s at n )
        ? == 0 ( vec_len [i] c ) { ^ @ UsEnd { at n F } } {}
        : i to ( vec_at [i] c 0 )
        ? ! ( us_is_property . s names to ) { ^ @ UsEnd { at n F } } {}
        = at ( us_prim_at s ( us_above . s names to ) )
        = n ( us_last . s names to )
        ? == ( us_type s at ) US_T_SHADER { ^ @ UsEnd { at n T } } {}
        = steps + steps 1
    }
    ^ @ UsEnd { at n F }
}

@ __value inout UsStage s UsPrim p i name → ( Vec f ) {
    : UsEnd e ( __source s p name )
    ? . e shader { ^ ( vec_new [f] ) } {}
    ^ ( us_nums_at s ( us_attr s . e p . e name ) . s start )
}

@ __word_at inout UsStage s UsPrim p i name → i {
    : UsEnd e ( __source s p name )
    ? . e shader { ^ 0 } {}
    ^ ( us_token_at s . e p . e name . s start )
}

@ __first ( Vec f ) v f or → f { ^ ? > ( vec_len [f] v ) 0 ( vec_at [f] v 0 ) or }

@ _us_color ( Vec f ) v V3 or → V3 {
    ? < ( vec_len [f] v ) 3 { ^ or } {}
    : V3 c @ V3 { ( vec_at [f] v 0 ) ( vec_at [f] v 1 ) ( vec_at [f] v 2 ) }
    ^ ? ( v3_is_finite c ) ( v3_max ( v3_zero ) c ) or
}

@ __id inout UsStage s UsPrim p → i { ^ ( us_token_at s p US_INFO_ID 0.0 ) }

// ── textures ──

// A texture that an input is connected to: its picture, which channel, times
// what plus what, and where it lies. `there` F: the input is no texture.
: UsTex { b there i source i channel ( Vec f ) scale ( Vec f ) bias TexWay way i set V2 size f turn V2 move b srgb }

@ __no_tex → UsTex {
    ^ @ UsTex { F -1 0 ( vec_new [f] ) ( vec_new [f] ) ( tex_way ) 0 ( v2 1.0 1.0 ) 0.0 ( v2 0.0 0.0 ) F }
}

@ __wrap i word → Wrap {
    ^ ? | == word US_CLAMP == word US_BLACK @ Wrap { Clamp } ? == word US_MIRROR @ Wrap { Mirror } @ Wrap { Repeat }
}

// The picture that a file attribute names, told from the layer that names it.
@ us_picture inout UsStage s inout UsLooks k UsPrim p i name → i {
    : UsAttr a ( us_attr s p name )
    ? ( us_has a ) {} { ^ -1 }
    : i asset ( us_word_of s a . s start )
    ? == asset 0 { ^ -1 } {}
    : UsNamed o ( vec_at [UsNamed] . s origins . a layer )
    : String told ( us_text . s names asset )
    // (of a picture in tiles the first one)
    : String path ( us_joined ( us_text . s names . o name ) ( string_replace told `<UDIM>` `1001` ) )
    // bounded: one path
    : ~ String key ( string_clone path )
    ? >= . o pack 0 { ( string_push_char key 91 ) ( string_push_int key . o pack ) } {}
    : i had ( tex_known . k pool key )
    ? >= had 0 { ^ had } {}
    : ~ ? ( Vec u ) bytes @ ?( Vec u ) { F }
    ? >= . o pack 0 {
        : UsNamed f ( us_find . s open . o pack path . s names )
        ? >= . f place 0 {
            : ( Slice u ) in ( us_bytes . . s open files . f place )
            : i held ( __counted s k . f place ( slice_len [u] in ) )
            // bounded: bytes of the file, one picture at a time; the pool of textures counts its pixels
            ^ ( tex_add_of . k pool key @ ?( Vec u ) { T ( slice_to_vec [u] in ) } held )
        } {}
    } { = bytes ( tex_open . . s open around path ) }
    ^ ( tex_add . k pool key bytes )
}

// How many of `n` bytes of a file in an archive count: all its files together no
// more than the archive has, as their stretches may lie over each other.
@ __counted UsStage s UsLooks k i place i n → i {
    : i whole + 1 . ( vec_at [UsPlace] . . . s open files places place ) whole
    ~ <= ( vec_len [i] . k left ) whole {
        : i x ( vec_len [i] . k left )
        ( vec_push [i] . k left ? == x 0 ( slice_len [u] . . . s open files main ) ( vec_len [u] ( vec_at [( Vec u )] . . . s open files beside - x 1 ) ) )
    }
    : i left ( vec_at [i] . k left whole )
    : i counts ? < n left n left
    ( vec_put [i] . k left whole - left counts )
    ^ counts
}

@ __tex inout UsStage s inout UsLooks k UsPrim p i name → UsTex {
    : UsEnd e ( __source s p name )
    ? . e shader {} { ^ ( __no_tex ) }
    ? != ( __id s . e p ) US_T_USD_UVTEXTURE { ^ ( __no_tex ) } {}
    : ~ UsTex x ( __no_tex )
    = . x there T
    : UsEnd fe ( __source s . e p US_INPUTS_FILE )
    ? . fe shader {} { = . x source ( us_picture s k . fe p . fe name ) }
    : String out ( us_text . s names . e name )
    : i last ( string_get out - ( string_len out ) 1 )
    // (outputs:r, :g, :b, :a; :rgb and the rest begin at the first)
    = . x channel ? ( string_ends_with out `:g` ) 1 ? ( string_ends_with out `:b` ) 2 ? == last 97 3 0
    = . x scale ( __value s . e p US_INPUTS_SCALE )
    = . x bias ( __value s . e p US_INPUTS_BIAS )
    = . x way @ TexWay { ( __wrap ( __word_at s . e p US_INPUTS_WRAP_S ) ) ( __wrap ( __word_at s . e p US_INPUTS_WRAP_T ) ) F }
    = . x srgb != ( __word_at s . e p US_INPUTS_SOURCE_COLOR_SPACE ) US_RAW
    // the coordinates, through at most one move
    : ~ UsEnd st ( __source s . e p US_INPUTS_ST )
    ? & . st shader == ( __id s . st p ) US_T_USD_TRANSFORM2D {
        : ( Vec f ) sz ( __value s . st p US_INPUTS_SCALE )
        : ( Vec f ) mv ( __value s . st p US_INPUTS_TRANSLATION )
        = . x turn * 0.017453292519943295 ( __first ( __value s . st p US_INPUTS_ROTATION ) 0.0 )
        ? == ( vec_len [f] sz ) 2 { = . x size ( v2 ( vec_at [f] sz 0 ) ( vec_at [f] sz 1 ) ) } {}
        ? == ( vec_len [f] mv ) 2 { = . x move ( v2 ( vec_at [f] mv 0 ) ( vec_at [f] mv 1 ) ) } {}
        = st ( __source s . st p US_INPUTS_IN )
    } {}
    ? . st shader { = . x set ( __word_at s . st p US_INPUTS_VARNAME ) } {}
    ^ x
}

@ __nth ( Vec f ) v i k f or → f { ^ ?? ( vec_get [f] v k ) { T x → ? == 0.0 * 0.0 x x or F → or } }

// The channel of a texture as a TexChannel, its scale and bias in it.
@ __channel UsTex x i which → TexChannel {
    : ~ TexChannel c ( tex_channel . x source which )
    = . c scale ( __nth . x scale which 1.0 )
    = . c bias ( __nth . x bias which 0.0 )
    ^ c
}

// What a texture of colours is multiplied by. `shines`: it may be more than
// white.
@ __factor UsTex x b shines → V3 {
    ^ ( v3_max ( v3_zero ) ( v3 ( __factor_of x 0 shines ) ( __factor_of x 1 shines ) ( __factor_of x 2 shines ) ) )
}

@ __is_biased UsTex x → b { ^ | | != 0.0 ( __nth . x bias 0 0.0 ) != 0.0 ( __nth . x bias 1 0.0 ) != 0.0 ( __nth . x bias 2 0.0 ) }

// (what is added has no number in a material: it is put into the picture, and
// what would be more than white there stays outside)
@ __factor_of UsTex x i c b shines → f {
    : f scale ( __nth . x scale c 1.0 )
    ? ( __is_biased x ) {} { ^ scale }
    : f bias ( __nth . x bias c 0.0 )
    ^ ? shines ( f_max 1.0 ( f_max bias + bias scale ) ) 1.0
}

// Channel c of a texture of colours, less that factor.
@ __colour_of UsTex x i c b shines → TexChannel {
    : ~ TexChannel o ( tex_channel . x source c )
    ? ( __is_biased x ) {} { ^ o }
    : f top ( __factor_of x c shines )
    = . o scale / ( __nth . x scale c 1.0 ) top
    = . o bias / ( __nth . x bias c 0.0 ) top
    = . o light . x srgb
    ^ o
}

@ __colours inout UsLooks k inout Scene sc UsTex x b shines → i {
    ? ( __is_biased x ) {} { ^ ( tex_plain . k pool sc . x source . x srgb . x way ) }
    ^ ( tex_mix . k pool sc ( __colour_of x 0 shines ) ( __colour_of x 1 shines ) ( __colour_of x 2 shines ) ( tex_channel_of 1.0 ) 3 . x srgb . x way )
}

// Its place in a material whose sets of coordinates are `w`'s.
@ __placed UsTex x i tex inout UsWorn w → TexRef {
    ? < tex 0 { ^ ( tex_none ) } {}
    : ~ i set 0
    ? != . x set 0 {
        ? == . w set0 0 { = . w set0 . x set } {
            ? != . w set0 . x set {
                ? == . w set1 0 { = . w set1 . x set } {}
                = set 1
            } {}
        }
    } {}
    // (0, 1) through scale, turn and move
    : f c ( float_cos . x turn )
    : f n ( float_sin . x turn )
    : f v . . x size y
    ^ ( tex_placed tex set . . x size x v . x turn ( v2 - . . x move x * n v + . . x move y * c v ) )
}

// ── the material ──

@ us_material inout UsStage s inout UsLooks k i path inout Scene sc → UsWorn {
    : UsWorn none @ UsWorn { -1 0 0 F }
    ? == path 0 { ^ none } {}
    : i had ( _fb_get . k by_path path )
    ? >= had 0 { ^ ( vec_at [UsWorn] . k made had ) } {}
    : UsPrim p ( us_prim_at s path )
    : ~ UsWorn w none
    : ~ String what ( string_new )
    ( __told_by s p 0 what )
    : i same ( _us_find_text . k by_what what )
    ? >= same 0 { ( _fb_put . k by_path path same ) ^ ( vec_at [UsWorn] . k made same ) } {}
    ? != 0 . p index { = w ( __make s k p sc ) } {}
    ( _fb_put . k by_path path ( vec_len [UsWorn] . k made ) )
    ( _us_keep_text . k by_what what ( vec_len [UsWorn] . k made ) )
    ( vec_push [UsWorn] . k made w )
    ^ w
}

// The places that speak of a prim and of those below it, as a text; where one says
// something for times, with what the stage's time is there.
@ __told_by inout UsStage s UsPrim p i deep String out → v {
    : ( Vec UsSite ) sites ( us_sites s p )
    ~ x sites { ( string_push_int out . x layer ) ( string_push_char out 58 ) ( string_push_int out . x spec )
        ? & != 0 & US_SAMPLED ( us_told s . x layer . x spec ) | != . x off 0.0 != . x scale 1.0 { ( string_push_char out 64 ) ( string_push_float out . x off ) ( string_push_char out 42 ) ( string_push_float out . x scale ) } {}
        ( string_push_char out 32 )
    }
    ( string_push_char out 47 )
    ? | > deep 8 > ( string_len out ) 100000 { ^ } {}
    : ( Vec i ) kids ( us_kids_few s p )
    ~ k kids { ( __told_by s ( us_kid s p k F ) + deep 1 out ) }
}

@ __make inout UsStage s inout UsLooks k UsPrim p inout Scene sc → UsWorn {
    : ~ UsWorn w @ UsWorn { -1 0 0 F }
    : UsEnd e ( __source s p US_OUTPUTS_SURFACE )
    : String name ( us_text_name . s names ( us_last . s names . p path ) )
    ? & . e shader == ( __id s . e p ) US_T_USD_PREVIEW_SURFACE {} { ^ w }
    : UsPrim q . e p
    : UsTex dt ( __tex s k q US_INPUTS_DIFFUSE_COLOR )
    : ~ Material m ( material_new ( string_data name ) ( _us_color ( __value s q US_INPUTS_DIFFUSE_COLOR ) ( v3_all 0.18 ) )
    ( f_clamp ( __first ( __value s q US_INPUTS_METALLIC ) 0.0 ) 0.0 1.0 )
    ( f_clamp ( __first ( __value s q US_INPUTS_ROUGHNESS ) 0.5 ) 0.0 1.0 ) )
    // the colour, and how much of the surface there is
    : UsTex ot ( __tex s k q US_INPUTS_OPACITY )
    : f limit ( __first ( __value s q US_INPUTS_OPACITY_THRESHOLD ) 0.0 )
    = . m alpha ( f_clamp ( __first ( __value s q US_INPUTS_OPACITY ) ( __instead s q US_INPUTS_OPACITY ot 1.0 ) ) 0.0 1.0 )
    = . m cutoff limit
    : AlphaMode partly ? > limit 0.0 @ AlphaMode { Mask } @ AlphaMode { Blend }
    ? < . m alpha 1.0 { = . m mode partly } {}
    : b dh ( __usable k dt w )
    ? dh { = . m base ( __factor dt F ) } {
        ? . dt there { = . m base ( __fallback s q US_INPUTS_DIFFUSE_COLOR . m base ) } {
            ? ( __reads_color s q ) {
                = . w color T
                = . m base ( v3_all 1.0 )
                // (how much there is goes with the colour)
                : UsEnd oe ( __source s q US_INPUTS_OPACITY )
                ? ( __reads s oe `displayOpacity` ) { = . m mode partly } {}
            } {}
        }
    }
    : TexChannel cover ( __channel ot . ot channel )
    : b oh ( __usable k ot w )
    : i kind ? oh ( tex_alpha . k pool cover ) 0
    ? & oh == kind 0 { = . m alpha 1.0 = . m mode @ AlphaMode { Opaque } } {}
    : ~ b covered F
    ? > kind 0 {
        : TexLay one ( __lay ? dh dt ot w )
        : TexLay two ( __lay ot w )
        : TexRef t ( tex_join . k pool sc
        ? dh ( __colour_of dt 0 F ) ( tex_channel_of 1.0 )
        ? dh ( __colour_of dt 1 F ) ( tex_channel_of 1.0 )
        ? dh ( __colour_of dt 2 F ) ( tex_channel_of 1.0 )
        cover 4 ? dh . dt srgb T one two 8 )
        ? >= . t tex 0 {
            = covered T
            = . m base_tex t
            = . m alpha 1.0
            = . m mode partly
        } { ( tex_lose . k pool . ot source ) }
    } {}
    ? & dh ! covered { = . m base_tex ( __placed dt ( __colours k sc dt F ) w ) } {}
    // light from it
    : UsTex et ( __tex s k q US_INPUTS_EMISSIVE_COLOR )
    = . m emit ( _us_color ( __value s q US_INPUTS_EMISSIVE_COLOR ) ( v3_zero ) )
    ? ( __usable k et w ) {
        = . m emit ( __factor et T )
        = . m emit_tex ( __placed et ( __colours k sc et T ) w )
    } {}
    // roughness and metalness
    : UsTex rt ( __tex s k q US_INPUTS_ROUGHNESS )
    : UsTex mt ( __tex s k q US_INPUTS_METALLIC )
    = . m rough ( __instead s q US_INPUTS_ROUGHNESS rt . m rough )
    = . m metallic ( __instead s q US_INPUTS_METALLIC mt . m metallic )
    : b rh ( __usable k rt w )
    : ~ TexLay lr @ TexLay { ( tex_none ) ( tex_way ) }
    ? rh { = lr ( __lay rt w ) } {}
    : b mh ( __usable k mt w )
    ? | rh mh {
        : ~ TexLay lm lr
        ? mh { = lm ( __lay mt w ) } {}
        : TexChannel full ( tex_channel_of 1.0 )
        : TexChannel rc ? rh ( __channel rt . rt channel ) ( tex_channel_of . m rough )
        : ~ TexRef t ( tex_join . k pool sc full rc ? mh ( __channel mt . mt channel ) ( tex_channel_of . m metallic ) full 3 F
        ? rh lr lm lm 4 )
        : ~ f metallic 1.0
        ? & < . t tex 0 & rh mh {
            // (no tile holds both: the metalness stays a number)
            ( tex_lose . k pool . mt source )
            = t ( tex_join . k pool sc full rc full full 3 F lr lr 0 )
            = metallic . m metallic
        } {}
        ? >= . t tex 0 { = . m mr_tex t = . m rough 1.0 = . m metallic metallic } { ( tex_lose . k pool ? rh . rt source . mt source ) }
    } {}
    // the surface's shape and what lies in the shade
    : UsTex nt ( __tex s k q US_INPUTS_NORMAL )
    ? ( __usable k nt w ) {
        : f gy ( __nth . nt scale 1 2.0 )
        // how strong: where the numbers are taken to both sides of 0 at all
        : f gx ( __nth . nt scale 0 2.0 )
        ? & >= gx 0.0 < ( float_abs + ( __nth . nt bias 0 0.0 ) * 0.5 gx ) 1.0e-3 { = . m nrm_scale * 0.5 gx } {}
        : i t ? >= gy 0.0 ( tex_plain . k pool sc . nt source F . nt way ) ( tex_mix . k pool sc ( tex_channel . nt source 0 )
        @ TexChannel { . nt source 1 -1.0 1.0 F } ( tex_channel . nt source 2 ) ( tex_channel_of 1.0 ) 3 F . nt way )
        = . m nrm_tex ( __placed nt t w )
    } {}
    : UsTex at ( __tex s k q US_INPUTS_OCCLUSION )
    ? ( __usable k at w ) {
        : TexChannel shade ( __channel at . at channel )
        : i t ? & & == . at channel 0 == . shade scale 1.0 == . shade bias 0.0 ( tex_plain . k pool sc . at source F . at way )
        ( tex_mix . k pool sc shade ( tex_channel_of 1.0 ) ( tex_channel_of 1.0 ) ( tex_channel_of 1.0 ) 3 F . at way )
        = . m occ_tex ( __placed at t w )
    } {}
    : f ior ( __first ( __value s q US_INPUTS_IOR ) 1.5 )
    = . m ior ? & >= ior 1.0 <= ior 10.0 ior 1.5
    = . m coat ( f_clamp ( __first ( __value s q US_INPUTS_CLEARCOAT ) 0.0 ) 0.0 1.0 )
    = . m coat_rough ( f_clamp ( __first ( __value s q US_INPUTS_CLEARCOAT_ROUGHNESS ) 0.01 ) 0.0 1.0 )
    ? != 0.0 ( __first ( __value s q US_INPUTS_USE_SPECULAR_WORKFLOW ) 0.0 ) {
        // the reflection seen head-on is told, not the metalness
        : V3 c ( _us_color ( __value s q US_INPUTS_SPECULAR_COLOR ) ( v3_zero ) )
        : f top ( f_min 0.95 ( f_max . c x ( f_max . c y . c z ) ) )
        : f r ( float_sqrt top )
        = . m metallic 0.0
        = . m ior / + 1.0 r - 1.0 r
        ? > top 0.0 { = . m spec_tint ( v3_scale c / 1.0 ( f_max . c x ( f_max . c y . c z ) ) ) } { = . m spec 0.0 }
    } {}
    = . w number ( scene_material sc m )
    ^ w
}

// A channel of what a texture that cannot be had says to take instead, moved as
// its picture's would be; `or` where it says nothing.
@ __instead inout UsStage s UsPrim p i name UsTex x f or → f {
    ? . x there {} { ^ or }
    : ( Vec f ) v ( __value s . ( __source s p name ) p US_INPUTS_FALLBACK )
    ? <= ( vec_len [f] v ) . x channel { ^ or } {}
    ^ ( f_clamp + * ( vec_at [f] v . x channel ) ( __nth . x scale . x channel 1.0 ) ( __nth . x bias . x channel 0.0 ) 0.0 1.0 )
}

// Is there a picture, and a set of coordinates for it? A material has two.
@ __usable UsLooks k UsTex x UsWorn w → b {
    ? & . x there ( tex_there . k pool . x source ) {} { ^ F }
    ? | | == . x set 0 | == . w set0 0 == . w set0 . x set | == . w set1 0 == . w set1 . x set { ^ T } {}
    ( tex_lose . k pool . x source )
    ^ F
}

@ __lay UsTex x inout UsWorn w → TexLay { ^ @ TexLay { ( __placed x 0 w ) . x way } }

// What a texture that cannot be had says to take instead.
@ __fallback inout UsStage s UsPrim p i name V3 or → V3 {
    : UsEnd e ( __source s p name )
    ^ ? . e shader ( _us_color ( __value s . e p US_INPUTS_FALLBACK ) or ) or
}

// Is the colour the mesh's own?
@ __reads_color inout UsStage s UsPrim p → b {
    : UsEnd e ( __source s p US_INPUTS_DIFFUSE_COLOR )
    ? . e shader {} { ^ F }
    ^ ( __reads s e `displayColor` )
}

@ __reads inout UsStage s UsEnd e s name → b {
    ? . e shader {} { ^ F }
    : String v ( us_text . s names ( __word_at s . e p US_INPUTS_VARNAME ) )
    ^ != 0 ( nurl_str_eq ( string_data v ) name )
}
