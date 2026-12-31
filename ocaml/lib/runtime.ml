(* Original OCaml implementation by dmitrig, 2022-2023.
   Modified by Vladimir N. Silyaev, 2026.
   SPDX-License-Identifier: Apache-2.0 *)

module type Intf = Runtime_intf.Intf

(* Functor arguments name phantom types only. *)
[@@@warning "-34"]

module Builder = Builder

#define VT_SCALAR_SIGS(name_,ty_) \
    CONCAT(read_offset_,name_) : 'b -> Read.offset -> int -> ty_ \
  ; CONCAT(read_table_,name_) : 'b -> Read.offset -> int -> ty_ \
  ; CONCAT(read_table_opt_,name_) : 'b -> Read.offset -> int -> ty_ option \
  ; CONCAT(read_table_default_,name_) : 'b -> Read.offset -> int -> default:ty_ -> ty_ \
  ; CONCAT(get_vec_,name_) : 'b -> Read.offset -> int -> ty_ \
  ; CONCAT(to_list_vec_,name_) : 'b -> Read.offset -> ty_ list \
  ; CONCAT(to_array_vec_,name_) : 'b -> Read.offset -> ty_ array \
  ; CONCAT(to_seq_vec_,name_) : 'b -> Read.offset -> ty_ Seq.t \
  ; CONCAT(iter_vec_,name_) : 'b -> (ty_ -> unit) -> Read.offset -> unit

type 'b vt =
  { length_vec : 'b -> Read.offset -> int
  ; get_string : 'b -> Read.offset -> string
  ; sub_string : 'b -> off:int -> len:int -> string
  ; blit_to_bytes : 'b -> off:int -> bytes -> dst_off:int -> len:int -> unit
  ; get_flexbuffer_root : 'b -> Read.offset -> Flexbuffers.t
  ; root : 'b -> Read.offset -> Read.offset
  (* scalar *)
  ; VT_SCALAR_SIGS(bool, Primitives.T.bool)
  ; VT_SCALAR_SIGS(byte, Primitives.T.byte)
  ; VT_SCALAR_SIGS(ubyte, Primitives.T.ubyte)
  ; VT_SCALAR_SIGS(short, Primitives.T.short)
  ; VT_SCALAR_SIGS(ushort, Primitives.T.ushort)
  ; VT_SCALAR_SIGS(int, Primitives.T.int)
  ; VT_SCALAR_SIGS(uint, Primitives.T.uint)
  ; VT_SCALAR_SIGS(long, Primitives.T.long)
  ; VT_SCALAR_SIGS(ulong, Primitives.T.ulong)
  ; VT_SCALAR_SIGS(float, Primitives.T.float)
  ; VT_SCALAR_SIGS(double, Primitives.T.double)
  (* ref *)
  ; read_table_ref : 'b -> Read.offset -> int -> Read.offset
  ; read_table_opt_ref : 'b -> Read.offset -> int -> Read.offset
  ; get_vec_ref : 'b -> Read.offset -> int -> Read.offset
  ; to_list_vec_ref : 'b -> Read.offset -> Read.offset list
  ; to_array_vec_ref : 'b -> Read.offset -> Read.offset array
  ; to_seq_vec_ref : 'b -> Read.offset -> Read.offset Seq.t
  ; iter_vec_ref : 'b -> (Read.offset -> unit) -> Read.offset -> unit
  (* ref64 *)
  ; read_table_ref64 : 'b -> Read.offset -> int -> Read.offset
  ; read_table_opt_ref64 : 'b -> Read.offset -> int -> Read.offset
  ; length_vec64 : 'b -> Read.offset -> int
  ; get_vec_ref64 : 'b -> Read.offset -> int -> Read.offset
  ; to_list_vec_ref64 : 'b -> Read.offset -> Read.offset list
  ; to_array_vec_ref64 : 'b -> Read.offset -> Read.offset array
  ; to_seq_vec_ref64 : 'b -> Read.offset -> Read.offset Seq.t
  ; iter_vec_ref64 : 'b -> (Read.offset -> unit) -> Read.offset -> unit
  (* struct *)
  ; read_table_struct : 'b -> Read.offset -> int -> Read.offset
  ; read_table_opt_struct : 'b -> Read.offset -> int -> Read.offset
  (* generic ops *)
  ; get_vec : 'a. 'a Read.tag -> 'b -> int -> int -> 'a
  (* struct vector ops *)
  ; get_vec_struct : 'b -> int -> int -> int -> Read.offset
  ; to_list_vec_struct : 'b -> int -> int -> Read.offset list
  ; to_array_vec_struct : 'b -> int -> int -> Read.offset array
  ; to_seq_vec_struct : 'b -> int -> int -> Read.offset Seq.t
  ; iter_vec_struct : 'b -> (Read.offset -> unit) -> int -> int -> unit
  (* generic 64-bit vector ops *)
  ; get_vec64 : 'a. 'a Read.tag -> 'b -> int -> int -> 'a
  ; to_list_vec64 : 'a. 'a Read.tag -> 'b -> int -> 'a list
  ; to_array_vec64 : 'a. 'a Read.tag -> 'b -> int -> 'a array
  ; to_seq_vec64 : 'a. 'a Read.tag -> 'b -> int -> 'a Seq.t
  ; iter_vec64 : 'a. 'a Read.tag -> 'b -> ('a -> unit) -> int -> unit
  (* struct vector64 ops *)
  ; get_vec64_struct : 'b -> int -> int -> int -> Read.offset
  ; to_list_vec64_struct : 'b -> int -> int -> Read.offset list
  ; to_array_vec64_struct : 'b -> int -> int -> Read.offset array
  ; to_seq_vec64_struct : 'b -> int -> int -> Read.offset Seq.t
  ; iter_vec64_struct : 'b -> (Read.offset -> unit) -> int -> int -> unit
  }

type 'b buf = Buf : 'a vt * 'a -> 'b buf
type ('b, 't) fb = Read.offset
type ('b, 't) fbopt = Read.offset
type 'a wip = 'a Builder.offset
type 't root = Root : 'b buf * ('b, 't) fb -> 't root

type 'b mut = Mut : 'a Primitives.Mutable.t * 'a * 'b buf -> 'b mut
type 't mut_root = Mut_root : 'b mut * ('b, 't) fb -> 't mut_root

let read_only (Mut (_, _, buf)) = buf

let set_table_field ty (Mut (w, b, _)) table voff x =
  let pos = Read.get_indirect (Primitives.Mutable.reader w) b table voff in
  pos >= 0
  && (Primitives.Mutable.set_scalar ty w b pos x;
      true)
;;

let set_struct_field ty (Mut (w, b, _)) pos off x =
  Primitives.Mutable.set_scalar ty w b (pos + off) x
;;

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
  val create_init : Builder.t -> int -> (int -> builder_elt) -> t wip
end

module type ByteVectorS = sig
  include VectorS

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
  val create_of_buf : Builder.t -> 'a Primitives.t -> 'a -> t wip
end

#define VT_SCALAR_FNS(name_,tag_,prim_) \
    CONCAT(read_offset_,name_) = (fun b i off -> Read.get_val (TScalar tag_) prim_ b (i + off))[@inline] \
  ; CONCAT(read_table_,name_) = (fun b i n -> Read.read_table (TScalar tag_) prim_ b i n)[@inline] \
  ; CONCAT(read_table_opt_,name_) = (fun b i n -> Read.read_table_opt tag_ prim_ b i n)[@inline] \
  ; CONCAT(read_table_default_,name_) = (fun b i n ~default -> Read.read_table_default tag_ prim_ b i n ~default)[@inline] \
  ; CONCAT(get_vec_,name_) = (fun b i j -> Read.get_vec (TScalar tag_) prim_ b i j)[@inline] \
  ; CONCAT(to_list_vec_,name_) = (fun b i -> Read.to_list_vec (TScalar tag_) prim_ b i)[@inline] \
  ; CONCAT(to_array_vec_,name_) = (fun b i -> Read.to_array_vec (TScalar tag_) prim_ b i)[@inline] \
  ; CONCAT(to_seq_vec_,name_) = (fun b i -> Read.to_seq_vec  (TScalar tag_) prim_ b i)[@inline] \
  ; CONCAT(iter_vec_,name_) = (fun b f i -> Read.iter_vec (TScalar tag_) prim_ b f i)[@inline]

#define VT(prim_) \
  { length_vec = (fun b i -> Read.length_vec prim_ b i) \
  ; get_string = (fun b i -> Read.get_string prim_ b i) \
  ; sub_string = (fun b ~off ~len -> Primitives.get_string prim_ b ~off ~len) \
  ; blit_to_bytes = (fun b ~off dst ~dst_off ~len -> Primitives.blit_to_bytes prim_ b ~off dst ~dst_off ~len) \
  ; get_flexbuffer_root = (fun b i -> Flexbuffers.root ~off:(i + 4) ~len:(Read.length_vec prim_ b i) prim_ b) \
  ; root = (fun b i -> Read.get_val TRef prim_ b i) \
  ; VT_SCALAR_FNS(bool, Primitives.TBool, prim_) \
  ; VT_SCALAR_FNS(byte, Primitives.TByte, prim_) \
  ; VT_SCALAR_FNS(ubyte, Primitives.TUByte, prim_) \
  ; VT_SCALAR_FNS(short, Primitives.TShort, prim_) \
  ; VT_SCALAR_FNS(ushort, Primitives.TUShort, prim_) \
  ; VT_SCALAR_FNS(int, Primitives.TInt, prim_) \
  ; VT_SCALAR_FNS(uint, Primitives.TUInt, prim_) \
  ; VT_SCALAR_FNS(long, Primitives.TLong, prim_) \
  ; VT_SCALAR_FNS(ulong, Primitives.TULong, prim_) \
  ; VT_SCALAR_FNS(float, Primitives.TFloat, prim_) \
  ; VT_SCALAR_FNS(double, Primitives.TDouble, prim_) \
  (* ref *) \
  ; read_table_ref = (fun b i n -> Read.read_table TRef prim_ b i n) \
  ; read_table_opt_ref = (fun b i n -> Read.read_table_opt_ref prim_ b i n) \
  ; get_vec_ref = (fun b i j -> Read.get_vec TRef prim_ b i j)[@inline] \
  ; to_list_vec_ref = (fun b i -> Read.to_list_vec TRef prim_ b i)[@inline] \
  ; to_array_vec_ref = (fun b i -> Read.to_array_vec TRef prim_ b i)[@inline] \
  ; to_seq_vec_ref = (fun b i -> Read.to_seq_vec  TRef prim_ b i)[@inline] \
  ; iter_vec_ref = (fun b f i -> Read.iter_vec TRef prim_ b f i)[@inline] \
  (* ref64 *) \
  ; read_table_ref64 = (fun b i n -> Read.read_table_ref64 prim_ b i n) \
  ; read_table_opt_ref64 = (fun b i n -> Read.read_table_opt_ref64 prim_ b i n) \
  ; length_vec64 = (fun b i -> Read.length_vec64 prim_ b i) \
  ; get_vec_ref64 = (fun b i j -> Read.get_vec64 TRef64 prim_ b i j)[@inline] \
  ; to_list_vec_ref64 = (fun b i -> Read.to_list_vec64 TRef64 prim_ b i)[@inline] \
  ; to_array_vec_ref64 = (fun b i -> Read.to_array_vec64 TRef64 prim_ b i)[@inline] \
  ; to_seq_vec_ref64 = (fun b i -> Read.to_seq_vec64 TRef64 prim_ b i)[@inline] \
  ; iter_vec_ref64 = (fun b f i -> Read.iter_vec64 TRef64 prim_ b f i)[@inline] \
  (* struct *) \
  ; read_table_struct = (fun b i n -> Read.read_table_struct prim_ b i n) \
  ; read_table_opt_struct = (fun b i n -> Read.read_table_opt_struct prim_ b i n) \
  (* generic ops *) \
  ; get_vec = (fun t b i j -> Read.get_vec t prim_ b i j)[@inline] \
  (* struct vector ops *) \
  ; get_vec_struct = (fun b i sz j -> Read.get_vec_struct prim_ b i sz j)[@inline] \
  ; to_list_vec_struct = (fun b i sz -> Read.to_list_vec_struct prim_ b i sz)[@inline] \
  ; to_array_vec_struct = (fun b i sz -> Read.to_array_vec_struct prim_ b i sz)[@inline] \
  ; to_seq_vec_struct = (fun b i sz -> Read.to_seq_vec_struct prim_ b i sz)[@inline] \
  ; iter_vec_struct = (fun b f i sz -> Read.iter_vec_struct prim_ b f i sz)[@inline] \
  (* generic 64-bit vector ops *) \
  ; get_vec64 = (fun t b i j -> Read.get_vec64 t prim_ b i j)[@inline] \
  ; to_list_vec64 = (fun t b i -> Read.to_list_vec64 t prim_ b i)[@inline] \
  ; to_array_vec64 = (fun t b i -> Read.to_array_vec64 t prim_ b i)[@inline] \
  ; to_seq_vec64 = (fun t b i -> Read.to_seq_vec64 t prim_ b i)[@inline] \
  ; iter_vec64 = (fun t b f i -> Read.iter_vec64 t prim_ b f i)[@inline] \
  (* struct vector64 ops *) \
  ; get_vec64_struct = (fun b i sz j -> Read.get_vec64_struct prim_ b i sz j)[@inline] \
  ; to_list_vec64_struct = (fun b i sz -> Read.to_list_vec64_struct prim_ b i sz)[@inline] \
  ; to_array_vec64_struct = (fun b i sz -> Read.to_array_vec64_struct prim_ b i sz)[@inline] \
  ; to_seq_vec64_struct = (fun b i sz -> Read.to_seq_vec64_struct prim_ b i sz)[@inline] \
  ; iter_vec64_struct = (fun b f i sz -> Read.iter_vec64_struct prim_ b f i sz)[@inline] \
  }

let vt_bytes = VT(Primitives.Bytes)
let vt_string = VT(Primitives.String)
#ifdef BIGSTRING
let vt_bigstring = VT(Primitives.Bigstring)
#endif
#ifdef JSDATAVIEW
let vt_jsdataview = VT(Primitives.JsDataView)
#endif

let[@inline] vt_of (type a) (p : a Primitives.t) : a vt =
  match p with
  | Primitives.Bytes -> vt_bytes
  | Primitives.String -> vt_string
#ifdef BIGSTRING
  | Primitives.Bigstring -> vt_bigstring
#endif
#ifdef JSDATAVIEW
  | Primitives.JsDataView -> vt_jsdataview
#endif

(** User-facing API  *)

#define SCALAR(name_,ty_,default_,size_) \
module name_ = struct \
  type t = Primitives.T.ty_ \
  let[@inline] read_offset (Buf (vt, b)) i off = vt.CONCAT(read_offset_, ty_) b i off \
  let[@inline] read_table_default (Buf (vt, b)) i n ~default = vt.CONCAT(read_table_default_, ty_) b i n ~default \
  let[@inline] read_table (Buf (vt, b)) i n = vt.CONCAT(read_table_, ty_) b i n \
  let[@inline] read_table_opt (Buf (vt, b)) i n = vt.CONCAT(read_table_opt_, ty_) b i n \
  let[@inline] push_slot f x b = Builder.push_slot_scalar CONCAT(T,name_) f x b \
  let[@inline] push_slot_default f ~default x b = Builder.push_slot_scalar_default CONCAT(T, name_) f ~default x b \
  let[@inline] to_default x = Primitives.CONCAT(to_default_, ty_) x \
  let[@inline] of_default x = Primitives.CONCAT(of_default_, ty_) x \
  module Vector = struct \
    type t \
    let[@inline] length (Buf (vt, b)) i = vt.length_vec b i \
    let[@inline] get (Buf (vt, b)) i j = vt.CONCAT(get_vec_,ty_) b i j \
    let[@inline] to_list (Buf (vt, b)) i = vt.CONCAT(to_list_vec_,ty_) b i \
    let[@inline] to_array (Buf (vt, b)) i = vt.CONCAT(to_array_vec_,ty_) b i \
    let[@inline] to_seq (Buf (vt, b)) i = vt.CONCAT(to_seq_vec_,ty_) b i \
    let[@inline] iter (Buf (vt, b)) f i = vt.CONCAT(iter_vec_,ty_) b f i \
    let[@inline] create b a = Builder.create_vector CONCAT(T,name_) b a \
    let[@inline] create_init b n f = Builder.create_vector_init CONCAT(T,name_) b n f \
  end \
  module Vector64 = struct \
    type t \
    let tag_ = Read.TScalar CONCAT(T,name_) \
    let[@inline] length (Buf (vt, b)) i = vt.length_vec64 b i \
    let[@inline] get (Buf (vt, b)) i j = vt.get_vec64 tag_ b i j \
    let[@inline] to_list (Buf (vt, b)) i = vt.to_list_vec64 tag_ b i \
    let[@inline] to_array (Buf (vt, b)) i = vt.to_array_vec64 tag_ b i \
    let[@inline] to_seq (Buf (vt, b)) i = vt.to_seq_vec64 tag_ b i \
    let[@inline] iter (Buf (vt, b)) f i = vt.iter_vec64 tag_ b f i \
    let[@inline] create b a = Builder.create_vector64 CONCAT(T,name_) b a \
    let[@inline] create_init b n f = Builder.create_vector64_init CONCAT(T,name_) b n f \
  end \
end

SCALAR(Bool, bool, bool, 1)
module Narrow = struct
  SCALAR(Byte, byte, int64, 1)
  SCALAR(UByte, ubyte, int64, 1)
end
SCALAR(Short, short, int64, 2)
SCALAR(UShort, ushort, int64, 2)
SCALAR(Int, int, int64, 4)
module Signed = struct
  SCALAR(UInt, uint, int64, 4)
  SCALAR(ULong, ulong, int64, 8)
end
SCALAR(Long, long, int64, 8)
SCALAR(Float, float, float, 4)
SCALAR(Double, double, float, 8)

module UInt = struct
  include Signed.UInt

  let of_int64 x =
    if Int64.unsigned_compare x 0xFFFF_FFFFL > 0 then invalid_arg "UInt.of_int64";
    Int64.to_int32 x
  ;;

  let of_int x = of_int64 (Int64.of_int x)
  let to_int = Int32.unsigned_to_int
  let to_int64 x = Int64.logand (Int64.of_int32 x) 0xFFFF_FFFFL
  let compare = Int32.unsigned_compare
  let to_string x = Printf.sprintf "%lu" x
end

module ULong = struct
  include Signed.ULong

  let of_int x =
    if x < 0 then invalid_arg "ULong.of_int";
    Int64.of_int x
  ;;

  let to_int = Int64.unsigned_to_int
  let compare = Int64.unsigned_compare
  let to_string x = Printf.sprintf "%Lu" x
end

let blit_checked vt b ~off ~length ~src_off dst ~dst_off ~len =
  if src_off < 0 || len < 0 || src_off > length - len
     || dst_off < 0 || dst_off > Bytes.length dst - len
  then invalid_arg "index out of bounds";
  vt.blit_to_bytes b ~off:(off + src_off) dst ~dst_off ~len
;;

(* Bulk operations for the vectors of one-byte integers. *)
#define BYTE_VECTORS(name_) \
module name_ = struct \
  include Narrow.name_ \
  module Vector = struct \
    include Narrow.name_.Vector \
    let[@inline] position (Buf (vt, b)) i = i + 4, vt.length_vec b i \
    let[@inline] to_string (Buf (vt, b)) i = vt.get_string b i \
    let blit_to_bytes (Buf (vt, b)) i ~src_off dst ~dst_off ~len = \
      blit_checked vt b ~off:(i + 4) ~length:(vt.length_vec b i) ~src_off dst ~dst_off ~len \
    let create_of_string = Builder.create_of_string \
    let create_of_bytes = Builder.create_of_bytes \
    let[@inline] create_of_buf b p src = Builder.create_of_buf p b src \
  end \
  module Vector64 = struct \
    include Narrow.name_.Vector64 \
    let[@inline] position (Buf (vt, b)) i = i + 8, vt.length_vec64 b i \
    let[@inline] to_string (Buf (vt, b)) i = vt.sub_string b ~off:(i + 8) ~len:(vt.length_vec64 b i) \
    let blit_to_bytes (Buf (vt, b)) i ~src_off dst ~dst_off ~len = \
      blit_checked vt b ~off:(i + 8) ~length:(vt.length_vec64 b i) ~src_off dst ~dst_off ~len \
    let create_of_string = Builder.create64_of_string \
    let create_of_bytes = Builder.create64_of_bytes \
    let[@inline] create_of_buf b p src = Builder.create64_of_buf p b src \
  end \
end

BYTE_VECTORS(Byte)
BYTE_VECTORS(UByte)

module UType = UByte

module Struct = struct
  let[@inline] read_offset _ i off = i + off
  let[@inline] read_table (Buf (vt, b)) i n = vt.read_table_struct b i n
  let[@inline] read_table_opt (Buf (vt, b)) i n = vt.read_table_opt_struct b i n
  let[@inline] read_union (Buf (vt, b)) i n = vt.read_table_ref b i n
  let push_slot = Builder.push_slot_struct

  module Vector (T : sig
    type t
    type builder_elt

    val size : int
    val minalign : int
    val set : Builder.t -> int -> builder_elt -> unit
  end) =
  struct
    type t
    let[@inline] length (Buf (vt, b)) i = vt.length_vec b i
    let[@inline] get (Buf (vt, b)) i j = vt.get_vec_struct b i T.size j
    let[@inline] to_list (Buf (vt, b)) i = vt.to_list_vec_struct b i T.size
    let[@inline] to_array (Buf (vt, b)) i = vt.to_array_vec_struct b i T.size
    let[@inline] to_seq (Buf (vt, b)) i = vt.to_seq_vec_struct b i T.size
    let[@inline] iter (Buf (vt, b)) f i = vt.iter_vec_struct b f i T.size
    let[@inline] create b a = Builder.create_vector_struct T.set ~size:T.size ~align:T.minalign b a
    let[@inline] create_init b n f = Builder.create_vector_struct_init T.set ~size:T.size ~align:T.minalign b n f
  end

  module Vector64 (T : sig
    type t
    type builder_elt

    val size : int
    val minalign : int
    val set : Builder.t -> int -> builder_elt -> unit
  end) =
  struct
    type t
    let[@inline] length (Buf (vt, b)) i = vt.length_vec64 b i
    let[@inline] get (Buf (vt, b)) i j = vt.get_vec64_struct b i T.size j
    let[@inline] to_list (Buf (vt, b)) i = vt.to_list_vec64_struct b i T.size
    let[@inline] to_array (Buf (vt, b)) i = vt.to_array_vec64_struct b i T.size
    let[@inline] to_seq (Buf (vt, b)) i = vt.to_seq_vec64_struct b i T.size
    let[@inline] iter (Buf (vt, b)) f i = vt.iter_vec64_struct b f i T.size
    let[@inline] create b a = Builder.create_vector64_struct T.set ~size:T.size ~align:T.minalign b a
    let[@inline] create_init b n f = Builder.create_vector64_struct_init T.set ~size:T.size ~align:T.minalign b n f
  end

end

module Ref = struct
  let[@inline] read_table (Buf (vt, b)) i n = vt.read_table_ref b i n
  let[@inline] read_table_opt (Buf (vt, b)) i n = vt.read_table_opt_ref b i n
  let[@inline] push_slot f x b = Builder.push_slot_ref f x b
  let[@inline] push_union ft fo t o b = Builder.push_slot_union ft fo t o b

  module Vector = struct
    type t
    let[@inline] length (Buf (vt, b)) i = vt.length_vec b i
    let[@inline] get (Buf (vt, b)) i j = vt.get_vec_ref b i j
    let[@inline] to_list (Buf (vt, b)) i = vt.to_list_vec_ref b i
    let[@inline] to_array (Buf (vt, b)) i = vt.to_array_vec_ref b i
    let[@inline] to_seq (Buf (vt, b)) i = vt.to_seq_vec_ref b i
    let[@inline] iter (Buf (vt, b)) f i = vt.iter_vec_ref b f i
    let[@inline] create b a = Builder.create_vector_ref b a
    let create_init b n f = create b (Array.init n f)
  end

  module Vector_of (_ : sig
    type t
  end) =
    Vector
end

module Ref64 = struct
  let[@inline] read_table (Buf (vt, b)) i n = vt.read_table_ref64 b i n
  let[@inline] read_table_opt (Buf (vt, b)) i n = vt.read_table_opt_ref64 b i n
  let[@inline] push_slot f x b = Builder.push_slot_ref64 f x b

  module Vector = struct
    type t
    let[@inline] length (Buf (vt, b)) i = vt.length_vec64 b i
    let[@inline] get (Buf (vt, b)) i j = vt.get_vec_ref64 b i j
    let[@inline] to_list (Buf (vt, b)) i = vt.to_list_vec_ref64 b i
    let[@inline] to_array (Buf (vt, b)) i = vt.to_array_vec_ref64 b i
    let[@inline] to_seq (Buf (vt, b)) i = vt.to_seq_vec_ref64 b i
    let[@inline] iter (Buf (vt, b)) f i = vt.iter_vec_ref64 b f i
    let[@inline] create b a = Builder.create_vector_ref64 b a
    let create_init b n f = create b (Array.init n f)
  end

  module Vector_of (_ : sig
    type t
  end) =
    Vector
end

module String = struct
  include UByte.Vector

  let[@inline] to_string (Buf (vt, b)) i = vt.get_string b i
  let[@inline] create b s = Builder.create_string b s
  let[@inline] create_shared b s = Builder.create_shared_string b s

  module Vector = Ref.Vector
end

let[@inline] get_root ?(off = 0) ?(size_prefixed = false) (t: 'b Primitives.t) (b: 'b) =
  let start = off + if size_prefixed then 4 else 0 in
  let buf = Buf (vt_of t, b) in
  Root (buf, Read.get_val TRef t b start)
;;

let get_mut_root ?off ?size_prefixed w b =
  let (Root (buf, root)) =
    get_root ?off ?size_prefixed (Primitives.Mutable.reader w) b
  in
  Mut_root (Mut (w, b, buf), root)
;;

let get_identifier ?(off = 0) ?(size_prefixed = false) (t: 'b Primitives.t) (b: 'b) =
  let ident_start = off + 4 + if size_prefixed then 4 else 0 in
  if ident_start > Primitives.length t b - 4
  then ""
  else Primitives.get_string t b ~off:ident_start ~len:4
;;

(* A nested buffer is read where it is: its root offset follows the length. *)
let[@inline] nested_root vt b ~start ~length =
  if length < 4 then invalid_arg "nested buffer too short";
  Root (Buf (vt, b), vt.root b start)
;;

let get_nested_root (Buf (vt, b)) vec_off =
  nested_root vt b ~start:(vec_off + 4) ~length:(vt.length_vec b vec_off)
;;

let get_nested_root64 (Buf (vt, b)) vec_off =
  nested_root vt b ~start:(vec_off + 8) ~length:(vt.length_vec64 b vec_off)
;;

let[@inline] get_flexbuffer_root (Buf (vt, b)) vec_off = vt.get_flexbuffer_root b vec_off

let create_nested_vector = Builder.create_nested_vector

let[@inline] lookup_by_key_ref (Buf (vt, b)) vec_off cmp =
  let len = vt.length_vec b vec_off in
  let rec search lo hi =
    if lo >= hi then -1
    else
      let mid = lo + (hi - lo) / 2 in
      let elt = vt.get_vec_ref b vec_off mid in
      let c = cmp elt in
      if c = 0 then elt
      else if c < 0 then search (mid + 1) hi
      else search lo mid
  in
  search 0 len
;;

let[@inline] lookup_by_key_struct ~size ~minalign (Buf (vt, b)) vec_off cmp =
  let tag = Read.TStruct { sz = size; align = minalign } in
  let len = vt.length_vec b vec_off in
  let rec search lo hi =
    if lo >= hi then -1
    else
      let mid = lo + (hi - lo) / 2 in
      let elt = vt.get_vec tag b vec_off mid in
      let c = cmp elt in
      if c = 0 then elt
      else if c < 0 then search (mid + 1) hi
      else search lo mid
  in
  search 0 len
;;

module Option = struct
  type ('b, 't) t = ('b, 't) fbopt

  let[@inline] is_none o = o < 0
  let[@inline] is_some o = not (is_none o)
  let[@inline] value o ~default = if o < 0 then default else o
  let[@inline] get o = if o < 0 then invalid_arg "fbopt is None" else o
  let[@inline] fold ~none ~some o = if o < 0 then none else some o
  let[@inline] iter f o = if o < 0 then () else f o
  let[@inline] to_option o = if o < 0 then None else Some o
end

#undef VT_SCALAR_SIGS
#undef VT_SCALAR_FNS
#undef VT
#undef SCALAR
#undef BYTE_VECTORS
