#!/bin/sh
# Generated modules share one runtime, whose phantom types must still keep the
# tables and buffers of its users apart.
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$script_dir/../../.." && pwd)
# Inside the project, so that it builds against the library being tested.
work_dir=$(mktemp -d "$script_dir/work-XXXXXX")
trap 'rm -rf "$work_dir" "$root/_build/default/ocaml/test/types"' EXIT HUP INT TERM

# compile NAME BODY
compile() {
  dir="$work_dir/$1"
  mkdir "$dir"
  printf '(library\n (name types_%s)\n (libraries generated flatbuffers))\n' \
    "$1" >"$dir/dune"
  cat >"$dir/$1.ml" <<SOURCE
module A = Generated.Alpha.Alpha.Msg
module B = Generated.Beta.Beta.Envelope
module Item = Generated.Beta.Beta.Item
module Rt = Flatbuffers.Runtime
module P = Flatbuffers.Primitives

type table_a
type table_b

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
  # OCaml 5.2 quotes identifiers in messages, and versions wrap differently.
  case "$(printf '%s' "$output" | tr -d '"' | tr -s ' \n' '  ')" in
    *"$2"*) ;;
    *)
      echo "$1: expected '$2', got: $output" >&2
      exit 1
      ;;
  esac
}

compile accepted 'let f x =
  let b = Rt.Builder.create () in
  let item = Item.Builder.(finish (start b)) in
  let _ = B.Builder.(start b |> add_item item) in
  let (Rt.Mut_root (m, msg)) = A.root_mut P.Mutable.Bytes x in
  let _ = A.title (Rt.read_only m) msg in
  A.Mutate.count m msg 1l' ||
  { echo "accepted: does not compile" >&2; exit 1; }

expected='but an expression was expected of type'

rejected table_wip "$expected" 'let f b =
  let msg = A.Builder.(finish (start b)) in
  B.Builder.(start b |> add_item msg)'

rejected table_vector "$expected" 'let f b =
  Item.Vector.create b [| A.Builder.(finish (start b)) |]'

rejected table_read "$expected" 'let f buf =
  let (Rt.Root (view, msg)) = A.root P.Bytes buf in
  B.note view msg'

rejected other_buffer "$expected" 'let f x y =
  let (Rt.Root (_, msg)) = A.root P.Bytes x in
  let (Rt.Root (other, _)) = A.root P.Bytes y in
  A.title other msg'

rejected wip_kind "$expected" 'let f b =
  let values = Rt.Int.Vector.create b [| 1l |] in
  A.Builder.(start b |> add_title values)'

rejected integer_offset "$expected" 'let f view = A.title view 0'

rejected mutate_table "$expected" 'let f x =
  let (Rt.Mut_root (m, item)) = Item.root_mut P.Mutable.Bytes x in
  A.Mutate.count m item 1l'

rejected mutate_buffer "$expected" 'let f x y =
  let (Rt.Mut_root (m, _)) = A.root_mut P.Mutable.Bytes x in
  let (Rt.Mut_root (_, msg)) = A.root_mut P.Mutable.Bytes y in
  A.Mutate.count m msg 1l'

# The phantom parameters are not erased.
rejected fb_annotation "$expected" \
  'let f (x : (unit, table_a) Rt.fb) : (unit, table_b) Rt.fb = x'

rejected fb_coercion 'is not a subtype of' \
  'let f (x : (unit, table_a) Rt.fb) = (x :> (unit, table_b) Rt.fb)'

rejected fbopt_annotation "$expected" \
  'let f (x : (unit, table_a) Rt.fbopt) : (unit, table_b) Rt.fbopt = x'

rejected wip_annotation "$expected" \
  'let f (x : table_a Rt.wip) : table_b Rt.wip = x'

rejected wip_coercion 'is not a subtype of' \
  'let f (x : table_a Rt.wip) = (x :> table_b Rt.wip)'

echo "Tables and buffers of different schemas cannot be mixed"
