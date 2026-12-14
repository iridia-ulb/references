#!/bin/bash
set -euo pipefail

input=${1:?Usage: test-compress.sh input.pdf}
script_dir=$(cd -- "$(dirname -- "$0")" && pwd)
test_dir=$(mktemp -d)
trap 'rm -rf -- "$test_dir"' EXIT

mkdir "$test_dir/bin"
cat > "$test_dir/bin/gs" <<'EOF'
#!/bin/bash
set -u
if [[ ${FAIL_GS:-0} == 1 ]]; then
    echo "Simulated Ghostscript failure" >&2
    exit 42
fi

output=
for arg in "$@"; do
    case "$arg" in
        -sOutputFile=*) output=${arg#-sOutputFile=} ;;
    esac
done
if [[ $output != *.pdf ]]; then
    echo "Ghostscript output does not have a .pdf extension: $output" >&2
    exit 1
fi
exec "$REAL_GS" "$@"
EOF
chmod +x "$test_dir/bin/gs"
export REAL_GS
REAL_GS=$(command -v gs)

check_no_temp() {
    if compgen -G "$test_dir/$1-tmp-*.pdf" > /dev/null ||
       compgen -G "$test_dir/$1-qpdf-*.pdf" > /dev/null; then
        echo "Temporary file was not removed for $1" >&2
        exit 1
    fi
}

cp -- "$input" "$test_dir/input.pdf"
printf 'existing file\n' > "$test_dir/input.pdf-tmp.pdf"
printf 'existing file\n' > "$test_dir/input.pdf-tmp2"
PATH="$test_dir/bin:$PATH" "$script_dir/compress.sh" "$test_dir/input.pdf"
qpdf --check "$test_dir/input.pdf"
if [[ $(cat "$test_dir/input.pdf-tmp.pdf") != "existing file" ]]; then
    echo "An existing PDF was overwritten" >&2
    exit 1
fi
if [[ $(cat "$test_dir/input.pdf-tmp2") != "existing file" ]]; then
    echo "An existing qpdf output was overwritten" >&2
    exit 1
fi
check_no_temp input.pdf

gs -q -dNOPAUSE -dBATCH -sDEVICE=pdfwrite -sOutputFile="$test_dir/seed.pdf" \
    -c '/Helvetica findfont 12 scalefont setfont 2000 { 50 700 moveto (Compressible regression test text) show } repeat showpage'
qpdf --stream-data=uncompress --object-streams=disable "$test_dir/seed.pdf" "$test_dir/mode.pdf"
chmod 0640 "$test_dir/mode.pdf"
before=$(stat -c%s "$test_dir/mode.pdf")
PATH="$test_dir/bin:$PATH" "$script_dir/compress.sh" "$test_dir/mode.pdf"
after=$(stat -c%s "$test_dir/mode.pdf")
if (( after >= before )); then
    echo "Expected the test PDF to be compressed" >&2
    exit 1
fi
if [[ $(stat -c%a "$test_dir/mode.pdf") != 640 ]]; then
    echo "Compression changed the input file's permissions" >&2
    exit 1
fi
qpdf --check "$test_dir/mode.pdf"
check_no_temp mode.pdf

cp -- "$input" "$test_dir/failure.pdf"
status=0
FAIL_GS=1 PATH="$test_dir/bin:$PATH" "$script_dir/compress.sh" "$test_dir/failure.pdf" || status=$?
if [[ $status != 42 ]]; then
    echo "Expected Ghostscript failure to stop compression, got exit status $status" >&2
    exit 1
fi
cmp -- "$input" "$test_dir/failure.pdf"
check_no_temp failure.pdf

cat > "$test_dir/bin/qpdf" <<'EOF'
#!/bin/bash
printf 'partial output\n' > "${@: -1}"
echo "Simulated qpdf failure" >&2
exit 43
EOF
chmod +x "$test_dir/bin/qpdf"
cp -- "$input" "$test_dir/qpdf-failure.pdf"
status=0
PATH="$test_dir/bin:$PATH" "$script_dir/compress.sh" "$test_dir/qpdf-failure.pdf" || status=$?
if [[ $status != 43 ]]; then
    echo "Expected qpdf failure to stop compression, got exit status $status" >&2
    exit 1
fi
cmp -- "$input" "$test_dir/qpdf-failure.pdf"
check_no_temp qpdf-failure.pdf
