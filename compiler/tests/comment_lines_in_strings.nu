// comment_lines_in_strings.nu — nurlc keeps each source it reads with
// its whole-line comments emptied (they are skipped by every pass, and
// held for the whole compile). Text inside a backtick string is not a
// comment, even on a line of its own that starts with `//`, and a
// comment after code on its line, backticks and all, ends nothing.

@ main → i {
    // a whole-line comment with a backtick in it: `
    : s text `first
// not a comment: inside the string
    // indented, still inside the string
last`
    ( nurl_print text )  // a trailing comment with a ` backtick
    ( nurl_print `\n` )
    // and the code after it still compiles: `a` `b`
    ( nurl_print `done\n` )
    ^ 0
}
