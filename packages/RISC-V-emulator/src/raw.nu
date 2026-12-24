// src/raw.nu — the emulator's raw memory, all of it.
//
// Three kinds of block, each a power of two in size, each reached only
// through accessors that mask the index into it. An accessor is therefore safe for
// every index a caller can pass, a guest-controlled one included: the worst
// a wrong index does is name another cell of the same block. Everything
// above this file is safe code.
//
//   Hart    64-bit words, HART_WORDS of them: a hart's state
//   Cells   64-bit words: the page words, the decoded code
//   Win     bytes: the guest's memory
//
// A block is an untouched reservation where the host has one to give (the
// pages then cost nothing until they are used) and zeroed heap memory
// elsewhere.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

& `c` @ nurl_vmem_reserve i span → *u

& `c` @ nurl_vmem_commit *u base i old i new → i

& `c` @ nurl_vmem_release *u base i span → v

& `c` @ nurl_vmem_discard *u base i off i len → i

// `span` is the reservation's size in bytes, 0 for heap memory.
raw : Cells { * i p i mask i span }

// `lead` bytes no guest may reach lie on both sides of a window whose pages
// have permissions of their own; 0 where the host gives none. `fd` is the
// descriptor of memory that can be seen elsewhere too, -1 for other memory.
raw : Win { * u p i mask i span i lead i fd }

raw : Hart { * i p i span }

// The hart block's size is a constant, so its accessors' mask is one too.
: i HART_LOG2 14
: i HART_MASK 16383

// Does the host give out an address space without memory behind it? Asked
// with the size a user-mode machine wants: a host may refuse only the large
// ones (a limit on address space, strict overcommit).
unsafe @ host_reserves → b {
    : i n << 1 39
    : *u r ( nurl_vmem_reserve n )
    ? == # i r 0 { ^ F } {}
    : i rc ( nurl_vmem_commit r 0 n )
    ( nurl_vmem_release r n )
    ^ == rc 0
}

// A zeroed block of `bytes` + 64 bytes (the slack keeps an access at the
// last masked index inside it), and in `span` how it is to be released.
raw @ __block i bytes inout i span → *u {
    : i n + bytes 4096
    : *u r ( nurl_vmem_reserve n )
    ? != # i r 0 {
        ? == ( nurl_vmem_commit r 0 n ) 0 { = span n ^ r } {}
        ( nurl_vmem_release r n )
    } {}
    = span 0
    ^ # *u ( nurl_zalloc + bytes 64 )
}

raw @ __unblock * u p i span → v {
    ? == # i p 0 { ^ v } {}
    ? > span 0 { ( nurl_vmem_release p span ) } { ( nurl_free # s p ) }
}

% Drop Cells { unsafe @ drop Cells self → v { ( __unblock # *u . self p . self span ) } }

% Drop Hart { unsafe @ drop Hart self → v { ( __unblock # *u . self p . self span ) } }

% Drop Win {
    unsafe @ drop Win self → v {
        ( __unblock # *u - # i . self p . self lead . self span )
        ? >= . self fd 0 { ( nurl_vmem_shared_free . self fd ) } {}
    }
}

// 2^log2 words, all zero (log2 from 3 to 40)
unsafe @ cells_new i log2 → Cells {
    : i n << 1 ? < log2 3 3 ? > log2 40 40 log2
    : ~ i span 0
    : *u p ( __block * n 8 span )
    ^ @ Cells { # *i p - n 1 span }
}

unsafe @ hart_block → Hart {
    : ~ i span 0
    : *u p ( __block << 8 HART_LOG2 span )
    ^ @ Hart { # *i p span }
}

// How far around a window generated code may miss it, 2^38 + 2^35 bytes:
// jit/facts.nu says why that is enough for a window of 2^38.
: i GUARD 309237645312

// 2^log2 bytes, all zero (log2 from 12 to 46), open to the host. Where it
// has room for them, areas nobody may touch lie on both sides.
unsafe @ win_new i log2 → Win {
    : i n << 1 ? < log2 12 12 ? > log2 46 46 log2
    : ~ i span 0
    : ~ i lead GUARD
    : ~ i at ( __guarded n )
    ? == at 0 { = lead 0 = at # i ( __block n span ) } { = span + n * 2 GUARD }
    ^ @ Win { # *u at - n 1 span lead -1 }
}

& `c` @ nurl_vmem_shared i n → i

& `c` @ nurl_vmem_shared_free i fd → v

& `c` @ nurl_vmem_map *u base i off i len i fd i from i how → i

// The same without guard areas, and where the host can, of memory that Views
// show too.
unsafe @ win_new_shared i log2 → Win {
    : i n << 1 ? < log2 12 12 ? > log2 46 46 log2
    : ~ i span 0
    : *u p ( __block n span )
    ? == span 0 { ^ @ Win { p - n 1 0 0 -1 } } {}
    : i fd ( nurl_vmem_shared n )
    ? & >= fd 0 != ( nurl_vmem_map p 0 n fd 0 3 ) 0 {
        // whatever that left behind, the whole block is open memory again
        ( nurl_vmem_shared_free fd )
        ( nurl_vmem_release p span )
        ^ @ Win { ( __block n span ) - n 1 span 0 -1 }
    } {}
    ^ @ Win { p - n 1 span 0 fd }
}

@ win_is_shared Win w → b { ^ >= . w fd 0 }

// The address of n open bytes with guard areas around them, 0 where the
// host has none to give or gives pages no permissions.
raw @ __guarded i n → i {
    : i whole + n * 2 GUARD
    : *u r ( nurl_vmem_reserve whole )
    ? == # i r 0 { ^ 0 } {}
    ? == ( nurl_vmem_protect r GUARD n 3 ) 0 { ^ + # i r GUARD } {}
    ( nurl_vmem_release r whole )
    ^ 0
}

& `c` @ nurl_vmem_protect *u base i off i len i how → i

// What the host lets anybody do with [o, o + n), whole pages of the
// window: 0 nothing, 1 read, 3 read and write. T where windows have no
// permissions, since then everything is allowed already.
unsafe @ win_protect Win w i o i n i how → b {
    ? == . w lead 0 { ^ T } {}
    ? | | < o 0 < n 0 > o - + . w mask 1 n { ^ F } {}
    ^ == ( nurl_vmem_protect . w p o n how ) 0
}

// Keep a few ranges of pages in hand, or let them go again: a host counts
// how many ranges with permissions of their own a process has, and at its
// limit refuses to split one more. They are single pages with permissions
// other than their neighbours', at the far end of the guard area, where no
// access can reach.
unsafe @ win_spare Win w b keep → v {
    ? == . w lead 0 { ^ v } {}
    : ~ i k 1
    ~ < k 9 {
        ( nurl_vmem_protect . w p - + + . w mask 1 . w lead * k 4096 4096 ? keep 1 0 )
        = k + k 2
    }
}

@ win_guarded Win w → b { ^ != . w lead 0 }

// the whole reservation, for who watches over its faults
raw @ win_reservation Win w → *u { ^ ? == . w lead 0 # *u 0 # *u - # i . w p . w lead }

@ win_reserved Win w → i { ^ . w span }

// the host's address of the window's first byte
unsafe @ win_addr Win w → i { ^ # i . w p }

unsafe @ cells_addr Cells c → i { ^ # i . c p }

// ── words ───────────────────────────────────────────────────────

unsafe inline @ cg Cells c i k → i { ^ . . c p & k . c mask }

unsafe inline @ cs Cells c i k i x → v { = . . c p & k . c mask x }

unsafe inline @ hg Hart h i k → i { ^ . . h p & k HART_MASK }

unsafe inline @ hs Hart h i k i x → v { = . . h p & k HART_MASK x }

// n words from index k on set to x; a range that runs past the block's end
// goes on at its start, as the accessors' masks do
unsafe @ cells_fill Cells c i k i n i x → v {
    : ~ i j 0
    ~ < j n { = . . c p & + k j . c mask x = j + j 1 }
}

// ── bytes ───────────────────────────────────────────────────────
// Little-endian, at any alignment: a wider access is put together from
// bytes, which the compiler turns into the one instruction the host has for
// it. The slack after the block takes an access whose first byte is the
// block's last.

unsafe inline @ __win_at Win w i o → *u { ^ # *u + # i . w p & o . w mask }

unsafe inline @ win_ld1u Win w i o → i { ^ # i . . w p & o . w mask }

unsafe inline @ win_ld2u Win w i o → i {
    : *u q ( __win_at w o )
    ^ | # i . q 0 << # i . q 1 8
}

unsafe inline @ win_ld4u Win w i o → i {
    : *u q ( __win_at w o )
    ^ | | # i . q 0 << # i . q 1 8 | << # i . q 2 16 << # i . q 3 24
}

unsafe inline @ win_ld8s Win w i o → i {
    : *u q ( __win_at w o )
    : i lo | | # i . q 0 << # i . q 1 8 | << # i . q 2 16 << # i . q 3 24
    : i hi | | # i . q 4 << # i . q 5 8 | << # i . q 6 16 << # i . q 7 24
    ^ | lo << hi 32
}

inline @ win_ld1s Win w i o → i { ^ >> << ( win_ld1u w o ) 56 56 }

inline @ win_ld2s Win w i o → i { ^ >> << ( win_ld2u w o ) 48 48 }

inline @ win_ld4s Win w i o → i { ^ >> << ( win_ld4u w o ) 32 32 }

unsafe inline @ win_st1 Win w i o i x → v { = . . w p & o . w mask # u & x 255 }

unsafe inline @ win_st2 Win w i o i x → v {
    : *u q ( __win_at w o )
    = . q 0 # u & x 255
    = . q 1 # u & >> x 8 255
}

unsafe inline @ win_st4 Win w i o i x → v {
    : *u q ( __win_at w o )
    = . q 0 # u & x 255
    = . q 1 # u & >> x 8 255
    = . q 2 # u & >> x 16 255
    = . q 3 # u & >> x 24 255
}

unsafe inline @ win_st8 Win w i o i x → v {
    : *u q ( __win_at w o )
    = . q 0 # u & x 255
    = . q 1 # u & >> x 8 255
    = . q 2 # u & >> x 16 255
    = . q 3 # u & >> x 24 255
    = . q 4 # u & >> x 32 255
    = . q 5 # u & >> x 40 255
    = . q 6 # u & >> x 48 255
    = . q 7 # u & >> x 56 255
}

// how many of n bytes at o lie inside the window
@ __win_room i mask i o i n → i {
    ? | | < o 0 < n 0 > o mask { ^ 0 } {}
    : i room - + mask 1 o
    ^ ? > n room room n
}

// Give the host back the memory behind whole pages of the window, which are
// then zero. F, and nothing changes, where the host has no such thing.
unsafe @ win_discard Win w i o i n → b {
    ? | | | == . w span 0 < o 0 < n 0 > o - + . w mask 1 n { ^ F } {}
    ^ == ( nurl_vmem_discard . w p o n ) 0
}

// n zero bytes at o, cut at the window's end
unsafe @ win_zero Win w i o i n → v {
    : i m ( __win_room . w mask o n )
    ? > m 0 { ( nurl_memset # s + # i . w p o 0 m ) } {}
}

// the bytes at o appended to a Vec, cut at the window's end
unsafe @ win_read Win w i o i n ( Vec u ) out → v {
    : i m ( __win_room . w mask o n )
    ? > m 0 { ( vec_extend [u] out ( vec_borrow_raw [u] # *u + # i . w p o m ) ) } {}
}

// bytes [from, from + n) of src to o, cut at either's end
unsafe @ win_write Win w i o ( Slice u ) src i from i n → v {
    ? | < from 0 > from ( slice_len [u] src ) { ^ v } {}
    : i have - ( slice_len [u] src ) from
    : i m ( __win_room . w mask o ? > n have have n )
    ? > m 0 { ( nurl_memcpy # s + # i . w p o # s + # i ( slice_data [u] src ) from m ) } {}
}

// ── views ───────────────────────────────────────────────────────

// Ranges of host addresses with guard areas around, in which pages of one
// window are shown wherever the guest's page tables have them. A view covers
// all addresses Sv39 can translate, VIEW_HALF bytes on either side of zero.
// Only generated code goes through one.
raw : Views { * u p i n i span }

: i VIEW_HALF 274877906944  // 2^38
: i VIEW_STRIDE 1168231104512  // two halves and two times GUARD
: i VIEW_ZERO 584115552256  // where in it the guest address 0 is

% Drop Views { unsafe @ drop Views self → v { ? != . self span 0 { ( nurl_vmem_release . self p . self span ) } {} } }

// n views with nothing in them; none at all where the host has no room
unsafe @ views_new i n → Views {
    : *u r ( nurl_vmem_reserve * n VIEW_STRIDE )
    ^ ? == # i r 0 @ Views { r 0 0 } @ Views { r n * n VIEW_STRIDE }
}

@ views_ok Views v → b { ^ > . v n 0 }

raw @ views_reservation Views v → *u { ^ . v p }

@ views_reserved Views v → i { ^ . v span }

// the host's address of the guest address 0 in view k
unsafe @ view_at Views v i k → i { ^ + # i . v p + VIEW_ZERO * k VIEW_STRIDE }

@ __view_has Views v i k i va i len → b { ^ & & & >= k 0 < k . v n >= va - 0 VIEW_HALF & & > len 0 <= len * 2 VIEW_HALF <= va - VIEW_HALF len }

// Show [from, from + len) of the window at guest address va of view k, to
// read (1) or to write, too (3). Whole pages.
unsafe @ view_map Views v i k i va i len Win w i from i how → b {
    ? | ! ( __view_has v k va len ) | | < from 0 > len + . w mask 1 > from - + . w mask 1 len { ^ F } {}
    ^ == ( nurl_vmem_map . v p + VIEW_ZERO + * k VIEW_STRIDE va len . w fd from how ) 0
}

// Nothing is in [va, va + len) of view k any more.
unsafe @ view_shut Views v i k i va i len → b {
    ? ! ( __view_has v k va len ) { ^ F } {}
    ^ == ( nurl_vmem_map . v p + VIEW_ZERO + * k VIEW_STRIDE va len -1 0 0 ) 0
}

// What may be done with what view k shows at [va, va + len): 1 or 3.
unsafe @ view_protect Views v i k i va i len i how → b {
    ? ! ( __view_has v k va len ) { ^ F } {}
    ^ == ( nurl_vmem_protect . v p + VIEW_ZERO + * k VIEW_STRIDE va len how ) 0
}
