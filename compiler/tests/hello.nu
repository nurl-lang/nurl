// hello.nu — the standard library's print functions.
//
// Build and run from the repository root:
//   ./nurl.sh compiler/tests/hello.nu && ./compiler/tests/hello
//   (Windows: .\nurl.bat compiler\tests\hello.nu, then hello.exe — it is built
//    in the current directory)
//
// Expected output:
//   Hello, NURL!
//   42
//   true
//   false
//   55

@ double i n → i {
    ^ + n n
}

@ sumto i n → i {
    : ~ i acc 0
    : ~ i k 1
    ~ <= k n {
        = acc + acc k
        = k + k 1
    }
    ^ acc
}

@ main → v {
    ( nurl_println `Hello, NURL!` )
    ( nurl_println_int ( double 21 ) )
    ( nurl_println ? T `true` `false` )
    ( nurl_println ? F `true` `false` )
    ( nurl_println_int ( sumto 10 ) )
}
