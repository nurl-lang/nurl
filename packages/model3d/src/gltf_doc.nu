// model3d/gltf_doc.nu — the container of a glTF 2.0 file: its JSON, its buffers
// and the numbers in them.
//
// A `Gltf` is made whole and checked by _gl_open: every buffer is there, every
// view lies inside its buffer, compressed views are unpacked. After that it is
// only read. What goes wrong is kept in a `GlTrouble`, the first reason that is
// given; whoever calls asks ( _gl_bad e ) where it cannot go on.
//
// A small file may ask for the same numbers over and over. `room` is how many
// bytes of numbers may still be made, unpacked or read: 64 times what the file
// holds, and 16 MB. `pixels` is the same for pictures, which pack better:
// PICS_MOST times, and PICS_ROOM. A file beside the model counts once by what is
// in it, however often and by whatever names it is asked for: `seen`.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/dict.nu`
$ `stdlib/std/hash_keyed.nu`
$ `stdlib/std/encode.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/ext/json_doc.nu`
$ `budget.nu`
$ `files.nu`
$ `pics.nu`
$ `textscan.nu`
$ `gltf_meshopt.nu`

: GlTrouble { String why Budget budget i pixels ( Dict i ) seen }

@ _gl_trouble → GlTrouble { ^ @ GlTrouble { ( string_new ) ( budget_new 0 ) PICS_ROOM ( dict_new [i] ) } }

inline @ _gl_bad GlTrouble e → b { ^ != 0 ( string_len . e why ) }

@ _gl_fail inout GlTrouble e s why → v { ? ( _gl_bad e ) {} { ( string_push_str . e why why ) } }

// …with the number of what is wrong.
@ _gl_fail_at inout GlTrouble e s what i k s why → v {
    ? ( _gl_bad e ) { ^ } {}
    ( string_push_str . e why what )
    ( string_push_char . e why 32 )
    ( string_push_int . e why k )
    ( string_push_str . e why `: ` )
    ( string_push_str . e why why )
}

// Room for `n` bytes more; F when the file has asked for too much.
@ _gl_take inout GlTrouble e i n → b { ^ ( _gl_had e ( budget_take . e budget n ) ) }

// What came of asking the budget, as a reason.
@ _gl_had inout GlTrouble e b had → b {
    ? had {} { ( _gl_fail e `the same data is used so often that it unfolds to far more than the file holds` ) }
    ^ had
}

// n zeroes that the budget has room for; none where it has not, which is a reason.
@ _gl_f32s inout GlTrouble e i n → ( Vec f32 ) {
    : ( Vec f32 ) v ( budget_vec [f32] . e budget n 4 )
    : b _h ( _gl_had e ! . . e budget over )
    ^ v
}

@ _gl_u32s inout GlTrouble e i n → ( Vec u32 ) {
    : ( Vec u32 ) v ( budget_vec [u32] . e budget n 4 )
    : b _h ( _gl_had e ! . . e budget over )
    ^ v
}

// A value of the JSON that others name is looked through once more: its members
// count, for a small file may name a large one over and over.
@ _gl_visit inout GlTrouble e JsonAt v → v { : b _t ( _gl_take e * 8 ( json_at_len v ) ) }

// …for `n` bytes of pixels.
@ _gl_take_pixels inout GlTrouble e i n → b {
    ? | < n 0 > n . e pixels {
        ( _gl_fail e `its pictures are used so often, or are so large, that they unfold to far more than the file holds` )
        ^ F
    } {}
    = . e pixels - . e pixels n
    ^ T
}

// The file holds `bytes` more.
@ _gl_give inout GlTrouble e i bytes → v {
    ( budget_give . e budget bytes )
    = . e pixels + . e pixels * PICS_MOST bytes
}

// The bytes of a picture that stands in a file of its own.
@ _gl_give_picture inout GlTrouble e ( Slice u ) v → v {
    : ~ String key ( string_new )
    ( string_push_int key ( slice_len [u] v ) ) ( string_push_char key 32 ) ( string_push_int key ( hash_untrusted_bytes v ) )
    ? ( dict_set [i] . e seen ( string_data key ) 1 ) { = . e pixels + . e pixels * PICS_MOST ( slice_len [u] v ) } {}
}

// `src`: -1 the binary chunk, 0 … a buffer in `own`, -2 a buffer that is not
// there (one that only holds what a view has compressed, too).
: GlView { i src i off i len i stride }

: Gltf {
    JsonDoc d
    ( Slice u ) bin
    ( Vec ( Vec u ) ) own
    ( Vec GlView ) views
    ( Vec JsonAt ) accs
    Around around
}

// ── JSON ──

inline @ _gl_get JsonDoc d JsonAt v s key → ?JsonAt { ^ ( json_doc_get d v key ) }

// An object's member, or a value that has nothing in it.
@ _gl_at JsonDoc d JsonAt v s key → JsonAt { ^ ?? ( json_doc_get d v key ) { T x → x F → ( _gl_no ) } }

// A value that is nothing: every question about it is answered as for none.
@ _gl_no → JsonAt { ^ @ JsonAt { 0 0 0 } }

@ _gl_has JsonDoc d JsonAt v s key → b { ^ ?? ( json_doc_get d v key ) { T _ → T F → F } }

@ _gl_f JsonDoc d JsonAt v f or → f { ^ ?? ( json_doc_num d v ) { T x → x F _ → or } }

@ _gl_num JsonDoc d JsonAt v s key f or → f {
    ^ ?? ( json_doc_get d v key ) { T x → ( _gl_f d x or ) F → or }
}

// A whole number up to 2^53, `or` for anything else.
@ _gl_i JsonDoc d JsonAt v i or → i {
    : f x ( _gl_f d v -0.5 )
    ? & & == x ( float_floor x ) >= x -9007199254740992.0 <= x 9007199254740992.0 { ^ # i x } {}
    ^ or
}

@ _gl_int JsonDoc d JsonAt v s key i or → i {
    ^ ?? ( json_doc_get d v key ) { T x → ( _gl_i d x or ) F → or }
}

// bounded: NAME_MOST bytes for each value it is asked of; what is kept for many is budget_name's
@ _gl_name JsonDoc d JsonAt v → String { ^ ( _tx_name ( json_doc_str d ( _gl_at d v `name` ) ) ) }

// bounded: a text of the file, asked for once
@ _gl_text JsonDoc d JsonAt v s key → String { ^ ( _tx_string ( json_doc_str d ( _gl_at d v key ) ) ) }

@ _gl_flag JsonDoc d JsonAt v s key b or → b {
    ^ ?? ( json_doc_get d v key ) { T x → ( json_at_bool x ) F → or }
}

// The numbers of an array, `n` of them; `or` for those that are not there.
@ _gl_nums JsonDoc d JsonAt v s key i n f or → ( Vec f ) {
    // bounded: n is the reader's own, 16 at most
    : ( Vec f ) out ( vec_with_cap [f] n )
    : JsonAt a ( _gl_at d v key )
    : i have ( json_at_len a )
    : ~ JsonAt m ( json_doc_first d a )
    : ~ i k 0
    ~ < k n {
        ? < k have { ( vec_push [f] out ( _gl_f d m or ) ) = m ( json_doc_next d m ) } { ( vec_push [f] out or ) }
        = k + k 1
    }
    ^ out
}

// The elements of an array, to go to each at once.
@ _gl_list JsonDoc d JsonAt v s key → ( Vec JsonAt ) {
    : JsonAt a ( _gl_at d v key )
    : i n ( json_at_len a )
    // bounded: as many as the array has elements, two bytes each in the file
    : ( Vec JsonAt ) out ( vec_with_cap [JsonAt] n )
    : ~ JsonAt m ( json_doc_first d a )
    : ~ i k 0
    ~ < k n { ( vec_push [JsonAt] out m ) = m ( json_doc_next d m ) = k + k 1 }
    ^ out
}

@ _gl_nth ( Vec JsonAt ) all i k → JsonAt { ^ ?? ( vec_get [JsonAt] all k ) { T x → x F → ( _gl_no ) } }

// extensions.<name>
@ _gl_ext JsonDoc d JsonAt v s name → ?JsonAt { ^ ( json_doc_get d ( _gl_at d v `extensions` ) name ) }

// ── what a URI names ──

// The bytes behind a URI: its own, or those of a file around the model.
@ _gl_uri Around around ( Slice u ) uri → ?( Vec u ) {
    : i n ( slice_len [u] uri )
    ? ( _tx_is uri 0 `data:` ) {
        : ~ i c 5
        ~ & < c n != ( slice_byte uri c ) 44 { = c + c 1 }
        ? >= c n { ^ @ ?( Vec u ) { F } } {}
        : String text ( string_from_slice uri + c 1 - - n c 1 )
        // bounded: the text of one address in the file
        ? & >= c 11 ( _tx_is uri - c 6 `base64` ) {} { ^ @ ?( Vec u ) { T ( slice_to_vec [u] ( string_bytes text ) ) } }
        ^ ?? ( b64_decode_vec ( string_data text ) ) { T v → @ ?( Vec u ) { T v } F _ → @ ?( Vec u ) { F } }
    } {}
    : String name ( _uri_plain uri )
    ^ ( around_open around ( string_data name ) )
}

// ── opening ──

: GlParts { ( Slice u ) json ( Slice u ) bin }

// A GLB's two chunks, or the whole of a text.
@ __parts ( Slice u ) b inout GlTrouble e → GlParts {
    : ( Slice u ) none ( slice_window [u] b 0 0 )
    : i n ( slice_len [u] b )
    ? ! ( _tx_is b 0 `glTF` ) {
        : i skip ? & & == ( slice_byte b 0 ) 239 == ( slice_byte b 1 ) 187 == ( slice_byte b 2 ) 191 3 0
        ^ @ GlParts { ( slice_window [u] b skip - n skip ) none }
    } {}
    ? < n 20 { ( _gl_fail e `the file ends in its header` ) ^ @ GlParts { none none } } {}
    ? != ( slice_u32_le b 4 ) 2 { ( _gl_fail e `a GLB of a version other than 2` ) ^ @ GlParts { none none } } {}
    : i total ( slice_u32_le b 8 )
    ? > total n { ( _gl_fail e `the file is shorter than its header says` ) ^ @ GlParts { none none } } {}
    : ~ ( Slice u ) json none
    : ~ ( Slice u ) bin none
    : ~ i at 12
    : ~ i k 0
    ~ <= + at 8 total {
        : i len ( slice_u32_le b at )
        : i kind ( slice_u32_le b + at 4 )
        ? > len - total + at 8 { ( _gl_fail e `a chunk is longer than the file` ) ^ @ GlParts { none none } } {}
        ? & == k 0 != kind 0x4E4F534A { ( _gl_fail e `the first chunk is not JSON` ) ^ @ GlParts { none none } } {}
        ? == k 0 { = json ( slice_window [u] b + at 8 len ) } {}
        ? & == k 1 == kind 0x004E4942 { = bin ( slice_window [u] b + at 8 len ) } {}
        = at + + at 8 len
        = k + k 1
    }
    ^ @ GlParts { json bin }
}

@ __known s name → b {
    : ~ b ok F
    : s all ` KHR_lights_punctual KHR_materials_transmission KHR_materials_ior KHR_materials_volume KHR_materials_clearcoat KHR_materials_sheen KHR_materials_specular KHR_materials_anisotropy KHR_materials_emissive_strength KHR_materials_unlit KHR_materials_diffuse_transmission KHR_materials_pbrSpecularGlossiness KHR_texture_transform KHR_mesh_quantization KHR_node_visibility KHR_draco_mesh_compression EXT_mesh_gpu_instancing EXT_meshopt_compression KHR_meshopt_compression `
    : String w ( string_from ` ` )
    ( string_push_str w name ) ( string_push_char w 32 )
    ^ != 0 ( nurl_str_len ? >= ( nurl_str_find all ( string_data w ) ) 0 `y` `` )
}

@ _gl_open ( Slice u ) bytes Around around inout GlTrouble e → ?Gltf {
    : GlParts p ( __parts bytes e )
    ? ( _gl_bad e ) { ^ @ ?Gltf { F } } {}
    ?? ( json_doc . p json ) {
        F _ → { ( _gl_fail e `it is not JSON that can be read` ) ^ @ ?Gltf { F } }
        T d → {
            : JsonAt root ( json_doc_root d )
            : JsonAt asset ( _gl_at d root `asset` )
            : ( Slice u ) version ( json_doc_str d ( _gl_at d asset `version` ) )
            ? ( _tx_is version 0 `2.` ) {} { ( _gl_fail e `not glTF 2 (asset.version)` ) ^ @ ?Gltf { F } }
            : ( Vec JsonAt ) all_extensionsrequired ( _gl_list d root `extensionsRequired` )
            ~ x all_extensionsrequired {
                // bounded: the names of the extensions the file needs
                : String name ( _tx_string ( json_doc_str d x ) )
                ? ( __known ( string_data name ) ) {} {
                    : ~ String w ( string_from `it needs the extension ` )
                    ( string_append w name )
                    ( string_push_str w `, which is not read` )
                    ( _gl_fail e ( string_data w ) )
                    ^ @ ?Gltf { F }
                }
            }
            ( _gl_give e ( slice_len [u] bytes ) )
            : ~ ( Vec ( Vec u ) ) own ( vec_new [( Vec u )] )
            : ~ ( Vec GlView ) bufs ( vec_new [GlView] )
            ( __buffers d root . p bin around own bufs e )
            : ~ ( Vec GlView ) views ( vec_new [GlView] )
            ( __views d root . p bin own bufs views e )
            ? ( _gl_bad e ) { ^ @ ?Gltf { F } } {}
            // bounded: the reader's own
            ^ @ ?Gltf { T @ Gltf { d . p bin own views ( _gl_list d root `accessors` ) ( mem_dup around ) } }
        }
    }
}

@ __buffers JsonDoc d JsonAt root ( Slice u ) bin Around around ( Vec ( Vec u ) ) own ( Vec GlView ) bufs inout GlTrouble e → v {
    : ~ i k 0
    : ( Vec JsonAt ) all_buffers ( _gl_list d root `buffers` )
    ~ x all_buffers {
        : i len ( _gl_int d x `byteLength` -1 )
        ? < len 0 { ( _gl_fail_at e `buffer` k `no byteLength` ) ^ } {}
        ?? ( _gl_get d x `uri` ) {
            T uri → {
                ?? ( _gl_uri around ( json_doc_str d uri ) ) {
                    T v → {
                        ? < ( vec_len [u] v ) len { ( _gl_fail_at e `buffer` k `it is shorter than its byteLength` ) ^ } {}
                        // (the same bytes under another name are not kept twice)
                        : ~ i at 0
                        ~ & < at ( vec_len [( Vec u )] own ) ! ( slice_bytes_eq ( slice_from_vec [u] ( vec_at [( Vec u )] own at ) ) ( slice_from_vec [u] v ) ) { = at + at 1 }
                        ( vec_push [GlView] bufs @ GlView { at 0 len 0 } )
                        ? < at ( vec_len [( Vec u )] own ) { ? ( _gl_take e ( vec_len [u] v ) ) {} { ^ } } {
                            ( _gl_give e ( vec_len [u] v ) )
                            ( vec_push [( Vec u )] own v )
                        }
                    }
                    F → {
                        : ~ String w ( string_from `cannot read its file ` )
                        : ( Slice u ) u ( json_doc_str d uri )
                        ( string_push_window w u 0 ? > ( slice_len [u] u ) 80 80 ( slice_len [u] u ) )
                        ( _gl_fail_at e `buffer` k ( string_data w ) )
                        ^
                    }
                }
            }
            F → {
                // the binary chunk, or nothing at all: a stand-in for data
                // that is there only compressed
                ? & == k 0 > ( slice_len [u] bin ) 0 {
                    ? > len ( slice_len [u] bin ) { ( _gl_fail_at e `buffer` k `the binary chunk is shorter than its byteLength` ) ^ } {}
                    ( vec_push [GlView] bufs @ GlView { -1 0 len 0 } )
                } { ( vec_push [GlView] bufs @ GlView { -2 0 len 0 } ) }
            }
        }
        = k + k 1
    }
}

@ __range JsonDoc d JsonAt x ( Vec GlView ) bufs i k inout GlTrouble e → GlView {
    : i buf ( _gl_int d x `buffer` -1 )
    : i off ( _gl_int d x `byteOffset` 0 )
    : i len ( _gl_int d x `byteLength` -1 )
    : i stride ( _gl_int d x `byteStride` 0 )
    ?? ( vec_get [GlView] bufs buf ) {
        T b → {
            ? | | < off 0 < len 0 > len - . b len off { ( _gl_fail_at e `bufferView` k `it reaches past its buffer` ) } {}
            ? | < stride 0 > stride 65536 { ( _gl_fail_at e `bufferView` k `its byteStride is out of range` ) } {}
            ^ @ GlView { . b src off len stride }
        }
        F → { ( _gl_fail_at e `bufferView` k `its buffer is not there` ) ^ @ GlView { -2 0 0 0 } }
    }
}

@ __views JsonDoc d JsonAt root ( Slice u ) bin ( Vec ( Vec u ) ) own ( Vec GlView ) bufs ( Vec GlView ) views inout GlTrouble e → v {
    ? ( _gl_bad e ) { ^ } {}
    : ~ i k 0
    : ( Vec JsonAt ) all_bufferviews ( _gl_list d root `bufferViews` )
    ~ x all_bufferviews {
        : ?JsonAt a ( _gl_ext d x `EXT_meshopt_compression` )
        : ?JsonAt z ?? a { T v → @ ?JsonAt { T v } F → ( _gl_ext d x `KHR_meshopt_compression` ) }
        ?? z {
            T c → {
                : GlView r ( __range d c bufs k e )
                : i count ( _gl_int d c `count` -1 )
                : i stride . r stride
                ? ( _gl_bad e ) { ^ } {}
                ? < . r src -1 { ( _gl_fail_at e `bufferView` k `its compressed data is not there` ) ^ } {}
                // (no byte of the packed form stands for more than 1024)
                ? | | | < count 0 < stride 1 > stride 256 > count / * 1024 + . r len 1 stride { ( _gl_fail_at e `bufferView` k `a compressed size that cannot be` ) ^ } {}
                ? ( _gl_take e * count stride ) {} { ^ }
                : ~ ( Vec u ) out ( vec_new [u] )
                {
                    : ( Slice u ) all ? < . r src 0 bin ( slice_from_vec [u] ( vec_at [( Vec u )] own . r src ) )
                    : ( Slice u ) packed ( slice_window [u] all . r off . r len )
                    : String mode ( _gl_text d c `mode` )
                    : String filter ( _gl_text d c `filter` )
                    = out ( _meshopt_unpack packed count stride ( string_data mode ) ( string_data filter ) )
                }
                ? != ( vec_len [u] out ) * count stride { ( _gl_fail_at e `bufferView` k `its compressed data is damaged` ) ^ } {}
                ( vec_push [GlView] views @ GlView { ( vec_len [( Vec u )] own ) 0 ( vec_len [u] out ) stride } )
                ( vec_push [( Vec u )] own out )
            }
            F → {
                : GlView r ( __range d x bufs k e )
                ? ( _gl_bad e ) { ^ } {}
                ( vec_push [GlView] views r )
            }
        }
        = k + k 1
    }
}

// The bytes of a view; none where its buffer is not there.
@ _gl_view_bytes Gltf g i k inout GlTrouble e → ( Slice u ) {
    ?? ( vec_get [GlView] . g views k ) {
        T w → {
            ? == . w src -1 { ^ ( slice_window [u] . g bin . w off . w len ) } {}
            ? >= . w src 0 { ^ ( slice_window [u] ( slice_from_vec [u] ( vec_at [( Vec u )] . g own . w src ) ) . w off . w len ) } {}
            ( _gl_fail_at e `bufferView` k `its buffer holds nothing` )
        }
        F → { ( _gl_fail_at e `bufferView` k `it is not there` ) }
    }
    ^ ( slice_window [u] . g bin 0 0 )
}

// ── accessors ──

// `view` -1: zeros. `kind` is glTF's componentType, `size` its bytes.
: GlAcc { i view i off i count i comps i kind i size b norm i stride b sparse JsonAt at i num }

@ _gl_kind_size i kind → i {
    ? | == kind 5120 == kind 5121 { ^ 1 } {}
    ? | == kind 5122 == kind 5123 { ^ 2 } {}
    ? | == kind 5125 == kind 5126 { ^ 4 } {}
    ^ 0
}

@ __comps ( Slice u ) t → i {
    ? ( _tx_eq t `SCALAR` ) { ^ 1 } {}
    ? ( _tx_eq t `VEC2` ) { ^ 2 } {}
    ? ( _tx_eq t `VEC3` ) { ^ 3 } {}
    ? ( _tx_eq t `VEC4` ) { ^ 4 } {}
    ? ( _tx_eq t `MAT2` ) { ^ 4 } {}
    ? ( _tx_eq t `MAT3` ) { ^ 9 } {}
    ? ( _tx_eq t `MAT4` ) { ^ 16 } {}
    ^ 0
}

@ _gl_acc_none → GlAcc { ^ @ GlAcc { -1 0 0 1 5126 4 F 4 F ( _gl_no ) -1 } }

// Accessor `k`, checked: all of it lies in its view.
@ _gl_acc Gltf g i k inout GlTrouble e → GlAcc {
    ?? ( vec_get [JsonAt] . g accs k ) {
        F → { ( _gl_fail_at e `accessor` k `it is not there` ) }
        T x → {
            ( _gl_visit e x )
            ? ( _gl_bad e ) { ^ ( _gl_acc_none ) } {}
            : i kind ( _gl_int . g d x `componentType` 0 )
            : i size ( _gl_kind_size kind )
            : i comps ( __comps ( json_doc_str . g d ( _gl_at . g d x `type` ) ) )
            : i count ( _gl_int . g d x `count` -1 )
            : i off ( _gl_int . g d x `byteOffset` 0 )
            ? | == size 0 == comps 0 { ( _gl_fail_at e `accessor` k `a type of number that there is not` ) ^ ( _gl_acc_none ) } {}
            ? | | < count 0 < off 0 > count 4294967295 { ( _gl_fail_at e `accessor` k `its count or byteOffset is out of range` ) ^ ( _gl_acc_none ) } {}
            : i elem * size comps
            : ~ i stride elem
            : i view ( _gl_int . g d x `bufferView` -1 )
            ? >= view 0 {
                ?? ( vec_get [GlView] . g views view ) {
                    T w → {
                        ? > . w stride 0 { = stride . w stride } {}
                        ? & > count 0 | > + off elem . w len > - count 1 / - - . w len off elem stride {
                            ( _gl_fail_at e `accessor` k `it reaches past its bufferView` )
                            ^ ( _gl_acc_none )
                        } {}
                    }
                    F → { ( _gl_fail_at e `accessor` k `its bufferView is not there` ) ^ ( _gl_acc_none ) }
                }
            } {}
            : ?JsonAt sp ( _gl_get . g d x `sparse` )
            ^ @ GlAcc { view off count comps kind size ( _gl_flag . g d x `normalized` F ) stride ?? sp { T _ → T F → F } x k }
        }
    }
    ^ ( _gl_acc_none )
}

// One number, as it is stored.
inline @ _gl_raw ( Slice u ) b i at i kind → i {
    ? == kind 5121 { ^ # i ( slice_at [u] b at ) } {}
    ? == kind 5123 { ^ ( slice_u16_le b at ) } {}
    ? == kind 5125 { ^ ( slice_u32_le b at ) } {}
    ? == kind 5120 { : i v # i ( slice_at [u] b at ) ^ - v * 2 & v 128 } {}
    : i v ( slice_u16_le b at )
    ^ - v * 2 & v 32768
}

inline @ _gl_one ( Slice u ) b i at i kind b norm → f {
    ? == kind 5126 { ^ # f ( bits_to_f32 ( slice_u32_le b at ) ) } {}
    : f v # f ( _gl_raw b at kind )
    ? ! norm { ^ v } {}
    ? == kind 5121 { ^ / v 255.0 } {}
    ? == kind 5123 { ^ / v 65535.0 } {}
    ? == kind 5125 { ^ / v 4294967295.0 } {}
    : f m ? == kind 5120 / v 127.0 / v 32767.0
    ^ ? < m -1.0 -1.0 m
}

simd @ _gl_f32_run ( Slice u ) b i off i n ( Slice f32 ) out → v {
    : ( Slice u ) w ( slice_window [u] b off * 4 n )
    : ( Slice f32 ) q ( slice_prefix [f32] out n )
    : ~ i k 0
    ~ < k n { ( slice_put [f32] q k ( bits_to_f32 ( slice_u32_le w * 4 k ) ) ) = k + k 1 }
}

inline @ __rows ( Slice u ) b GlAcc a ( Slice f32 ) out i kind b norm → v {
    : i n . a count
    : i c . a comps
    : i step . a stride
    : i size . a size
    : ~ i k 0
    ~ < k n {
        : ( Slice u ) row ( slice_window [u] b + . a off * k step * c size )
        : ( Slice f32 ) to ( slice_window [f32] out * k c c )
        : ~ i j 0
        ~ < j c { ( slice_put [f32] to j # f32 ( _gl_one row * j size kind norm ) ) = j + j 1 }
        = k + k 1
    }
}

// The numbers of an accessor as floats, normalised where it says so.
@ _gl_floats Gltf g GlAcc a inout GlTrouble e → ( Vec f32 ) {
    : i n * . a count . a comps
    ? ( _gl_bad e ) { ^ ( vec_new [f32] ) } {}
    : ( Vec f32 ) out ( _gl_f32s e n )
    ? ( _gl_bad e ) { ^ out } {}
    : ( Slice f32 ) o ( slice_from_vec [f32] out )
    ? & >= . a view 0 > n 0 {
        : ( Slice u ) b ( _gl_view_bytes g . a view e )
        ? ( _gl_bad e ) { ^ out } {}
        : i kind . a kind
        ? & == kind 5126 == . a stride * 4 . a comps { ( _gl_f32_run b . a off n o ) } ? == kind 5126 { ( __rows b a o 5126 F ) } ? == kind 5121 { ( __rows b a o 5121 . a norm ) } ? == kind 5123 { ( __rows b a o 5123 . a norm ) } ? == kind 5120 { ( __rows b a o 5120 . a norm ) } ? == kind 5122 { ( __rows b a o 5122 . a norm ) } { ( __rows b a o 5125 . a norm ) }
    } {}
    ? . a sparse {
        : ( Slice u ) none ( slice_window [u] . g bin 0 0 )
        : GlSparse s ( __sparse g a e )
        ? ( _gl_bad e ) { ^ out } {}
        : ( Slice u ) v ( _gl_view_bytes g . s view e )
        : ~ i k 0
        ~ < k ( vec_len [i] . s places ) {
            : i to * ( vec_at [i] . s places k ) . a comps
            : ~ i j 0
            ~ < j . a comps {
                ( slice_put [f32] o + to j # f32 ( _gl_one v + . s off * . a size + * k . a comps j . a kind . a norm ) )
                = j + j 1
            }
            = k + k 1
        }
    } {}
    ^ out
}

// …as whole numbers.
@ _gl_ints Gltf g GlAcc a inout GlTrouble e → ( Vec u32 ) {
    : i n * . a count . a comps
    ? ( _gl_bad e ) { ^ ( vec_new [u32] ) } {}
    ? == . a kind 5126 { ( _gl_fail_at e `accessor` . a num `floats where whole numbers belong` ) ^ ( vec_new [u32] ) } {}
    : ( Vec u32 ) out ( _gl_u32s e n )
    ? ( _gl_bad e ) { ^ out } {}
    : ( Slice u32 ) o ( slice_from_vec [u32] out )
    ? & >= . a view 0 > n 0 {
        : ( Slice u ) b ( _gl_view_bytes g . a view e )
        ? ( _gl_bad e ) { ^ out } {}
        ? & == . a stride * . a size . a comps & >= . a kind 5121 != . a kind 5122 {
            : ( Slice u ) w ( slice_window [u] b . a off * n . a size )
            ? == . a size 4 { ( __run32 w o n ) } ? == . a size 2 { ( __run16 w o n ) } { ( __run8 w o n ) }
        } {
            : ~ i k 0
            ~ < k . a count {
                : ~ i j 0
                ~ < j . a comps {
                    ( slice_put [u32] o + * k . a comps j # u32 ( _gl_raw b + + . a off * k . a stride * j . a size . a kind ) )
                    = j + j 1
                }
                = k + k 1
            }
        }
    } {}
    ? . a sparse {
        : GlSparse s ( __sparse g a e )
        ? ( _gl_bad e ) { ^ out } {}
        : ( Slice u ) v ( _gl_view_bytes g . s view e )
        : ~ i k 0
        ~ < k ( vec_len [i] . s places ) {
            : i to * ( vec_at [i] . s places k ) . a comps
            : ~ i j 0
            ~ < j . a comps { ( slice_put [u32] o + to j # u32 ( _gl_raw v + . s off * . a size + * k . a comps j . a kind ) ) = j + j 1 }
            = k + k 1
        }
    } {}
    ^ out
}

simd @ __run32 ( Slice u ) w ( Slice u32 ) o i n → v {
    : ( Slice u32 ) q ( slice_prefix [u32] o n )
    : ~ i k 0
    ~ < k n { ( slice_put [u32] q k # u32 ( slice_u32_le w * 4 k ) ) = k + k 1 }
}

simd @ __run16 ( Slice u ) w ( Slice u32 ) o i n → v {
    : ( Slice u32 ) q ( slice_prefix [u32] o n )
    : ~ i k 0
    ~ < k n { ( slice_put [u32] q k # u32 ( slice_u16_le w * 2 k ) ) = k + k 1 }
}

simd @ __run8 ( Slice u ) w ( Slice u32 ) o i n → v {
    : ( Slice u32 ) q ( slice_prefix [u32] o n )
    : ~ i k 0
    ~ < k n { ( slice_put [u32] q k # u32 ( slice_at [u] w k ) ) = k + k 1 }
}

// Which elements a sparse accessor replaces, and where the new ones are.
: GlSparse { ( Vec i ) places i view i off }

@ __sparse Gltf g GlAcc a inout GlTrouble e → GlSparse {
    : JsonAt sp ( _gl_at . g d . a at `sparse` )
    : i n ( _gl_int . g d sp `count` -1 )
    : JsonAt ix ( _gl_at . g d sp `indices` )
    : JsonAt va ( _gl_at . g d sp `values` )
    : i iview ( _gl_int . g d ix `bufferView` -1 )
    : i ioff ( _gl_int . g d ix `byteOffset` 0 )
    : i kind ( _gl_int . g d ix `componentType` 0 )
    : i view ( _gl_int . g d va `bufferView` -1 )
    : i off ( _gl_int . g d va `byteOffset` 0 )
    : i isize ( _gl_kind_size kind )
    : GlSparse out @ GlSparse { ( vec_new [i] ) view off }
    ? | | | | < n 0 > n . a count & != kind 5121 & != kind 5123 != kind 5125 < ioff 0 < off 0 {
        ( _gl_fail_at e `accessor` . a num `its sparse part makes no sense` )
        ^ out
    } {}
    : ( Slice u ) ib ( _gl_view_bytes g iview e )
    : ( Slice u ) vb ( _gl_view_bytes g view e )
    ? ( _gl_bad e ) { ^ out } {}
    ? | > * n isize - ( slice_len [u] ib ) ioff > * n * . a size . a comps - ( slice_len [u] vb ) off {
        ( _gl_fail_at e `accessor` . a num `its sparse part reaches past its bufferView` )
        ^ out
    } {}
    : ~ i k 0
    ~ < k n {
        : i p ( _gl_raw ib + ioff * k isize kind )
        ? >= p . a count { ( _gl_fail_at e `accessor` . a num `its sparse part replaces an element that is not there` ) ^ out } {}
        ( vec_push [i] . out places p )
        = k + k 1
    }
    ^ out
}
