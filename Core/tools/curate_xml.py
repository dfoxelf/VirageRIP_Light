#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Alexander Eichhorn
# SPDX-License-Identifier: GPL-3.0-only
# Windows port contributions; original authorship and license notices follow.

"""curate_xml.py — build the curated Gutenprint XML data tree for TirageRIP.

Reads the verbatim upstream tree (Core/src/xml), keeps only the <printer>
entries listed in data/printers.txt, follows every reference those printers
make (model base= chains and media/inkGroup/inputSlots/... src= attributes)
and copies the resulting file set to the output directory, preserving the
upstream relative paths the C loaders use (escp2/model/model_N.xml, ...).

Per-file overlays applied to the copies (the upstream tree is never edited):
  * media files get, in every <paper>, a copy of its first <ink> block
    renamed name="custom" (the media lookup asserts that a block for the
    selected InkSet exists);
  * ink files that define InkID="Extended" inksets get an extra
    <InkList name="custom"> with no initSequence/deinitSequence, holding a
    copy of the first list's <Shades> and all of its inksets. Selecting
    InkSet=custom prints without the OEM black-switch (IK) remote command.

Outputs: the tree, a manifest (path + sha256 + size), and a report listing
per driver the model id, base chain, ink file and Extended inksets (usable
RawChannels values). Exit status is non-zero on any missing file, duplicate
driver/name, or malformed XML.

Standard library only.
"""
import argparse
import hashlib
import os
import re
import shutil
import sys
import xml.etree.ElementTree as ET

NS = "{http://gimp-print.sourceforge.net/xsd/gp.xsd-1.0}"
EXTRA = None


def locate(src_root, rel):
    """Path of a data-relative file: the TirageRIP overlay wins over upstream."""
    if EXTRA:
        cand = os.path.join(EXTRA, rel)
        if os.path.isfile(cand):
            return cand
    return os.path.join(src_root, rel)
ALWAYS = [
    "escp2/inks/defaultblack.xml",   # escp2-channels.c stpi_escp2_get_default_black_inkset()
    "papers/standard.xml",           # print-papers.c
    "dither/matrix-1x1.xml",         # print-dither-matrices.c
    "dither/matrix-2x1.xml",
    "dither/matrix-4x1.xml",
]
SRC_ELEMENTS = ("media", "inputSlots", "mediaSizes", "printerWeaves",
                "qualityPresets", "resolutions", "inkGroup")


def die(msg):
    sys.stderr.write("curate_xml: " + msg + "\n")
    sys.exit(1)


def read_printers_list(path):
    drivers = []
    with open(path) as f:
        for line in f:
            line = line.split("#", 1)[0].strip()
            if line:
                drivers.append(line)
    if len(drivers) != len(set(drivers)):
        die("duplicate driver ids in " + path)
    return drivers


def local(tag):
    return tag.split("}", 1)[1] if tag.startswith("{") else tag


def parse(path):
    try:
        return ET.parse(path).getroot()
    except ET.ParseError as e:
        die("malformed XML %s: %s" % (path, e))


def filter_printers_xml(src_file, drivers, out_file):
    """Emit printers/escp2.xml with all <parameters> blocks and only the
    selected <printer> elements, re-emitting the original text of each
    printer element so attributes and comments survive verbatim."""
    text = open(src_file, encoding="utf-8").read()
    root = parse(src_file)
    by_driver = {}
    for pr in root.iter(NS + "printer"):
        by_driver[pr.get("driver")] = pr
    # (driver and name checks happen after overlay fragments are merged)

    # Textual split: everything up to the first <printer, the printer
    # elements, and the tail after the last printer element.
    printer_re = re.compile(r'[ \t]*<printer\b[^>]*?(?:/>|>.*?</printer>)[ \t]*\n', re.S)
    matches = list(printer_re.finditer(text))
    if not matches:
        die("no <printer> elements found in " + src_file)
    head = text[:matches[0].start()]
    tail = text[matches[-1].end():]
    keep = []
    for m in matches:
        drv = re.search(r'driver="([^"]+)"', m.group(0)).group(1)
        if drv in drivers:
            keep.append(m.group(0))
    body = "".join(keep)
    if EXTRA and os.path.isdir(os.path.join(EXTRA, "printers")):
        for frag in sorted(os.listdir(os.path.join(EXTRA, "printers"))):
            if not frag.endswith(".xml"):
                continue
            ftext = open(os.path.join(EXTRA, "printers", frag), encoding="utf-8").read()
            for m in printer_re.finditer(ftext):
                drv = re.search(r'driver="([^"]+)"', m.group(0)).group(1)
                if drv in drivers:
                    body += m.group(0)
                    by_driver[drv] = ET.fromstring(m.group(0).strip())
    missing = [d for d in drivers if d not in by_driver]
    if missing:
        die("unknown driver ids: " + ", ".join(missing))
    names = [by_driver[d].get("name") for d in drivers]
    if len(names) != len(set(names)):
        die("duplicate printer long names among selected drivers")
    # Sanity: the head must still contain every <parameters> block.
    if "<parameters" in text and "<parameters" not in head:
        die("expected <parameters> blocks before the first <printer> element")
    with open(out_file, "w", encoding="utf-8", newline="\n") as f:
        f.write(head + body + tail)
    return {d: by_driver[d].get("model") for d in drivers}


def closure(src_root, models):
    """Return (files, chains) where files is the set of data-relative paths
    reachable from the model files, and chains maps model id -> base chain."""
    files = set()
    chains = {}
    for model in sorted(set(models.values()), key=int):
        chain = []
        queue = ["escp2/model/model_%s.xml" % model]
        while queue:
            rel = queue.pop(0)
            if rel in files and rel in chain:
                continue
            path = locate(src_root, rel)
            if not os.path.isfile(path):
                die("referenced file missing: %s (model %s)" % (rel, model))
            files.add(rel)
            root = parse(path)
            node = root.find(NS + "escp2Model")
            if node is None:
                die("no <escp2Model> in " + rel)
            if rel.startswith("escp2/model/"):
                chain.append(rel)
            base = node.get("base")
            if base:
                queue.append(base)
            for child in node:
                if local(child.tag) in SRC_ELEMENTS and child.get("src"):
                    files.add(child.get("src"))
                    if not os.path.isfile(locate(src_root, child.get("src"))):
                        die("referenced file missing: %s (from %s)" % (child.get("src"), rel))
        chains[model] = chain
    return files, chains


def extended_inksets(path):
    """[(inkset name, channel count)] for InkID="Extended" inksets, in file order."""
    out = []
    root = parse(path)
    for inklist in root.iter(NS + "InkList"):
        for inkname in inklist.findall(NS + "InkName"):
            if inkname.get("InkID") == "Extended":
                n = 0
                chans = inkname.find(NS + "Channels")
                if chans is not None:
                    for ch in chans.findall(NS + "channel"):
                        n += len(ch.findall(NS + "subchannel"))
                aux = inkname.find(NS + "AuxChannels")
                if aux is not None:
                    for ch in aux.findall(NS + "channel"):
                        n += len(ch.findall(NS + "subchannel"))
                out.append((inklist.get("name"), inkname.get("name"), n))
        break  # first InkList only: the others repeat the same inksets
    return out


def add_custom_inklist(text, rel):
    """Append <InkList name="custom"> (no init sequences) built from the
    first InkList's <Shades> and Extended inksets. Returns the new text or
    None if the file has no Extended inkset."""
    if 'InkID="Extended"' not in text:
        return None
    if 'name="custom"' in text:
        return None
    m = re.search(r'<InkList\b.*?</InkList>', text, re.S)
    if not m:
        die("no <InkList> in " + rel)
    first = m.group(0)
    shades = re.search(r'[ \t]*<Shades>.*?</Shades>[ \t]*\n', first, re.S)
    # Copy every inkset of the first list (not only the Extended ones): the
    # driver's InkType default must be a non-raw inkset, and the PPD color
    # path needs the OEM inksets too. Only the init/deinit sequences differ.
    inknames = re.findall(r'[ \t]*<InkName\b[^>]*>.*?</InkName>[ \t]*\n', first, re.S)
    if not any('InkID="Extended"' in x for x in inknames):
        die("Extended inkset not found textually in " + rel)
    block = ('\n<!-- TirageRIP: custom ink sets. No initSequence, so no OEM black-switch\n'
             '     (IK) or ink-set remote command is emitted; the printer keeps its\n'
             '     current black selection. Raw N-channel printing uses these inksets. -->\n'
             '<InkList translate="text" name="custom" text="Custom ink set (no black switch)">\n'
             + (shades.group(0) if shades else "")
             + "".join(inknames)
             + '</InkList>\n')
    end = text.rfind("</escp2InkGroup>")
    if end < 0:
        die("no </escp2InkGroup> in " + rel)
    return text[:end] + block + text[end:]


def add_custom_media_ink(text, rel):
    """For every <paper> block, append a copy of its first <ink> block renamed
    to name="custom", so the media lookup (escp2-papers.c, which asserts that
    an <ink name=InkSet> block exists) succeeds when InkSet=custom. Returns
    the new text or None if the file has no <ink> blocks."""
    if '<ink ' not in text:
        return None
    if 'name="custom"' in text:
        return None
    paper_re = re.compile(r'(<paper\b[^>]*>)(.*?)(</paper>)', re.S)
    ink_re = re.compile(r'([ \t]*)<ink\b([^>]*)>(.*?)</ink>[ \t]*\n', re.S)

    def fix_paper(m):
        body = m.group(2)
        im = ink_re.search(body)
        if not im:
            return m.group(0)
        indent, attrs, inner = im.group(1), im.group(2), im.group(3)
        attrs = re.sub(r'name="[^"]*"', 'name="custom"', attrs, count=1)
        attrs = re.sub(r'text="[^"]*"', 'text="Custom ink set"', attrs, count=1)
        block = '%s<ink%s>%s</ink>\n' % (indent, attrs, inner)
        if not body.endswith('\n'):
            body += '\n'
        return m.group(1) + body + block + m.group(3)

    new = paper_re.sub(fix_paper, text)
    return new


def add_dry_feature(text, rel):
    """Printers whose media file declares the PlatenGap feature (the modern
    photo/pro models) also accept the DR (drying time per pass) and PH (paper
    thickness) remote commands; Epson's own P600/P800/P900/Pro drivers expose
    both. Declare the features so the driver activates the parameters (they
    are only sent when a job sets them)."""
    if '<feature name="PlatenGap"/>' not in text:
        return None
    add = ''.join('\n<feature name="%s"/>' % f for f in ("ScanDryTime", "PaperThickness")
                  if 'name="%s"' % f not in text)
    if not add:
        return None
    return text.replace('<feature name="PlatenGap"/>', '<feature name="PlatenGap"/>' + add, 1)


def add_tirage_paper(text, rel):
    """Add a paper named "Tirage": a copy of the file's Plain paper (or its
    first paper) without the PaperMedia and PrintMethod parameters. The
    driver then sends no MI media id and no print-method code, so a printer
    that picks its black ink from the media id (P800, P600, R3000...) never
    switches on its own and keeps its panel paper setting, which is what
    QuadToneRIP does (its P800 job header is JS/JH/SN only). TirageRIP jobs
    use this paper unless one is named explicitly."""
    if '<paper ' not in text or 'name="Tirage"' in text:
        return None
    paper_re = re.compile(r'<paper\b[^>]*>.*?</paper>\n?', re.S)
    blocks = list(paper_re.finditer(text))
    src = next((m for m in blocks if re.search(r'name="Plain"', m.group(0).split('>', 1)[0])), blocks[0])
    block = src.group(0)
    head, body = block.split('>', 1)
    head = re.sub(r'\s*translate="[^"]*"', '', head)
    head = re.sub(r'name="[^"]*"', 'name="Tirage"', head, count=1)
    head = re.sub(r'text="[^"]*"', 'text="TirageRIP (no media id)"', head, count=1)
    body = re.sub(r'[ \t]*<parameter type="integer" name="(PaperMedia|PrintMethod)">[^<]*</parameter>[ \t]*\n', '', body)
    body = re.sub(r'[ \t]*<resolution name="[^"]*">\s*</resolution>[ \t]*\n', '', body)
    new_block = head + '>' + body
    if not new_block.endswith('\n'):
        new_block += '\n'
    return text[:src.end()] + new_block + text[src.end():]


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", required=True, help="upstream src/xml tree")
    ap.add_argument("--printers", required=True, help="data/printers.txt")
    ap.add_argument("--out", required=True, help="output data directory")
    ap.add_argument("--manifest", required=True)
    ap.add_argument("--report", required=True)
    ap.add_argument("--no-custom-inklist", action="store_true")
    ap.add_argument("--extra", help="TirageRIP overlay tree (same layout; printers/*.xml fragments are merged)")
    args = ap.parse_args()
    global EXTRA
    EXTRA = args.extra

    drivers = read_printers_list(args.printers)
    os.makedirs(os.path.join(args.out, "printers"), exist_ok=True)
    models = filter_printers_xml(os.path.join(args.src, "printers", "escp2.xml"),
                                 drivers, os.path.join(args.out, "printers", "escp2.xml"))
    files, chains = closure(args.src, models)
    files.update(ALWAYS)
    for rel in ALWAYS:
        if not os.path.isfile(locate(args.src, rel)):
            die("required file missing: " + rel)

    # Copy (with overlays), then remove stale files from a previous run.
    written = {"printers/escp2.xml"}
    for rel in sorted(files):
        src = locate(args.src, rel)
        dst = os.path.join(args.out, rel)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        if rel.startswith("escp2/inks/"):
            text = open(src, encoding="utf-8").read()
            new = None
            if rel == "escp2/inks/pro_ultrachrome_k3v4.xml":
                # Place the upstream PhysicalCMYK entry inside the Photo Black list.
                new = re.sub(
                    r'(</InkList>)(\n\n <InkName[^>]*name="PhysicalCMYK"[^>]*>.*?</InkName>)',
                    r'\2\n\1', text, count=1, flags=re.S,
                )
                text = new
            if not args.no_custom_inklist:
                new = add_custom_inklist(text, rel) or new
            if new is not None:
                with open(dst, "w", encoding="utf-8", newline="\n") as f:
                    f.write(new)
                parse(dst)  # must still be well-formed
                written.add(rel)
                continue
        if rel.startswith("escp2/media/"):
            text = open(src, encoding="utf-8").read()
            dry = add_dry_feature(text, rel)
            if dry is not None:
                text = dry
            new = None if args.no_custom_inklist else add_custom_media_ink(text, rel)
            if new is None and dry is not None:
                new = text
            # the TirageRIP paper is cloned after the custom ink block exists
            tp = add_tirage_paper(new if new is not None else text, rel)
            if tp is not None:
                new = tp
            if new is not None:
                with open(dst, "w", encoding="utf-8", newline="\n") as f:
                    f.write(new)
                parse(dst)
                written.add(rel)
                continue
        shutil.copy2(src, dst)
        written.add(rel)
    for dirpath, _dirs, names in os.walk(args.out):
        for n in names:
            rel = os.path.relpath(os.path.join(dirpath, n), args.out).replace(os.sep, "/")
            if rel not in written and n != ".DS_Store":
                os.remove(os.path.join(dirpath, n))

    # Manifest
    with open(args.manifest, "w", encoding="utf-8", newline="\n") as f:
        for rel in sorted(written):
            p = os.path.join(args.out, rel)
            f.write("%s  %s  %d\n" % (sha256_file(p), rel, os.path.getsize(p)))

    # Report: per driver, model, base chain, ink file, Extended inksets.
    with open(args.report, "w", encoding="utf-8", newline="\n") as f:
        f.write("# driver  model  base-chain  ink-file  extended-inksets(name:channels)\n")
        for d in drivers:
            model = models[d]
            chain = chains[model]
            ink = None
            for rel in chain:
                node = parse(os.path.join(args.out, rel)).find(NS + "escp2Model")
                g = node.find(NS + "inkGroup")
                if g is not None and g.get("src"):
                    ink = g.get("src")
                    break
            ext = extended_inksets(os.path.join(args.out, ink)) if ink else []
            f.write("%s  %s  %s  %s  %s\n" % (
                d, model, " > ".join(os.path.basename(c) for c in chain), ink or "-",
                " ".join("%s:%d" % (n, c) for _l, n, c in ext) or "NONE"))
    print("curated %d printers, %d files -> %s" % (len(drivers), len(written), args.out))


if __name__ == "__main__":
    main()
