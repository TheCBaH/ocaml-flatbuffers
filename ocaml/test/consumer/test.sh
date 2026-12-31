#!/bin/sh
# Install the packages into a temporary prefix and build a project outside the
# repository against them.
set -eu

case ${1:-} in
  melange) packages=flatbuffers-melange ;;
  *) echo "usage: $0 melange" >&2; exit 2 ;;
esac
kind=$1

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$script_dir/../../.." && pwd)
work_dir=$(mktemp -d "${TMPDIR:-/tmp}/flatbuffers-ocaml-consumer.XXXXXX")
trap 'rm -rf "$work_dir" "$root/$build_dir"' EXIT HUP INT TERM

# A build directory outside the source tree leaves its paths in dune-package.
build_dir=_build_consumer
cd "$root"
opam exec -- dune build -p "$packages" --build-dir "$build_dir" \
  --promote-install-files=false @install
opam exec -- dune install -p "$packages" --build-dir "$build_dir" \
  --prefix "$work_dir/prefix" --display=quiet

project="$work_dir/project"
mkdir "$project"
cp "$script_dir/$kind"/* "$root"/ocaml/test/generated/monster.ml \
  "$root"/ocaml/test/generated/monster.mli "$project"
cd "$project"
OCAMLPATH="$work_dir/prefix/lib" opam exec -- dune build --root . --display=quiet
case $kind in
  melange) node _build/default/output/main.js ;;
esac
