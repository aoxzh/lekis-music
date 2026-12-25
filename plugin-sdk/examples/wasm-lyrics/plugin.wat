;; Minimal Lekis Music WebAssembly plugin (API 1.3 Core Module ABI).
;;
;; Exports:
;;   - memory: linear memory (1 page = 64 KiB)
;;   - lekis_alloc(len: i32) -> i32: bump allocator for host-to-guest buffers
;;   - lekis_dealloc(ptr: i32, len: i32): optional no-op release (Store is isolated per call)
;;   - lyrics(ptr: i32, len: i32) -> i64: returns packed (out_ptr << 32) | out_len JSON
;;
;; Imports:
;;   - lekis.log(level: i32, ptr: i32, len: i32)
(module
  (import "lekis" "log" (func $log (param i32 i32 i32)))
  (memory (export "memory") 1)

  ;; Bump heap starts above static data segments.
  (global $heap (mut i32) (i32.const 1024))

  ;; Static log message (19 bytes at offset 0).
  (data (i32.const 0) "wasm-lyrics invoked")

  ;; Static LyricsResult JSON (110 bytes at offset 64).
  (data (i32.const 64) "{\"format\":\"lrc\",\"content\":\"[00:00.00]Moonlight over Lekis\\n[00:05.00]Powered by WebAssembly\",\"confidence\":0.9}")

  (func (export "lekis_alloc") (param $len i32) (result i32)
    (local $ptr i32)
    (local.set $ptr (global.get $heap))
    (global.set $heap (i32.add (local.get $ptr) (local.get $len)))
    (local.get $ptr))

  (func (export "lekis_dealloc") (param i32 i32))

  (func (export "lyrics") (param $in_ptr i32) (param $in_len i32) (result i64)
    ;; level = 1 (info)
    (call $log (i32.const 1) (i32.const 0) (i32.const 19))
    ;; Return (64 << 32) | 110
    (i64.or
      (i64.shl (i64.const 64) (i64.const 32))
      (i64.const 110)))
)
