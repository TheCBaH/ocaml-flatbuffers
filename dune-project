(lang dune 3.8)

(name flatbuffers)

(using melange 0.1)

(generate_opam_files true)

(source
 (github TheCBaH/ocaml-flatbuffers))

(authors "dmitrig" "Vladimir N. Silyaev")

(maintainers "Vladimir Silyaev <thecbah@gmail.com>")

(license Apache-2.0)

(documentation https://github.com/TheCBaH/ocaml-flatbuffers)

(package
 (name flatbuffers)
 (version 0.1)
 (synopsis "OCaml runtime for FlatBuffers serialization")
 (description
  "FlatBuffers is a cross-platform serialization library by Google. This package provides its OCaml runtime library for native code, bytecode, js_of_ocaml and Wasm. Bindings are generated from .fbs schema files with flatc.ocaml from flatbuffers-tools.")
 (depends
  (ocaml (>= 4.13))
  bigstringaf
  (cppo (and :build (>= 1.1.0)))
  (memtrace :with-test)
  (benchmark :with-test)
  (alcotest (and :with-test (>= 1.7))))
 (tags
  (flatbuffers serialization binary ocaml)))

(package
 (name flatbuffers-jsoo)
 (version 0.1)
 (synopsis "JavaScript helpers for the OCaml FlatBuffers runtime")
 (description
  "Typed array and JavaScript string helpers for using the flatbuffers runtime with js_of_ocaml and Wasm.")
 (depends
  (ocaml (>= 4.13))
  (flatbuffers (= :version))
  bigstringaf
  js_of_ocaml)
 (tags
  (flatbuffers serialization javascript ocaml)))

(package
 (name flatbuffers-melange)
 (version 0.1)
 (synopsis "Melange runtime for FlatBuffers serialization")
 (description
  "The OCaml FlatBuffers runtime for Melange, with buffers backed by a JavaScript DataView.")
 (depends
  (ocaml (>= 4.13))
  (melange (and (<> :arch x86_32) (<> :arch arm32)))
  (cppo (and :build (>= 1.1.0))))
 (tags
  (flatbuffers serialization melange ocaml)))

(package
 (name flatbuffers-tools)
 (version 0.1)
 (synopsis "Flatc code generator with OCaml backend")
 (description
  "Builds the flatc code generator with the OCaml code generation backend from source. Requires cmake and a C++ compiler.")
 (allow_empty)
 (depends
  (conf-cmake :build)
  (conf-c++ :build))
 (tags
  (flatbuffers serialization codegen ocaml)))
