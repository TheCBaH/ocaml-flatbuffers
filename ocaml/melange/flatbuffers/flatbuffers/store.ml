(* Copyright 2026 Vladimir N. Silyaev
   SPDX-License-Identifier: Apache-2.0 *)

(* A [Uint8Array] store: finishing needs no conversion from a [bytes] array and
   floats are written directly. *)

module A = Js.Typed_array.Uint8Array
module D = Js.Typed_array.DataView

type t =
  { u8 : A.t
  ; dv : D.t
  ; view : Js_dataview.t (* reads the same buffer as [dv] *)
  }

type view = Js_dataview.t

external set_at : A.t -> A.t -> int -> unit = "set" [@@mel.send]

(* [ArrayBuffer.slice] copies into a buffer of exactly [last - first] bytes. *)
external slice : Js.arrayBuffer -> int -> int -> Js.arrayBuffer = "slice" [@@mel.send]
external char_code : string -> int -> int = "charCodeAt" [@@mel.send]

let prim = Primitives.JsDataView
let view s = s.view

let create len =
  let ab = Js.Typed_array.ArrayBuffer.make len in
  { u8 = A.fromBuffer ab (); dv = D.make ab; view = Js_dataview.of_buffer ab }
;;

let length s = D.byteLength s.dv

let extend s n =
  let larger = create (length s + n) in
  set_at larger.u8 s.u8 n;
  larger
;;

let check s i width =
  if i < 0 || i > length s - width then invalid_arg "index out of bounds"
;;

let get s i =
  check s i 1;
  Char.unsafe_chr (D.getUint8 i s.dv)
;;

let fill_zero s i n =
  check s i n;
  for j = i to i + n - 1 do
    A.unsafe_set s.u8 j 0
  done
;;

(* [DataView] setters check their bounds. *)
let set_int16_le s i x = D.setInt16LittleEndian i x s.dv
let set_int32_le s i x = D.setInt32LittleEndian i (Int32.to_int x) s.dv

let set_int64_le s i x =
  check s i 8;
  set_int32_le s i (Int64.to_int32 x);
  set_int32_le s (i + 4) (Int64.to_int32 (Int64.shift_right_logical x 32))
;;

let set_scalar (type a) (ty : a Primitives.ty) s i (x : a) =
  match ty with
  | TBool -> D.setInt8 i (if x then 1 else 0) s.dv
  | TByte -> D.setInt8 i x s.dv
  | TUByte -> D.setUint8 i (Char.code x) s.dv
  | TShort -> set_int16_le s i x
  | TUShort -> set_int16_le s i x
  | TInt -> set_int32_le s i x
  | TUInt -> set_int32_le s i x
  | TLong -> set_int64_le s i x
  | TULong -> set_int64_le s i x
  | TFloat -> D.setFloat32LittleEndian i x s.dv
  | TDouble -> D.setFloat64LittleEndian i x s.dv
;;

let set_string s i x =
  let n = String.length x in
  check s i n;
  for j = 0 to n - 1 do
    A.unsafe_set s.u8 (i + j) (char_code x j)
  done
;;

let set_bytes s i x =
  let n = Bytes.length x in
  check s i n;
  for j = 0 to n - 1 do
    A.unsafe_set s.u8 (i + j) (Char.code (Bytes.unsafe_get x j))
  done
;;

let set_buf prim src s i len = set_string s i (Primitives.get_string prim src ~off:0 ~len)

(* Much faster than [Array.from]. *)
let to_bytes s ~off ~len =
  let b = Bytes.create len in
  for j = 0 to len - 1 do
    Bytes.unsafe_set b j (Char.unsafe_chr (A.unsafe_get s.u8 (off + j)))
  done;
  b
;;

let to_buf (type b) (prim : b Primitives.t) s ~off ~len : b =
  match prim with
  | Primitives.Bytes -> to_bytes s ~off ~len
  | Primitives.String -> Js_dataview.substring s.view ~off ~len
  | Primitives.JsDataView -> Js_dataview.of_buffer (slice (A.buffer s.u8) off (off + len))
;;
