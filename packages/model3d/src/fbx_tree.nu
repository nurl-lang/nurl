// model3d/fbx_tree.nu — an FBX file as what it is made of: records with a name,
// properties and records inside, from the binary form (7.1 … 7.7, 32- and
// 64-bit offsets) or the ASCII one.
//
// Arrays stay in the file until they are asked for. `room` is how many bytes
// they may still unfold to, so that a small file cannot ask for much.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/ext/compress.nu`
$ `textscan.nu`
$ `budget.nu`

// How a property is held:
//   I  a: a whole number         F  a: the bits of a double
//   S  a: where, b: how long     (text; in ASCII files with its escapes)
//   d f l i b  a: where, b: how many, c: bytes when deflated, -1 when plain
//   t  a: where, b: how many     (an ASCII array: numbers with commas)
: FbProp { i kind i a i b i c }

// A record: its name, its properties, the first record inside it and the next
// one beside it (-1: none).
: FbRec { i name i name_len i props i nprops i child i next }

: FbDoc {
    ( Slice u ) src
    b ascii
    i version
    ( Vec FbRec ) recs  // 0 holds the file's top records
    ( Vec FbProp ) props
    TxTens tens
}

// What went wrong first, what the file may still ask for, and how many
// links from what moves to what is moved may still be followed: a file that
// shares nothing has written each of them out, in more than 16 bytes.
: FbState { String why Budget ask i links }

: s FB_OVER `the arrays unfold to far more than the file holds`

@ fb_state ( Slice u ) src → FbState { ^ @ FbState { ( string_new ) ( budget_from PACKED_LEAST ( slice_len [u] src ) ) + 100000 / ( slice_len [u] src ) 16 } }

@ fb_bad FbState e → b { ^ > ( string_len . e why ) 0 }

// One link more; F when the file shares its curves far too often.
@ fb_link inout FbState e → b {
    ? < . e links 1 { ( fb_fail e `its curves are shared so often that they unfold to far more than the file holds` ) ^ F } {}
    = . e links - . e links 1
    ^ T
}

@ fb_fail inout FbState e s why → v { ? ( fb_bad e ) {} { ( string_push_str . e why why ) } }

@ fb_fail_at inout FbState e s why i at → v {
    ? ( fb_bad e ) { ^ } {}
    ( string_push_str . e why why )
    ( string_push_str . e why `, at byte ` )
    ( string_push_int . e why at )
}

: i FB_DEEP 48

@ fb_doc ( Slice u ) src b ascii i version → FbDoc {
    : ( Vec FbRec ) r ( vec_new [FbRec] )
    ( vec_push [FbRec] r @ FbRec { 0 0 0 0 -1 -1 } )
    ^ @ FbDoc { src ascii version r ( vec_new [FbProp] ) ( _tx_tens ) }
}

@ fb_parse ( Slice u ) src inout FbState e → FbDoc {
    : ( Slice u ) magic ( slice_of_str `Kaydara FBX Binary  ` )
    ? & >= ( slice_len [u] src ) 27 ( slice_bytes_eq ( slice_window [u] src 0 20 ) magic ) {
        ? != 0 ( slice_byte src 22 ) { ( fb_fail e `a file written with the high byte first` ) } {}
        : i ver ( slice_u32_le src 23 )
        : ~ FbDoc d ( fb_doc src F ver )
        ( __version ver e )
        ? ( fb_bad e ) {} { : i _end ( __bin_list d 0 27 ( slice_len [u] src ) 0 e ) }
        ^ d
    } {}
    : ~ FbDoc d ( fb_doc src T 0 )
    : ~ i at 0
    ? & & == 239 ( slice_byte src 0 ) == 187 ( slice_byte src 1 ) == 191 ( slice_byte src 2 ) { = at 3 } {}
    ( __asc_list d 0 at 0 e )
    ? ( fb_bad e ) { ^ d } {}
    : i head ( fb_child d 0 `FBXHeaderExtension` )
    : i ver ( fb_int d ( fb_child d head `FBXVersion` ) 0 0 )
    ? & == ver 0 < ( fb_child d 0 `Objects` ) 0 { ( fb_fail e `it is not an FBX file` ) } { ( __version ver e ) }
    = . d version ver
    ^ d
}

@ __version i ver inout FbState e → v {
    ? & >= ver 7000 < ver 8000 { ^ } {}
    : ~ String w ( string_from `version ` )
    ( string_push_int w ver )
    ( string_push_str w `, only 7.0 to 7.7 are read` )
    ( fb_fail e ( string_data w ) )
}

// ── binary ──

// The records from `at` to `end` or to a record of zeros, put inside `into`.
// Where they end comes back.
@ __bin_list inout FbDoc d i into i at0 i end i deep inout FbState e → i {
    : ( Slice u ) b . d src
    : b wide >= . d version 7500
    : i head ? wide 25 13
    : ~ i at at0
    : ~ i last -1
    ? > deep FB_DEEP { ( fb_fail_at e `records inside records too deep` at ) ^ end } {}
    ~ <= + at head end {
        : i stop ? wide ( slice_u64_le b at ) ( slice_u32_le b at )
        : i np ? wide ( slice_u64_le b + at 8 ) ( slice_u32_le b + at 4 )
        : i plen ? wide ( slice_u64_le b + at 16 ) ( slice_u32_le b + at 8 )
        : i nlen ( slice_byte b + at - head 1 )
        ? == stop 0 { ^ + at head } {}
        : i name + at head
        : i p0 + name nlen
        ? | | | <= stop at > stop end > p0 stop | < plen 0 > plen - stop p0 { ( fb_fail_at e `a record that does not lie inside its parent` at ) ^ end } {}
        ? | < np 0 > np plen { ( fb_fail_at e `more properties than there is room for` at ) ^ end } {}
        : i rec ( vec_len [FbRec] . d recs )
        ( vec_push [FbRec] . d recs @ FbRec { name nlen ( vec_len [FbProp] . d props ) np -1 -1 } )
        ( __bin_props d p0 + p0 plen np e )
        ? ( fb_bad e ) { ^ end } {}
        ( __link d into last rec )
        = last rec
        ? < + p0 plen stop { : i _x ( __bin_list d rec + p0 plen stop + deep 1 e ) } {}
        ? ( fb_bad e ) { ^ end } {}
        = at stop
    }
    ^ at
}

@ __link inout FbDoc d i into i last i rec → v {
    : i k ? >= last 0 last into
    : ~ FbRec r ( vec_at [FbRec] . d recs k )
    ? >= last 0 { = . r next rec } { = . r child rec }
    ( vec_put [FbRec] . d recs k r )
}

@ __bin_props inout FbDoc d i at0 i end i count inout FbState e → v {
    : ( Slice u ) b . d src
    : ~ i at at0
    : ~ i k 0
    ~ < k count {
        ? >= at end { ( fb_fail_at e `a property is cut off` at ) ^ } {}
        : i kind ( slice_byte b at )
        = at + at 1
        : i left - end at
        : i size ?? kind { 67 | 66 | 90 → 1 89 → 2 73 | 70 → 4 68 | 76 → 8 83 | 82 → 4 102 | 100 | 108 | 105 | 98 | 99 → 12 _ → -1 }
        ? < size 0 { ( fb_fail_at e `a property of an unknown kind` - at 1 ) ^ } {}
        ? > size left { ( fb_fail_at e `a property is cut off` at ) ^ } {}
        : ~ FbProp p @ FbProp { 73 0 0 0 }
        : ~ i more 0
        ?? kind {
            67 | 66 | 90 → { = . p a ( slice_byte b at ) }
            89 → { = . p a >> << ( slice_u16_le b at ) 48 48 }
            73 → { = . p a >> << ( slice_u32_le b at ) 32 32 }
            76 → { = . p a ( slice_u64_le b at ) }
            70 → { = . p kind 70 = . p a ( f64_to_bits # f ( bits_to_f32 ( slice_u32_le b at ) ) ) }
            68 → { = . p kind 70 = . p a ( slice_u64_le b at ) }
            83 | 82 → { = . p kind 83 = . p a + at 4 = . p b ( slice_u32_le b at ) = more . p b }
            _ → {
                : i n ( slice_u32_le b at )
                : i enc ( slice_u32_le b + at 4 )
                : i len ( slice_u32_le b + at 8 )
                : i kd ? == kind 99 98 kind
                : i w ( __width kd )
                ? > enc 1 { ( fb_fail_at e `an array packed in an unknown way` at ) ^ } {}
                ? & == enc 0 != len * n w { ( fb_fail_at e `an array of the wrong length` at ) ^ } {}
                // (deflate makes at most 1032 bytes of one)
                ? & == enc 1 > * n w + 64 * 1032 len { ( fb_fail_at e `an array that cannot hold what it says` at ) ^ } {}
                = . p kind kd
                = . p a + at 12
                = . p b n
                = . p c ? == enc 1 len -1
                = more len
            }
        }
        ? > more - left size { ( fb_fail_at e `a property is cut off` at ) ^ } {}
        = at + + at size more
        ( vec_push [FbProp] . d props p )
        = k + k 1
    }
}

@ __width i kind → i { ^ ?? kind { 100 | 108 → 8 102 | 105 → 4 _ → 1 } }

// ── ASCII ──

inline @ __word_byte i c → b { ^ | | & >= | c 32 97 <= | c 32 122 ( _tx_digit c ) | == c 95 | == c 45 | == c 124 == c 43 }

// Past blanks, ends of lines and comments.
@ __asc_space ( Slice u ) b inout i at → v {
    ~ T {
        ( _tx_space b at )
        ? == ( slice_byte b at ) 59 { = at ( _tx_next_line b at ) } { ^ }
    }
}

// Records up to a closing brace or the end, each put inside `into`; where they
// end comes back.
@ __asc_list inout FbDoc d i into i at0 i deep inout FbState e → i {
    : ( Slice u ) b . d src
    : i end ( slice_len [u] b )
    : ~ i at at0
    : ~ i last -1
    ? > deep FB_DEEP { ( fb_fail_at e `records inside records too deep` at ) ^ end } {}
    ~ T {
        ( __asc_space b at )
        ? >= at end { ? > deep 0 { ( fb_fail_at e `a brace is not closed` at ) } {} ^ end } {}
        ? == ( slice_byte b at ) 125 {
            ? == deep 0 { ( fb_fail_at e `a brace that closes nothing` at ) } {}
            ^ + at 1
        } {}
        : i name at
        ~ ( __word_byte ( slice_byte b at ) ) { = at + at 1 }
        : i nlen - at name
        ? | == nlen 0 != ( slice_byte b at ) 58 { ( fb_fail_at e `a record's name and a colon should stand here` at ) ^ end } {}
        = at + at 1
        : i rec ( vec_len [FbRec] . d recs )
        : i first ( vec_len [FbProp] . d props )
        ( vec_push [FbRec] . d recs @ FbRec { name nlen first 0 -1 -1 } )
        = at ( __asc_props d at e )
        ? ( fb_bad e ) { ^ end } {}
        : ~ FbRec r ( vec_at [FbRec] . d recs rec )
        = . r nprops - ( vec_len [FbProp] . d props ) first
        ( vec_put [FbRec] . d recs rec r )
        ( __link d into last rec )
        = last rec
        ( _tx_blank b at )
        ? == ( slice_byte b at ) 123 { = at ( __asc_list d rec + at 1 + deep 1 e ) } {}
        ? ( fb_bad e ) { ^ end } {}
    }
    ^ end
}

// The values of one record, with commas between; a value may stand on the line
// after a comma.
@ __asc_props inout FbDoc d i at0 inout FbState e → i {
    : ( Slice u ) b . d src
    : ~ i at at0
    : ~ b more T
    ( _tx_blank b at )
    ? == ( slice_byte b at ) 44 { = at + at 1 ( __asc_space b at ) } {}
    ~ more {
        ( _tx_blank b at )
        : i c ( slice_byte b at )
        ? == c 34 {
            : i to ( _slice_index_byte b + at 1 ( slice_len [u] b ) 34 )
            ? >= to ( slice_len [u] b ) { ( fb_fail_at e `a text is not closed` at ) ^ at } {}
            ( vec_push [FbProp] . d props @ FbProp { 83 + at 1 - - to at 1 0 } )
            = at + to 1
        } {
            ? == c 42 { = at ( __asc_array d at e ) ? ( fb_bad e ) { ^ at } {} } {
                : i from at
                : i whole ( __asc_int b at )
                ? > at from { ( vec_push [FbProp] . d props @ FbProp { 73 whole 0 0 } ) } {
                    : f x ( __asc_num d b at )
                    ? > at from { ( vec_push [FbProp] . d props @ FbProp { 70 ( f64_to_bits x ) 0 0 } ) } {
                        ~ ( __word_byte ( slice_byte b at ) ) { = at + at 1 }
                        ? > at from { ( vec_push [FbProp] . d props @ FbProp { 83 from - at from 0 } ) } { ^ at }
                    }
                }
            }
        }
        ( _tx_blank b at )
        ? == ( slice_byte b at ) 44 { = at + at 1 ( __asc_space b at ) } { = more F }
    }
    ^ at
}

// A number; what some write for one that is none (1.#IND, nan) is a NaN.
inline @ __asc_num FbDoc d ( Slice u ) b inout i at → f {
    : f x ( _tx_num b . d tens at )
    : i c ( slice_byte b at )
    ? & != c 35 != c 40 { ^ x } {}
    = at + at 1
    ~ | ( __word_byte ( slice_byte b at ) ) == ( slice_byte b at ) 41 { = at + at 1 }
    ^ ( float_nan )
}

// Past blanks and comments in an array, and a comma if there is one.
inline @ __asc_gap ( Slice u ) b inout i at b comma → v {
    ( _tx_space b at )
    ? == ( slice_byte b at ) 59 { ( __asc_space b at ) } {}
    ? & comma == ( slice_byte b at ) 44 { = at + at 1 } {}
}

// A whole number of at most 19 digits; `at` stays where there is none (a
// fraction, a word).
@ __asc_int ( Slice u ) b inout i at → i {
    : i c0 ( slice_byte b at )
    : ~ i k ? | == c0 45 == c0 43 + at 1 at
    : i d0 k
    : ~ i x 0
    ~ ( _tx_digit ( slice_byte b k ) ) { = x + * x 10 - ( slice_byte b k ) 48 = k + k 1 }
    : i c ( slice_byte b k )
    ? | | | == k d0 > - k d0 19 == c 46 & ( __word_byte c ) ! | == c 45 == c 43 { ^ 0 } {}
    = at k
    ^ ? == c0 45 - 0 x x
}

// *N { a: numbers }
@ __asc_array inout FbDoc d i at0 inout FbState e → i {
    : ( Slice u ) b . d src
    : ~ i at + at0 1
    : i n ( __asc_int b at )
    ( __asc_space b at )
    ? | < n 0 != ( slice_byte b at ) 123 { ( fb_fail_at e `an array without a brace` at ) ^ at } {}
    = at + at 1
    ( __asc_space b at )
    ? & == ( slice_byte b at ) 97 == ( slice_byte b + at 1 ) 58 { = at + at 2 } {}
    : i end ( _slice_index_byte b at ( slice_len [u] b ) 125 )
    // (a number and its comma are two bytes)
    ? | >= end ( slice_len [u] b ) > n + 1 - end at { ( fb_fail_at e `an array that does not hold what it says` at ) ^ at } {}
    ( vec_push [FbProp] . d props @ FbProp { 116 at n 0 } )
    ^ + end 1
}

// ── asking ──

@ fb_name_is FbDoc d i rec s name → b {
    : FbRec r ( vec_at [FbRec] . d recs rec )
    ^ ( slice_bytes_eq ( slice_window [u] . d src . r name . r name_len ) ( slice_of_str name ) )
}

// The first record of that name inside `rec`, -1 for none (or no `rec`).
@ fb_child FbDoc d i rec s name → i {
    ? < rec 0 { ^ -1 } {}
    ^ ( fb_named d . ( vec_at [FbRec] . d recs rec ) child name )
}

@ fb_first FbDoc d i rec → i { ^ ? < rec 0 -1 . ( vec_at [FbRec] . d recs rec ) child }

@ fb_next FbDoc d i rec → i { ^ . ( vec_at [FbRec] . d recs rec ) next }

// `rec` or the first one after it of that name.
@ fb_named FbDoc d i rec s name → i {
    : ( Slice u ) want ( slice_of_str name )
    : ~ i k rec
    ~ >= k 0 {
        : FbRec r ( vec_at [FbRec] . d recs k )
        ? & == . r name_len ( slice_len [u] want ) ( slice_bytes_eq ( slice_window [u] . d src . r name . r name_len ) want ) { ^ k } {}
        = k . r next
    }
    ^ -1
}

@ fb_nprops FbDoc d i rec → i { ^ ? < rec 0 0 . ( vec_at [FbRec] . d recs rec ) nprops }

@ fb_prop FbDoc d i rec i k → FbProp {
    ? | < k 0 >= k ( fb_nprops d rec ) { ^ @ FbProp { 0 0 0 0 } } {}
    ^ ( vec_at [FbProp] . d props + . ( vec_at [FbRec] . d recs rec ) props k )
}

// Property k as a whole number, `or` where it is none.
@ fb_int FbDoc d i rec i k i or → i {
    : FbProp p ( fb_prop d rec k )
    ^ ?? . p kind {
        73 → . p a
        70 → { : f x ( bits_to_f64 . p a ) ? & > x -9.0e15 < x 9.0e15 # i x or }
        _ → or
    }
}

@ fb_num FbDoc d i rec i k f or → f {
    : FbProp p ( fb_prop d rec k )
    : f x ?? . p kind { 73 → # f . p a 70 → ( bits_to_f64 . p a ) _ → or }
    ^ ? == 0.0 * 0.0 x x or
}

// Property k as the bytes in the file, empty where it is no text.
@ fb_bytes FbDoc d i rec i k → ( Slice u ) {
    : FbProp p ( fb_prop d rec k )
    ^ ? == . p kind 83 ( slice_window [u] . d src . p a . p b ) ( slice_window [u] . d src 0 0 )
}

@ fb_is FbDoc d i rec i k s text → b { ^ ( slice_bytes_eq ( fb_bytes d rec k ) ( slice_of_str text ) ) }

@ fb_text FbDoc d i rec i k → String {
    : ( Slice u ) b ( fb_bytes d rec k )
    : i n ( slice_len [u] b )
    ? ! . d ascii { ^ ( string_from_slice b 0 n ) } {}
    : ~ String o ( string_with_cap n )
    : ~ i at 0
    ~ < at n {
        : i c ( slice_byte b at )
        : i x ? == c 38 ( __escape b at ) 0
        ? > x 0 { ( string_push_char o & x 255 ) = at + at >> x 8 } { ( string_push_char o c ) = at + at 1 }
    }
    ^ o
}

// &quot; and &lf; and &cr; … : the byte, and 256 times how long it is written.
@ __escape ( Slice u ) b i at → i {
    ? ( _tx_is b at `&quot;` ) { ^ + 34 * 256 6 } {}
    ? ( _tx_is b at `&lf;` ) { ^ + 10 * 256 4 } {}
    ? ( _tx_is b at `&cr;` ) { ^ + 13 * 256 4 } {}
    ? ( _tx_is b at `&amp;` ) { ^ + 38 * 256 5 } {}
    ^ 0
}

// The name in an object's second property: `name \0 \1 class` in a binary file,
// `class::name` in an ASCII one.
@ fb_object_name FbDoc d i rec → String {
    : String t ( fb_text d rec 1 )
    : ( Slice u ) b ( string_bytes t )
    : i n ( slice_len [u] b )
    ? . d ascii {
        : i k ( slice_find_bytes b 0 ( slice_of_str `::` ) )
        ^ ( _tx_clean ? < k 0 b ( slice_window [u] b + k 2 - n + k 2 ) )
    } {}
    : ~ i k 0
    ~ & < k n != 0 ( slice_byte b k ) { = k + k 1 }
    ^ ( _tx_clean ( slice_window [u] b 0 k ) )
}

// ── arrays ──

@ fb_count FbDoc d i rec → i {
    : FbProp p ( fb_prop d rec 0 )
    ^ ?? . p kind { 100 | 102 | 108 | 105 | 98 | 116 → . p b _ → 0 }
}

// The bytes of a binary array, unpacked.
@ __unpacked FbDoc d FbProp p inout FbState e → ( Vec u ) {
    : i size * . p b ( __width . p kind )
    ? ( budget_take . e ask size ) {} { ( fb_fail e FB_OVER ) ^ ( vec_new [u] ) }
    // bounded: packed bytes of the file, one array at a time
    : ( Vec u ) in ( slice_to_vec [u] ( slice_window [u] . d src . p a . p c ) )
    ^ ?? ( zlib_decompress_max in ? > size 0 size 1 ) {
        T v → {
            ? != ( vec_len [u] v ) size { ( fb_fail_at e `an array that does not hold what it says` . p a ) ^ ( vec_new [u] ) } {}
            v
        }
        F _ → { ( fb_fail_at e `an array whose packing is damaged` . p a ) ( vec_new [u] ) }
    }
}

// Whether the array may be made as `n` numbers of `width` bytes.
@ fb_may inout FbState e i n i width → b {
    ? ( fb_bad e ) { ^ F } {}
    ? ( budget_may . e ask n width ) { ^ T } {}
    ( fb_fail e FB_OVER )
    ^ F
}

inline @ __num_at ( Slice u ) b i kind i k → f {
    ^ ? == kind 100 ( bits_to_f64 ( slice_u64_le b * 8 k ) )
    ? == kind 102 # f ( bits_to_f32 ( slice_u32_le b * 4 k ) )
    ? == kind 108 # f ( slice_u64_le b * 8 k )
    ? == kind 105 # f >> << ( slice_u32_le b * 4 k ) 32 32
    # f ( slice_byte b k )
}

inline @ __int_at ( Slice u ) b i kind i k → i {
    ^ ? == kind 105 >> << ( slice_u32_le b * 4 k ) 32 32
    ? == kind 108 ( slice_u64_le b * 8 k )
    ? == kind 98 ( slice_byte b k )
    ( __whole ( __num_at b kind k ) )
}

@ __whole f x → i { ^ ? & > x -9.0e15 < x 9.0e15 # i x -1 }

// A record's array as doubles; one that is not there is empty, a number that is
// not finite is 0.
@ fb_floats FbDoc d i rec inout FbState e → ( Vec f ) {
    : i n ( fb_count d rec )
    ? | == n 0 ! ( fb_may e n 8 ) { ^ ( vec_new [f] ) } {}
    : FbProp p ( fb_prop d rec 0 )
    // bounded: asked for just now
    : ( Vec f ) out ( vec_zeroed [f] n )
    : ( Slice f ) o ( slice_from_vec [f] out )
    ? == . p kind 116 { ( __asc_floats d p o e ) ^ out } {}
    ? >= . p c 0 {
        : ( Vec u ) raw ( __unpacked d p e )
        ? ( fb_bad e ) { ^ ( vec_new [f] ) } {}
        ( __bin_floats ( slice_from_vec [u] raw ) . p kind o )
    } { ( __bin_floats ( slice_window [u] . d src . p a * n ( __width . p kind ) ) . p kind o ) }
    ^ out
}

@ __bin_floats ( Slice u ) b i kind ( Slice f ) o → v {
    : i n ( slice_len [f] o )
    : ~ i k 0
    ~ < k n {
        : f x ( __num_at b kind k )
        ( slice_put [f] o k ? == 0.0 * 0.0 x x 0.0 )
        = k + k 1
    }
}

@ __asc_floats FbDoc d FbProp p ( Slice f ) o inout FbState e → v {
    : ( Slice u ) b . d src
    : i n ( slice_len [f] o )
    : ~ i at . p a
    : ~ i k 0
    ~ < k n {
        ( __asc_gap b at F )
        : i from at
        : f x ( __asc_num d b at )
        ? == at from { ( fb_fail_at e `a number should stand here` at ) ^ } {}
        ( slice_put [f] o k ? == 0.0 * 0.0 x x 0.0 )
        ( __asc_gap b at T )
        = k + k 1
    }
}

@ fb_f32s FbDoc d i rec inout FbState e → ( Vec f32 ) {
    : ( Vec f ) v ( fb_floats d rec e )
    ^ ( fb_narrow v )
}

@ fb_narrow ( Vec f ) v → ( Vec f32 ) {
    : i n ( vec_len [f] v )
    // bounded: half as many bytes as were asked for
    : ( Vec f32 ) out ( vec_zeroed [f32] n )
    : ( Slice f32 ) o ( slice_from_vec [f32] out )
    : ( Slice f ) x ( slice_from_vec [f] v )
    : ~ i k 0
    ~ < k n { ( slice_put [f32] o k # f32 ( slice_at [f] x k ) ) = k + k 1 }
    ^ out
}

@ fb_ints FbDoc d i rec inout FbState e → ( Vec i ) {
    : i n ( fb_count d rec )
    ? | == n 0 ! ( fb_may e n 8 ) { ^ ( vec_new [i] ) } {}
    : FbProp p ( fb_prop d rec 0 )
    // bounded: asked for just now
    : ( Vec i ) out ( vec_zeroed [i] n )
    : ( Slice i ) o ( slice_from_vec [i] out )
    ? == . p kind 116 { ( __asc_ints d p o e ) ^ out } {}
    ? >= . p c 0 {
        : ( Vec u ) raw ( __unpacked d p e )
        ? ( fb_bad e ) { ^ ( vec_new [i] ) } {}
        ( __bin_ints ( slice_from_vec [u] raw ) . p kind o )
    } { ( __bin_ints ( slice_window [u] . d src . p a * n ( __width . p kind ) ) . p kind o ) }
    ^ out
}

@ __bin_ints ( Slice u ) b i kind ( Slice i ) o → v {
    : i n ( slice_len [i] o )
    : ~ i k 0
    ~ < k n { ( slice_put [i] o k ( __int_at b kind k ) ) = k + k 1 }
}

@ __asc_ints FbDoc d FbProp p ( Slice i ) o inout FbState e → v {
    : ( Slice u ) b . d src
    : i n ( slice_len [i] o )
    : ~ i at . p a
    : ~ i k 0
    ~ < k n {
        ( __asc_gap b at F )
        : i from at
        : ~ i x ( __asc_int b at )
        ? == at from { = x ( __whole ( __asc_num d b at ) ) } {}
        ? == at from { ( fb_fail_at e `a number should stand here` at ) ^ } {}
        ( slice_put [i] o k x )
        ( __asc_gap b at T )
        = k + k 1
    }
}

@ fb_i32s FbDoc d i rec inout FbState e → ( Vec i32 ) {
    : ( Vec i ) v ( fb_ints d rec e )
    : i n ( vec_len [i] v )
    // bounded: half as many bytes as were asked for
    : ( Vec i32 ) out ( vec_zeroed [i32] n )
    : ( Slice i32 ) o ( slice_from_vec [i32] out )
    : ( Slice i ) x ( slice_from_vec [i] v )
    : ~ i k 0
    ~ < k n { : i y ( slice_at [i] x k ) ( slice_put [i32] o k # i32 ? & >= y -2147483648 <= y 2147483647 y -1 ) = k + k 1 }
    ^ out
}

// An array of floats as the bits they are made of (what a file packs into
// them). ASCII files from 7.2 on write whole numbers, which are those bits.
@ fb_float_bits FbDoc d i rec inout FbState e → ( Vec i ) {
    : FbProp p ( fb_prop d rec 0 )
    ? & == . p kind 116 >= . d version 7200 { ^ ( fb_ints d rec e ) } {}
    ? != . p kind 102 {
        : ( Vec f ) v ( fb_floats d rec e )
        // bounded: as many bytes as were asked for
        : ( Vec i ) out ( vec_with_cap [i] ( vec_len [f] v ) )
        ~ x v { ( vec_push [i] out ( f32_to_bits # f32 x ) ) }
        ^ out
    } {}
    : ~ FbProp q p
    = . q kind 105
    : i n . p b
    ? ! ( fb_may e n 8 ) { ^ ( vec_new [i] ) } {}
    // bounded: asked for just now
    : ( Vec i ) out ( vec_zeroed [i] n )
    ? >= . q c 0 {
        : ( Vec u ) raw ( __unpacked d q e )
        ? ( fb_bad e ) { ^ ( vec_new [i] ) } {}
        ( __bin_ints ( slice_from_vec [u] raw ) 105 ( slice_from_vec [i] out ) )
    } { ( __bin_ints ( slice_window [u] . d src . q a * 4 n ) 105 ( slice_from_vec [i] out ) ) }
    ^ out
}
