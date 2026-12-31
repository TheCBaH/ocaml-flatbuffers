(* Read an Inventory from an ArrayBuffer and hand its strings to JavaScript. *)

module P = Flatbuffers.Primitives
module Dv = Flatbuffers.Js_dataview
module Js_utf8 = Flatbuffers.Js_utf8
module Rt = Inventory.Rt
open Inventory.Demo

type uint8array

external uint8array : int -> uint8array = "Uint8Array" [@@mel.new]
external set : uint8array -> int -> char -> unit = "" [@@mel.set_index]
external array_buffer : uint8array -> Js.arrayBuffer = "buffer" [@@mel.get]

(* Stands for a message received from JavaScript. *)
let encode (owner : Js.String.t) : Js.arrayBuffer =
  let b = Rt.Builder.create () in
  let owner = Js_utf8.create_js_string Rt.String.create b owner in
  let root = Inventory.create ~owner b in
  let message = Inventory.finish_buf P.Bytes b root in
  let array = uint8array (Bytes.length message) in
  Bytes.iteri (set array) message;
  array_buffer array
;;

(* The buffer is read in place, without a copy. *)
let decode (message : Js.arrayBuffer) : Js.String.t =
  match Inventory.root_verified P.JsDataView (Dv.of_buffer message) with
  | Error e -> failwith (Flatbuffers.Verifier.error_to_string e)
  | Ok (Rt.Root (b, inventory)) ->
    let owner = Rt.Option.get (Inventory.owner b inventory) in
    Js_utf8.js_string Rt.String.to_string b owner
;;

let () =
  let owner = decode (encode {js|Zoë|js}) in
  assert (owner = {js|Zoë|js});
  Js.log owner
;;
