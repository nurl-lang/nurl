// diag_block_that_leaves_for_an_operand.nu — a block that leaves the loop gives
// no value: as a condition, an operand, an argument, a field or an element it is
// refused. The module had an instruction with nothing in that place (AGORA-2190).
$ `stdlib/std/channel.nu`

: Point { i x i y }

@ condition → i { ~ T { ? { break } {} {} } ^ 0 }

@ loop → i { ~ T { ~ { continue } {} } ^ 0 }

@ turned → i { ~ T { : b y ! { break } } ^ 0 }

@ flipped → i { ~ T { : i y ~ { break } } ^ 0 }

@ both → i { ~ T { ? & T { break } {} {} } ^ 0 }

@ argument → i { ~ T { ( nurl_println_int { break } ) } ^ 0 }

@ cast → i { ~ T { : u y # u { break } } ^ 0 }

@ field → i { ~ T { : Point p @ Point { 1 { break } } } ^ 0 }

@ element → i { ~ T { : [i a [i | 1 { break }] } ^ 0 }

// A select is a statement, and no value either.
@ select ( Channel i ) a → i { ~ T { : i y + 1 ?? { [i] a → x { break } } } ^ 0 }

// (…nor for a binding: the error stands there, not in the select's own text.)
@ bound ( Channel i ) a → i { ~ T { : i y ?? { [i] a → x { break } } } ^ 0 }

// A '?' with two such arms gives none either (AGORA-2194).
@ joined → i { ~ T { ( nurl_println_int ? T { break } { continue } ) } ^ 0 }

@ main → i { ^ 0 }
