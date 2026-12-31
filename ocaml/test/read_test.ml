(* Copyright 2026 Vladimir N. Silyaev
   SPDX-License-Identifier: Apache-2.0 *)

module Rt = Flatbuffers.Runtime
module S = Generated.Struct_vectors

let p = Flatbuffers.Primitives.Bytes

(* A buffer whose root is the object built by [create]. *)
let message create =
  let b = Rt.Builder.create () in
  Rt.Builder.finish p b (create b)
;;

let out_of_bounds name get =
  List.iter
    (fun i ->
       Alcotest.check_raises
         (Printf.sprintf "%s, index %d" name i)
         (Invalid_argument "index out of bounds")
         (fun () -> get i))
    [ -1; 2 ]
;;

let check_vector_indices () =
  let strings b = Array.init 2 (fun _ -> Rt.String.create b "s") in
  let buf = message (fun b -> Rt.Int.Vector.create b [| 1l; 2l |]) in
  let (Rt.Root (v, o)) = Rt.get_root p buf in
  out_of_bounds "scalar" (fun i -> ignore (Rt.Int.Vector.get v o i : int32));
  let buf = message (fun b -> Rt.Int.Vector64.create b [| 1l; 2l |]) in
  let (Rt.Root (v, o)) = Rt.get_root p buf in
  out_of_bounds "scalar64" (fun i -> ignore (Rt.Int.Vector64.get v o i : int32));
  let buf = message (fun b -> Rt.Ref.Vector.create b (strings b)) in
  let (Rt.Root (v, o)) = Rt.get_root p buf in
  out_of_bounds "reference" (fun i -> ignore (Rt.Ref.Vector.get v o i));
  let buf = message (fun b -> Rt.Ref64.Vector.create b (strings b)) in
  let (Rt.Root (v, o)) = Rt.get_root p buf in
  out_of_bounds "reference64" (fun i -> ignore (Rt.Ref64.Vector.get v o i))
;;

let check_struct_vector_indices () =
  let b = S.Rt.Builder.create () in
  let elements = Array.make 2 (1, 2, 3) in
  let triples = S.Triple.Vector.create b elements in
  let vecs64 = S.Vec3.Vector64.create b (Array.make 2 (1., 2., 3.)) in
  let root =
    S.Root.Builder.(start b |> add_vecs64 vecs64 |> add_triples triples |> finish)
  in
  let (S.Rt.Root (v, o)) = S.Root.root p (S.Root.finish_buf p b root) in
  let triples = S.Rt.Option.get (S.Root.triples v o) in
  out_of_bounds "struct" (fun i -> ignore (S.Triple.Vector.get v triples i));
  let vecs64 = S.Rt.Option.get (S.Root.vecs64 v o) in
  out_of_bounds "struct64" (fun i -> ignore (S.Vec3.Vector64.get v vecs64 i))
;;

let check_bool_bytes () =
  let bytes = [| '\000'; '\001'; '\002'; '\255' |] in
  let expected = [| false; true; true; true |] in
  let buf = message (fun b -> Rt.UByte.Vector.create b bytes) in
  let check (type a) name (prim : a Flatbuffers.Primitives.t) (storage : a) =
    let (Rt.Root (v, o)) = Rt.get_root prim storage in
    Alcotest.(check (array bool)) name expected (Rt.Bool.Vector.to_array v o)
  in
  check "bytes" p buf;
  check "string" Flatbuffers.Primitives.String (Bytes.to_string buf);
  check
    "bigstring"
    Flatbuffers.Primitives.Bigstring
    (Bigstringaf.of_string ~off:0 ~len:(Bytes.length buf) (Bytes.to_string buf))
;;

let test_cases =
  [ Alcotest.test_case "vector indices" `Quick check_vector_indices
  ; Alcotest.test_case "struct vector indices" `Quick check_struct_vector_indices
  ; Alcotest.test_case "bool bytes" `Quick check_bool_bytes
  ]
;;
