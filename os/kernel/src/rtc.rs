//! Wall clock: the CMOS real-time clock, read once at boot (seconds since the Unix epoch, UTC as
//! QEMU and VirtualBox keep it by default); the time then advances with the monotonic clock.
//! After that read its ports (0x70-0x71) and line 8 are left to Smalltalk (`CmosClock`,
//! `os/st/hardware.st`, #619) unless `rustdrv=rtc`.

use crate::cpu::{inb, outb};

fn cmos(reg: u8) -> u8 {
    outb(0x70, reg);
    inb(0x71)
}

fn updating() -> bool {
    cmos(0x0A) & 0x80 != 0
}

fn read_all() -> [u8; 7] {
    while updating() {
        core::hint::spin_loop();
    }
    [cmos(0x00), cmos(0x02), cmos(0x04), cmos(0x07), cmos(0x08), cmos(0x09), cmos(0x32)]
}

/// Days from 1970-01-01 to the civil date (proleptic Gregorian).
pub fn days_from_civil(y: i64, m: u32, d: u32) -> i64 {
    let y = if m <= 2 { y - 1 } else { y };
    let era = y.div_euclid(400);
    let yoe = y - era * 400;
    let mp = (i64::from(m) + 9) % 12;
    let doy = (153 * mp + 2) / 5 + i64::from(d) - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    era * 146_097 + doe - 719_468
}

/// Seconds since the Unix epoch.
pub fn unix_seconds() -> i64 {
    // two equal reads: not in the middle of an update
    let mut r = read_all();
    loop {
        let again = read_all();
        if again == r {
            break;
        }
        r = again;
    }
    let status_b = cmos(0x0B);
    let bcd = status_b & 0x04 == 0;
    let conv = |v: u8| if bcd { (v & 0x0F) + (v >> 4) * 10 } else { v };
    let [s, mi, h, d, mo, y, c] = r;
    let pm = h & 0x80 != 0;
    let mut hour = conv(h & 0x7F);
    if status_b & 0x02 == 0 {
        // 12-hour clock
        hour %= 12;
        if pm {
            hour += 12;
        }
    }
    let century = if c != 0 && c != 0xFF { i64::from(conv(c)) } else { 20 };
    let year = century * 100 + i64::from(conv(y));
    days_from_civil(year, u32::from(conv(mo)), u32::from(conv(d))) * 86_400
        + i64::from(hour) * 3600
        + i64::from(conv(mi)) * 60
        + i64::from(conv(s))
}
