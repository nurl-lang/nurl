// fluid3d/state.nu — what is simulated, in files: to be drawn again (Volume, Part,
// Scatter), and to go on from (Smoke, Liquid, Foam, Drift).
//
// A state is read into a simulation made the same way: its settings, sources and solids
// are the program's, the file has what they have led to. After it the same steps give
// the same frames, bit for bit.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/float.nu`
$ `deps/scene3d/src/scene.nu`
$ `cache.nu`
$ `smoke.nu`
$ `liquid.nu`
$ `foam.nu`
$ `particles.nu`

@ __list → ( Vec f ) { ^ ( vec_new [f] ) }

@ __add ( Vec f ) v f a → v { ( vec_push [f] v a ) }

@ __add3 ( Vec f ) v V3 a → v { ( vec_push [f] v . a x ) ( vec_push [f] v . a y ) ( vec_push [f] v . a z ) }

@ __get3 ( Vec f ) v i k → V3 { ^ ( v3 ( vec_at [f] v k ) ( vec_at [f] v + k 1 ) ( vec_at [f] v + k 2 ) ) }

@ __no s what s path → String { ^ ( fl_join3 path `: ` what ) }

@ __bad ( Vec f ) n → b { ~ x n { ? < ( float_abs x ) 1.0e15 {} { ^ T } } ^ F }

// The crate of a file that holds a `kind` with n numbers, all of them such that they
// can be whole numbers too.
@ __open s path s kind i n → !Crate String {
    : Crate c \ ( crate_load path )
    : ( Vec f ) have ( crate_numbers c kind )
    ? == ( vec_len [f] have ) 0 { ^ @ !Crate String { F ( __no ( string_data ( fl_join `holds no ` kind ) ) path ) } } {}
    ? != ( vec_len [f] have ) n { ^ @ !Crate String { F ( __no ( string_data ( fl_join3 `was written by another version: its ` kind ` has other numbers` ) ) path ) } } {}
    ? ( __bad have ) { ^ @ !Crate String { F ( __no `holds numbers that cannot be` path ) } } {}
    ^ @ !Crate String { T c }
}

@ __put_name inout Crate c s key String name → v {
    : ( Vec f32 ) w ( vec_new [f32] )
    : ( Vec u ) letters ( bytes_from_str ( string_data name ) )
    ~ x letters { ( vec_push [f32] w ( bits_to_f32 # i x ) ) }
    ( crate_put c key w )
}

@ __name_of Crate c s key → String {
    : ( Vec u ) b ( vec_new [u] )
    : ( Vec f32 ) w ( crate_get c key )
    ~ x w { ( vec_push [u] b # u & 255 ( f32_to_bits x ) ) }
    ^ ( bytes_to_str b )
}

// ── to be drawn ──

@ volume_save Volume v s path → !v String {
    : ~ Crate c ( crate_new )
    : ( Vec f ) n ( __list )
    ( __add n # f . v nx ) ( __add n # f . v ny ) ( __add n # f . v nz ) ( __add3 n . v size ) ( __add3 n . v scatter ) ( __add3 n . v absorb ) ( __add n . v forward ) ( __add n . v glow )
    ( crate_put_numbers c `volume` n )
    ( __put_name c `name` . v name )
    ( crate_put c `density` ( vec_clone [f32] . v density ) )
    ( crate_put c `heat` ( vec_clone [f32] . v heat ) )
    ^ ( crate_save c path )
}

@ volume_load s path → !Volume String {
    : Crate c \ ( __open path `volume` 14 )
    : ( Vec f ) n ( crate_numbers c `volume` )
    : i nx # i ( vec_at [f] n 0 )
    : i ny # i ( vec_at [f] n 1 )
    : i nz # i ( vec_at [f] n 2 )
    : ( Vec f32 ) density ( crate_get c `density` )
    : ( Vec f32 ) heat ( crate_get c `heat` )
    : i many ( vec_len [f32] density )
    ? & & ( fl_fits nx ny nz ) == many * * nx ny nz | == 0 ( vec_len [f32] heat ) == many ( vec_len [f32] heat ) {} { ^ @ !Volume String { F ( __no `holds another number of cells than its size has` path ) } }
    ^ @ !Volume String { T @ Volume {
            ( __name_of c `name` ) nx ny nz ( __get3 n 3 )
            density heat ( __get3 n 6 ) ( __get3 n 9 ) ( vec_at [f] n 12 ) ( vec_at [f] n 13 )
        } }
}

@ __words_of ( Vec u32 ) v → ( Vec f32 ) { : ( Vec f32 ) o ( vec_with_cap [f32] ( vec_len [u32] v ) ) ~ x v { ( vec_push [f32] o ( bits_to_f32 # i x ) ) } ^ o }

@ __u32s_of ( Vec f32 ) v → ( Vec u32 ) { : ( Vec u32 ) o ( vec_with_cap [u32] ( vec_len [f32] v ) ) ~ x v { ( vec_push [u32] o # u32 ( f32_to_bits x ) ) } ^ o }

@ __numbered s what i k → String { : ~ String o ( string_from what ) ( string_push_str o ( nurl_str_int k ) ) ^ o }

@ part_save Part p s path → !v String {
    : ~ Crate c ( crate_new )
    : ( Vec f ) n ( __list )
    ( __add n # f . p material ) ( __add n # f ( vec_len [Morph] . p morphs ) )
    ( crate_put_numbers c `part` n )
    ( crate_put c `pos` ( vec_clone [f32] . p pos ) ) ( crate_put c `nrm` ( vec_clone [f32] . p nrm ) ) ( crate_put c `uv` ( vec_clone [f32] . p uv ) ) ( crate_put c `col` ( vec_clone [f32] . p col ) )
    ( crate_put c `tan` ( vec_clone [f32] . p tan ) ) ( crate_put c `uv1` ( vec_clone [f32] . p uv1 ) ) ( crate_put c `weights` ( vec_clone [f32] . p weights ) )
    ( crate_put c `idx` ( __words_of . p idx ) )
    : ( Vec f32 ) j ( vec_with_cap [f32] ( vec_len [i32] . p joints ) )
    ~ x . p joints { ( vec_push [f32] j ( bits_to_f32 & 4294967295 # i x ) ) }
    ( crate_put c `joints` j )
    : ~ i k 0
    ~ m . p morphs {
        ( __put_name c ( string_data ( __numbered `morph_name` k ) ) . m name )
        ( crate_put c ( string_data ( __numbered `morph_pos` k ) ) ( vec_clone [f32] . m pos ) )
        ( crate_put c ( string_data ( __numbered `morph_nrm` k ) ) ( vec_clone [f32] . m nrm ) )
        = k + k 1
    }
    ^ ( crate_save c path )
}

@ part_load s path → !Part String {
    : Crate c \ ( __open path `part` 2 )
    : ( Vec f ) n ( crate_numbers c `part` )
    : ~ Part p ( part_new # i ( vec_at [f] n 0 ) )
    = . p pos ( crate_get c `pos` )
    = . p nrm ( crate_get c `nrm` )
    = . p uv ( crate_get c `uv` )
    = . p col ( crate_get c `col` )
    = . p idx ( __u32s_of ( crate_get c `idx` ) )
    = . p tan ( crate_get c `tan` )
    = . p uv1 ( crate_get c `uv1` )
    = . p weights ( crate_get c `weights` )
    : ( Vec f32 ) js ( crate_get c `joints` )
    ~ x js { : i j ( f32_to_bits x ) ( vec_push [i32] . p joints # i32 ? >= j 2147483648 - j 4294967296 j ) }
    : i nv / ( vec_len [f32] . p pos ) 3
    ~ x . p idx { ? < # i x nv {} { ^ @ !Part String { F ( __no `has triangles of corners that are not there` path ) } } }
    : i morphs # i ( vec_at [f] n 1 )
    : ~ i k 0
    ~ < k morphs {
        : ( Vec f32 ) pos ( crate_get c ( string_data ( __numbered `morph_pos` k ) ) )
        ? == 0 ( vec_len [f32] pos ) { ^ @ !Part String { F ( __no `lacks one of its morph targets` path ) } } {}
        ( vec_push [Morph] . p morphs @ Morph { ( __name_of c ( string_data ( __numbered `morph_name` k ) ) ) pos ( crate_get c ( string_data ( __numbered `morph_nrm` k ) ) ) } )
        = k + k 1
    }
    ^ @ !Part String { T p }
}

@ scatter_save Scatter s s path → !v String {
    : ~ Crate c ( crate_new )
    : ( Vec f ) n ( __list )
    ( __add n # f . s mesh ) ( __add n # f . s parent ) ( __add n . s give ) ( __add n ? . s moves 1.0 0.0 )
    ( crate_put_numbers c `scatter` n )
    ( __put_name c `name` . s name )
    ( crate_put c `root` ( vec_clone [f32] . s root ) )
    ( crate_put c `at` ( vec_clone [f32] . s at ) )
    ^ ( crate_save c path )
}

@ scatter_load s path → !Scatter String {
    : Crate c \ ( __open path `scatter` 4 )
    : ( Vec f ) n ( crate_numbers c `scatter` )
    : ~ Scatter s ( scatter_new ( string_data ( __name_of c `name` ) ) # i ( vec_at [f] n 0 ) )
    = . s parent # i ( vec_at [f] n 1 )
    = . s give ( vec_at [f] n 2 )
    = . s moves != ( vec_at [f] n 3 ) 0.0
    = . s at ( crate_get c `at` )
    = . s root ( crate_get c `root` )
    ? & == 0 % ( vec_len [f32] . s at ) 12 | == 0 ( vec_len [f32] . s root ) == ( scatter_len s ) ( vec_len [f32] . s root ) {} { ^ @ !Scatter String { F ( __no `holds places that are not whole` path ) } }
    ^ @ !Scatter String { T s }
}

// ── to go on from ──

@ __put_buf inout Crate c GpuKit kit s name GkBuf b i n → v { ( crate_put c name ( fl_download kit b n ) ) }

// The list goes to the device, when it has the length it is to have.
@ __take_buf Crate c GpuKit kit s name GkBuf b i n → b {
    : ( Vec f32 ) v ( crate_get c name )
    ? & == ( vec_len [f32] v ) n >= ( gk_buf_len b ) n {} { ^ F }
    ^ ( fl_upload kit b v )
}

@ __done b ok s path → !v String { ? ok { ^ @ !v String { T } } {} ^ @ !v String { F ( __no `is of another size` path ) } }

@ smoke_save Smoke s s path → !v String {
    : ~ Crate c ( crate_new )
    : ( Vec f ) n ( __list )
    : i cells * * . s nx . s ny . s nz
    : i m ( faces_n . s nx . s ny . s nz )
    ( __add n # f . s nx ) ( __add n # f . s ny ) ( __add n # f . s nz ) ( __add3 n . s from ) ( __add n . s cell ) ( __add n . s time ) ( __add n # f . s steps )
    ( crate_put_numbers c `smoke` n )
    ? > . s steps 0 { ( __put_buf c . s kit `u` . s u m ) ( __put_buf c . s kit `v` . s v m ) ( __put_buf c . s kit `w` . s w m ) ( __put_buf c . s kit `q` . s q * 4 cells ) ( __put_buf c . s kit `p` . s p cells ) } {}
    ^ ( crate_save c path )
}

// The box may be another than the one it was made with (smoke_fit).
@ smoke_load inout Smoke s s path → !v String {
    : Crate c \ ( __open path `smoke` 9 )
    : ( Vec f ) n ( crate_numbers c `smoke` )
    : i nx # i ( vec_at [f] n 0 )
    : i ny # i ( vec_at [f] n 1 )
    : i nz # i ( vec_at [f] n 2 )
    ? & ( fl_fits nx ny nz ) & == 0 % | | nx ny nz 16 == . s cell ( vec_at [f] n 6 ) {} { ^ ( __done F path ) }
    ? & & == nx . s nx == ny . s ny == nz . s nz {} { ? ( smoke_room s nx ny nz ) {} { ^ ( __done F path ) } }
    = . s from ( __get3 n 3 )
    = . s time ( vec_at [f] n 7 )
    = . s steps # i ( vec_at [f] n 8 )
    = . s fresh T
    ? == . s steps 0 { ^ ( __done T path ) } {}
    : i cells * * nx ny nz
    : i m ( faces_n nx ny nz )
    ^ ( __done & & & & ( __take_buf c . s kit `u` . s u m ) ( __take_buf c . s kit `v` . s v m ) ( __take_buf c . s kit `w` . s w m ) ( __take_buf c . s kit `q` . s q * 4 cells ) ( __take_buf c . s kit `p` . s p cells ) path )
}

@ liquid_save Liquid l s path → !v String {
    : ~ Crate c ( crate_new )
    : ( Vec f ) n ( __list )
    : i m ( faces_n . l nx . l ny . l nz )
    : i cells * * . l nx . l ny . l nz
    ( __add n # f . l nx ) ( __add n # f . l ny ) ( __add n # f . l nz ) ( __add n # f . l n ) ( __add n . l time ) ( __add n # f . l steps )
    ( crate_put_numbers c `liquid` n )
    ( __put_buf c . l kit `a` . l a * 4 . l n ) ( __put_buf c . l kit `bx` . l bx * 4 . l n ) ( __put_buf c . l kit `by` . l by * 4 . l n ) ( __put_buf c . l kit `bz` . l bz * 4 . l n )
    // (the grid's too: the next step's length hangs on its speeds, foam goes along with it)
    ? > . l steps 0 { ( __put_buf c . l kit `p` . l p cells ) ( __put_buf c . l kit `rho` . l rho cells ) ( __put_buf c . l kit `u` . l u m ) ( __put_buf c . l kit `v` . l v m ) ( __put_buf c . l kit `w` . l w m ) } {}
    ^ ( crate_save c path )
}

@ liquid_load inout Liquid l s path → !v String {
    : Crate c \ ( __open path `liquid` 6 )
    : ( Vec f ) n ( crate_numbers c `liquid` )
    : i many # i ( vec_at [f] n 3 )
    ? & & & == # i ( vec_at [f] n 0 ) . l nx == # i ( vec_at [f] n 1 ) . l ny == # i ( vec_at [f] n 2 ) . l nz & >= many 0 <= many . l most {} { ^ ( __done F path ) }
    = . l n many
    = . l time ( vec_at [f] n 4 )
    = . l steps # i ( vec_at [f] n 5 )
    : i m ( faces_n . l nx . l ny . l nz )
    : i cells * * . l nx . l ny . l nz
    ? & & & ( __take_buf c . l kit `a` . l a * 4 many ) ( __take_buf c . l kit `bx` . l bx * 4 many ) ( __take_buf c . l kit `by` . l by * 4 many ) ( __take_buf c . l kit `bz` . l bz * 4 many ) {} { ^ ( __done F path ) }
    ? == . l steps 0 { ^ ( __done T path ) } {}
    ^ ( __done & & & & ( __take_buf c . l kit `p` . l p cells ) ( __take_buf c . l kit `rho` . l rho cells ) ( __take_buf c . l kit `u` . l u m ) ( __take_buf c . l kit `v` . l v m ) ( __take_buf c . l kit `w` . l w m ) path )
}

@ foam_save Foam f s path → !v String {
    : ~ Crate c ( crate_new )
    : ( Vec f ) n ( __list )
    ( __add n # f . f n ) ( __add n # f . f born ) ( __add3 n . f from ) ( __add n . f cell )
    ( crate_put_numbers c `foam` n )
    ( __put_buf c . f kit `a` . f a * 4 . f n ) ( __put_buf c . f kit `b` . f b * 4 . f n )
    ^ ( crate_save c path )
}

@ foam_load inout Foam f s path → !v String {
    : Crate c \ ( __open path `foam` 6 )
    : ( Vec f ) n ( crate_numbers c `foam` )
    : i many # i ( vec_at [f] n 0 )
    ? & >= many 0 <= many . f most {} { ^ ( __done F path ) }
    = . f n many
    = . f born # i ( vec_at [f] n 1 )
    = . f from ( __get3 n 2 )
    = . f cell ( vec_at [f] n 5 )
    ^ ( __done & ( __take_buf c . f kit `a` . f a * 4 many ) ( __take_buf c . f kit `b` . f b * 4 many ) path )
}

@ drift_save Drift d s path → !v String {
    : ~ Crate c ( crate_new )
    : ( Vec f ) n ( __list )
    ( __add n # f . d n ) ( __add n . d time ) ( __add n # f . d steps ) ( __add n . d sent ) ( __add3 n . d from )
    ( crate_put_numbers c `drift` n )
    ( __put_buf c . d kit `a` . d a * 4 . d n ) ( __put_buf c . d kit `b` . d b * 4 . d n )
    ^ ( crate_save c path )
}

@ drift_load inout Drift d s path → !v String {
    : Crate c \ ( __open path `drift` 7 )
    : ( Vec f ) n ( crate_numbers c `drift` )
    ? == # i ( vec_at [f] n 0 ) . d n {} { ^ ( __done F path ) }
    = . d time ( vec_at [f] n 1 )
    = . d steps # i ( vec_at [f] n 2 )
    = . d sent ( vec_at [f] n 3 )
    = . d from ( __get3 n 4 )
    ^ ( __done & ( __take_buf c . d kit `a` . d a * 4 . d n ) ( __take_buf c . d kit `b` . d b * 4 . d n ) path )
}
