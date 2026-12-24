// src/linux_mem.nu — brk, mmap and what goes with them.

$ `proc.nu`
$ `linux_file.nu`

: i MAP_SHARED 1
: i MAP_FIXED 16
: i MAP_ANONYMOUS 32
: i MAP_FIXED_NOREPLACE 1048576

@ page_up i x → i { ^ & + x PAGE_MASK -4096 }

@ sys_brk Proc p i want → i {
    : i cur ( pst p P_BRK )
    // below the program, or past the address space
    ? | < want ( pst p P_BRK_MIN ) ! ( va_ok . p m want ) { ^ cur } {}
    : i old ( page_up cur )
    : i new ( page_up want )
    ? > new old {
        ? | ! ( range_free p old - new old ) ! ( mem_map . p m old - new old | PG_R PG_W ) { ^ cur } {}
    } {}
    ? < new old { ( mem_unmap . p m new - old new ) } {}
    ( pset p P_BRK want )
    ^ want
}

// May [va, va + len) be mapped: inside the address space, nothing mapped in
// it, and no more pages than the machine may hold? (That comes first: the
// length is the guest's word, and no page is looked at for a hopeless one.)
@ range_free Proc p i va i len → b {
    ? | ! ( range_ok . p m va len ) > >> len PAGE_LOG2 ( ctl . p m M_PAGE_LIMIT ) { ^ F } {}
    : ~ i pg >> va PAGE_LOG2
    : i end + pg >> len PAGE_LOG2
    ~ < pg end {
        ? != & ( cg . . p m pages pg ) PG_MAP 0 { ^ F } {}
        = pg + pg 1
    }
    ^ T
}

// PROT_READ 1, PROT_WRITE 2, PROT_EXEC 4. A page that may be written may be
// read, as on any RISC-V hart with address translation.
@ prot_flags i prot → i {
    ^ | | ? != & prot 3 0 PG_R 0 ? != & prot 2 0 PG_W 0 ? != & prot 4 0 PG_X 0
}

// A free range of `len` bytes: below the last mapping made, and when the
// address space has been walked through once, wherever there is room. `gone`
// bytes that are mapped now go when these come.
@ find_room Proc p i len i gone → i {
    // not a look at any page for what the machine may not hold anyway
    ? > + ( ctl . p m M_MAPPED ) >> - len gone PAGE_LOG2 ( ctl . p m M_PAGE_LIMIT ) { ^ -1 } {}
    : i next - ( pst p P_MAP_TOP ) len
    : i floor + ( page_up ( pst p P_BRK ) ) 268435456
    ? & > next floor ( range_free p next len ) { ^ next } {}
    : i low + 1 >> ( page_up ( pst p P_BRK ) ) PAGE_LOG2
    : i pg ( room_find . p m low >> ( pst p P_MAP_MAX ) PAGE_LOG2 >> len PAGE_LOG2 )
    ^ ? < pg 0 -1 << pg PAGE_LOG2
}

// The checks are Linux's, in its order: which error a call with several
// faults gets is part of the answer.
@ sys_mmap Proc p i addr i len0 i prot i flags i fd i off → i {
    ? != & off PAGE_MASK 0 { ^ - 0 EINVAL } {}
    : b fixed != & flags | MAP_FIXED MAP_FIXED_NOREPLACE 0
    : b anon != & flags MAP_ANONYMOUS 0
    ? & ! anon ! ( file_open_at p fd ) { ^ - 0 EBADF } {}
    ? == len0 0 { ^ - 0 EINVAL } {}
    // a page more than there may be is as good as any other hopeless length
    ? ! ( user_range p 0 len0 ) { ^ - 0 ENOMEM } {}
    : i len ( page_up len0 )
    ? & fixed ! ( user_range p addr len ) { ^ - 0 ENOMEM } {}
    ? & fixed != & addr PAGE_MASK 0 { ^ - 0 EINVAL } {}
    ? & & fixed != & flags MAP_FIXED_NOREPLACE 0 ! ( range_free p addr len ) { ^ ? > >> len PAGE_LOG2 ( ctl . p m M_PAGE_LIMIT ) - 0 ENOMEM - 0 EEXIST } {}
    // a part of a file that no file is long enough to have
    ? & ! anon | < off 0 > >> off PAGE_LOG2 >> - 9223372036854775807 len PAGE_LOG2 { ^ - 0 EOVERFLOW } {}
    // MAP_SHARED, MAP_PRIVATE or, for a file, MAP_SHARED_VALIDATE
    : i type & flags 15
    ? ! | | == type MAP_SHARED == type 2 & == type 3 ! anon { ^ - 0 EINVAL } {}
    // the last looks at the flags, and knows those Linux had before it
    ? & == type 3 != & flags ~ 2080897331 0 { ^ - 0 ENOTSUP } {}
    // files are for reading: no writes that others are to see
    ? & ! anon & != type 2 != 0 & prot 2 { ^ - 0 EACCES } {}
    // a hint is an address on a page
    : ~ i va ? fixed addr & addr -4096
    ? fixed {
        // what is there goes only when something can take its place
        ? ! ( mem_fits . p m va len ) { ^ - 0 ENOMEM } {}
        ( mem_unmap . p m va len )
    } {
        // a hint that is free is taken, as Linux takes it
        ? ! & != va 0 ( range_free p va len ) {
            = va ( find_room p len 0 )
            ? < va 0 { ^ - 0 ENOMEM } {}
        } {}
    }
    ? ! ( mem_map . p m va len ( prot_flags prot ) ) { ^ - 0 ENOMEM } {}
    ? ! | fixed == va addr { ( pset p P_MAP_TOP va ) } {}
    ? ! anon {
        // a copy of the file's bytes as they are now, for a shared mapping too
        : i got ( file_read_into p fd off va len T )
        ( mem_mark . p m va len ? != 0 & flags MAP_SHARED | PG_FILE PG_SHARED PG_FILE )
        // Where the file has ended there is nothing, nor where the host cannot
        // read it. As in Linux the call has worked and touching the place
        // faults, whatever is done to it.
        : i held ( page_up ? < got 0 0 got )
        ? < held len {
            ( mem_mark . p m + va held - len held PG_LOST )
            ( mem_protect . p m + va held - len held 0 )
        } {}
    } { ? != 0 & flags MAP_SHARED { ( mem_mark . p m va len PG_SHARED ) } {} }
    ^ va
}

@ sys_munmap Proc p i va i len → i {
    ? | != & va PAGE_MASK 0 <= len 0 { ^ - 0 EINVAL } {}
    ^ ? ( mem_unmap . p m va ( page_up len ) ) 0 - 0 EINVAL
}

// madvise. MADV_NORMAL 0 to MADV_WILLNEED 3, MADV_FREE 8 and MADV_DONTFORK 10
// to MADV_PAGEOUT 21 ask for nothing one could see here. MADV_DONTNEED 4 is
// more than advice: private memory reads as zeros afterwards, and a file's
// as the file, which no copy can promise. MADV_REMOVE 9 empties what is
// shared, and that alone. Holes are passed over and told of.
@ sys_madvise Proc p i va i len i advice → i {
    ? ! | & >= advice 0 <= advice 4 & >= advice 8 <= advice 21 { ^ - 0 EINVAL } {}
    ? | != & va PAGE_MASK 0 < len 0 { ^ - 0 EINVAL } {}
    ? == len 0 { ^ 0 } {}
    // longer than all memory there may be: not worth a look at every page
    ? | ! ( user_range p va ( page_up len ) ) > >> len PAGE_LOG2 ( ctl . p m M_PAGE_LIMIT ) { ^ - 0 ENOMEM } {}
    // MADV_FREE and MADV_WIPEONFORK are for memory nobody shares
    : i unfit ?? advice { 4 → PG_FILE 8 → | PG_FILE PG_SHARED 18 → | PG_FILE PG_SHARED _ → 0 }
    : ~ i r 0
    : ~ i at va
    ~ < at + va ( page_up len ) {
        : i flags ( cg . . p m pages >> at PAGE_LOG2 )
        ? == & flags PG_MAP 0 { = r - 0 ENOMEM } {
            : b shared != & flags PG_SHARED 0
            ? != & flags unfit 0 { ^ - 0 EINVAL } {}
            ? == advice 9 {
                ? != & flags PG_FILE 0 { ^ - 0 EACCES } {}
                ? ! shared { ^ - 0 EINVAL } {}
            } {}
            ? | & == advice 4 ! shared == advice 9 { ( mem_zero . p m at PAGE_SIZE ) } {}
        }
        = at + at PAGE_SIZE
    }
    ^ r
}

// mprotect: page after page, up to the first that is not there or may not
// have it, as Linux leaves it, too
@ sys_mprotect Proc p i va i len0 i prot → i {
    ? != & va PAGE_MASK 0 { ^ - 0 EINVAL } {}
    ? == len0 0 { ^ 0 } {}
    : i len ( page_up len0 )
    ? <= len 0 { ^ - 0 ENOMEM } {}
    // PROT_SEM 8 is allowed and means nothing
    ? != & prot -16 0 { ^ - 0 EINVAL } {}
    : i shut ? != & prot 2 0 | PG_FILE PG_SHARED -1
    : ~ i good 0
    ~ & & < good len ( mem_allows . p m + va good 1 PG_MAP ) != & ( cg . . p m pages >> + va good PAGE_LOG2 ) shut shut { = good + good PAGE_SIZE }
    ? & > good 0 ! ( mem_protect . p m va good ( prot_flags prot ) ) { ^ - 0 ENOMEM } {}
    ? == good len { ^ 0 } {}
    ^ ? ( mem_allows . p m + va good 1 PG_MAP ) - 0 EACCES - 0 ENOMEM
}

// Has a page of [va, va + len) all of these flags?
@ __any_page Proc p i va i len i flag → b {
    : ~ i pg >> va PAGE_LOG2
    : i end + pg >> len PAGE_LOG2
    ~ < pg end {
        ? == flag & ( cg . . p m pages pg ) flag { ^ T } {}
        = pg + pg 1
    }
    ^ F
}

// Are the pages of [va, va + len) alike, so that they may be one mapping?
@ __one_mapping Proc p i va i len → b {
    : ~ i pg >> va PAGE_LOG2
    : i end + pg >> len PAGE_LOG2
    : i kind | | 7 PG_MAP | PG_FILE PG_SHARED
    : i first & ( cg . . p m pages pg ) kind
    ~ < pg end {
        ? != first & ( cg . . p m pages pg ) kind { ^ F } {}
        = pg + pg 1
    }
    ^ T
}

// mremap: shrink in place, or move to a new range (MREMAP_MAYMOVE 1). A copy
// of a file does not grow: which part comes next is known to nobody. Nor does
// shared memory, behind whose end there is nothing. Pages of different
// kinds are more than one mapping: EFAULT, as Linux says it.
@ sys_mremap Proc p i va i old0 i new0 i flags → i {
    // MREMAP_FIXED and MREMAP_DONTUNMAP are not here
    ? != 0 & flags -2 { ^ - 0 EINVAL } {}
    ? | | != & va PAGE_MASK 0 == new0 0 ! ( user_range p 0 new0 ) { ^ - 0 EINVAL } {}
    ? ! ( mem_allows . p m va 1 PG_MAP ) { ^ - 0 EFAULT } {}
    // no old length asks for a second view, of shared memory only; there is none
    : i old ( page_up old0 )
    ? == old 0 { ^ ? ( __any_page p va PAGE_SIZE PG_SHARED ) - 0 ENOMEM - 0 EINVAL } {}
    ? ! ( user_range p va old0 ) { ^ - 0 EINVAL } {}
    : i new ( page_up new0 )
    ? <= new old {
        ? < new old { ( mem_unmap . p m + va new - old new ) } {}
        ^ va
    } {}
    ? ! ( __one_mapping p va old ) { ^ - 0 EFAULT } {}
    ? | ( __any_page p va old PG_FILE ) ( __any_page p va old PG_SHARED ) { ^ - 0 ENOMEM } {}
    : i prot & ( cg . . p m pages >> va PAGE_LOG2 ) 7
    ? ( range_free p + va old - new old ) {
        ? ! ( mem_map . p m + va old - new old prot ) { ^ - 0 ENOMEM } {}
        ^ va
    } {}
    ? == & flags 1 0 { ^ - 0 ENOMEM } {}
    // there is room for all of it, so from here on nothing can fail
    : i to ( find_room p new old )
    ? < to 0 { ^ - 0 ENOMEM } {}
    ( mem_move . p m to va old prot )
    ( mem_map . p m + to old - new old prot )
    ( pset p P_MAP_TOP to )
    ^ to
}
