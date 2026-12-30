//! Fatal errors on the screen too (epic #81, step 9 leftover): a CPU exception, a kernel panic or
//! a VM error is drawn over the top of the frame buffer, white on red, in the 8 x 16 font of
//! `font.rs`, besides the serial console. Nothing is allocated (a panic may be an allocation
//! failure); lines longer than the screen wrap.

use core::fmt::{self, Write};

use core::sync::atomic::{AtomicBool, Ordering};

use crate::{fb, font, power};

/// Kernel word `stop-on-error`: after a fatal error the machine stops with the message on the
/// screen instead of powering off (the desktop entry of the ISO).
pub static STOP_ON_ERROR: AtomicBool = AtomicBool::new(false);

/// The end of a fatal error: powers off with `code` (the tests' status), or stops for good.
pub fn stop(code: u8) -> ! {
    if STOP_ON_ERROR.load(Ordering::Relaxed) {
        crate::serial::write_str("st-os: stopped (stop-on-error)\n");
        power::halt()
    }
    power::shutdown(code)
}

const PAPER: u32 = 0x00A0_1010;
const INK: u32 = 0x00FF_FFFF;

struct Screen {
    fb: fb::Fb,
    col: usize,
    row: usize,
}

impl Screen {
    fn cols(&self) -> usize {
        self.fb.width as usize / font::WIDTH
    }

    fn rows(&self) -> usize {
        self.fb.height as usize / font::HEIGHT
    }

    /// Paints a text row with the paper, from column `from`.
    fn clear_row(&self, from: usize) {
        if self.row >= self.rows() {
            return;
        }
        for y in self.row * font::HEIGHT..(self.row + 1) * font::HEIGHT {
            for x in from * font::WIDTH..self.fb.width as usize {
                self.pixel(x, y, PAPER);
            }
        }
    }

    fn pixel(&self, x: usize, y: usize, c: u32) {
        let at = self.fb.addr + y * self.fb.pitch as usize + x * 4;
        // SAFETY: inside the frame buffer (x < width, y < height), identity-mapped
        unsafe { core::ptr::write_volatile(at as *mut u32, c) };
    }

    fn newline(&mut self) {
        self.clear_row(self.col);
        self.col = 0;
        self.row += 1;
    }

    fn glyph(&mut self, ch: char) {
        if self.col >= self.cols() {
            self.newline();
        }
        if self.row >= self.rows() {
            return;
        }
        let k = ch as usize;
        let bits = if (32..127).contains(&k) {
            &font::GLYPHS[k - 32]
        } else {
            &font::GLYPHS[b'?' as usize - 32]
        };
        for (dy, &b) in bits.iter().enumerate() {
            for dx in 0..font::WIDTH {
                let c = if b & (0x80 >> dx) != 0 { INK } else { PAPER };
                self.pixel(self.col * font::WIDTH + dx, self.row * font::HEIGHT + dy, c);
            }
        }
        self.col += 1;
    }
}

impl Write for Screen {
    fn write_str(&mut self, s: &str) -> fmt::Result {
        for ch in s.chars() {
            match ch {
                '\n' => self.newline(),
                '\r' => {}
                c => self.glyph(c),
            }
        }
        Ok(())
    }
}

/// Draws the message over the top of the screen (a blank row first), if there is a frame buffer.
pub fn show(args: fmt::Arguments) {
    let Some(fb) = fb::get() else { return };
    if fb.width as usize / font::WIDTH < 8 || fb.height as usize / font::HEIGHT < 2 {
        return;
    }
    let mut s = Screen { fb, col: 0, row: 0 };
    s.clear_row(0);
    s.row = 1;
    let _ = s.write_fmt(args);
    s.newline();
    s.clear_row(0);
}
