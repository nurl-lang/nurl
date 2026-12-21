// diag_short_compare.nu — a comparison one operand short inside a call.
// The message names the operator as written, '<', with its line and
// column, and offers no infix reading: 'yes' is the callee.
@ yes b x → b { ^ x }

@ main → i {
    : i n 3
    ? ( yes < n ) { ^ 1 } {}
    ^ 0
}
