#!/usr/bin/env bash
# build-books.sh: builds the books in docs/books (DocBook 4.5, the format of
# ooRexx's own books) as PDFs and HTML, with ooRexx's documentation tools:
# bldoc_orx's hldoc2pdf and hldoc2HTML, which highlight the Rexx listings
# with the Rexx Parser that comes with ooRexx (extensions/parser, RFE #878:
# parser.cls and parser/ next to rexx, ooRexx r13570 or later).
#
#   scripts/build-books.sh                    # every book -> $OUT/<book>.pdf,
#                                             # $OUT/<book>-html/ (and .zip)
#   BOOKS=dotnetref scripts/build-books.sh    # one of them
#   DIAGRAMS=1 scripts/build-books.sh         # also regenerate the syntax
#                                             # diagrams (images/*.svg) from
#                                             # their .ebnf, in the clone
#
# Needs:
#   DOCS_SVN    a checkout of ooRexx's docs/trunk (default $WORK/docSVN): its
#               tools/bldoc_orx, its oorexx/en-US (the books' Common_Content)
#               and, for DIAGRAMS=1, tools/RailRoadDiagrams (rr.war);
#                 svn co https://svn.code.sf.net/p/oorexx/code-0/docs/trunk docSVN
#               or only what the PDFs and HTML need (2 MB; the CI does this):
#                 svn export .../docs/trunk/tools/bldoc_orx docSVN/tools/bldoc_orx
#                 svn export .../docs/trunk/oorexx docSVN/oorexx
#   REXX_PARSER for DIAGRAMS=1 only: a copy of the Rexx Parser's repository
#               (default $WORK/rexx-parser), for its bin/ebnf2svg.rex, which
#               ooRexx does not ship; it runs alone, and the books never see it
#   rexx, xsltproc, the DocBook 4.5 DTD and the DocBook XSL stylesheets
#   (Debian/Ubuntu: docbook-xml docbook-xsl), Apache FOP (fop) and Java;
#   fonts-liberation for the fonts the stylesheets ask for.
#
# $WORK is the clone's parent folder. The books are built in a scratch copy
# ($WORK/books-build): the docs tree that bldoc_orx expects (oorexx/ and the
# books side by side) and a copy of bldoc_orx, which writes its work files
# into its own folder. The repository is never written, but for DIAGRAMS=1.
#
# Licensed under the Apache License, Version 2.0.
set -euo pipefail
REPO=$(cd "$(dirname "$0")/.." && pwd)
WORK=${REXXNET_WORK:-$(cd "$REPO/.." && pwd)}
DOCS_SVN=${DOCS_SVN:-$WORK/docSVN}
REXX_PARSER=${REXX_PARSER:-$WORK/rexx-parser}
OUT=${OUT:-$WORK/books}
STAGE=${STAGE:-$WORK/books-build}
BOOKS=${BOOKS:-"dotnetref dotnetcookbook"}

for need in "$DOCS_SVN/tools/bldoc_orx/hldocprep.rex" "$DOCS_SVN/oorexx/en-US/Legal_Notice.xml"; do
  [ -f "$need" ] || { echo "build-books.sh: $need not found (see the comments at the top)" >&2; exit 2; }
done
for tool in rexx xsltproc fop java zip; do
  command -v $tool >/dev/null || { echo "build-books.sh: $tool not on the PATH" >&2; exit 2; }
done
# Only ooRexx's own Parser: nothing of another copy on REXX_PATH, or the two
# mix (oorexx-bridges, CONVENTIONS.md, "The Rexx Parser is ooRexx's own")
PARSER=$(cd "$(dirname "$(command -v rexx)")" && pwd)/parser.cls
[ -f "$PARSER" ] || { echo "build-books.sh: no $PARSER: an ooRexx with its Parser is needed (r13570 or later)" >&2; exit 2; }
if [ -n "${REXX_PATH:-}" ]; then
  for d in ${REXX_PATH//:/ }; do
    [ -f "$d/parser.cls" ] && [ "$(cd "$d" && pwd)/parser.cls" != "$PARSER" ] &&
      { echo "build-books.sh: another Rexx Parser on REXX_PATH ($d): remove it" >&2; exit 2; }
  done
fi
echo "build-books.sh: the Rexx Parser of ooRexx $(rexx -v 2>&1 | sed -n 's/.* \(r[0-9]*\)$/\1/p' | head -1): $PARSER"

if [ "${DIAGRAMS:-0}" = 1 ]; then
  RR=$DOCS_SVN/tools/RailRoadDiagrams
  for ebnf in "$REPO"/docs/books/*/en-US/images/*.ebnf; do
    [ -f "$ebnf" ] || continue
    rm -f "$(dirname "$ebnf")"/*.svg
    REXX_PATH="$RR${REXX_PATH:+:$REXX_PATH}" rexx "$REXX_PARSER/bin/ebnf2svg.rex" \
      --rr "$RR/rr-1.67-java8/rr.war" "${ebnf%.ebnf}" >/dev/null
    echo "build-books.sh: diagrams of $(basename "$ebnf") regenerated"
  done
fi

rm -rf "$STAGE"
mkdir -p "$STAGE/docs" "$OUT"
cp -r "$DOCS_SVN/oorexx" "$STAGE/docs/oorexx"
cp -r "$DOCS_SVN/tools/bldoc_orx" "$STAGE/bldoc"
( cd "$STAGE/bldoc"
  rm -rf .svn bldoc.env work_folder/* fo_files/* log_files/* pdf_files/* html_folders/* hl-styles \
         pdf-hl.xsl html-hl.xsl rexx-highlights.xsl rexx-highlights-html.xsl
  # the HTML pages' header names ooRexx's books ("Open Object Rexx"): ours
  sed -i.bak 's|<xsl:variable name="clean_title">[^<]*<|<xsl:variable name="clean_title">ooRexx and .NET<|' \
    xhtml-common.xsl && rm -f xhtml-common.xsl.bak )

# the edition: today, and the commit the books come from; the version: the
# latest release tag, when the clone has the tags (else the .ent's)
commit=$(git -C "$REPO" rev-parse --short HEAD 2>/dev/null || echo unknown)
edition="$(date +%Y.%m.%d) (commit $commit)"
version=$(git -C "$REPO" describe --tags --abbrev=0 --match 'v*' 2>/dev/null | sed 's/^v//' || true)

for book in $BOOKS; do
  [ -d "$REPO/docs/books/$book/en-US" ] || { echo "build-books.sh: no book $book in docs/books" >&2; exit 2; }
  cp -r "$REPO/docs/books/$book" "$STAGE/docs/$book"
  rm -f "$STAGE/docs/$book/en-US/images/"*.ebnf
  sed -i.bak "s|<!ENTITY EDITION \"[^\"]*\">|<!ENTITY EDITION \"$edition\">|" "$STAGE/docs/$book/en-US/$book.ent"
  [ -z "$version" ] || sed -i.bak "s|<!ENTITY VERSION \"[^\"]*\">|<!ENTITY VERSION \"$version\">|" "$STAGE/docs/$book/en-US/$book.ent"
  rm -f "$STAGE/docs/$book/en-US/$book.ent.bak"
done

cd "$STAGE/bldoc"
rexx docpath.rex "$STAGE/docs" >/dev/null
# our books are not in ooRexx's SVN: docprep must not ask svn for their revision
cat > "$STAGE/noSvn.rex" <<'EOF'
props = .properties~load("bldoc.env")
do book over arg(1)~space~makeArray(" ")
  props~setLogical(book~lower, .false)
end
props~save("bldoc.env")
EOF
rexx "$STAGE/noSvn.rex" "$BOOKS"
for book in $BOOKS; do
  log="$STAGE/$book.log"
  if ! rexx hldoc2pdf.rex "$book" >"$log" 2>&1 || [ ! -f "pdf_files/$book.pdf" ]; then
    tail -30 "$log" >&2
    echo "build-books.sh: $book failed (log: $log)" >&2
    exit 1
  fi
  foplog="log_files/$book.log"           # FOP's own log
  if grep -qE 'SEVERE|ERROR' "$log" "$foplog"; then
    grep -hE 'SEVERE|ERROR' "$log" "$foplog" | head -20 >&2
    echo "build-books.sh: $book has errors (logs: $log, $STAGE/bldoc/$foplog)" >&2
    exit 1
  fi
  cp "pdf_files/$book.pdf" "$OUT/$book.pdf"
  # the HTML: hldoc2HTML on the work files hldocprep left (chunked, one page
  # per section), as a folder and a zip
  if ! rexx hldoc2HTML.rex >>"$log" 2>&1 || [ ! -f "html_folders/$book/index.html" ]; then
    tail -30 "$log" >&2
    echo "build-books.sh: the HTML of $book failed (log: $log)" >&2
    exit 1
  fi
  rm -rf "$OUT/$book-html" "$OUT/$book-html.zip"
  cp -r "html_folders/$book" "$OUT/$book-html"
  (cd "$OUT" && zip -qr "$book-html.zip" "$book-html")
  echo "build-books.sh: $OUT/$book.pdf ($(grep -c '\[WARN\]' "$foplog" || true) FOP warnings, as ooRexx's books have; log: $STAGE/bldoc/$foplog)"
done
