#!/usr/bin/env python3
"""Writes os/kernel/src/font.rs: an 8 x 16 bitmap of the printable ASCII characters, drawn from
st/fonts/JetBrainsMono-Regular.ttf (SIL Open Font License, st/fonts/LICENSE-JetBrainsMono-OFL.txt)
and thresholded, for the kernel's fatal-error screen. Needs Pillow. Usage: python3 font.py"""
import os
from PIL import Image, ImageDraw, ImageFont

root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "..")
font = ImageFont.truetype(os.path.join(root, "st/fonts/JetBrainsMono-Regular.ttf"), 13)
W, H = 8, 16
rows = []
for c in range(32, 127):
    im = Image.new("L", (W, H), 0)
    d = ImageDraw.Draw(im)
    adv = font.getlength(chr(c))
    # the cap height from row 2, descenders down to row 14
    d.text(((W - adv) / 2, -2), chr(c), font=font, fill=255)
    glyph = []
    for y in range(H):
        bits = 0
        for x in range(W):
            if im.getpixel((x, y)) >= 100:
                bits |= 0x80 >> x
        glyph.append(bits)
    rows.append((c, glyph))
out = ["//! 8 x 16 bitmap of the printable ASCII characters (32-126), one byte per row, the leftmost",
       "//! pixel in the high bit. Written by `tools/font.py` from JetBrains Mono (SIL Open Font License,",
       "//! `st/fonts/LICENSE-JetBrainsMono-OFL.txt`): do not edit.",
       "",
       "pub const WIDTH: usize = 8;",
       "pub const HEIGHT: usize = 16;",
       "",
       "#[rustfmt::skip]",
       "pub static GLYPHS: [[u8; 16]; 95] = ["]
for c, g in rows:
    out.append("    [" + ", ".join("0x%02x" % v for v in g) + "], // " + repr(chr(c)))
out.append("];")
open(os.path.join(root, "os/kernel/src/font.rs"), "w").write("\n".join(out) + "\n")
