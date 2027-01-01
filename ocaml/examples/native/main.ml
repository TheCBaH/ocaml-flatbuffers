(* Build an Inventory, verify it, read it, change it and convert it. *)

module P = Flatbuffers.Primitives
module Rt = Inventory.Rt
open Inventory.Demo

(* Referenced strings, vectors and tables are built before their parent. *)
let build () =
  let b = Rt.Builder.create () in
  let owner = Rt.String.create b "Orc" in
  let potion =
    let name = Rt.String.create b "potion" in
    Item.Builder.(start b |> add_name name |> add_count 3l |> finish)
  in
  let axe = Item.create ~name:(Rt.String.create b "axe") b in
  let items = Item.Vector.create b [| potion; axe |] in
  let icon = Rt.UByte.Vector.create_of_string b "\x89PNG" in
  let root = Inventory.create ~owner ~items ~icon b in
  Inventory.finish_buf P.Bytes b root
;;

let read buf =
  (* Check untrusted input once; the accessors do not check bounds. *)
  match Inventory.root_verified P.Bytes buf with
  | Error e -> failwith (Flatbuffers.Verifier.error_to_string e)
  | Ok (Rt.Root (b, inventory)) ->
    let string s = Rt.String.to_string b s in
    let owner = Rt.Option.to_option (Inventory.owner b inventory) in
    assert (Option.map string owner = Some "Orc");
    let items = Rt.Option.get (Inventory.items b inventory) in
    Item.Vector.iter
      b
      (fun item ->
         Printf.printf "%s x%ld\n" (string (Item.name b item)) (Item.count b item))
      items;
    let icon = Rt.Option.get (Inventory.icon b inventory) in
    assert (Rt.UByte.Vector.to_string b icon = "\x89PNG")
;;

(* The object API copies the whole message into records and back. *)
let restock buf =
  let (Rt.Root (b, inventory)) = Inventory.root P.Bytes buf in
  let obj = Inventory.unpack b inventory in
  let arrow = { (Item.default_obj ()) with name = "arrow" } in
  let builder = Rt.Builder.create () in
  let items = Array.append obj.items [| arrow |] in
  let root = Inventory.pack builder { obj with items } in
  Inventory.finish_buf P.Bytes builder root
;;

(* A stored scalar can be overwritten; one left at its default is absent. *)
let drink buf =
  let (Rt.Mut_root (m, inventory)) = Inventory.root_mut P.Mutable.Bytes buf in
  let b = Rt.read_only m in
  let items = Rt.Option.get (Inventory.items b inventory) in
  let potion = Item.Vector.get b items 0 in
  let axe = Item.Vector.get b items 1 in
  assert (Item.Mutate.count m potion 2l);
  assert (not (Item.Mutate.count m axe 2l));
  assert (Item.count b potion = 2l)
;;

let () =
  let buf = build () in
  assert (Inventory.has_identifier P.Bytes buf);
  read buf;
  read (restock buf);
  drink buf;
  let truncated = Bytes.sub buf 0 (Bytes.length buf / 2) in
  assert (Result.is_error (Inventory.verify P.Bytes truncated))
;;
