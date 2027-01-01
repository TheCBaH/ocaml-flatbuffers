# OCaml FlatBuffers

[![OCaml Build](https://github.com/TheCBaH/ocaml-flatbuffers/actions/workflows/ocaml-build.yml/badge.svg)](https://github.com/TheCBaH/ocaml-flatbuffers/actions/workflows/ocaml-build.yml)
[Open in GitHub Codespaces](https://github.com/codespaces/new?hide_repo_select=true&ref=master&repo=167849851)

OCaml support for [FlatBuffers](https://flatbuffers.dev/), including:

- an OCaml runtime for reading and building FlatBuffers;
- an OCaml backend for the `flatc` schema compiler;
- JavaScript targets through `js_of_ocaml` and Melange.

The upstream FlatBuffers source is included as the `flatbuffers/` submodule. The
OCaml generator in `src/` and the integration patch in `patches/` are applied
when `flatc` is built.

Based on the OCaml implementation by [dmitrig](https://github.com/dmitrig/flatbuffers/tree/dg/ocaml),
extended and maintained by Vladimir N. Silyaev. This project maintains OCaml
support separately from Google FlatBuffers; the upstream source is a dependency.
See [PROVENANCE.md](PROVENANCE.md) for the import history and contributions.

The repository is named `ocaml-flatbuffers` and provides these opam packages:

| Package | Contents |
| --- | --- |
| `flatbuffers` | Runtime for native code, bytecode, js_of_ocaml and Wasm |
| `flatbuffers-jsoo` | Typed array and JS string helpers for js_of_ocaml and Wasm |
| `flatbuffers-melange` | Runtime for Melange |
| `flatbuffers-tools` | The `flatc.ocaml` schema compiler |

The runtime packages do not depend on `flatbuffers-tools`; install it to
generate bindings.

No version has been released yet, and none of the packages is in the opam
repository. To use one from Git, pin it, replacing `REF` with the branch, tag or commit you want:

```bash
url='git+https://github.com/TheCBaH/ocaml-flatbuffers.git#REF'
opam pin add flatbuffers "$url" --no-action
opam pin add flatbuffers-tools "$url" --no-action
opam install flatbuffers flatbuffers-tools
```

[CHANGES.md](CHANGES.md) lists the changes that break code written against
earlier revisions.

Avoid Bigstringaf's copying functions in JavaScript and Wasm programs: under
js_of_ocaml `blit_from_bytes` copies zeros, and under Wasm functions such as
`of_string` and the blits are not implemented. The runtime does not rely on
them there.

With Melange, depend on `flatbuffers-melange` instead of `flatbuffers`. Its
top-level module is also `Flatbuffers`, so the same generated code works with
either:

```dune
(melange.emit
 (target output)
 (libraries flatbuffers-melange))
```

## Requirements

- OCaml 4.13 or newer
- opam and Dune
- CMake and a C++ compiler
- Git submodules initialized

Initialize the upstream dependency and install development dependencies:

```bash
git submodule update --init --recursive
make deps
```

## Build and test

Build the patched compiler and run the test suite:

```bash
make test
```

Other useful commands:

```bash
make flatc       # Build flatc with OCaml support
make bench       # Run benchmarks
make generate    # Regenerate promoted test bindings
make clean       # Remove build artifacts
```

To run the OCaml tests using the checked-in generated files:

```bash
opam exec -- dune test --ignore-promoted-rules
```

## Generate OCaml bindings

Pass an `.fbs` schema to `flatc.ocaml`. `flatbuffers-tools` installs it in the
opam switch; `make flatc` leaves it at the root of a checkout.

```bash
flatc.ocaml --ocaml path/to/schema.fbs   # or ./flatc.ocaml in a checkout
```

This writes OCaml implementation (`.ml`) and interface (`.mli`) files to the
current directory, or to the one given with `-o`. To generate them as part of a
Dune build:

```dune
(rule
 (targets inventory.ml inventory.mli)
 (deps inventory.fbs)
 (action
  (run flatc.ocaml --ocaml %{deps})))
```

### Shared includes

By default the output for a schema is self-contained: it also defines what the
schema includes. Two schemas that include `common.fbs` then define two separate
types for each of its tables. With `--ocaml-module-per-file`, the module for a
schema holds only what that schema declares, and refers to the module of each
included schema for the rest:

```bash
flatc.ocaml --ocaml --ocaml-module-per-file common.fbs orders.fbs stock.fbs
```

This writes `common.ml`, `orders.ml`, `stock.ml` and their interfaces.
`Orders` and `Stock` both use the types of `Common`, so a value built with one
can be passed to the other.

- Name every included schema, directly or indirectly, on a command line with
  the flag; none is generated just because another includes it. Without Dune,
  compile the modules of included schemas first.
- Each module is named after its schema file. Two files of the same name, and
  names the generated code needs, such as `vector.fbs` or `struct.fbs`, are
  rejected.
- Circular includes are rejected, as OCaml modules cannot depend on each other.
  A schema that includes itself is fine.
- A `root_type` must be declared in the schema that names it.

In Dune, give each schema a rule:

```dune
(rule
 (targets common.ml common.mli)
 (deps common.fbs)
 (action
  (run flatc.ocaml --ocaml --ocaml-module-per-file %{deps})))

(rule
 (targets orders.ml orders.mli)
 (deps orders.fbs common.fbs)
 (action
  (run flatc.ocaml --ocaml --ocaml-module-per-file %{dep:orders.fbs})))
```

## Examples

[`ocaml/examples`](ocaml/examples) holds one schema,
[`inventory.fbs`](ocaml/examples/schema/inventory.fbs), and a program for each
target. They are built and run by the tests.

| Program | Shows | `libraries` | Run by |
| --- | --- | --- | --- |
| [`native`](ocaml/examples/native/main.ml) | building, verifying, reading, object API, mutation | `flatbuffers` | `make test` |
| [`jsoo`](ocaml/examples/jsoo/main.ml) | `Uint8Array` and JavaScript strings | `flatbuffers flatbuffers-jsoo js_of_ocaml` | `make test-jsoo` |
| [`melange`](ocaml/examples/melange/main.ml) | `ArrayBuffer` and JavaScript strings | `flatbuffers-melange` | `make test-melange` |

For the schema

```
namespace Demo;

table Item {
  name:string (required);
  count:int = 1;
}

table Inventory {
  owner:string;
  items:[Item];
  icon:[ubyte];
}

root_type Inventory;
file_identifier "INVT";
```

building a message and reading it back looks like this:

```ocaml
module Rt = Inventory.Rt
open Inventory.Demo

let () =
  (* Build referenced objects before the object that contains them. *)
  let b = Rt.Builder.create () in
  let owner = Rt.String.create b "Orc" in
  let axe = Item.create ~name:(Rt.String.create b "axe") b in
  let items = Item.Vector.create b [| axe |] in
  let root = Inventory.create ~owner ~items b in
  let buf = Inventory.finish_buf Flatbuffers.Primitives.Bytes b root in
  (* Verify untrusted input once, then read it in place. *)
  match Inventory.root_verified Flatbuffers.Primitives.Bytes buf with
  | Error e -> prerr_endline (Flatbuffers.Verifier.error_to_string e)
  | Ok (Rt.Root (buf, inventory)) ->
    let items = Rt.Option.get (Inventory.items buf inventory) in
    Item.Vector.iter
      buf
      (fun item -> print_endline (Rt.String.to_string buf (Item.name buf item)))
      items
```

[`ocaml/README.md`](ocaml/README.md) describes the runtime and generated code
in detail.

## Generated API

Every generated module's `Rt` is `Flatbuffers.Runtime`, so tables of different
schemas can be built into one message and share its strings and vectors:

```ocaml
let title = Rt.String.create b "shared" in
let item = Beta.Item.Builder.(start b |> add_name title |> finish) in
let msg = Alpha.Msg.Builder.(start b |> add_title title |> finish) in
```

Offsets carry the type of what they point at, and readers also their buffer, so
mixing them up does not compile. This holds for code that goes through the
generated modules. The operations of `Rt` that the generated code is built on,
such as `Rt.Builder.create_string`, `Rt.Ref.read_table` and `Rt.get_root`,
return a value of whatever type is asked of it, and using them directly can
produce an offset of the wrong type. Structs are typed by the tuple of their
fields, so two structs with the same fields are interchangeable.

Every table has `root`, `verify`, `root_verified`, `finish_buf` and
`finish_view`, so any table can be the message of a buffer. The schema's file
identifier is written and checked only for its `root_type`, which also has
`identifier`, `extension` and `has_identifier`.

`uint` and `ulong` values are held in `int32` and `int64`. `Rt.UInt` and
`Rt.ULong` have `to_int`, `of_int`, `compare` and `to_string`, which treat them
as unsigned.

`create` builds a table in one call, with a labelled argument for each field;
required fields are not optional. `default_obj ()` is the object of an empty
table, so that `pack b { (default_obj ()) with hp = 7 }` sets one field. It has
no value for required fields that form a cycle.

```ocaml
let weapon = Weapon.create ~name:(Rt.String.create b "Axe") ~damage:5 b
```

Enums and union tags have `all` and `of_string`, the inverse of `to_string`.
A `bit_flags` enum also has `empty`, `union`, `mem`, `to_list` and `of_list`. A
value with one of these names gets a trailing underscore.

A builder omits scalars equal to their default.
`Rt.Builder.create ~force_defaults:true ()` writes them all.

Two generator flags leave out code a program does not use:

| Flag | Omits |
| --- | --- |
| `--ocaml-no-object-api` | `obj` types, `pack` and `unpack` |
| `--ocaml-no-verifier` | `verify` and `root_verified` |

## Repository layout

| Path | Purpose |
| --- | --- |
| `ocaml/lib/` | OCaml runtime library |
| `ocaml/jsoo/lib/` | `flatbuffers-jsoo` helpers |
| `ocaml/melange/flatbuffers/` | Melange runtime |
| `ocaml/examples/` | Worked examples |
| `src/` | OCaml `flatc` generator backend |
| `ocaml/test/` | Runtime and generator tests |
| `flatbuffers/` | Upstream FlatBuffers submodule |
| `patches/` | Upstream integration patch |

## License

The OCaml implementation and subsequent additions are licensed under the
[Apache License, Version 2.0](LICENSE). See [NOTICE](NOTICE) for attribution to
dmitrig, Vladimir N. Silyaev, and the Google FlatBuffers contributors.

The upstream dependency retains its own license and source notices in
`flatbuffers/`. Existing Google copyright notices in the OCaml generator are
preserved. License and attribution files are included with every opam package.
