#!/bin/sh
# Writes that must not type check: to a String buffer, or through a handle that
# does not come with the offsets.
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$script_dir/../../.." && pwd)
# Inside the project, so that it builds against the library being tested.
work_dir=$(mktemp -d "$script_dir/work-XXXXXX")
trap 'rm -rf "$work_dir" "$root/_build/default/ocaml/test/mutation"' EXIT HUP INT TERM

# compile NAME BODY
compile() {
  dir="$work_dir/$1"
  mkdir "$dir"
  printf '(library\n (name mutation_%s)\n (libraries generated flatbuffers))\n' \
    "$1" >"$dir/dune"
  cat >"$dir/$1.ml" <<SOURCE
open Generated.Monster
open MyGame.Sample
module P = Flatbuffers.Primitives

$2
SOURCE
  opam exec -- dune build --root "$root" --ignore-promoted-rules \
    --display=quiet "@${dir#"$root"/}/check" 2>&1
}

# rejected NAME MESSAGE BODY
rejected() {
  if output=$(compile "$1" "$3"); then
    echo "$1: expected a type error" >&2
    exit 1
  fi
  # OCaml 5.2 quotes identifiers in messages.
  case "$(printf '%s' "$output" | tr -d '"')" in
    *"$2"*) ;;
    *)
      echo "$1: expected '$2', got: $output" >&2
      exit 1
      ;;
  esac
}

compile accepted 'let f (s : bytes) =
  let (Rt.Mut_root (m, t)) = Monster.root_mut P.Mutable.Bytes s in
  Monster.Mutate.hp m t 1' ||
  { echo "accepted: does not compile" >&2; exit 1; }

rejected string_witness 'Mutable.t' 'let f (s : string) = Monster.root_mut P.String s'

rejected no_constructor 'Unbound constructor P.Mutable.String' \
  'let f (s : string) = Monster.root_mut P.Mutable.String s'

rejected string_buffer 'bytes' \
  'let f (s : string) = Monster.root_mut P.Mutable.Bytes s'

rejected read_only 'Rt.mut' 'let f s =
  let (Rt.Root (b, t)) = Monster.root P.String s in
  Monster.Mutate.hp b t 1'

rejected other_buffer 'Rt.fb' 'let f x y =
  let (Rt.Mut_root (m, _)) = Monster.root_mut P.Mutable.Bytes x in
  let (Rt.Root (_, t)) = Monster.root P.String y in
  Monster.Mutate.hp m t 1'

echo "Read-only buffers cannot be written"
