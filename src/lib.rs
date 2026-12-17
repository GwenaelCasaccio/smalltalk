// Sans la feature `native` (wasm32, plan WASM), le vrai système de fichiers, les programmes et le
// réseau sont absents : leurs fonctions d'aide restent compilées mais ne servent pas.
#![cfg_attr(not(feature = "native"), allow(dead_code, unused_imports))]

pub mod aead;
pub mod asm;
pub mod codebuf;
pub mod disasm;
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
pub mod term;
pub mod vm;

pub use error::VmError;
pub use instr::Instr;
pub use vm::{Out, Status, Vm};
