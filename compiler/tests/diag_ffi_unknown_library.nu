// diag_ffi_unknown_library.nu — an FFI declaration that names a library of
// the program's own. The toolchain has a `stdlib/runtime.<lib>` for the
// libraries it finds and links itself and for no other, so there is nothing
// to install: the advice was `install libmine-dev … and run build.sh again`,
// which never helped, and on Windows named a script that is not run there.
// The functions are declared under `c`, and the build is given their object.
& `mine` @ add2 i a → i

// SAFETY: add2 takes a number and gives one; it is handed no memory.
unsafe @ plus_two i a → i { ^ ( add2 a ) }

@ main → i { ( nurl_println_int ( plus_two 40 ) ) ^ 0 }
