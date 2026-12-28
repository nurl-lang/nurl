// src/elf.nu — validating ELF64 little-endian EM_AARCH64 loader.
//
// Parses the header and the program headers of an in-memory image,
// rejects anything hostile (segments outside the file or the window,
// filesz > memsz, wrapped offsets), copies the PT_LOAD segments into
// the window and returns the entry point. The bss part of a segment
// (memsz > filesz) is cleared explicitly with mem_zero.
//
// Dynamic linking: PT_INTERP is read — its path is
// parsed into ElfInfo.interp and the caller (main.nu) loads the
// interpreter from the guest rootfs with elf_load_base at a chosen
// base, then starts the machine at the INTERPRETER's entry while
// AT_ENTRY keeps the program's. ld.so does the relocations itself as
// guest code; the emulator only maps segments.
//
// Everything is bounds-checked against the image length before any
// read; a short or malformed file is an ElfErr, never a panic.

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `mem.nu`

: | ElfErr {
    EShort  // too small for the ELF header
    EBadMagic  // not \x7fELF
    EBadClass  // not ELFCLASS64
    EBadData  // not little-endian
    EBadVersion  // bad e_ident version or e_version
    EBadType  // not ET_EXEC / ET_DYN
    EBadMachine  // not EM_AARCH64
    EBadPhdr  // program header table missing or outside the file
    EInterp  // bad PT_INTERP: path outside the file, empty, too long
    ESegment  // segment outside the file or the window, filesz > memsz
    EEntry  // entry point outside the window
}

// ── little-endian reads from the image, bounds-checked ───────────
// Callers check elf_has before reading; these never see an out-of
// range offset.

@ elf_has ( Vec u ) img i off i n → b {
    ^ & & >= off 0 >= n 0 <= n - ( vec_len [u] img ) off
}

@ elf_u8 ( Vec u ) img i off → i {
    ^ # i ( vec_at [u] img off )
}

@ elf_u16 ( Vec u ) img i off → i {
    ^ | ( elf_u8 img off ) << ( elf_u8 img + off 1 ) 8
}

@ elf_u32 ( Vec u ) img i off → i {
    ^ | | | ( elf_u8 img off ) << ( elf_u8 img + off 1 ) 8 << ( elf_u8 img + off 2 ) 16 << ( elf_u8 img + off 3 ) 24
}

@ elf_u64 ( Vec u ) img i off → i {
    ^ | ( elf_u32 img off ) << ( elf_u32 img + off 4 ) 32
}

@ elf_err ElfErr e → !i ElfErr {
    ^ @ !i ElfErr { F e }
}

// ── the loader ───────────────────────────────────────────────────
// Returns the entry point, or the reason the image was refused.
// elf_load_full also fills info: the entry, the guest address of the
// program header table (AT_PHDR: the PT_LOAD segment covering e_phoff
// translated to its vaddr, 0 when no segment covers it), the program
// header count, brk_end — the highest vaddr+memsz over all PT_LOAD
// segments, where the brk heap starts — and interp, the PT_INTERP
// path (empty for static images).
//
// elf_load_base is the same loader with a load base: every segment
// goes to base+vaddr and the answered entry is base+e_entry. Base 0
// is exactly that behaviour (elf_load_full is that wrapper); the
// dynamic interpreter is loaded at a nonzero base chosen by the
// caller. All checks are written so the sums cannot wrap past them.

: ElfInfo {
    i entry
    i phdr
    i phnum
    i brk_end
    String interp
}

@ elf_info_zero → ElfInfo {
    ^ @ ElfInfo { 0 0 0 0 ( string_from `` ) }
}

// The PT_INTERP path as a String, or the reason it is bad. The path
// is the NUL-terminated string at p_offset (at most p_filesz bytes,
// at most 4096); the first PT_INTERP wins.
@ elf_interp_path ( Vec u ) img i off → !String ElfErr {
    : i poff ( elf_u64 img + off 8 )
    : i pfilesz ( elf_u64 img + off 32 )
    ? | < poff 0 > pfilesz 4096 { ^ @ !String ElfErr { F EInterp } } {}
    ? ! ( elf_has img poff pfilesz ) { ^ @ !String ElfErr { F EInterp } } {}
    : String path ( string_new )
    : ~ i k 0
    : ~ b going T
    ~ & < k pfilesz going {
        : i c ( elf_u8 img + poff k )
        ? == c 0 { = going F } {
            ( string_push_char path c )
            = k + k 1
        }
    }
    ? == ( string_len path ) 0 { ^ @ !String ElfErr { F EInterp } } {}
    ^ @ !String ElfErr { T path }
}

@ elf_load_base ( Vec u ) img inout Mem m i base inout ElfInfo info → !i ElfErr {
    : i len ( vec_len [u] img )
    ? < len 64 { ^ ( elf_err EShort ) } {}
    ? | < base 0 > base . m size { ^ ( elf_err ESegment ) } {}

    // e_ident
    ? | | | != ( elf_u8 img 0 ) 0x7f != ( elf_u8 img 1 ) 69 != ( elf_u8 img 2 ) 76 != ( elf_u8 img 3 ) 70 {
        ^ ( elf_err EBadMagic )
    } {}
    ? != ( elf_u8 img 4 ) 2 { ^ ( elf_err EBadClass ) } {}
    ? != ( elf_u8 img 5 ) 1 { ^ ( elf_err EBadData ) } {}
    ? != ( elf_u8 img 6 ) 1 { ^ ( elf_err EBadVersion ) } {}

    : i etype ( elf_u16 img 16 )
    ? & != etype 2 != etype 3 { ^ ( elf_err EBadType ) } {}
    ? != ( elf_u16 img 18 ) 183 { ^ ( elf_err EBadMachine ) } {}
    ? != ( elf_u32 img 20 ) 1 { ^ ( elf_err EBadVersion ) } {}

    : i entry ( elf_u64 img 24 )
    : i phoff ( elf_u64 img 32 )
    : i phentsize ( elf_u16 img 54 )
    : i phnum ( elf_u16 img 56 )

    // the program header table must lie inside the file
    ? | | != phentsize 56 == phnum 0 < phoff 0 { ^ ( elf_err EBadPhdr ) } {}
    ? ! ( elf_has img phoff * phnum phentsize ) { ^ ( elf_err EBadPhdr ) } {}

    : ~ i pi 0
    : ~ i brk_end 0
    : ~ i phdr 0
    : ~ String interp ( string_from `` )
    ~ < pi phnum {
        : i off + phoff * pi phentsize
        : i ptype ( elf_u32 img off )
        ? == ptype 3 {  // PT_INTERP
            ? == ( string_len interp ) 0 {
                ?? ( elf_interp_path img off ) {
                    F e → { ^ ( elf_err e ) }
                    T path → { = interp path }
                }
            } {}
        } {}
        ? == ptype 1 {  // PT_LOAD
            : i poff ( elf_u64 img + off 8 )
            : i vaddr ( elf_u64 img + off 16 )
            : i filesz ( elf_u64 img + off 32 )
            : i memsz ( elf_u64 img + off 40 )
            // filesz <= memsz, no negative (high-bit) sizes
            ? | | < filesz 0 < memsz 0 > filesz memsz { ^ ( elf_err ESegment ) } {}
            ? < vaddr 0 { ^ ( elf_err ESegment ) } {}
            // base+vaddr+memsz <= window size, written so the sums
            // cannot wrap past the check: vaddr <= (size-base)-memsz
            ? > vaddr - - . m size base memsz { ^ ( elf_err ESegment ) } {}
            ? ! ( elf_has img poff filesz ) { ^ ( elf_err ESegment ) } {}
            ? ! ( mem_write_bytes m + base vaddr img poff filesz ) { ^ ( elf_err ESegment ) } {}
            // the bss part [filesz, memsz) must read as zero; the window
            // starts zeroed, but clear it explicitly so a reused range
            // can never leak old bytes into the segment
            ? > memsz filesz {
                : i bss + base + vaddr filesz
                ? ! ( mem_zero m bss - memsz filesz ) { ^ ( elf_err ESegment ) } {}
            } {}
            : i vend + base + vaddr memsz
            ? > vend brk_end { = brk_end vend } {}
            ? & <= poff phoff < phoff + poff filesz {
                // AT_PHDR = base + vaddr + (phoff - poff): the address
                // the file offset phoff was mapped to. Prefix arity:
                // + base (+ vaddr (- phoff poff)).
                = phdr + base + vaddr - phoff poff
            } {}
        } {}
        = pi + pi 1
    }

    // base+entry must lie inside the window, wrap-safe
    ? | < entry 0 > entry - - . m size base 4 { ^ ( elf_err EEntry ) } {}
    = . info entry + base entry
    = . info phdr phdr
    = . info phnum phnum
    = . info brk_end brk_end
    = . info interp interp
    ^ @ !i ElfErr { T + base entry }
}

// The minimal entry point: load at base 0 and answer the entry point only.
@ elf_load_full ( Vec u ) img inout Mem m inout ElfInfo info → !i ElfErr {
    ^ ( elf_load_base img m 0 info )
}

@ elf_load ( Vec u ) img inout Mem m → !i ElfErr {
    : ~ ElfInfo info ( elf_info_zero )
    ^ ( elf_load_full img m info )
}

// The page-aligned span a PT_LOAD image occupies when loaded at base
// 0 (max vaddr+memsz over the segments, rounded up) — used to choose
// the interpreter's load base before mapping it. -1 when the image
// is malformed (the caller then reports a load error).
@ elf_span ( Vec u ) img → i {
    : i len ( vec_len [u] img )
    ? < len 64 { ^ -1 } {}
    ? | | | != ( elf_u8 img 0 ) 0x7f != ( elf_u8 img 1 ) 69 != ( elf_u8 img 2 ) 76 != ( elf_u8 img 3 ) 70 { ^ -1 } {}
    : i phoff ( elf_u64 img 32 )
    : i phentsize ( elf_u16 img 54 )
    : i phnum ( elf_u16 img 56 )
    ? | | != phentsize 56 == phnum 0 < phoff 0 { ^ -1 } {}
    ? ! ( elf_has img phoff * phnum phentsize ) { ^ -1 } {}
    : ~ i pi 0
    : ~ i top 0
    ~ < pi phnum {
        : i off + phoff * pi phentsize
        ? == ( elf_u32 img off ) 1 {
            : i vaddr ( elf_u64 img + off 16 )
            : i memsz ( elf_u64 img + off 40 )
            ? | < vaddr 0 < memsz 0 { ^ -1 } {}
            : i vend + vaddr memsz
            ? < vend 0 { ^ -1 } {}
            ? > vend top { = top vend } {}
        } {}
        = pi + pi 1
    }
    ^ & + top 4095 ~ 4095
}

// The name of an ElfErr, for messages.
@ elf_err_name ElfErr e → s {
    ?? e {
        EShort → { ^ `file too small for an ELF64 header` }
        EBadMagic → { ^ `not an ELF file (bad magic)` }
        EBadClass → { ^ `not a 64-bit ELF` }
        EBadData → { ^ `not a little-endian ELF` }
        EBadVersion → { ^ `bad ELF version` }
        EBadType → { ^ `not an executable or PIE ELF (ET_EXEC/ET_DYN)` }
        EBadMachine → { ^ `not an AArch64 ELF (EM_AARCH64)` }
        EBadPhdr → { ^ `bad program header table` }
        EInterp → { ^ `bad PT_INTERP (path outside the file, empty or too long)` }
        ESegment → { ^ `PT_LOAD segment outside the file or the memory window` }
        EEntry → { ^ `entry point outside the memory window` }
    }
}
