// physics3d/step.nu — a step of the world, and the threads that share it.
//
// A step is a row of phases, each a number of tasks. Whoever has nothing to do
// takes the next task; when all of a phase are done the next one begins. What a
// task may change is behind a lock that no other task of its phase asks for, and
// what it reads of the world nobody changes meanwhile. The tasks are the same for
// one thread and for many, and so is what comes of them.

$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/rwlock.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/std/atomic.nu`
$ `num.nu`
$ `solid.nu`
$ `tree.nu`
$ `convex.nu`
$ `core.nu`
$ `batch.nu`
$ `solve.nu`
$ `joint.nu`
$ `sweep.nu`

: i OUTS 64

: i COLORS 63

// The batches between parts in the order they are solved in: `order` by color,
// `chunk` where a task begins in it, `color` where the tasks of a color begin.
// `num`: sub-step, joints' rate, share and memory, fastest push out, bounce, the
// fastest a body may be, extra rounds.
: SolvePlan { ( Vec i ) order ( Vec i ) chunk ( Vec i ) color ( Vec f ) num }

: Hub {
    ( RwLocked Core ) core
    ( RwLocked SolvePlan ) plan
    ( Vec ( Locked Room ) ) parts
    ( Vec ( Locked Batch ) ) batches
    ( Vec ( Locked Out ) ) outs
    // the phase: color << 56, kind << 48, tasks << 24, the next one
    Atomic word
    Atomic done
    Atomic asleep
    Mutex door
    Cond bell
}

@ hub_new ( RwLocked Core ) core i parts i batches → Hub {
    : ( Vec ( Locked Room ) ) ps ( vec_with_cap [( Locked Room )] parts )
    : ( Vec ( Locked Batch ) ) bs ( vec_with_cap [( Locked Batch )] batches )
    : ( Vec ( Locked Out ) ) os ( vec_with_cap [( Locked Out )] OUTS )
    : ~ i k 0
    ~ < k parts { ( vec_push [( Locked Room )] ps ( locked_new [Room] ( room_new ) ) ) = k + k 1 }
    = k 0
    ~ < k batches { ( vec_push [( Locked Batch )] bs ( locked_new [Batch] ( batch_new ) ) ) = k + k 1 }
    = k 0
    ~ < k OUTS { ( vec_push [( Locked Out )] os ( locked_new [Out] ( out_new ) ) ) = k + k 1 }
    : SolvePlan plan @ SolvePlan { ( vec_new [i] ) ( vec_new [i] ) ( vec_new [i] ) ( vec_zeroed [f] 16 ) }
    ^ @ Hub { core ( rw_new [SolvePlan] plan ) ps bs os ( atomic_new 0 ) ( atomic_new 0 ) ( atomic_new 0 ) ( mutex_new ) ( cond_new ) }
}

// ── the tasks ──

: i T_PAIRS 1

: i T_MEET 2

: i T_WARM 3

: i T_SOLVE 4

: i T_RELAX 5

: i T_BOUNCE 6

: i T_SAVE 7

: i T_SWEEP 8

: i T_LEAVE 255

@ __task Hub h i word i k Work w → v {
    : i kind & >> word 48 255
    ? & >= kind T_WARM <= kind T_BOUNCE { ( __solve_task h kind & >> word 56 127 k ) ^ } {}
    : ( RGuard Core ) g ( rw_read [Core] . h core )
    : Core c ( rguard_get [Core] g )
    : i parts ( _n c M_PARTS )
    ? == kind T_MEET {
        ? < k parts {
            : ~ Room p ( locked_take [Room] ( vec_at [( Locked Room )] . h parts k ) )
            ( room_load c p )
            ( locked_restore [Room] ( vec_at [( Locked Room )] . h parts k ) p )
        } {
            : ~ Batch b ( locked_take [Batch] ( vec_at [( Locked Batch )] . h batches - k parts ) )
            ( meet_batch c b - k parts w )
            ( joints_load c b )
            ( locked_restore [Batch] ( vec_at [( Locked Batch )] . h batches - k parts ) b )
        }
    } ? == kind T_SAVE {
        ? < k parts {
            : ~ Room p ( locked_take [Room] ( vec_at [( Locked Room )] . h parts k ) )
            ( room_save c p k ( _par c P_DT ) )
            ( locked_restore [Room] ( vec_at [( Locked Room )] . h parts k ) p )
        } {
            : ~ Batch b ( locked_take [Batch] ( vec_at [( Locked Batch )] . h batches - k parts ) )
            ( contacts_save b )
            ( locked_restore [Batch] ( vec_at [( Locked Batch )] . h batches - k parts ) b )
        }
    } {
        : i size ( _n c M_CHUNK )
        : ~ Out o ( locked_take [Out] ( vec_at [( Locked Out )] . h outs k ) )
        ( vec_clear [i] . o at ) ( vec_clear [f] . o num )
        : ( Vec i ) list ? == kind T_PAIRS . c moved . c quick
        : i to ( __least * size + k 1 ( vec_len [i] list ) )
        : ~ i j * size k
        ~ < j to {
            : i x ( vec_at [i] list j )
            ? == kind T_PAIRS { ( find_pairs c x w . o at ) } {
                : ( Slice f ) at ( slice_window [f] ( slice_from_vec [f] . c was ) * 7 j 7 )
                : Swept to ( sweep_body c x @ Placing { ( get3 at 0 ) ( get4 at 3 ) } w )
                ( vec_push [f] . o num . to t ) ( vec_push [f] . o num . . to hold x ) ( vec_push [f] . o num . . to hold y ) ( vec_push [f] . o num . . to hold z )
                ( vec_push [f] . o num . . to lift x ) ( vec_push [f] . o num . . to lift y ) ( vec_push [f] . o num . . to lift z )
            }
            = j + j 1
        }
        ( locked_restore [Out] ( vec_at [( Locked Out )] . h outs k ) o )
    }
}

inline @ __least i a i b → i { ^ ? < a b a b }

// `color` 0: batch k is part k's own, and moving its bodies is part of it. Else
// task k of the batches of that color.
@ __solve_task Hub h i kind i color i k → v {
    : ( RGuard SolvePlan ) g ( rw_read [SolvePlan] . h plan )
    : SolvePlan p ( rguard_get [SolvePlan] g )
    : ( Slice f ) num ( slice_window [f] ( slice_from_vec [f] . p num ) 0 16 )
    : f sub ( slice_at [f] num 0 )
    : ~ i from k
    : ~ i to + k 1
    ? > color 0 {
        : i at + ( vec_at [i] . p color - color 1 ) k
        = from ( vec_at [i] . p chunk at )
        = to ( vec_at [i] . p chunk + at 1 )
    } {}
    ~ < from to {
        : i nb ? > color 0 ( vec_at [i] . p order from ) k
        : ~ Batch b ( locked_take [Batch] ( vec_at [( Locked Batch )] . h batches nb ) )
        : i pa ( vec_at [i] . b n N_PA )
        : i pb ( vec_at [i] . b n N_PB )
        : ~ Room a ( locked_take [Room] ( vec_at [( Locked Room )] . h parts pa ) )
        ? == pa pb {
            ? == kind T_SOLVE { ( room_push a sub ( slice_at [f] num 6 ) ) } {}
            ? == kind T_RELAX { ( room_move a sub ( slice_at [f] num 6 ) ) } {}
            : ( Slice f ) as ( slice_from_vec [f] . a bs )
            ? & == kind T_RELAX > ( vec_len [i] . a spun ) 0 { ( contacts_turned b as as ) } {}
            ( __solve_batch b as as kind num )
        } {
            : ~ Room c ( locked_take [Room] ( vec_at [( Locked Room )] . h parts pb ) )
            ? & == kind T_RELAX > + ( vec_len [i] . a spun ) ( vec_len [i] . c spun ) 0 { ( contacts_turned b ( slice_from_vec [f] . a bs ) ( slice_from_vec [f] . c bs ) ) } {}
            ( __solve_batch b ( slice_from_vec [f] . a bs ) ( slice_from_vec [f] . c bs ) kind num )
            ( locked_restore [Room] ( vec_at [( Locked Room )] . h parts pb ) c )
        }
        ( locked_restore [Room] ( vec_at [( Locked Room )] . h parts pa ) a )
        ( locked_restore [Batch] ( vec_at [( Locked Batch )] . h batches nb ) b )
        = from + from 1
    }
}

@ __solve_batch Batch b ( Slice f ) as ( Slice f ) bs i kind ( Slice f ) num → v {
    : f sub ( slice_at [f] num 0 )
    : Soft js @ Soft { ( slice_at [f] num 1 ) ( slice_at [f] num 2 ) ( slice_at [f] num 3 ) }
    : f out ( slice_at [f] num 4 )
    ? == kind T_SOLVE {
        ( joints_do b as bs sub js 1 T )
        ( contacts_solve b as bs @ Push { sub / 1.0 sub out T F } T )
    } ? == kind T_RELAX {
        ( joints_do b as bs sub js 2 F )
        // more rounds, to and fro, where there is time for them
        : i extra # i ( slice_at [f] num 7 )
        : ~ i r 0
        ~ < r extra {
            ( joints_do b as bs sub js 3 == & r 1 0 )
            ( contacts_solve b as bs @ Push { sub / 1.0 sub out F F } == & r 1 0 )
            = r + r 1
        }
        // …and a chain of joints alone wants more of them than contacts do
        : i nj / ( vec_len [i] . b jl ) 4
        : ~ i more ? > nj 0 / 256 + nj 32 0
        ~ > more 0 {
            ( joints_do b as bs sub js 3 == & more 1 1 )
            = more - more 1
        }
        ( joints_do b as bs sub js 4 F )
        ( contacts_solve b as bs @ Push { sub / 1.0 sub out F T } F )
    } ? == kind T_WARM {
        ( joints_do b as bs sub js 0 F )
        ( contacts_warm b as bs )
    } { ( contacts_bounce b as bs ( slice_at [f] num 5 ) ) }
}

// ── the threads ──

// One task, if there is one left.
@ __one_more Hub h Work w → b {
    : i seen ( atomic_load . h word )
    ? >= & seen 16777215 & >> seen 24 16777215 { ^ F } {}
    : i word ( atomic_add . h word 1 )
    : i k & word 16777215
    ? >= k & >> word 24 16777215 { ^ F } {}
    ? == T_LEAVE & >> word 48 255 { ^ F } {}
    ( __task h word k w )
    : i _d ( atomic_add . h done 1 )
    ^ T
}

@ __idle Hub h → b {
    : i word ( atomic_load . h word )
    ^ & != T_LEAVE & >> word 48 255 >= & word 16777215 & >> word 24 16777215
}

@ __helper Hub h → v {
    : Work w ( work_new )
    : ~ i idle 0
    ~ T {
        ? ( __one_more h w ) { = idle 0 } {
            ? == T_LEAVE & >> ( atomic_load . h word ) 48 255 { ^ } {}
            = idle + idle 1
            ? > idle 30000 {
                // nothing for a while: sleep until the bell
                ( mutex_lock . h door )
                : i _a ( atomic_add . h asleep 1 )
                ~ ( __idle h ) { ( cond_wait . h bell . h door ) }
                : i _b ( atomic_sub . h asleep 1 )
                ( mutex_unlock . h door )
                = idle 0
            } {}
        }
    }
}

@ __ring Hub h → v {
    ? > ( atomic_load . h asleep ) 0 {
        ( mutex_lock . h door )
        ( cond_broadcast . h bell )
        ( mutex_unlock . h door )
    } {}
}

// All of a phase, with whoever helps.
@ _phase Hub h i kind i color i tasks Work w → v {
    ? <= tasks 0 { ^ } {}
    ( atomic_store . h done 0 )
    ( atomic_store . h word | | << color 56 << kind 48 << tasks 24 )
    ? > tasks 1 { ( __ring h ) } {}
    ~ ( __one_more h w ) {}
    ~ < ( atomic_load . h done ) tasks {}
}

// The threads beside the one that steps. They leave when this goes.
: Crew { ( Arc Hub ) hub ( Vec Thread ) hands }

% Drop Crew {
    @ drop Crew c → v {
        : Hub h ( arc_get [Hub] . c hub )
        ( mutex_lock . h door )
        ( atomic_store . h word | << T_LEAVE 48 << 1 24 )
        ( cond_broadcast . h bell )
        ( mutex_unlock . h door )
        ~ t . c hands { : i _j ( thread_join t ) }
    }
}

@ crew_new ( Arc Hub ) hub i threads → Crew {
    : ( Vec Thread ) hands ( vec_new [Thread] )
    : ~ i k 1
    ~ < k threads {
        : ( Arc Hub ) mine ( arc_clone [Hub] hub )
        ?? ( thread_spawn_owned \ → v { ( __helper ( arc_get [Hub] mine ) ) } ) {
            T t → { ( vec_push [Thread] hands t ) }
            F _ → {}
        }
        = k + k 1
    }
    ^ @ Crew { hub hands }
}

// ── parts and batches ──

// Orders order[from … to) so that the middle one is where it belongs along ax.
@ __halve ( Slice i ) order ( Slice f ) pose i from i to i mid i ax → v {
    : ~ i lo from
    : ~ i hi - to 1
    ~ < lo hi {
        // the middle of three
        : i m / + lo hi 2
        : i x ( slice_at [i] order lo )
        : i y ( slice_at [i] order m )
        : i z ( slice_at [i] order hi )
        : i pv ? ( __before pose x y ax ) ? ( __before pose y z ax ) y ? ( __before pose x z ax ) z x ? ( __before pose x z ax ) x ? ( __before pose y z ax ) z y
        : ~ i a lo
        : ~ i b hi
        ~ <= a b {
            ~ ( __before pose ( slice_at [i] order a ) pv ax ) { = a + a 1 }
            ~ ( __before pose pv ( slice_at [i] order b ) ax ) { = b - b 1 }
            ? <= a b {
                : i t ( slice_at [i] order a )
                ( slice_put [i] order a ( slice_at [i] order b ) )
                ( slice_put [i] order b t )
                = a + a 1
                = b - b 1
            } {}
        }
        ? <= mid b { = hi b } ? >= mid a { = lo a } { = lo hi }
    }
}

inline @ __before ( Slice f ) pose i x i y i ax → b {
    : f a ( slice_at [f] pose + * PN x ax )
    : f b ( slice_at [f] pose + * PN y ax )
    ^ ? == a b < x y < a b
}

// The most parts a world is cut into, and the batches there is room for with n.
: i PARTS_MOST 128

@ batches_for i parts → i { ^ ? == parts 1 1 * 12 parts }

@ __parts_wanted i awake → i {
    : ~ i p 1
    ~ & < p PARTS_MOST > awake * 160 p { = p * p 2 }
    ^ p
}

// Which batch two bodies meet in; -1: there is no more room.
@ __batch_of Core c Hub h i ba i bb → i {
    : i pa ( _bi c ba B_PART )
    : i pb ( _bi c bb B_PART )
    ? & < pa 0 < pb 0 { ^ 0 } {}
    ? < pa 0 { ^ pb } {}
    ? | < pb 0 == pa pb { ^ pa } {}
    : i parts ( _n c M_PARTS )
    : i x ? < pa pb pa pb
    : i y ? < pa pb pb pa
    : i at ( vec_at [i] . c lut + * parts x y )
    ? >= at 0 { ^ at } {}
    : i nb ( _n c M_BATCHES )
    ? >= nb ( vec_len [( Locked Batch )] . h batches ) { ^ -1 } {}
    : i taken | ( vec_at [i] . c used x ) ( vec_at [i] . c used y )
    : ~ i col 0
    ~ & < col COLORS != 0 & taken << 1 col { = col + col 1 }
    ? >= col COLORS { ^ -1 } {}
    ( vec_put [i] . c used x | ( vec_at [i] . c used x ) << 1 col )
    ( vec_put [i] . c used y | ( vec_at [i] . c used y ) << 1 col )
    ( __batch_begin c h nb x y + col 1 )
    ( vec_put [i] . c lut + * parts x y nb )
    ^ nb
}

@ __batch_begin Core c Hub h i nb i x i y i color → v {
    : ~ Batch b ( locked_take [Batch] ( vec_at [( Locked Batch )] . h batches nb ) )
    ( vec_clear [i] . b ci ) ( vec_clear [f32] . b cf ) ( vec_clear [f] . b cl ) ( vec_clear [i] . b jl ) ( vec_clear [f] . b jr ) ( vec_clear [i] . b ki ) ( vec_clear [f32] . b kf )
    ( vec_put [i] . b n N_PA x ) ( vec_put [i] . b n N_PB y ) ( vec_put [i] . b n N_COLOR color )
    ( locked_restore [Batch] ( vec_at [( Locked Batch )] . h batches nb ) b )
    ( vec_push [i] . c bt x ) ( vec_push [i] . c bt y ) ( vec_push [i] . c bt color )
    ( _nset c M_BATCHES + nb 1 )
}

// All contacts out of the batches, into the pool; those of shapes that are gone
// are dropped, those whose bodies woke up come back from where they slept.
@ __gather Core c Hub h → v {
    : i nb ( _n c M_BATCHES )
    : ~ i k 0
    ~ < k nb {
        : ~ Batch b ( locked_take [Batch] ( vec_at [( Locked Batch )] . h batches k ) )
        ( joints_save c b )
        ( vec_extend [i] . c pi . b ci )
        ( vec_extend [f32] . c pf . b cf )
        ( vec_extend [f] . c pl . b cl )
        ( vec_clear [i] . b ci ) ( vec_clear [f32] . b cf ) ( vec_clear [f] . b cl ) ( vec_clear [i] . b jl ) ( vec_clear [f] . b jr )
        ( locked_restore [Batch] ( vec_at [( Locked Batch )] . h batches k ) b )
        = k + k 1
    }
    ( vec_extend [i] . c pi . c zi )
    ( vec_extend [f32] . c pf . c zf )
    ( vec_extend [f] . c pl . c zl )
    ( vec_clear [i] . c zi ) ( vec_clear [f32] . c zf ) ( vec_clear [f] . c zl )
    // the ones to keep to the front, sleepers back to sleep
    : i n / ( vec_len [i] . c pi ) CI
    : ( Slice i ) pi ( slice_from_vec [i] . c pi )
    : ( Slice f32 ) pf ( slice_from_vec [f32] . c pf )
    : ( Slice f ) pl ( slice_from_vec [f] . c pl )
    : ~ i out 0
    = k 0
    ~ < k n {
        : ( Slice i ) w ( slice_window [i] pi * CI k CI )
        : i sa ( slice_at [i] w 0 )
        : i sb ( slice_at [i] w 1 )
        : i ba ( slice_at [i] w 3 )
        : i bb ( slice_at [i] w 4 )
        ? & == ba ( _si c sa S_BODY ) & == bb ( _si c sb S_BODY ) ( may_touch c sa sb ) {
            ? | | ( _awake c ba ) ( _awake c bb ) | ( _going c ba ) ( _going c bb ) {
                ? == out k {} { ( slice_move_record pi CI k out ) ( _move_record32 pf CF k out ) ( _move_record_f pl CL k out ) }
                = out + out 1
            } {
                ( vec_extend_range [i] . c zi . c pi * CI k CI )
                ( vec_extend_range [f32] . c zf . c pf * CF k CF )
                ( vec_extend_range [f] . c zl . c pl * CL k CL )
            }
        } { ( set_drop . c pairs . c n M_PAIRS ( pair_key sa sb ( slice_at [i] w 2 ) ) ) }
        = k + k 1
    }
    : b _i ( vec_truncate [i] . c pi * CI out )
    : b _f ( vec_truncate [f32] . c pf * CF out )
    : b _l ( vec_truncate [f] . c pl * CL out )
    // the places of shapes and bodies that went are free from now on
    = k 0
    ~ < k ( body_count c ) { ? == -2 ( _bi c k B_MOTION ) { ( _body_set c k B_MOTION -1 ) ( vec_push [i] . c free_b k ) } {} = k + k 1 }
    = k 0
    ~ < k ( shape_count c ) { ? == -2 ( _si c k S_BODY ) { ( _sset c k S_BODY -1 ) ( vec_push [i] . c free_s k ) } {} = k + k 1 }
}

// Everything the rooms of h hold moves out: they will not be used again.
@ _all_out Core c Hub h → v {
    ( __gather c h )
    ( _nset c M_BATCHES 0 )
    ( _nset c M_REDO 1 )
}

// Cuts the awake bodies into parts, halving again and again along the longer
// side, and gives every contact and joint its batch.
@ __cut Core c Hub h → v {
    ( vec_clear [i] . c awake ) ( vec_clear [i] . c kin )
    : ~ i k 0
    ~ < k ( body_count c ) {
        ( _body_set c k B_PART -1 )
        ( _body_set c k B_SLOT 0 )
        ? ( _awake c k ) { ( vec_push [i] . c awake k ) } {}
        ? == KINEMATIC ( _bi c k B_MOTION ) { ( vec_push [i] . c kin k ) ( _body_set c k B_SLOT ( vec_len [i] . c kin ) ) } {}
        = k + k 1
    }
    : i n ( vec_len [i] . c awake )
    : i nk ( vec_len [i] . c kin )
    : ~ i parts ( __least ( __parts_wanted n ) ( vec_len [( Locked Room )] . h parts ) )
    : ( Slice f ) pose ( slice_from_vec [f] . c pose )
    ~ T {
        ( _nset c M_PARTS parts )
        ( _nset c M_BATCHES 0 )
        ( vec_clear [i] . c bt ) ( vec_clear [i] . c lut ) ( vec_clear [i] . c used )
        ( vec_reserve [i] . c lut * parts parts )
        = k 0
        ~ < k * parts parts { ( vec_push [i] . c lut -1 ) = k + k 1 }
        ( more_i . c used parts )
        = k 0
        ~ < k parts { ( __batch_begin c h k k k 0 ) = k + k 1 }
        // pieces of 2^level each
        : ( Slice i ) order ( slice_from_vec [i] . c awake )
        : ~ i pieces 1
        ~ < pieces parts {
            = k 0
            ~ < k pieces {
                : i from / * k n pieces
                : i to / * + k 1 n pieces
                : i mid / * + * 2 k 1 n * 2 pieces
                ? & < from mid < mid to {
                    : ~ Box3 b ( box3_none )
                    : ~ i j from
                    ~ < j to { = b ( box3_grow b ( get3 pose * PN ( slice_at [i] order j ) ) ) = j + j 1 }
                    : V3 sz ( v3_sub . b hi . b lo )
                    ( __halve order pose from to mid ? & >= . sz x . sz y >= . sz x . sz z 0 ? >= . sz y . sz z 1 2 )
                } {}
                = k + k 1
            }
            = pieces * pieces 2
        }
        = k 0
        ~ < k parts {
            : ~ Room p ( locked_take [Room] ( vec_at [( Locked Room )] . h parts k ) )
            ( vec_clear [i] . p ids )
            : i to / * + k 1 n parts
            : ~ i j / * k n parts
            ~ < j to {
                : i id ( slice_at [i] order j )
                ( vec_push [i] . p ids id )
                ( _body_set c id B_PART k )
                ( _body_set c id B_SLOT + nk ( vec_len [i] . p ids ) )
                = j + j 1
            }
            ( locked_restore [Room] ( vec_at [( Locked Room )] . h parts k ) p )
            = k + k 1
        }
        ? ( __place_all c h ) { break } {}
        = parts / parts 2
    }
    ( _nset c M_REDO 0 )
    ( _nset c M_CUT ( _n c M_STEP ) )
    ( _nset c M_CROSS -1 )
}

// Every contact of the pool and every joint finds its batch; F: no room.
@ __place_all Core c Hub h → b {
    ? ( __place_pool c h ) {} { ^ F }
    : i nj / ( vec_len [i] . c ji ) JI
    : ~ i k 0
    ~ < k nj {
        : ( Slice i ) w ( slice_window [i] ( slice_from_vec [i] . c ji ) * JI k JI )
        = k + k 1
        ? < ( slice_at [i] w 0 ) 0 { continue } {}
        : i ba ( slice_at [i] w 1 )
        : i bb ( slice_at [i] w 2 )
        ? | ( _awake c ba ) ( _awake c bb ) {} { continue }
        : i nb ( __batch_of c h ba bb )
        ? < nb 0 { ^ F } {}
        : ~ Batch b ( locked_take [Batch] ( vec_at [( Locked Batch )] . h batches nb ) )
        : i second ( vec_at [i] . b n N_PB )
        : b cross != second ( vec_at [i] . b n N_PA )
        ( vec_push [i] . b jl - k 1 )
        ( vec_push [i] . b jl ( __place_in c ba ) ) ( vec_push [i] . b jl ( __place_in c bb ) )
        ( vec_push [i] . b jl ? & cross == second ( _bi c ba B_PART ) 1 0 )
        ( locked_restore [Batch] ( vec_at [( Locked Batch )] . h batches nb ) b )
    }
    ^ T
}

inline @ __place_in Core c i k → i { ^ ? | ( _awake c k ) == KINEMATIC ( _bi c k B_MOTION ) ( _bi c k B_SLOT ) 0 }

// Which batch each contact of the pool goes to; F: no room.
@ __place_pool Core c Hub h → b {
    : i n / ( vec_len [i] . c pi ) CI
    ( vec_clear [i] . c pb )
    : ~ i k 0
    ~ < k n {
        : i nb ( __batch_of c h ( vec_at [i] . c pi + * CI k 3 ) ( vec_at [i] . c pi + * CI k 4 ) )
        ? < nb 0 { ^ F } {}
        ( vec_push [i] . c pb nb )
        = k + k 1
    }
    ^ T
}

// The pool in the order of its batches.
@ __sort_pool Core c → v {
    : i n ( vec_len [i] . c pb )
    : i nb ( _n c M_BATCHES )
    ( vec_clear [i] . c ps ) ( more_i . c ps + nb 2 )
    ( vec_clear [i] . c po ) ( more_i . c po n )
    : ( Slice i ) ps ( slice_from_vec [i] . c ps )
    : ( Slice i ) po ( slice_from_vec [i] . c po )
    : ( Slice i ) pb ( slice_from_vec [i] . c pb )
    : ~ i k 0
    ~ < k n { : i b + 2 ( slice_at [i] pb k ) ( slice_put [i] ps b + 1 ( slice_at [i] ps b ) ) = k + k 1 }
    = k 2
    ~ < k + nb 2 { ( slice_put [i] ps k + ( slice_at [i] ps k ) ( slice_at [i] ps - k 1 ) ) = k + k 1 }
    = k 0
    ~ < k n {
        : i b + 1 ( slice_at [i] pb k )
        : i at ( slice_at [i] ps b )
        ( slice_put [i] po at k )
        ( slice_put [i] ps b + at 1 )
        = k + k 1
    }
}

@ __pool_empty Core c → v {
    ( vec_clear [i] . c pi ) ( vec_clear [f32] . c pf ) ( vec_clear [f] . c pl ) ( vec_clear [i] . c pb )
    ( __sort_pool c )
}

// ── between the phases ──

// Everyone who fell asleep with body k wakes up.
@ wake_body Core c i k → v {
    ? & == DYNAMIC ( _bi c k B_MOTION ) != 0 & ASLEEP ( _bi c k B_FLAGS ) {} { ^ }
    : ~ i x k
    ~ != 0 & ASLEEP ( _bi c x B_FLAGS ) {
        ( _body_set c x B_FLAGS & ( _bi c x B_FLAGS ) - -1 ASLEEP )
        ( vec_put [f] . c vel + * VN x 6 0.0 )
        = x ( _bi c x B_RING )
    }
    ( _nset c M_REDO 1 )
}

@ new_boxes Core c → v {
    // the trees: what never moves only when it changed, what is new in one of its own
    ? != 0 ( _n c M_STATIC ) {
        ( vec_clear [i] . c tmp )
        : ~ i k 0
        ~ < k ( shape_count c ) {
            ? == 0 ( vec_at [i] . c tof k ) { ( vec_push [i] . c tmp k ) } {}
            = k + k 1
        }
        ( tree_build ( vec_at [Tree] . c trees 0 ) . c tmp . c sb ( shape_count c ) )
        ( _nset c M_STATIC 0 )
    } {}
    : i nf ( vec_len [i] . c fresh )
    : Tree big ( vec_at [Tree] . c trees 1 )
    : i nl / + 1 ( tree_len big ) 2
    ? | > nf + 64 / nl 8 > ( tree_wear big ) 1.6 {
        ( vec_clear [i] . c tmp )
        : ~ i k 0
        ~ < k ( shape_count c ) {
            ? >= ( vec_at [i] . c tof k ) 1 { ( vec_put [i] . c tof k 1 ) ( vec_push [i] . c tmp k ) } {}
            = k + k 1
        }
        ( tree_build big . c tmp . c sb ( shape_count c ) )
        ( vec_clear [i] . c fresh )
        ( _nset c M_FRESH 1 )
        ( _nset c M_GROWN 0 )
    } ? > ( _n c M_GROWN ) + 32 / nl 4 {
        ( tree_refit big ( slice_from_vec [f] . c sb ) )
        ( _nset c M_GROWN 0 )
    } {}
    ? != 0 ( _n c M_FRESH ) {
        ( tree_build ( vec_at [Tree] . c trees 2 ) . c fresh . c sb ( shape_count c ) )
        ( _nset c M_FRESH 0 )
    } {}
}

// Shape s needs a new box.
@ _set_box Core c i s Box3 b → v {
    ( setbox ( slice_from_vec [f] . c sb ) * 6 s b )
    : i t ( vec_at [i] . c tof s )
    ? >= t 0 {
        ( tree_grow ( vec_at [Tree] . c trees t ) s b )
        ( _nset c M_GROWN + 1 ( _n c M_GROWN ) )
    } {}
    ( mark_moved c s )
}

// What stands and was put into something asleep wakes it. (What moves does so when
// it touches.)
@ __rouse Core c i a i b → v {
    : i ba ( _si c a S_BODY )
    : i bb ( _si c b S_BODY )
    : b asleep_a != 0 & ASLEEP ( _bi c ba B_FLAGS )
    : i o ? asleep_a bb ba
    ? & | asleep_a != 0 & ASLEEP ( _bi c bb B_FLAGS ) & != DYNAMIC ( _bi c o B_MOTION ) ! ( _going c o ) {} { ^ }
    : ( Slice f ) sw ( slice_from_vec [f] . c sw )
    ? ( box3_meet ( getbox sw + 7 * SWN a ) ( getbox sw + 7 * SWN b ) ) { ( wake_body c ? asleep_a ba bb ) } {}
}

// The pairs the tasks found become contacts, in the order of the tasks.
@ __take_pairs Core c Hub h i tasks → v {
    : ~ i k 0
    ~ < k tasks {
        : ~ Out o ( locked_take [Out] ( vec_at [( Locked Out )] . h outs k ) )
        : i n / ( vec_len [i] . o at ) 3
        : ~ i j 0
        ~ < j n {
            : i a ( vec_at [i] . o at * 3 j )
            : i b ( vec_at [i] . o at + * 3 j 1 )
            : i t ( vec_at [i] . o at + * 3 j 2 )
            ? ( set_put . c pairs . c n . c tmp M_PAIRS ( pair_key a b t ) ) {
                : i at ( vec_len [i] . c pi )
                ( more_i . c pi CI )
                ( more_f32 . c pf CF )
                ( vec_push [f] . c pl 0.0 ) ( vec_push [f] . c pl # f | << a 20 b )
                : ( Slice i ) w ( slice_window [i] ( slice_from_vec [i] . c pi ) at CI )
                ( slice_put [i] w 0 a ) ( slice_put [i] w 1 b ) ( slice_put [i] w 2 t )
                ( slice_put [i] w 3 ( _si c a S_BODY ) ) ( slice_put [i] w 4 ( _si c b S_BODY ) )
                ( __rouse c a b )
            } {}
            = j + j 1
        }
        ( locked_restore [Out] ( vec_at [( Locked Out )] . h outs k ) o )
        = k + k 1
    }
    ~ s . c moved { ( vec_put [i] . c mark s 0 ) }
    ( vec_clear [i] . c moved )
}

// What the batches found: contacts that ended or fell asleep, events, bodies to
// wake. T where there are any of the last.
@ __after_meet Core c Hub h → b {
    : i nb ( _n c M_BATCHES )
    : i parts ( _n c M_PARTS )
    : ~ i touch 0
    : ~ i points 0
    : ~ i cross 0
    : ~ b wakes F
    ( vec_clear [i] . c tmp )
    : ~ i k 0
    ~ < k nb {
        : ~ Batch b ( locked_take [Batch] ( vec_at [( Locked Batch )] . h batches k ) )
        ~ key . b gone { ( set_drop . c pairs . c n M_PAIRS key ) }
        ( vec_clear [i] . b gone )
        ? > ( vec_len [i] . b di ) 0 {
            ( vec_extend [i] . c zi . b di ) ( vec_extend [f32] . c zf . b df ) ( vec_extend [f] . c zl . b dl )
            ( vec_clear [i] . b di ) ( vec_clear [f32] . b df ) ( vec_clear [f] . b dl )
        } {}
        ? > ( vec_len [i] . b ev ) 0 {
            ( vec_extend [i] . c ev . b ev ) ( vec_extend [f] . c evf . b evf )
            ( vec_clear [i] . b ev ) ( vec_clear [f] . b evf )
        } {}
        ~ x . b wake { ? != 0 & ASLEEP ( _bi c x B_FLAGS ) { ( wake_body c x ) = wakes T } {} }
        = touch + touch ( vec_at [i] . b n N_TOUCH )
        = points + points ( vec_at [i] . b n N_POINTS )
        // how much there is to do, for the plan
        : i load + / ( vec_len [i] . b ki ) KI ( vec_len [i] . b jl )
        ? >= k parts { = cross + cross load } {}
        ( vec_push [i] . c tmp ? > ( vec_at [i] . b n N_HOPS ) 0 | load << 1 40 load )
        ( locked_restore [Batch] ( vec_at [( Locked Batch )] . h batches k ) b )
        = k + k 1
    }
    ( _nset c M_TOUCH touch )
    ( _nset c M_POINTS points )
    ( _nset c M_SWAPS cross )
    ? < ( _n c M_CROSS ) 0 { ( _nset c M_CROSS cross ) } {}
    ^ wakes
}

// The batches between parts by color, in chunks of enough to do. Gives the
// colors; whether anything may bounce is in the sign.
@ __make_plan Core c SolvePlan p f sub → i {
    : i nb ( _n c M_BATCHES )
    : i parts ( _n c M_PARTS )
    ( vec_clear [i] . p order ) ( vec_clear [i] . p chunk ) ( vec_clear [i] . p color )
    : ~ i hop 0
    : ~ i most 0
    : ~ i k 0
    ~ < k nb {
        ? >= ( vec_at [i] . c tmp k ) << 1 40 { = hop 1 } {}
        ? > ( vec_at [i] . c bt + * 3 k 2 ) most { = most ( vec_at [i] . c bt + * 3 k 2 ) } {}
        = k + k 1
    }
    : ~ i col 1
    ~ <= col most {
        ( vec_push [i] . p color ( vec_len [i] . p chunk ) )
        : ~ i load 1000
        = k parts
        ~ < k nb {
            : i own & ( vec_at [i] . c tmp k ) - << 1 40 1
            ? & == col ( vec_at [i] . c bt + * 3 k 2 ) > own 0 {
                ? >= load 40 { ( vec_push [i] . p chunk ( vec_len [i] . p order ) ) = load 0 } {}
                ( vec_push [i] . p order k )
                = load + load own
            } {}
            = k + k 1
        }
        = col + col 1
    }
    ( vec_push [i] . p color ( vec_len [i] . p chunk ) )
    ( vec_push [i] . p chunk ( vec_len [i] . p order ) )
    : ( Slice f ) num ( slice_window [f] ( slice_from_vec [f] . p num ) 0 16 )
    : Soft js @ Soft { / 0.2 sub 1.0 0.0 }
    ( slice_put [f] num 0 sub )
    ( slice_put [f] num 1 . js rate ) ( slice_put [f] num 2 . js mass ) ( slice_put [f] num 3 . js keep )
    ( slice_put [f] num 4 ( _par c P_PUSH ) ) ( slice_put [f] num 5 ( _par c P_BOUNCE ) ) ( slice_put [f] num 6 ( _par c P_FAST ) )
    // small worlds are cheap enough to be solved more thoroughly
    : i asked # i ( _par c P_ROUNDS )
    : i points ( _n c M_POINTS )
    ( slice_put [f] num 7 # f ? >= asked 0 asked ? < points 6000 2 ? < points 24000 1 0 )
    ^ ? > hop 0 - -1 most most
}

// The step's result goes into the world.
@ __take_result Core c Hub h f dt → v {
    : i parts ( _n c M_PARTS )
    : i nk ( vec_len [i] . c kin )
    ( vec_clear [i] . c quick ) ( vec_clear [f] . c was )
    : ( Slice f ) pose ( slice_from_vec [f] . c pose )
    : ( Slice f ) vel ( slice_from_vec [f] . c vel )
    : ( Slice f ) spin ( slice_from_vec [f] . c spin )
    : ( Slice f ) force ( slice_from_vec [f] . c force )
    : ~ i k 0
    ~ < k parts {
        : ~ Room p ( locked_take [Room] ( vec_at [( Locked Room )] . h parts k ) )
        // (where the fast ones were, before that is written over)
        ~ x . p fast {
            : ( Slice f ) o ( slice_window [f] pose * PN x PN )
            ( vec_push [i] . c quick x )
            : ~ i j 0
            ~ < j 7 { ( vec_push [f] . c was ( slice_at [f] o j ) ) = j + j 1 }
        }
        : ( Slice f ) out ( slice_from_vec [f] . p out )
        : i n ( vec_len [i] . p ids )
        : ~ i j ? == k 0 1 + nk 1
        ~ <= j + nk n {
            : b mine > j nk
            : i id ? mine ( vec_at [i] . p ids - - j nk 1 ) ( vec_at [i] . c kin - j 1 )
            : ( Slice f ) o ( slice_window [f] out * RS j RS )
            ? | ! mine ( _awake c id ) {
                : ( Slice f ) q ( slice_window [f] pose * PN id PN )
                ( set3 q 0 ( get3 o 0 ) ) ( set4 q 3 ( get4 o 3 ) )
                ? mine {
                    : ( Slice f ) v ( slice_window [f] vel * VN id VN )
                    ( set3 v 0 ( get3 o 7 ) ) ( set3 v 3 ( get3 o 10 ) )
                    ( slice_put [f] v 6 ( slice_at [f] o 13 ) )
                    ( set6 spin * 6 id ( get6 o 14 ) )
                    ( setbox force * 6 id @ Box3 { ( v3_zero ) ( v3_zero ) } )
                } {}
            } {}
            = j + j 1
        }
        = j 0
        : ( Slice f ) wb ( slice_from_vec [f] . p wbox )
        : ( Slice f ) sw ( slice_from_vec [f] . c sw )
        : ( Slice f ) ps ( slice_from_vec [f] . p shapes )
        ~ < j ( vec_len [i] . p sid ) {
            : i _n ( slice_copy [f] ( slice_window [f] sw * SWN ( vec_at [i] . p sid j ) SWN ) ( slice_window [f] ps * SWN j SWN ) )
            = j + j 1
        }
        = j 0
        ~ < j ( vec_len [i] . p wide ) { ( _set_box c ( vec_at [i] . p wide j ) ( getbox wb * 6 j ) ) = j + j 1 }
        ( locked_restore [Room] ( vec_at [( Locked Room )] . h parts k ) p )
        = k + k 1
    }
}

@ __take_sweeps Core c Hub h i tasks → v {
    : ~ i at 0
    : ~ i k 0
    ~ < k tasks {
        : ~ Out o ( locked_take [Out] ( vec_at [( Locked Out )] . h outs k ) )
        : i n / ( vec_len [f] . o num ) 7
        : ~ i j 0
        ~ < j n {
            : ( Slice f ) got ( slice_window [f] ( slice_from_vec [f] . o num ) * 7 j 7 )
            = j + j 1
            ? | < ( slice_at [f] got 0 ) 1.0 > ( v3_dot ( get3 got 4 ) ( get3 got 4 ) ) 0.0 {
                : i id ( vec_at [i] . c quick at )
                : ( Slice f ) w ( slice_window [f] ( slice_from_vec [f] . c was ) * 7 at 7 )
                : ( Slice f ) q ( slice_window [f] ( slice_from_vec [f] . c pose ) * PN id PN )
                : Quat end ( get4 q 3 )
                : Placing at_t ( swept_to @ Placing { ( get3 w 0 ) ( get4 w 3 ) } @ Placing { ( get3 q 0 ) end } @ Swept { ( slice_at [f] got 0 ) ( get3 got 1 ) ( get3 got 4 ) } )
                : Quat now . at_t q
                ( set3 q 0 . at_t p ) ( set4 q 3 now )
                // it spins about the same axis of its own: with the energy it had
                : i vw + 3 * VN id
                ( set3 ( slice_from_vec [f] . c vel ) vw ( quat_turned now ( quat_turned ( quat_conj end ) ( get3 ( slice_from_vec [f] . c vel ) vw ) ) ) )
                ( set6 ( slice_from_vec [f] . c spin ) * 6 id ( sym_turned ( get6 ( slice_window [f] ( slice_from_vec [f] . c prop ) * QN id QN ) Q_IINV ) ( rot_of ( get4 q 3 ) ) ) )
                : V3 v ( get3 ( slice_from_vec [f] . c vel ) * VN id )
                : ~ i s ( _bi c id B_SHAPE )
                ~ >= s 0 {
                    : Box3 b ( place_shape c s ( get3 q 0 ) ( get4 q 3 ) )
                    // where it will look next is from here
                    ( _set_box c s ( wide_box b ( v3_scale v ( _par c P_DT ) ) ( _sn c s N_INNER ) ) )
                    = s ( _si c s S_NEXT )
                }
            } {}
            = at + at 1
        }
        ( locked_restore [Out] ( vec_at [( Locked Out )] . h outs k ) o )
        = k + k 1
    }
}

// ── islands and sleep ──

@ __root_of ( Slice i ) root i k → i {
    : ~ i x k
    ~ != x ( slice_at [i] root x ) {
        ( slice_put [i] root x ( slice_at [i] root ( slice_at [i] root x ) ) )
        = x ( slice_at [i] root x )
    }
    ^ x
}

@ __tie ( Slice i ) root i a i b → v {
    : i x ( __root_of root a )
    : i y ( __root_of root b )
    ? < x y { ( slice_put [i] root y x ) } { ( slice_put [i] root x y ) }
}

// Groups of bodies that hold each other up fall asleep when all of them have
// been still for long enough.
@ __fall_asleep Core c Hub h → v {
    : f long ( _par c P_SLEEPT )
    ? > long 0.0 {} { ^ }
    : ~ b any F
    ~ x . c awake { ? >= ( vec_at [f] . c vel + * VN x 6 ) long { = any T break } {} }
    ? any {} { ^ }
    : i n ( body_count c )
    ( vec_clear [i] . c root ) ( more_i . c root * 2 n )
    ( vec_clear [f] . c still ) ( more_f . c still n )
    : ( Slice i ) root ( slice_window [i] ( slice_from_vec [i] . c root ) 0 n )
    : ( Slice i ) last ( slice_window [i] ( slice_from_vec [i] . c root ) n n )
    : ( Slice f ) still ( slice_from_vec [f] . c still )
    : ~ i k 0
    ~ < k n { ( slice_put [i] root k k ) ( slice_put [i] last k -1 ) = k + k 1 }
    ~ x . c awake { ( slice_put [f] still x ( vec_at [f] . c vel + * VN x 6 ) ) }
    = k 0
    ~ < k ( _n c M_BATCHES ) {
        : ~ Batch b ( locked_take [Batch] ( vec_at [( Locked Batch )] . h batches k ) )
        : ( Slice i ) all ( slice_from_vec [i] . b ci )
        : i m / ( slice_len [i] all ) CI
        : ~ i j 0
        ~ < j m {
            : ( Slice i ) w ( slice_window [i] all * CI j CI )
            ? & > ( slice_at [i] w 6 ) 0 == 0 & SENSOR | ( _si c ( slice_at [i] w 0 ) S_FLAGS ) ( _si c ( slice_at [i] w 1 ) S_FLAGS ) { ( __tie_bodies c root still ( slice_at [i] w 3 ) ( slice_at [i] w 4 ) ) } {}
            = j + j 1
        }
        ( locked_restore [Batch] ( vec_at [( Locked Batch )] . h batches k ) b )
        = k + k 1
    }
    = k 0
    ~ < k / ( vec_len [i] . c ji ) JI {
        : ( Slice i ) w ( slice_window [i] ( slice_from_vec [i] . c ji ) * JI k JI )
        ? >= ( slice_at [i] w 0 ) 0 { ( __tie_bodies c root still ( slice_at [i] w 1 ) ( slice_at [i] w 2 ) ) } {}
        = k + k 1
    }
    // the shortest rest of each group
    ~ x . c awake {
        : i r ( __root_of root x )
        ( slice_put [f] still r ( f_min ( slice_at [f] still r ) ( slice_at [f] still x ) ) )
    }
    : ~ b slept F
    = k 0
    ~ < k ( vec_len [i] . c awake ) {
        : i x ( vec_at [i] . c awake k )
        = k + k 1
        : i r ( __root_of root x )
        ? >= ( slice_at [f] still r ) long {
            ( _body_set c x B_FLAGS | ASLEEP ( _bi c x B_FLAGS ) )
            : ( Slice f ) v ( slice_window [f] ( slice_from_vec [f] . c vel ) * VN x VN )
            ( set3 v 0 ( v3_zero ) ) ( set3 v 3 ( v3_zero ) )
            // a ring of all in the group
            : i l ( slice_at [i] last r )
            ? < l 0 { ( _body_set c x B_RING x ) } {
                ( _body_set c x B_RING ( _bi c l B_RING ) )
                ( _body_set c l B_RING x )
            }
            ( slice_put [i] last r x )
            = slept T
        } {}
    }
    ? slept { ( _nset c M_REDO 1 ) } {}
}

@ __tie_bodies Core c ( Slice i ) root ( Slice f ) still i a i b → v {
    : b wa ( _awake c a )
    : b wb ( _awake c b )
    ? & wa wb { ( __tie root a b ) } {
        // on something that is on its way nobody sleeps
        ? & wa ( _going c b ) { ( slice_put [f] still a 0.0 ) } {}
        ? & wb ( _going c a ) { ( slice_put [f] still b 0.0 ) } {}
    }
}

// ── the step ──

@ __begin Core c Hub h f dt f sub → v {
    ( _nset c M_STEP + 1 ( _n c M_STEP ) )
    ( vec_clear [i] . c ev ) ( vec_clear [f] . c evf )
    ( vec_put [f] . c par P_DT dt )
    ( vec_put [f] . c par P_RATE ( f_min 10.0 / 0.2 sub ) )
    : ~ i k 0
    ~ < k ( vec_len [i] . c wake ) {
        : i x ( vec_at [i] . c wake k )
        ? >= ( _bi c x B_MOTION ) 0 { ( wake_body c x ) } {}
        = k + k 1
    }
    ( vec_clear [i] . c wake )
    ( new_boxes c )
}

// Whether the parts no longer fit how the bodies lie.
@ __cut_is_old Core c → b {
    : i was ( _n c M_CROSS )
    ? <= was 0 { ^ & == was 0 > ( _n c M_SWAPS ) 200 } {}
    ^ & > - ( _n c M_STEP ) ( _n c M_CUT ) 12 > ( _n c M_SWAPS ) + 64 / * was 3 2
}

@ step_parts_needed ( RwLocked Core ) core → i {
    : ( RGuard Core ) g ( rw_read [Core] core )
    : Core c ( rguard_get [Core] g )
    ^ ( __parts_wanted ( _n c M_BODIES ) )
}

@ step_run Hub h f dt i subs Work w → v {
    : f sub / dt # f subs
    : ~ i tasks 0
    {
        : ( WGuard Core ) g ( rw_write [Core] . h core )
        : Core c ( wguard_get [Core] g )
        ( __begin c h dt sub )
        = tasks ( __chunks c ( vec_len [i] . c moved ) 16 )
    }
    ( _phase h T_PAIRS 0 tasks w )
    : ~ i batches 0
    : ~ i parts 0
    : ~ i colors 0
    {
        : ( WGuard Core ) g ( rw_write [Core] . h core )
        : Core c ( wguard_get [Core] g )
        ( __take_pairs c h tasks )
        ? | != 0 ( _n c M_REDO ) ( __cut_is_old c ) { ( __gather c h ) ( __cut c h ) } {
            ? ( __place_pool c h ) {} { ( __gather c h ) ( __cut c h ) }
        }
        ( __sort_pool c )
        = parts ( _n c M_PARTS )
        = batches ( _n c M_BATCHES )
    }
    : ~ b again T
    ~ again {
        ( _phase h T_MEET 0 + parts batches w )
        : ( WGuard Core ) g ( rw_write [Core] . h core )
        : Core c ( wguard_get [Core] g )
        ( __pool_empty c )
        = again ( __after_meet c h )
        ? again {
            // someone woke up: everything once more with them
            ( __gather c h )
            ( __cut c h )
            ( __sort_pool c )
            = parts ( _n c M_PARTS )
            = batches ( _n c M_BATCHES )
        } {
            : ( WGuard SolvePlan ) pg ( rw_write [SolvePlan] . h plan )
            = colors ( __make_plan c ( wguard_get [SolvePlan] pg ) sub )
        }
    }
    : b hops < colors 0
    ? hops { = colors - -1 colors } {}
    ( __all_colors h T_WARM parts colors w )
    : ~ i k 0
    ~ < k subs {
        ( __all_colors h T_SOLVE parts colors w )
        ( __all_colors h T_RELAX parts colors w )
        = k + k 1
    }
    ? hops { ( __all_colors h T_BOUNCE parts colors w ) } {}
    ( _phase h T_SAVE 0 + parts batches w )
    {
        : ( WGuard Core ) g ( rw_write [Core] . h core )
        : Core c ( wguard_get [Core] g )
        ( __take_result c h dt )
        = tasks ( __chunks c ( vec_len [i] . c quick ) 2 )
    }
    ( _phase h T_SWEEP 0 tasks w )
    : ( WGuard Core ) g ( rw_write [Core] . h core )
    : Core c ( wguard_get [Core] g )
    ( __take_sweeps c h tasks )
    ? == 0 & 7 ( _n c M_STEP ) { ( __fall_asleep c h ) } {}
}

// How many tasks a list of n is, and how much each takes.
@ __chunks Core c i n i least → i {
    : ~ i size / + n - OUTS 1 OUTS
    ? < size least { = size least } {}
    ( _nset c M_CHUNK size )
    ^ / + n - size 1 size
}

// A round over all batches: those within parts, then color after color.
@ __all_colors Hub h i kind i parts i colors Work w → v {
    ( _phase h kind 0 parts w )
    : ~ i k 1
    ~ <= k colors {
        : ~ i tasks 0
        {
            : ( RGuard SolvePlan ) g ( rw_read [SolvePlan] . h plan )
            : SolvePlan p ( rguard_get [SolvePlan] g )
            = tasks - ( vec_at [i] . p color k ) ( vec_at [i] . p color - k 1 )
        }
        ( _phase h kind k tasks w )
        = k + k 1
    }
}
