;; Every thread is an instance, and the start function is part of making one
;; (tests/sandbox_test.nu). It fills the table, which is each instance's own, and
;; counts itself in word 0 of the memory, which is not.
(module
 (import "wasi" "thread-spawn" (func $spawn (param i32) (result i32)))
 (memory (export "memory") 1 1 shared)
 (table 1 funcref)
 (elem declare func $seven)
 (global $sp (export "__stack_pointer") (mut i32) (i32.const 1000))
 (func $seven (result i32) (i32.const 7))
 ;; word 8: the instance this start is to trap in, 0 for none
 (func $start (local $n i32)
   (local.set $n (i32.add (i32.atomic.rmw.add (i32.const 0) (i32.const 1)) (i32.const 1)))
   (if (i32.eq (local.get $n) (i32.load (i32.const 8))) (then (unreachable)))
   ;; it has the stack of the thread it runs on, and leaves it as it likes
   (i32.atomic.store (i32.const 12) (global.get $sp))
   (global.set $sp (i32.const 5))
   (table.set (i32.const 0) (ref.func $seven)))
 (start $start)
 (func (export "wasi_thread_start") (param i32 i32)
   (i32.atomic.store (i32.const 16) (global.get $sp))
   (drop (i32.atomic.rmw.add (i32.const 4) (call_indirect (result i32) (i32.const 0))))
   (drop (memory.atomic.notify (i32.const 4) (i32.const 1))))
 (func $thread (param $ns i64) (result i32)
   (i32.store (i32.const 40) (i32.const 4000))
   (if (i32.lt_s (call $spawn (i32.const 32)) (i32.const 0)) (then (return (i32.const -1))))
   (if (i32.eqz (i32.atomic.load (i32.const 4)))
     (then (drop (memory.atomic.wait32 (i32.const 4) (i32.const 0) (local.get $ns)))))
   ;; how many starts, what the thread got from its table
   (i32.add (i32.mul (i32.const 100) (i32.atomic.load (i32.const 0))) (i32.atomic.load (i32.const 4))))
 (func (export "table") (result i32) (call $thread (i64.const 20000000000)))
 (func (export "stack") (result i32) (drop (call $thread (i64.const 20000000000)))
   (i32.add (i32.eq (i32.load (i32.const 12)) (i32.const 4000)) (i32.eq (i32.load (i32.const 16)) (i32.const 4000))))
 ;; the thread's instance is never made: that is a trap on a thread, which ends
 ;; the program, and the thread's function does not run
 (func (export "trap") (result i32) (i32.store (i32.const 8) (i32.const 2)) (call $thread (i64.const -1)))
 (func (export "ran") (result i32) (i32.atomic.load (i32.const 4)))
)
