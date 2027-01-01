(* Build a Monster, pass it through a Uint8Array, then verify and read it. *)

open Js_of_ocaml
module P = Flatbuffers.Primitives
module Rt = Monster.Rt
open Monster.MyGame.Sample

let () =
  let b = Rt.Builder.create () in
  let name = Rt.String.create b "Orc" in
  let root = Monster.Builder.(start b |> add_hp 300 |> add_name name |> finish) in
  let message = Bytes.to_string (Monster.finish_buf P.Bytes b root) in
  (* A view at a non-zero byteOffset, as received from a framed stream. *)
  let len = String.length message in
  let frame = Bigstringaf.create (len + 8) in
  String.iteri (fun i c -> Bigstringaf.set frame (i + 8) c) message;
  let view = (Flatbuffers_jsoo.to_uint8Array frame)##subarray 8 (len + 8) in
  let buf = Flatbuffers_jsoo.of_uint8Array view in
  (match Monster.verify P.Bigstring buf with
   | Ok () -> ()
   | Error e -> failwith (Flatbuffers.Verifier.error_to_string e));
  let (Rt.Root (buf', m)) = Monster.root P.Bigstring buf in
  assert (Monster.hp buf' m = 300);
  assert (Rt.String.to_string buf' (Rt.Option.get (Monster.name buf' m)) = "Orc");
  Typed_array.set view 0 0xff;
  assert (Bigstringaf.get frame 8 = '\xff');
  assert (Bigstringaf.get buf 0 = '\xff');
  print_endline "consumer: ok"
;;
