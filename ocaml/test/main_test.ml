(* Original OCaml implementation by dmitrig, 2022-2023.
   Modified by Vladimir N. Silyaev, 2026.
   SPDX-License-Identifier: Apache-2.0 *)

let () =
  Alcotest.run
    "Flatbuffers"
    [ "Monster_test", Monster_test.test_cases
    ; "Random_test", Random_test.test_cases
    ; "Arrays_test", Arrays_test.test_cases
    ; "Builder_test", Builder_test.test_cases
    ; "Offset64_test", Offset64_test.test_cases
    ; "String_union_test", String_union_test.test_cases
    ; "Union_vector_test", Union_vector_test.test_cases
    ; "Casing_test", Casing_test.test_cases
    ; "Verifier_test", Verifier_test.test_cases
    ; "Flexbuffers_test", Flexbuffers_test.test_cases
    ; "Util_test", Util_test.test_cases
    ; "Struct_vector_test", Struct_vector_test.test_cases
    ; "Defaults_test", Defaults_test.test_cases
    ; "Identifier_test", Identifier_test.test_cases
    ; "Required_test", Required_test.test_cases
    ; "Read_test", Read_test.test_cases
    ; "Names_test", Names_test.test_cases
    ; "Nested_test", Nested_test.test_cases
    ; "Object_api_test", Object_api_test.test_cases
    ]
;;
