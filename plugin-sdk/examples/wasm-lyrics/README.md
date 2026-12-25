# WASM Lyrics Example (`runtime: "wasm"`)

A minimal, zero-dependency WebAssembly plugin conforming to the Lekis Plugin API 1.3 Core Module ABI executed by `lekis-plugin-host` (`wasmi`).

## Files

- `plugin.json` — Plugin manifest (`runtime: "wasm"`, `entry: "plugin.wasm"`, `kinds: ["lyrics"]`).
- `plugin.wat` — Human-readable WebAssembly Text Format source.
- `plugin.wasm` — Compiled binary loaded directly by `WasmRuntime::load` (verified in `core/crates/lekis-plugin-host/src/wasm.rs` tests).

## Building with Rust (`wasm32-unknown-unknown`)

Any language compiling to a core WebAssembly module without WASI imports works. Here is the equivalent minimal Rust `cdylib` crate:

```toml
# Cargo.toml
[package]
name = "lekis-wasm-lyrics"
version = "1.0.0"
edition = "2021"

[lib]
crate-type = ["cdylib"]

[profile.release]
opt-level = "s"
lto = true
```

```rust
// src/lib.rs
use std::alloc::{alloc, dealloc, Layout};

#[link(wasm_import_module = "lekis")]
extern "C" {
    fn log(level: i32, ptr: i32, len: i32);
}

#[no_mangle]
pub extern "C" fn lekis_alloc(len: i32) -> i32 {
    if len <= 0 {
        return 0;
    }
    let Ok(layout) = Layout::from_size_align(len as usize, 1) else {
        return 0;
    };
    unsafe { alloc(layout) as i32 }
}

#[no_mangle]
pub extern "C" fn lekis_dealloc(ptr: i32, len: i32) {
    if ptr == 0 || len <= 0 {
        return;
    }
    if let Ok(layout) = Layout::from_size_align(len as usize, 1) {
        unsafe { dealloc(ptr as *mut u8, layout) };
    }
}

fn pack(ptr: usize, len: usize) -> i64 {
    (((ptr as u64) << 32) | (len as u64)) as i64
}

#[no_mangle]
pub extern "C" fn lyrics(_in_ptr: i32, _in_len: i32) -> i64 {
    let msg = b"wasm-lyrics invoked";
    unsafe { log(1, msg.as_ptr() as i32, msg.len() as i32) };

    let reply = br#"{"format":"lrc","content":"[00:00.00]Moonlight over Lekis\n[00:05.00]Powered by WebAssembly","confidence":0.9}"#;
    let out_ptr = lekis_alloc(reply.len() as i32);
    unsafe {
        std::ptr::copy_nonoverlapping(reply.as_ptr(), out_ptr as *mut u8, reply.len());
    }
    pack(out_ptr as usize, reply.len())
}
```

Compile with:

```sh
rustup target add wasm32-unknown-unknown
cargo build --target wasm32-unknown-unknown --release
cp target/wasm32-unknown-unknown/release/lekis_wasm_lyrics.wasm plugin.wasm
```

## Verification

Run the Rust host test suite to verify `plugin.wat` matches `plugin.wasm` and executes end-to-end inside `wasmi`:

```sh
cargo test --manifest-path core/Cargo.toml -p lekis-plugin-host wasm_example
```
