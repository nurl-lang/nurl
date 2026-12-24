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
// address space has been walked through once, wherever there is room.
@ find_room Proc p i len → i {
    ? > >> len PAGE_LOG2 ( ctl . p m M_PAGE_LIMIT ) { ^ -1 } {}
    : i next - ( pst p P_MAP_TOP ) len
    : i floor + ( page_up ( pst p P_BRK ) ) 268435456
    ? & > next floor ( range_free p next len ) { ^ next } {}
    : ~ i va - ( pst p P_MAP_MAX ) len
    ~ > va ( page_up ( pst p P_BRK ) ) {
        : i hit ( __last_mapped p va len )
        ? < hit 0 { ^ va } {}
        = va - hit len
    }
    ^ -1
}

// the address of the last mapped page in [va, va + len), -1 when none is
@ __last_mapped Proc p i va i len → i {
    : ~ i pg - >> + va len PAGE_LOG2 1
    : i first >> va PAGE_LOG2
    ~ >= pg first {
        ? != & ( cg . . p m pages pg ) PG_MAP 0 { ^ << pg PAGE_LOG2 } {}
        = pg - pg 1
    }
    ^ -1
}

@ sys_mmap Proc p i addr i len0 i prot i flags i fd i off → i {
    ? | <= len0 0 > len0 ( pst p P_MAP_MAX ) { ^ - 0 EINVAL } {}
    // MAP_SHARED, MAP_PRIVATE or MAP_SHARED_VALIDATE
    ? | == & flags 15 0 > & flags 15 3 { ^ - 0 EINVAL } {}
    : i len ( page_up len0 )
    : b fixed != & flags | MAP_FIXED MAP_FIXED_NOREPLACE 0
    : b anon != & flags MAP_ANONYMOUS 0
    ? & ! anon ! ( file_open_at p fd ) { ^ - 0 EBADF } {}
    ? & ! anon | < off 0 != & off PAGE_MASK 0 { ^ - 0 EINVAL } {}
    // files are for reading: no writes that others are to see
    ? & ! anon & != 0 & flags MAP_SHARED != 0 & prot 2 { ^ - 0 EACCES } {}
    ? & fixed != & addr PAGE_MASK 0 { ^ - 0 EINVAL } {}
    : ~ i va addr
    ? fixed {
        // what is there goes only when something can take its place
        ? ! ( mem_fits . p m va len ) { ^ - 0 ENOMEM } {}
        ? & != & flags MAP_FIXED_NOREPLACE 0 ! ( range_free p va len ) { ^ - 0 17 } {}
        ( mem_unmap . p m va len )
    } {
        // a hint that is free is taken, as Linux takes it
        ? ! & & != va 0 == & va PAGE_MASK 0 ( range_free p va len ) {
            = va ( find_room p len )
            ? < va 0 { ^ - 0 ENOMEM } {}
        } {}
    }
    ? ! ( mem_map . p m va len ( prot_flags prot ) ) { ^ - 0 ENOMEM } {}
    ? ! | fixed == va addr { ( pset p P_MAP_TOP va ) } {}
    ? ! anon {
        // a copy of the file's bytes as they are now, for a shared mapping too
        : i got ( file_read_into p fd off va len T )
        ? < got 0 { ( mem_unmap . p m va len ) ^ got } {}
        ( mem_mark . p m va len ? != 0 & flags MAP_SHARED | PG_FILE PG_SHARED PG_FILE )
    } { ? != 0 & flags MAP_SHARED { ( mem_mark . p m va len PG_SHARED ) } {} }
    ^ va
}

@ sys_munmap Proc p i va i len → i {
    ? | != & va PAGE_MASK 0 <= len 0 { ^ - 0 EINVAL } {}
    ^ ? ( mem_unmap . p m va ( page_up len ) ) 0 - 0 EINVAL
}

// madvise. MADV_DONTNEED (4) is more than advice: private memory reads as
// zeros afterwards, and a file's as the file, which no copy can promise.
@ sys_madvise Proc p i va i len i advice → i {
    ? | != & va PAGE_MASK 0 < len 0 { ^ - 0 EINVAL } {}
    ? == len 0 { ^ 0 } {}
    ? ! ( mem_allows . p m va ( page_up len ) PG_MAP ) { ^ - 0 ENOMEM } {}
    ? != advice 4 { ^ 0 } {}
    ? ( __any_page p va ( page_up len ) PG_FILE ) { ^ - 0 EINVAL } {}
    // what is shared stays
    : ~ i pg >> va PAGE_LOG2
    : i end + pg >> ( page_up len ) PAGE_LOG2
    ~ < pg end {
        ? == 0 & ( cg . . p m pages pg ) PG_SHARED { ( mem_zero . p m << pg PAGE_LOG2 PAGE_SIZE ) } {}
        = pg + pg 1
    }
    ^ 0
}

@ sys_mprotect Proc p i va i len i prot → i {
    ? != & va PAGE_MASK 0 { ^ - 0 EINVAL } {}
    ? == len 0 { ^ 0 } {}
    ? ! ( mem_allows . p m va ( page_up len ) PG_MAP ) { ^ - 0 ENOMEM } {}
    ? & != 0 & prot 2 ( __any_page p va ( page_up len ) | PG_FILE PG_SHARED ) { ^ - 0 EACCES } {}
    ^ ? ( mem_protect . p m va ( page_up len ) ( prot_flags prot ) ) 0 - 0 ENOMEM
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
    : i kind | 7 | PG_FILE PG_SHARED
    : i first & ( cg . . p m pages pg ) kind
    ~ < pg end {
        ? != first & ( cg . . p m pages pg ) kind { ^ F } {}
        = pg + pg 1
    }
    ^ T
}

// mremap: shrink in place, or move to a new range (MREMAP_MAYMOVE 1). A copy
// of a file does not grow: which part comes next is known to nobody. Nor do
// pages of different kinds, which are more than one mapping: EFAULT,
// as Linux says it.
@ sys_mremap Proc p i va i old0 i new0 i flags → i {
    // MREMAP_FIXED and MREMAP_DONTUNMAP are not here
    ? != 0 & flags -2 { ^ - 0 EINVAL } {}
    ? | | != & va PAGE_MASK 0 <= new0 0 <= old0 0 { ^ - 0 EINVAL } {}
    ? | > new0 ( pst p P_MAP_MAX ) > old0 ( pst p P_MAP_MAX ) { ^ - 0 ENOMEM } {}
    : i old ( page_up old0 )
    : i new ( page_up new0 )
    ? ! ( mem_allows . p m va old PG_MAP ) { ^ - 0 EFAULT } {}
    ? <= new old {
        ? < new old { ( mem_unmap . p m + va new - old new ) } {}
        ^ va
    } {}
    ? ( __any_page p va old PG_FILE ) { ^ - 0 ENOMEM } {}
    ? ! ( __one_mapping p va old ) { ^ - 0 EFAULT } {}
    : i kind ( cg . . p m pages >> va PAGE_LOG2 )
    : i prot & kind 7
    ? ( range_free p + va old - new old ) {
        ? ! ( mem_map . p m + va old - new old prot ) { ^ - 0 ENOMEM } {}
        ( mem_mark . p m + va old - new old & kind PG_SHARED )
        ^ va
    } {}
    ? == & flags 1 0 { ^ - 0 ENOMEM } {}
    : i to ( find_room p new )
    ? | < to 0 ! ( mem_map . p m to new prot ) { ^ - 0 ENOMEM } {}
    ( mem_mark . p m to new & kind PG_SHARED )
    ( mem_copy . p m to va old )
    ( mem_unmap . p m va old )
    ( pset p P_MAP_TOP to )
    ^ to
}
