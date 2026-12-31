(* Original OCaml implementation by dmitrig, 2022-2023.
   Modified by Vladimir N. Silyaev, 2026.
   SPDX-License-Identifier: Apache-2.0 *)

(** Unsigned reading of the scalars OCaml holds as signed. *)
module type Unsigned = sig
  type t

  (** [None] when the value does not fit a native [int]. *)
  val to_int : t -> int option

  (** Raises [Invalid_argument] outside the range of the type. *)
  val of_int : int -> t

  val compare : t -> t -> int
  val to_string : t -> string
end

(** A [uint] always fits in an [int64]. *)
module type Unsigned32 = sig
  include Unsigned

  val to_int64 : t -> int64

  (** Raises [Invalid_argument] outside 0 to 2^32-1. *)
  val of_int64 : int64 -> t
end

(** User-facing runtime lib interface.

    Just defines scalars, buffer and builder types, and vectors of
    each scalar type. Most of the user-facing API is in generated code *)
module type Intf = sig
  (** Builder *)
  module Builder : sig
    type t

    (** See {!Builder.finish_view}. *)
    type view = Primitives.view

    val create : ?init_capacity:int -> ?force_defaults:bool -> unit -> t
    val reset : t -> unit
    val capacity : t -> int
    val trim : ?capacity:int -> t -> unit
  end

  (** Abstract buffer handle. Parameter is an existential associating offsets with buffers *)
  type 'b buf

  (** Offset in buffer 'b containing data of type 't *)
  type ('b, 't) fb

  (** A possibly invalid offset *)
  type ('b, 't) fbopt

  (** A buffer and offset to a root table of type 't *)
  type 't root = Root : 'b buf * ('b, 't) fb -> 't root

  (** An offset into a builder containing data of type 't *)
  type 't wip

  (** A buffer that can be written in place, holding the offsets of its
      {!read_only} form. *)
  type 'b mut

  (** A writable buffer and offset to a root table of type 't *)
  type 't mut_root = Mut_root : 'b mut * ('b, 't) fb -> 't mut_root

  val read_only : 'b mut -> 'b buf

  (** Signatures *)

  module type VectorS = sig
    type t
    type 'b elt
    type builder_elt

    val length : 'b buf -> ('b, t) fb -> int
    val get : 'b buf -> ('b, t) fb -> int -> 'b elt
    val iter : 'b buf -> ('b elt -> unit) -> ('b, t) fb -> unit
    val to_list : 'b buf -> ('b, t) fb -> 'b elt list
    val to_array : 'b buf -> ('b, t) fb -> 'b elt array
    val to_seq : 'b buf -> ('b, t) fb -> 'b elt Seq.t
    val create : Builder.t -> builder_elt array -> t wip

    (** [create_init b n f] is [create b (Array.init n f)]. Vectors of scalars
        and structs skip the array: [f] then cannot build anything. *)
    val create_init : Builder.t -> int -> (int -> builder_elt) -> t wip
  end

  module type ByteVectorS = sig
    include VectorS

    (** Offset and length of the elements in the source buffer. *)
    val position : 'b buf -> ('b, t) fb -> int * int

    val to_string : 'b buf -> ('b, t) fb -> string

    val blit_to_bytes
      :  'b buf
      -> ('b, t) fb
      -> src_off:int
      -> bytes
      -> dst_off:int
      -> len:int
      -> unit

    val create_of_string : Builder.t -> string -> t wip
    val create_of_bytes : Builder.t -> bytes -> t wip

    (** Copy a whole buffer of any backend. *)
    val create_of_buf : Builder.t -> 'a Primitives.t -> 'a -> t wip
  end

  module type ScalarS := sig
    type t

    module Vector : VectorS with type 'b elt := t and type builder_elt := t
    module Vector64 : VectorS with type 'b elt := t and type builder_elt := t
  end

  module type ByteScalarS := sig
    type t

    module Vector : ByteVectorS with type 'b elt := t and type builder_elt := t
    module Vector64 : ByteVectorS with type 'b elt := t and type builder_elt := t
  end

  (** Scalars *)

  module Bool : ScalarS with type t = Primitives.T.bool
  module Byte : ByteScalarS with type t = Primitives.T.byte
  module UByte : ByteScalarS with type t = Primitives.T.ubyte
  module UType : ByteScalarS with type t = Primitives.T.ubyte
  module Short : ScalarS with type t = Primitives.T.short
  module UShort : ScalarS with type t = Primitives.T.ushort
  module Int : ScalarS with type t = Primitives.T.int

  module UInt : sig
    include ScalarS with type t = Primitives.T.uint
    include Unsigned32 with type t := t
  end

  module Long : ScalarS with type t = Primitives.T.long

  module ULong : sig
    include ScalarS with type t = Primitives.T.ulong
    include Unsigned with type t := t
  end

  module Float : ScalarS with type t = Primitives.T.float
  module Double : ScalarS with type t = Primitives.T.double

  (** String *)
  module String : sig
    include VectorS with type 'b elt := UByte.t and type builder_elt := UByte.t

    val position : 'b buf -> ('b, t) fb -> int * int

    val blit_to_bytes
      :  'b buf
      -> ('b, t) fb
      -> src_off:int
      -> bytes
      -> dst_off:int
      -> len:int
      -> unit

    val to_string : 'b buf -> ('b, t) fb -> string
    val create : Builder.t -> string -> t wip
    val create_shared : Builder.t -> string -> t wip

    module Vector : VectorS with type 'b elt := ('b, t) fb and type builder_elt := t wip
  end

  (** Create a nested flatbuffer vector from a finished buffer *)
  val create_nested_vector : Builder.t -> bytes -> 'a wip

  (** Flat options for offsets *)
  module Option : sig
    type ('b, 't) t = ('b, 't) fbopt

    val is_none : ('b, 't) t -> bool
    val is_some : ('b, 't) t -> bool
    val value : ('b, 't) t -> default:('b, 't) fb -> ('b, 't) fb
    val get : ('b, 't) t -> ('b, 't) fb
    val fold : none:'a -> some:(('b, 't) fb -> 'a) -> ('b, 't) t -> 'a
    val iter : (('b, 't) fb -> unit) -> ('b, 't) t -> unit
    val to_option : ('b, 't) t -> ('b, 't) fb option
  end
end

(** Full runtime lib interface, only for use by generated code *)
module type Intf_impl = sig
  (* builder with same scalar types *)
  module Builder = Builder

  (* Non-scalar types are represented as offsets, abstract so that the phantom
     parameters are checked between generated modules. The operations here
     return offsets of any type: generated signatures pin them down. *)

  type 'b buf
  type ('b, 't) fb [@@immediate]
  type ('b, 't) fbopt [@@immediate]
  type 'a wip = 'a Builder.offset
  type 't root = Root : 'b buf * ('b, 't) fb -> 't root
  type 'b mut
  type 't mut_root = Mut_root : 'b mut * ('b, 't) fb -> 't mut_root

  val read_only : 'b mut -> 'b buf

  val get_mut_root
    :  ?off:int
    -> ?size_prefixed:bool
    -> 'a Primitives.Mutable.t
    -> 'a
    -> 't mut_root

  (** Overwrite the scalar at [voff] of a table, or return [false] if the
      table does not store it. *)
  val set_table_field : 'a Primitives.ty -> 'b mut -> ('b, 't) fb -> int -> 'a -> bool

  (** Overwrite the scalar at [off] of a struct. *)
  val set_struct_field : 'a Primitives.ty -> 'b mut -> ('b, 't) fb -> int -> 'a -> unit

  val get_identifier : ?off:int -> ?size_prefixed:bool -> 'b Primitives.t -> 'b -> string
  val get_root : ?off:int -> ?size_prefixed:bool -> 'b Primitives.t -> 'b -> 'a root
  val get_nested_root : 'b buf -> ('b, 'v) fb -> 'a root
  val get_nested_root64 : 'b buf -> ('b, 'v) fb -> 'a root
  val get_flexbuffer_root : 'b buf -> ('b, 'v) fb -> Flexbuffers.t
  val create_nested_vector : Builder.t -> bytes -> 'a wip
  val lookup_by_key_ref : 'b buf -> ('b, 'v) fb -> (('b, 't) fb -> int) -> ('b, 't) fbopt

  val lookup_by_key_struct
    :  size:int
    -> minalign:int
    -> 'b buf
    -> ('b, 'v) fb
    -> (('b, 't) fb -> int)
    -> ('b, 't) fbopt

  module type VectorS = sig
    type t
    type 'b elt
    type builder_elt

    val length : 'b buf -> ('b, t) fb -> int
    val get : 'b buf -> ('b, t) fb -> int -> 'b elt
    val iter : 'b buf -> ('b elt -> unit) -> ('b, t) fb -> unit
    val to_list : 'b buf -> ('b, t) fb -> 'b elt list
    val to_array : 'b buf -> ('b, t) fb -> 'b elt array
    val to_seq : 'b buf -> ('b, t) fb -> 'b elt Seq.t
    val create : Builder.t -> builder_elt array -> t wip

    (** [create_init b n f] is [create b (Array.init n f)]. Vectors of scalars
        and structs skip the array: [f] then cannot build anything. *)
    val create_init : Builder.t -> int -> (int -> builder_elt) -> t wip
  end

  module type ByteVectorS = sig
    include VectorS

    (** Offset and length of the elements in the source buffer. *)
    val position : 'b buf -> ('b, t) fb -> int * int

    val to_string : 'b buf -> ('b, t) fb -> string

    val blit_to_bytes
      :  'b buf
      -> ('b, t) fb
      -> src_off:int
      -> bytes
      -> dst_off:int
      -> len:int
      -> unit

    val create_of_string : Builder.t -> string -> t wip
    val create_of_bytes : Builder.t -> bytes -> t wip

    (** Copy a whole buffer of any backend. *)
    val create_of_buf : Builder.t -> 'a Primitives.t -> 'a -> t wip
  end

  module type ScalarS := sig
    type t
    type default

    val read_offset : 'b buf -> ('b, 's) fb -> int -> t
    val read_table_default : 'b buf -> ('b, 's) fb -> int -> default:t -> t
    val read_table : 'b buf -> ('b, 's) fb -> int -> t
    val read_table_opt : 'b buf -> ('b, 's) fb -> int -> t option
    val push_slot : int -> t -> Builder.t -> Builder.t
    val push_slot_default : int -> default:t -> t -> Builder.t -> Builder.t
    val of_default : default -> t
    val to_default : t -> default

    module Vector : VectorS with type 'b elt := t and type builder_elt := t
    module Vector64 : VectorS with type 'b elt := t and type builder_elt := t
  end

  module type ByteScalarS := sig
    type t
    type default

    val read_offset : 'b buf -> ('b, 's) fb -> int -> t
    val read_table_default : 'b buf -> ('b, 's) fb -> int -> default:t -> t
    val read_table : 'b buf -> ('b, 's) fb -> int -> t
    val read_table_opt : 'b buf -> ('b, 's) fb -> int -> t option
    val push_slot : int -> t -> Builder.t -> Builder.t
    val push_slot_default : int -> default:t -> t -> Builder.t -> Builder.t
    val of_default : default -> t
    val to_default : t -> default

    module Vector : ByteVectorS with type 'b elt := t and type builder_elt := t
    module Vector64 : ByteVectorS with type 'b elt := t and type builder_elt := t
  end

  module Bool : ScalarS with type default := bool and type t = Primitives.T.bool
  module Byte : ByteScalarS with type default := int64 and type t = Primitives.T.byte
  module UByte : ByteScalarS with type default := int64 and type t = Primitives.T.ubyte
  module UType : ByteScalarS with type default := int64 and type t = Primitives.T.ubyte
  module Short : ScalarS with type default := int64 and type t = Primitives.T.short
  module UShort : ScalarS with type default := int64 and type t = Primitives.T.ushort
  module Int : ScalarS with type default := int64 and type t = Primitives.T.int

  module UInt : sig
    include ScalarS with type default := int64 and type t = Primitives.T.uint
    include Unsigned32 with type t := t
  end

  module Long : ScalarS with type default := int64 and type t = Primitives.T.long

  module ULong : sig
    include ScalarS with type default := int64 and type t = Primitives.T.ulong
    include Unsigned with type t := t
  end

  module Float : ScalarS with type default := float and type t = Primitives.T.float
  module Double : ScalarS with type default := float and type t = Primitives.T.double

  module Struct : sig
    val read_offset : 'b buf -> ('b, 's) fb -> int -> ('b, 'u) fb
    val read_table : 'b buf -> ('b, 's) fb -> int -> ('b, 'u) fb
    val read_table_opt : 'b buf -> ('b, 's) fb -> int -> ('b, 'u) fbopt
    val read_union : 'b buf -> ('b, 's) fb -> int -> ('b, 'u) fb

    val push_slot
      :  (Builder.t -> int -> 'a -> unit)
      -> int (* size *)
      -> int (* align *)
      -> int (* field *)
      -> 'a
      -> Builder.t
      -> Builder.t

    module Vector (T : sig
        type t
        type builder_elt

        val size : int
        val minalign : int
        val set : Builder.t -> int -> builder_elt -> unit
      end) :
      VectorS with type 'b elt := ('b, T.t) fb and type builder_elt := T.builder_elt

    module Vector64 (T : sig
        type t
        type builder_elt

        val size : int
        val minalign : int
        val set : Builder.t -> int -> builder_elt -> unit
      end) :
      VectorS with type 'b elt := ('b, T.t) fb and type builder_elt := T.builder_elt
  end

  module Ref : sig
    val read_table : 'b buf -> ('b, 's) fb -> int -> ('b, 'u) fb
    val read_table_opt : 'b buf -> ('b, 's) fb -> int -> ('b, 'u) fbopt
    val push_slot : int -> 'a wip -> Builder.t -> Builder.t
    val push_union : int -> int -> UByte.t -> 'a wip -> Builder.t -> Builder.t

    (** Elements of any type, as in vectors of unions. *)
    module Vector : sig
      val length : 'b buf -> ('b, 's) fb -> int
      val get : 'b buf -> ('b, 's) fb -> int -> ('b, 'u) fb
      val iter : 'b buf -> (('b, 'u) fb -> unit) -> ('b, 's) fb -> unit
      val to_list : 'b buf -> ('b, 's) fb -> ('b, 'u) fb list
      val to_array : 'b buf -> ('b, 's) fb -> ('b, 'u) fb array
      val to_seq : 'b buf -> ('b, 's) fb -> ('b, 'u) fb Seq.t
      val create : Builder.t -> 'a wip array -> 'v wip
      val create_init : Builder.t -> int -> (int -> 'a wip) -> 'v wip
    end

    (** A vector of the tables of one type. *)
    module Vector_of (T : sig
        type t
      end) : VectorS with type 'b elt := ('b, T.t) fb and type builder_elt := T.t wip
  end

  module Ref64 : sig
    val read_table : 'b buf -> ('b, 's) fb -> int -> ('b, 'u) fb
    val read_table_opt : 'b buf -> ('b, 's) fb -> int -> ('b, 'u) fbopt
    val push_slot : int -> 'a wip -> Builder.t -> Builder.t

    (** Elements of any type, as in vectors of unions. *)
    module Vector : sig
      val length : 'b buf -> ('b, 's) fb -> int
      val get : 'b buf -> ('b, 's) fb -> int -> ('b, 'u) fb
      val iter : 'b buf -> (('b, 'u) fb -> unit) -> ('b, 's) fb -> unit
      val to_list : 'b buf -> ('b, 's) fb -> ('b, 'u) fb list
      val to_array : 'b buf -> ('b, 's) fb -> ('b, 'u) fb array
      val to_seq : 'b buf -> ('b, 's) fb -> ('b, 'u) fb Seq.t
      val create : Builder.t -> 'a wip array -> 'v wip
      val create_init : Builder.t -> int -> (int -> 'a wip) -> 'v wip
    end

    (** A vector of the tables of one type. *)
    module Vector_of (T : sig
        type t
      end) : VectorS with type 'b elt := ('b, T.t) fb and type builder_elt := T.t wip
  end

  module String : sig
    include VectorS with type 'b elt := UByte.t and type builder_elt := UByte.t

    val position : 'b buf -> ('b, t) fb -> int * int

    val blit_to_bytes
      :  'b buf
      -> ('b, t) fb
      -> src_off:int
      -> bytes
      -> dst_off:int
      -> len:int
      -> unit

    val to_string : 'b buf -> ('b, t) fb -> string
    val create : Builder.t -> string -> t wip
    val create_shared : Builder.t -> string -> t wip

    module Vector : VectorS with type 'b elt := ('b, t) fb and type builder_elt := t wip
  end

  module Option : sig
    type ('b, 't) t = ('b, 't) fbopt

    val is_none : ('b, 't) t -> bool
    val is_some : ('b, 't) t -> bool
    val value : ('b, 't) t -> default:('b, 't) fb -> ('b, 't) fb
    val get : ('b, 't) t -> ('b, 't) fb
    val fold : none:'a -> some:(('b, 't) fb -> 'a) -> ('b, 't) t -> 'a
    val iter : (('b, 't) fb -> unit) -> ('b, 't) t -> unit
    val to_option : ('b, 't) t -> ('b, 't) fb option
  end
end
