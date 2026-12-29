// diag_enum_payload_not_closed.nu — a '(' left open in an enum's body: the
// error is at the bracket, on the file's line, not the body's (AGORA-2014).

: | Shape {
    Empty
    Round (
    Square i
}

@ main → i { ^ 0 }
