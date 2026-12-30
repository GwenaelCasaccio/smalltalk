//! Terminal : événements clavier, décodeur d'octets (xterm / protocole kitty), mode raw.
//!
//! Un événement est un `u64` : bits 0..24 = code (point de code Unicode ou touche spéciale
//! `KEY_*` ≥ 0x110000), bits 24..28 = modificateurs (`SHIFT`, `ALT`, `CTRL`, `SUPER`).
//! `u64::MAX` signifie fin de l'entrée. ⌘ (super) n'est transmis que par le protocole kitty.
//!
//! Souris (SGR 1006) : code `KEY_MOUSE + bouton*4 + action`, modificateurs comme pour les touches,
//! colonne (0 = gauche) aux bits 32..46 et ligne (0 = haut) aux bits 46..60.

use crate::sys::prelude::*;

use core::time::Duration;
#[cfg(feature = "native")]
use std::io::Write;

pub const SHIFT: u64 = 1 << 24;
pub const ALT: u64 = 2 << 24;
pub const CTRL: u64 = 4 << 24;
pub const SUPER: u64 = 8 << 24;
const CODE_MASK: u64 = (1 << 24) - 1;

pub const KEY_ENTER: u64 = 13;
pub const KEY_TAB: u64 = 9;
pub const KEY_ESC: u64 = 27;
pub const KEY_BACKSPACE: u64 = 127;
const SPECIAL: u64 = 0x11_0000;
pub const KEY_UP: u64 = SPECIAL + 1;
pub const KEY_DOWN: u64 = SPECIAL + 2;
pub const KEY_RIGHT: u64 = SPECIAL + 3;
pub const KEY_LEFT: u64 = SPECIAL + 4;
pub const KEY_HOME: u64 = SPECIAL + 5;
pub const KEY_END: u64 = SPECIAL + 6;
pub const KEY_PAGE_UP: u64 = SPECIAL + 7;
pub const KEY_PAGE_DOWN: u64 = SPECIAL + 8;
pub const KEY_INSERT: u64 = SPECIAL + 9;
pub const KEY_DELETE: u64 = SPECIAL + 10;
/// F1 = `KEY_F1`, F12 = `KEY_F1 + 11`.
pub const KEY_F1: u64 = SPECIAL + 16;
pub const KEY_PASTE_START: u64 = SPECIAL + 40;
pub const KEY_PASTE_END: u64 = SPECIAL + 41;
/// Rendu par `ReadKey` quand une interruption (signal) est arrivée pendant l'attente.
pub const KEY_SIGNAL: u64 = SPECIAL + 42;
/// Événements souris : `KEY_MOUSE + bouton * 4 + action` (32 codes).
pub const KEY_MOUSE: u64 = SPECIAL + 64;
pub const MOUSE_LEFT: u64 = 0;
pub const MOUSE_MIDDLE: u64 = 1;
pub const MOUSE_RIGHT: u64 = 2;
/// déplacement sans bouton appuyé
pub const MOUSE_NONE: u64 = 3;
pub const MOUSE_WHEEL_UP: u64 = 4;
pub const MOUSE_WHEEL_DOWN: u64 = 5;
pub const MOUSE_WHEEL_LEFT: u64 = 6;
pub const MOUSE_WHEEL_RIGHT: u64 = 7;
pub const MOUSE_PRESS: u64 = 0;
pub const MOUSE_RELEASE: u64 = 1;
pub const MOUSE_DRAG: u64 = 2;
const POS_MASK: u64 = (1 << 14) - 1;

pub fn key_code(ev: u64) -> u64 {
    ev & CODE_MASK
}

/// Événement souris ; `x`, `y` à partir de 0 (bornés à 16383).
pub fn mouse_event(button: u64, action: u64, x: u64, y: u64, mods: u64) -> u64 {
    (KEY_MOUSE + button * 4 + action) | mods | (x.min(POS_MASK) << 32) | (y.min(POS_MASK) << 46)
}

pub fn is_mouse(ev: u64) -> bool {
    (KEY_MOUSE..KEY_MOUSE + 32).contains(&key_code(ev))
}

/// (bouton, action, colonne, ligne) d'un événement souris.
pub fn mouse_parts(ev: u64) -> (u64, u64, u64, u64) {
    let c = key_code(ev) - KEY_MOUSE;
    (c / 4, c % 4, (ev >> 32) & POS_MASK, (ev >> 46) & POS_MASK)
}

/// `CSI < b ; x ; y M|m` (SGR 1006), `body` = octets entre `<` et le final.
fn parse_sgr_mouse(body: &[u8], fin: u8, n: usize) -> Parsed {
    let p: Vec<Option<u64>> = csi_params(body);
    let (Some(Some(b)), Some(Some(x)), Some(Some(y))) = (p.first(), p.get(1), p.get(2)) else {
        return Parsed::Skip(n);
    };
    let (b, x, y) = (*b, x.saturating_sub(1), y.saturating_sub(1));
    let mut mods = 0;
    if b & 4 != 0 {
        mods |= SHIFT;
    }
    if b & 8 != 0 {
        mods |= ALT;
    }
    if b & 16 != 0 {
        mods |= CTRL;
    }
    let (button, action) = if b & 64 != 0 {
        (MOUSE_WHEEL_UP + (b & 3), MOUSE_PRESS)
    } else if b & 32 != 0 {
        (b & 3, MOUSE_DRAG)
    } else if fin == b'm' {
        (b & 3, MOUSE_RELEASE)
    } else {
        (b & 3, MOUSE_PRESS)
    };
    Parsed::Key(mouse_event(button, action, x, y, mods), n)
}

/// Résultat de `Io::wait_event`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Wake {
    Input,
    Timeout,
    Signal,
}

/// Terminal vu par la VM.
pub trait Io: Send {
    /// Attend le prochain événement ; `None` = fin de l'entrée.
    fn read_key(&mut self) -> Option<u64>;
    fn put(&mut self, byte: u8);
    fn flush(&mut self);
    /// (colonnes, lignes)
    fn size(&self) -> (u16, u16);
    /// L'événement `key` est-il en attente (consommé) ? Sans bloquer ; les autres touches restent en file.
    fn take_key(&mut self, _key: u64) -> bool {
        false
    }
    /// Attend une entrée (ou la fin de l'entrée) au plus `timeout` (`None` : sans délai), ou un
    /// réveil par signal. Par défaut : l'entrée est réputée disponible.
    fn wait_event(&mut self, _timeout: Option<Duration>) -> Wake {
        Wake::Input
    }
    /// Attend au plus `timeout` que de nouveaux octets arrivent sur l'entrée, ou un réveil par
    /// signal, sans tenir compte des touches déjà en file (elles attendent leur lecteur) : sert à
    /// guetter la touche d'interruption (`take_key`) pendant une attente sans lecteur de touches.
    /// `None` : non pris en charge (ou entrée finie), l'appelant attend autrement.
    fn wait_raw(&mut self, _timeout: Option<Duration>) -> Option<Wake> {
        None
    }
    /// Rend le terminal à un programme externe (sort du mode raw), puis le reprend.
    fn suspend(&mut self) {}
    fn resume(&mut self) {}
}

/// Attend (au plus `timeout`) que `input` soit lisible ou que le tube de réveil `wake` (-1 : aucun)
/// soit écrit. Une entrée prête passe avant le tube de réveil : il est écrit à chaque événement
/// d'un job ou d'une VM enfant (des centaines de fois par seconde pendant un calcul dans un
/// conteneur) ; répondre `Signal` faisait dire à `InputReady` qu'aucune touche n'attendait, et le
/// bureau ne lisait plus rien. Le tube reste plein : l'attente suivante le videra.
#[cfg(feature = "native")]
fn poll_input(input: i32, wake: i32, timeout: Option<Duration>) -> Wake {
    let mut fds = [
        libc::pollfd {
            fd: input,
            events: libc::POLLIN,
            revents: 0,
        },
        libc::pollfd {
            fd: wake,
            events: libc::POLLIN,
            revents: 0,
        },
    ];
    let n = if wake >= 0 { 2 } else { 1 };
    let ms = timeout.map_or(-1, |t| t.as_micros().div_ceil(1000).min(i32::MAX as u128) as i32);
    // SAFETY: `n` pollfd valides.
    let r = unsafe { libc::poll(fds.as_mut_ptr(), n, ms) };
    if r == 0 {
        Wake::Timeout
    } else if r > 0 && fds[0].revents & (libc::POLLIN | libc::POLLHUP) != 0 {
        Wake::Input
    } else if r < 0 || (n == 2 && fds[1].revents & libc::POLLIN != 0) {
        Wake::Signal
    } else {
        Wake::Input
    }
}

enum Parsed {
    Key(u64, usize),
    /// séquence reconnue mais sans événement (focus, octet invalide…)
    Skip(usize),
    Incomplete,
}

fn mods_of(param: Option<u64>) -> u64 {
    match param {
        Some(m) if m >= 1 => ((m - 1) & 15) << 24,
        _ => 0,
    }
}

fn csi_params(s: &[u8]) -> Vec<Option<u64>> {
    s.split(|&b| b == b';')
        .map(|p| {
            let first = p.split(|&b| b == b':').next().unwrap_or(&[]);
            core::str::from_utf8(first).ok().and_then(|t| t.parse().ok())
        })
        .collect()
}

fn parse_csi(buf: &[u8]) -> Parsed {
    // buf[0..2] = ESC [
    let Some(end) = buf[2..].iter().position(|b| (0x40..=0x7e).contains(b)) else {
        return Parsed::Incomplete;
    };
    let fin = buf[2 + end];
    let n = 3 + end;
    if buf[2] == b'<' {
        return if fin == b'M' || fin == b'm' {
            parse_sgr_mouse(&buf[3..2 + end], fin, n)
        } else {
            Parsed::Skip(n)
        };
    }
    let params = csi_params(&buf[2..2 + end]);
    let p0 = params.first().copied().flatten();
    let m = mods_of(params.get(1).copied().flatten());
    let key = |code: u64, mods: u64| Parsed::Key(code | mods, n);
    match fin {
        b'A' => key(KEY_UP, m),
        b'B' => key(KEY_DOWN, m),
        b'C' => key(KEY_RIGHT, m),
        b'D' => key(KEY_LEFT, m),
        b'H' => key(KEY_HOME, m),
        b'F' => key(KEY_END, m),
        b'Z' => key(KEY_TAB, SHIFT),
        b'P' => key(KEY_F1, m),
        b'Q' => key(KEY_F1 + 1, m),
        b'R' => key(KEY_F1 + 2, m),
        b'S' => key(KEY_F1 + 3, m),
        b'~' => match p0 {
            Some(1 | 7) => key(KEY_HOME, m),
            Some(2) => key(KEY_INSERT, m),
            Some(3) => key(KEY_DELETE, m),
            Some(4 | 8) => key(KEY_END, m),
            Some(5) => key(KEY_PAGE_UP, m),
            Some(6) => key(KEY_PAGE_DOWN, m),
            Some(v @ 11..=15) => key(KEY_F1 + (v - 11), m),
            Some(v @ 17..=21) => key(KEY_F1 + 5 + (v - 17), m),
            Some(23) => key(KEY_F1 + 10, m),
            Some(24) => key(KEY_F1 + 11, m),
            Some(200) => key(KEY_PASTE_START, 0),
            Some(201) => key(KEY_PASTE_END, 0),
            _ => Parsed::Skip(n),
        },
        // protocole kitty : CSI code ; mods u
        b'u' => match p0 {
            Some(c) if c > 0 && c <= 0x10_ffff => key(c, m),
            _ => Parsed::Skip(n),
        },
        _ => Parsed::Skip(n),
    }
}

fn try_parse(buf: &[u8]) -> Parsed {
    let b = buf[0];
    match b {
        0x1b => {
            if buf.len() == 1 {
                return Parsed::Incomplete;
            }
            match buf[1] {
                b'[' => {
                    if buf.len() == 2 {
                        Parsed::Incomplete
                    } else {
                        parse_csi(buf)
                    }
                }
                b'O' => {
                    if buf.len() == 2 {
                        return Parsed::Incomplete;
                    }
                    let k = match buf[2] {
                        b'A' => KEY_UP,
                        b'B' => KEY_DOWN,
                        b'C' => KEY_RIGHT,
                        b'D' => KEY_LEFT,
                        b'H' => KEY_HOME,
                        b'F' => KEY_END,
                        c @ b'P'..=b'S' => KEY_F1 + u64::from(c - b'P'),
                        _ => return Parsed::Skip(3),
                    };
                    Parsed::Key(k, 3)
                }
                _ => match try_parse(&buf[1..]) {
                    Parsed::Key(k, n) => Parsed::Key(k | ALT, n + 1),
                    Parsed::Skip(n) => Parsed::Skip(n + 1),
                    Parsed::Incomplete => Parsed::Incomplete,
                },
            }
        }
        0 => Parsed::Key(u64::from(b' ') | CTRL, 1),
        9 => Parsed::Key(KEY_TAB, 1),
        13 => Parsed::Key(KEY_ENTER, 1),
        0x7f => Parsed::Key(KEY_BACKSPACE, 1),
        1..=26 => Parsed::Key(u64::from(b + 96) | CTRL, 1),
        28..=31 => Parsed::Key(u64::from(b + 64) | CTRL, 1),
        0x20..=0x7e => Parsed::Key(u64::from(b), 1),
        _ => {
            let len = match b {
                0xc2..=0xdf => 2,
                0xe0..=0xef => 3,
                0xf0..=0xf4 => 4,
                _ => return Parsed::Skip(1),
            };
            if buf.len() < len {
                return Parsed::Incomplete;
            }
            match core::str::from_utf8(&buf[..len]).ok().and_then(|s| s.chars().next()) {
                Some(c) => Parsed::Key(u64::from(c as u32), len),
                None => Parsed::Skip(1),
            }
        }
    }
}

/// Transforme un flux d'octets en événements. Un `ESC` seul reste en attente : l'appelant
/// appelle `timeout` quand plus rien n'arrive.
#[derive(Default)]
pub struct KeyDecoder {
    buf: Vec<u8>,
}

impl KeyDecoder {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn feed(&mut self, byte: u8, out: &mut Vec<u64>) {
        self.buf.push(byte);
        self.drain(out);
    }

    fn drain(&mut self, out: &mut Vec<u64>) {
        while !self.buf.is_empty() {
            match try_parse(&self.buf) {
                Parsed::Key(k, n) => {
                    out.push(k);
                    self.buf.drain(..n);
                }
                Parsed::Skip(n) => {
                    self.buf.drain(..n);
                }
                Parsed::Incomplete => break,
            }
        }
    }

    /// Y a-t-il des octets en attente d'une suite ?
    pub fn pending(&self) -> bool {
        !self.buf.is_empty()
    }

    /// Plus rien n'arrive : un `ESC` en attente est la touche Échap ; le reste est jeté.
    pub fn timeout(&mut self, out: &mut Vec<u64>) {
        if self.buf.first() == Some(&0x1b) {
            self.buf.remove(0);
            out.push(KEY_ESC);
            self.drain(out);
        } else {
            self.buf.clear();
        }
    }
}

/// Décode une chaîne d'octets complète (tests, entrée redirigée).
pub fn decode_all(bytes: &[u8]) -> Vec<u64> {
    let mut d = KeyDecoder::new();
    let mut out = Vec::new();
    for &b in bytes {
        d.feed(b, &mut out);
    }
    d.timeout(&mut out);
    out
}

/// Terminal réel : mode raw (si l'entrée est un TTY), sortie tamponnée, décodage des touches.
#[cfg(feature = "native")]
pub struct StdIo {
    decoder: KeyDecoder,
    queue: alloc::collections::VecDeque<u64>,
    out: Vec<u8>,
    saved: Option<libc::termios>,
    kitty: bool,
    eof: bool,
}

#[cfg(feature = "native")]
impl StdIo {
    /// `kitty` : demande le protocole clavier kitty (⌘, Ctrl+Maj…) si le terminal le comprend.
    pub fn new(kitty: bool) -> Self {
        let mut io = StdIo {
            decoder: KeyDecoder::new(),
            queue: Default::default(),
            out: Vec::new(),
            saved: None,
            kitty: false,
            eof: false,
        };
        // SAFETY: tcgetattr sur le descripteur 0 avec une structure initialisée par la libc.
        let orig = unsafe {
            if libc::isatty(0) == 1 {
                let mut t: libc::termios = core::mem::zeroed();
                (libc::tcgetattr(0, &mut t) == 0).then_some(t)
            } else {
                None
            }
        };
        if let Some(t) = orig {
            io.saved = Some(t);
            io.kitty = kitty;
            // collage entre balises ; protocole clavier kitty (flag 1 = désambiguïsation)
            io.enter(&t);
        }
        io
    }

    pub fn is_tty(&self) -> bool {
        self.saved.is_some()
    }

    fn restore(&mut self) {
        if let Some(t) = self.saved.take() {
            self.leave(&t);
        }
    }

    /// Réinitialise l'écran et les attributs du terminal d'origine `t`.
    fn leave(&mut self, t: &libc::termios) {
        let mut reset = Vec::new();
        if self.kitty {
            reset.extend_from_slice(b"\x1b[<u");
        }
        // souris éventuellement activée par le programme Smalltalk
        reset.extend_from_slice(b"\x1b[?1006l\x1b[?1002l\x1b[?1000l\x1b[?2004l\x1b[0m");
        let _ = std::io::stdout().write_all(&self.out);
        let _ = std::io::stdout().write_all(&reset);
        let _ = std::io::stdout().flush();
        self.out.clear();
        // SAFETY: `t` vient de tcgetattr.
        unsafe {
            libc::tcsetattr(0, libc::TCSANOW, t);
        }
    }

    /// Mode raw + balises de collage + protocole kitty, à partir des attributs d'origine `t`.
    fn enter(&mut self, t: &libc::termios) {
        let mut raw = *t;
        // SAFETY: `raw` est une copie d'une structure initialisée par tcgetattr.
        unsafe {
            libc::cfmakeraw(&mut raw);
            // garde la traduction \n -> \r\n en sortie
            raw.c_oflag |= libc::OPOST | libc::ONLCR;
            libc::tcsetattr(0, libc::TCSANOW, &raw);
        }
        self.out.extend_from_slice(b"\x1b[?2004h");
        if self.kitty {
            self.out.extend_from_slice(b"\x1b[>1u");
        }
        self.flush();
    }

    fn wait_input(&self, timeout: Duration) -> bool {
        let mut fds = libc::pollfd {
            fd: 0,
            events: libc::POLLIN,
            revents: 0,
        };
        // SAFETY: un seul pollfd valide.
        unsafe { libc::poll(&mut fds, 1, timeout.as_millis() as i32) > 0 }
    }

    /// Attend une entrée ou un signal (tube de réveil de `signal`) ; faux = réveillé par un signal.
    fn wait_input_or_signal(&self) -> bool {
        let wake = crate::signal::wake_fd();
        if wake < 0 {
            return true;
        }
        let mut fds = [
            libc::pollfd {
                fd: 0,
                events: libc::POLLIN,
                revents: 0,
            },
            libc::pollfd {
                fd: wake,
                events: libc::POLLIN,
                revents: 0,
            },
        ];
        loop {
            // SAFETY: deux pollfd valides.
            let n = unsafe { libc::poll(fds.as_mut_ptr(), 2, -1) };
            if n > 0 {
                return fds[1].revents & libc::POLLIN == 0;
            }
            if n < 0 && std::io::Error::last_os_error().kind() != std::io::ErrorKind::Interrupted {
                return true;
            }
        }
    }

    fn read_byte(&mut self) -> Option<u8> {
        let mut b = 0u8;
        loop {
            // SAFETY: lecture d'un octet dans une variable locale.
            let n = unsafe { libc::read(0, (&mut b as *mut u8).cast(), 1) };
            if n == 1 {
                return Some(b);
            }
            if n == 0 || std::io::Error::last_os_error().kind() != std::io::ErrorKind::Interrupted {
                return None;
            }
        }
    }
}

#[cfg(feature = "native")]
impl Drop for StdIo {
    fn drop(&mut self) {
        self.flush();
        self.restore();
    }
}

#[cfg(feature = "native")]
impl Io for StdIo {
    fn read_key(&mut self) -> Option<u64> {
        self.flush();
        let mut evs = Vec::new();
        loop {
            if let Some(k) = self.queue.pop_front() {
                return Some(k);
            }
            if self.eof {
                return None;
            }
            // un ESC isolé n'est reconnu qu'après un court silence
            if self.decoder.pending() && !self.wait_input(Duration::from_millis(30)) {
                self.decoder.timeout(&mut evs);
            } else if !self.decoder.pending() && !self.wait_input_or_signal() {
                return Some(KEY_SIGNAL);
            } else {
                match self.read_byte() {
                    Some(b) => self.decoder.feed(b, &mut evs),
                    None => {
                        self.eof = true;
                        self.decoder.timeout(&mut evs);
                    }
                }
            }
            self.queue.extend(evs.drain(..));
        }
    }

    fn put(&mut self, byte: u8) {
        self.out.push(byte);
        if self.out.len() >= 8192 {
            self.flush();
        }
    }

    fn flush(&mut self) {
        if !self.out.is_empty() {
            let mut o = std::io::stdout();
            let _ = o.write_all(&self.out);
            let _ = o.flush();
            self.out.clear();
        }
    }

    fn suspend(&mut self) {
        if let Some(t) = self.saved {
            self.flush();
            self.leave(&t);
        }
    }

    fn resume(&mut self) {
        if let Some(t) = self.saved {
            self.enter(&t);
        }
    }

    fn wait_event(&mut self, timeout: Option<Duration>) -> Wake {
        if !self.queue.is_empty() || self.eof || self.decoder.pending() {
            return Wake::Input;
        }
        poll_input(0, crate::signal::wake_fd(), timeout)
    }

    fn wait_raw(&mut self, timeout: Option<Duration>) -> Option<Wake> {
        if self.eof {
            return None;
        }
        Some(poll_input(0, crate::signal::wake_fd(), timeout))
    }

    fn take_key(&mut self, key: u64) -> bool {
        let mut evs = Vec::new();
        while self.wait_input(Duration::ZERO) {
            match self.read_byte() {
                Some(b) => self.decoder.feed(b, &mut evs),
                None => {
                    self.eof = true;
                    break;
                }
            }
        }
        self.queue.extend(evs.drain(..));
        match self.queue.iter().position(|&k| k == key) {
            Some(i) => {
                self.queue.remove(i);
                true
            }
            None => false,
        }
    }

    fn size(&self) -> (u16, u16) {
        // SAFETY: ioctl TIOCGWINSZ sur la sortie standard avec une structure locale.
        unsafe {
            let mut w: libc::winsize = core::mem::zeroed();
            if libc::ioctl(1, libc::TIOCGWINSZ, &mut w) == 0 && w.ws_col > 0 {
                return (w.ws_col, w.ws_row);
            }
        }
        (80, 24)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[cfg(feature = "native")]
    fn pipe() -> (i32, i32) {
        let mut fds = [0i32; 2];
        // SAFETY: tableau de deux descripteurs, rempli par pipe(2).
        assert_eq!(unsafe { libc::pipe(fds.as_mut_ptr()) }, 0);
        (fds[0], fds[1])
    }

    #[cfg(feature = "native")]
    fn put(fd: i32) {
        // SAFETY: un octet depuis une variable locale vers un descripteur ouvert.
        assert_eq!(unsafe { libc::write(fd, b"x".as_ptr().cast(), 1) }, 1);
    }

    #[cfg(feature = "native")]
    #[test]
    fn ready_input_wins_over_the_wake_pipe() {
        // une touche et le tube de réveil prêts ensemble : l'entrée d'abord (sinon `InputReady`
        // dit faux tant que les conteneurs écrivent dans le tube, et le bureau ne lit plus rien)
        let (inp, inw) = pipe();
        let (wkp, wkw) = pipe();
        let zero = Some(Duration::ZERO);
        assert_eq!(poll_input(inp, wkp, zero), Wake::Timeout);
        put(wkw);
        assert_eq!(poll_input(inp, wkp, zero), Wake::Signal);
        put(inw);
        assert_eq!(poll_input(inp, wkp, zero), Wake::Input);
        assert_eq!(poll_input(inp, -1, zero), Wake::Input);
        for fd in [inp, inw, wkp, wkw] {
            // SAFETY: descripteurs ouverts par ce test.
            unsafe { libc::close(fd) };
        }
    }

    fn k(c: char) -> u64 {
        c as u64
    }

    #[test]
    fn plain_and_control_keys() {
        assert_eq!(decode_all(b"a\r\t\x7f"), [k('a'), KEY_ENTER, KEY_TAB, KEY_BACKSPACE]);
        assert_eq!(decode_all(&[1, 5, 26]), [k('a') | CTRL, k('e') | CTRL, k('z') | CTRL]);
        assert_eq!(decode_all(&[0]), [k(' ') | CTRL]);
        assert_eq!(decode_all(&[3]), [k('c') | CTRL]);
    }

    #[test]
    fn utf8_characters() {
        assert_eq!(decode_all("é€😀".as_bytes()), [k('é'), k('€'), k('😀')]);
        assert_eq!(decode_all(&[0xff, b'x']), [k('x')]);
    }

    #[test]
    fn arrows_and_modifiers() {
        assert_eq!(decode_all(b"\x1b[A\x1b[B\x1b[C\x1b[D"), [KEY_UP, KEY_DOWN, KEY_RIGHT, KEY_LEFT]);
        assert_eq!(decode_all(b"\x1bOA\x1bOH"), [KEY_UP, KEY_HOME]);
        assert_eq!(decode_all(b"\x1b[1;5A"), [KEY_UP | CTRL]);
        assert_eq!(decode_all(b"\x1b[1;3D"), [KEY_LEFT | ALT]);
        assert_eq!(decode_all(b"\x1b[1;2C"), [KEY_RIGHT | SHIFT]);
        assert_eq!(decode_all(b"\x1b[1;6B"), [KEY_DOWN | SHIFT | CTRL]);
        assert_eq!(decode_all(b"\x1b[1;9A"), [KEY_UP | SUPER]);
        assert_eq!(decode_all(b"\x1b[Z"), [KEY_TAB | SHIFT]);
    }

    #[test]
    fn tilde_and_function_keys() {
        assert_eq!(
            decode_all(b"\x1b[3~\x1b[5~\x1b[6~\x1b[2~"),
            [KEY_DELETE, KEY_PAGE_UP, KEY_PAGE_DOWN, KEY_INSERT]
        );
        assert_eq!(decode_all(b"\x1b[1~\x1b[4~"), [KEY_HOME, KEY_END]);
        assert_eq!(decode_all(b"\x1bOP\x1b[15~\x1b[24~"), [KEY_F1, KEY_F1 + 4, KEY_F1 + 11]);
        assert_eq!(decode_all(b"\x1b[3;5~"), [KEY_DELETE | CTRL]);
        assert_eq!(decode_all(b"\x1b[1;2P"), [KEY_F1 | SHIFT]);
    }

    #[test]
    fn alt_is_an_escape_prefix() {
        assert_eq!(decode_all(b"\x1bf"), [k('f') | ALT]);
        assert_eq!(decode_all(b"\x1b\x7f"), [KEY_BACKSPACE | ALT]);
        assert_eq!(decode_all(b"\x1b\x1b[A"), [KEY_UP | ALT]);
        assert_eq!(decode_all("\u{1b}é".as_bytes()), [k('é') | ALT]);
    }

    #[test]
    fn lone_escape_needs_a_timeout() {
        let mut d = KeyDecoder::new();
        let mut out = Vec::new();
        d.feed(0x1b, &mut out);
        assert!(out.is_empty() && d.pending());
        d.timeout(&mut out);
        assert_eq!(out, [KEY_ESC]);
        assert!(!d.pending());
    }

    #[test]
    fn kitty_protocol_gives_super_and_ctrl_shift() {
        assert_eq!(decode_all(b"\x1b[97;9u"), [k('a') | SUPER]);
        assert_eq!(decode_all(b"\x1b[97;6u"), [k('a') | CTRL | SHIFT]);
        assert_eq!(decode_all(b"\x1b[13;2u"), [KEY_ENTER | SHIFT]);
        assert_eq!(decode_all(b"\x1b[97u"), [k('a')]);
        assert_eq!(decode_all(b"\x1b[97;1:3u"), [k('a')]);
    }

    #[test]
    fn paste_markers_and_ignored_sequences() {
        assert_eq!(
            decode_all(b"\x1b[200~hi\x1b[201~"),
            [KEY_PASTE_START, k('h'), k('i'), KEY_PASTE_END]
        );
        assert_eq!(decode_all(b"\x1b[I\x1b[Ox"), [k('x')]);
    }

    #[test]
    fn sgr_mouse_press_release_drag() {
        assert_eq!(decode_all(b"\x1b[<0;10;5M"), [mouse_event(MOUSE_LEFT, MOUSE_PRESS, 9, 4, 0)]);
        assert_eq!(decode_all(b"\x1b[<0;10;5m"), [mouse_event(MOUSE_LEFT, MOUSE_RELEASE, 9, 4, 0)]);
        assert_eq!(decode_all(b"\x1b[<2;1;1M"), [mouse_event(MOUSE_RIGHT, MOUSE_PRESS, 0, 0, 0)]);
        assert_eq!(decode_all(b"\x1b[<1;3;3M"), [mouse_event(MOUSE_MIDDLE, MOUSE_PRESS, 2, 2, 0)]);
        assert_eq!(decode_all(b"\x1b[<32;20;7M"), [mouse_event(MOUSE_LEFT, MOUSE_DRAG, 19, 6, 0)]);
        assert_eq!(decode_all(b"\x1b[<35;4;2M"), [mouse_event(MOUSE_NONE, MOUSE_DRAG, 3, 1, 0)]);
    }

    #[test]
    fn sgr_mouse_wheel_and_modifiers() {
        assert_eq!(decode_all(b"\x1b[<64;5;5M"), [mouse_event(MOUSE_WHEEL_UP, MOUSE_PRESS, 4, 4, 0)]);
        assert_eq!(decode_all(b"\x1b[<65;5;5M"), [mouse_event(MOUSE_WHEEL_DOWN, MOUSE_PRESS, 4, 4, 0)]);
        assert_eq!(decode_all(b"\x1b[<4;2;2M"), [mouse_event(MOUSE_LEFT, MOUSE_PRESS, 1, 1, SHIFT)]);
        assert_eq!(
            decode_all(b"\x1b[<24;2;2M"),
            [mouse_event(MOUSE_LEFT, MOUSE_PRESS, 1, 1, ALT | CTRL)]
        );
    }

    #[test]
    fn sgr_mouse_parts_and_large_positions() {
        let ev = decode_all(b"\x1b[<0;300;120M")[0];
        assert!(is_mouse(ev) && !is_mouse(KEY_UP) && !is_mouse(k('a')));
        assert_eq!(mouse_parts(ev), (MOUSE_LEFT, MOUSE_PRESS, 299, 119));
        assert_eq!(
            mouse_parts(mouse_event(MOUSE_RIGHT, MOUSE_DRAG, 99_999, 7, CTRL)),
            (MOUSE_RIGHT, MOUSE_DRAG, 16383, 7)
        );
        // l'événement reste un SmallInteger positif côté Smalltalk (< 2^62)
        assert!(mouse_event(MOUSE_WHEEL_RIGHT, MOUSE_DRAG, 16383, 16383, SUPER) < 1 << 62);
    }

    #[test]
    fn sgr_mouse_split_and_malformed() {
        let mut d = KeyDecoder::new();
        let mut out = Vec::new();
        for &b in b"\x1b[<0;1" {
            d.feed(b, &mut out);
        }
        assert!(out.is_empty() && d.pending());
        for &b in b"2;3Mx" {
            d.feed(b, &mut out);
        }
        assert_eq!(out, [mouse_event(MOUSE_LEFT, MOUSE_PRESS, 11, 2, 0), k('x')]);
        assert_eq!(decode_all(b"\x1b[<0;1Mx\x1b[<uy"), [k('x'), k('y')]);
    }

    #[test]
    fn key_code_masks_modifiers() {
        assert_eq!(key_code(KEY_UP | CTRL | SHIFT), KEY_UP);
    }
}
