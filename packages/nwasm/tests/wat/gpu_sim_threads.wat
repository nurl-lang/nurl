;; Two threads release the same modules at once (tests/gpu_sim.nu): each is
;; released once. Word 0: threads that have finished, word 4: how many
;; releases were answered with 0, word 8: threads that are ready.
(module
 (import "wasi" "thread-spawn" (func $spawn (param i32) (result i32)))
 (import "env" "cuModuleLoadData" (func $load (param i32 i32) (result i32)))
 (import "env" "cuModuleUnload" (func $unload (param i64) (result i32)))
 (memory (export "memory") 2 2 shared)
 (data (i32.const 64) "ptx\00")
 (global $sp (export "__stack_pointer") (mut i32) (i32.const 1000))
 (func $release (local $k i32)
   (drop (i32.atomic.rmw.add (i32.const 8) (i32.const 1)))
   (loop $l (br_if $l (i32.lt_u (i32.atomic.load (i32.const 8)) (i32.const 2))))
   (loop $l
     (if (i32.eqz (call $unload (i64.load (i32.add (i32.const 8192) (i32.mul (local.get $k) (i32.const 8))))))
       (then (drop (i32.atomic.rmw.add (i32.const 4) (i32.const 1)))))
     (br_if $l (i32.lt_u (local.tee $k (i32.add (local.get $k) (i32.const 1))) (i32.const 1000)))))
 (func (export "wasi_thread_start") (param i32 i32)
   (call $release)
   (drop (i32.atomic.rmw.add (i32.const 0) (i32.const 1)))
   (drop (memory.atomic.notify (i32.const 0) (i32.const 1))))
 (func (export "run") (result i32) (local $k i32)
   (loop $l
     (drop (call $load (i32.add (i32.const 8192) (i32.mul (local.get $k) (i32.const 8))) (i32.const 64)))
     (br_if $l (i32.lt_u (local.tee $k (i32.add (local.get $k) (i32.const 1))) (i32.const 1000))))
   (i32.store (i32.const 136) (i32.const 1000))
   (if (i32.lt_s (call $spawn (i32.const 128)) (i32.const 0)) (then (return (i32.const -1))))
   (call $release)
   (if (i32.eqz (i32.atomic.load (i32.const 0)))
     (then (drop (memory.atomic.wait32 (i32.const 0) (i32.const 0) (i64.const 60000000000)))))
   (if (i32.eqz (i32.atomic.load (i32.const 0))) (then (return (i32.const -2))))
   (i32.atomic.load (i32.const 4)))
)
