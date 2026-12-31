;; What ends a program with threads (tests/sandbox_test.nu). One thread sleeps
;; for ever, one computes in a loop and one in a recursion with none, while
;; another ends it, or while _start returns.
(module
 (import "wasi" "thread-spawn" (func $spawn (param i32) (result i32)))
 (import "wasi_snapshot_preview1" "proc_exit" (func $exit (param i32)))
 (memory (export "memory") 1 1 shared)
 (global $sp (export "__stack_pointer") (mut i32) (i32.const 1000))
 (func $fib (export "fib") (param $n i32) (result i32)
   (if (result i32) (i32.lt_u (local.get $n) (i32.const 2)) (then (local.get $n))
     (else (i32.add (call $fib (i32.sub (local.get $n) (i32.const 1))) (call $fib (i32.sub (local.get $n) (i32.const 2)))))))
 (func $sleep (param $ns i64) (drop (memory.atomic.wait32 (i32.const 0) (i32.const 0) (local.get $ns))))
 ;; word 0 of the start block: what the thread does
 (func (export "wasi_thread_start") (param $tid i32) (param $arg i32) (local $k i32)
   (local.set $k (i32.load (local.get $arg)))
   (if (i32.eqz (local.get $k)) (then (call $sleep (i64.const -1))))
   (if (i32.eq (local.get $k) (i32.const 1)) (then (loop $l (br $l))))
   (if (i32.eq (local.get $k) (i32.const 2)) (then (drop (call $fib (i32.const 60)))))
   (call $sleep (i64.const 20000000))
   (if (i32.eq (local.get $k) (i32.const 3)) (then (unreachable)))
   (call $exit (i32.const 7)))
 (func $start (param $at i32) (param $k i32)
   (i32.store (local.get $at) (local.get $k))
   (i32.store offset=8 (local.get $at) (i32.const 4000))
   (if (i32.lt_s (call $spawn (local.get $at)) (i32.const 0)) (then (unreachable))))
 (func $busy
   (call $start (i32.const 256) (i32.const 0))
   (call $start (i32.const 272) (i32.const 1))
   (call $start (i32.const 288) (i32.const 2)))
 (func (export "trap") (call $busy) (call $start (i32.const 304) (i32.const 3)) (call $sleep (i64.const -1)))
 (func (export "exit") (call $busy) (call $start (i32.const 304) (i32.const 4)) (loop $l (br $l)))
 (func (export "_start") (call $busy))
 (func (export "alone") (result i32) (i32.const 5))
)
