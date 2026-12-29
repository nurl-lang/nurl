// right: gone 1 | gone 2 | 1
: N { i n }

% Drop N { @ drop N h → v { ( nurl_print `gone ` ) ( nurl_println_int . h n ) } }

@ eat sink N x → i { ^ . x n }

@ f b c N a N o → i { : ~ N b a : ~ N u o : N z ? c b u ^ ( eat z ) }

@ main → i { ( nurl_println_int ( f T @ N { 1 } @ N { 2 } ) ) ^ 0 }
