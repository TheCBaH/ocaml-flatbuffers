# Changes

## Unreleased

No version has been released. Breaking changes are relative to commit
`0b44646b`. Regenerate all bindings with the new `flatc.ocaml`.

### Breaking changes

#### Packages

- `flatbuffers` holds only the runtime. It no longer depends on
  `flatbuffers-tools`, js_of_ocaml or Melange: depend on `flatbuffers-tools`,
  `flatbuffers-jsoo` or `flatbuffers-melange` as needed.
- The `flatbuffers_mel` library is now `flatbuffers-melange`, and its modules
  are under `Flatbuffers` instead of at the top level.
- js_of_ocaml programs use the `flatbuffers` library with its `Bigstring`
  backend. The separate copy of the runtime under `ocaml/jsoo`, with its
  `JsDataView` backend, is gone. `flatbuffers-jsoo` now holds only typed array
  and string helpers.
- Dune rules that copy the runtime sources no longer need the
  `TARGET_INT_SIZE` and `ARCH_*` `cppo` definitions.

#### Generated code

- `Rt` is `Flatbuffers.Runtime` in every module, so builders, offsets and vector
  types are shared between schemas. Code that treated the `Rt` of each module as
  distinct must change.
- `[ubyte]` fields are `string` in `obj` types.
- Union `obj` types have a new `` `Unknown of int `` variant for tags the schema
  does not declare, which `pack` rejects. Exhaustive matches must handle it.
- `unpack` and `default_obj` give a string field its schema default, and `pack`
  omits a string equal to it.
- `pack` omits empty vectors that are not `required`.
- `has_identifier` is generated for schemas with a `file_identifier`, not for
  those with only a `file_extension`. `get_identifier` returns `""` for a buffer
  too short to hold one.
- Some names gain a trailing underscore: types named `Array`, `Flatbuffers`,
  `Int64`, `List`, `Option`, `Stdlib` or `String`; fields named `create` or
  `default_obj`; and enum or union values named like the new helpers, such as
  `all` and `of_string`.
- Schema names that map to the same OCaml name, and `nested_flatbuffer`
  attributes that do not name a table, are generation errors.

#### Runtime

- `Flatbuffers.Runtime` keeps offsets abstract: `fb` and `fbopt` are no longer
  `int`, and `Builder.offset` takes a parameter, `'a Builder.offset`, the same
  type as `'a Rt.wip`. Write `_ Builder.offset` in annotations.
  `Builder.erase` forgets it, to mix members in a union vector.
- Bindings generated earlier do not compile against this runtime.
- `Builder.create_vector_struct` and `create_vector64_struct` require `~align`,
  which must be a power of two.
- A generated `finish` raises `Invalid_argument` when a `required` field is
  missing.
- Building raises `Invalid_argument` for a table or vtable over 65535 bytes, a
  32-bit vector or buffer over 2^31-1 bytes, or a file identifier that is not 4
  bytes. These were silently truncated or accepted.
- Reading a vector at a negative index raises `Invalid_argument`, and any
  non-zero byte reads as `true`.
- `Verifier.options` has a new field, `flexbuffers`, which full record literals
  must set.
- The default FlexBuffers verification budget, `max_apparent_size`, is now
  finite on 64-bit platforms.

### Added

- `create`, `default_obj`, enum and bit flag helpers, and unsigned helpers.
- Verification and finishing functions on every table, not only the root type.
- In-place mutation of scalar fields, and a FlexBuffers builder.
- String defaults other than `""`, with `<field>_or_default` accessors.
- Bulk operations on byte vectors, `create_init`, `finish_view` and the
  `force_defaults` builder option.
- JavaScript string and `Uint8Array` helpers.
- The `--ocaml-no-object-api` and `--ocaml-no-verifier` generator flags.
- The `--ocaml-module-per-file` generator flag: one module per schema, so that
  schemas with a shared include use the same types.

### Fixed

- Struct vector alignment, and the precision of float and double defaults.
- The installed library under js_of_ocaml and Wasm.
- References between a table and the namespace of the same name.
- A schema file named without a directory produced files called `.ml` and
  `.mli`.
