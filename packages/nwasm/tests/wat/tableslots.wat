;; Calls through a table slot that something writes between them: each call
;; must reach what the slot holds then. One digit a call, as i64.
(module
  (type $t (func (param i32) (result i32)))
  (table 6 9 funcref)
  (global $h (mut i64) (i64.const 0))
  (elem (i32.const 0) $a $a $b $c $d)
  (elem $seg func $c $b $a)
  (func $a (type $t) (i32.add (local.get 0) (i32.const 1)))
  (func $b (type $t) (i32.add (local.get 0) (i32.const 2)))
  (func $c (type $t) (i32.add (local.get 0) (i32.const 3)))
  (func $d (param i64) (result i32) (i32.const 9))
  (func $call (param $slot i32)
    (global.set $h (i64.add (i64.mul (global.get $h) (i64.const 10))
      (i64.extend_i32_s (call_indirect (type $t) (i32.const 0) (local.get $slot))))))
  (func $twice (param $slot i32) (call $call (local.get $slot)) (call $call (local.get $slot)) (call $call (local.get $slot)))
  (func (export "writes") (result i64)
    (call $twice (i32.const 0))                                          ;; 111
    (table.set (i32.const 0) (ref.func $b)) (call $twice (i32.const 0))  ;; 222
    (table.copy (i32.const 0) (i32.const 3) (i32.const 1)) (call $twice (i32.const 0))  ;; 333
    (table.fill (i32.const 0) (ref.func $a) (i32.const 2)) (call $twice (i32.const 0))  ;; 111
    (table.init $seg (i32.const 0) (i32.const 1) (i32.const 1)) (call $twice (i32.const 0))  ;; 222
    (drop (table.grow (ref.func $c) (i32.const 1))) (call $twice (i32.const 6))  ;; 333
    (global.get $h))
  (func (export "null") (result i64)
    (call $twice (i32.const 0)) (table.set (i32.const 0) (ref.null func)) (call $call (i32.const 0)) (global.get $h))
  (func (export "other") (result i64)
    (call $twice (i32.const 0)) (table.set (i32.const 0) (ref.func $d)) (call $call (i32.const 0)) (global.get $h))
  (func (export "past") (param i32) (result i64)
    (call $twice (i32.const 0)) (call $call (local.get 0)) (global.get $h)))
