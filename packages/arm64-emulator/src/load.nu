// src/load.nu — the shared program load path (dynamic linking,
// reused by execve).
//
// machine_load_program loads img into a SCRATCH window the size of
// the machine's current one, resolves and maps the PT_INTERP
// interpreter through the --root guest filesystem when present, and
// builds the initial stack with the given argv and env. Nothing in
// the machine changes until every step has succeeded; on success the
// scratch window is committed (mem, pc, sp, brk, mmap_cur). Returns
// an empty String on success, an error message (without the
// `arm64-emulator: ` prefix) on failure — the initial load prints it
// and exits 1, execve maps it to -ENOEXEC.
//
// ld.so does the relocations itself as guest code — the emulator only
// maps segments, provides the auxv and serves the file syscalls.

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/fs.nu`
$ `mem.nu`
$ `machine.nu`
$ `elf.nu`
$ `guestfs.nu`
$ `stack.nu`

@ machine_load_program inout Machine m ( Vec u ) img ( Vec String ) argv ( Vec String ) env String execfn_s → String {
    : String clash ( gf_dirs_clash m )
    ? > ( string_len clash ) 0 { ^ clash } {}
    : i winsize . . m mem size
    : ~ Mem scratch ( mem_new winsize )
    : ~ ElfInfo info ( elf_info_zero )
    ?? ( elf_load_full img scratch info ) {
        F e → { ^ ( string_from ( elf_err_name e ) ) }
        T prog_entry → {
            : ~ i pc prog_entry
            : ~ i atbase 0
            : ~ i used 0  // where the interpreter ends
            ? != ( string_len . info interp ) 0 {
                ? == ( string_len . m root ) 0 {
                    ^ ( string_from `dynamic program (PT_INTERP) needs --root DIR to resolve the interpreter` )
                } {}
                ?? ( gf_resolve m . info interp T ) {
                    F e → {
                        ^ ( string_from ( nurl_str_cat `cannot resolve interpreter ` ( string_data . info interp ) ) )
                    }
                    T gp → {
                        ?? ( read_file_bytes ( string_data . gp host ) ) {
                            F e → {
                                ^ ( string_from ( nurl_str_cat `cannot read interpreter ` ( string_data . info interp ) ) )
                            }
                            T iimg → {
                                : i ispan ( elf_span iimg )
                                ? < ispan 0 { ^ ( string_from `bad interpreter ELF` ) } {}
                                // place the interpreter just below the
                                // 1 MiB stack reserve at the window top
                                : i lim - winsize 1048576
                                : i ibase & - lim ispan ~ 4095
                                ? | <= ibase 0 < ibase . info brk_end {
                                    ^ ( string_from `window too small for program + interpreter (raise --mem)` )
                                } {}
                                : ~ ElfInfo iinfo ( elf_info_zero )
                                ?? ( elf_load_base iimg scratch ibase iinfo ) {
                                    F e → {
                                        ^ ( string_from ( nurl_str_cat `interpreter: ` ( elf_err_name e ) ) )
                                    }
                                    T ientry → {
                                        = pc ientry
                                        = atbase ibase
                                        = used + ibase ispan
                                    }
                                }
                            }
                        }
                    }
                }
            } {}
            : i sp ( stack_build scratch argv env execfn_s prog_entry . info phdr . info phnum atbase )
            ? < sp 0 { ^ ( string_from `stack does not fit the window` ) } {}
            ? | < sp . info brk_end < sp used { ^ ( string_from `arguments and environment leave no room for the program (raise --mem)` ) } {}
            // every step succeeded — commit the new image
            = . m mem scratch
            = . . m cpu pc pc
            = . . m cpu sp sp
            ( machine_set_brk m . info brk_end )
            // a large set of arguments moves the stack down, and what is kept
            // free for it to grow with it
            : i room & - sp 1048576 ~ 4095
            ? & > - winsize sp 65536 < room . m mmap_cur {
                = . m mmap_cur ? < room . m brk_start . m brk_start room
                = . m mmap_top . m mmap_cur
            } {}
            // the mmap allocator must stay below the interpreter
            ? & > atbase 0 < atbase . m mmap_cur {
                = . m mmap_cur atbase
                = . m mmap_top atbase
            } {}
            ^ ( string_from `` )
        }
    }
}
