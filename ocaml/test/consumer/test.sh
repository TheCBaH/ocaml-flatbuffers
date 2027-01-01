#!/bin/sh
# Install the packages into a temporary prefix and build a project outside the
# repository against them.
set -eu

case ${1:-} in
  js | wasm) packages=flatbuffers,flatbuffers-jsoo ;;
  melange) packages=flatbuffers-melange ;;
  *) echo "usage: $0 js|wasm|melange" >&2; exit 2 ;;
esac
kind=$1

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$script_dir/../../.." && pwd)
work_dir=$(mktemp -d "${TMPDIR:-/tmp}/flatbuffers-ocaml-consumer.XXXXXX")
trap 'rm -rf "$work_dir" "$root/$build_dir"' EXIT HUP INT TERM

# A build directory outside the source tree leaves its paths in dune-package.
build_dir=_build_consumer
cd "$root"
# A local switch is not found from outside the repository.
OPAMSWITCH=$(opam switch show)
export OPAMSWITCH
opam exec -- dune build -p "$packages" --build-dir "$build_dir" \
  --promote-install-files=false @install
opam exec -- dune install -p "$packages" --build-dir "$build_dir" \
  --prefix "$work_dir/prefix" --display=quiet

project="$work_dir/project"
mkdir "$project"
# Written here: a checked-in dune-project would hide ocaml/.ocamlformat.
case $kind in
  js) printf '(lang dune 3.8)\n' ;;
  wasm) printf '(lang dune 3.17)\n' ;;
  melange) printf '(lang dune 3.8)\n(using melange 0.1)\n' ;;
esac >"$project/dune-project"
generated="$root/ocaml/test/generated"
case $kind in
  melange)
    cp "$script_dir"/melange/* "$generated"/monster.ml "$generated"/monster.mli \
      "$project"
    ;;
  *)
    # The consumer, and the core suite against the installed library.
    cp "$script_dir"/jsoo/* "$generated"/monster.ml "$generated"/monster.mli \
      "$project"
    mkdir "$project/generated" "$project/random" "$project/core"
    cp "$generated"/*.ml "$generated"/*.mli "$project/generated"
    echo '(library (name generated) (libraries flatbuffers))' \
      >"$project/generated/dune"
    cp "$root"/ocaml/test/random/* "$project/random"
    cp "$root"/ocaml/test/js/* "$project/core"
    ;;
esac
if [ "$kind" = wasm ]; then
  for file in "$project/dune" "$project/core/dune"; do
    sed 's/(modes js)/(modes wasm)/' "$file" >"$file.wasm"
    mv "$file.wasm" "$file"
  done
fi
cd "$project"
OCAMLPATH="$work_dir/prefix/lib" opam exec -- dune build --root . --display=quiet
case $kind in
  js)
    node _build/default/main.bc.js
    node _build/default/core/core_test.bc.js
    ;;
  wasm)
    node _build/default/main.bc.wasm.js
    node _build/default/core/core_test.bc.wasm.js
    ;;
  melange) node _build/default/output/main.js ;;
esac
