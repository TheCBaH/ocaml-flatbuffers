(* Original OCaml implementation by dmitrig, 2022-2023.
   Modified by Vladimir N. Silyaev, 2026.
   SPDX-License-Identifier: Apache-2.0 *)

(* [Sys.int_size] must be tested in the compiled code: js_of_ocaml and Wasm
   share the library built on a 64-bit host but have narrower integers. *)
let[@inline] as_signed bits i =
  let shift = Sys.int_size - bits in
  (i lsl shift) asr shift
;;

let int32_unsigned_max_int = Int32.of_int Stdlib.max_int

(* [Int32.unsigned_to_int] returns an option. Baseline native and JavaScript
   compilers allocate its [Some] result in this offset-read hot path, so keep
   the same bounds semantics without the intermediate option. *)
let[@inline] int32_unsigned_to_int n =
  if Sys.int_size > 32
  then Int32.to_int n land ((0xFFFF lsl 16) lor 0xFFFF)
  else if compare Int32.zero n <= 0 && compare n int32_unsigned_max_int <= 0
  then Int32.to_int n
  else failwith "int32_unsigned_to_int overflow"
;;

(* common fb mappings when using stdlib types *)
(* module StdlibT = struct *)
(*   type bool = Bool.t *)
(*   type byte = Int.t *)
(*   type ubyte = Char.t *)
(*   type short = Int.t *)
(*   type ushort = Int.t *)
(*   type int = Int32.t *)
(*   type uint = Int32.t *)
(*   type long = Int64.t *)
(*   type ulong = Int64.t *)
(*   type float = Float.t *)
(*   type double = Float.t *)
(* end *)
