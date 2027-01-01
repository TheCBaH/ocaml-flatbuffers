open Js_of_ocaml

let of_uint8Array = Typed_array.Bigstring.of_uint8Array
let to_uint8Array = Typed_array.Bigstring.to_uint8Array
let root_of_uint8Array root a = root Flatbuffers.Primitives.Bigstring (of_uint8Array a)

let finish_uint8Array finish builder root =
  to_uint8Array (finish Flatbuffers.Primitives.Bigstring builder root)
;;

let js_string to_string buf s = Js.string (to_string buf s)
let create_js_string create builder s = create builder (Js.to_string s)
