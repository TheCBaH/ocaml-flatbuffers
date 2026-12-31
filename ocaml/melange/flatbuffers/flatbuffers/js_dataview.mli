(* Copyright 2026 Vladimir N. Silyaev
   SPDX-License-Identifier: Apache-2.0 *)

(** Thin abstraction over JavaScript DataView for FlatBuffer reads. *)

type t

(** A view of the whole buffer, without copying. *)
val of_buffer : Js.arrayBuffer -> t

val length : t -> int
val get : t -> int -> char
val get_int8 : t -> int -> int
val get_uint16_le : t -> int -> int
val get_int16_le : t -> int -> int
val get_int32_le : t -> int -> int32
val get_int64_le : t -> int -> int64
val get_float32_le : t -> int -> float
val get_float64_le : t -> int -> float
val set_int8 : t -> int -> int -> unit
val set_int16_le : t -> int -> int -> unit
val set_int32_le : t -> int -> int32 -> unit
val set_int64_le : t -> int -> int64 -> unit
val set_float32_le : t -> int -> float -> unit
val set_float64_le : t -> int -> float -> unit
val substring : t -> off:int -> len:int -> string
val of_bytes : bytes -> off:int -> len:int -> t
