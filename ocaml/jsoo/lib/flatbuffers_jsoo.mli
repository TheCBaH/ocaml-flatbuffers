(** Conversions between typed arrays and buffers of the
    [Flatbuffers.Primitives.Bigstring] backend. Both directions share memory. *)

open Js_of_ocaml

val of_uint8Array : Typed_array.uint8Array Js.t -> Bigstringaf.t
val to_uint8Array : Bigstringaf.t -> Typed_array.uint8Array Js.t
