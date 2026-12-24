$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

@ f → String { ; { ( panic `stop` ) } : String x ( string_from `text` ) ^ x }

@ main → i { ?? ( recover \ → v { : String d ( f ) } ) { T _ → {} F e → {} } ^ 0 }
