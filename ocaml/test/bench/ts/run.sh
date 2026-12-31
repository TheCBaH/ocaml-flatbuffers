#!/bin/sh
# Run bench.ts against the submodule's TypeScript runtime. Needs npm access.
set -eu

flatc=$(CDPATH= cd -- "$(dirname -- "${1:-flatc.ocaml}")" && pwd)/$(basename -- "${1:-flatc.ocaml}")
script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$script_dir/../../../.." && pwd)
work_dir=$(mktemp -d "${TMPDIR:-/tmp}/flatbuffers-ts-bench.XXXXXX")
trap 'rm -rf "$work_dir"' EXIT HUP INT TERM

cp "$script_dir/bench.ts" "$work_dir"
cp -r "$root/flatbuffers/ts" "$work_dir/rt"
cd "$work_dir"
"$flatc" --ts -o gen -I "$root/flatbuffers/tests/include_test" \
  "$root/flatbuffers/benchmarks/cpp/flatbuffers/bench.fbs" \
  "$script_dir/floats.fbs" "$root/flatbuffers/tests/monster_test.fbs"
npm install --silent --no-audit --no-fund typescript@5
cat >tsconfig.json <<'JSON'
{
  "compilerOptions": {
    "target": "es2020", "module": "commonjs", "outDir": "out", "rootDir": ".",
    "baseUrl": ".", "paths": {"flatbuffers": ["rt/flatbuffers"]},
    "types": [], "skipLibCheck": true
  },
  "files": ["bench.ts"]
}
JSON
npx tsc -p .
mkdir -p out/node_modules/flatbuffers
echo "module.exports = require('../../rt/flatbuffers.js');" \
  >out/node_modules/flatbuffers/index.js
node out/bench.js
