(** JavaScript strings. An OCaml string is a JavaScript string holding one byte
    per character, so other text must be converted to UTF-8.

    The functions take generated or [Rt] ones, whose types this library cannot
    name. *)

(** [js_string Rt.String.to_string buf s] decodes UTF-8; invalid sequences
    become U+FFFD. *)
val js_string : ('buf -> 'string -> string) -> 'buf -> 'string -> Js.String.t

(** [create_js_string Rt.String.create builder s] stores [s] as UTF-8. *)
val create_js_string
  :  ('builder -> string -> 'offset)
  -> 'builder
  -> Js.String.t
  -> 'offset
