(* Original OCaml implementation by dmitrig, 2022-2023.
   Modified by Vladimir N. Silyaev, 2026.
   SPDX-License-Identifier: Apache-2.0 *)

(** Back-to-front construction of FlatBuffers messages. *)

(** An offset identifies a completed object already serialized by a builder.
    Offsets are valid only with the builder and build cycle that created them;
    using one after {!reset} or {!finish}, or with another builder, raises
    [Invalid_argument]. There is no public null/sentinel offset: optional
    references are represented by omitting their table slot.

    The parameter is what the object holds, and is checked between generated
    modules. The constructors of this module cannot know it, so they return an
    offset of any type. *)
type 'a offset

(** Forget what an object holds, to put the members of a union in one vector. *)
val erase : 'a offset -> unit offset

type t

(** [create ~init_capacity ()] creates an idle builder. The capacity is a hint;
    it grows automatically and is retained when the builder is reused.

    With [force_defaults] a scalar equal to its default is written like any
    other value, which also keeps the sign of a [-0.0] given for a [0.0]
    default. *)
val create : ?init_capacity:int -> ?force_defaults:bool -> unit -> t

(** Clear an idle builder for reuse. Raises [Invalid_argument] if a table or
    vector is open. The backing buffer is retained. *)
val reset : t -> unit

(** Current size of the retained backing buffer. *)
val capacity : t -> int

(** [trim ?capacity b] clears an idle builder and releases backing-buffer
    capacity above [capacity]. The default is the builder's initial capacity;
    capacities below the 16-byte implementation minimum are rounded up. It
    never grows a smaller buffer. Raises [Invalid_argument] for a negative
    capacity or while a table or vector is open. *)
val trim : ?capacity:int -> t -> unit

(** Begin a table with field IDs from zero (inclusive) to [n_fields]
    (exclusive). A table cannot be nested inside another table or an open
    vector. *)
val start_table : t -> n_fields:int -> t

(** [require_slot b id name] raises [Invalid_argument] naming [name] unless
    field [id] has been added to the open table. The table stays open. *)
val require_slot : t -> int -> string -> unit

(** Finish the open table and return its offset. Raises [Invalid_argument] when
    no table is open, or if the table or its vtable exceeds 65535 bytes. *)
val end_table : t -> 'a offset

(** [finish prim b root] writes the root header, returns the completed buffer,
    and resets [b] for reuse. [root] must have been created by [b] during the
    current build cycle. The builder must be idle.

    [identifier] must be 4 bytes. 32-bit vectors, 32-bit offsets and buffers
    without 64-bit content are limited to 2^31-1 bytes; exceeding a limit
    raises [Invalid_argument]. *)
val finish
  :  ?identifier:string
  -> ?size_prefixed:bool
  -> 'a Primitives.t
  -> t
  -> 'b offset
  -> 'a

(** The builder's own storage: [bytes], or a [DataView] under Melange. *)
type view = Primitives.view

(** [finish_view b root] is {!finish} without the copy: it returns the
    builder's storage with the offset and length of the message in it. The
    contents are only valid until [b] is next used to build, and must not be
    modified. *)
val finish_view
  :  ?identifier:string
  -> ?size_prefixed:bool
  -> t
  -> 'a offset
  -> view * int * int

(** Add scalar, reference, union, and inline-struct fields to the open table.
    Field IDs must be within the count passed to {!start_table}. References must
    identify objects already built by the same builder. A scalar equal to its
    default is omitted unless the builder was created with [force_defaults]. Struct writers may only write within the reserved
    [size]-byte region and should use {!Unsafe.set_scalar} and
    {!Unsafe.set_padding}. All misuse is reported with [Invalid_argument]. *)
val push_slot_scalar : 'a Primitives.ty -> int -> 'a -> t -> t

val push_slot_scalar_default : 'a Primitives.ty -> int -> default:'a -> 'a -> t -> t
val push_slot_ref : int -> 'a offset -> t -> t
val push_slot_ref64 : int -> 'a offset -> t -> t
val push_slot_union : int -> int -> Primitives.T.ubyte -> 'a offset -> t -> t
val push_slot_struct : (t -> int -> 'a -> unit) -> int -> int -> int -> 'a -> t -> t

(** Create complete vectors and strings while the builder is idle. Reference
    arrays must contain completed-object offsets previously returned by the
    same builder in its current build cycle; all offsets are validated before
    the builder moves. Repeated offsets are allowed and element order is
    preserved. The [size] supplied to a struct-vector writer is the exact
    writable size of each element, and [align] its schema alignment, a
    positive power of two. *)
val create_vector : 'a Primitives.ty -> t -> 'a array -> 'v offset

val create_vector_ref : t -> 'a offset array -> 'b offset
val create_vector_ref64 : t -> 'a offset array -> 'b offset

(** Copy and sort completed table offsets before building a reference vector.
    Generated keyed-table modules supply a schema-aware comparator. *)
val create_sorted_vector_ref
  :  t
  -> compare:('a offset -> 'a offset -> int)
  -> 'a offset array
  -> 'b offset

val compare_table_scalar_key
  :  'a Primitives.ty
  -> voff:int
  -> default:'a
  -> t
  -> 'b offset
  -> 'b offset
  -> int

val compare_table_string_key : voff:int -> t -> 'a offset -> 'a offset -> int

(** [create_union_vector tag_type b tags values] creates the parallel tag and
    value vectors required by a vector of unions and returns them in that
    order. [None] is the internal null payload for a [NONE] tag. Tag/value
    lengths and every present offset are validated before the builder moves. *)
val create_union_vector
  :  'a Primitives.ty
  -> t
  -> 'a array
  -> 'b offset option array
  -> 'c offset * 'd offset

val create_vector64 : 'a Primitives.ty -> t -> 'a array -> 'v offset

val create_vector64_struct
  :  (t -> int -> 'a -> unit)
  -> size:int
  -> align:int
  -> t
  -> 'a array
  -> 'v offset

val create_vector_struct
  :  (t -> int -> 'a -> unit)
  -> size:int
  -> align:int
  -> t
  -> 'a array
  -> 'v offset

(** [create_vector_init ty b n f] is [create_vector ty b (Array.init n f)]
    without the array. [f] is called in index order while the vector is open, so
    it cannot build anything; if it raises, the builder is idle again. The
    struct and [64] forms follow their array counterparts. *)
val create_vector_init : 'a Primitives.ty -> t -> int -> (int -> 'a) -> 'v offset

val create_vector_struct_init
  :  (t -> int -> 'a -> unit)
  -> size:int
  -> align:int
  -> t
  -> int
  -> (int -> 'a)
  -> 'v offset

val create_vector64_init : 'a Primitives.ty -> t -> int -> (int -> 'a) -> 'v offset

val create_vector64_struct_init
  :  (t -> int -> 'a -> unit)
  -> size:int
  -> align:int
  -> t
  -> int
  -> (int -> 'a)
  -> 'v offset

(** Byte vectors copied in bulk. [create_of_buf] copies a whole buffer of any
    backend. The [64] forms build vectors with a 64-bit length. *)
val create_of_string : t -> string -> 'v offset

val create_of_bytes : t -> bytes -> 'v offset
val create_of_buf : 'b Primitives.t -> t -> 'b -> 'v offset
val create64_of_string : t -> string -> 'v offset
val create64_of_bytes : t -> bytes -> 'v offset
val create64_of_buf : 'b Primitives.t -> t -> 'b -> 'v offset

(** Serialize one standalone struct so it can be referenced by a union. The
    writer receives a reserved [size]-byte region at setter position zero.
    [size] must be positive and [align] must be a positive power of two. *)
val create_struct
  :  (t -> int -> 'a -> unit)
  -> size:int
  -> align:int
  -> t
  -> 'a
  -> 'v offset

val create_string : t -> string -> 'v offset
val create_shared_string : t -> string -> 'v offset
val create_nested_vector : t -> bytes -> 'v offset

(** Low-level operations used by generated struct writers and custom code.

    These operations expose the builder's backwards-growing storage model and
    are less stable than the constructors above. A call that reserves storage
    may grow the backing buffer, so positions are meaningful only as indices
    passed to setters during the current callback or open-vector operation.
    Setters do not bounds-check the writable region. Misuse can corrupt the
    message even though invalid builder state and invalid sizes are rejected. *)
module Unsafe : sig
  (** [reserve ~align ~bytes b] reserves and zero-aligns a writable region,
      advances the builder, and returns the region's first setter position.
      It is valid only while the builder is idle or a table is open. *)
  val reserve : align:int -> bytes:int -> t -> int

  (** Start/end manual vector construction. [start_vector] reserves the entire
      payload; fill it from setter position zero up to [n_elts * elt_size]
      (exclusive) without otherwise advancing the builder, then call the
      matching [end]. *)
  val start_vector : t -> n_elts:int -> elt_size:int -> unit

  val end_vector : t -> 'v offset
  val start_vector64 : t -> n_elts:int -> elt_size:int -> unit
  val end_vector64 : t -> 'v offset

  (** Current backwards offset. It is primarily useful for diagnostics and
      specialized generators; it is not a substitute for a constructor's
      returned offset. *)
  val current_offset : t -> 'v offset

  (** Write within storage already reserved by a constructor, [reserve], or a
      manual vector start. Positions are relative to the beginning of the
      current reserved region. *)
  val set_scalar : 'a Primitives.ty -> t -> int -> 'a -> unit

  val set_uoffset : t -> int -> 'a offset -> unit
  val set_uoffset64 : t -> int -> 'a offset -> unit
  val set_string : t -> int -> string -> unit
  val set_padding : t -> int -> int -> unit
end

(** {1 Deprecated low-level compatibility aliases}

    These names predate {!Unsafe}. New code should use complete constructors or
    the corresponding [Unsafe] operation. [save_slot] has no low-level
    replacement; use a [push_slot_*] operation so reservation, writing, and
    vtable bookkeeping remain atomic. *)

val start_vector : t -> n_elts:int -> elt_size:int -> unit
[@@deprecated "Use Builder.Unsafe.start_vector"]

val end_vector : t -> 'v offset [@@deprecated "Use Builder.Unsafe.end_vector"]

val save_slot : id:int -> t -> unit
[@@deprecated "Use the appropriate Builder.push_slot_* operation"]

val prep : align:int -> bytes:int -> t -> unit [@@deprecated "Use Builder.Unsafe.reserve"]
val current_offset : t -> 'v offset [@@deprecated "Use Builder.Unsafe.current_offset"]

val set_scalar : 'a Primitives.ty -> t -> int -> 'a -> unit
[@@deprecated "Use Builder.Unsafe.set_scalar"]

val set_uoffset : t -> int -> 'a offset -> unit
[@@deprecated "Use Builder.Unsafe.set_uoffset"]

val set_uoffset64 : t -> int -> 'a offset -> unit
[@@deprecated "Use Builder.Unsafe.set_uoffset64"]

val set_string : t -> int -> string -> unit [@@deprecated "Use Builder.Unsafe.set_string"]
val set_padding : t -> int -> int -> unit [@@deprecated "Use Builder.Unsafe.set_padding"]
