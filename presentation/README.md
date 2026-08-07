# Presentation

| File | What it is |
| --- | --- |
| `OUTLINE.md` | Content source of truth, in markdown. Edit this first. |
| `trainer-solution-deck.pptx` | 19 slides. The debrief walkthrough, a week after submission. |
| `participant-template.pptx` | 5 slides. Starting point for Challenge 10. |

Both are built on the official GitHub brand template — Mona Sans, GitHub green palette, real
placeholder inheritance. Every slide carries speaker notes.

## Rebuilding

```bash
python3 tools/build-decks.py path/to/brand-template.pptx
```

Content lives in `tools/decks_content.py`; packaging in `tools/build-decks.py`. Standard library
only, no PowerPoint required.

Edit `OUTLINE.md`, mirror the change into `decks_content.py`, rebuild.

## Why a build script

The brand template ships 171 layouts across 12 masters and weighs ~50 MB. Committing that twice to
a public template repository is not reasonable.

The script keeps one master, only the layouts actually used, and the media those reference —
**50 MB → 3.1 MB and 27 KB**. Slides are emitted with real `<p:ph>` placeholder references, so
position, font, size and colour are all inherited rather than hard-coded. Restyling is a matter of
swapping the template, not editing slides.

It also means the deck content is reviewable in a diff, which a binary is not.

## Verifying a rebuild

```bash
soffice --headless --convert-to pdf --outdir /tmp presentation/*.pptx
```

If a deck fails to convert, the package has a dangling relationship — usually a part referenced by
`_rels/.rels` or a layout that was pruned.

To check for text overflow, which is the failure mode when editing copy:

```bash
pdftotext -bbox -r 72 /tmp/trainer-solution-deck.pdf - \
  | grep -o 'yMax="[0-9.]*"' | sort -t'"' -k2 -g | tail -1
```

Anything past ~90% of slide height is running off the bottom. The large-type layouts
(`Large number & statement`, `Quote`) hold far less text than they look like they should —
put the detail in the speaker notes instead.
