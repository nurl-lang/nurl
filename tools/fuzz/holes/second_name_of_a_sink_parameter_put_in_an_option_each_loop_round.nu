// second_name_of_a_sink_parameter_put_in_an_option_each_loop_round: each round of a loop names a `sink` parameter anew with `: ~`, puts the name into an option and takes the option apart.
// The literal takes the parameter's value over, so the second round gives away what the first one released.
// main ea5b5c783: accepted (ASan: heap-use-after-free).
// map: §7.6 | A1 | rejected | - | AGORA-1609: a cursor of a `sink` parameter as a literal's payload takes the parameter over
$ `stdlib/core/string.nu`

@ run i n sink String e → v {
    : ~ i k 0
    ~ < k n {
        : ~ String a e
        : ?String o @ ?String { T a }
        ?? o { T q → { ( nurl_println_int ( string_len q ) ) } F → {} }
        = k + k 1
    }
}

@ main → i { ( run 2 ( string_from `a text long enough to be on the heap, surely` ) ) ^ 0 }
