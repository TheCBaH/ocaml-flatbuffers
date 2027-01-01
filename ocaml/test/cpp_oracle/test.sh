#!/bin/sh
# Compare the schema defaults seen by OCaml and by upstream C++ readers.
set -eu

flatc=${1:-flatc.ocaml}
case "$flatc" in
  /*) ;;
  *) flatc="$(pwd)/$flatc" ;;
esac

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$script_dir/../../.." && pwd)
work_dir=$(mktemp -d "${TMPDIR:-/tmp}/flatbuffers-ocaml-oracle.XXXXXX")
trap 'rm -rf "$work_dir"' EXIT HUP INT TERM

"$flatc" --cpp -o "$work_dir" "$root/ocaml/test/generated/defaults.fbs"
${CXX:-c++} -std=c++11 -I "$root/flatbuffers/include" -I "$work_dir" \
  -o "$work_dir/defaults" "$script_dir/defaults.cpp"
opam exec -- dune exec --root "$root" --ignore-promoted-rules --display=quiet \
  ocaml/test/cpp_oracle/defaults.exe -- "$work_dir/empty.bin" \
  >"$work_dir/ocaml.txt"
"$work_dir/defaults" "$work_dir/empty.bin" >"$work_dir/cpp.txt"
diff -u "$work_dir/cpp.txt" "$work_dir/ocaml.txt"

echo "Defaults match the upstream C++ reader"
