;; A path that is replaced after it was opened (tests/sandbox_test.nu): the
;; directory `in` holds the directory `sub`, a link `dir` to a directory outside
;; and a link `file` to a file outside.
(module
 (import "wasi_snapshot_preview1" "path_open" (func $open (param i32 i32 i32 i32 i32 i64 i64 i32 i32) (result i32)))
 (import "wasi_snapshot_preview1" "path_rename" (func $rename (param i32 i32 i32 i32 i32 i32) (result i32)))
 (import "wasi_snapshot_preview1" "path_create_directory" (func $mkdir (param i32 i32 i32) (result i32)))
 (import "wasi_snapshot_preview1" "path_unlink_file" (func $unlink (param i32 i32 i32) (result i32)))
 (import "wasi_snapshot_preview1" "path_filestat_get" (func $stat (param i32 i32 i32 i32 i32) (result i32)))
 (import "wasi_snapshot_preview1" "fd_readdir" (func $list (param i32 i32 i32 i64 i32) (result i32)))
 (import "wasi_snapshot_preview1" "fd_write" (func $write (param i32 i32 i32 i32) (result i32)))
 (import "wasi_snapshot_preview1" "fd_sync" (func $sync (param i32) (result i32)))
 (memory (export "memory") 1)
 (data (i32.const 16) "sub") (data (i32.const 20) "dir") (data (i32.const 24) "s") (data (i32.const 28) "new")
 (data (i32.const 32) "mine") (data (i32.const 40) "old") (data (i32.const 44) "file") (data (i32.const 48) "gone")
 (global $e (mut i32) (i32.const -5))
 ;; every call has to answer the same
 (func $same (param i32) (global.set $e (select (local.get 0) (i32.const -1)
   (i32.or (i32.eq (global.get $e) (i32.const -5)) (i32.eq (global.get $e) (local.get 0))))))
 ;; `sub` becomes the link to the directory outside; then all that a
 ;; descriptor of `sub` can be asked
 (func $swap (param $fd i32) (result i32)
   (if (call $rename (i32.const 3) (i32.const 16) (i32.const 3) (i32.const 3) (i32.const 40) (i32.const 3)) (then (return (i32.const -2))))
   (if (call $rename (i32.const 3) (i32.const 20) (i32.const 3) (i32.const 3) (i32.const 16) (i32.const 3)) (then (return (i32.const -3))))
   (call $same (call $open (local.get $fd) (i32.const 1) (i32.const 24) (i32.const 1) (i32.const 0) (i64.const 2) (i64.const 0) (i32.const 0) (i32.const 2048)))
   (call $same (call $open (local.get $fd) (i32.const 1) (i32.const 28) (i32.const 3) (i32.const 9) (i64.const 64) (i64.const 0) (i32.const 0) (i32.const 2048)))
   (call $same (call $stat (local.get $fd) (i32.const 1) (i32.const 24) (i32.const 1) (i32.const 1024)))
   (call $same (call $mkdir (local.get $fd) (i32.const 28) (i32.const 3)))
   (call $same (call $rename (local.get $fd) (i32.const 24) (i32.const 1) (i32.const 3) (i32.const 28) (i32.const 3)))
   (call $same (call $unlink (local.get $fd) (i32.const 24) (i32.const 1)))
   (call $same (call $list (local.get $fd) (i32.const 4096) (i32.const 4096) (i64.const 0) (i32.const 2048)))
   (global.get $e))
 (func (export "opened") (result i32)
   (if (call $open (i32.const 3) (i32.const 1) (i32.const 16) (i32.const 3) (i32.const 2) (i64.const 0) (i64.const 0) (i32.const 0) (i32.const 2048)) (then (return (i32.const -4))))
   (call $swap (i32.load (i32.const 2048))))
 ;; the same for a second preopen that lies in the first
 (func (export "nested") (result i32) (call $swap (i32.const 4)))
 ;; a file that is open for writing, whose name then leads outside
 (func (export "file") (result i32)
   (if (call $open (i32.const 3) (i32.const 1) (i32.const 32) (i32.const 4) (i32.const 9) (i64.const 64) (i64.const 0) (i32.const 0) (i32.const 2048)) (then (return (i32.const -4))))
   (i32.store (i32.const 512) (i32.const 32)) (i32.store (i32.const 516) (i32.const 4))
   (drop (call $write (i32.load (i32.const 2048)) (i32.const 512) (i32.const 1) (i32.const 520)))
   (if (call $rename (i32.const 3) (i32.const 44) (i32.const 4) (i32.const 3) (i32.const 32) (i32.const 4)) (then (return (i32.const -2))))
   (call $sync (i32.load (i32.const 2048))))
)
