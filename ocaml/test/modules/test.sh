#!/bin/sh
# Schemas generated one module per file share the types of what they include.
set -eu

flatc=${1:-flatc.ocaml}
case "$flatc" in
  /*) ;;
  *) flatc="$(pwd)/$flatc" ;;
esac

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$script_dir/../../.." && pwd)
# Inside the project, so that it builds against the library being tested.
work_dir=$(mktemp -d "$script_dir/work-XXXXXX")
trap 'rm -rf "$work_dir" "$root/_build/default/ocaml/test/modules"' EXIT HUP INT TERM

"$flatc" --ocaml --ocaml-module-per-file -o "$work_dir/" \
  "$script_dir/shared.fbs" "$script_dir/main.fbs" "$script_dir/other.fbs"

# A schema compiled on its own gives the same module.
mkdir "$work_dir/alone"
"$flatc" --ocaml --ocaml-module-per-file -o "$work_dir/alone/" \
  "$script_dir/shared.fbs"
diff -u "$work_dir/alone/shared.ml" "$work_dir/shared.ml"
diff -u "$work_dir/alone/shared.mli" "$work_dir/shared.mli"
rm -r "$work_dir/alone"

# The flags that leave code out compile too.
for flag in --ocaml-no-object-api --ocaml-no-verifier; do
  dir="$work_dir/flags$flag"
  mkdir "$dir"
  "$flatc" --ocaml --ocaml-module-per-file "$flag" -o "$dir/" \
    "$script_dir/shared.fbs" "$script_dir/main.fbs" "$script_dir/other.fbs"
  printf '(library\n (name modules%s)\n (libraries flatbuffers))\n' \
    "$(echo "$flag" | tr - _)" >"$dir/dune"
done

cp "$script_dir/use.ml" "$work_dir/"
printf '(test\n (name use)\n (libraries flatbuffers))\n' >"$work_dir/dune"

cd "$root"
opam exec -- dune build --root . --ignore-promoted-rules --display=quiet \
  "@${work_dir#"$root"/}/all" "@${work_dir#"$root"/}/runtest"

echo "OCaml module-per-file tests passed"
