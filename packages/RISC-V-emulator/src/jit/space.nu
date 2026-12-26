// src/jit/space.nu — a system machine's memory as generated code sees it.
//
// Generated code adds a guest address to one base and has the host's. For
// that to be right under address translation the host's page tables have to
// say what the guest's say, and they do: there is a view of memory for each
// way the hart can look at it, physical, as a supervisor, as a user. A view
// starts empty. Code that touches a page that is not in it faults, and the
// page is shown there, with the permissions the guest's tables give, when
// they give any. So a load costs one instruction, as in user mode, and what a
// page costs is paid once until the guest fences it.
//
//   physical   machine mode, or translation off: all of memory, from the start
//   supervisor, user   filled page by page; emptied by SFENCE.VMA, a new satp,
//              and for the supervisor when SUM or MXR change
//
// What a view does not show is for the interpreter: devices, exceptions,
// writes to a page that code was made from, and physical addresses past 2^38.
//
// Code for a guest address belongs to the view it was made under. A fence
// need not throw it away: whether its pages still lead to the memory it was
// made from is looked up, and only what moved is withdrawn.

$ `stdlib/core/vec.nu`
$ `../machine.nu`
$ `../translate.nu`
$ `store.nu`
$ `../mem.nu`

: i VIEW_PHYSICAL 0
: i VIEW_SUPERVISOR 1
: i VIEW_USER 2
: i VIEWS 3

// The words of what is shown: view, guest address, length, window offset,
// and what may be done there (1 or 3). Each lies within two megabytes of
// guest addresses and of memory, and is in the list of either.
: i SH_VIEW 0
: i SH_VA 1
: i SH_LEN 2  // 0 when it is gone
: i SH_OFF 3
: i SH_HOW 4
: i SH_REGION 5  // the next of the same two megabytes of addresses
: i SH_FRAME 6  // the next of the same two megabytes of memory
: i SH_WORDS 7

: i SH_LOG2 21
: i SH_SIZE 2097152
// At this many everything is taken out again: a host has only so many ranges
// of pages to give, 65530 as a rule.
: i SH_MOST 16384

@ is_spaced Machine m → b { ^ & != ( ctl m M_SYSTEM ) 0 != ( ctl m M_HOST_PROT ) 0 }

@ __sh Jit j i s i k → i { ^ ( vec_at [i] . j shown + * s SH_WORDS k ) }

@ __region_of i view i va → i { ^ | << view 18 & >> va SH_LOG2 262143 }

@ __in_view i va → b { ^ & >= va - 0 VIEW_HALF < va VIEW_HALF }

// ── choosing a view ─────────────────────────────────────────────

// Have generated code see memory as the hart does now. F when it cannot:
// machine mode that borrows another mode's view for its data.
@ space_enter Machine m → b {
    : i priv ( hg . m hart H_PRIV )
    ? != ( data_mode m ) priv { ^ F } {}
    : i k ? | == priv 3 == ( hg . m hart H_SATP ) 0 VIEW_PHYSICAL ? == priv 1 VIEW_SUPERVISOR VIEW_USER
    : Jit j ( vec_at [Jit] . m jit 0 )
    ? != k ( jit_w j J_VIEW ) {
        ( jit_w_set j J_VIEW k )
        ( hs . m hart H_MEM ( view_at . j views k ) )
        ( places_seen m )
        // no return may lead into code of another view
        ( jit_w_set j J_SLICE 0 )
    } {}
    ^ T
}

// Jumps look up the code for an address among the current view's places.
@ places_seen Machine m → v {
    : Jit j ( vec_at [Jit] . m jit 0 )
    ( hs . m hart H_PLACES + / ( cells_addr . j places ) 8 << ( jit_w j J_VIEW ) PLACE_LOG2 )
    ( hs . m hart H_PLACE_COUNT ? != ( ctl m M_SYSTEM ) 0 << 1 PLACE_LOG2 << 1 - ( ctl m M_BITS ) PAGE_LOG2 )
}

// ── filling a view ──────────────────────────────────────────────

// Show all of memory in the physical view. F when the host does not.
@ space_open Machine m → b {
    : Jit j ( vec_at [Jit] . m jit 0 )
    ^ ( view_map . j views VIEW_PHYSICAL . . m bus base . . m bus size . . m bus win 0 3 )
}

// Generated code could not reach a guest address. When the guest's tables
// let it, show the page there.
@ space_fault Machine m → v {
    : Jit j ( vec_at [Jit] . m jit 0 )
    : i k ( jit_w j J_VIEW )
    : i va - ( hg . m hart H_FAULT_ADDR ) ( hg . m hart H_MEM )
    ? | == k VIEW_PHYSICAL ! ( __in_view va ) { ^ v } {}
    : b write != ( hg . m hart H_FAULT_WRITE ) 0
    : i why ? write FOR_STORE FOR_LOAD
    : i to ( route_as m va why ? == k VIEW_SUPERVISOR 1 0 )
    ? < to 0 { ^ v } {}
    // a write to a page that code was made from is not made here
    ? & write != 0 & ( cg . m pages >> to PAGE_LOG2 ) PG_WATCH { ^ v } {}
    : Leaf l ( va_leaf m va why )
    : i size << 1 + PAGE_LOG2 * 9 . l level
    ? > size 2097152 { ( jit_w_set j J_BIG 1 ) } {}
    : i span ? > size SH_SIZE SH_SIZE size
    : i how ? == & . l pte | PTE_W PTE_D | PTE_W PTE_D 3 1
    // memory may end inside the page
    : i lo & va - 0 span
    : i off & to - 0 span
    : i left - . . m bus size off
    ? ! ( __show m k lo ? < left span left span off how ) {
        // the host is out of page ranges: start over with an empty view
        ( space_drop m )
        ? ! ( __show m k lo ? < left span left span off how ) { ( jit_stop m ) } {}
    } {}
}

@ __show Machine m i k i va i len i off i how → b {
    : Jit j ( vec_at [Jit] . m jit 0 )
    ? >= / ( vec_len [i] . j shown ) SH_WORDS SH_MOST { ( space_drop m ) } {}
    ? ! ( view_map . j views k va len . . m bus win off how ) { ^ F } {}
    : i r ( __region_of k va )
    // what was there before is there no more
    : ~ i s - ( cg . j by_region r ) 1
    ~ >= s 0 {
        ? & & > ( __sh j s SH_LEN ) 0 < ( __sh j s SH_VA ) + va len < va + ( __sh j s SH_VA ) ( __sh j s SH_LEN ) { ( __hide_node m s va len ) } {}
        = s - ( __sh j s SH_REGION ) 1
    }
    : i f >> off SH_LOG2
    : i id + 1 / ( vec_len [i] . j shown ) SH_WORDS
    ( vec_push [i] . j shown k ) ( vec_push [i] . j shown va ) ( vec_push [i] . j shown len )
    ( vec_push [i] . j shown off ) ( vec_push [i] . j shown how )
    ( vec_push [i] . j shown ( cg . j by_region r ) ) ( vec_push [i] . j shown ( cg . j by_frame f ) )
    ( cs . j by_region r id )
    ( cs . j by_frame f id )
    ? == how 3 {
        : ~ i pg >> off PAGE_LOG2
        : i end >> + off len PAGE_LOG2
        ~ < pg end {
            ? != 0 & ( cg . m pages pg ) PG_WATCH {
                ? ! ( view_protect . j views k + va - << pg PAGE_LOG2 off PAGE_SIZE 1 ) { ^ F } {}
            } {}
            = pg + pg 1
        }
    } {}
    ^ T
}

// [va, va + len) of what node s showed is something else now. A page in the
// middle of a larger one can only come from tables that changed without a
// fence; then none of the node is good.
@ __hide_node Machine m i s i va i len → v {
    : Jit j ( vec_at [Jit] . m jit 0 )
    : i v0 ( __sh j s SH_VA )
    : i n0 ( __sh j s SH_LEN )
    ( vec_put [i] . j shown + * s SH_WORDS SH_LEN 0 )
    ? < v0 va { ( view_shut . j views ( __sh j s SH_VIEW ) v0 - va v0 ) } {}
    ? > + v0 n0 + va len { ( view_shut . j views ( __sh j s SH_VIEW ) + va len - + v0 n0 + va len ) } {}
}

// ── emptying it ─────────────────────────────────────────────────

// Nothing is shown to the supervisor or the user any more.
@ space_drop Machine m → v {
    : Jit j ( vec_at [Jit] . m jit 0 )
    : i n / ( vec_len [i] . j shown ) SH_WORDS
    ? == n 0 { ^ v } {}
    : ~ i s 0
    ~ < s n {
        ( cs . j by_region ( __region_of ( __sh j s SH_VIEW ) ( __sh j s SH_VA ) ) 0 )
        ( cs . j by_frame >> ( __sh j s SH_OFF ) SH_LOG2 0 )
        = s + s 1
    }
    ( vec_clear [i] . j shown )
    ( view_shut . j views VIEW_SUPERVISOR - 0 VIEW_HALF * 2 VIEW_HALF )
    ( view_shut . j views VIEW_USER - 0 VIEW_HALF * 2 VIEW_HALF )
    ( jit_w_set j J_BIG 0 )
}

// the same for the two megabytes round one address
@ __drop_near Machine m i va → v {
    : Jit j ( vec_at [Jit] . m jit 0 )
    : ~ i k VIEW_SUPERVISOR
    ~ <= k VIEW_USER {
        : i r ( __region_of k va )
        : ~ i s - ( cg . j by_region r ) 1
        ? >= s 0 {
            ~ >= s 0 { ( vec_put [i] . j shown + * s SH_WORDS SH_LEN 0 ) = s - ( __sh j s SH_REGION ) 1 }
            ( cs . j by_region r 0 )
            ( view_shut . j views k & va - 0 SH_SIZE SH_SIZE )
        } {}
        = k + k 1
    }
}

// The guest's page tables may have changed: for one address, or with `all`
// for every one.
@ space_fence Machine m i va b all → v {
    ? ! ( is_spaced m ) { ^ v } {}
    : Jit j ( vec_at [Jit] . m jit 0 )
    : b one & & ! all == ( jit_w j J_BIG ) 0 ( __in_view va )
    ? one { ( __drop_near m va ) } { ( space_drop m ) }
    // code whose pages lead elsewhere now, or nowhere, is withdrawn
    : i lo ? one & va - 0 SH_SIZE - 0 VIEW_HALF
    : i hi ? one + lo SH_SIZE VIEW_HALF
    : ~ i k 0
    ~ < k ( vec_len [i] . j coded ) {
        : i at ( vec_at [i] . j coded k )
        : i pg ( vec_at [i] . j coded + k 1 )
        : i view >> at PLACE_LOG2
        : i a >> << at - 64 PLACE_LOG2 - 64 + PLACE_LOG2 PAGE_LOG2
        ? & & > view 0 >= a lo < a hi {
            : i to ( code_seen m a ? == view VIEW_SUPERVISOR 1 0 )
            ? != >> to PAGE_LOG2 pg { ( jit_page_moved m k ) continue } {}
        } {}
        = k + k 2
    }
}

// ── pages code was made from ────────────────────────────────────

// Let generated code write to page pg of memory (3) or not (1), wherever it
// is shown.
@ space_protect Machine m i pg i how → v {
    : Jit j ( vec_at [Jit] . m jit 0 )
    : i off << pg PAGE_LOG2
    : ~ b fine ( view_protect . j views VIEW_PHYSICAL + . . m bus base off PAGE_SIZE how )
    : ~ i s - ( cg . j by_frame >> off SH_LOG2 ) 1
    ~ >= s 0 {
        : i at - off ( __sh j s SH_OFF )
        ? & & == ( __sh j s SH_HOW ) 3 >= at 0 < at ( __sh j s SH_LEN ) {
            ? ! ( view_protect . j views ( __sh j s SH_VIEW ) + ( __sh j s SH_VA ) at PAGE_SIZE how ) { = fine F } {}
        } {}
        = s - ( __sh j s SH_FRAME ) 1
    }
    ? ! fine { ( jit_stop m ) } {}
}
