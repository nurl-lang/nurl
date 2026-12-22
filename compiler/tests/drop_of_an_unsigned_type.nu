// drop_of_an_unsigned_type.nu — a `% Drop` of an unsigned type has the
// signature the compiler calls it with when it takes that type, by value
// or as `sink`: a `u32` parameter is an `i32` to LLVM, a `u32` here.

% Drop u { @ drop u self → v {} }

% Drop u16 { @ drop sink u16 self → v {} }

% Drop u32 { @ drop u32 self → v {} }

% Drop u64 { @ drop u64 self → v {} }

: Tag { u32 id }

% Drop Tag { @ drop Tag self → v { ( nurl_println ( nurl_str_int # i . self id ) ) } }

@ main → i {
    : Tag a @ Tag { # u32 7 }
    : u32 n # u32 8
    ( nurl_println ( nurl_str_int # i n ) )
    ^ 0
}
