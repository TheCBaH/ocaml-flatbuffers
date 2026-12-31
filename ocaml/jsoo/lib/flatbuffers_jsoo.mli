(** Typed arrays and JavaScript strings for js_of_ocaml and Wasm.

    The functions taking a function first are meant to be given generated or
    [Rt] ones, whose types this library cannot name. *)

open Js_of_ocaml

(** Conversions between typed arrays and buffers of the
    [Flatbuffers.Primitives.Bigstring] backend. Both directions share memory. *)

val of_uint8Array : Typed_array.uint8Array Js.t -> Bigstringaf.t
val to_uint8Array : Bigstringaf.t -> Typed_array.uint8Array Js.t

(** [root_of_uint8Array Monster.root a] reads the message in [a] in place. *)
val root_of_uint8Array
  :  (Bigstringaf.t Flatbuffers.Primitives.t -> Bigstringaf.t -> 'root)
  -> Typed_array.uint8Array Js.t
  -> 'root

(** [finish_uint8Array Monster.finish_buf builder offset] *)
val finish_uint8Array
  :  (Bigstringaf.t Flatbuffers.Primitives.t -> 'builder -> 'offset -> Bigstringaf.t)
  -> 'builder
  -> 'offset
  -> Typed_array.uint8Array Js.t

(** [js_string Rt.String.to_string buf s] decodes UTF-8; invalid sequences
    become U+FFFD. *)
val js_string : ('buf -> 'string -> string) -> 'buf -> 'string -> Js.js_string Js.t

(** [create_js_string Rt.String.create builder s] stores [s] as UTF-8. *)
val create_js_string
  :  ('builder -> string -> 'offset)
  -> 'builder
  -> Js.js_string Js.t
  -> 'offset
