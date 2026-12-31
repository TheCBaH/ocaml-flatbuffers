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

After building the compiler, pass an `.fbs` schema to `flatc.ocaml`:

```bash
./flatc.ocaml --ocaml path/to/schema.fbs
```

This generates OCaml implementation (`.ml`) and interface (`.mli`) files for
the schema. The generated bindings use the runtime library provided by this
repository.

## Generated API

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
