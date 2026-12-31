#!/bin/sh
# Output generated with and without the OCaml flags compiles, and the flags omit
# what they name.
set -eu

flatc=${1:-flatc.ocaml}
case "$flatc" in
  /*) ;;
  *) flatc="$(pwd)/$flatc" ;;
esac

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$script_dir/../../.." && pwd)
generated="$root/ocaml/test/generated"
upstream="$root/flatbuffers"
# Inside the project, so that it builds against the library being tested.
work_dir=$(mktemp -d "$script_dir/work-XXXXXX")
trap 'rm -rf "$work_dir" "$root/_build/default/ocaml/test/flags"' EXIT HUP INT TERM

generate() {
  dir="$work_dir/$1"
  shift
  mkdir "$dir"
  "$flatc" --ocaml "$@" -I "$upstream/tests/include_test" -o "$dir" \
    "$upstream/samples/monster.fbs" "$upstream/tests/monster_test.fbs" \
    "$upstream/tests/arrays_test.fbs" "$upstream/tests/64bit/test_64bit.fbs" \
    "$generated"/*.fbs "$script_dir/cycles.fbs"
  cp "$script_dir/cycles_use.ml" "$dir"
  printf '(library\n (name flags_%s)\n (libraries flatbuffers))\n' \
    "$(basename "$dir")" >"$dir/dune"
}

# absent DIR PATTERN
absent() {
  if grep -q -- "$2" "$work_dir/$1"/*.ml "$work_dir/$1"/*.mli; then
    echo "$1: unexpected '$2'" >&2
    exit 1
  fi
}

generate default
generate no_object_api --ocaml-no-object-api
generate no_verifier --ocaml-no-verifier
generate neither --ocaml-no-object-api --ocaml-no-verifier

for dir in no_object_api neither; do
  for pattern in "type obj" "val unpack" "val pack " "val default_obj"; do
    absent "$dir" "$pattern"
  done
done
for dir in no_verifier neither; do
  for pattern in "val verify" "val root_verified" "Flatbuffers\.Verifier"; do
    absent "$dir" "$pattern"
  done
done

cd "$root"
opam exec -- dune build --root . --ignore-promoted-rules --display=quiet \
  "@${work_dir#"$root"/}/all"

echo "OCaml generator flag tests passed"
