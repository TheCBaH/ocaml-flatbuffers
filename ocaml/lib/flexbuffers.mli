(* Copyright 2026 Vladimir N. Silyaev
   SPDX-License-Identifier: Apache-2.0 *)

(** Zero-copy FlexBuffers reader, semantic verifier and builder.

    Values retain the supplied backing buffer. The accessors do not perform
    bounds checks; call {!root_verified} or {!verify} before traversing
    untrusted data. *)

type value_type =
  | Null
  | Int
  | UInt
  | Float
  | Key
  | String
  | Indirect_int
  | Indirect_uint
  | Indirect_float
  | Map
  | Vector
  | Vector_int
  | Vector_uint
  | Vector_float
  | Vector_key
  | Vector_string_deprecated
  | Vector_int2
  | Vector_uint2
  | Vector_float2
  | Vector_int3
  | Vector_uint3
  | Vector_float3
  | Vector_int4
  | Vector_uint4
  | Vector_float4
  | Blob
  | Bool
  | Vector_bool

type t

val value_type : t -> value_type
val is_null : t -> bool
val as_bool : t -> bool option
val as_int64 : t -> int64 option
val as_uint64_bits : t -> int64 option
val as_float : t -> float option
val as_string : t -> string option
val as_key : t -> string option

module Blob : sig
  type value = t
  type t

  val length : t -> int
  val get : t -> int -> char
  val to_bytes : t -> bytes
end

val as_blob : t -> Blob.t option

module Vector : sig
  type value = t
  type t

  val length : t -> int
  val element_type : t -> value_type option
  val get : t -> int -> value
  val iter : (value -> unit) -> t -> unit
  val to_list : t -> value list
  val to_array : t -> value array
end

val as_vector : t -> Vector.t option

module Map : sig
  type value = t
  type t

  val length : t -> int
  val keys : t -> Vector.t
  val values : t -> Vector.t
  val find : t -> string -> value option
  val get : t -> int -> string * value
end

val as_map : t -> Map.t option

(** Read the FlexBuffer from [off] (inclusive) through [off + len] (exclusive).
    [len] defaults to the remainder of the supplied buffer. Raises
    [Invalid_argument] if the root trailer itself is malformed. *)
val root : ?off:int -> ?len:int -> 'b Primitives.t -> 'b -> t

type options =
  { max_depth : int
  ; max_values : int
  ; max_apparent_size : int
  ; check_alignment : bool
  ; check_string_terminator : bool
  ; check_utf8 : bool
  ; check_map_order : bool
  }

val default_options : options

type error_kind =
  | Out_of_bounds
  | Arithmetic_overflow
  | Invalid_byte_width of int
  | Invalid_type of int
  | Invalid_offset
  | Invalid_alignment of int
  | Missing_terminator
  | Invalid_utf8
  | Map_length_mismatch
  | Unsorted_map_keys
  | Depth_limit_exceeded
  | Value_limit_exceeded
  | Apparent_size_limit_exceeded

type error = private
  { kind : error_kind
  ; offset : int
  }

val pp_error_kind : Format.formatter -> error_kind -> unit
val pp_error : Format.formatter -> error -> unit
val error_to_string : error -> string

(** Verify the FlexBuffer from [off] (inclusive) through [off + len]
    (exclusive). The verifier never raises for malformed input. *)
val verify
  :  ?options:options
  -> ?off:int
  -> ?len:int
  -> 'b Primitives.t
  -> 'b
  -> (unit, error) result

(** As {!verify}, also returning the apparent size visited, for callers that
    share a budget. [options.max_depth] may be 0. *)
val verify_charged
  :  options:options
  -> off:int
  -> len:int
  -> 'b Primitives.t
  -> 'b
  -> (int, error) result

val root_verified
  :  ?options:options
  -> ?off:int
  -> ?len:int
  -> 'b Primitives.t
  -> 'b
  -> (t, error) result

(** Front-to-back construction of FlexBuffers.

    Each adding function appends one value to the innermost open {!vector} or
    {!map}, or provides the root:
    {[
      let b = Builder.create () in
      Builder.map b (fun () ->
        Builder.key b "name";
        Builder.string b "Orc";
        Builder.key b "hp";
        Builder.int b 300);
      Builder.finish Primitives.Bytes b
    ]}
    Integers and floats take the narrowest width that holds them exactly. The
    output is what upstream's C++ builder writes for the same calls. *)
module Builder : sig
  type t

  (** [share_keys] (default true) and [share_strings] (default false) write
      equal keys and strings once. *)
  val create : ?init_capacity:int -> ?share_keys:bool -> ?share_strings:bool -> unit -> t

  (** Discard everything added since the last {!finish}. *)
  val reset : t -> unit

  val null : t -> unit
  val bool : t -> bool -> unit
  val int : t -> int -> unit
  val int64 : t -> int64 -> unit
  val uint64_bits : t -> int64 -> unit
  val float : t -> float -> unit

  (** Scalars stored outside their vector or map, so that a wide one does not
      widen its siblings. *)
  val indirect_int64 : t -> int64 -> unit

  val indirect_uint64_bits : t -> int64 -> unit
  val indirect_float : t -> float -> unit

  (** Strings and keys are not checked for UTF-8, which {!verify} requires by
      default. Use {!blob} for binary data. *)
  val string : t -> string -> unit

  val blob : t -> bytes -> unit

  (** A key, before each value of a {!map}. Raises [Invalid_argument] if it
      contains a NUL byte. *)
  val key : t -> string -> unit

  (** [vector b f] is a vector of the values [f] adds. If [f] raises, nothing
      is added. *)
  val vector : t -> (unit -> unit) -> unit

  (** [map b f] is a map of the keys and values [f] adds in turn, in any order.
      Raises [Invalid_argument] unless they alternate and the keys differ. *)
  val map : t -> (unit -> unit) -> unit

  (** Typed vectors. With [fixed] the length, which must be 2, 3 or 4, is part
      of the type and not stored. *)
  val int_vector : ?fixed:bool -> t -> int64 array -> unit

  val uint_vector : ?fixed:bool -> t -> int64 array -> unit
  val float_vector : ?fixed:bool -> t -> float array -> unit
  val bool_vector : t -> bool array -> unit
  val key_vector : t -> string array -> unit

  (** Return the buffer holding the single root value and {!reset} the builder.
      Raises [Invalid_argument] inside {!vector} or {!map}, or unless exactly
      one value was added. *)
  val finish : 'b Primitives.t -> t -> 'b
end
