// Sans la feature `native` (wasm32, plan WASM), le vrai système de fichiers, les programmes et le
// réseau sont absents : leurs fonctions d'aide restent compilées mais ne servent pas.
#![cfg_attr(not(feature = "native"), allow(dead_code, unused_imports))]
// Without an operating system (`x86_64-unknown-none`, the bare-metal kernel of `os/`, epic #81):
// `core` + `alloc` only, with what `std` gave replaced by `sys`.
#![cfg_attr(target_os = "none", no_std)]

extern crate alloc;

pub mod aead;
pub mod asm;
pub mod codebuf;
pub mod disasm;
pub mod diskfs;
pub mod error;
pub mod executor;
pub mod fs;
pub mod fuzz;
pub mod image;
pub mod instr;
pub mod lang;
pub mod lz;
pub mod memory;
pub mod net;
pub mod profile;
pub mod resources;
pub mod sha256;
pub mod signal;
pub mod sys;
pub mod term;
pub mod tls;
pub mod vm;

pub use error::VmError;
pub use instr::Instr;
pub use vm::{Out, Status, Vm};
