(* Copyright 2026 Vladimir N. Silyaev
   SPDX-License-Identifier: Apache-2.0 *)

module A = Js.Typed_array.Uint8Array

type encoder
type decoder

external encoder : unit -> encoder = "TextEncoder" [@@mel.new]
external encode : encoder -> Js.String.t -> A.t = "encode" [@@mel.send]

external decoder : string -> < ignoreBOM : bool > Js.t -> decoder = "TextDecoder"
[@@mel.new]

external decode : decoder -> A.t -> Js.String.t = "decode" [@@mel.send]
external char_code : string -> int -> int = "charCodeAt" [@@mel.send]

let encoder = encoder ()
let decoder = decoder "utf-8" [%mel.obj { ignoreBOM = true }]

let js_string to_string buf s =
  let bytes = to_string buf s in
  let u8 = A.fromBuffer (Js.Typed_array.ArrayBuffer.make (String.length bytes)) () in
  for i = 0 to String.length bytes - 1 do
    A.unsafe_set u8 i (char_code bytes i)
  done;
  decode decoder u8
;;

let create_js_string create builder s =
  let u8 = encode encoder s in
  let dv = Js_dataview.of_buffer (A.buffer u8) in
  create builder (Js_dataview.substring dv ~off:(A.byteOffset u8) ~len:(A.byteLength u8))
;;
