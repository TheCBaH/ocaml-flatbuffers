(* Copyright 2026 Vladimir N. Silyaev
   SPDX-License-Identifier: Apache-2.0 *)

open Generated.Union_vector
open UnionVector
module Monster = Fixtures.Monster_test.MyGame.Example.Monster
module G = Flatbuffers.Runtime

let p = Flatbuffers.Primitives.Bytes
let tag = Char.chr 99

(* An Inventory written by a schema with a union member this one lacks. *)
let future_inventory () =
  let module B = G.Builder in
  let b = B.create () in
  let value = B.create_string b "new" in
  let tags, values =
    B.create_union_vector Flatbuffers.Primitives.TUByte b [| tag |] [| Some value |]
  in
  let t =
    B.start_table b ~n_fields:6
    |> B.push_slot_ref 2 tags
    |> B.push_slot_ref 3 values
    |> B.push_slot_union 4 5 tag value
  in
  B.finish ~identifier:"UVEC" p b (B.end_table t)
;;

let unpack buf =
  let (Rt.Root (buf, inventory)) = Inventory.root p buf in
  Inventory.unpack buf inventory
;;

let check_unknown_tag () =
  let buf = future_inventory () in
  let obj = unpack buf in
  (match obj.featured, obj.required_items with
   | `Unknown 99, [| `Unknown 99 |] -> ()
   | _ -> Alcotest.fail "unknown members were not kept");
  let pack obj = ignore (Inventory.pack (Rt.Builder.create ()) obj) in
  let raises name obj =
    Alcotest.check_raises
      name
      (Invalid_argument "UnionVector.Item: cannot pack unknown union tag 99")
      (fun () -> pack obj)
  in
  raises "field" { obj with required_items = [||] };
  raises "vector" { obj with featured = `None_ }
;;

(* Vtable slots 4 and 6 hold `items`, 8 and 10 `required_items`. *)
let check_union_vector_stays_absent () =
  let b = Rt.Builder.create () in
  let obj : Inventory.obj = { items = [||]; required_items = [||]; featured = `None_ } in
  let buf = Inventory.pack b obj |> Inventory.finish_buf p b in
  let (G.Root (view, root)) = G.get_root p buf in
  let present voff = G.Option.is_some (G.Ref.read_table_opt view root voff) in
  Alcotest.(check (list bool))
    "slots"
    [ false; false; true; true ]
    (List.map present [ 4; 6; 8; 10 ])
;;

let check_vectors_stay_absent () =
  let module T = Fixtures.Monster_test.Rt in
  let b = T.Builder.create () in
  let name = T.String.create b "m" in
  let buf =
    Monster.Builder.(start b |> add_name name |> finish) |> Monster.finish_buf p b
  in
  let (T.Root (view, m)) = Monster.root p buf in
  let b = T.Builder.create () in
  let repacked = Monster.pack b (Monster.unpack view m) |> Monster.finish_buf p b in
  let (T.Root (view, m)) = Monster.root p repacked in
  List.iter
    (fun (name, absent) -> Alcotest.(check bool) name true absent)
    [ "inventory", T.Option.is_none (Monster.inventory view m)
    ; "test4", T.Option.is_none (Monster.test4 view m)
    ; "testarrayofstring", T.Option.is_none (Monster.testarrayofstring view m)
    ; "testarrayoftables", T.Option.is_none (Monster.testarrayoftables view m)
    ; "vector_of_longs", T.Option.is_none (Monster.vector_of_longs view m)
    ]
;;

let test_cases =
  [ Alcotest.test_case "unknown union tag" `Quick check_unknown_tag
  ; Alcotest.test_case
      "absent union vector stays absent"
      `Quick
      check_union_vector_stays_absent
  ; Alcotest.test_case "absent vectors stay absent" `Quick check_vectors_stay_absent
  ]
;;
