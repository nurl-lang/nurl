// src/names.nu — directories a process was given, and the names a guest has
// for what lies in them.
//
// The host never follows a guest's name. The name is walked by its text: from
// the root or the working directory it has to come to a directory that was
// given, straight, and from there on it may not leave it. The rest is then
// followed from that directory one part at a time, and where a part is a link,
// what the link says is walked by the same rule. So nothing outside is looked
// up for the guest, waited for or heard of, whatever the name or a link says.

$ `stdlib/core/string.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`

// `path` is the directory without links, `named` what else the guest may call
// it, `from` the working directory when it was given; all from the root on
// and ending in `/`. `dev` and `ino` say which directory it was then.
: Root { String path String named String from i dev i ino }

@ root_of s dir → ?Root {
    : String path ?? ( path_canonical ( path_new dir ) ) { T c → ( __closed ( path_str c ) ) F _ → { ^ @ ?Root { F } } }
    // a host whose paths are of another kind has none to give
    ? ! ( string_starts_with path `/` ) { ^ @ ?Root { F } } {}
    : FileStat st ?? ( fs_stat ( string_data path ) ) { T x → x F _ → { ^ @ ?Root { F } } }
    ? ! ( stat_is_dir st ) { ^ @ ?Root { F } } {}
    : String from ?? ( path_canonical ( path_new `.` ) ) { T c → ( __closed ( path_str c ) ) F _ → ( string_from `/` ) }
    // The name it was given by is good for a guest, too, unless a `..` in it
    // means something else as text than it does behind a link.
    : String text ( spelled_out from ( string_from dir ) )
    : b plain ?? ( path_canonical ( path_new ( string_data text ) ) ) { T c → ( string_eq ( __closed ( path_str c ) ) path ) F _ → F }
    : String named ? plain text ( string_clone path )
    ^ @ ?Root { T @ Root { path named from . st dev . st ino } }
}

@ __closed s path → String {
    : String o ( string_from path )
    ? ! ( string_ends_with o `/` ) { ( string_push_char o 47 ) } {}
    ^ o
}

// `name` from the root on, ending in `/`, without `.` and `..`, by its text
// alone; a relative one starts at `from`.
@ spelled_out String from String name → String {
    : ~ String at ? ( string_starts_with name `/` ) ( string_from `/` ) ( string_clone from )
    : ~ i k 0
    ~ < k ( string_len name ) {
        : String part ( __part name k )
        = k + + k ( string_len part ) 1
        ? ( __is part `..` ) { = at ( __above at ) } {
            ? & > ( string_len part ) 0 ! ( __is part `.` ) {
                ( string_append at part )
                ( string_push_char at 47 )
            } {}
        }
    }
    ^ at
}

// What lies behind the directory in `name`, as the guest says it, if the name
// comes to the directory and stays there; else nothing.
@ root_rest Root r String name → ?String {
    : b whole ( string_starts_with name `/` )
    : ~ String at ? whole ( string_from `/` ) ( string_clone . r from )
    // As much of `at` is the working directory, which is there. The guest may
    // go up from it, but not from a name of its own: only the host could say
    // whether that is there.
    : ~ i known ( string_len at )
    : ~ i depth -1  // how far below the directory, -1 while outside
    : ~ String rest ( string_new )
    : ~ i k 0
    ~ T {
        ? < depth 0 {
            : i m ? ( string_starts_with at ( string_data . r path ) ) ( string_len . r path ) ? ( string_starts_with at ( string_data . r named ) ) ( string_len . r named ) 0
            ? > m 0 {
                = rest ( string_substr at m - ( string_len at ) m )
                = depth ( __parts rest )
                ? < k ( string_len name ) {
                    : String more ( string_substr name k - ( string_len name ) k )
                    ( string_append rest more )
                } {}
            } {}
        } {}
        ? >= k ( string_len name ) { break } {}
        : String part ( __part name k )
        = k + + k ( string_len part ) 1
        ? | == ( string_len part ) 0 ( __is part `.` ) { continue } {}
        ? ( __is part `..` ) {
            ? >= depth 0 {
                // above the root is the root
                ? & == depth 0 == ( string_len . r path ) 1 { continue } {}
                = depth - depth 1
                ? < depth 0 { ^ @ ?String { F } } {}
            } {
                ? > ( string_len at ) known { ^ @ ?String { F } } {}
                = at ( __above at )
                = known ( string_len at )
            }
            continue
        } {}
        ? >= depth 0 { = depth + depth 1 continue } {}
        ( string_append at part )
        ( string_push_char at 47 )
    }
    ^ ? < depth 0 @ ?String { F } @ ?String { T rest }
}

// how many links one name may lead through, as in Linux
: i LINKS_MAX 40

// The place that a guest calls `name`, without links and ending in `/`; nothing
// when the name comes to none of the directories, or leads to nothing in them.
@ roots_find ( Vec Root ) roots String name → ?String { ^ ( __enter roots name 0 ) }

@ __enter ( Vec Root ) roots String name i links → ?String {
    ~ r roots {
        ?? ( root_rest r name ) { T rest → { ^ ( __follow roots . r path rest links ) } F _ → {} }
    }
    ^ @ ?String { F }
}

// Follow `rest` from `from`, a place inside, one part at a time. It is over
// where a part is not there, or `..` or a link leads out of the directories:
// what comes after is not looked at.
@ __follow ( Vec Root ) roots String from String rest i links → ?String {
    : ~ String at ( string_clone from )
    : ~ i k 0
    ~ < k ( string_len rest ) {
        : String part ( __part rest k )
        = k + + k ( string_len part ) 1
        ? | == ( string_len part ) 0 ( __is part `.` ) { continue } {}
        ? ( __is part `..` ) {
            = at ( __above at )
            ? ! ( roots_hold roots at ) { ^ @ ?String { F } } {}
            continue
        } {}
        ( string_append at part )
        : FileStat st ?? ( fs_lstat ( string_data at ) ) { T x → x F _ → { ^ @ ?String { F } } }
        // what a `/` follows has to be a directory
        : b more <= k ( string_len rest )
        ? ( stat_is_symlink st ) {
            ? >= links LINKS_MAX { ^ @ ?String { F } } {}
            : String to ?? ( fs_readlink ( string_data at ) ) { T x → x F _ → { ^ @ ?String { F } } }
            ? more {
                ( string_push_char to 47 )
                : String after ( string_substr rest k - ( string_len rest ) k )
                ( string_append to after )
            } {}
            ? ( string_starts_with to `/` ) { ^ ( __enter roots to + links 1 ) } {}
            : String here ( string_substr at 0 - ( string_len at ) ( string_len part ) )
            ^ ( __follow roots here to + links 1 )
        } {}
        // To open a pipe or a device can be to do something with it. Neither is
        // there for a guest.
        ? ! | ( stat_is_dir st ) & ! more ( stat_is_file st ) { ^ @ ?String { F } } {}
        ( string_push_char at 47 )
    }
    ^ ? ( roots_hold roots at ) @ ?String { T at } @ ?String { F }
}

// Is a place, without links and ending in `/`, in one of the directories? Only
// `/` separates names: a file `data\x` is not in `data`.
@ roots_hold ( Vec Root ) roots String at → b {
    ~ r roots { ? & ( string_starts_with at ( string_data . r path ) ) ( __stands r ) { ^ T } {} }
    ^ F
}

// Is the directory still the one the process got, and not another that has
// taken its name since?
@ __stands Root r → b {
    ^ ?? ( fs_stat ( string_data . r path ) ) { T st → & == . st dev . r dev == . st ino . r ino F _ → F }
}

// the part of `name` that begins at k, up to the next `/`
@ __part String name i k → String {
    : String o ( string_new )
    : ~ i j k
    ~ & < j ( string_len name ) != ( string_get name j ) 47 {
        ( string_push_char o ( string_get name j ) )
        = j + j 1
    }
    ^ o
}

@ __is String part s what → b { ^ ( string_eq part ( string_from what ) ) }

// the directory above one, both ending in `/`; the root's is itself
@ __above String at → String {
    : ~ i n - ( string_len at ) 1
    ~ & > n 0 != ( string_get at - n 1 ) 47 { = n - n 1 }
    ^ ( string_substr at 0 ? < n 1 1 n )
}

// how many parts a path in the form `a/b/` has
@ __parts String below → i {
    : ~ i n 0
    : ~ i k 0
    ~ < k ( string_len below ) {
        ? == ( string_get below k ) 47 { = n + n 1 } {}
        = k + k 1
    }
    ^ n
}
