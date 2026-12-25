// A constant is computed from integers and the constants above it, in `i`, and
// is a value of its type (AGORA-1540).
: i KB 1024

: i MB * KB KB

: i ALSO_MB MB

: u16 FLAG << 1 9

: u16 FLAGS | FLAG 0x0F

: i8 LOW - 0 100

: i LEAST - -9223372036854775807 1

: u64 HIGH << 1 62

: i THIRD / MB 3

@ main → i {
    ( nurl_println_int KB )
    ( nurl_println_int MB )
    ( nurl_println_int ALSO_MB )
    ( nurl_println_int # i FLAGS )
    ( nurl_println_int # i LOW )
    ( nurl_println_int LEAST )
    ( nurl_println_int # i HIGH )
    ( nurl_println_int THIRD )
    ^ 0
}
