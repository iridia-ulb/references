#!/bin/bash
set -eu
set -o pipefail

QPDF_OPTIONS="--compress-streams=y --object-streams=generate --recompress-flate --compression-level=9"
GS_OPTIONS="-dPDFSETTINGS=/ebook -dCompatibilityLevel=1.5 -dAutoRotatePages=/None -dPrinted=false -dNOPLATFONTS -dSAFER -dEmbedAllFonts=true"

for filename in "$@"; do
    echo Before: $(du -h "$filename")
    BEFORE_SIZE=$(stat -c%s "$filename")
    # Ubuntu's Ghostscript AppArmor profile restricts workspace files by extension.
    GS_OUTPUT=$(mktemp --suffix=.pdf -- "$filename-tmp-XXXXXX")
    trap 'rm -f -- "$GS_OUTPUT"' EXIT
    gs -q -dNOPAUSE -dBATCH -sDEVICE=pdfwrite $GS_OPTIONS -sOutputFile="$GS_OUTPUT" "$filename"
    echo After gs: $(du -h "$GS_OUTPUT")
    qpdf $QPDF_OPTIONS "$GS_OUTPUT" "$filename-tmp2"
    echo After qpdf: $(du -h "$filename-tmp2")
    AFTER_SIZE=$(stat -c%s "$filename-tmp2")
    if (( BEFORE_SIZE > AFTER_SIZE)); then
        if ! mv "$filename-tmp2" "$filename"; then
            echo "$0: cannot overwrite $filename" >&2
            exit 1
        fi
        echo "$0: Success !"
    fi
    rm -f -- "$GS_OUTPUT" "$filename-tmp2"
    trap - EXIT
done
