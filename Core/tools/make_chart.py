#!/usr/bin/env python3
"""Write an ink-separation chart PDF for TirageRIP's Ink Calibration Mode.

Rows are inks 1..N in the queue's chart order (*TirageCalInkOrder); each row
is a 21-step ramp from nothing to the full drop. The pixel encoding is the
one the driver decodes (docs/calibration-mode.md): red names inks 1..8
(127 191 223 239 247 251 253 254), blue names inks 9..16 with the same
values when red is 255, green is the inverse amount, background is ink 1 at
zero. The image is tagged sRGB and embedded losslessly, so macOS's PDF path
delivers the values unchanged.

usage: make_chart.py N OUT.pdf [--ppi 300] [--steps 21] [--labels "K C M ..."]
"""
import sys, zlib, argparse

def build(n, steps, ppi):
    cell_w = int(0.35 * ppi); cell_h = int(0.45 * ppi); gap = int(0.08 * ppi); margin = int(0.25 * ppi)
    w = margin * 2 + steps * cell_w; h = margin * 2 + n * (cell_h + gap)
    bg = (127, 255, 255)
    rows = []
    for y in range(h):
        row = bytearray()
        r_ink = (y - margin) // (cell_h + gap) if y >= margin else -1
        in_cell = 0 <= r_ink < n and (y - margin) % (cell_h + gap) < cell_h
        for x in range(w):
            if in_cell and margin <= x < margin + steps * cell_w:
                s = (x - margin) // cell_w
                g = 255 - round(255 * s / (steps - 1))
                ink = r_ink + 1
                if ink <= 8:
                    px = (255 - (128 >> (ink - 1)), g, 255)
                else:
                    px = (255, g, 255 - (128 >> (ink - 9)))
            else:
                px = bg
            row += bytes(px)
        rows.append(bytes(row))
    return w, h, b''.join(rows)

def pdf(path, w, h, rgb, ppi):
    try:
        icc = open('/System/Library/ColorSync/Profiles/sRGB Profile.icc', 'rb').read()
    except OSError:
        icc = None
    objs = []
    def add(b): objs.append(b); return len(objs)
    pw, ph = 612, 792
    iw, ih = w * 72.0 / ppi, h * 72.0 / ppi
    scale = min(1.0, (pw - 36) / iw, (ph - 36) / ih); iw *= scale; ih *= scale
    cs = "/DeviceRGB"
    if icc:
        z = zlib.compress(icc)
        k = add(b"<< /N 3 /Length %d /Filter /FlateDecode >>\nstream\n" % len(z) + z + b"\nendstream")
        cs = "[/ICCBased %d 0 R]" % k
    img = zlib.compress(rgb, 9)
    n_img = add(("<< /Type /XObject /Subtype /Image /Width %d /Height %d /ColorSpace %s /BitsPerComponent 8 /Filter /FlateDecode /Interpolate false /Length %d >>\nstream\n" % (w, h, cs, len(img))).encode() + img + b"\nendstream")
    content = ("q %f 0 0 %f %f %f cm /Im0 Do Q" % (iw, ih, (pw - iw) / 2, (ph - ih) / 2)).encode()
    n_c = add(b"<< /Length %d >>\nstream\n" % len(content) + content + b"\nendstream")
    n_pages = len(objs) + 2
    n_page = add(("<< /Type /Page /Parent %d 0 R /MediaBox [0 0 %d %d] /Resources << /XObject << /Im0 %d 0 R >> >> /Contents %d 0 R >>" % (n_pages, pw, ph, n_img, n_c)).encode())
    add(("<< /Type /Pages /Kids [%d 0 R] /Count 1 >>" % n_page).encode())
    n_cat = add(("<< /Type /Catalog /Pages %d 0 R >>" % n_pages).encode())
    out = bytearray(b"%PDF-1.5\n"); offs = []
    for i, o in enumerate(objs):
        offs.append(len(out)); out += b"%d 0 obj\n" % (i + 1) + o + b"\nendobj\n"
    xref = len(out); out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objs) + 1)
    for o in offs: out += b"%010d 00000 n \n" % o
    out += b"trailer\n<< /Size %d /Root %d 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objs) + 1, n_cat, xref)
    open(path, 'wb').write(out)

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('inks', type=int); ap.add_argument('out')
    ap.add_argument('--ppi', type=int, default=300); ap.add_argument('--steps', type=int, default=21)
    a = ap.parse_args()
    if not 1 <= a.inks <= 16: sys.exit("inks must be 1..16")
    w, h, rgb = build(a.inks, a.steps, a.ppi)
    pdf(a.out, w, h, rgb, a.ppi)
    print("wrote %s: %d inks x %d steps, %dx%d px at %d ppi" % (a.out, a.inks, a.steps, w, h, a.ppi))

if __name__ == '__main__':
    main()
