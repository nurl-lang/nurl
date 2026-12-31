// dyn_taken_by_a_module.nu — a module may take a trait object that nothing in the
// program makes: its type is written all the same where every function is
// compiled (dyn_taken_by_a_module.sh builds this with --no-dce).

$ `compiler/tests/dyn_taken_by_a_module_mod.nu`

@ main → i { ( nurl_println_int ( twice_of 21 ) ) ^ 0 }
