// map: §2.11 | A2 | runs-clean | - | a number is a copy (AGORA-1981)
$ `stdlib/core/string.nu`

@ outer ( @ v inout i ) g inout i v → i { : i q v ( g v ) ^ - - v q 1 }

@ main → i { : ~ i s 1 ^ ( outer \ inout i x → v { = x + x 1 } s ) }
