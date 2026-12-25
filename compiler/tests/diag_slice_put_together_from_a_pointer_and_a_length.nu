// `@ [T { pointer length }` in safe code: refused. Nothing says who owns the
// buffer, nor that the length is what lies behind the pointer (AGORA-1566).
@ main → i {
    : [i a [i | 1 2 3]
    : [i b @ [i { . a ptr 9 }
    ^ . b length
}
