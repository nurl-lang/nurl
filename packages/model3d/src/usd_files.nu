// model3d/usd_files.nu — the files of a USD stage: which file a name means, told
// from the file it stands in, opened once each; and usdz archives, whose files
// lie in them as they are.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `files.nu`
$ `usd_names.nu`
$ `usd_layer.nu`
$ `usd_text.nu`
$ `usd_crate.nu`

// A file by its name; `pack` is the archive it lies in, -1 for none.
: UsNamed { i name i pack i place }

: UsPack { i first ( Vec UsNamed ) inside }

// `origin` of a layer: its name and its archive.
: UsOpen { UsFiles files ( Vec UsPack ) packs ( Vec UsNamed ) known Around around }

@ us_open ( Slice u ) main Around around → UsOpen {
    : UsFiles f @ UsFiles { main ( vec_new [( Vec u )] ) ( vec_new [UsPlace] ) }
    ( vec_push [UsPlace] . f places @ UsPlace { -1 0 ( slice_len [u] main ) } )
    ^ @ UsOpen { f ( vec_new [UsPack] ) ( vec_new [UsNamed] ) around }
}

// `name` as a file beside `base` names it, without `.` and what `..` undoes.
@ us_joined String base String name → String {
    : ( Vec String ) out ( vec_new [String] )
    : ( Slice u ) n ( string_bytes name )
    : b rooted == ( slice_byte n 0 ) 47
    ? rooted {} {
        : ( Vec String ) b0 ( string_split base `/` )
        : ~ i k 0
        ~ < + k 1 ( vec_len [String] b0 ) { ( __step_into out ( vec_at [String] b0 k ) ) = k + k 1 }
    }
    : ( Vec String ) parts ( string_split ( string_replace name `\\` `/` ) `/` )
    ~ p parts { ( __step_into out p ) }
    : String j ( string_join out `/` )
    ? ! rooted { ^ j } {}
    : ~ String r ( string_from `/` )
    ( string_append r j )
    ^ r
}

@ __step_into ( Vec String ) out String part → v {
    ? | == 0 ( string_len part ) != 0 ( nurl_str_eq ( string_data part ) `.` ) { ^ } {}
    ? != 0 ( nurl_str_eq ( string_data part ) `..` ) {
        : i n ( vec_len [String] out )
        ? & > n 0 == 0 ( nurl_str_eq ( string_data ( vec_at [String] out - n 1 ) ) `..` ) { : b _t ( vec_truncate [String] out - n 1 ) ^ } {}
    } {}
    // bounded: the parts of one path
    ( vec_push [String] out ( string_clone part ) )
}

// ── archives ──

@ us_is_zip ( Slice u ) b → b { ^ & & == ( slice_byte b 0 ) 80 == ( slice_byte b 1 ) 75 & == ( slice_byte b 2 ) 3 == ( slice_byte b 3 ) 4 }

// The files of an archive in the place `at`, by its central directory. A file
// that is packed is not taken: usdz has none.
@ __pack inout UsOpen o i at inout UsNames n inout UsState e → i {
    : UsPlace whole ( vec_at [UsPlace] . . o files places at )
    : ( Slice u ) b ( us_bytes . o files at )
    : i len ( slice_len [u] b )
    : ( Vec UsNamed ) inside ( vec_new [UsNamed] )
    : ( Vec UsPlace ) found ( vec_new [UsPlace] )
    : i pack ( vec_len [UsPack] . o packs )
    : i base ( vec_len [UsPlace] . . o files places )
    // the end record stands in the last 64 kB
    : ~ i end - len 22
    ~ & & >= end 0 > end - len 65557 != ( slice_u32_le b ? < end 0 0 end ) 0x06054b50 { = end - end 1 }
    ? | < end 0 != ( slice_u32_le b ? < end 0 0 end ) 0x06054b50 { ( us_fail e `the archive has no directory` ) ^ -1 } {}
    : i count ( slice_u16_le b + end 10 )
    : ~ i p ( slice_u32_le b + end 16 )
    : ~ i k 0
    ~ < k count {
        ? | > + p 46 len != ( slice_u32_le b p ) 0x02014b50 { ( us_fail_at e `the archive's directory is damaged` p ) ^ -1 } {}
        : i method ( slice_u16_le b + p 10 )
        : i size ( slice_u32_le b + p 24 )
        : i nl ( slice_u16_le b + p 28 )
        : i head ( slice_u32_le b + p 42 )
        ? | > + + p 46 nl len > + head 30 len { ( us_fail_at e `the archive's directory is damaged` p ) ^ -1 } {}
        : i from + + + head 30 ( slice_u16_le b + head 26 ) ( slice_u16_le b + head 28 )
        ? & == method 0 <= + from size len {
            ( vec_push [UsNamed] inside @ UsNamed { ( us_name n ( slice_window [u] b + p 46 nl ) ) pack + base ( vec_len [UsPlace] found ) } )
            ( vec_push [UsPlace] found @ UsPlace { . whole whole + . whole from from size } )
        } {}
        = p + + + + p 46 nl ( slice_u16_le b + p 30 ) ( slice_u16_le b + p 32 )
        = k + k 1
    }
    ( vec_extend [UsPlace] . . o files places found )
    : i first ? > ( vec_len [UsNamed] inside ) 0 . ( vec_at [UsNamed] inside 0 ) place -1
    ( vec_push [UsPack] . o packs @ UsPack { first inside } )
    ^ pack
}

// ── opening ──

// The place of a file: in the archive its asker lies in, else beside the model.
// -1 where it is not to be had.
@ us_find inout UsOpen o i pack String path inout UsNames n → UsNamed {
    : i name ( us_name n ( string_bytes path ) )
    ? >= pack 0 {
        ~ x . ( vec_at [UsPack] . o packs pack ) inside { ? == . x name name { ^ x } {} }
        ^ @ UsNamed { name pack -1 }
    } {}
    ~ x . o known { ? == . x name name { ^ x } {} }
    : ~ UsNamed r @ UsNamed { name -1 -1 }
    ?? ( around_open . o around ( string_data path ) ) {
        T v → {
            = . r place ( vec_len [UsPlace] . . o files places )
            ( vec_push [UsPlace] . . o files places @ UsPlace { ( vec_len [( Vec u )] . . o files beside ) 0 ( vec_len [u] v ) } )
            ( vec_push [( Vec u )] . . o files beside v )
        }
        F → {}
    }
    ( vec_push [UsNamed] . o known r )
    ^ r
}

// The layer in a place, whatever form it has; of an archive its first file.
// `origin` gets where the layer lies.
@ us_load inout UsOpen o inout UsNamed origin inout UsNames n inout UsState e → UsLayer {
    ? ( us_is_zip ( us_bytes . o files . origin place ) ) {
        : i pack ( __pack o . origin place n e )
        ? < pack 0 { ^ ( us_layer 0 F ) } {}
        : ( Vec UsNamed ) inside . ( vec_at [UsPack] . o packs pack ) inside
        ? == 0 ( vec_len [UsNamed] inside ) { ( us_fail e `the archive is empty` ) ^ ( us_layer 0 F ) } {}
        : UsNamed first ( vec_at [UsNamed] inside 0 )
        = . origin name . first name
        = . origin pack . first pack
        = . origin place . first place
    } {}
    : i place . origin place
    : ( Slice u ) b ( us_bytes . o files place )
    ? ( us_is_crate b ) { ^ ( us_read_crate b place n e ) } {}
    ? ( us_is_text b ) { ^ ( us_read_text b place n e ) } {}
    ( us_fail e `it is not a USD file` )
    ^ ( us_layer place F )
}
