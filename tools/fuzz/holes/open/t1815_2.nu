$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

: B { String t i n }

% Drop B { @ drop B b → v { ? == . b n 1 { ( panic `stop` ) } {} } }

@ f → v {
    : ~ i j 0
    ~ < j 3 {
        : B b @ B { ( string_from `text of its own` ) j }
        ; {}
        = j + j 1
    }
}

@ main → i { ?? ( recover \ → v { ( f ) } ) { T _ → {} F e → {} } ^ 0 }
