;; A call with one parameter whose argument slot tier 7 pins to r10, the
;; register it must give back before the call (interp.nu, __jit_try). Shrunk
;; from tests/fuzz_prog.py seed 5172.
(module
  (type (;0;) (func (param i64) (result i32)))
  (type (;1;) (func (param i32 i64 i32 i64 i32) (result i64 i32)))
  (type (;2;) (func (param i32 i32 i32 i32 i32) (result i32)))
  (type (;3;) (func (param i32 i32) (result i32)))
  (type (;4;) (func (param i32 i64 i64 i64) (result i32)))
  (type (;5;) (func (param i32 i32) (result i32)))
  (type (;6;) (func (result i64)))
  (memory (;0;) 1)
  (global (;0;) (mut i32) i32.const 1)
  (global (;1;) (mut i64) i64.const 0)
  (global (;2;) (mut i32) i32.const 3)
  (global (;3;) (mut i64) i64.const 0)
  (global (;4;) (mut i64) i64.const 0)
  (export "run" (func 6))
  (func (;0;) (type 0) (param i64) (result i32)
    (local i64 i64 i64)
    i32.const 0
    i64.const 0
    i64.store8
    local.get 0
    global.set 4
    i32.const 1
  )
  (func (;1;) (type 1) (param i32 i64 i32 i64 i32) (result i64 i32)
    (local i32 i32 i64 i32 i32 i32 i64 i64 i64 i32 i64 i64 i64 i32 i64 i32 i64 i64 i32 i32)
    i32.const 1
    local.get 4
    i32.store8
    local.get 0
    if ;; label = @1
      i32.const 0
      local.get 21
      local.get 2
      local.get 17
      local.get 2
      local.get 13
      call 0
      i32.mul
      call 1
      local.set 14
      local.set 17
    end
    block ;; label = @1
      loop ;; label = @2
        local.get 9
        local.get 5
        i32.ge_u
        br_if 1 (;@1;)
        local.get 11
        local.get 6
        if (result i64) ;; label = @3
          local.get 17
        else
          local.get 1
        end
        local.get 18
        local.get 9
        i32.eq
        select
        local.get 13
        i64.const -194830009365353574
        i64.const 1
        i64.or
        i32.const 0
        i32.eqz
        select
        local.get 1
        local.get 17
        i64.const 0
        i64.rem_u
        local.get 21
        local.get 16
        i64.const 1
        i64.or
        i64.const 1
        i64.and
        i64.rem_u
        local.get 4
        select
        i64.sub
        i64.add
        i64.mul
        local.set 17
        block (result i32) ;; label = @3
          block (result i32) ;; label = @4
            block (result i32) ;; label = @5
              local.get 5
              i32.const 0
              br_table 0 (;@5;) 1 (;@4;) 2 (;@3;) 0 (;@5;)
            end
            local.set 14
            i32.const 1
          end
          local.set 8
          local.get 23
        end
        local.set 2
        br 0 (;@2;)
      end
    end
    global.get 4
    global.set 4
    local.get 22
    global.get 2
  )
  (func (;2;) (type 2) (param i32 i32 i32 i32 i32) (result i32)
    i32.const 1
  )
  (func (;3;) (type 3) (param i32 i32) (result i32)
    i32.const 0
  )
  (func (;4;) (type 4) (param i32 i64 i64 i64) (result i32)
    i32.const 1
  )
  (func (;5;) (type 5) (param i32 i32) (result i32)
    i32.const 0
  )
  (func (;6;) (type 6) (result i64)
    (local i32)
    global.get 4
    global.set 4
    global.get 4
    global.set 4
    i32.const 3
    i64.const -1
    i32.const 1
    i64.const 0
    i32.const 1
    call 1
    i64.extend_i32_s
    global.get 4
    i64.const 31
    i64.mul
    i64.add
    global.set 4
    global.get 4
    i64.const 31
    i64.mul
    i64.add
    global.set 4
    i32.const 3
    i64.const 1159903163769155531
    i32.const 127
    i64.const 6902493523916447903
    i32.const -129
    call 1
    i64.extend_i32_s
    global.get 4
    i64.const 31
    i64.mul
    i64.add
    global.set 4
    global.get 4
    i64.const 31
    i64.mul
    i64.add
    global.set 4
    i32.const 3
    i32.const 65535
    i32.const -1616198263
    i32.const -8
    i32.const -1903888181
    call 2
    i64.extend_i32_s
    global.get 4
    i64.const 31
    i64.mul
    i64.add
    global.set 4
    i32.const 3
    i32.const -904613018
    i32.const 2
    i32.const 0
    i32.const 31
    call 2
    i64.extend_i32_s
    global.get 4
    i64.const 31
    i64.mul
    i64.add
    global.set 4
    i32.const 3
    i32.const -129
    call 3
    i64.extend_i32_s
    global.get 4
    i64.const 31
    i64.mul
    i64.add
    global.set 4
    i32.const 3
    i32.const 720176979
    call 3
    i64.extend_i32_s
    global.get 4
    i64.const 31
    i64.mul
    i64.add
    global.set 4
    i32.const 3
    i64.const -7401863850568333370
    i64.const 8795764963716761392
    i64.const 8
    call 4
    i64.extend_i32_s
    global.get 4
    i64.const 31
    i64.mul
    i64.add
    global.set 4
    i32.const 3
    i64.const 5726250369212311146
    i64.const 2147483648
    i64.const 4294967295
    call 4
    i64.extend_i32_s
    global.get 4
    i64.const 31
    i64.mul
    i64.add
    global.set 4
    i32.const 3
    i32.const -129
    call 5
    i64.extend_i32_s
    global.get 4
    i64.const 31
    i64.mul
    i64.add
    global.set 4
    i32.const 3
    i32.const -144379011
    call 5
    i64.extend_i32_s
    global.get 4
    i64.const 31
    i64.mul
    i64.add
    global.set 4
    global.get 0
    i64.extend_i32_s
    global.get 4
    i64.const 31
    i64.mul
    i64.add
    global.set 4
    global.get 1
    global.get 4
    i64.const 31
    i64.mul
    i64.add
    global.set 4
    global.get 2
    i64.extend_i32_s
    global.get 4
    i64.const 31
    i64.mul
    i64.add
    global.set 4
    global.get 3
    global.get 4
    i64.const 31
    i64.mul
    i64.add
    global.set 4
    i32.const 0
    local.set 0
    block ;; label = @1
      block ;; label = @2
        global.get 4
        global.set 4
        local.get 0
        br_if 0 (;@2;)
        br 1 (;@1;)
      end
      loop ;; label = @2
        global.get 4
        global.set 4
        i32.const 0
        br_if 0 (;@2;)
      end
    end
    global.get 4
  )
)
