(* Exchange an Inventory with JavaScript as a Uint8Array. *)

open Js_of_ocaml
module P = Flatbuffers.Primitives
module Rt = Inventory.Rt
open Inventory.Demo

let encode (owner : Js.js_string Js.t) : Typed_array.uint8Array Js.t =
  let b = Rt.Builder.create () in
  let owner = Flatbuffers_jsoo.create_js_string Rt.String.create b owner in
  let root = Inventory.create ~owner b in
  Flatbuffers_jsoo.finish_uint8Array Inventory.finish_buf b root
;;

(* The array is read in place, without a copy. *)
let decode (message : Typed_array.uint8Array Js.t) : Js.js_string Js.t =
  let buf = Flatbuffers_jsoo.of_uint8Array message in
  match Inventory.root_verified P.Bigstring buf with
  | Error e -> failwith (Flatbuffers.Verifier.error_to_string e)
  | Ok (Rt.Root (b, inventory)) ->
    let owner = Rt.Option.get (Inventory.owner b inventory) in
    Flatbuffers_jsoo.js_string Rt.String.to_string b owner
;;

let () =
  let owner = decode (encode (Js.string "Zo\xc3\xab")) in
  assert (Js.to_string owner = "Zo\xc3\xab");
  print_endline (Js.to_string owner)
;;
