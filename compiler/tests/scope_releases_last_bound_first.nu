// scope_releases_last_bound_first.nu - whatever way a scope is left, what it
// owns is released the last bound first, across the kinds of owner: a slice, a
// value with a destructor, a struct's owned slice, a closure's environment. Each
// destructor prints its own letter (AGORA-1813).
$ `stdlib/core/string.nu`

: D { s name }

% Drop D { @ drop D d → v { ( nurl_print . d name ) } }

: Bag { [D ds i n }

@ hold sink D d → ( @ v ) { ^ \ → v { ( nurl_print . d name ) } }

@ arm b c → v {
    ? c {
        : [D a [D | @ D { `a` }]
        : D b @ D { `b` }
        : Bag c2 @ Bag { [D | @ D { `c` }] 1 }
        : ( @ v ) d ( hold @ D { `d` } )
        : [D e [D | @ D { `e` }]
    } {}
    ( nurl_println ` arm` )
}

@ round → v {
    : ~ i n 0
    ~ < n 3 {
        : [D a [D | @ D { `a` }]
        : D b @ D { `b` }
        = n + n 1
        ? == n 1 { continue } {}
        : ( @ v ) c ( hold @ D { `c` } )
        ? == n 3 { break } {}
        : [D d [D | @ D { `d` }]
        ( nurl_print `.` )
    }
    ( nurl_println ` round` )
}

@ valued ? i q → i {
    : i r ?? q {
        T k → {
            : [D a [D | @ D { `a` }]
            : D b @ D { `b` }
            : [D c [D | @ D { `c` }]
            k
        }
        F → 0
    }
    ( nurl_println ` valued` )
    ^ r
}

@ body → v {
    : [D a [D | @ D { `a` }]
    : [D b [D | @ D { `b` }]
    : ( @ v ) c ( hold @ D { `c` } )
    : D d @ D { `d` }
}

@ main → i {
    ( arm T )
    ( round )
    : i r ( valued @ ?i { T 7 } )
    ( body )
    ( nurl_println ` body` )
    : ( @ v ) f \ → v {
        : [D a [D | @ D { `a` }]
        : ( @ v ) b ( hold @ D { `b` } )
        : D c @ D { `c` }
    }
    ( f )
    ( nurl_println ` closure` )
    ^ - r 7
}
