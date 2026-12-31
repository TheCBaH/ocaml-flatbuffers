(* Copyright 2026 Vladimir N. Silyaev
   SPDX-License-Identifier: Apache-2.0 *)

let check () =
  Alcotest.(check (list string))
    "no failures"
    []
    (Random_objects.failures ()
     @ Random_objects.compare_failures "bytes" Flatbuffers.Primitives.Bytes Fun.id
     @ Random_objects.compare_failures
         "string"
         Flatbuffers.Primitives.String
         Bytes.to_string
     @ Random_objects.compare_failures
         "bigstring"
         Flatbuffers.Primitives.Bigstring
         (fun b -> Bigstringaf.of_string (Bytes.to_string b) ~off:0 ~len:(Bytes.length b))
     @ Random_objects.mutation_failures
         "bytes"
         Flatbuffers.Primitives.Mutable.Bytes
         Fun.id
     @ Random_objects.mutation_failures
         "bigstring"
         Flatbuffers.Primitives.Mutable.Bigstring
         (fun b -> Bigstringaf.of_string (Bytes.to_string b) ~off:0 ~len:(Bytes.length b))
     @ Random_objects.create_init_failures ()
     @ Random_objects.api_failures ()
     @ Random_objects.finish_view_failures Flatbuffers.Primitives.Bytes
     @ Random_objects.nested_failures "bytes" Flatbuffers.Primitives.Bytes Fun.id
     @ Random_objects.nested_failures
         "string"
         Flatbuffers.Primitives.String
         Bytes.to_string
     @ Random_objects.nested_failures
         "bigstring"
         Flatbuffers.Primitives.Bigstring
         (fun b -> Bigstringaf.of_string (Bytes.to_string b) ~off:0 ~len:(Bytes.length b))
     @ Random_objects.byte_vector_failures "bytes" Flatbuffers.Primitives.Bytes Fun.id
     @ Random_objects.byte_vector_failures
         "string"
         Flatbuffers.Primitives.String
         Bytes.to_string
     @ Random_objects.byte_vector_failures
         "bigstring"
         Flatbuffers.Primitives.Bigstring
         (fun b -> Bigstringaf.of_string (Bytes.to_string b) ~off:0 ~len:(Bytes.length b))
    )
;;

let test_cases = [ Alcotest.test_case "pack, verify, unpack" `Quick check ]
