//! Replay of the input journal (research track #97, step 2; opt-in, off by default).
//!
//! `Vm::trace_inputs` writes every value that enters the VM with the instruction count at which it
//! enters. `Vm::replay_inputs` feeds such a journal back: at each input point the VM takes the
//! recorded value instead of asking the host, and checks that the point it reached is the one the
//! journal names (same kind, same instruction count, same `Sys` op). External interrupts are merged
//! at the recorded instruction count, the slow path being armed to stop there.
//!
//! `Sys` ops come in three groups:
//! - **substituted**: the host answers (files, environment, time, network, programs, the cached
//!   image's writes, pool statistics, socket readiness, clock-based counters, `JIT_HINT`): the
//!   recorded status and result are given back and nothing is done on the host (`JIT_HINT` still
//!   compiles, its answer is the recorded one);
//! - **re-executed and checked**: everything the VM does itself (code, child VMs, digests, boot
//!   items, `FETCH`): run as usual, and the status and result digest compared with the journal.
//!
//! The first mismatch stops the replay (`ReplayReport::divergence`); the VM then goes on live.

use super::{Vm, fs};
use crate::sys::prelude::*;
use alloc::collections::VecDeque;

/// What kind of input a journal line records.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum InputKind {
    Sys,
    Clock,
    Idle,
    Key,
    Ready,
    Pending,
}

impl InputKind {
    fn name(self) -> &'static str {
        match self {
            InputKind::Sys => "sys",
            InputKind::Clock => "clock",
            InputKind::Idle => "idle",
            InputKind::Key => "key",
            InputKind::Ready => "ready",
            InputKind::Pending => "pending",
        }
    }
}

/// One recorded input. `a` is the `Sys` op, or the value read (clock, idle result, key, ready,
/// pending bits); `status`, `digest` and `data` are for `Sys` only.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct InputEvent {
    pub at: u64,
    pub kind: InputKind,
    pub a: u64,
    pub status: i64,
    pub digest: u64,
    pub data: Vec<u8>,
}

impl InputEvent {
    /// Parses a journal line; `None` for a line that replay does not feed back (`irq`, a
    /// consequence of the others) or that is malformed. A `sys` line needs the result written by a
    /// recording journal (`STATUS HEX` after the digest).
    pub fn parse(line: &str) -> Option<InputEvent> {
        let mut w = line.split_ascii_whitespace();
        let at = w.next()?.parse().ok()?;
        let kind = match w.next()? {
            "sys" => InputKind::Sys,
            "clock" => InputKind::Clock,
            "idle" => InputKind::Idle,
            "key" => InputKind::Key,
            "ready" => InputKind::Ready,
            "pending" => InputKind::Pending,
            _ => return None,
        };
        let a = w.next()?.parse().ok()?;
        let x: u64 = w.next()?.parse().ok()?;
        let (status, data) = if kind == InputKind::Sys {
            let status: i64 = w.next()?.parse().ok()?;
            (status, unhex(w.next()?)?)
        } else {
            (0, Vec::new())
        };
        let digest = if kind == InputKind::Sys { x ^ (status as u64) } else { 0 };
        Some(InputEvent {
            at,
            kind,
            a,
            status,
            digest,
            data,
        })
    }
}

/// The journal line of a `Sys` op: op, status xor rotated digest (the step-1 field), then the status
/// and the result in hex (`-` when empty), which replay needs.
pub(crate) fn sys_line(n: u64, op: u64, status: i64, result: &[u8]) -> String {
    let d = result_digest(result);
    let mut s = format!("{n} sys {op} {} {status} ", status as u64 ^ d);
    if result.is_empty() {
        s.push('-');
    }
    for b in result {
        s.push_str(&format!("{b:02x}"));
    }
    s.push('\n');
    s
}

/// FNV-1a of a `Sys` result, rotated (as in the step-1 journal).
pub(crate) fn result_digest(result: &[u8]) -> u64 {
    result
        .iter()
        .fold(0xcbf2_9ce4_8422_2325u64, |h, &b| (h ^ u64::from(b)).wrapping_mul(0x100_0000_01b3))
        .rotate_left(17)
}

fn unhex(s: &str) -> Option<Vec<u8>> {
    if s == "-" {
        return Some(Vec::new());
    }
    if !s.len().is_multiple_of(2) {
        return None;
    }
    (0..s.len())
        .step_by(2)
        .map(|i| u8::from_str_radix(s.get(i..i + 2)?, 16).ok())
        .collect()
}

/// Ops whose answer comes from the host: given back from the journal, never executed in replay.
fn substituted(op: u64, l1: u64) -> bool {
    match op {
        fs::NET_EVENTS | fs::POOL_STATS | fs::IMAGE_SAVE => true,
        // the cycle counters read the clock
        fs::INSTR_COUNT => l1 == 3,
        // the child's state follows the real pace of the thread pool
        fs::VM_STATE => true,
        _ => !vm_handled(op),
    }
}

/// Ops the VM answers itself (`Vm::sys` before the file system).
fn vm_handled(op: u64) -> bool {
    matches!(
        op,
        fs::FUZZ_NEXT
            | fs::IMAGE_LOAD
            | fs::IMAGE_SAVE
            | fs::BOOT_ITEM
            | fs::DEBUG_INFO
            | fs::DBG_OPEN
            | fs::DBG_COMMAND
            | fs::DBG_CLOSE
            | fs::JIT_HINT
            | fs::DEBUG_APPEND
            | fs::LISP_COMPILE
            | fs::CODE_SIZE
            | fs::INSTR_COUNT
            | fs::REPLICA_CLOCK
            | fs::POOL_STATS
            | fs::SHARED_BUFFER
            | fs::MEM_DIGEST
            | fs::RESOURCE
            | fs::CLOCK_HIDE
            | fs::EXIT_STATUS
            | fs::CODE_APPEND
            | fs::CODE_PATCH
            | fs::CODE_READ
            | fs::LEN
            | fs::FETCH
            | fs::VM_SPAWN
            | fs::VM_FRESH
            | fs::VM_SNAPSHOT
            | fs::NET_EVENTS
            | fs::VM_SEND
            | fs::VM_RECV
            | fs::VM_STATE
            | fs::VM_KILL
            | fs::VM_WATCH
            | fs::VM_BUDGET
            | fs::VM_LINK
            | fs::VM_PRIORITY
            | fs::VM_MAXVMS
    )
}

/// State of a replay.
pub(crate) struct Replay {
    events: VecDeque<InputEvent>,
    divergence: Option<String>,
    substituted: u64,
    checked: u64,
    /// `VM_RECV` asked again because the pooled child had not answered yet
    waits: u64,
}

/// Where a replay stands.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ReplayReport {
    /// events not consumed yet
    pub remaining: usize,
    /// `Sys` answers given back from the journal, and re-executed ops checked against it
    pub substituted: u64,
    pub checked: u64,
    pub waits: u64,
    /// the first mismatch, after which the VM ran live
    pub divergence: Option<String>,
}

impl Vm {
    /// Feeds `events` (a journal of `trace_inputs`, parsed by `InputEvent::parse`) back to the VM in
    /// place of the host. Set before running; the VM's own journal, if any, still records.
    pub fn replay_inputs(&mut self, events: Vec<InputEvent>) {
        self.replay = Some(Box::new(Replay {
            events: events.into(),
            divergence: None,
            substituted: 0,
            checked: 0,
            waits: 0,
        }));
        self.resync();
    }

    /// Writes a marker line `N what 0 0` in the input journal (a snapshot taken at instruction N:
    /// the events after the line are those to replay from it).
    pub fn mark_inputs(&mut self, what: &str) {
        self.note_input(what, 0, 0);
    }

    pub fn replay_report(&self) -> Option<ReplayReport> {
        self.replay.as_ref().map(|r| ReplayReport {
            remaining: r.events.len(),
            substituted: r.substituted,
            checked: r.checked,
            waits: r.waits,
            divergence: r.divergence.clone(),
        })
    }

    /// Digest of the whole state the program can see: memory below `sp` (no load or store reaches
    /// above it; native code leaves different dead cells there than the interpreter), registers,
    /// instruction count.
    pub fn state_digest(&self) -> u64 {
        let mut h = super::children::Digest::new();
        if let Ok(b) = self.mem.bytes(0, self.sp * 8) {
            h.words(b);
        }
        let regs = [
            self.sp,
            self.fp,
            self.ip,
            self.instructions(),
            self.irq.pending,
            u64::from(self.if_flag),
        ];
        let mut bytes = Vec::with_capacity(regs.len() * 8);
        regs.iter().for_each(|r| bytes.extend_from_slice(&r.to_le_bytes()));
        h.words(&bytes);
        h.finish() as u64
    }

    /// Digests of the memory by chunks of `chunk` bytes (where two states differ), then of the memory
    /// below `sp` (the stack and what the program can read), then `sp`.
    pub fn memory_chunk_digests(&self, chunk: u64) -> Vec<u64> {
        let total = self.mem.len() as u64 * 8;
        let chunk = chunk.max(8) & !7;
        let mut out: Vec<u64> = (0..total.div_ceil(chunk))
            .map(|i| {
                let mut h = super::children::Digest::new();
                if let Ok(b) = self.mem.bytes(i * chunk, chunk.min(total - i * chunk)) {
                    h.words(b);
                }
                h.finish() as u64
            })
            .collect();
        // the live stack alone (cells below `sp`), then sp
        let mut h = super::children::Digest::new();
        if let Ok(b) = self.mem.bytes(0, self.sp * 8) {
            h.words(b);
        }
        out.push(h.finish() as u64);
        out.push(self.sp);
        out
    }

    /// Replay in progress (not diverged).
    pub(crate) fn replaying(&self) -> bool {
        self.replay.as_ref().is_some_and(|r| r.divergence.is_none())
    }

    fn diverge(&mut self, why: String) {
        if let Some(r) = self.replay.as_mut()
            && r.divergence.is_none()
        {
            r.divergence = Some(why);
        }
    }

    /// Merges the recorded external interrupts due at this instruction count (replay of
    /// `merge_external`); one recorded earlier and not merged yet is a divergence.
    pub(crate) fn replay_pending(&mut self) {
        let now = self.instructions();
        loop {
            let Some(r) = self.replay.as_mut().filter(|r| r.divergence.is_none()) else {
                return;
            };
            match r.events.front() {
                Some(e) if e.kind == InputKind::Pending && e.at == now => {
                    let bits = e.a;
                    r.events.pop_front();
                    let before = self.irq.pending;
                    self.irq.pending |= bits;
                    if self.input_trace.is_some() && self.irq.pending != before {
                        self.note_input("pending", self.irq.pending & !before, 0);
                    }
                }
                Some(e) if e.kind == InputKind::Pending && e.at < now => {
                    let at = e.at;
                    self.diverge(format!("interrupts recorded at {at} not merged before {now}"));
                    return;
                }
                _ => return,
            }
        }
    }

    /// Instruction count of the next recorded interrupt merge (to arm the slow path there).
    pub(crate) fn replay_next_pending(&self) -> Option<u64> {
        let r = self.replay.as_ref().filter(|r| r.divergence.is_none())?;
        r.events.front().filter(|e| e.kind == InputKind::Pending).map(|e| e.at)
    }

    /// The recorded value of the input of `kind` read now, or `None` (no replay, or a divergence,
    /// noted: the caller then asks the host).
    pub(crate) fn replay_take(&mut self, kind: InputKind) -> Option<InputEvent> {
        if !self.replaying() {
            return None;
        }
        self.replay_pending();
        let now = self.instructions();
        let r = self.replay.as_mut().filter(|r| r.divergence.is_none())?;
        match r.events.front() {
            Some(e) if e.kind == kind && e.at == now => r.events.pop_front(),
            other => {
                let found = other.map_or("the end of the journal".to_string(), |e| format!("{} at {}", e.kind.name(), e.at));
                self.diverge(format!("{} read at {now}, journal has {found}", kind.name()));
                None
            }
        }
    }

    /// `Sys` in replay: `None` if not replaying (the caller runs the op).
    pub(crate) fn replay_sys(&mut self, op: u64, p1: u64, l1: u64, p2: u64, l2: u64) -> Option<Result<i64, crate::error::VmError>> {
        let e = self.replay_take(InputKind::Sys)?;
        if e.a != op {
            self.diverge(format!("sys op {op} at {}, journal has op {}", e.at, e.a));
            return Some(self.sys(op, p1, l1, p2, l2));
        }
        if substituted(op, l1) {
            if !vm_handled(op) {
                // the inputs a host op processes are billed as when it runs (`Vm::sys`)
                let per = if op == fs::CRYPTO || (fs::TLS_NEW..=fs::TLS_LAST).contains(&op) {
                    super::CRYPTO_BYTES_PER_INSTR
                } else {
                    super::BULK_BYTES_PER_INSTR
                };
                self.bill(l1.saturating_add(l2), per);
            }
            self.replay.as_mut().unwrap().substituted += 1;
            self.sys_result = e.data;
            return Some(Ok(e.status));
        }
        if op == fs::JIT_HINT {
            // compiles as recorded, answers as recorded (the background compiler's pace is an input)
            let _ = self.sys(op, p1, l1, p2, l2);
            self.replay.as_mut().unwrap().substituted += 1;
            self.sys_result = e.data;
            return Some(Ok(e.status));
        }
        let stale = result_digest(&self.sys_result);
        let mut status = self.sys(op, p1, l1, p2, l2);
        // a pooled child answers at its own pace: ask again until it has what it had answered
        if op == fs::VM_RECV {
            let start = crate::sys::Instant::now();
            while matches!(status, Ok(s) if s != e.status) && start.elapsed() < core::time::Duration::from_secs(10) {
                self.replay.as_mut().unwrap().waits += 1;
                crate::sys::sleep(core::time::Duration::from_micros(200));
                status = self.sys(op, p1, l1, p2, l2);
            }
        }
        match status {
            Ok(s) if s == e.status && result_digest(&self.sys_result) == e.digest => {
                self.replay.as_mut().unwrap().checked += 1;
            }
            // an op that leaves no result: the journal holds the previous one, which a VM resumed
            // from a snapshot does not have (`sys_result` is not part of it)
            Ok(s) if s == e.status && result_digest(&self.sys_result) == stale => {
                self.sys_result = e.data;
                self.replay.as_mut().unwrap().checked += 1;
            }
            Ok(s) => self.diverge(format!("sys op {op} at {}: status {s}, journal has {}", e.at, e.status)),
            Err(_) => self.diverge(format!("sys op {op} at {}: VM error", e.at)),
        }
        Some(status)
    }
}
