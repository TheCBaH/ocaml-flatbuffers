(* Copyright 2026 Vladimir N. Silyaev
   SPDX-License-Identifier: Apache-2.0 *)

(* Seeded random objects, shared by the native, js_of_ocaml and Melange tests.
   Integer literals must fit 31 bits. *)

module P = Flatbuffers.Primitives
module M = Monster_test.MyGame.Example
module Sv = Struct_vectors
module Rq = Required.Required

type st =
  { rs : Random.State.t
  ; json : bool (* only values that survive flatc's JSON text *)
  }

let make ?(json = false) seed i = { rs = Random.State.make [| seed; i |]; json }
let int st n = Random.State.int st.rs n
let bool st = Random.State.bool st.rs
let pick st a = a.(int st (Array.length a))
let range st lo hi = lo + int st (hi - lo + 1)
let array st ?(max = 3) f = Array.init (int st (max + 1)) (fun _ -> f st)
let option st f = if bool st then Some (f st) else None

let int32 st =
  let lo = Int32.of_int (Random.State.bits st.rs) in
  Int32.logxor lo (Int32.shift_left (Int32.of_int (int st 4)) 30)
;;

let int64 st =
  let part n = Int64.shift_left (Int64.of_int (Random.State.bits st.rs)) n in
  Int64.logxor (part 0) (Int64.logxor (part 30) (part 34))
;;

let byte st = range st (-128) 127
let ubyte st = Char.chr (int st 256)
let short st = range st (-32768) 32767
let ushort st = range st 0 65535

let specials =
  [| 0.; -0.; 1.; -1.; 3.; 3.14159; infinity; neg_infinity; nan; max_float; 1e-45 |]
;;

(* flatc prints six decimals for float and twelve for double. *)
let fraction st denominator =
  float_of_int (range st (-4194304) 4194304) /. float_of_int denominator
;;

let float32 st =
  let round x = Int32.float_of_bits (Int32.bits_of_float x) in
  if st.json
  then fraction st 64
  else if int st 4 = 0
  then round (pick st specials)
  else Int32.float_of_bits (int32 st)
;;

let double st =
  if st.json
  then fraction st 1024
  else if int st 4 = 0
  then pick st specials
  else Int64.float_of_bits (int64 st)
;;

let chars = [| "a"; "Z"; "0"; " "; "\""; "\\"; "/"; "\n"; "\t"; "\001"; "é"; "€"; "😀" |]

let string st =
  String.concat "" (Array.to_list (array st ~max:6 (fun st -> pick st chars)))
;;

(* Strictly ascending keys, so a sorted vector keeps the generated order. *)
let ascending st f =
  let next = ref 0 in
  array st (fun st ->
    next := !next + 1 + int st 100;
    f st !next)
;;

let color st = M.Color.of_underlying (ubyte st)
let race st = M.Race.of_underlying (range st (-1) 2)
let long_enum st = M.LongEnum.of_underlying (int64 st)
let test st : M.Test.obj = { a = short st; b = byte st }
let ability st id : M.Ability.obj = { id = Int32.of_int id; distance = int32 st }

let vec3 st : M.Vec3.obj =
  { x = float32 st
  ; y = float32 st
  ; z = float32 st
  ; test1 = double st
  ; test2 = color st
  ; test3 = test st
  }
;;

let stat st count : M.Stat.obj = { id = option st string; val_ = int64 st; count }
let referrable _ id : M.Referrable.obj = { id = Int64.of_int id }
let simple st : M.TestSimpleTableWithEnum.obj = { color = color st }
let bytes_string st ~max = String.init (int st (max + 1)) (fun _ -> ubyte st)

(* A valid FlexBuffer holding one small int. *)
let flex st = if bool st then "" else String.make 1 (Char.chr (int st 128)) ^ "\004\001"

let rec monster ?name st depth : M.Monster.obj =
  let child st = monster st (depth - 1) in
  let children () =
    if depth = 0
    then [||]
    else
      ascending st (fun st i ->
        monster ~name:(Printf.sprintf "%04d%s" i (string st)) st (depth - 1))
  in
  let sub () = if depth = 0 || int st 3 > 0 then None else Some (child st) in
  let union () =
    match if depth = 0 then 0 else int st 4 with
    | 1 -> `Monster (child st)
    | 2 -> `Simple (simple st)
    | 3 -> `Example2
    | _ -> `None_
  in
  let nested () =
    if depth = 0 || int st 3 > 0
    then ""
    else (
      let b = Monster_test.Rt.Builder.create () in
      let inner = M.Monster.pack b (child st) in
      Bytes.to_string (M.Monster.finish_buf P.Bytes b inner))
  in
  { pos = option st vec3
  ; mana = short st
  ; hp = short st
  ; name =
      (match name with
       | Some name -> name
       | None -> string st)
  ; inventory = bytes_string st ~max:9
  ; color = color st
  ; test =
      (match union () with
       | `Monster m -> `Monster m
       | `Simple s -> `TestSimpleTableWithEnum s
       | `Example2 -> `MyGameExample2Monster ()
       | `None_ -> `None_)
  ; test4 = array st test
  ; testarrayofstring = array st string
  ; testarrayoftables = children ()
  ; enemy = sub ()
  ; testnestedflatbuffer = nested ()
  ; testempty = option st (fun st -> stat st (ushort st))
  ; testbool = bool st
  ; testhashs32_fnv1 = int32 st
  ; testhashu32_fnv1 = int32 st
  ; testhashs64_fnv1 = int64 st
  ; testhashu64_fnv1 = int64 st
  ; testhashs32_fnv1_a = int32 st
  ; testhashu32_fnv1_a = int32 st
  ; testhashs64_fnv1_a = int64 st
  ; testhashu64_fnv1_a = int64 st
  ; testarrayofbools = array st bool
  ; testf = float32 st
  ; testf2 = float32 st
  ; testf3 = float32 st
  ; testarrayofstring2 = array st string
  ; testarrayofsortedstruct = ascending st ability
  ; flex = flex st
  ; test5 = array st test
  ; vector_of_longs = array st int64
  ; vector_of_doubles = array st double
  ; parent_namespace_test = option st (fun _ -> ())
  ; vector_of_referrables = ascending st referrable
  ; single_weak_reference = int64 st
  ; vector_of_weak_references = array st int64
  ; vector_of_strong_referrables = ascending st referrable
  ; co_owning_reference = int64 st
  ; vector_of_co_owning_references = array st int64
  ; non_owning_reference = int64 st
  ; vector_of_non_owning_references = array st int64
  ; any_unique =
      (match union () with
       | `Monster m -> `M m
       | `Simple s -> `Ts s
       | `Example2 -> `M2 ()
       | `None_ -> `None_)
  ; any_ambiguous =
      (match union () with
       | `Monster m -> `M1 m
       | `Simple _ when depth > 0 -> `M2 (child st)
       | `Example2 when depth > 0 -> `M3 (child st)
       | _ -> `None_)
  ; vector_of_enums = array st color
  ; signed_enum = race st
  ; testrequirednestedflatbuffer = nested ()
  ; scalar_key_sorted_tables = ascending st stat
  ; native_inline = option st test
  ; long_enum_non_enum_default = long_enum st
  ; long_enum_normal_default = long_enum st
  ; nan_default = float32 st
  ; inf_default = float32 st
  ; positive_inf_default = float32 st
  ; infinity_default = float32 st
  ; positive_infinity_default = float32 st
  ; negative_inf_default = float32 st
  ; negative_infinity_default = float32 st
  ; double_inf_default = double st
  }
;;

let monster st = monster st 2

let struct_vectors st : Sv.Root.obj =
  let triple st : Sv.Triple.obj = { a = short st; b = short st; c = short st } in
  let vec3 st : Sv.Vec3.obj = { x = float32 st; y = float32 st; z = float32 st } in
  { d = double st
  ; triples = array st ~max:4 triple
  ; vecs = array st ~max:4 vec3 (* flatc cannot print vector64 fields. *)
  ; vecs64 = (if st.json then [||] else array st ~max:4 vec3)
  }
;;

let item st : Rq.Item.obj = { x = int32 st }

let required st : Rq.Root.obj =
  { name = string st
  ; item = item st
  ; pos = { x = int32 st }
  ; nums = array st int32
  ; any = `Item (item st)
  ; many = array st (fun st -> `Item (item st))
  ; note = option st string
  }
;;

(* Build with any subset of the fields: [finish] must either reject the table or
   produce a buffer that verifies. *)
let partial_required st b =
  let open Rq in
  let module Rt = Required.Rt in
  let name = Rt.String.create b "n" in
  let item = Item.pack b (item st) in
  let nums = Rt.Int.Vector.create b [| 1l |] in
  let many = Root.Builder.create_many b [| `Item item |] in
  let present = ref 0 in
  let add f t =
    if int st 8 > 0
    then (
      incr present;
      f t)
    else t
  in
  let t =
    Root.Builder.start b
    |> add (Root.Builder.add_name name)
    |> add (Root.Builder.add_item item)
    |> add (Root.Builder.add_pos 1l)
    |> add (Root.Builder.add_nums nums)
    |> add (Root.Builder.add_any_item item)
    |> add (Root.Builder.add_many many)
  in
  !present = 6, fun () -> Root.finish_buf P.Bytes b (Root.Builder.finish t)
;;

let partial_monster st b =
  let name = Monster_test.Rt.String.create b "n" in
  let present = int st 4 > 0 in
  let t = M.Monster.Builder.(start b |> add_hp (short st)) in
  let t = if present then M.Monster.Builder.add_name name t else t in
  present, fun () -> M.Monster.finish_buf P.Bytes b (M.Monster.Builder.finish t)
;;

let verified = function
  | Ok () -> ()
  | Error e -> failwith (Flatbuffers.Verifier.error_to_string e)
;;

let equal expected actual =
  if compare expected actual <> 0 then failwith "unpacked object differs"
;;

let monster_to_bytes ?size_prefixed b obj =
  M.Monster.finish_buf ?size_prefixed P.Bytes b (M.Monster.pack b obj)
;;

let monster_of_bytes ?size_prefixed buf =
  verified (M.Monster.verify ?size_prefixed P.Bytes buf);
  let (Monster_test.Rt.Root (buf, m)) = M.Monster.root ?size_prefixed P.Bytes buf in
  M.Monster.unpack buf m
;;

let struct_vectors_to_bytes ?size_prefixed b obj =
  Sv.Root.finish_buf ?size_prefixed P.Bytes b (Sv.Root.pack b obj)
;;

let struct_vectors_of_bytes ?size_prefixed buf =
  verified (Sv.Root.verify ?size_prefixed P.Bytes buf);
  let (Sv.Rt.Root (buf, r)) = Sv.Root.root ?size_prefixed P.Bytes buf in
  Sv.Root.unpack buf r
;;

let required_to_bytes ?size_prefixed b obj =
  Rq.Root.finish_buf ?size_prefixed P.Bytes b (Rq.Root.pack b obj)
;;

let required_of_bytes ?size_prefixed buf =
  verified (Rq.Root.verify ?size_prefixed P.Bytes buf);
  let (Required.Rt.Root (buf, r)) = Rq.Root.root ?size_prefixed P.Bytes buf in
  Rq.Root.unpack buf r
;;

(* Nested buffers may be laid out differently and hold the same object. *)
let rec canonical_monster (m : M.Monster.obj) : M.Monster.obj =
  let nested bytes =
    if bytes = ""
    then bytes
    else (
      (* The outer [verify] covered this buffer; flatc omits its identifier. *)
      let buf = Bytes.of_string bytes in
      let (Monster_test.Rt.Root (buf, m)) = M.Monster.root P.Bytes buf in
      let obj = M.Monster.unpack buf m in
      let b = Monster_test.Rt.Builder.create () in
      Bytes.to_string (monster_to_bytes b (canonical_monster obj)))
  in
  let union = function
    | `Monster m -> `Monster (canonical_monster m)
    | u -> u
  in
  let unique = function
    | `M m -> `M (canonical_monster m)
    | u -> u
  in
  let ambiguous = function
    | `M1 m -> `M1 (canonical_monster m)
    | `M2 m -> `M2 (canonical_monster m)
    | `M3 m -> `M3 (canonical_monster m)
    | u -> u
  in
  { m with
    test = union m.test
  ; testarrayoftables = Array.map canonical_monster m.testarrayoftables
  ; enemy = Option.map canonical_monster m.enemy
  ; any_unique = unique m.any_unique
  ; any_ambiguous = ambiguous m.any_ambiguous
  ; testnestedflatbuffer = nested m.testnestedflatbuffer
  ; testrequirednestedflatbuffer = nested m.testrequirednestedflatbuffer
  }
;;

let count = 200
let seed = 0x5EED

(* FlexBuffers values, built by [Flexbuffers.Builder] and read back. *)
module Flex = struct
  module F = Flatbuffers.Flexbuffers
  module B = F.Builder

  type value =
    | Null
    | Bool of bool
    | Int of int64
    | Uint of int64
    | Float of float
    | Indirect_int of int64
    | Indirect_uint of int64
    | Indirect_float of float
    | String of string
    | Blob of string
    | Vector of value array
    | Map of (string * value) array (* in any order, keys distinct *)
    | Ints of bool * int64 array (* [fixed] *)
    | Uints of bool * int64 array
    | Floats of bool * float array
    | Bools of bool array
    | Keys of string array

  let rec add b = function
    | Null -> B.null b
    | Bool x -> B.bool b x
    | Int x -> B.int64 b x
    | Uint x -> B.uint64_bits b x
    | Float x -> B.float b x
    | Indirect_int x -> B.indirect_int64 b x
    | Indirect_uint x -> B.indirect_uint64_bits b x
    | Indirect_float x -> B.indirect_float b x
    | String x -> B.string b x
    | Blob x -> B.blob b (Bytes.of_string x)
    | Vector x -> B.vector b (fun () -> Array.iter (add b) x)
    | Map x ->
      B.map b (fun () ->
        Array.iter
          (fun (key, value) ->
             B.key b key;
             add b value)
          x)
    | Ints (fixed, x) -> B.int_vector ~fixed b x
    | Uints (fixed, x) -> B.uint_vector ~fixed b x
    | Floats (fixed, x) -> B.float_vector ~fixed b x
    | Bools x -> B.bool_vector b x
    | Keys x -> B.key_vector b x
  ;;

  let to_bytes ?share_keys ?share_strings value =
    let b = B.create ~init_capacity:16 ?share_keys ?share_strings () in
    add b value;
    B.finish P.Bytes b
  ;;

  let rec read (v : F.t) =
    let get = Option.get in
    let elements f =
      let vec = get (F.as_vector v) in
      Array.init (F.Vector.length vec) (fun i -> f (F.Vector.get vec i))
    in
    let ints fixed = Ints (fixed, elements (fun v -> get (F.as_int64 v))) in
    let uints fixed = Uints (fixed, elements (fun v -> get (F.as_uint64_bits v))) in
    let floats fixed = Floats (fixed, elements (fun v -> get (F.as_float v))) in
    match F.value_type v with
    | F.Null -> Null
    | F.Bool -> Bool (get (F.as_bool v))
    | F.Int -> Int (get (F.as_int64 v))
    | F.UInt -> Uint (get (F.as_uint64_bits v))
    | F.Float -> Float (get (F.as_float v))
    | F.Indirect_int -> Indirect_int (get (F.as_int64 v))
    | F.Indirect_uint -> Indirect_uint (get (F.as_uint64_bits v))
    | F.Indirect_float -> Indirect_float (get (F.as_float v))
    | F.String -> String (get (F.as_string v))
    | F.Key -> failwith "unexpected key"
    | F.Blob -> Blob (Bytes.to_string (F.Blob.to_bytes (get (F.as_blob v))))
    | F.Vector -> Vector (elements read)
    | F.Map ->
      let map = get (F.as_map v) in
      Map
        (Array.init (F.Map.length map) (fun i ->
           let key, value = F.Map.get map i in
           if F.Map.find map key = None then failwith ("key not found: " ^ key);
           key, read value))
    | F.Vector_int -> ints false
    | F.Vector_uint -> uints false
    | F.Vector_float -> floats false
    | F.Vector_int2 | F.Vector_int3 | F.Vector_int4 -> ints true
    | F.Vector_uint2 | F.Vector_uint3 | F.Vector_uint4 -> uints true
    | F.Vector_float2 | F.Vector_float3 | F.Vector_float4 -> floats true
    | F.Vector_bool -> Bools (elements (fun v -> get (F.as_bool v)))
    | F.Vector_key -> Keys (elements (fun v -> get (F.as_key v)))
    | F.Vector_string_deprecated -> failwith "unexpected deprecated vector"
  ;;

  (* Maps come back sorted, and [compare] is blind to the sign of zero. *)
  let negative x = 1. /. x < 0.

  let rec canonical = function
    | Float x -> Vector [| Float x; Bool (negative x) |]
    | Indirect_float x -> Vector [| Indirect_float x; Bool (negative x) |]
    | Floats (fixed, x) -> Vector [| Floats (fixed, x); Bools (Array.map negative x) |]
    | Vector x -> Vector (Array.map canonical x)
    | Map x ->
      let x = Array.map (fun (k, v) -> k, canonical v) x in
      Array.sort (fun (a, _) (b, _) -> String.compare a b) x;
      Map x
    | value -> value
  ;;

  let check value buf =
    (match F.verify P.Bytes buf with
     | Ok () -> ()
     | Error e -> failwith (F.error_to_string e));
    if compare (canonical value) (canonical (read (F.root P.Bytes buf))) <> 0
    then failwith "value read back differs"
  ;;

  (* A document with every kind of value, keys out of order. *)
  let document =
    Map
      [| "zeta", Int 1L
       ; "alpha", Int (-300L)
       ; "yes", Bool true
       ; "nothing", Null
       ; "big", Uint (-1L)
       ; "half", Float 1.5
       ; "tenth", Float 0.1
       ; "greeting", String "h\xc3\xa9llo"
       ; "blob", Blob "\000\001M"
       ; "vec", Vector [| Int 100000L; String "two"; Map [| "zeta", Null |] |]
       ; "ints", Ints (false, [| 1L; -70000L |])
       ; "uints", Uints (false, [| 3L |])
       ; "floats", Floats (false, [| 0.5; 1e300 |])
       ; "bools", Bools [| true; false |]
       ; "keys", Keys [| "zeta"; "q" |]
       ; "pair", Ints (true, [| 1L; 2L |])
       ; "triple", Uints (true, [| 1L; 2L; 300L |])
       ; "quad", Floats (true, [| 0.; 1.; -2.5; 3. |])
       ; "indirect_int", Indirect_int 0x1_0000_0000L
       ; "indirect_uint", Indirect_uint 70000L
       ; "indirect_float", Indirect_float 2.5
       ; "long", String (String.make 300 'x')
       ; "after", Int 2L
      |]
  ;;

  let shared =
    Vector
      [| String "again"
       ; Map [| "again", String "again" |]
       ; String "again"
       ; Map [| "again", String "" |]
       ; String ""
      |]
  ;;

  (* Empty containers that upstream's builder can also write. *)
  let empty = Vector [| Map [||]; Vector [||]; Keys [||]; String ""; Blob "" |]
  let int64_value st = Int64.shift_right (int64 st) (int st 64)

  let float_value st =
    match int st 3 with
    | 0 -> pick st specials
    | 1 -> float_of_int (range st (-4096) 4096) /. 8.
    | _ -> ldexp (Random.State.float st.rs 2. -. 1.) (range st (-200) 200)
  ;;

  let string_value st =
    let n = if int st 40 = 0 then pick st [| 255; 256; 65535; 70000 |] else int st 12 in
    String.init n (fun _ -> Char.chr (range st 1 127))
  ;;

  let name st = String.init (int st 3) (fun _ -> Char.chr (range st 97 101))

  (* Not empty: upstream's builder cannot write an empty typed vector. *)
  let scalars st f =
    let fixed = bool st in
    let n = if fixed then range st 2 4 else if int st 30 = 0 then 300 else range st 1 5 in
    fixed, Array.init n (fun _ -> f st)
  ;;

  let rec value st depth =
    match int st (if depth = 0 then 15 else 19) with
    | 0 -> Null
    | 1 -> Bool (bool st)
    | 2 -> Int (int64_value st)
    | 3 -> Uint (int64_value st)
    | 4 -> Float (float_value st)
    | 5 -> Indirect_int (int64_value st)
    | 6 -> Indirect_uint (int64_value st)
    | 7 -> Indirect_float (float_value st)
    | 8 -> String (string_value st)
    | 9 -> Blob (string_value st)
    | 10 ->
      let fixed, x = scalars st int64_value in
      Ints (fixed, x)
    | 11 ->
      let fixed, x = scalars st int64_value in
      Uints (fixed, x)
    | 12 ->
      let fixed, x = scalars st float_value in
      Floats (fixed, x)
    | 13 -> Bools (snd (scalars st bool))
    | 14 -> Keys (array st ~max:4 name)
    | 15 | 16 -> Vector (array st ~max:6 (fun st -> value st (depth - 1)))
    | _ ->
      let keys = List.sort_uniq String.compare (Array.to_list (array st ~max:6 name)) in
      Map (Array.of_list (List.map (fun k -> k, value st (depth - 1)) keys))
  ;;

  let random st = value st 3

  (* Of [to_bytes document], the same on every backend. *)
  let document_digest = "4ba275ac59a138ca8763eb15d1aaa6d2"
  let digest buf = Digest.to_hex (Digest.string (Bytes.to_string buf))
end

let flex_failures () =
  let check name value ?share_strings () =
    match Flex.check value (Flex.to_bytes ?share_strings value) with
    | () -> []
    | exception e -> [ Printf.sprintf "flexbuffer %s: %s" name (Printexc.to_string e) ]
  in
  check "document" Flex.document ()
  @ check "shared" Flex.shared ~share_strings:true ()
  @ check "empty" Flex.empty ()
  @ List.concat
      (List.init count (fun i ->
         check (Printf.sprintf "seed %d case %d" seed i) (Flex.random (make seed i)) ()))
  @
  let bytes = Flex.to_bytes Flex.document in
  if Flex.digest bytes = Flex.document_digest
  then []
  else (
    let hex = Buffer.create (2 * Bytes.length bytes) in
    Bytes.iter (fun c -> Printf.bprintf hex "%02x" (Char.code c)) bytes;
    [ "flexbuffer document bytes differ: " ^ Buffer.contents hex ])
;;

(* Returns a description of the first failing case of each property. *)
let failures () =
  (* A rejected [finish] leaves its table open, so [next] then makes a new
     builder instead of resetting one. *)
  let check name next property =
    let rec loop i =
      if i = count
      then None
      else (
        match property (make seed i) (next ()) with
        | () -> loop (i + 1)
        | exception e ->
          Some
            (Printf.sprintf "%s, seed %d case %d: %s" name seed i (Printexc.to_string e)))
    in
    loop 0
  in
  let monster_reused =
    let open Monster_test.Rt.Builder in
    let b = create () in
    fun () ->
      reset b;
      b
  in
  let sv_reused =
    let open Sv.Rt.Builder in
    let b = create () in
    fun () ->
      reset b;
      b
  in
  let rq_reused =
    let open Required.Rt.Builder in
    let b = create () in
    fun () ->
      reset b;
      b
  in
  let round_trip generate to_bytes of_bytes st b =
    let obj = generate st in
    let size_prefixed = bool st in
    equal
      obj
      (of_bytes
         ?size_prefixed:(Some size_prefixed)
         (to_bytes ?size_prefixed:(Some size_prefixed) b obj))
  in
  let partial build verify st b =
    let complete, finish = build st b in
    match finish () with
    | buf -> verified (verify buf)
    | exception Invalid_argument _ when not complete -> ()
  in
  List.filter_map
    Fun.id
    [ check
        "Monster"
        monster_reused
        (round_trip monster monster_to_bytes monster_of_bytes)
    ; check
        "Struct_vectors"
        sv_reused
        (round_trip struct_vectors struct_vectors_to_bytes struct_vectors_of_bytes)
    ; check "Required" rq_reused (round_trip required required_to_bytes required_of_bytes)
    ; check
        "partial Required"
        (fun () -> Required.Rt.Builder.create ())
        (partial partial_required (fun buf -> Rq.Root.verify P.Bytes buf))
    ; check
        "partial Monster"
        (fun () -> Monster_test.Rt.Builder.create ())
        (partial partial_monster (fun buf -> M.Monster.verify P.Bytes buf))
    ]
;;

(* Bulk byte vectors, built from and read through the backend [p]. *)
let byte_vector_failures name (type b) (p : b P.t) (of_bytes : bytes -> b) =
  let module Rt = Monster_test.Rt in
  let failed = ref [] in
  let check what ok =
    if not ok then failed := ("byte vectors, " ^ name ^ ": " ^ what) :: !failed
  in
  let raises f =
    match f () with
    | _ -> false
    | exception Invalid_argument _ -> true
  in
  let data = String.init 256 Char.chr in
  List.iter
    (fun (what, create) ->
       let b = Rt.Builder.create () in
       let monster_name = Rt.String.create b "m" in
       let inventory = create b in
       let root =
         M.Monster.Builder.(
           start b |> add_name monster_name |> add_inventory inventory |> finish)
       in
       let buf = of_bytes (M.Monster.finish_buf P.Bytes b root) in
       let (Rt.Root (buf', m)) = M.Monster.root p buf in
       let v = Rt.Option.get (M.Monster.inventory buf' m) in
       let check case = check (what ^ " " ^ case) in
       check "to_string" (Rt.UByte.Vector.to_string buf' v = data);
       let off, len = Rt.UByte.Vector.position buf' v in
       check "position" (P.get_string p buf ~off ~len = data);
       let dst = Bytes.make 10 '.' in
       Rt.UByte.Vector.blit_to_bytes buf' v ~src_off:250 dst ~dst_off:2 ~len:6;
       check "blit" (Bytes.to_string dst = "..\250\251\252\253\254\255..");
       let blit ~src_off ~dst_off ~len () =
         Rt.UByte.Vector.blit_to_bytes buf' v ~src_off dst ~dst_off ~len
       in
       check "source bounds" (raises (blit ~src_off:250 ~dst_off:0 ~len:7));
       check "target bounds" (raises (blit ~src_off:0 ~dst_off:5 ~len:6));
       check "negative length" (raises (blit ~src_off:0 ~dst_off:0 ~len:(-1))))
    [ ("string", fun b -> Rt.UByte.Vector.create_of_string b data)
    ; ("bytes", fun b -> Rt.UByte.Vector.create_of_bytes b (Bytes.of_string data))
    ; ( "buffer"
      , fun b -> Rt.UByte.Vector.create_of_buf b p (of_bytes (Bytes.of_string data)) )
    ];
  (let module T = Test64_bit in
   let b = T.Rt.Builder.create () in
   let big = T.Rt.UByte.Vector64.create_of_string b data in
   let root = T.RootTable.Builder.(start b |> add_big_vector big |> finish) in
   let buf = of_bytes (T.RootTable.finish_buf P.Bytes b root) in
   let (T.Rt.Root (buf, r)) = T.RootTable.root p buf in
   let v = T.Rt.Option.get (T.RootTable.big_vector buf r) in
   check "vector64" (T.Rt.UByte.Vector64.to_string buf v = data));
  List.rev !failed
;;

(* Nested roots read the parent buffer, so their positions are within it. *)
let nested_failures name (type b) (p : b P.t) (of_bytes : bytes -> b) =
  let module Rt = Monster_test.Rt in
  let failed = ref [] in
  let check what ok =
    if not ok then failed := ("nested root, " ^ name ^ ": " ^ what) :: !failed
  in
  let inner =
    let b = Rt.Builder.create () in
    let name = Rt.String.create b "inner" in
    M.Monster.Builder.(start b |> add_name name |> add_hp 42 |> finish)
    |> M.Monster.finish_buf P.Bytes b
  in
  let b = Rt.Builder.create () in
  let outer_name = Rt.String.create b "outer" in
  let nested = Rt.create_nested_vector b inner in
  let root =
    M.Monster.Builder.(
      start b |> add_name outer_name |> add_testnestedflatbuffer nested |> finish)
  in
  let buf = of_bytes (M.Monster.finish_buf P.Bytes b root) in
  let (Rt.Root (buf', m)) = M.Monster.root p buf in
  let vector = Rt.Option.get (M.Monster.testnestedflatbuffer buf' m) in
  let start, length = Rt.UByte.Vector.position buf' vector in
  let (Rt.Root (nested_buf, inner_root)) =
    Option.get (M.Monster.testnestedflatbuffer_as_monster buf' m)
  in
  check "value" (M.Monster.hp nested_buf inner_root = 42);
  let off, len = Rt.String.position nested_buf (M.Monster.name nested_buf inner_root) in
  check "non-zero offset" (start > 0);
  check "position" (off > start && off + len <= start + length);
  check "bytes" (P.get_string p buf ~off ~len = "inner");
  (let module T = Test64_bit in
   let inner =
     let b = T.Rt.Builder.create () in
     T.RootTable.Builder.(start b |> add_a 7l |> finish)
     |> T.RootTable.finish_buf P.Bytes b
   in
   let b = T.Rt.Builder.create () in
   let nested = T.Rt.UByte.Vector64.create_of_bytes b inner in
   let root = T.RootTable.Builder.(start b |> add_nested_root nested |> finish) in
   let buf = of_bytes (T.RootTable.finish_buf P.Bytes b root) in
   let (T.Rt.Root (buf, r)) = T.RootTable.root p buf in
   let (T.Rt.Root (nested_buf, inner_root)) =
     Option.get (T.RootTable.nested_root_as_root_table buf r)
   in
   check "vector64" (T.RootTable.a nested_buf inner_root = 7l));
  List.rev !failed
;;

(* [finish_view] leaves the message of [finish_buf] in the builder. *)
let finish_view_failures (p : P.view P.t) =
  let module Rt = Monster_test.Rt in
  let failed = ref [] in
  let check what ok = if not ok then failed := ("finish_view: " ^ what) :: !failed in
  let b = Rt.Builder.create ~init_capacity:16 () in
  List.iter
    (fun size_prefixed ->
       let build () =
         let name = Rt.String.create b "viewed" in
         M.Monster.Builder.(start b |> add_name name |> add_hp 7 |> finish)
       in
       let copy = M.Monster.finish_buf ~size_prefixed P.Bytes b (build ()) in
       let view, off, len = M.Monster.finish_view ~size_prefixed b (build ()) in
       check "length" (len = Bytes.length copy);
       check "bytes" (P.get_string p view ~off ~len = Bytes.to_string copy);
       check "verify" (Result.is_ok (M.Monster.verify ~size_prefixed ~off p view));
       let (Rt.Root (buf, m)) = M.Monster.root ~size_prefixed ~off p view in
       check "read" (M.Monster.hp buf m = 7))
    [ false; true ];
  List.rev !failed @ flex_failures ()
;;

(* [compare_cstring], used for FlexBuffers keys, orders as [String.compare]. *)
let compare_failures name (type b) (p : b P.t) (of_bytes : bytes -> b) =
  let strings = [ ""; "a"; "a\000"; "ab"; "abcdefgh"; "abcdefgi"; "abcdefghi"; "\xff" ] in
  let sign n = Int.compare n 0 in
  List.concat_map
    (fun stored ->
       let buf = of_bytes (Bytes.of_string ("??" ^ stored ^ "\000")) in
       let limit = String.length stored + 3 in
       List.filter_map
         (fun key ->
            if
              sign (P.compare_cstring p buf ~off:2 ~limit key)
              = sign (String.compare stored key)
            then None
            else Some (Printf.sprintf "compare, %s: %S with %S" name stored key))
         strings)
    (List.filter (fun s -> not (String.contains s '\000')) strings)
;;

(* [create_init] builds what [create] builds from the same elements. *)
let create_init_failures () =
  let module Rt = Monster_test.Rt in
  let failed = ref [] in
  let check what ok = if not ok then failed := ("create_init: " ^ what) :: !failed in
  let message add =
    let b = Rt.Builder.create ~init_capacity:16 () in
    let name = Rt.String.create b "m" in
    let add = add b in
    M.Monster.Builder.(start b |> add_name name |> add |> finish)
    |> M.Monster.finish_buf P.Bytes b
  in
  List.iter
    (fun n ->
       let long i = Int64.of_int (i * 3) in
       check
         "scalars"
         (message (fun b ->
            M.Monster.Builder.add_vector_of_longs
              (Rt.Long.Vector.create b (Array.init n long)))
          = message (fun b ->
            M.Monster.Builder.add_vector_of_longs (Rt.Long.Vector.create_init b n long)));
       let test i = i, i land 127 in
       check
         "structs"
         (message (fun b ->
            M.Monster.Builder.add_test4 (M.Test.Vector.create b (Array.init n test)))
          = message (fun b ->
            M.Monster.Builder.add_test4 (M.Test.Vector.create_init b n test))))
    [ 0; 1; 100 ];
  let b = Rt.Builder.create () in
  let raised =
    match Rt.Long.Vector.create_init b 4 (fun _ -> raise Exit) with
    | _ -> false
    | exception Exit -> true
  in
  check "raising" raised;
  check
    "idle afterwards"
    (match Rt.String.create b "s" with
     | _ -> true
     | exception Invalid_argument _ -> false);
  List.rev !failed
;;

(* Every table has the entry points, not only the root one. *)
let entry_point_failures () =
  let module Rt = Monster_test.Rt in
  let module Stat = M.Stat in
  let failed = ref [] in
  let check what ok = if not ok then failed := ("entry points: " ^ what) :: !failed in
  let b = Rt.Builder.create () in
  List.iter
    (fun size_prefixed ->
       let build () =
         let id = Rt.String.create b "stat" in
         Stat.Builder.(start b |> add_id id |> add_val_ 7L |> finish)
       in
       let buf = Stat.finish_buf ~size_prefixed P.Bytes b (build ()) in
       check "verify" (Result.is_ok (Stat.verify ~size_prefixed P.Bytes buf));
       (* No identifier is written, so the root table's verifier refuses it. *)
       check "identifier" (Result.is_error (M.Monster.verify ~size_prefixed P.Bytes buf));
       (match Stat.root_verified ~size_prefixed P.Bytes buf with
        | Ok (Rt.Root (buf, s)) -> check "read" (Stat.val_ buf s = 7L)
        | Error _ -> check "root_verified" false);
       let (Rt.Root (view, s)) = Stat.root ~size_prefixed P.Bytes buf in
       check "root" (Rt.String.to_string view (Rt.Option.get (Stat.id view s)) = "stat");
       let _, off, len = Stat.finish_view ~size_prefixed b (build ()) in
       check "finish_view" (off >= 0 && len = Bytes.length buf))
    [ false; true ];
  check
    "root identifier"
    (M.Monster.identifier = Some "MONS" && M.Monster.extension = Some "mon");
  List.rev !failed
;;

(* [uint] and [ulong] read as the unsigned values they are on the wire. *)
let unsigned_failures () =
  let module Rt = Monster_test.Rt in
  let failed = ref [] in
  let check what ok = if not ok then failed := ("unsigned: " ^ what) :: !failed in
  let rejects f =
    match f () with
    | exception Invalid_argument _ -> true
    | _ -> false
  in
  let big = Rt.UInt.of_int64 0xFFFF_FFFFL in
  let one = Rt.UInt.of_int 1 in
  check "uint to_int64" (Rt.UInt.to_int64 big = 0xFFFF_FFFFL);
  check "uint to_string" (Rt.UInt.to_string big = "4294967295");
  check "uint compare" (Rt.UInt.compare big one > 0 && Rt.UInt.compare one one = 0);
  (* [None] where [int] is too narrow for the value. *)
  check
    "uint to_int"
    (Rt.UInt.to_int one = Some 1
     &&
     match Rt.UInt.to_int big with
     | Some n -> Int64.of_int n = 0xFFFF_FFFFL
     | None -> Int64.of_int max_int < 0xFFFF_FFFFL);
  check "uint of_int" (rejects (fun () -> Rt.UInt.of_int (-1)));
  check "uint of_int64" (rejects (fun () -> Rt.UInt.of_int64 0x1_0000_0000L));
  let top = -1L in
  check "ulong to_string" (Rt.ULong.to_string top = "18446744073709551615");
  check "ulong compare" (Rt.ULong.compare top (Rt.ULong.of_int 1) > 0);
  check
    "ulong to_int"
    (Rt.ULong.to_int top = None && Rt.ULong.to_int (Rt.ULong.of_int 7) = Some 7);
  check "ulong of_int" (rejects (fun () -> Rt.ULong.of_int (-1)));
  List.rev !failed
;;

let force_defaults_failures () =
  let module Rt = Monster_test.Rt in
  let module G = Flatbuffers.Runtime in
  let failed = ref [] in
  let check what ok = if not ok then failed := ("force_defaults: " ^ what) :: !failed in
  (* [hp] and [testf3] given their defaults, the latter as -0.0. *)
  let build force_defaults =
    let b = Rt.Builder.create ~force_defaults () in
    let name = Rt.String.create b "m" in
    M.Monster.Builder.(
      start b |> add_name name |> add_hp 100 |> add_testf3 (-0.) |> finish)
    |> M.Monster.finish_buf P.Bytes b
  in
  let read force_defaults =
    let buf = build force_defaults in
    let (G.Root (view, m)) = G.get_root P.Bytes buf in
    let (Rt.Root (b, o)) = M.Monster.root P.Bytes buf in
    G.Short.read_table_opt view m 8, M.Monster.testf3 b o
  in
  let hp, testf3 = read true in
  check "present" (hp = Some 100);
  check "negative zero" (1. /. testf3 = neg_infinity);
  let hp, testf3 = read false in
  check "elided" (hp = None);
  check "positive zero" (1. /. testf3 = infinity);
  List.rev !failed
;;

(* [pack] of [default_obj], and [create] without arguments, build an empty
   table; [create] with arguments builds what [pack] does. *)
let default_obj_failures () =
  let failed = ref [] in
  let check what ok = if not ok then failed := ("default_obj: " ^ what) :: !failed in
  let module S = Monster.MyGame.Sample in
  let module St = Monster.Rt in
  let finish force_defaults build =
    let b = St.Builder.create ~force_defaults () in
    S.Monster.finish_buf P.Bytes b (build b)
  in
  let empty b = S.Monster.Builder.(start b |> finish) in
  let packed b = S.Monster.pack b (S.Monster.default_obj ()) in
  let created b = S.Monster.create b in
  check "pack" (finish false packed = finish false empty);
  check "create" (finish false created = finish false empty);
  check "create, all defaults written" (finish true created = finish true packed);
  let obj : S.Monster.obj =
    { (S.Monster.default_obj ()) with
      hp = 7
    ; name = Some "Orc"
    ; inventory = "abc"
    ; color = S.Color.red
    ; equipped = `Weapon { name = Some "Axe"; damage = 5 }
    }
  in
  let with_args b =
    let name = St.String.create b "Orc" in
    let inventory = St.UByte.Vector.create_of_string b "abc" in
    let axe = St.String.create b "Axe" in
    let weapon = S.Weapon.create ~name:axe ~damage:5 b in
    S.Monster.create
      ~hp:7
      ~name
      ~inventory
      ~color:S.Color.red
      ~equipped:(`Weapon weapon)
      b
  in
  let unpack buf =
    let (St.Root (b, m)) = S.Monster.root P.Bytes buf in
    S.Monster.unpack b m
  in
  check "create with arguments" (unpack (finish false with_args) = obj);
  (* Defaulted strings and vectors are left out like the others. *)
  let module Md = More_defaults in
  let module D = Md.MoreDefaults in
  let finish build =
    let b = Md.Rt.Builder.create () in
    D.finish_buf P.Bytes b (build b)
  in
  check
    "defaulted strings and vectors"
    (finish (fun b -> D.pack b (D.default_obj ()))
     = finish (fun b -> D.Builder.(start b |> finish)));
  (* Required fields are arguments of [create] and are set by [default_obj]. *)
  let module R = Rq.Root in
  let module Rt = Required.Rt in
  let b = Rt.Builder.create () in
  let buf = R.pack b (R.default_obj ()) |> R.finish_buf P.Bytes b in
  check "required" (Result.is_ok (R.verify P.Bytes buf));
  let name = Rt.String.create b "" in
  let item = Rq.Item.create b in
  let nums = Rt.Int.Vector.create b [||] in
  let many = R.Builder.create_many b [||] in
  let any = `Item (Rq.Item.create b) in
  let created = R.create ~name ~item ~pos:Int32.zero ~nums ~any ~many b in
  let created = R.finish_buf P.Bytes b created in
  check "required create" (Result.is_ok (R.verify P.Bytes created));
  List.rev !failed
;;

(* Every value, and every combination of flags, round trips. *)
let enum_failures () =
  let failed = ref [] in
  let check what ok = if not ok then failed := ("enum: " ^ what) :: !failed in
  let named name all to_string of_string =
    check name (List.for_all (fun v -> of_string (to_string v) = Some v) all);
    check (name ^ " unknown") (of_string "nope" = None)
  in
  let flags name all empty union mem to_list of_list =
    let combinations =
      List.fold_left (fun sets flag -> sets @ List.map (union flag) sets) [ empty ] all
    in
    check (name ^ " lists") (List.for_all (fun x -> of_list (to_list x) = x) combinations);
    check
      (name ^ " members")
      (List.for_all (fun f -> mem f (of_list all) && not (mem f empty)) all);
    check (name ^ " count") (List.length combinations = 1 lsl List.length all)
  in
  let module E = Enums.Enums in
  let module F = E.Flags in
  named "uint flags" F.all F.to_string F.of_string;
  flags "uint flags" F.all F.empty F.union F.mem F.to_list F.of_list;
  check "top bit" (F.to_string F.high = "high" && F.of_string "high" = Some F.high);
  check "both" (F.to_list (F.union F.high F.low) = [ F.low; F.high ]);
  let module S = E.Scope in
  named "renamed" S.all S.to_string S.of_string;
  check "renamed values" (S.all = [ S.all_; S.of_string_ ]);
  let module P = E.Perm in
  named "renamed flags" P.all P.to_string P.of_string;
  flags "renamed flags" P.all P.empty P.union P.mem P.to_list P.of_list;
  check
    "renamed flag values"
    (P.all = [ P.empty_; P.union_; P.mem_; P.to_list_; P.of_list_ ]);
  check "union tags" (E.Item.all = [ E.Item.none; E.Item.all_ ]);
  let module Me = M.Color in
  named "color" Me.all Me.to_string Me.of_string;
  flags "color" Me.all Me.empty Me.union Me.mem Me.to_list Me.of_list;
  let module L = M.LongEnum in
  named "long flags" L.all L.to_string L.of_string;
  flags "long flags" L.all L.empty L.union L.mem L.to_list L.of_list;
  named "race" M.Race.all M.Race.to_string M.Race.of_string;
  List.rev !failed
;;

(* The checks of the generated API shared by every backend. *)
let api_failures () =
  entry_point_failures ()
  @ unsigned_failures ()
  @ force_defaults_failures ()
  @ default_obj_failures ()
  @ enum_failures ()
;;

(* In-place writes on a writable backing. [TypeAliases] has every scalar type. *)
let mutation_failures name (type b) (w : b P.Mutable.t) (of_bytes : bytes -> b) =
  let module T = M.TypeAliases in
  let module Rt = Monster_test.Rt in
  let p = P.Mutable.reader w in
  let contents buf = P.get_string p buf ~off:0 ~len:(P.length p buf) in
  let failed = ref [] in
  let check what ok =
    if not ok then failed := Printf.sprintf "mutate, %s: %s" name what :: !failed
  in
  let build ~force_defaults size_prefixed =
    let b = Rt.Builder.create ~force_defaults () in
    let t = T.create b in
    of_bytes (T.finish_buf ~size_prefixed P.Bytes b t)
  in
  let expected : T.obj =
    { i8 = -128
    ; u8 = '\xfe'
    ; i16 = -2
    ; u16 = 65535
    ; i32 = Int32.min_int
    ; u32 = -2l
    ; i64 = Int64.min_int
    ; u64 = -3L
    ; f32 = -0.
    ; f64 = 0.1
    ; v8 = [||]
    ; vf64 = [||]
    }
  in
  let write (type c) (m : c Rt.mut) (t : (c, T.t) Rt.fb) =
    T.Mutate.
      [ i8 m t expected.i8
      ; u8 m t expected.u8
      ; i16 m t expected.i16
      ; u16 m t expected.u16
      ; i32 m t expected.i32
      ; u32 m t expected.u32
      ; i64 m t expected.i64
      ; u64 m t expected.u64
      ; f32 m t expected.f32
      ; f64 m t expected.f64
      ]
  in
  List.iter
    (fun size_prefixed ->
       let buf = build ~force_defaults:true size_prefixed in
       let (Rt.Mut_root (m, t)) = T.root_mut ~size_prefixed w buf in
       check "stored fields are written" (List.for_all Fun.id (write m t));
       let actual = T.unpack (Rt.read_only m) t in
       check "values read back" (compare actual expected = 0);
       check "sign of zero" (1. /. actual.f32 < 0.);
       check "verify" (Result.is_ok (T.verify ~size_prefixed p buf));
       let buf = build ~force_defaults:false size_prefixed in
       let before = contents buf in
       let (Rt.Mut_root (m, t)) = T.root_mut ~size_prefixed w buf in
       check "absent fields are refused" (not (List.exists Fun.id (write m t)));
       check "a refused write changes nothing" (contents buf = before))
    [ false; true ];
  (* Structs, including one inside another. *)
  let b = Rt.Builder.create () in
  let name_ = Rt.String.create b "n" in
  let pos = 1., 2., 3., 4., M.Color.red, (5, 6) in
  let monster = M.Monster.create b ~name:name_ ~pos ~hp:1 in
  let buf = of_bytes (M.Monster.finish_buf P.Bytes b monster) in
  let (Rt.Mut_root (m, root)) = M.Monster.root_mut w buf in
  let view = Rt.read_only m in
  let pos = Rt.Option.get (M.Monster.pos view root) in
  M.Vec3.Mutate.x m pos (-1.5);
  M.Vec3.Mutate.test1 m pos 2.5;
  M.Vec3.Mutate.test2 m pos M.Color.blue;
  M.Test.Mutate.b m (M.Vec3.test3 view pos) (-7);
  check "table field" (M.Monster.Mutate.hp m root (-300));
  check "enum field, absent" (not (M.Monster.Mutate.color m root M.Color.red));
  let obj = M.Monster.unpack view root in
  let expected : M.Vec3.obj =
    { x = -1.5
    ; y = 2.
    ; z = 3.
    ; test1 = 2.5
    ; test2 = M.Color.blue
    ; test3 = { a = 5; b = -7 }
    }
  in
  check "struct fields" (obj.pos = Some expected);
  check "hp" (obj.hp = -300);
  List.rev !failed
;;
