#!/bin/sh
# Round trip random objects through upstream's JSON reader and writer:
# OCaml buffer -> JSON -> flatc buffer -> OCaml object -> OCaml buffer -> JSON
set -eu

flatc=${1:-flatc.ocaml}
case "$flatc" in
  /*) ;;
  *) flatc="$(pwd)/$flatc" ;;
esac

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$script_dir/../../.." && pwd)
work_dir=$(mktemp -d "${TMPDIR:-/tmp}/flatbuffers-ocaml-interop.XXXXXX")
trap 'rm -rf "$work_dir"' EXIT HUP INT TERM
mkdir "$work_dir/ocaml" "$work_dir/json" "$work_dir/flatc" \
  "$work_dir/repacked" "$work_dir/json_repacked"

interop() {
  opam exec -- dune exec --root "$root" --ignore-promoted-rules \
    --display=quiet ocaml/test/interop/interop.exe -- "$@"
}

# to_json SCHEMA INPUT_DIR PREFIX OUTPUT_DIR
to_json() {
  "$flatc" --json --strict-json --raw-binary --no-warnings \
    -I "$root/flatbuffers/tests/include_test" -o "$4" "$1" -- "$2/$3"_*
}

interop write "$work_dir/ocaml"

for kind in \
  "monster:$root/flatbuffers/tests/monster_test.fbs" \
  "struct_vectors:$root/ocaml/test/generated/struct_vectors.fbs" \
  "required:$root/ocaml/test/generated/required.fbs"; do
  prefix=${kind%%:*}
  schema=${kind#*:}
  to_json "$schema" "$work_dir/ocaml" "$prefix" "$work_dir/json"
  "$flatc" -b --no-warnings -I "$root/flatbuffers/tests/include_test" \
    -o "$work_dir/flatc" "$schema" "$work_dir/json/$prefix"_*.json
done

interop check "$work_dir/flatc" "$work_dir/repacked"

for kind in \
  "monster:$root/flatbuffers/tests/monster_test.fbs" \
  "struct_vectors:$root/ocaml/test/generated/struct_vectors.fbs" \
  "required:$root/ocaml/test/generated/required.fbs"; do
  to_json "${kind#*:}" "$work_dir/repacked" "${kind%%:*}" \
    "$work_dir/json_repacked"
done
diff -r "$work_dir/json" "$work_dir/json_repacked"

echo "Random objects round trip through flatc JSON"
