// drop_declared_for_a_number_held_in_a_field: a `% Drop` for `i`,
// with an `i` in a struct's field: the struct's release called a drop glue for
// `%i64`, a type there is none of, and the module did not compile.
// map: §7.6 | A2 | rejected | - | a `% Drop` for a number: no struct or enum, so no release to define
% Drop i { @ drop i self → v { ( nurl_println `dropped` ) } }

: Tag { i id }

@ main → i {
    : Tag t @ Tag { 5 }
    ^ - . t id 5
}
