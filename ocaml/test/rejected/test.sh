#!/bin/sh
# Schemas the OCaml generator must reject instead of generating wrong code.
set -eu

flatc=${1:-flatc.ocaml}
case "$flatc" in
  /*) ;;
  *) flatc="$(pwd)/$flatc" ;;
esac

cases_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)/cases
work_dir=$(mktemp -d "${TMPDIR:-/tmp}/flatbuffers-ocaml-rejected.XXXXXX")
trap 'rm -rf "$work_dir"' EXIT HUP INT TERM

assert_rejected() {
  schema=$1
  message=$2
  if output=$("$flatc" --ocaml -o "$work_dir" "$cases_dir/$schema" 2>&1); then
    echo "$schema: expected generation to fail" >&2
    exit 1
  fi
  case "$output" in
    *"$message"*) ;;
    *)
      echo "$schema: expected '$message', got: $output" >&2
      exit 1
      ;;
  esac
}

assert_rejected string_default.fbs "non-empty string defaults"
assert_rejected string_default_zero.fbs "non-empty string defaults"

for schema in field enum type derived_name; do
  assert_rejected "${schema}_collision.fbs" "name collision"
done
assert_rejected union_default.fbs "name collision"
assert_rejected union_none.fbs "name collision"
assert_rejected union_unknown.fbs "name collision"
assert_rejected nested_struct.fbs "nested_flatbuffer"

echo "OCaml generator rejection tests passed"
