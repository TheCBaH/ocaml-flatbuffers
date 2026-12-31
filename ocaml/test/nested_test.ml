(* Copyright 2026 Vladimir N. Silyaev
   SPDX-License-Identifier: Apache-2.0 *)

open Generated.Nested_names
module Root = Nested.Outer.Root

let p = Flatbuffers.Primitives.Bytes
let p_int = Flatbuffers.Primitives.TInt

(* A root whose four nested buffers all hold [payload]. *)
let message payload =
  let b = Rt.Builder.create () in
  let local = Rt.UByte.Vector.create b payload in
  let qualified = Rt.UByte.Vector.create b payload in
  let other = Rt.UByte.Vector.create b payload in
  let partial = Rt.UByte.Vector.create b payload in
  Root.Builder.(
    start b
    |> add_local local
    |> add_qualified qualified
    |> add_other other
    |> add_partial partial
    |> finish)
  |> Root.finish_buf p b
;;

(* A table with one int field, which both nested types accept. *)
let inner () =
  let module B = Flatbuffers.Runtime.Builder in
  let b = B.create () in
  let t = B.start_table b ~n_fields:1 |> B.push_slot_scalar p_int 0 7l in
  let buf = B.finish p b (B.end_table t) in
  Array.init (Bytes.length buf) (Bytes.get buf)
;;

let check_accessors () =
  let buf = message (inner ()) in
  let (Rt.Root (buf, root)) =
    match Root.root_verified p buf with
    | Ok root -> root
    | Error e -> Alcotest.fail (Flatbuffers.Verifier.error_to_string e)
  in
  let x nested =
    let (Rt.Root (buf, inner)) = Option.get nested in
    Nested.Outer.Inner.x buf inner
  in
  Alcotest.(check int32) "local" 7l (x (Root.local_as_inner buf root));
  Alcotest.(check int32) "qualified" 7l (x (Root.qualified_as_inner buf root));
  Alcotest.(check bool) "other" true (Option.is_some (Root.other_as_payload buf root));
  Alcotest.(check bool) "partial" true (Option.is_some (Root.partial_as_payload buf root))
;;

(* Each field on its own must have its nested buffer verified. *)
let check_verified () =
  let garbage = Array.make 8 '\255' in
  List.iter
    (fun (name, add) ->
       let b = Rt.Builder.create () in
       let v = Rt.UByte.Vector.create b garbage in
       let buf = Root.Builder.(start b |> add v |> finish) |> Root.finish_buf p b in
       Alcotest.(check bool) name true (Result.is_error (Root.verify p buf)))
    Root.Builder.
      [ "local", add_local
      ; "qualified", add_qualified
      ; "other", add_other
      ; "partial", add_partial
      ]
;;

let test_cases =
  [ Alcotest.test_case "qualified accessors" `Quick check_accessors
  ; Alcotest.test_case "qualified nested verification" `Quick check_verified
  ]
;;
