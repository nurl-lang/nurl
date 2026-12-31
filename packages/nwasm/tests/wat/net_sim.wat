;; A thread that is in a call on a socket (tests/net_sim.nu): what others can do
;; meanwhile, and what ends the call. Word 0: 1 once the thread is about to make
;; its call, 2 when the call is over; word 12: what a UDP receive gave.
(module
 (import "wasi" "thread-spawn" (func $spawn (param i32) (result i32)))
 (import "wasi_snapshot_preview1" "clock_time_get" (func $clock (param i32 i64 i32) (result i32)))
 (import "nurl_net" "tcp_listen" (func $listen (param i32 i64 i64) (result i32)))
 (import "nurl_net" "tcp_accept" (func $accept (param i32) (result i32)))
 (import "nurl_net" "tcp_connect" (func $connect (param i32 i64) (result i32)))
 (import "nurl_net" "tcp_local_addr" (func $local (param i32 i32 i64) (result i64)))
 (import "nurl_net" "tcp_read" (func $read (param i32 i32 i64) (result i64)))
 (import "nurl_net" "tcp_wait_io" (func $wait_io (param i32 i64 i64) (result i64)))
 (import "nurl_net" "udp_bind" (func $bind (param i32 i64) (result i32)))
 (import "nurl_net" "udp_connect" (func $udp_connect (param i32 i32 i64) (result i64)))
 (import "nurl_net" "udp_recv" (func $udp_recv (param i32 i32 i64) (result i64)))
 (import "nurl_net" "udp_err_kind" (func $udp_err (param i32) (result i64)))
 (memory (export "memory") 1 1 shared)
 (data (i32.const 16) "127.0.0.1\00slow.test\00late.test\00")
 (global $sp (export "__stack_pointer") (mut i32) (i32.const 1000))
 ;; word 4: which call, word 8: the handle
 (func (export "wasi_thread_start") (param i32 i32) (local $k i32) (local $h i32)
   (local.set $k (i32.load (i32.const 4))) (local.set $h (i32.load (i32.const 8)))
   (i32.atomic.store (i32.const 0) (i32.const 1))
   (drop (memory.atomic.notify (i32.const 0) (i32.const 1)))
   (if (i32.eq (local.get $k) (i32.const 1)) (then (drop (call $accept (local.get $h)))))
   (if (i32.eq (local.get $k) (i32.const 2)) (then (drop (call $wait_io (local.get $h) (i64.const 1) (i64.const -1)))))
   (if (i32.eq (local.get $k) (i32.const 3)) (then (drop (call $read (local.get $h) (i32.const 4096) (i64.const 1)))))
   (if (i32.eq (local.get $k) (i32.const 4)) (then (drop (call $udp_connect (local.get $h) (i32.const 26) (i64.const 9)))))
   (if (i32.eq (local.get $k) (i32.const 5)) (then
     (i32.store (i32.const 12) (i32.wrap_i64 (call $udp_recv (local.get $h) (i32.const 4096) (i64.const 1))))))
   (if (i32.eq (local.get $k) (i32.const 6)) (then
     (drop (call $udp_recv (call $bind (i32.const 36) (i64.const 0)) (i32.const 4096) (i64.const 1)))))
   (i32.atomic.store (i32.const 0) (i32.const 2)))
 (func $nap (param $ns i64) (drop (memory.atomic.wait32 (i32.const 2048) (i32.const 0) (local.get $ns))))
 (func $begin (param $k i32) (param $h i32) (result i32)
   (i32.store (i32.const 4) (local.get $k)) (i32.store (i32.const 8) (local.get $h)) (i32.store (i32.const 1032) (i32.const 5000))
   (if (i32.lt_s (call $spawn (i32.const 1024)) (i32.const 0)) (then (return (i32.const -1))))
   (drop (memory.atomic.wait32 (i32.const 0) (i32.const 0) (i64.const 20000000000)))
   (call $nap (i64.const 200000000)) ;; it is in the call by now
   (i32.atomic.load (i32.const 0)))
 (func $server (result i32) (call $listen (i32.const 16) (i64.const 0) (i64.const 4)))
 (func $port (param $h i32) (result i64) (local $at i32) (local $n i32) (local $p i64)
   (local.set $n (i32.wrap_i64 (call $local (local.get $h) (i32.const 3000) (i64.const 64))))
   (loop $l
     (if (i32.eq (i32.load8_u (i32.add (i32.const 3000) (local.get $at))) (i32.const 58)) (then (local.set $p (i64.const 0)))
       (else (local.set $p (i64.add (i64.mul (local.get $p) (i64.const 10)) (i64.sub (i64.load8_u (i32.add (i32.const 3000) (local.get $at))) (i64.const 48))))))
     (br_if $l (i32.lt_u (local.tee $at (i32.add (local.get $at) (i32.const 1))) (local.get $n))))
   (local.get $p))
 (func (export "accept") (result i32) (call $begin (i32.const 1) (call $server)))
 (func (export "wait_io") (result i32) (call $begin (i32.const 2) (call $server)))
 (func (export "read") (result i32) (call $begin (i32.const 3) (call $connect (i32.const 16) (call $port (call $server)))))
 (func (export "udp_recv") (result i32) (call $begin (i32.const 5) (call $bind (i32.const 16) (i64.const 0))))
 ;; the program ends while the thread opens a socket, which it then waits on
 (func (export "opened_late") (result i32) (drop (call $begin (i32.const 6) (i32.const 0))) (unreachable))
 (func (export "got") (result i64) (i64.load32_s (i32.const 12)))
 ;; 2 when the thread's call has ended, waited for `turns` times 10 ms at most
 (func (export "over") (result i32) (local $turns i32)
   (loop $l
     (if (i32.eq (i32.atomic.load (i32.const 0)) (i32.const 2)) (then (return (i32.const 2))))
     (call $nap (i64.const 10000000))
     (br_if $l (i32.lt_u (local.tee $turns (i32.add (local.get $turns) (i32.const 1))) (i32.const 1000))))
   (i32.atomic.load (i32.const 0)))
 ;; while one socket waits for the name server, another is used: 1 while the
 ;; thread is still in its call
 (func (export "names") (result i32) (local $other i32)
   (local.set $other (call $bind (i32.const 16) (i64.const 0)))
   (if (i32.ne (call $begin (i32.const 4) (call $bind (i32.const 16) (i64.const 0))) (i32.const 1)) (then (return (i32.const -1))))
   (drop (call $udp_connect (local.get $other) (i32.const 16) (i64.const 9)))
   (drop (call $udp_err (local.get $other)))
   (i32.atomic.load (i32.const 0)))
)
