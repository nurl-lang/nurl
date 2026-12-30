// tv_helpers.nu — the helpers that callers know by name, for the drop validator (tv.nu)
//
// A call of `@__nurl_cloneif_T`, `@__nurl_clear_if` … is read by what the helper of that
// name does (docs in compiler/nurlc.nu, where they are written). So the helper has to do it:
// its body is the one nurlc writes, line for line, or there is no answer (AGORA-2107). Walked
// as a function like any other it had one whatever it did, there being no summary of it to
// hold it to.
//
// Nothing here is a destructor: those are read part by part (tv_glue.nu).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/hashmap.nu`
$ `util.nu`
$ `llvm_ir.nu`
$ `tv_core.nu`

// The form of the helper `name`: its parameters, then its lines and labels (the first block's
// goes unsaid), one a line. `$T` is the type it is for, `$N` the end of its name, which says
// that type; a line after `?` may be left out where no caller runs under a `recover`. `` for a
// name that is no such helper's.
@ __th_form s name → s {
    ? != 0 ( nurl_str_starts name `__nurl_cloneif_` ) { ^ `i1 %c, $T %v\nbr i1 %c, label %d, label %x\nd:\n%r = call $T @__nurl_clone_$N($T %v)\nret $T %r\nx:\nret $T %v` } {}
    ? != 0 ( nurl_str_starts name `__nurl_cloneifk_` ) { ^ `ptr %k, i1 %l, $T %v\n%kv = load i1, ptr %k\n%c = and i1 %kv, %l\n%r = call $T @__nurl_cloneif_$N(i1 %c, $T %v)\nret $T %r` } {}
    ? != 0 ( nurl_str_starts name `__nurl_cloneifkr_` ) { ^ `ptr %k, ptr %o, $T %v\n%kv = load i1, ptr %k\n%ov = load i1, ptr %o\n%b = xor i1 %ov, 1\n%c = and i1 %kv, %b\n%r = call $T @__nurl_cloneif_$N(i1 %c, $T %v)\nret $T %r` } {}
    ? != 0 ( nurl_str_eq name `__nurl_clear_if` ) { ^ `ptr %k, ptr %f\n%c = load i1, ptr %k\n%o = load i1, ptr %f\n%n = select i1 %c, i1 0, i1 %o\nstore i1 %n, ptr %f\nret void` } {}
    ? != 0 ( nurl_str_eq name `__nurl_ret_own` ) { ^ `ptr %d, ptr %o\n%dv = load i1, ptr %d\nbr i1 %dv, label %t, label %s\nt:\n%g = call i64 @nurl_ret_hown_get()\n%b = icmp ne i64 %g, 0\nret i1 %b\ns:\n%ov = load i1, ptr %o\nret i1 %ov` } {}
    ? != 0 ( nurl_str_eq name `__nurl_hown_pub` ) { ^ `ptr %d, ptr %s\n%dv = load i1, ptr %d\nbr i1 %dv, label %t, label %x\nt:\n%sv = load i1, ptr %s\n%z = zext i1 %sv to i64\ncall void @nurl_ret_hown_set(i64 %z)\nbr label %x\nx:\nret void` } {}
    ? != 0 ( nurl_str_eq name `__nurl_hown_fwd` ) { ^ `ptr %d, ptr %o\n%dv = load i1, ptr %d\nbr i1 %dv, label %x, label %t\nt:\n%ov = load i1, ptr %o\n%z = zext i1 %ov to i64\ncall void @nurl_ret_hown_set(i64 %z)\nbr label %x\nx:\nret void` } {}
    ? != 0 ( nurl_str_eq name `__nurl_ret_owned_pub` ) { ^ `i1 %need, i64 %p\nbr i1 %need, label %pub, label %done\npub:\ncall void @nurl_ret_owned_set(i64 %p)\nbr label %done\ndone:\nret void` } {}
    ? != 0 ( nurl_str_eq name `__nurl_ret_owned_ask` ) { ^ `i1 %ask\nbr i1 %ask, label %get, label %done\nget:\n%p = call i64 @nurl_ret_owned_get()\nbr label %done\ndone:\n%r = phi i64 [ 0, %entry ], [ %p, %get ]\nret i64 %r` } {}
    ? != 0 ( nurl_str_eq name `__nurl_rawstr_release` ) { ^ `i1 %c, ptr %p\nbr i1 %c, label %t, label %x\nt:\n%v = load i8*, ptr %p\nstore i8* null, ptr %p\ncall void @nurl_free(i8* %v)\nbr label %x\nx:\nret void` } {}
    ? != 0 ( nurl_str_eq name `__nurl_rawstr_handback` ) { ^ `ptr %p, i8* %r, ptr %q\n%v = load i8*, ptr %p\nstore i8* null, ptr %p\n%e = icmp eq i8* %v, %r\nbr i1 %e, label %k, label %f\nk:\nstore i64 1, ptr %q\nbr label %x\nf:\ncall void @nurl_free(i8* %v)\nbr label %x\nx:\nret void` } {}
    ? != 0 ( nurl_str_eq name `__nurl_argxfer` ) { ^ `ptr %f, ptr %s, i8* %v\n%c = load i1, ptr %f\n%p = load i8*, ptr %s\n%e = icmp eq i8* %p, %v\n%h = and i1 %c, %e\ncall void @__nurl_argxfen(ptr %f, ptr %s, i8* %v)\nbr i1 %h, label %t, label %x\nt:\n?call void @nurl_journal_forget(i8* %p)\nbr label %x\nx:\nret void` } {}
    ? != 0 ( nurl_str_eq name `__nurl_argxfen` ) { ^ `ptr %f, ptr %s, i8* %v\n%c = load i1, ptr %f\nbr i1 %c, label %t, label %x\nt:\n%p = load i8*, ptr %s\n%e = icmp eq i8* %p, %v\nbr i1 %e, label %z, label %x\nz:\nstore i8* null, ptr %s\nbr label %x\nx:\nret void` } {}
    ? != 0 ( nurl_str_eq name `__nurl_view_take` ) { ^ `ptr %f, ptr %k, ptr %o, i1 %t\n%n = icmp ne ptr %k, null\n%e = icmp eq ptr %k, %o\n%s = and i1 %e, %n\n%l = load i1, ptr %f\n%x = or i1 %l, %t\n%y = xor i1 %x, true\n%c = and i1 %s, %y\n%g = or i1 %l, %c\nstore i1 %g, ptr %f\n%r = or i1 %t, %c\nret i1 %r` } {}
    ? != 0 ( nurl_str_eq name `__nurl_taken_check` ) { ^ `i1 %t, ptr %m\nbr i1 %t, label %p, label %o\np:\ncall void @nurl_panic(ptr %m)\nunreachable\no:\nret void` } {}
    ^ ``
}

// How long the part of `name` before the type is; 0 where the helper is for no type.
@ th_stem s name → i {
    ? != 0 ( nurl_str_starts name `__nurl_cloneif_` ) { ^ 15 } {}
    ? != 0 ( nurl_str_starts name `__nurl_cloneifk_` ) { ^ 16 } {}
    ^ ? != 0 ( nurl_str_starts name `__nurl_cloneifkr_` ) 17 0
}

// `line` with `$T` and `$N` filled in.
@ __th_fill s line s ty s nm → String {
    : String o ( string_new )
    : i n ( nurl_str_len line )
    : ~ i k 0
    ~ < k n {
        : i c ( nurl_str_get line k )
        ? && == c 36 < + k 1 n {
            ( string_push_str o ? == ( nurl_str_get line + k 1 ) 84 ty nm )
            = k + k 2
        } { ( string_push_char o c ) = k + k 1 }
    }
    ^ o
}

// May a function that calls the helper `name` run under a `recover`?
@ __th_recovered LlMod m TvCtx ctx s name → b {
    ? ! . m has_recover { ^ F } {}
    ? ! . ctx has_may_panic { ^ T } {}
    : String call ( string_from `@` )
    ( string_push_str call name )
    ( string_push_str call `(` )
    : ~ i fi 0
    ~ < fi ( vec_len [LlFn] . m fns ) {
        : LlFn f ( vec_at [LlFn] . m fns fi )
        ? ( ll_map_has . ctx under_recover ( string_data . f name ) ) {
            : ~ i b 0
            ~ < b ( vec_len [LlBlock] . f blocks ) {
                : ( Vec String ) ls . ( vec_at [LlBlock] . f blocks b ) lines
                : ~ i j 0
                ~ < j ( vec_len [String] ls ) {
                    ? ( string_contains ( vec_at [String] ls j ) ( string_data call ) ) { ^ T } {}
                    = j + j 1
                }
                = b + b 1
            }
        } {}
        = fi + fi 1
    }
    ^ F
}

// Is `l` the line `form` filled in? But for blanks: a parameter's type is kept without.
@ __th_same s l s form s ty s nm → b {
    ^ ( string_eq ( tv_no_blanks l ) ( tv_no_blanks ( string_data ( __th_fill form ty nm ) ) ) )
}

// Is `f` such a helper: 0 no; 1 one with the body nurlc writes; 2 one with another?
@ th_check LlFn f LlMod m TvCtx ctx → i {
    : s name ( string_data . f name )
    : s form ( __th_form name )
    ? == 0 ( nurl_str_len form ) { ^ 0 } {}
    : i stem ( th_stem name )
    : String nm ( string_from ? > stem 0 ( nurl_str_slice name stem - ( nurl_str_len name ) stem ) `` )
    // (the type: that of the last parameter, the value)
    : i np ( vec_len [String] . f params )
    ? || == np 0 != np ( vec_len [String] . f ptypes ) { ^ 2 } {}
    : String ty ( string_trim ( vec_at [String] . f ptypes - np 1 ) )
    : ( Vec String ) want ( string_split ( string_from form ) `\n` )
    // The parameters.
    : ~ String sig ( string_new )
    : ~ i k 0
    ~ < k np {
        ? > k 0 { ( string_push_str sig `, ` ) } {}
        ( string_push_str sig ( string_data ( string_trim ( vec_at [String] . f ptypes k ) ) ) )
        ( string_push_str sig ` ` )
        ( string_push_str sig ( string_data ( vec_at [String] . f params k ) ) )
        = k + k 1
    }
    ? ! ( __th_same ( string_data sig ) ( string_data ( vec_at [String] want 0 ) ) ( string_data ty ) ( string_data nm ) ) { ^ 2 } {}
    // The blocks, each line in its turn.
    : i nw ( vec_len [String] want )
    : ~ i w 1
    : ~ i bi 0
    ~ < bi ( vec_len [LlBlock] . f blocks ) {
        : LlBlock blk ( vec_at [LlBlock] . f blocks bi )
        ? > bi 0 {
            : String lab ( string_clone . blk label )
            ( string_push_str lab `:` )
            ? || >= w nw ! ( string_eq lab ( vec_at [String] want w ) ) { ^ 2 } {}
            = w + w 1
        } {}
        : ~ i li 0
        ~ < li ( vec_len [String] . blk lines ) {
            : String l ( string_trim ( vec_at [String] . blk lines li ) )
            ? >= w nw { ^ 2 } {}
            : s wl ( string_data ( vec_at [String] want w ) )
            ? == 63 ( nurl_str_get wl 0 ) {
                : b here ( nc_is l ( nurl_str_slice wl 1 - ( nurl_str_len wl ) 1 ) )
                ? && ! here ( __th_recovered m ctx name ) { ^ 2 } {}
                ? here { = li + li 1 } {}
            } {
                ? ! ( __th_same ( string_data l ) wl ( string_data ty ) ( string_data nm ) ) { ^ 2 } {}
                = li + li 1
            }
            = w + w 1
        }
        = bi + bi 1
    }
    ^ ? == w nw 1 2
}
