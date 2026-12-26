// src/mem.nu — the guest's memory: pages, the software TLB, the slow paths.
//
// An access goes through the hart's software TLB; what the TLB does not
// answer (a first access, a page boundary, a page that holds decoded code, a
// device, a fault) comes here, and translate.nu says where it leads.

$ `machine.nu`
$ `code.nu`
$ `mmio.nu`
$ `room.nu`
$ `jit/space.nu`

: i MOVE_CHUNK 1048576

// The window offset of an access of n bytes at ea, or -1 when the TLB `tb`
// has no answer: another page, a page boundary inside the access, or no
// permission.
inline @ tlb_find Hart h i tb i ea i n → i {
    : i k + tb & >> ea 11 - TLB_WORDS 2
    ^ ? == ( hg h k ) & + ea - n 1 -4096 + ea ( hg h + k 1 ) -1
}

@ tlb_put Machine m i tb i va i off → v {
    : i k + tb & >> va 11 - TLB_WORDS 2
    ( hs . m hart k & va -4096 )
    ( hs . m hart + k 1 - off & va -4096 )
}

@ tlb_clear Machine m i tb i words → v {
    : ~ i k 0
    ~ < k words { ( hs . m hart + tb k TLB_NONE ) = k + k 2 }
}

@ tlb_clear_all Machine m → v {
    ( tlb_clear m H_TLB_R TLB_WORDS )
    ( tlb_clear m H_TLB_W TLB_WORDS )
    ( tlb_clear m H_TLB_X TLB_X_WORDS )
}

// Is va an address of the guest's address space?
inline @ va_ok Machine m i va → b { ^ < # u64 va # u64 << 1 & ( ctl m M_BITS ) 63 }

// ── the slow paths ──────────────────────────────────────────────

@ load_slow Machine m i ea i n → i {
    : i to ( va_route m ea FOR_LOAD )
    ? ( is_refused to ) { ( raise m ( refused_cause to ) ea ) ^ 0 } {}
    : i at & ea PAGE_MASK
    ? <= + at n PAGE_SIZE {
        ? ( is_device to ) { ^ ( device_load m ea ( device_address to ) n ) } {}
        ( tlb_put m H_TLB_R ea to )
        ^ ( load_bytes m + to at n )
    } {}
    // the access runs into the next page
    : i ea2 + | ea PAGE_MASK 1
    : i to2 ( va_route m ea2 FOR_LOAD )
    ? ( is_refused to2 ) { ( raise m ( refused_cause to2 ) ea2 ) ^ 0 } {}
    ? | ( is_device to ) ( is_device to2 ) { ( raise m EXC_LOAD_ACCESS ea ) ^ 0 } {}
    : i n1 - PAGE_SIZE at
    ^ | ( load_bytes m + to at n1 ) << ( load_bytes m to2 - n n1 ) * n1 8
}

// n bytes (1 to 8) at a window offset, zero-extended
@ load_bytes Machine m i off i n → i {
    : Win w . . m bus win
    ?? n {
        8 → { ^ ( win_ld8s w off ) }
        4 → { ^ ( win_ld4u w off ) }
        2 → { ^ ( win_ld2u w off ) }
        1 → { ^ ( win_ld1u w off ) }
        _ → {}
    }
    : ~ i x 0
    : ~ i k 0
    ~ < k n { = x | x << ( win_ld1u w + off k ) & * k 8 63 = k + k 1 }
    ^ x
}

@ store_bytes Machine m i off i n i x → v {
    : Win w . . m bus win
    ?? n {
        8 → { ( win_st8 w off x ) ^ v }
        4 → { ( win_st4 w off x ) ^ v }
        2 → { ( win_st2 w off x ) ^ v }
        1 → { ( win_st1 w off x ) ^ v }
        _ → {}
    }
    : ~ i k 0
    ~ < k n { ( win_st1 w + off k >> x & * k 8 63 ) = k + k 1 }
}

// A page that holds decoded code gets no entry in the write TLB, so every
// store to it comes here and drops the records it changes.
@ store_slow Machine m i ea i n i x → v {
    : i to ( va_route m ea FOR_STORE )
    ? ( is_refused to ) { ( raise m ( refused_cause to ) ea ) ^ v } {}
    : i at & ea PAGE_MASK
    ? <= + at n PAGE_SIZE {
        ? ( is_device to ) { ( device_store m ea ( device_address to ) n x ) ^ v } {}
        ? ( code_in_page m to ) { ( code_changed m + to at n ) } { ( tlb_put m H_TLB_W ea to ) }
        ( store_bytes m + to at n x )
        ^ v
    } {}
    : i ea2 + | ea PAGE_MASK 1
    : i to2 ( va_route m ea2 FOR_STORE )
    ? ( is_refused to2 ) { ( raise m ( refused_cause to2 ) ea2 ) ^ v } {}
    ? | ( is_device to ) ( is_device to2 ) { ( raise m EXC_STORE_ACCESS ea ) ^ v } {}
    : i n1 - PAGE_SIZE at
    ( code_changed m + to at n1 )
    ( code_changed m to2 - n n1 )
    ( store_bytes m + to at n1 x )
    ( store_bytes m to2 - n n1 >> x & * n1 8 63 )
}

// ── atomics ─────────────────────────────────────────────────────

// The window offset of an aligned access of n bytes, or -1 with the
// exception raised. Everything but a load reserved needs write permission,
// and faults as a store does.
@ amo_at Machine m i ea i n b lr → i {
    : b aligned == & ea - n 1 0
    : i t ( tlb_find . m hart ? lr H_TLB_R H_TLB_W ea n )
    ? & aligned >= t 0 { ^ t } {}
    : i off ( va_route m ea ? lr FOR_LOAD FOR_STORE )
    ? ( is_refused off ) { ( raise m ( refused_cause off ) ea ) ^ -1 } {}
    // no device takes part in atomic operations
    ? ( is_device off ) { ( raise m ? lr EXC_LOAD_ACCESS EXC_STORE_ACCESS ea ) ^ -1 } {}
    ? ! aligned { ( raise m ? lr EXC_LOAD_MISALIGNED EXC_STORE_MISALIGNED ea ) ^ -1 } {}
    : i at + off & ea PAGE_MASK
    ? lr { ( tlb_put m H_TLB_R ea off ) ^ at } {}
    // a page that something was made from has no entry; the caller sees to it
    ? ! ( code_in_page m off ) { ( tlb_put m H_TLB_W ea off ) } {}
    ^ at
}

// ── mapping ─────────────────────────────────────────────────────

// Is [va, va + len) whole pages inside the address space?
@ range_ok Machine m i va i len → b {
    : i top << 1 & ( ctl m M_BITS ) 63
    ^ & & & & >= va 0 > len 0 == & | va len PAGE_MASK 0 <= len top <= va - top len
}

// What the host may let generated code do with a page, given its flags.
@ __host_how i flags → i { ^ ? == & flags | PG_W PG_WATCH PG_W 3 ? != 0 & flags 7 1 0 }

// Tell the host what may be done with n pages from `first` on, where its
// permissions follow the guest's at all. A host that has no room for one
// more range of pages takes the generated code with it. On a system machine n
// is 1, and this is about what the views show.
@ host_protect Machine m i first i n i how → v {
    ? == ( ctl m M_HOST_PROT ) 0 { ^ v } {}
    ? != ( ctl m M_SYSTEM ) 0 { ( space_protect m first how ) ^ v } {}
    ? ! ( win_protect . . m bus win << first PAGE_LOG2 << n PAGE_LOG2 how ) { ( jit_stop m ) } {}
}

// A page that may be written or executed may be read, as Linux has it on
// every hart that translates addresses.
@ __full_prot i prot → i { ^ & 7 | prot ? != 0 & prot | PG_W PG_X PG_R 0 }

// Map whole pages with the permissions `prot` (PG_R | PG_W | PG_X), zeroed.
// F when the range is not in the address space or the machine may not hold
// that many pages; then nothing has changed.
@ mem_map Machine m i va i len i prot0 → b {
    ? ! ( range_ok m va len ) { ^ F } {}
    : i first >> va PAGE_LOG2
    : i n >> len PAGE_LOG2
    : i prot ( __full_prot prot0 )
    : Cells pages . m pages
    ? > n ( ctl m M_PAGE_LIMIT ) { ^ F } {}
    : ~ i fresh 0
    : ~ i k 0
    ~ < k n { ? == & ( cg pages + first k ) PG_MAP 0 { = fresh + fresh 1 } {} = k + k 1 }
    ? > + ( ctl m M_MAPPED ) fresh ( ctl m M_PAGE_LIMIT ) { ^ F } {}
    // opened first, to be cleared
    ( host_protect m first n 3 )
    = k 0
    ~ < k n {
        : i old ( cg pages + first k )
        ? != & old PG_WATCH 0 { ( code_drop m + first k ) } {}
        ? != & old PG_USED 0 { ( win_zero . . m bus win << + first k PAGE_LOG2 PAGE_SIZE ) } {}
        ( cs pages + first k | prot | PG_MAP PG_USED )
        = k + k 1
    }
    ? != ( __host_how prot ) 3 { ( host_protect m first n ( __host_how prot ) ) } {}
    ? > fresh 0 { ( ctl_set m M_MAPPED + ( ctl m M_MAPPED ) fresh ) ( room_changed m first n ) } {}
    // the TLB never holds a page that is not mapped
    ? != fresh n { ( tlb_clear_all m ) } {}
    // what LR reserved may have been there
    ( hs . m hart H_RES -1 )
    ^ T
}

// May [va, va + len) be mapped, over whatever is there, without the machine
// holding more pages than it may?
@ mem_fits Machine m i va i len → b {
    : i n >> len PAGE_LOG2
    ? | ! ( range_ok m va len ) > n ( ctl m M_PAGE_LIMIT ) { ^ F } {}
    : ~ i there 0
    : ~ i k 0
    ~ < k n { ? != & ( cg . m pages + >> va PAGE_LOG2 k ) PG_MAP 0 { = there + there 1 } {} = k + k 1 }
    ^ <= - + ( ctl m M_MAPPED ) n there ( ctl m M_PAGE_LIMIT )
}

// Take whole pages away. Pages that are not mapped are left alone.
@ mem_unmap Machine m i va i len → b {
    ? ! ( range_ok m va len ) { ^ F } {}
    : i first >> va PAGE_LOG2
    : i n >> len PAGE_LOG2
    // The host gets its memory back: what a guest maps, uses and gives up
    // elsewhere again and again would otherwise add up past its limit.
    : i keep ? ( win_discard . . m bus win va len ) 0 PG_USED
    : ~ i gone 0
    : ~ i k 0
    ~ < k n {
        // as many pages as one word of `rooms` is about, and past them in one
        // step when they are free: a guest may give up all there is
        : i pg + first k
        : i edge - ROOM_PAGES & pg - ROOM_PAGES 1
        : i part ? < edge - n k edge - n k
        ? != ( cg . m rooms >> pg ROOM_LOG2 ) 0 {
            : ~ i j 0
            ~ < j part {
                : i old ( cg . m pages + pg j )
                ? != & old PG_WATCH 0 { ( code_drop m + pg j ) } {}
                ? != & old PG_MAP 0 { = gone + gone 1 } {}
                ? != old 0 { ( cs . m pages + pg j & old keep ) } {}
                = j + j 1
            }
            ( cs . m rooms >> pg ROOM_LOG2 ? == part ROOM_PAGES 0 ROOM_ASK )
        } {}
        = k + k part
    }
    ? > gone 0 { ( host_protect m first n 0 ) } {}
    ( ctl_set m M_MAPPED - ( ctl m M_MAPPED ) gone )
    ( tlb_clear_all m )
    // what LR reserved may have been there
    ( hs . m hart H_RES -1 )
    ^ T
}

// Zero [va, va + n) in mapped pages.
@ mem_zero Machine m i va i n → v {
    ? ! ( mem_allows m va n PG_MAP ) { ^ v } {}
    : ~ i done 0
    ~ < done n {
        : i rest - n done
        : i room - PAGE_SIZE & + va done PAGE_MASK
        : i k ? < room rest room rest
        : i pg >> + va done PAGE_LOG2
        ( code_changed m + va done k )
        ( host_open m pg )
        ( win_zero . . m bus win + va done k )
        ( host_shut m pg )
        = done + done k
    }
}

// Take the pages of [from, from + len) to `to`, where there are none, with the
// permissions `prot`. They go piece by piece, each before it comes, so the
// machine holds no more of them on the way.
@ mem_move Machine m i to i from i len i prot → v {
    : ~ i done 0
    ~ < done len {
        : i k ? > - len done MOVE_CHUNK MOVE_CHUNK - len done
        : ( Vec u ) part ( vec_new [u] )
        // whatever the guest itself may do there
        ? == & prot PG_R 0 { ( mem_protect m + from done k PG_R ) } {}
        ( mem_read m + from done k part )
        ( mem_unmap m + from done k )
        ( mem_map m + to done k prot )
        ( mem_write m + to done ( slice_from_vec [u] part ) T )
        = done + done k
    }
}

// Copy bytes out of guest memory, appended to `out`. F, with nothing
// appended, when any page of the range may not be read.
@ mem_read Machine m i va i n ( Vec u ) out → b {
    ? ! ( mem_allows m va n PG_R ) { ^ F } {}
    ( win_read . . m bus win va n out )
    ^ T
}

// Copy a slice into guest memory, whatever the pages allow the guest
// itself when `force`. F, with nothing written, when a page is missing.
@ mem_write Machine m i va ( Slice u ) src b force → b {
    : i n ( slice_len [u] src )
    ? ! ( mem_allows m va n ? force PG_MAP PG_W ) { ^ F } {}
    : ~ i done 0
    ~ < done n {
        : i at & + va done PAGE_MASK
        : i rest - n done
        : i k ? < - PAGE_SIZE at rest - PAGE_SIZE at rest
        : i pg >> + va done PAGE_LOG2
        ( code_changed m + va done k )
        ( host_open m pg )
        ( win_write . . m bus win + va done src done k )
        ( host_shut m pg )
        = done + done k
    }
    ^ T
}

// Does every page of [va, va + n) allow `need`?
@ mem_allows Machine m i va i n i need → b {
    ? < n 0 { ^ F } {}
    ? == n 0 { ^ T } {}
    ? | ! ( va_ok m va ) ! ( va_ok m + va - n 1 ) { ^ F } {}
    ? > n << 1 & ( ctl m M_BITS ) 63 { ^ F } {}
    : ~ i pg >> va PAGE_LOG2
    : i last >> + va - n 1 PAGE_LOG2
    ~ <= pg last {
        ? != & ( cg . m pages pg ) need need { ^ F } {}
        = pg + pg 1
    }
    ^ T
}

// How many bytes from va on, up to n, lie in pages that allow `need`?
@ mem_reach Machine m i va i n i need → i {
    : ~ i done 0
    ~ & < done n ( mem_allows m + va done 1 need ) { = done + done - PAGE_SIZE & + va done PAGE_MASK }
    ^ ? < done n done n
}

// Set a flag of PG_* on mapped pages.
@ mem_mark Machine m i va i len i flag → v {
    ? ! ( mem_allows m va len PG_MAP ) { ^ v } {}
    : ~ i pg >> va PAGE_LOG2
    : i end + pg >> len PAGE_LOG2
    ~ < pg end { ( cs . m pages pg | flag ( cg . m pages pg ) ) = pg + pg 1 }
}

// Give mapped pages other permissions; those of PG_LOST have none for good.
// F, with nothing changed, when a page of the range is not mapped.
@ mem_protect Machine m i va i len i prot0 → b {
    ? ! ( range_ok m va len ) { ^ F } {}
    : i first >> va PAGE_LOG2
    : i n >> len PAGE_LOG2
    : i prot ( __full_prot prot0 )
    : ~ i k 0
    ~ < k n { ? == & ( cg . m pages + first k ) PG_MAP 0 { ^ F } {} = k + k 1 }
    = k 0
    ~ < k n {
        // The host is told of runs of pages that are alike: those with nothing
        // in them stay shut for generated code, too.
        : i from k
        : i lost & ( cg . m pages + first k ) PG_LOST
        : i own ? == lost 0 prot 0
        ~ & < k n == & ( cg . m pages + first k ) PG_LOST lost {
            ? != & ( cg . m pages + first k ) PG_WATCH 0 { ( code_drop m + first k ) } {}
            ( cs . m pages + first k | own & ( cg . m pages + first k ) -8 )
            = k + k 1
        }
        ( host_protect m + first from - k from ( __host_how own ) )
    }
    ( tlb_clear_all m )
    ^ T
}

// The host may write to the page at `pg` for a moment, whatever the guest
// may do there; the way back is host_shut.
@ host_open Machine m i pg → v {
    ? != ( ctl m M_SYSTEM ) 0 { ^ v } {}
    ? != ( __host_how ( cg . m pages pg ) ) 3 { ( host_protect m pg 1 3 ) } {}
}

@ host_shut Machine m i pg → v {
    : i how ( __host_how ( cg . m pages pg ) )
    ? != how 3 { ( host_protect m pg 1 how ) } {}
}
