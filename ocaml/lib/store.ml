(* Aliases rather than wrappers: bytecode, and so js_of_ocaml, does not inline
   across modules. *)
type t = bytes
type view = bytes

let prim = Primitives.Bytes
let[@inline] view s = s
let create = Bytes.create
let[@inline] length s = Bytes.length s
let extend s n = Bytes.extend s n 0
let[@inline] get s i = Bytes.get s i
let[@inline] fill_zero s i n = Bytes.fill s i n '\000'
let set_scalar = Primitives.set_scalar
let set_int16_le = Primitives.set_int16_le
let set_int32_le = Primitives.set_int32_le
let set_int64_le = Primitives.set_int64_le
let[@inline] set_string s i x = Bytes.blit_string x 0 s i (String.length x)
let[@inline] set_bytes s i x = Bytes.blit x 0 s i (Bytes.length x)

let[@inline] set_buf prim src s i len =
  Primitives.blit_to_bytes prim src ~off:0 s ~dst_off:i ~len
;;

let to_buf = Primitives.buf_of_bytes
