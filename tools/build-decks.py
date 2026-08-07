#!/usr/bin/env python3
"""
build-decks.py - build both capstone decks on the GitHub brand template.

    python3 tools/build-decks.py path/to/brand-template.pptx

Why a script rather than PowerPoint:

  * The brand template ships 171 layouts across 12 masters and weighs ~50 MB.
    Committing that to a public template repository twice is not reasonable.
    This keeps one master and the handful of layouts actually used, prunes the
    orphaned media, and lands both decks in a few hundred KB.

  * Slides are emitted with real <p:ph> placeholder references, so every
    position, font, size and colour is inherited from the brand layout rather
    than hard-coded. Restyling means swapping the template, not editing slides.

  * The content lives in presentation/OUTLINE.md and in DECKS below, so the
    decks are reviewable in a diff.

Standard library only.
"""

from __future__ import annotations

import re
import sys
import zipfile
from pathlib import Path
from xml.sax.saxutils import escape

REPO = Path(__file__).resolve().parent.parent
OUT_DIR = REPO / "presentation"

# Layout indices as reported by the canvas get_model / the first slide master.
# model index N corresponds to ppt/slideLayouts/slideLayout{N+1}.xml.
L_SECTION = 7
L_QUOTE = 9
L_BIGNUM = 10
L_CONTENT = 23
L_SUBTITLE = 24
L_TWO = 25
L_THREE = 26
L_IMAGE = 29
L_THANKS = 43

# Placeholder slots, read from the layouts themselves.
PH = {
    L_CONTENT:  {"header": ('body', 32), "title": ('ctrTitle', None), "body": (None, 1)},
    L_SUBTITLE: {"header": ('body', 32), "title": ('ctrTitle', None), "body": (None, 1)},
    L_SECTION:  {"title": ('ctrTitle', None)},
    L_QUOTE:    {"title": ('ctrTitle', None), "body": ('body', 10), "attrib": ('body', 11)},
    L_BIGNUM:   {"title": ('ctrTitle', None), "body": ('body', 10)},
    L_TWO:      {"header": ('body', 32), "title": ('ctrTitle', None),
                 "h1": ('body', 22), "b1": ('body', 23),
                 "h2": ('body', 36), "b2": ('body', 37)},
    L_THREE:    {"header": ('body', 32), "title": ('ctrTitle', None),
                 "h1": ('body', 36), "b1": ('body', 37),
                 "h2": ('body', 39), "b2": ('body', 40),
                 "h3": ('body', 42), "b3": ('body', 43)},
    L_THANKS:   {},
}

NS = ('xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
      'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main"')


def para(text: str) -> str:
    """One paragraph. A leading '- ' becomes a first-level bullet."""
    lvl = ""
    if text.startswith("- "):
        text, lvl = text[2:], ' lvl="1"'
    if not text:
        return f"<a:p><a:pPr{lvl}/><a:endParaRPr lang=\"en-GB\"/></a:p>"
    return (f'<a:p><a:pPr{lvl}/><a:r><a:rPr lang="en-GB" dirty="0"/>'
            f'<a:t>{escape(text)}</a:t></a:r></a:p>')


def body(text: str) -> str:
    return "".join(para(t) for t in text.split("\n"))


def shape(sid: int, name: str, ph_type, ph_idx, text: str) -> str:
    attrs = ""
    if ph_type:
        attrs += f' type="{ph_type}"'
    if ph_type in ("body",):
        attrs += ' sz="quarter"'
    if ph_idx is not None:
        attrs += f' idx="{ph_idx}"'
    return (
        f'<p:sp><p:nvSpPr><p:cNvPr id="{sid}" name="{escape(name)}"/>'
        f'<p:cNvSpPr><a:spLocks noGrp="1"/></p:cNvSpPr>'
        f'<p:nvPr><p:ph{attrs}/></p:nvPr></p:nvSpPr>'
        f'<p:spPr/><p:txBody><a:bodyPr/><a:lstStyle/>{body(text)}</p:txBody></p:sp>')


def slide_xml(layout: int, content: dict) -> str:
    slots = PH[layout]
    shapes, sid = [], 2
    for key, text in content.items():
        if key == "notes" or key not in slots or not text:
            continue
        ph_type, ph_idx = slots[key]
        shapes.append(shape(sid, f"Placeholder {sid}", ph_type, ph_idx, text))
        sid += 1
    return (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
        f'<p:sld {NS}><p:cSld><p:spTree>'
        '<p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>'
        '<p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/>'
        '<a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>'
        + "".join(shapes) +
        '</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sld>')


def notes_xml(text: str) -> str:
    return (
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
        f'<p:notes {NS}><p:cSld><p:spTree>'
        '<p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>'
        '<p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/>'
        '<a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>'
        '<p:sp><p:nvSpPr><p:cNvPr id="2" name="Notes Placeholder 1"/>'
        '<p:cNvSpPr><a:spLocks noGrp="1"/></p:cNvSpPr>'
        '<p:nvPr><p:ph type="body" idx="1"/></p:nvPr></p:nvSpPr>'
        '<p:spPr/><p:txBody><a:bodyPr/><a:lstStyle/>'
        + body(text) +
        '</p:txBody></p:sp>'
        '</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:notes>')


# ---------------------------------------------------------------------------
# Package assembly
# ---------------------------------------------------------------------------

def build(template: Path, out: Path, slides: list[tuple[int, dict]]) -> None:
    src = zipfile.ZipFile(template)

    used_layouts = sorted({lay for lay, _ in slides})
    layout_file = {lay: f"slideLayout{lay + 1}.xml" for lay in used_layouts}

    # Everything reachable from the kept layouts and the one master we keep.
    keep = {
        "docProps/app.xml", "docProps/core.xml",
        "ppt/presProps.xml", "ppt/viewProps.xml", "ppt/tableStyles.xml",
        "ppt/slideMasters/slideMaster1.xml", "ppt/theme/theme1.xml",
        "ppt/notesMasters/notesMaster1.xml",
    }
    keep |= {f"ppt/slideLayouts/{f}" for f in layout_file.values()}

    def rels_of(part: str) -> str:
        p = Path(part)
        name = f"{p.parent}/_rels/{p.name}.rels"
        try:
            return src.read(name).decode("utf-8")
        except KeyError:
            return ""

    # Walk relationships to pull in media, themes and anything else referenced.
    frontier, seen = list(keep), set()
    while frontier:
        part = frontier.pop()
        if part in seen:
            continue
        seen.add(part)
        rels = rels_of(part)
        for target in re.findall(r'Target="([^"]+)"', rels):
            if target.startswith(("http", "../../")):
                continue
            resolved = str((Path(part).parent / target).resolve()).lstrip("/")
            resolved = resolved[resolved.find("ppt/"):] if "ppt/" in resolved else resolved
            resolved = resolved.replace("docProps/../", "")
            if resolved in src.namelist() and resolved not in keep:
                # Do not drag in other masters or layouts we are dropping.
                if resolved.startswith("ppt/slideLayouts/") and resolved not in keep:
                    continue
                if resolved.startswith("ppt/slideMasters/") and resolved not in keep:
                    continue
                keep.add(resolved)
                frontier.append(resolved)

    # -- rewritten parts -----------------------------------------------------
    # Master: keep only the layout ids we still have.
    master = src.read("ppt/slideMasters/slideMaster1.xml").decode("utf-8")
    mrels = src.read("ppt/slideMasters/_rels/slideMaster1.xml.rels").decode("utf-8")
    rid2file = dict(re.findall(
        r'Id="(rId\d+)"[^>]*Target="\.\./slideLayouts/(slideLayout\d+\.xml)"', mrels))

    kept_ids, new_mrels, n = [], [], 1
    for lay in used_layouts:
        f = layout_file[lay]
        rid = next((r for r, t in rid2file.items() if t == f), None)
        if rid is None:
            raise SystemExit(f"layout {f} is not owned by slideMaster1")
        new_rid = f"rId{n}"
        n += 1
        kept_ids.append(f'<p:sldLayoutId id="{2147483648 + n}" r:id="{new_rid}"/>')
        new_mrels.append(
            f'<Relationship Id="{new_rid}" Type="http://schemas.openxmlformats.org/'
            f'officeDocument/2006/relationships/slideLayout" Target="../slideLayouts/{f}"/>')
    theme_rid = f"rId{n}"
    new_mrels.append(
        f'<Relationship Id="{theme_rid}" Type="http://schemas.openxmlformats.org/'
        f'officeDocument/2006/relationships/theme" Target="../theme/theme1.xml"/>')

    master = re.sub(r"<p:sldLayoutIdLst>.*?</p:sldLayoutIdLst>",
                    "<p:sldLayoutIdLst>" + "".join(kept_ids) + "</p:sldLayoutIdLst>",
                    master, flags=re.S)

    master_rels = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
                   '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/'
                   'relationships">' + "".join(new_mrels) + "</Relationships>")

    # Layout rels: point at the one master, keep media.
    layout_rels = {}
    for lay in used_layouts:
        f = layout_file[lay]
        orig = rels_of(f"ppt/slideLayouts/{f}")
        parts, k = [], 1
        parts.append(f'<Relationship Id="rId{k}" Type="http://schemas.openxmlformats.org/'
                     f'officeDocument/2006/relationships/slideMaster" '
                     f'Target="../slideMasters/slideMaster1.xml"/>')
        for rid, typ, tgt in re.findall(
                r'Id="(rId\d+)" Type="([^"]+)" Target="([^"]+)"', orig):
            if typ.endswith("/slideMaster"):
                continue
            k += 1
            parts.append(f'<Relationship Id="rId{k}" Type="{typ}" Target="{tgt}"/>')
        layout_rels[f] = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
                          '<Relationships xmlns="http://schemas.openxmlformats.org/package/'
                          '2006/relationships">' + "".join(parts) + "</Relationships>")
        # rewrite rIds inside the layout xml to match
        lx = src.read(f"ppt/slideLayouts/{f}").decode("utf-8")
        layout_file[lay] = f  # unchanged
        keep.add(f"ppt/slideLayouts/{f}")

    # presentation.xml
    pres = src.read("ppt/presentation.xml").decode("utf-8")
    prels = ['<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/'
             'officeDocument/2006/relationships/slideMaster" '
             'Target="slideMasters/slideMaster1.xml"/>']
    sld_ids = []
    for i in range(len(slides)):
        rid = f"rId{100 + i}"
        sld_ids.append(f'<p:sldId id="{256 + i}" r:id="{rid}"/>')
        prels.append(f'<Relationship Id="{rid}" Type="http://schemas.openxmlformats.org/'
                     f'officeDocument/2006/relationships/slide" '
                     f'Target="slides/slide{i + 1}.xml"/>')
    for rid, typ, tgt in [("rId90", "notesMaster", "notesMasters/notesMaster1.xml"),
                          ("rId91", "presProps", "presProps.xml"),
                          ("rId92", "viewProps", "viewProps.xml"),
                          ("rId93", "theme", "theme/theme1.xml"),
                          ("rId94", "tableStyles", "tableStyles.xml")]:
        prels.append(f'<Relationship Id="{rid}" Type="http://schemas.openxmlformats.org/'
                     f'officeDocument/2006/relationships/{typ}" Target="{tgt}"/>')

    pres = re.sub(r"<p:sldMasterIdLst>.*?</p:sldMasterIdLst>",
                  '<p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/>'
                  '</p:sldMasterIdLst>', pres, flags=re.S)
    pres = re.sub(r"<p:notesMasterIdLst>.*?</p:notesMasterIdLst>",
                  '<p:notesMasterIdLst><p:notesMasterId r:id="rId90"/></p:notesMasterIdLst>',
                  pres, flags=re.S)
    if "<p:sldIdLst>" in pres:
        pres = re.sub(r"<p:sldIdLst>.*?</p:sldIdLst>",
                      "<p:sldIdLst>" + "".join(sld_ids) + "</p:sldIdLst>", pres, flags=re.S)
    else:
        pres = pres.replace("</p:sldMasterIdLst>",
                            "</p:sldMasterIdLst><p:sldIdLst>" + "".join(sld_ids)
                            + "</p:sldIdLst>")
    pres_rels = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
                 '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/'
                 'relationships">' + "".join(prels) + "</Relationships>")

    # -- write ---------------------------------------------------------------
    media = sorted(p for p in keep if p.startswith(("ppt/media/", "ppt/embeddings/")))
    overrides = []
    ct = ('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
          '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
          '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.'
          'relationships+xml"/><Default Extension="xml" ContentType="application/xml"/>'
          '<Default Extension="png" ContentType="image/png"/>'
          '<Default Extension="jpeg" ContentType="image/jpeg"/>'
          '<Default Extension="jpg" ContentType="image/jpeg"/>'
          '<Default Extension="gif" ContentType="image/gif"/>'
          '<Default Extension="svg" ContentType="image/svg+xml"/>'
          '<Default Extension="wdp" ContentType="image/vnd.ms-photo"/>'
          '<Default Extension="emf" ContentType="image/x-emf"/>')
    P = "application/vnd.openxmlformats-officedocument.presentationml"
    overrides.append(f'<Override PartName="/ppt/presentation.xml" ContentType="{P}.presentation.main+xml"/>')
    overrides.append(f'<Override PartName="/ppt/slideMasters/slideMaster1.xml" ContentType="{P}.slideMaster+xml"/>')
    overrides.append(f'<Override PartName="/ppt/notesMasters/notesMaster1.xml" ContentType="{P}.notesMaster+xml"/>')
    overrides.append('<Override PartName="/ppt/theme/theme1.xml" ContentType="application/vnd.openxmlformats-officedocument.theme+xml"/>')
    overrides.append(f'<Override PartName="/ppt/presProps.xml" ContentType="{P}.presProps+xml"/>')
    overrides.append(f'<Override PartName="/ppt/viewProps.xml" ContentType="{P}.viewProps+xml"/>')
    overrides.append(f'<Override PartName="/ppt/tableStyles.xml" ContentType="{P}.tableStyles+xml"/>')
    overrides.append('<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>')
    overrides.append('<Override PartName="/docProps/app.xml" ContentType="application/vnd.openxmlformats-officedocument.extended-properties+xml"/>')
    for f in layout_file.values():
        overrides.append(f'<Override PartName="/ppt/slideLayouts/{f}" ContentType="{P}.slideLayout+xml"/>')
    for i in range(len(slides)):
        overrides.append(f'<Override PartName="/ppt/slides/slide{i + 1}.xml" ContentType="{P}.slide+xml"/>')
    for i, (_, c) in enumerate(slides):
        if c.get("notes"):
            overrides.append(f'<Override PartName="/ppt/notesSlides/notesSlide{i + 1}.xml" '
                             f'ContentType="{P}.notesSlide+xml"/>')
    ct += "".join(overrides) + "</Types>"

    out.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
        zf.writestr("[Content_Types].xml", ct)
        # Written fresh rather than copied: the template's version references
        # a thumbnail, custom properties and a classification-label part that
        # are not carried over, and a dangling relationship makes the whole
        # package unreadable.
        zf.writestr("_rels/.rels",
                    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
                    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/'
                    'relationships">'
                    '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/'
                    'officeDocument/2006/relationships/officeDocument" '
                    'Target="ppt/presentation.xml"/>'
                    '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/'
                    '2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>'
                    '<Relationship Id="rId3" Type="http://schemas.openxmlformats.org/'
                    'officeDocument/2006/relationships/extended-properties" '
                    'Target="docProps/app.xml"/>'
                    '</Relationships>')
        for p in ("docProps/app.xml", "docProps/core.xml", "ppt/presProps.xml",
                  "ppt/viewProps.xml", "ppt/tableStyles.xml", "ppt/theme/theme1.xml",
                  "ppt/notesMasters/notesMaster1.xml"):
            zf.writestr(p, src.read(p))
        nm_rels = rels_of("ppt/notesMasters/notesMaster1.xml")
        if nm_rels:
            nm_rels = re.sub(r'Target="\.\./theme/theme\d+\.xml"',
                             'Target="../theme/theme1.xml"', nm_rels)
            zf.writestr("ppt/notesMasters/_rels/notesMaster1.xml.rels", nm_rels)

        zf.writestr("ppt/presentation.xml", pres)
        zf.writestr("ppt/_rels/presentation.xml.rels", pres_rels)
        zf.writestr("ppt/slideMasters/slideMaster1.xml", master)
        zf.writestr("ppt/slideMasters/_rels/slideMaster1.xml.rels", master_rels)

        for lay in used_layouts:
            f = layout_file[lay]
            zf.writestr(f"ppt/slideLayouts/{f}", src.read(f"ppt/slideLayouts/{f}"))
            zf.writestr(f"ppt/slideLayouts/_rels/{f}.rels", layout_rels[f])

        for i, (lay, content) in enumerate(slides):
            zf.writestr(f"ppt/slides/slide{i + 1}.xml", slide_xml(lay, content))
            rels = [f'<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/'
                    f'officeDocument/2006/relationships/slideLayout" '
                    f'Target="../slideLayouts/{layout_file[lay]}"/>']
            if content.get("notes"):
                rels.append(f'<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/'
                            f'officeDocument/2006/relationships/notesSlide" '
                            f'Target="../notesSlides/notesSlide{i + 1}.xml"/>')
                zf.writestr(f"ppt/notesSlides/notesSlide{i + 1}.xml",
                            notes_xml(content["notes"]))
                zf.writestr(f"ppt/notesSlides/_rels/notesSlide{i + 1}.xml.rels",
                            '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
                            '<Relationships xmlns="http://schemas.openxmlformats.org/package/'
                            '2006/relationships"><Relationship Id="rId1" '
                            'Type="http://schemas.openxmlformats.org/officeDocument/2006/'
                            'relationships/notesMaster" '
                            'Target="../notesMasters/notesMaster1.xml"/></Relationships>')
            zf.writestr(f"ppt/slides/_rels/slide{i + 1}.xml.rels",
                        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
                        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/'
                        'relationships">' + "".join(rels) + "</Relationships>")

        for p in media:
            zf.writestr(p, src.read(p))

    size = out.stat().st_size
    print(f"{out.relative_to(REPO)}: {len(slides)} slides, "
          f"{len(used_layouts)} layouts, {len(media)} media, {size / 1024:.0f} KB")


# ---------------------------------------------------------------------------
# Content
# ---------------------------------------------------------------------------

from decks_content import PARTICIPANT, TRAINER  # noqa: E402


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit("usage: build-decks.py <brand-template.pptx>")
    tmpl = Path(sys.argv[1]).expanduser()
    if not tmpl.exists():
        sys.exit(f"template not found: {tmpl}")
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    build(tmpl, OUT_DIR / "trainer-solution-deck.pptx", TRAINER)
    build(tmpl, OUT_DIR / "participant-template.pptx", PARTICIPANT)
