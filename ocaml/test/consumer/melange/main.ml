(* Build a Monster, then verify and read it through both backends. *)

module Fb = Flatbuffers
module P = Fb.Primitives
module Rt = Monster.Rt
open Monster.MyGame.Sample

let check (type b) (p : b P.t) (buf : b) =
  (match Monster.verify p buf with
   | Ok () -> ()
   | Error e -> failwith (Fb.Verifier.error_to_string e));
  let (Rt.Root (b, m)) = Monster.root p buf in
  assert (Monster.hp b m = 300);
  assert (Rt.String.to_string b (Rt.Option.get (Monster.name b m)) = "Orc")
;;

let () =
  let b = Rt.Builder.create () in
  let name = Rt.String.create b "Orc" in
  let root = Monster.Builder.(start b |> add_hp 300 |> add_name name |> finish) in
  let buf = Monster.finish_buf P.Bytes b root in
  check P.Bytes buf;
  check P.JsDataView (Fb.Js_dataview.of_bytes buf ~off:0 ~len:(Bytes.length buf));
  print_endline "melange consumer: ok"
;;
