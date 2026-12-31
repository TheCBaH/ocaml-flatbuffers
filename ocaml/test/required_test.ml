(* Copyright 2026 Vladimir N. Silyaev
   SPDX-License-Identifier: Apache-2.0 *)

module R = Generated.Required.Required
module Rt = Generated.Required.Rt

let fields = [ "name"; "item"; "pos"; "nums"; "any"; "many" ]

(* A root with every required field except [omit], and never the optional one. *)
let build omit =
  let b = Rt.Builder.create () in
  let name = Rt.String.create b "n" in
  let item = R.Item.Builder.(start b |> finish) in
  let nums = Rt.Int.Vector.create b [| 1l |] in
  let many = R.Root.Builder.create_many b [| `Item item |] in
  let add field f t = if String.equal field omit then t else f t in
  R.Root.Builder.start b
  |> add "name" (R.Root.Builder.add_name name)
  |> add "item" (R.Root.Builder.add_item item)
  |> add "pos" (R.Root.Builder.add_pos 1l)
  |> add "nums" (R.Root.Builder.add_nums nums)
  |> add "any" (R.Root.Builder.add_any_item item)
  |> add "many" (R.Root.Builder.add_many many)
  |> R.Root.Builder.finish
  |> R.Root.finish_buf Flatbuffers.Primitives.Bytes b
;;

let check_missing () =
  List.iter
    (fun field ->
       Alcotest.check_raises
         field
         (Invalid_argument
            ("Builder.require_slot: missing required field Required.Root." ^ field))
         (fun () -> ignore (build field : bytes)))
    fields
;;

let check_optional () =
  match R.Root.verify Flatbuffers.Primitives.Bytes (build "note") with
  | Ok () -> ()
  | Error e -> Alcotest.fail (Flatbuffers.Verifier.error_to_string e)
;;

let test_cases =
  [ Alcotest.test_case "missing required fields" `Quick check_missing
  ; Alcotest.test_case "optional fields stay optional" `Quick check_optional
  ]
;;
