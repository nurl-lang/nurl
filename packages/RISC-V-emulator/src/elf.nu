// src/elf.nu — loading an ELF file.
//
// The file is hostile input: every offset, size and address in it is
// checked before it is used, and what a file can make the machine hold is
// bounded by the machine's page limit.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `machine.nu`
$ `mem.nu`

: | ElfErr {
    NotElf  // no ELF header
    NotRiscv64  // another machine, word size or byte order
    NotStatic  // needs a dynamic linker, or is not a program
    BadLayout  // a header or segment that lies outside the file or the address space
    TooBig  // more memory than the machine may map
    InUse  // the machine already has something mapped
    ArgsTooLong  // the arguments and environment do not fit on the stack
}

@ elf_err_text ElfErr e → s {
    ^ ?? e {
        NotElf → `not an ELF file`
        NotRiscv64 → `not a 64-bit little-endian RISC-V program`
        NotStatic → `not a statically linked program`
        BadLayout → `the file's headers do not make sense`
        TooBig → `the program needs more memory than the machine has`
        InUse → `the machine already holds a program`
        ArgsTooLong → `the argument list is too long`
    }
}

// What the program's start needs to know about it.
: ElfImage {
    i entry  // where it starts
    i phdr  // the guest address of its program headers, 0 when not loaded
    i phnum
    i phent
    i top  // the first page boundary past its last segment
}

@ __u16 ( Slice u ) f i o → i { ^ ( slice_u16_le f o ) }

@ __u32 ( Slice u ) f i o → i { ^ ( slice_u32_le f o ) }

@ __u64 ( Slice u ) f i o → i { ^ ( slice_u64_le f o ) }

: i PT_LOAD 1
: i PT_INTERP 3

// Is [o, o + n) inside a file of `size` bytes? (Sizes and offsets are
// unsigned 64-bit numbers in the file; one with the top bit set is not.)
@ __inside i o i n i size → b { ^ & & >= o 0 >= n 0 & <= n size <= o - size n }

// Load a program into a machine that has nothing mapped, a
// position-independent one at `pie_base`, its segments with the permissions
// they ask for. A file that is refused leaves the machine as it was.
@ elf_load Machine m ( Slice u ) f i pie_base → !ElfImage ElfErr {
    ? != ( ctl m M_MAPPED ) 0 { ^ @ !ElfImage ElfErr { F @ ElfErr { InUse } } } {}
    // what has been mapped so far: address, length
    : ( Vec i ) done ( vec_new [i] )
    ?? ( __load m f pie_base done ) {
        T img → { ^ @ !ElfImage ElfErr { T img } }
        F e → {
            : ~ i k 0
            ~ < k ( vec_len [i] done ) { ( mem_unmap m ( vec_at [i] done k ) ( vec_at [i] done + k 1 ) ) = k + k 2 }
            ^ @ !ElfImage ElfErr { F e }
        }
    }
}

// The program headers fit in one page, as Linux asks: that bounds how often
// a file can have the same pages gone over.
: i PHDR_MAX 4096

@ __load Machine m ( Slice u ) f i pie_base ( Vec i ) done → !ElfImage ElfErr {
    : i size ( slice_len [u] f )
    ? < size 64 { ^ @ !ElfImage ElfErr { F @ ElfErr { NotElf } } } {}
    ? != ( __u32 f 0 ) 1179403647 { ^ @ !ElfImage ElfErr { F @ ElfErr { NotElf } } } {}  // 7f 'E' 'L' 'F'
    ? | != & ( __u16 f 4 ) 65535 258 != ( __u16 f 18 ) 243 { ^ @ !ElfImage ElfErr { F @ ElfErr { NotRiscv64 } } } {}  // 64-bit, little-endian, EM_RISCV
    : i kind ( __u16 f 16 )
    ? & != kind 2 != kind 3 { ^ @ !ElfImage ElfErr { F @ ElfErr { NotStatic } } } {}
    : i base ? == kind 3 pie_base 0
    : i phoff ( __u64 f 32 )
    : i phent ( __u16 f 54 )
    : i phnum ( __u16 f 56 )
    : i start ( __u64 f 24 )
    ? ! & ( va_ok m start ) ( va_ok m + base start ) { ^ @ !ElfImage ElfErr { F @ ElfErr { BadLayout } } } {}
    ? | | != phent 56 > * phent phnum PHDR_MAX ! ( __inside phoff * phent phnum size ) { ^ @ !ElfImage ElfErr { F @ ElfErr { BadLayout } } } {}
    : ~ i top 0
    : ~ i phdr 0
    : ~ i k 0
    ~ < k phnum {
        : i ph + phoff * k phent
        = k + k 1
        : i ty ( __u32 f ph )
        ? == ty PT_INTERP { ^ @ !ElfImage ElfErr { F @ ElfErr { NotStatic } } } {}
        ? != ty PT_LOAD { continue } {}
        : i flags ( __u32 f + ph 4 )
        : i off ( __u64 f + ph 8 )
        : i vaddr ( __u64 f + ph 16 )
        : i filesz ( __u64 f + ph 32 )
        : i memsz ( __u64 f + ph 40 )
        ? == memsz 0 { continue } {}
        // before the base is added, which must not wrap around
        ? ! ( va_ok m vaddr ) { ^ @ !ElfImage ElfErr { F @ ElfErr { BadLayout } } } {}
        : i va + base vaddr
        ? | | ! ( __inside off filesz size ) < memsz filesz ! & ( va_ok m va ) ( va_ok m + va - memsz 1 ) {
            ^ @ !ElfImage ElfErr { F @ ElfErr { BadLayout } }
        } {}
        ? < + va memsz va { ^ @ !ElfImage ElfErr { F @ ElfErr { BadLayout } } } {}
        : i lo & va -4096
        : i hi & + + va memsz PAGE_MASK -4096
        // PF_X 1, PF_W 2, PF_R 4
        : i prot | | ? != & flags 4 0 PG_R 0 ? != & flags 2 0 PG_W 0 ? != & flags 1 0 PG_X 0
        : i shared ( __map_segment m lo hi prot done )
        ? < shared 0 { ^ @ !ElfImage ElfErr { F @ ElfErr { TooBig } } } {}
        ? > filesz 0 {
            : ( Slice u ) part ( slice_window [u] f off filesz )
            ? ! ( mem_write m va part T ) { ^ @ !ElfImage ElfErr { F @ ElfErr { BadLayout } } } {}
        } {}
        // the zero-filled rest, where its pages were not fresh
        : i bss + va filesz
        : i end ? < shared + va memsz shared + va memsz
        ? > end bss { ( mem_zero m bss - end bss ) } {}
        ? > hi top { = top hi } {}
        // the program headers, when this segment holds them
        ? & <= off phoff <= + phoff * phnum phent + off filesz { = phdr + va - phoff off } {}
    }
    ? == top 0 { ^ @ !ElfImage ElfErr { F @ ElfErr { BadLayout } } } {}
    ^ @ !ElfImage ElfErr { T @ ElfImage { + base start phdr phnum phent top } }
}

// Map a segment's pages, and note in `done` what was mapped. Two segments
// may share a page: it then keeps its contents and gets the permissions of
// both. Returns the end of the last shared page, 0 when there is none, -1
// when the machine may not hold them. The size is the file's word, so it is
// held against what the machine may hold before any page is looked at.
@ __map_segment Machine m i lo i hi i prot ( Vec i ) done → i {
    : i n >> - hi lo PAGE_LOG2
    ? > n ( ctl m M_PAGE_LIMIT ) { ^ -1 } {}
    : ~ i shared 0
    : ~ i va lo
    ~ < va hi {
        // as far as the pages are alike
        : i old & ( cg . m pages >> va PAGE_LOG2 ) 15
        : ~ i end + va PAGE_SIZE
        ~ & < end hi == & ( cg . m pages >> end PAGE_LOG2 ) 15 old { = end + end PAGE_SIZE }
        ? != & old PG_MAP 0 {
            ? ! ( mem_protect m va - end va | & old 7 prot ) { ^ -1 } {}
            = shared end
        } {
            ? ! ( mem_map m va - end va prot ) { ^ -1 } {}
            ( vec_push [i] done va )
            ( vec_push [i] done - end va )
        }
        = va end
    }
    ^ shared
}
