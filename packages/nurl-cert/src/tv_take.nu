// tv_take.nu — a name that looks at a field takes over what the field had, for the drop validator
// (AGORA-2241)
//
// Where a field is given a new value, its old one is released, but where a name of the function still
// looks at it: then that name has it from there on. nurlc asks each such name, one after the other:
//
//     %k = load ptr, ptr %slot                                          what the name looks at
//     %o = load ptr, ptr %field                                         what the field has
//     %r = call i1 @__nurl_view_take(ptr %flag, ptr %k, ptr %o, i1 false)
//     … the next name, with `i1 %r` for the last word
//     %x = xor i1 %r, true
//     %w = load T, T* %field
//     call void @__dropifv_T(i1 %x, T %w)
//     store T %new, T* %field
//
// `@__nurl_view_take` (its body is compared with nurlc's own: tv_helpers.nu) does nothing where the name
// owns its value already, or where a name before took the old one. Else it compares: is it the same block,
// it puts the flag up and says so. That is written out here as the branches it stands for:
//
//     for each name: does it own? the next one : is it the same block, and none that is null?
//         yes: the value is put in the slot, flag up, the new one in the field; nothing is released
//         no: the next one
//     none took it: it is released
//
// Only for a T that is one pointer (`{ i8* }`): there the same block is the same value, and the lines say
// what the program does, word for word.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/hashmap.nu`
$ `util.nu`
$ `llvm_ir.nu`
$ `tv_own.nu`

: TkSeg {
    b ok
    // the lines of the block: the first call, the release, and the last that goes with it
    i first
    i rel
    i last
    // each name asked: its flag, its slot, and the register of what it looks at
    ( Vec String ) flag
    ( Vec String ) slot
    ( Vec String ) key
    String old
    String field
    String ty
    // the register of the release's condition, and where the lines behind it begin
    String cond
    i tail
    // the registers made between: each used there alone
    ( Vec String ) own
}

// `f` with each such question written out; none where it has none, or one of another form.
@ tk_norm LlMod m LlFn f → ?LlFn {
    // (one that has names of this reading's own is left as it is)
    ? || ( ll_fn_has f `.tk.` ) ! ( ll_plain f ) { ^ @ ?LlFn { F } } {}
    : ( HashMap String i ) alloc ( map_new [String i] )
    : ( Vec String ) alloc_ty ( vec_new [String] )
    : ( Vec String ) entry . ( vec_at [LlBlock] . f blocks 0 ) lines
    : ~ i e 0
    ~ < e ( vec_len [String] entry ) {
        : LlAlloca a ( ll_parse_alloca ( string_data ( vec_at [String] entry e ) ) )
        ? == . a status 1 {
            ( ll_map_set alloc ( string_data . a reg ) ( vec_len [String] alloc_ty ) )
            ( vec_push [String] alloc_ty ( string_clone . a ty ) )
        } {}
        = e + e 1
    }
    : ~ ( Vec LlBlock ) out ( vec_new [LlBlock] )
    // (a block that goes on under another label: what the joins behind it call it)
    : ( Vec String ) was ( vec_new [String] )
    : ( Vec String ) now ( vec_new [String] )
    : ~ i n 0
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : LlBlock blk ( vec_at [LlBlock] . f blocks b )
        : ~ String label ( string_clone . blk label )
        : ~ i at 0
        : ~ b more T
        ~ more {
            : i first ( __tk_next . blk lines at )
            : ~ ( Vec String ) ls ( vec_new [String] )
            ? < first 0 {
                ~ < at ( vec_len [String] . blk lines ) { ( vec_push [String] ls ( string_clone ( vec_at [String] . blk lines at ) ) ) = at + at 1 }
                ? ! ( string_eq label . blk label ) { ( vec_push [String] was ( string_clone . blk label ) ) ( vec_push [String] now ( string_clone label ) ) } {}
                ( vec_push [LlBlock] out @ LlBlock { label ls } )
                = label ( string_new )
                = more F
            } {
                : TkSeg g ( __tk_seg m f . blk lines at first alloc alloc_ty )
                ? ! . g ok { ^ @ ?LlFn { F } } {}
                = n + n 1
                ~ < at . g tail {
                    : String l ( vec_at [String] . blk lines at )
                    ? || < at first ( string_contains l ` = load ptr, ` ) { ( vec_push [String] ls ( string_clone l ) ) } {}
                    = at + at 1
                }
                = label ( __tk_write g . blk lines ls label n out )
                = at + . g last 1
            }
        }
        = b + b 1
    }
    ? > ( vec_len [String] was ) 0 { ( __tk_joins out was now ) } {}
    ^ @ ?LlFn { T @ LlFn { ( string_clone . f name ) ( vec_clone [String] . f params ) ( vec_clone [String] . f ptypes ) . f unread out ( vec_clone [String] . f slots ) } }
}

// Does `f` ask so? (Then the body of `@__nurl_view_take` is to be nurlc's: tk_norm takes it for that.)
@ tk_asks LlFn f → b {
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        ? >= ( __tk_next . ( vec_at [LlBlock] . f blocks b ) lines 0 ) 0 { ^ T } {}
        = b + b 1
    }
    ^ F
}

// The next line from `at` on that asks; -1 for none.
@ __tk_next ( Vec String ) ls i at → i {
    : ~ i j at
    ~ < j ( vec_len [String] ls ) {
        // (`  %r12 = call …`: asked of every line, past the register alone)
        : String l ( vec_at [String] ls j )
        ? && > ( string_len l ) 40 == ( string_get l 2 ) 37 {
            : ~ i k 3
            ~ && < k 24 != ( string_get l k ) 32 { = k + k 1 }
            ? && == ( string_get l + k 11 ) 64 ( ll_at ( slice_of_str ( string_data l ) ) k ` = call i1 @__nurl_view_take(` ) { ^ j } {}
        } {}
        = j + j 1
    }
    ^ -1
}

// The questions that begin at line `first` of `ls`, and the release they are asked for.
@ __tk_seg LlMod m LlFn f ( Vec String ) ls i at i first ( HashMap String i ) alloc ( Vec String ) alloc_ty → TkSeg {
    : ~ TkSeg g @ TkSeg { F first -1 -1 ( vec_new [String] ) ( vec_new [String] ) ( vec_new [String] ) ( string_new ) ( string_new ) ( string_new ) ( string_new ) -1 ( vec_new [String] ) }
    : ~ String prev ( string_from `false` )
    : i n ( vec_len [String] ls )
    : ~ i j first
    : ~ b asks T
    ~ && asks < j n {
        : String l ( vec_at [String] ls j )
        ? ( string_contains l ` = call i1 @__nurl_view_take(` ) {
            : LlCall c ( ll_parse_call ( string_data l ) )
            ? || != 4 ( vec_len [String] . c raw_args ) ! ( __tk_whole l c `i1` ) { ^ g } {}
            : String fl ( __tk_arg . c raw_args 0 `ptr ` )
            : String k ( __tk_arg . c raw_args 1 `ptr ` )
            : String o ( __tk_arg . c raw_args 2 `ptr ` )
            : String t ( __tk_arg . c raw_args 3 `i1 ` )
            ? || ! ( string_eq t prev ) ! ( ll_is_reg ( string_data o ) ) { ^ g } {}
            ? == 0 ( string_len . g old ) { = . g old ( string_clone o ) } { ? ! ( string_eq o . g old ) { ^ g } {} }
            = prev ( string_clone . c res )
            ( vec_push [String] . g own ( string_clone . c res ) )
            // (one that looks at nothing takes nothing)
            ? ! ( nc_is k `null` ) {
                : String s ( __tk_read_from ls at j k )
                : i ai ( ll_map_get alloc ( string_data s ) )
                : i fi ( ll_map_get alloc ( string_data fl ) )
                ? || || < ai 0 < fi 0 ! ( nc_is ( vec_at [String] alloc_ty ? < fi 0 0 fi ) `i1` ) { ^ g } {}
                : String ty ( vec_at [String] alloc_ty ai )
                ? == 0 ( string_len . g ty ) { = . g ty ( string_clone ty ) } { ? ! ( string_eq ty . g ty ) { ^ g } {} }
                ( vec_push [String] . g flag fl )
                ( vec_push [String] . g slot s )
                ( vec_push [String] . g key k )
            } {}
            = j + j 1
        } { ? ( string_contains l ` = load ptr, ptr %` ) { = j + j 1 } { = asks F } }
    }
    ? >= j n { ^ g } {}
    = . g field ( __tk_read_from ls at first . g old )
    ? == 0 ( string_len . g field ) { ^ g } {}
    // (the condition)
    : String x ( ll_first_word ( string_data ( vec_at [String] ls j ) ) )
    : String want ( string_from `  ` )
    ( string_push_str want ( string_data x ) )
    ( string_push_str want ` = xor i1 ` )
    ( string_push_str want ( string_data prev ) )
    ( string_push_str want `, true` )
    ? ! ( string_eq ( vec_at [String] ls j ) want ) { ^ g } {}
    = . g cond ( string_clone x )
    ( vec_push [String] . g own x )
    = . g tail + j 1
    // (the old value read, perhaps put aside and the new one in its place, and released)
    : LlLoad w ( ll_parse_load ( string_data ( vec_at [String] ls ? < . g tail n . g tail 0 ) ) )
    ? || != . w status 1 ! ( string_eq . w ptr . g field ) { ^ g } {}
    ? == 0 ( string_len . g ty ) { = . g ty ( string_clone . w ty ) } {}
    ? || ! ( string_eq . w ty . g ty ) ! ( __tk_one_pointer m . g ty ) { ^ g } {}
    ( vec_push [String] . g own ( string_clone . w reg ) )
    = j + . g tail 1
    ~ && < j n == 1 . ( ll_parse_store ( string_data ( vec_at [String] ls j ) ) ) status { = j + j 1 }
    ? || >= j n > j + . g tail 3 { ^ g } {}
    : String l ( vec_at [String] ls j )
    : LlCall rc ( ll_parse_call ( string_data l ) )
    ? || != 2 ( vec_len [String] . rc raw_args ) ! ( __tk_whole l rc `void` ) { ^ g } {}
    ? || ! ( string_eq ( __tk_arg . rc raw_args 0 `i1 ` ) . g cond ) ! || ( string_starts_with . rc callee `@__dropifv_` ) ( string_starts_with . rc callee `@__nurl_rawdrop.` ) { ^ g } {}
    = . g rel j
    // (the new value goes into the field right behind: in the same block, as where no name is asked)
    : LlStore st ( ll_parse_store ? < + j 1 n ( string_data ( vec_at [String] ls + j 1 ) ) `` )
    = . g last ? && == . st status 1 ( string_eq . st ptr . g field ) + j 1 j
    // (a slot that it is put aside in has no other use)
    : ~ i a + . g tail 1
    ~ < a . g rel {
        : LlStore pa ( ll_parse_store ( string_data ( vec_at [String] ls a ) ) )
        ? ! ( string_eq . pa ptr . g field ) {
            : s ap ( string_data . pa ptr )
            // (the old value; and the slot is named by its alloca, this store and the release)
            ? ! ( string_eq . pa val . w reg ) { ^ g } {}
            ? || || ! ( ll_map_has alloc ap ) ! ( ll_has_reg_tok ( string_data ( vec_at [String] ls . g rel ) ) ap ) != 3 ( __tk_named f ap ) { ^ g } {}
        } {}
        = a + a 1
    }
    // (the new value is none that is made between: it is stored where a name takes the old one, too)
    = a . g tail
    ~ <= a . g last {
        : LlStore pa ( ll_parse_store ( string_data ( vec_at [String] ls a ) ) )
        ? && == . pa status 1 ( string_eq . pa ptr . g field ) {
            : ~ i q . g first
            ~ <= q . g last {
                ? ( string_eq ( ll_first_word ( string_data ( vec_at [String] ls q ) ) ) . pa val ) { ^ g } {}
                = q + q 1
            }
        } {}
        = a + a 1
    }
    // (what is made between is used there alone)
    : ~ i k 0
    ~ < k ( vec_len [String] . g own ) {
        : s r ( string_data ( vec_at [String] . g own k ) )
        : ~ i inside 0
        : ~ i q first
        ~ <= q . g last { ? ( ll_has_reg_tok ( string_data ( vec_at [String] ls q ) ) r ) { = inside + inside 1 } {} = q + q 1 }
        ? != inside ( __tk_named f r ) { ^ g } {}
        = k + k 1
    }
    = . g ok T
    ^ g
}

@ __tk_named LlFn f s r → i {
    : ~ i n 0
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] . f blocks ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) { ? ( ll_has_reg_tok ( string_data ( vec_at [String] ls j ) ) r ) { = n + n 1 } {} = j + j 1 }
        = b + b 1
    }
    ^ n
}

// Is line `l` the call `c` of a function that gives a `ret`, and nothing more: nothing before, no attribute,
// nothing behind its last argument?
@ __tk_whole String l LlCall c s ret → b {
    : String w ( string_from `  ` )
    ? > ( string_len . c res ) 0 { ( string_push_str w ( string_data . c res ) ) ( string_push_str w ` = ` ) } {}
    ( string_push_str w ( string_data ( __tk_cat5 `call ` ret ` ` ( string_data . c callee ) `(` ) ) )
    : ~ i k 0
    ~ < k ( vec_len [String] . c raw_args ) {
        ? > k 0 { ( string_push_str w `, ` ) } {}
        ( string_push_str w ( string_data ( string_trim ( vec_at [String] . c raw_args k ) ) ) )
        = k + k 1
    }
    ( string_push_str w `)` )
    ^ ( string_eq l w )
}

@ __tk_arg ( Vec String ) args i k s ty → String {
    : String a ( string_trim ( vec_at [String] args k ) )
    ^ ? ( string_starts_with a ty ) ( string_substr a ( nurl_str_len ty ) - ( string_len a ) ( nurl_str_len ty ) ) ( string_new )
}

// Where `%r = load ptr, ptr %p` reads: %p, where the line stands in front of line `j`, from `at` on, with
// nothing between that stores or calls but the questions (which write flags alone); empty else.
@ __tk_read_from ( Vec String ) ls i at i j String r → String {
    : String def ( string_from `  ` )
    ( string_push_str def ( string_data r ) )
    ( string_push_str def ` = load ptr, ptr ` )
    : ~ i k - j 1
    ~ >= k at {
        : String l ( vec_at [String] ls k )
        ? ( string_starts_with l ( string_data def ) ) { ^ ( string_trim ( string_substr l ( string_len def ) - ( string_len l ) ( string_len def ) ) ) } {}
        ? ! ( string_starts_with l `  %` ) { ^ ( string_new ) } {}
        ? && ( string_contains l `call ` ) ! ( string_contains l ` = call i1 @__nurl_view_take(` ) { ^ ( string_new ) } {}
        ? || || ( string_contains l ` = invoke ` ) ( string_contains l ` = atomicrmw ` ) ( string_contains l ` = cmpxchg ` ) { ^ ( string_new ) } {}
        = k - k 1
    }
    ^ ( string_new )
}

// Is `ty` a named type that is one pointer?
@ __tk_one_pointer LlMod m String ty → b {
    : i k ( ll_map_get . m type_idx ( string_data ty ) )
    ^ && >= k 0 ( nc_is ( vec_at [String] . m type_body ? < k 0 0 k ) `{i8*}` )
}

// The blocks that `g` stands for, the first of them with `head` before; the label of the one that the
// block's other lines go on in.
@ __tk_write TkSeg g ( Vec String ) ls ( Vec String ) head String label i n inout ( Vec LlBlock ) out → String {
    : ~ ( Vec String ) cur ( vec_clone [String] head )
    : ~ String lab ( string_clone label )
    : i nv ( vec_len [String] . g slot )
    : String on ( __tk_name ( string_data label ) `on` n 0 )
    : s ty ( string_data . g ty )
    : s field ( string_data . g field )
    : ~ i k 0
    ~ < k nv {
        : s flag ( string_data ( vec_at [String] . g flag k ) )
        : s slot ( string_data ( vec_at [String] . g slot k ) )
        : String next ( __tk_name ( string_data label ) `ask` n + k 1 )
        : String same ( __tk_name ( string_data label ) `same` n k )
        : String take ( __tk_name ( string_data label ) `take` n k )
        : String l ( __tk_reg `l` n k )
        ( vec_push [String] cur ( __tk_cat5 `  ` ( string_data l ) ` = load i1, i1* ` flag `` ) )
        ( vec_push [String] cur ( __tk_br ( string_data l ) ( string_data next ) ( string_data same ) ) )
        ( vec_push [LlBlock] out @ LlBlock { lab cur } )
        : ( Vec String ) two ( vec_new [String] )
        : String e ( __tk_reg `e` n k )
        : String nn ( __tk_reg `n` n k )
        : String q ( __tk_reg `s` n k )
        : ~ String l1 ( __tk_cat5 `  ` ( string_data nn ) ` = icmp ne ptr ` ( string_data ( vec_at [String] . g key k ) ) `, null` )
        ( vec_push [String] two l1 )
        : String l2 ( __tk_cat5 `  ` ( string_data e ) ` = icmp eq ptr ` ( string_data ( vec_at [String] . g key k ) ) `, ` )
        ( string_push_str l2 ( string_data . g old ) )
        ( vec_push [String] two l2 )
        : String l3 ( __tk_cat5 `  ` ( string_data q ) ` = and i1 ` ( string_data e ) `, ` )
        ( string_push_str l3 ( string_data nn ) )
        ( vec_push [String] two l3 )
        ( vec_push [String] two ( __tk_br ( string_data q ) ( string_data take ) ( string_data next ) ) )
        ( vec_push [LlBlock] out @ LlBlock { same two } )
        : ( Vec String ) three ( vec_new [String] )
        : String v ( __tk_reg `v` n k )
        : String t1 ( __tk_cat5 `  ` ( string_data v ) ` = load ` ty `, ` )
        ( string_push_str t1 ( string_data ( __tk_cat5 ty `* ` field `` `` ) ) )
        ( vec_push [String] three t1 )
        ( vec_push [String] three ( __tk_store ty ( string_data v ) slot ) )
        ( vec_push [String] three ( __tk_store `i1` `1` flag ) )
        // (…and the new one is put where it was)
        : ~ i q3 . g tail
        ~ <= q3 . g last {
            ? ( string_eq . ( ll_parse_store ( string_data ( vec_at [String] ls q3 ) ) ) ptr . g field ) { ( vec_push [String] three ( string_clone ( vec_at [String] ls q3 ) ) ) } {}
            = q3 + q3 1
        }
        ( vec_push [String] three ( __tk_cat5 `  br label %` ( string_data on ) `` `` `` ) )
        ( vec_push [LlBlock] out @ LlBlock { take three } )
        = lab next
        = cur ( vec_new [String] )
        = k + k 1
    }
    // (none took it)
    : String yes ( string_from `(i1 true, ` )
    : String under ( __tk_cat5 `(i1 ` ( string_data . g cond ) `, ` `` `` )
    : ~ i j . g tail
    ~ <= j . g last {
        : String l ( vec_at [String] ls j )
        ? == j . g rel {
            : i p ( nurl_str_find ( string_data l ) ( string_data under ) )
            : String r ( string_substr l 0 p )
            ( string_push_str r ( string_data yes ) )
            ( string_push_str r ( string_data ( string_substr l + p ( string_len under ) - ( string_len l ) + p ( string_len under ) ) ) )
            ( vec_push [String] cur r )
        } { ( vec_push [String] cur ( string_clone l ) ) }
        = j + j 1
    }
    ( vec_push [String] cur ( __tk_cat5 `  br label %` ( string_data on ) `` `` `` ) )
    ( vec_push [LlBlock] out @ LlBlock { lab cur } )
    ^ on
}

@ __tk_cat5 s a s b s c s d s e → String {
    : String o ( string_from a )
    ( string_push_str o b )
    ( string_push_str o c )
    ( string_push_str o d )
    ( string_push_str o e )
    ^ o
}

@ __tk_store s ty s v s at → String {
    : String o ( __tk_cat5 `  store ` ty ` ` v `, ` )
    ( string_push_str o ty )
    ( string_push_str o `* ` )
    ( string_push_str o at )
    ^ o
}

@ __tk_br s c s yes s no → String {
    : String o ( __tk_cat5 `  br i1 ` c `, label %` yes `, label %` )
    ( string_push_str o no )
    ^ o
}

// A label, and a register, of the questions' own.
@ __tk_name s label s what i n i k → String {
    : String o ( __tk_cat5 label `.tk.` what `` `` )
    ( string_push_int o n )
    ( string_push_str o `.` )
    ( string_push_int o k )
    ^ o
}

@ __tk_reg s what i n i k → String {
    : String o ( string_from `%` )
    ( string_push_str o ( string_data ( __tk_name `` what n k ) ) )
    ^ o
}

// Each `phi` of `bs` that names block `was[k]` as the one a run comes from names `now[k]`.
@ __tk_joins inout ( Vec LlBlock ) bs ( Vec String ) was ( Vec String ) now → v {
    : ( HashMap String i ) ix ( map_new [String i] )
    : ( Vec String ) to ( vec_new [String] )
    : ~ i k 0
    ~ < k ( vec_len [String] was ) {
        ( ll_map_set ix ( string_data ( __tk_cat5 `%` ( string_data ( vec_at [String] was k ) ) `` `` `` ) ) k )
        ( vec_push [String] to ( __tk_cat5 `%` ( string_data ( vec_at [String] now k ) ) `` `` `` ) )
        = k + k 1
    }
    : ~ i b 0
    ~ < b ( vec_len [LlBlock] bs ) {
        : ( Vec String ) ls . ( vec_at [LlBlock] bs b ) lines
        : ~ i j 0
        ~ < j ( vec_len [String] ls ) {
            ? ( string_contains ( vec_at [String] ls j ) ` = phi ` ) { ( vec_set [String] ls j ( tow_renamed ( vec_at [String] ls j ) ix to ) ) } {}
            = j + j 1
        }
        = b + b 1
    }
}
