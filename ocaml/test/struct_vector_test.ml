(* Copyright 2026 Vladimir N. Silyaev
   SPDX-License-Identifier: Apache-2.0 *)

open Generated.Struct_vectors

let p = Flatbuffers.Primitives.Bytes

let verifies name ~add =
  List.iter
    (fun d_first ->
       for n = 1 to 4 do
         let b = Rt.Builder.create () in
         let add_vector = add b n in
         let add_d = Root.Builder.add_d 1.5 in
         let first, second = if d_first then add_d, add_vector else add_vector, add_d in
         let root = Root.Builder.(start b |> first |> second |> finish) in
         match Root.verify p (Root.finish_buf p b root) with
         | Ok () -> ()
         | Error e ->
           Alcotest.failf
             "%s, %d elements, d %s: %s"
             name
             n
             (if d_first then "first" else "last")
             (Flatbuffers.Verifier.error_to_string e)
       done)
    [ true; false ]
;;

let check_size_6 () =
  verifies "[Triple]" ~add:(fun b n ->
    Root.Builder.add_triples (Triple.Vector.create b (Array.make n (1, 2, 3))))
;;

let check_size_12 () =
  verifies "[Vec3]" ~add:(fun b n ->
    Root.Builder.add_vecs (Vec3.Vector.create b (Array.make n (1., 2., 3.))))
;;

let check_size_12_vector64 () =
  verifies "[Vec3] (vector64)" ~add:(fun b n ->
    Root.Builder.add_vecs64 (Vec3.Vector64.create b (Array.make n (1., 2., 3.))))
;;

let test_cases =
  [ Alcotest.test_case "size 6 elements" `Quick check_size_6
  ; Alcotest.test_case "size 12 elements" `Quick check_size_12
  ; Alcotest.test_case "size 12 elements, 64-bit" `Quick check_size_12_vector64
  ]
;;
