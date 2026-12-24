// packages/dnsd/src/rate.nu — response rate limiting.
//
// A UDP request can carry somebody else's address, and the response then
// goes to them. So the responses of one kind that one client network gets
// are limited: a table of RATE_ROWS rows, no more whatever is asked. A
// response is of the kind of another when it says the same: the records of
// the same name (a wildcard is one name; of a chain of aliases the last name
// answered for), no such name in the same zone, any error.
//
// A row holds the time its network's next response of that kind is due if
// they came evenly (the generic cell rate algorithm): one response moves it
// by `interval`, and one is over the limit when that would be more than
// `window` from now, a second's worth of intervals: as many can go at once
// after a quiet second. Every second response over the limit is sent as a truncated one,
// so a client that really asked can ask over TCP; the others are dropped.

$ `stdlib/core/vec.nu`
$ `nums.nu`
$ `zone.nu`

: i RATE_ROWS 65536  // a power of two
: i RATE_ROW 3
: i R_KEY 0
: i R_DUE 1  // nanoseconds
: i R_OVER 2  // responses over the limit so far

: i RATE_WAYS 4  // rows a key can be in

: i RATE_SEND 0
: i RATE_CUT 1  // send it truncated
: i RATE_DROP 2

@ rate_table → ( Vec i ) {
    : ( Vec i ) t ( vec_new [i] )
    ( zeros t * + RATE_ROWS RATE_WAYS RATE_ROW )
    ^ t
}

// The row for `key`: its own, or of the rows it can be in the one that is
// due first.
@ _rate_row ( Vec i ) t i key → i {
    : i first * & ( hash_slot key ) - RATE_ROWS 1 RATE_ROW
    : i end + first * RATE_WAYS RATE_ROW
    : ~ i best first
    : ~ i r first
    ~ < r end {
        ? == ( num t + r R_KEY ) key { ^ r } {}
        ? < ( num t + r R_DUE ) ( num t + best R_DUE ) { = best r } {}
        = r + r RATE_ROW
    }
    ^ best
}

// What becomes of a response of `kind` to `net` at `now` (nanoseconds),
// `interval` of them apart. `seed` keeps strangers from choosing the rows.
@ rate_check ( Vec i ) t i seed i net i kind i now i interval i window → i {
    : i key * ^^ * ^^ * ^^ seed net HASH_MUL kind HASH_MUL HASH_SEED HASH_MUL
    : i r ( _rate_row t key )
    : b mine == ( num t + r R_KEY ) key
    : i due ? & mine > ( num t + r R_DUE ) now ( num t + r R_DUE ) now
    : b over > - + due interval now window
    : i n ? mine + ( num t + r R_OVER ) ? over 1 0 0
    ( put t + r R_KEY key )
    ( put t + r R_DUE ? over due + due interval )
    ( put t + r R_OVER n )
    ^ ? over ? == 0 & n 1 RATE_CUT RATE_DROP RATE_SEND
}
