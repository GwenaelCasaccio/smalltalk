//! The terminal of the VM (`vm::term::Io`) on the serial console: bytes decoded into keys like
//! those of a real terminal (`KeyDecoder`), output written as it comes. Ctrl-D (0x04) ends the
//! input, as at a terminal: the REPL then stops and the machine powers off.

use alloc::collections::VecDeque;
use alloc::vec::Vec;
use core::time::Duration;

use vm::term::{Io, KeyDecoder, Wake};

use crate::{cpu, serial};

/// A lone Escape waits this long for the rest of a sequence.
const ESCAPE_WAIT: Duration = Duration::from_millis(50);

#[derive(Default)]
pub struct SerialIo {
    decoder: KeyDecoder,
    keys: VecDeque<u64>,
    eof: bool,
    last: u8,
}

impl SerialIo {
    /// Decodes the bytes received so far.
    fn pump(&mut self) {
        let mut out = Vec::new();
        while !self.eof {
            let Some(b) = serial::read_byte() else { break };
            if b == 0x04 {
                self.eof = true;
                break;
            }
            self.decoder.feed(b, &mut out);
        }
        self.keys.extend(out);
    }

    /// Waits for input until `deadline` (monotonic ns; `None`: no limit), or a network event when
    /// `net` (`Wake::Signal`: the VM has an event to see); the network is polled meanwhile.
    fn wait_input(&mut self, deadline: Option<u64>, net: bool) -> Wake {
        loop {
            self.pump();
            if !self.keys.is_empty() || self.eof {
                return Wake::Input;
            }
            if self.decoder.pending() {
                // the end of an escape sequence, or a lone Escape
                let end = cpu::monotonic_ns() + ESCAPE_WAIT.as_nanos() as u64;
                while cpu::monotonic_ns() < end && !serial::has_byte() {
                    cpu::wait_interrupt();
                }
                if !serial::has_byte() {
                    let mut out = Vec::new();
                    self.decoder.timeout(&mut out);
                    self.keys.extend(out);
                }
                continue;
            }
            if deadline.is_some_and(|d| cpu::monotonic_ns() >= d) {
                return Wake::Timeout;
            }
            cpu::wait_interrupt();
            if crate::net::idle() && net {
                return Wake::Signal;
            }
        }
    }
}

impl Io for SerialIo {
    fn read_key(&mut self) -> Option<u64> {
        self.wait_input(None, false);
        self.keys.pop_front()
    }

    fn put(&mut self, byte: u8) {
        // a serial terminal needs carriage returns
        if byte == b'\n' && self.last != b'\r' {
            serial::write_byte(b'\r');
        }
        serial::write_byte(byte);
        self.last = byte;
    }

    fn flush(&mut self) {}

    fn size(&self) -> (u16, u16) {
        (80, 24)
    }

    fn take_key(&mut self, key: u64) -> bool {
        self.pump();
        match self.keys.iter().position(|&k| k == key) {
            Some(i) => {
                self.keys.remove(i);
                true
            }
            None => false,
        }
    }

    fn wait_event(&mut self, timeout: Option<Duration>) -> Wake {
        let deadline = timeout.map(|t| cpu::monotonic_ns().saturating_add(t.as_nanos().min(u128::from(u64::MAX)) as u64));
        self.wait_input(deadline, true)
    }
}
