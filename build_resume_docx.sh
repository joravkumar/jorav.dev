#!/usr/bin/env bash
# Build resume.docx from resume.tex.
#
# Two problems to solve:
#   1. Content. The resume's custom macros render via tabular*, which pandoc
#      turns into tables (and \resumeProductHeading it drops outright). We
#      override those macros with flat, paragraph-based equivalents for the
#      docx pass only, so resume.tex stays the single source for PDF and DOCX.
#   2. Appearance. pandoc's stock docx styling looks nothing like the PDF, so
#      we generate a reference.docx carrying the LaTeX look: Century Gothic
#      (the Avant Garde Gothic design TeX Gyre Adventor also derives from, and
#      one Word actually ships), the #1E50A0 accent, small-caps section
#      headings with the rule beneath, 0.5in margins, tight list spacing.
set -euo pipefail

SRC="${1:-resume.tex}"
OUT="${2:-resume.docx}"
FONT="${RESUME_DOCX_FONT:-Century Gothic}"
ACCENT="1E50A0"   # matches \definecolor{accent}{RGB}{30,80,160}

WORK="$(mktemp -d -t resume_docx)"
trap 'rm -rf "$WORK"' EXIT

# ---------- 1. preprocess the .tex ----------
python3 - "$SRC" "$WORK/resume.tex" <<'PY'
import re, sys

src, dst = sys.argv[1], sys.argv[2]
tex = open(src, encoding="utf-8").read()

overrides = r"""
% ---- docx-only macro overrides (injected by build_resume_docx.sh) ----
\renewcommand{\resumeItem}[1]{\item #1}
\renewcommand{\resumeSubHeadingListStart}{}
\renewcommand{\resumeSubHeadingListEnd}{}
\renewcommand{\resumeItemListStart}{\begin{itemize}}
\renewcommand{\resumeItemListEnd}{\end{itemize}}
\renewcommand{\resumeSubheading}[4]{\par\textbf{#1} | #2\par\textit{#3} | #4\par}
\renewcommand{\resumeProductHeading}[1]{\par #1\par}
\renewcommand{\resumeEducation}[4]{\item \textbf{#1} | \textit{#2} | #3 | #4}
% ---------------------------------------------------------------------
"""
tex = tex.replace(r"\begin{document}", overrides + "\n" + r"\begin{document}", 1)

# Split the heading block so the name and the contact line become separate
# paragraphs; pandoc would otherwise fuse them with a <w:br/> and we could not
# style them independently.
tex = tex.replace(r"{\huge \scshape Jorav} \\[4pt]",
                  "{\\huge \\scshape Jorav}\n\\end{center}\n\\begin{center}", 1)

# pandoc leaks $\cdot$ into docx as an OMML math element and drops \textbar
# entirely. Substitute the literal glyphs before it parses.
tex = tex.replace(r"\quad$\cdot$\quad", " · ").replace(r"$\cdot$", "·")
tex = re.sub(r"\\textbar\\?\s*", "| ", tex)
tex = re.sub(r"^\s*\\small\s*$", "", tex, flags=re.M)

open(dst, "w", encoding="utf-8").write(tex)
PY

# ---------- 2. build the reference.docx ----------
pandoc -o "$WORK/ref.docx" --print-default-data-file reference.docx
mkdir -p "$WORK/ref" && (cd "$WORK/ref" && unzip -q "$WORK/ref.docx")

python3 - "$WORK/ref" "$FONT" "$ACCENT" <<'PY'
import re, sys

refdir, font, accent = sys.argv[1], sys.argv[2], sys.argv[3]

def patch(path, fn):
    p = f"{refdir}/word/{path}"
    x = open(p, encoding="utf-8").read()
    open(p, "w", encoding="utf-8").write(fn(x))

def restyle(x, style_id, pPr=None, rPr=None, drop=()):
    """Replace the pPr/rPr blocks of one w:style."""
    m = re.search(r'<w:style [^>]*w:styleId="%s".*?</w:style>' % style_id, x, re.S)
    assert m, style_id
    s = m.group(0)
    for tag in drop:
        s = re.sub(r"<w:%s\b.*?</w:%s>|<w:%s\b[^>]*/>" % (tag, tag, tag), "", s, flags=re.S)
    if pPr is not None:
        s = re.sub(r"<w:pPr>.*?</w:pPr>", "", s, flags=re.S)
        s = s.replace("</w:style>", pPr + "</w:style>")
    if rPr is not None:
        s = re.sub(r"<w:rPr>.*?</w:rPr>", "", s, flags=re.S)
        s = s.replace("</w:style>", rPr + "</w:style>")
    return x[:m.start()] + s + x[m.end():]

FONTS = ('<w:rFonts w:ascii="{f}" w:hAnsi="{f}" w:cs="{f}" w:eastAsia="{f}"/>').format(f=font)

def styles(x):
    # Document-wide defaults: 10pt body, 1.04 line spread, no paragraph gap.
    x = re.sub(r"<w:rPrDefault>.*?</w:rPrDefault>",
               "<w:rPrDefault><w:rPr>%s<w:sz w:val=\"20\"/><w:szCs w:val=\"20\"/>"
               "<w:lang w:val=\"en-US\"/></w:rPr></w:rPrDefault>" % FONTS, x, flags=re.S)
    x = re.sub(r"<w:pPrDefault>.*?</w:pPrDefault>",
               '<w:pPrDefault><w:pPr><w:spacing w:before="0" w:after="0" '
               'w:line="250" w:lineRule="auto"/></w:pPr></w:pPrDefault>', x, flags=re.S)

    x = restyle(x, "Normal",
                pPr='<w:pPr><w:spacing w:before="0" w:after="0" w:line="250" w:lineRule="auto"/></w:pPr>',
                rPr="<w:rPr>%s<w:sz w:val=\"20\"/><w:szCs w:val=\"20\"/></w:rPr>" % FONTS)

    # itemsep=3pt between bullets / paragraphs.
    x = restyle(x, "BodyText",
                pPr='<w:pPr><w:spacing w:before="0" w:after="60"/></w:pPr>')
    x = restyle(x, "FirstParagraph",
                pPr='<w:pPr><w:spacing w:before="0" w:after="60"/></w:pPr>')
    x = restyle(x, "Compact",
                pPr='<w:pPr><w:spacing w:before="0" w:after="60"/></w:pPr>')

    # {\huge \scshape Jorav}, centered.
    x = restyle(x, "Title",
                pPr='<w:pPr><w:spacing w:before="0" w:after="60" w:line="240" '
                    'w:lineRule="auto"/><w:contextualSpacing/><w:jc w:val="center"/></w:pPr>',
                rPr="<w:rPr>%s<w:smallCaps/><w:sz w:val=\"44\"/><w:szCs w:val=\"44\"/></w:rPr>" % FONTS)

    # The \small contact line. Subtitle is basedOn Title, so it inherits both
    # the list numbering (which would bullet the line) and smallCaps (which
    # would shout the email address) -- both have to be switched off.
    x = restyle(x, "Subtitle", drop=("numPr",),
                pPr='<w:pPr><w:spacing w:before="0" w:after="0"/><w:jc w:val="center"/></w:pPr>',
                rPr='<w:rPr>%s<w:smallCaps w:val="0"/><w:sz w:val="18"/>'
                    '<w:szCs w:val="18"/></w:rPr>' % FONTS)

    # \titleformat: \scshape\large\color{accent} + \titlerule[0.8pt].
    # titlespacing {0pt}{9pt}{4pt} -> before=180 after=80 twips.
    x = restyle(x, "Heading1",
                pPr='<w:pPr><w:keepNext/><w:keepLines/>'
                    '<w:spacing w:before="180" w:after="80"/>'
                    '<w:pBdr><w:bottom w:val="single" w:sz="6" w:space="2" w:color="%s"/></w:pBdr>'
                    '<w:outlineLvl w:val="0"/></w:pPr>' % accent,
                rPr='<w:rPr>%s<w:smallCaps/><w:color w:val="%s"/>'
                    '<w:sz w:val="24"/><w:szCs w:val="24"/></w:rPr>' % (FONTS, accent))

    x = restyle(x, "Hyperlink",
                rPr='<w:rPr><w:color w:val="%s"/><w:u w:val="single"/></w:rPr>' % accent)
    return x

def document(x):
    # letterpaper + 0.5in margins, matching \textwidth 7.5in on 8.5in.
    # pandoc's stock reference doc carries no pgSz/pgMar, so insert rather
    # than replace, and keep pgSz before pgMar (schema requires that order).
    page = ('<w:pgSz w:w="12240" w:h="15840"/>'
            '<w:pgMar w:top="720" w:right="720" w:bottom="720" w:left="720" '
            'w:header="0" w:footer="0" w:gutter="0"/>')
    x = re.sub(r"<w:pgSz[^>]*/>|<w:pgMar[^>]*/>", "", x)
    assert "<w:sectPr>" in x, "no sectPr in reference document.xml"
    return x.replace("<w:sectPr>", "<w:sectPr>" + page, 1)

patch("styles.xml", styles)
patch("document.xml", document)
PY

(cd "$WORK/ref" && zip -q -r -X "$WORK/reference.docx" .)

# ---------- 3. convert ----------
pandoc "$WORK/resume.tex" -f latex -t docx --standalone \
  --reference-doc="$WORK/reference.docx" -o "$WORK/out.docx"

# ---------- 4. apply Title/Subtitle to the heading block ----------
mkdir -p "$WORK/out" && (cd "$WORK/out" && unzip -q "$WORK/out.docx")

python3 - "$WORK/out/word/document.xml" <<'PY'
import re, sys

p = sys.argv[1]
x = open(p, encoding="utf-8").read()

paras = list(re.finditer(r"<w:p\b.*?</w:p>", x, re.S))
def text(p): return "".join(re.findall(r"<w:t[^>]*>(.*?)</w:t>", p.group(0), re.S))

def set_style(p, style):
    s = p.group(0)
    s = re.sub(r"<w:pStyle[^>]*/>", "", s)
    if "<w:pPr>" in s:
        return re.sub(r"<w:pPr>", '<w:pPr><w:pStyle w:val="%s"/>' % style, s, count=1)
    return re.sub(r"(<w:p\b[^>]*>)", r'\1<w:pPr><w:pStyle w:val="%s"/></w:pPr>' % style, s, count=1)

edits = []
for p in paras:
    t = text(p)
    if "Jorav" in t and len(t.strip()) < 20 and not edits:
        edits.append((p, "Title"))
    elif "80543" in t and len(edits) == 1:
        edits.append((p, "Subtitle"))
        break
assert len(edits) == 2, "heading block not found: %r" % [text(p) for p in paras[:3]]

for p, style in reversed(edits):
    x = x[:p.start()] + set_style(p, style) + x[p.end():]

open(p_ := sys.argv[1], "w", encoding="utf-8").write(x)
PY

(cd "$WORK/out" && zip -q -r -X "$WORK/final.docx" .)
cp "$WORK/final.docx" "$OUT"
echo "wrote $OUT  (font: $FONT, accent: #$ACCENT)"
