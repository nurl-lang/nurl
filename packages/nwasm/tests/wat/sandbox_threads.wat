;; Threads that outlive what started them, and a table each has for itself
;; (tests/sandbox_test.nu). Word 0: threads that have finished, word 4: spawns
;; that were refused.
(module
 (import "wasi" "thread-spawn" (func $spawn (param i32) (result i32)))
 (import "nurl_net" "udp_bind" (func $udp_bind (param i32 i64) (result i32)))
 (import "nurl_net" "udp_send" (func $udp_send (param i32 i32 i64) (result i64)))
 (import "nurl_net" "udp_err_kind" (func $udp_err (param i32) (result i64)))
 (import "wasi_snapshot_preview1" "fd_write" (func $write (param i32 i32 i32 i32) (result i32)))
 (import "wasi_snapshot_preview1" "path_open" (func $open (param i32 i32 i32 i32 i32 i64 i64 i32 i32) (result i32)))
 (memory (export "memory") 1 4 shared)
 (data (i32.const 24) "done")
 (table $t 4 100000 funcref)
 (elem (i32.const 0) $one $two)
 (elem declare func $two)
 (global $sp (export "__stack_pointer") (mut i32) (i32.const 1000))
 (func $one (result i32) (i32.const 1))
 (func $two (result i32) (i32.const 2))
 (func $done (drop (i32.atomic.rmw.add (i32.const 0) (i32.const 1)))
             (drop (memory.atomic.notify (i32.const 0) (i32.const 100))))
 ;; until n threads have finished, for a minute at most: a trap says it did not come
 (func $wait (param $n i32) (local $turns i32)
   (block $out (loop $l
     (br_if $out (i32.ge_u (i32.atomic.load (i32.const 0)) (local.get $n)))
     (if (i32.or (i32.atomic.load (i32.const 4)) (i32.gt_u (local.get $turns) (i32.const 60000))) (then (unreachable)))
     (local.set $turns (i32.add (local.get $turns) (i32.const 1)))
     (drop (memory.atomic.wait32 (i32.const 0) (i32.atomic.load (i32.const 0)) (i64.const 1000000)))
     (br $l))))
 (func $spawned (param $at i32)
   (if (i32.lt_s (call $spawn (local.get $at)) (i32.const 0)) (then (drop (i32.atomic.rmw.add (i32.const 4) (i32.const 1))))))
 ;; Word arg of the start block: how many more generations to start; -1:
 ;; change the table; -2: grow the memory by a page.
 (func (export "wasi_thread_start") (param $tid i32) (param $arg i32) (local $k i32)
   (local.set $k (i32.load (local.get $arg)))
   (if (i32.eq (local.get $k) (i32.const -1)) (then
     (table.set (i32.const 0) (ref.func $two))
     (loop $g (br_if $g (i32.ne (table.grow (ref.null func) (i32.const 64)) (i32.const -1))))))
   (if (i32.eq (local.get $k) (i32.const -2)) (then (drop (memory.grow (i32.const 1)))))
   (if (i32.gt_s (local.get $k) (i32.const 0)) (then
     (i32.store (i32.add (local.get $arg) (i32.const 16)) (i32.sub (local.get $k) (i32.const 1)))
     (i32.store (i32.add (local.get $arg) (i32.const 24)) (i32.const 5000))
     (call $spawned (i32.add (local.get $arg) (i32.const 16)))))
   (call $done)
   (if (i32.and (i32.eqz (local.get $k)) (i32.gt_u (local.get $arg) (i32.const 256))) (then
     ;; those before it end in their own time
     (call $wait (i32.const 41))
     (i32.store8 (i32.const 32) (i32.add (i32.const 48) (i32.div_u (i32.atomic.load (i32.const 0)) (i32.const 10))))
     (i32.store8 (i32.const 33) (i32.add (i32.const 48) (i32.rem_u (i32.atomic.load (i32.const 0)) (i32.const 10))))
     (i32.store (i32.const 40) (i32.const 32)) (i32.store (i32.const 44) (i32.const 2))
     (if (call $open (i32.const 3) (i32.const 0) (i32.const 24) (i32.const 4) (i32.const 9) (i64.const 64) (i64.const 0) (i32.const 0) (i32.const 52)) (then (unreachable)))
     (drop (call $write (i32.load (i32.const 52)) (i32.const 40) (i32.const 1) (i32.const 48))))))
 (func $start (param $at i32) (param $k i32)
   (i32.store (local.get $at) (local.get $k))
   (i32.store offset=8 (local.get $at) (i32.const 4000))
   (call $spawned (local.get $at)))
 ;; two threads change their tables while this one calls through its own
 (func (export "tables") (result i32) (local $s i32) (local $i i32)
   (call $start (i32.const 256) (i32.const -1))
   (call $start (i32.const 512) (i32.const -1))
   (loop $l
     (local.set $s (i32.add (local.get $s) (call_indirect (result i32) (i32.const 0))))
     (br_if $l (i32.lt_u (local.tee $i (i32.add (local.get $i) (i32.const 1))) (i32.const 10000))))
   (call $wait (i32.const 2))
   (i32.add (local.get $s) (table.size)))
 ;; a page another thread added is this one's too, for every kind of access
 (func (export "grown") (result i32) (local $at i32)
   (call $start (i32.const 256) (i32.const -2))
   (call $wait (i32.const 1))
   (i64.store offset=65536 (i32.const 8) (i64.const 7))
   (memory.fill (i32.const 65600) (i32.const 1) (i32.const 64))
   (i32.add (i32.mul (memory.size) (i32.const 1000))
     (i32.add (i32.load offset=65536 (i32.const 8)) (i32.load8_u (i32.const 65663)))))
 ;; The first thread starts a second and so on, and nobody waits for them. The
 ;; last one writes how many have finished to the file `done`, which the test
 ;; reads when the instance is gone. The result: spawns refused so far.
 (func (export "chain") (result i32) (call $start (i32.const 256) (i32.const 40)) (i32.atomic.load (i32.const 4)))
 ;; -1, and no error on the socket: the host was not asked
 (func (export "span") (result i64) (local $h i32)
   (i32.store (i32.const 128) (i32.const 0x302e30))
   (local.set $h (call $udp_bind (i32.const 128) (i64.const 0)))
   (i64.add (i64.mul (i64.const 100) (call $udp_send (local.get $h) (i32.const 1) (i64.const 0x7fffffffffffffff)))
            (call $udp_err (local.get $h))))
)
