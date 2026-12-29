// tv_help.nu — the helpers nurlc writes beside the destructors, for the drop validator
//
// `__dropif_T(i1 %c, ptr %p)` and `__dropifv_T(i1 %c, T %v)` release a value of type T
// where `%c` says so, and `__slice_drop__T(i8* %p, i64 %n)` each of the `%n` elements at
// `%p`. Each is a frame, one text for every type, around the body of a destructor of T:
//
//     entry: br i1 %c, label %d, label %x
//     d:     %v = load T, ptr %p       (not in __dropifv_T)
//            … a value `%v` of type T released …
//            br label %x
//     x:     ret void
//
// `__jdrop_T(i8* %p)`, which the journal runs, and `__elem_drop__T(i8* %p)` have no `%c`.
// The frame is compared word for word here, and what is in it is handed to tv_glue.nu,
// which reads it as `drop_ptr__T` past its load. `__glueif_T` and `__jglue_T` are those
// around a call of `drop_glue__T`, and nothing else.
//
// (AGORA-1972) `__nurl_rawdrop.<n>(i1 %c, ptr %p)` is `__dropif_T` by a number, `__dkdrop_T`
// `__jdrop_T` for a dictionary's key; `__nurl_ccdrop_T(ptr %impl)` drops the T behind a
// counted block's three words, and `__nurl_ffjdrop.<n>(ptr %r)` what the record `{ flag,
// field }` says, by `__nurl_rawdrop.<n>`, unless its flag is up.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `util.nu`
$ `llvm_ir.nu`

: TvHelp {
    // 0: no helper; 1: `body`, a destructor named `nm`, is in its frame; 2: a helper with
    // nothing in it to read, as nurlc writes it; 3: a helper written otherwise
    i status
    LlFn body
    String nm
    // is it done once for each element?
    b loop
}

// The lines of block `k` of `f`, without comments, each trimmed.
@ _th_lines LlFn f i k → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : LlBlock b ( vec_at [LlBlock] . f blocks k )
    : ~ i j 0
    ~ < j ( vec_len [String] . b lines ) {
        : String t ( string_trim ( vec_at [String] . b lines j ) )
        ? & > ( string_len t ) 0 ! ( string_starts_with t `;` ) { ( vec_push [String] out t ) } {}
        = j + j 1
    }
    ^ out
}

// Is block `k` of `f` labelled `label`, and are its lines `want`, one after another?
@ __th_is LlFn f i k s label s want → b {
    ? ! ( nc_is . ( vec_at [LlBlock] . f blocks k ) label label ) { ^ F } {}
    : ( Vec String ) ls ( _th_lines f k )
    : String all ( string_new )
    : ~ i j 0
    ~ < j ( vec_len [String] ls ) {
        ? > j 0 { ( string_push_char all 10 ) } {}
        ( string_push_str all ( string_data ( vec_at [String] ls j ) ) )
        = j + j 1
    }
    ^ ( nc_is all want )
}

// Line `l` with register `reg` named `%v`: the register, and not a name that starts as it
// does (`%ev` in `%event`).
@ __th_rename String l s reg → String {
    : ( Slice u ) t ( slice_of_str ( string_data l ) )
    : i n ( slice_len [u] t )
    : i rn ( nurl_str_len reg )
    : String o ( string_new )
    : ~ i k 0
    ~ < k n {
        ? && ( ll_at t k reg ) || >= + k rn n ! ( ll_is_id_ch ( slice_byte t + k rn ) ) {
            ( string_push_str o `%v` )
            = k + k rn
        } {
            ( string_push_char o ( slice_byte t k ) )
            = k + k 1
        }
    }
    ^ o
}

// `f` as a destructor `drop__<mg>` whose one block is the lines from `a` up to `z` of
// `ls`, a value of type `ty` named `reg` there.
@ __th_body LlFn f String mg s ty s reg ( Vec String ) ls i a i z → TvHelp {
    : ( Vec String ) out ( vec_new [String] )
    : ~ i j a
    ~ < j z {
        : String l ( string_from `  ` )
        ( string_push_str l ( string_data ( __th_rename ( vec_at [String] ls j ) reg ) ) )
        ( vec_push [String] out l )
        = j + j 1
    }
    ( vec_push [String] out ( string_from `  ret void` ) )
    : ( Vec LlBlock ) bs ( vec_new [LlBlock] )
    ( vec_push [LlBlock] bs @ LlBlock { ( string_from `entry` ) out } )
    : ( Vec String ) ps ( vec_new [String] )
    ( vec_push [String] ps ( string_from `%v` ) )
    : ( Vec String ) ts ( vec_new [String] )
    ( vec_push [String] ts ( string_from ty ) )
    : String nm ( string_from `__nurl_fn.drop_ptr__` )
    ( string_push_str nm ( string_data mg ) )
    ^ @ TvHelp { 1 @ LlFn { ( string_clone . f name ) ps ts . f unread bs ( vec_new [String] ) } nm ( string_starts_with . f name `__slice_drop__` ) }
}

@ __th_none LlFn f i status → TvHelp {
    ^ @ TvHelp { status @ LlFn { ( string_clone . f name ) ( vec_new [String] ) ( vec_new [String] ) F ( vec_new [LlBlock] ) ( vec_new [String] ) } ( string_new ) F }
}

@ __th_param LlFn f i k s name s ty → b {
    ^ & ( nc_is ( vec_at [String] . f params k ) name ) ( nc_is ( vec_at [String] . f ptypes k ) ty )
}

// `<pre><type><mid><type><post>`, the loop's lines that name the element's type
@ __th_typed s pre s ty s mid s post → String {
    : String o ( string_from pre )
    ( string_push_str o ty )
    ( string_push_str o mid )
    ( string_push_str o ty )
    ( string_push_str o post )
    ^ o
}

// The lines from `a` up to `z` of `ls`: a value of T loaded into `reg` from `at`, then
// the body; or, for the glue (`glue`), the one call of `drop_glue__<mg>`.
@ __th_loaded LlFn f String mg b glue s reg s at ( Vec String ) ls i a i z → TvHelp {
    : TvHelp odd ( __th_none f 3 )
    ? >= a z { ^ odd } {}
    : LlLoad ld ( ll_parse_load ( string_data ( vec_at [String] ls a ) ) )
    ? ! & & == . ld status 1 ( nc_is . ld reg reg ) ( nc_is . ld ptr at ) { ^ odd } {}
    ? ! glue { ^ ( __th_body f mg ( string_data . ld ty ) reg ls + a 1 z ) } {}
    : String ty ( string_from `%` )
    ( string_push_str ty ( string_data mg ) )
    : String call ( string_from `call void @__nurl_fn.drop_glue__` )
    ( string_push_str call ( string_data mg ) )
    ( string_push_str call `(` )
    ( string_push_str call ( string_data ty ) )
    ( string_push_str call ` %v)` )
    ^ ( __th_none f ? & & == z + a 2 ( string_eq . ld ty ty ) ( string_eq ( vec_at [String] ls + a 1 ) call ) 2 3 )
}

// The name of the type a helper that has it not in its own releases: `%T`'s, or, for a type
// written out, that of the destructor in `ls` (which tv_glue.nu holds against the type).
@ __th_ty_name String ty ( Vec String ) ls → String {
    ? ( string_starts_with ty `%` ) { ^ ( string_substr ty 1 - ( string_len ty ) 1 ) } {}
    : ~ i k 0
    ~ < k ( vec_len [String] ls ) {
        : String l ( vec_at [String] ls k )
        : i a ( nurl_str_find ( string_data l ) `@__nurl_fn.drop__` )
        : i z ? < a 0 -1 ( nurl_str_find ( string_data l ) `(` )
        ? > z + a 17 { ^ ( string_substr l + a 17 - - z a 17 ) } {}
        = k + k 1
    }
    ^ ( string_new )
}

// The helpers of a frame of their own (AGORA-1972): `__nurl_rawdrop.`, `__dkdrop_`,
// `__nurl_ccdrop_`, `__nurl_ffjdrop.`.
@ __th_other LlFn f → TvHelp {
    : TvHelp odd ( __th_none f 3 )
    : i np ( vec_len [String] . f params )
    : i nb ( vec_len [LlBlock] . f blocks )
    ? ( string_starts_with . f name `__nurl_rawdrop.` ) {
        ? | | . f unread != np 2 != nb 3 { ^ odd } {}
        : ( Vec String ) ls ( _th_lines f 1 )
        : i n ( vec_len [String] ls )
        ? ! & & & ( __th_param f 0 `%c` `i1` ) ( __th_param f 1 `%p` `ptr` ) & ( __th_is f 0 `entry` `br i1 %c, label %go, label %out` ) ( __th_is f 2 `out` `ret void` ) & & > n 2 ( nc_is . ( vec_at [LlBlock] . f blocks 1 ) label `go` ) ( nc_is ( vec_at [String] ls - n 1 ) `br label %out` ) { ^ odd } {}
        : LlLoad ld ( ll_parse_load ( string_data ( vec_at [String] ls 0 ) ) )
        ? != . ld status 1 { ^ odd } {}
        ^ ( __th_loaded f ( __th_ty_name . ld ty ls ) F ( string_data . ld reg ) `%p` ls 0 - n 1 )
    } {}
    ? | . f unread != np 1 { ^ odd } {}
    ? ( string_starts_with . f name `__dkdrop_` ) {
        : ( Vec String ) ls ? == nb 1 ( _th_lines f 0 ) ( vec_new [String] )
        : i n ( vec_len [String] ls )
        ? ! & & > n 2 ( __th_param f 0 `%p` `ptr` ) ( nc_is ( vec_at [String] ls - n 1 ) `ret void` ) { ^ odd } {}
        ^ ( __th_loaded f ( string_substr . f name 9 - ( string_len . f name ) 9 ) F `%v` `%p` ls 0 - n 1 )
    } {}
    ? ( string_starts_with . f name `__nurl_ccdrop_` ) {
        : ( Vec String ) ls ? == nb 1 ( _th_lines f 0 ) ( vec_new [String] )
        ? ! & & == 3 ( vec_len [String] ls ) ( __th_param f 0 `%impl` `ptr` ) ( nc_is ( vec_at [String] ls 2 ) `ret void` ) { ^ odd } {}
        : String want ( string_from `call void @__dropif_` )
        ( string_push_str want ( string_data ( string_substr . f name 14 - ( string_len . f name ) 14 ) ) )
        ( string_push_str want `(i1 true, ptr %p)` )
        : String at ( vec_at [String] ls 0 )
        // (its value past three words, of the type the helper is named by: one written out,
        // a closure, has no name to hold it against)
        : i vz - - ( string_len at ) 36 27
        : b place & & > vz 0 ( string_starts_with at `%p = getelementptr { i64, i64, i64, ` ) ( string_ends_with at ` }, ptr %impl, i32 0, i32 3` )
        ? ! & place ( string_eq ( vec_at [String] ls 1 ) want ) { ^ odd } {}
        : String vt ( string_substr at 36 vz )
        : String own ( string_from `%` )
        ( string_push_str own ( string_data ( string_substr . f name 14 - ( string_len . f name ) 14 ) ) )
        ^ ( __th_none f ? | ( string_eq vt own ) & ( string_starts_with vt `{` ) ( string_starts_with . f name `__nurl_ccdrop_fn` ) 2 3 )
    } {}
    : String go ( string_from `%a = getelementptr [2 x ptr], ptr %r, i32 0, i32 1\n%f = load ptr, ptr %a\ncall void @__nurl_rawdrop.` )
    ( string_push_str go ( string_data ( string_substr . f name 15 - ( string_len . f name ) 15 ) ) )
    ( string_push_str go `(i1 true, ptr %f)\nbr label %out` )
    : b ok & & == nb 4 ( __th_param f 0 `%r` `ptr` ) & & & ( __th_is f 0 `entry` `%o = load ptr, ptr %r\n%z = icmp eq ptr %o, null\nbr i1 %z, label %go, label %ask` ) ( __th_is f 1 `ask` `%w = load i1, ptr %o\nbr i1 %w, label %out, label %go` ) ( __th_is f 2 `go` ( string_data go ) ) ( __th_is f 3 `out` `ret void` )
    ^ ( __th_none f ? ok 2 3 )
}

@ tv_help LlFn f → TvHelp {
    ? | | ( string_starts_with . f name `__nurl_rawdrop.` ) ( string_starts_with . f name `__dkdrop_` ) | ( string_starts_with . f name `__nurl_ccdrop_` ) ( string_starts_with . f name `__nurl_ffjdrop.` ) { ^ ( __th_other f ) } {}
    : b jd ( string_starts_with . f name `__jdrop_` )
    : b el ( string_starts_with . f name `__elem_drop__` )
    : b jg ( string_starts_with . f name `__jglue_` )
    : b gi ( string_starts_with . f name `__glueif_` )
    ? | | jd el jg { ^ ( __th_one_block f jg ? el 13 8 ? el `%ev` `%v` ) } {}
    : b dif ( string_starts_with . f name `__dropif_` )
    : b difv ( string_starts_with . f name `__dropifv_` )
    : b sl ( string_starts_with . f name `__slice_drop__` )
    : b clo ( nc_is . f name `nurl_closure_drop` )
    // (a part-wise destructor under a flag, `drop__T.but0.if`: the call of it, in the frame)
    : b but & ( string_starts_with . f name `__nurl_fn.drop__` ) ( string_ends_with . f name `.if` )
    ? ! | | | | dif gi difv | sl clo but { ^ ( __th_none f 0 ) } {}
    : TvHelp odd ( __th_none f 3 )
    : i nb ( vec_len [LlBlock] . f blocks )
    ? | . f unread != ( vec_len [String] . f params ) ? clo 1 2 { ^ odd } {}
    ? clo {
        : b ok & & == nb 3 ( __th_param f 0 `%e` `i8*` ) & & ( __th_is f 0 `entry` `%cd.n = icmp eq i8* %e, null\nbr i1 %cd.n, label %cd.done, label %cd.go` ) ( __th_is f 1 `cd.go` `call void @nurl_closure_drop_nonnull(i8* %e)\nbr label %cd.done` ) ( __th_is f 2 `cd.done` `ret void` )
        ^ ( __th_none f ? ok 2 3 )
    } {}
    : i pre ? | dif gi 9 ? difv 10 14
    : String mg ( string_substr . f name pre - ( string_len . f name ) pre )
    // (or the runtime's loop, where an element's destructor may panic)
    ? & sl == nb 1 {
        : String w ( string_from `%sz = getelementptr %` )
        ( string_push_str w ( string_data mg ) )
        ( string_push_str w `, ptr null, i32 1\n%szi = ptrtoint ptr %sz to i64\ncall void @nurl_slice_drop_dtor(ptr %p, i64 %n, ptr @__elem_drop__` )
        ( string_push_str w ( string_data mg ) )
        ( string_push_str w `, i64 %szi)\nret void` )
        ^ ( __th_none f ? & & ( __th_param f 0 `%p` `i8*` ) ( __th_param f 1 `%n` `i64` ) ( __th_is f 0 `entry` ( string_data w ) ) 2 3 )
    } {}
    ? sl {
        ? ! & & == nb 4 ( __th_param f 0 `%p` `i8*` ) ( __th_param f 1 `%n` `i64` ) { ^ odd } {}
        : ( Vec String ) l0 ( _th_lines f 0 )
        : ( Vec String ) ls ( _th_lines f 2 )
        : i n ( vec_len [String] ls )
        ? | != 2 ( vec_len [String] l0 ) < n 5 { ^ odd } {}
        // (the element's type: what the loop loads)
        : LlLoad ld ( ll_parse_load ( string_data ( vec_at [String] ls 1 ) ) )
        ? != . ld status 1 { ^ odd } {}
        : i e0 ( nurl_str_find ( string_data ( vec_at [String] l0 0 ) ) ` to ` )
        ? < e0 0 { ^ odd } {}
        : String pt ( string_substr ( vec_at [String] l0 0 ) + e0 4 - - ( string_len ( vec_at [String] l0 0 ) ) e0 4 )
        ? ! ( string_ends_with pt `*` ) { ^ odd } {}
        : String ty ( string_substr pt 0 - ( string_len pt ) 1 )
        : s t ( string_data ty )
        : String b0 ( string_from `%b = bitcast i8* %p to ` )
        ( string_push_str b0 t )
        ( string_push_str b0 `*\nbr label %h` )
        : b ok & & & ( __th_is f 0 `entry` ( string_data b0 ) ) ( __th_is f 1 `h` `%i = phi i64 [ 0, %entry ], [ %i2, %l ]\n%c = icmp slt i64 %i, %n\nbr i1 %c, label %l, label %x` ) ( __th_is f 3 `x` `ret void` ) & & & & ( nc_is . ( vec_at [LlBlock] . f blocks 2 ) label `l` ) ( string_eq ( vec_at [String] ls 0 ) ( __th_typed `%ep = getelementptr ` t `, ` `* %b, i64 %i` ) ) ( string_eq ( vec_at [String] ls 1 ) ( __th_typed `%ev = load ` t `, ` `* %ep` ) ) ( nc_is ( vec_at [String] ls - n 2 ) `%i2 = add i64 %i, 1` ) ( nc_is ( vec_at [String] ls - n 1 ) `br label %h` )
        ? ! ok { ^ odd } {}
        ^ ( __th_body f mg t `%ev` ls 2 - n 2 )
    } {}
    ? | != nb 3 ! & & ( __th_param f 0 `%c` `i1` ) ( nc_is ( vec_at [String] . f params 1 ) ? | difv but `%v` `%p` ) & ( __th_is f 0 `entry` `br i1 %c, label %d, label %x` ) ( __th_is f 2 `x` `ret void` ) { ^ odd } {}
    : ( Vec String ) ls ( _th_lines f 1 )
    : i n ( vec_len [String] ls )
    ? | | < n 1 ! ( nc_is . ( vec_at [LlBlock] . f blocks 1 ) label `d` ) ! ( nc_is ( vec_at [String] ls - n 1 ) `br label %x` ) { ^ odd } {}
    ? but {
        : String want ( string_from `call void @` )
        ( string_push_str want ( string_data ( string_substr . f name 0 - ( string_len . f name ) 3 ) ) )
        ( string_push_str want `(` )
        ( string_push_str want ( string_data ( vec_at [String] . f ptypes 1 ) ) )
        ( string_push_str want ` %v)` )
        ^ ( __th_none f ? & == n 2 ( string_eq ( vec_at [String] ls 0 ) want ) 2 3 )
    } {}
    ? difv {
        // (a raw text has no destructor: it is given back)
        ? ( nc_is mg `rawstr` ) { ^ ( __th_none f ? & & == n 2 ( __th_param f 1 `%v` `i8*` ) ( nc_is ( vec_at [String] ls 0 ) `call void @nurl_free(i8* %v)` ) 2 3 ) } {}
        ^ ( __th_body f mg ( string_data ( vec_at [String] . f ptypes 1 ) ) `%v` ls 0 - n 1 )
    } {}
    ? ! ( nc_is ( vec_at [String] . f ptypes 1 ) `ptr` ) { ^ odd } {}
    // (a large value: its destructor is handed the address)
    ? & dif == n 2 {
        : String l ( vec_at [String] ls 0 )
        : String w ( string_from `call void @__nurl_fn.drop__` )
        ( string_push_str w ( string_data mg ) )
        ( string_push_str w `(ptr byval(%` )
        ( string_push_str w ( string_data mg ) )
        ( string_push_str w `) align ` )
        ? & ( string_starts_with l ( string_data w ) ) ( string_ends_with l ` %p)` ) {
            : i al - - ( string_len l ) 4 ( string_len w )
            : ~ b num > al 0
            : ~ i k 0
            ~ < k al {
                ? ! ( ll_is_digit ( string_get l + ( string_len w ) k ) ) { = num F } {}
                = k + k 1
            }
            ^ ( __th_none f ? num 2 3 )
        } {}
    } {}
    ^ ( __th_loaded f mg gi `%v` `%p` ls 0 - n 1 )
}

// A helper of one block, its type's name from the `pre`-th letter of its own on.
@ __th_one_block LlFn f b glue i pre s reg → TvHelp {
    : TvHelp odd ( __th_none f 3 )
    : String mg ( string_substr . f name pre - ( string_len . f name ) pre )
    ? | | . f unread != 1 ( vec_len [String] . f params ) != 1 ( vec_len [LlBlock] . f blocks ) { ^ odd } {}
    : ( Vec String ) ls ( _th_lines f 0 )
    : i n ( vec_len [String] ls )
    ? ! & & >= n 2 ( nc_is ( vec_at [String] . f params 0 ) `%p` ) ( nc_is ( vec_at [String] ls - n 1 ) `ret void` ) { ^ odd } {}
    // (a raw text has no destructor: it is given back, and its place forgets it)
    ? ( nc_is mg `rawstr` ) {
        ^ ( __th_none f ? ( __th_is f 0 `entry` `%v = load i8*, ptr %p\nstore i8* null, ptr %p\ncall void @nurl_free(i8* %v)\nret void` ) 2 3 )
    } {}
    ? ! ( nc_is ( vec_at [String] . f ptypes 0 ) `i8*` ) { ^ odd } {}
    ? ! ( string_starts_with ( vec_at [String] ls 0 ) `%t = ` ) { ^ ( __th_loaded f mg glue reg `%p` ls 0 - n 1 ) } {}
    // (typed pointers: `%t = bitcast i8* %p to T*`, the type of the load after it)
    : LlLoad ld ( ll_parse_load ( string_data ( vec_at [String] ls 1 ) ) )
    ? != . ld status 1 { ^ odd } {}
    : i e ( nurl_str_find ( string_data ( vec_at [String] ls 0 ) ) ` = bitcast i8* %p to ` )
    ? != e 2 { ^ odd } {}
    : String to ( string_substr ( vec_at [String] ls 0 ) 23 - ( string_len ( vec_at [String] ls 0 ) ) 23 )
    : ~ i te 0
    : String pt ?? ( ll_take_type ( slice_of_str ( string_data to ) ) 0 te ) { T t → t F → { ^ odd } }
    : String want ( string_clone . ld ty )
    ( string_push_str want `*` )
    ? | != te ( string_len to ) ! ( string_eq pt want ) { ^ odd } {}
    ^ ( __th_loaded f mg glue reg `%t` ls 1 - n 1 )
}
