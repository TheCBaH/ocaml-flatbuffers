(* Copyright 2026 Vladimir N. Silyaev
   SPDX-License-Identifier: Apache-2.0 *)

type t = Js.Typed_array.DataView.t

let of_buffer = Js.Typed_array.DataView.make
let length (dv : t) = Js.Typed_array.DataView.byteLength dv
let get (dv : t) i = Char.chr (Js.Typed_array.DataView.getUint8 i dv)
let get_int8 (dv : t) i = Js.Typed_array.DataView.getInt8 i dv
let get_uint16_le (dv : t) i = Js.Typed_array.DataView.getUint16LittleEndian i dv
let get_int16_le (dv : t) i = Js.Typed_array.DataView.getInt16LittleEndian i dv

let get_int32_le (dv : t) i =
  Int32.of_int (Js.Typed_array.DataView.getInt32LittleEndian i dv)
;;

let get_int64_le (dv : t) i =
  let lo = Int64.of_int32 (get_int32_le dv i) in
  let lo = Int64.logand lo 0xFFFFFFFFL in
  let hi = Int64.of_int32 (get_int32_le dv (i + 4)) in
  Int64.logor lo (Int64.shift_left hi 32)
;;

let get_float32_le (dv : t) i = Js.Typed_array.DataView.getFloat32LittleEndian i dv
let get_float64_le (dv : t) i = Js.Typed_array.DataView.getFloat64LittleEndian i dv
let set_int8 (dv : t) i x = Js.Typed_array.DataView.setInt8 i x dv
let set_int16_le (dv : t) i x = Js.Typed_array.DataView.setInt16LittleEndian i x dv

let set_int32_le (dv : t) i x =
  Js.Typed_array.DataView.setInt32LittleEndian i (Int32.to_int x) dv
;;

let set_int64_le (dv : t) i x =
  if i < 0 || i > length dv - 8 then invalid_arg "index out of bounds";
  set_int32_le dv i (Int64.to_int32 x);
  set_int32_le dv (i + 4) (Int64.to_int32 (Int64.shift_right_logical x 32))
;;

let set_float32_le (dv : t) i x = Js.Typed_array.DataView.setFloat32LittleEndian i x dv
let set_float64_le (dv : t) i x = Js.Typed_array.DataView.setFloat64LittleEndian i x dv

external from_char_codes
  :  (_[@mel.as {json|null|json}])
  -> Js.Typed_array.Uint8Array.t
  -> string
  = "apply"
[@@mel.scope "String", "fromCharCode"]

(* The argument count of a JavaScript call is limited. *)
let chunk = 8192

let substring (dv : t) ~off ~len =
  if off < 0 || len < 0 || off > length dv - len then invalid_arg "index out of bounds";
  let u8 =
    Js.Typed_array.Uint8Array.fromBuffer
      (Js.Typed_array.DataView.buffer dv)
      ~off:(Js.Typed_array.DataView.byteOffset dv + off)
      ~len
      ()
  in
  if len <= chunk
  then from_char_codes u8
  else (
    let rec loop pos acc =
      if pos >= len
      then acc
      else (
        let end_ = Stdlib.min len (pos + chunk) in
        let part = Js.Typed_array.Uint8Array.subarray ~start:pos ~end_ u8 in
        loop end_ (acc ^ from_char_codes part))
    in
    loop 0 "")
;;

let of_bytes (src : bytes) ~off ~len =
  let ab = Js.Typed_array.ArrayBuffer.make len in
  let u8 = Js.Typed_array.Uint8Array.fromBuffer ab () in
  for j = 0 to len - 1 do
    Js.Typed_array.Uint8Array.unsafe_set u8 j (Char.code (Bytes.get src (off + j)))
  done;
  Js.Typed_array.DataView.make ab
;;
