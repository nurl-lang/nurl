// The file compiled is a module like any other (AGORA-1907): the file it imports
// from another directory imports it back, under a spelling the working directory
// does not share. It was compiled a second time, each of its functions a duplicate.
$ `import_cycle/back.nu`

: Point { i x i y }

: Pair [A] { A a A b }

@ first [A] ( Pair A ) p → A { ^ . p a }

@ moved Point p i by → Point { ^ @ Point { + . p x by . p y } }

@ main → i {
    ( nurl_println_int . ( back_twice @ Point { 1 2 } ) x )
    ( nurl_println_int ( back_first 7 ) )
    ^ 0
}
