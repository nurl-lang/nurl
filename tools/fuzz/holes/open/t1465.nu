// right: drop 1 | 1
: H { i n }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

: Q { H h i n }

@ mk → Q { ^ @ Q { @ H { 1 } 1 } }

@ eat sink H x → i { ^ . x n }

@ main → i { : Q r ( mk ) : H v . r h ( nurl_println_int ( eat v ) ) ^ 0 }
