(** The builder's backing storage, implemented separately for Melange. *)

type t

(** What [prim] reads; shares the storage of a [t]. *)
type view = Primitives.view

val prim : view Primitives.t
val view : t -> view
val create : int -> t
val length : t -> int

(** [extend s n] is a larger copy of [s] with [n] bytes added at the front. *)
val extend : t -> int -> t

val get : t -> int -> char
val fill_zero : t -> int -> int -> unit
val set_scalar : 'a Primitives.ty -> t -> int -> 'a -> unit
val set_int16_le : t -> int -> int -> unit
val set_int32_le : t -> int -> int32 -> unit
val set_int64_le : t -> int -> int64 -> unit
val set_string : t -> int -> string -> unit
val set_bytes : t -> int -> bytes -> unit
val set_buf : 'b Primitives.t -> 'b -> t -> int -> int -> unit
val to_buf : 'b Primitives.t -> t -> off:int -> len:int -> 'b
