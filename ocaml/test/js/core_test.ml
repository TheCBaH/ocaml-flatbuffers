(* Copyright 2026 Vladimir N. Silyaev
   SPDX-License-Identifier: Apache-2.0 *)

module Fb = Flatbuffers
module P = Fb.Primitives
open Generated.Monster
open MyGame.Sample

let failures = ref 0

let check name f =
  let ok =
    try f () with
    | e ->
      Printf.printf "  %s: %s\n" name (Printexc.to_string e);
      false
  in
  if not ok
  then (
    incr failures;
    Printf.printf "FAIL: %s\n" name)
;;

let monster p =
  let b = Rt.Builder.create () in
  let name = Rt.String.create b "Orc" in
  let sword = Rt.String.create b "Sword" in
  let weapon = Weapon.Builder.(start b |> add_name sword |> add_damage (-3) |> finish) in
  let weapons = Weapon.Vector.create b [| weapon |] in
  let path = Vec3.Vector.create b [| 1., 2., 3. |] in
  let root =
    Monster.Builder.(
      start b
      |> add_hp (-1)
      |> add_mana (-32768)
      |> add_name name
      |> add_weapons weapons
      |> add_path path
      |> finish)
  in
  Monster.finish_buf p b root
;;

let check_monster backend (type b) (p : b P.t) (buf : b) =
  let check name f = check (backend ^ ": " ^ name) f in
  check "verify" (fun () ->
    match Monster.verify p buf with
    | Ok () -> true
    | Error e ->
      print_endline (Fb.Verifier.error_to_string e);
      false);
  let (Rt.Root (b, m)) = Monster.root p buf in
  check "negative short" (fun () -> Monster.hp b m = -1);
  check "minimum short" (fun () -> Monster.mana b m = -32768);
  check "string" (fun () ->
    Rt.String.to_string b (Rt.Option.get (Monster.name b m)) = "Orc");
  check "negative short in a nested table" (fun () ->
    let weapons = Rt.Option.get (Monster.weapons b m) in
    Weapon.damage b (Weapon.Vector.get b weapons 0) = -3)
;;

let check_scalars backend (type b) (p : b P.t) (buf : b) =
  let check name f = check (backend ^ ": " ^ name) f in
  check "byte -1" (fun () -> P.get_scalar P.TByte p buf 0 = -1);
  check "byte -128" (fun () -> P.get_scalar P.TByte p buf 1 = -128);
  check "short -2" (fun () -> P.get_scalar P.TShort p buf 2 = -2);
  check "ushort" (fun () -> P.get_scalar P.TUShort p buf 2 = 0xfffe);
  check "uoffset above 2^31 is rejected" (fun () ->
    match P.get_uoffset p buf 4 with
    | _ -> false
    | exception Failure _ -> true)
;;

let () =
  let buf = monster P.Bytes in
  let scalars = "\xff\x80\xfe\xff\xff\xff\xff\xff" in
  (* Not Bigstringaf.of_string: its C stubs have no Wasm version. *)
  let bigstring s =
    let b = Bigstringaf.create (String.length s) in
    String.iteri (Bigstringaf.set b) s;
    b
  in
  check_monster "bytes" P.Bytes buf;
  check_monster "string" P.String (Bytes.to_string buf);
  check_monster "bigstring" P.Bigstring (bigstring (Bytes.to_string buf));
  check_monster "built bigstring" P.Bigstring (monster P.Bigstring);
  check_scalars "bytes" P.Bytes (Bytes.of_string scalars);
  check_scalars "string" P.String scalars;
  check_scalars "bigstring" P.Bigstring (bigstring scalars);
  List.iter
    (fun m -> check m (fun () -> false))
    (Random_objects.failures ()
     @ Random_objects.compare_failures "bytes" P.Bytes Fun.id
     @ Random_objects.compare_failures "string" P.String Bytes.to_string
     @ Random_objects.compare_failures "bigstring" P.Bigstring (fun b ->
       bigstring (Bytes.to_string b))
     @ Random_objects.mutation_failures "bytes" P.Mutable.Bytes Fun.id
     @ Random_objects.mutation_failures "bigstring" P.Mutable.Bigstring (fun b ->
       bigstring (Bytes.to_string b))
     @ Random_objects.create_init_failures ()
     @ Random_objects.api_failures ()
     @ Random_objects.finish_view_failures P.Bytes
     @ Random_objects.nested_failures "bytes" P.Bytes Fun.id
     @ Random_objects.nested_failures "string" P.String Bytes.to_string
     @ Random_objects.nested_failures "bigstring" P.Bigstring (fun b ->
       bigstring (Bytes.to_string b))
     @ Random_objects.byte_vector_failures "bytes" P.Bytes Fun.id
     @ Random_objects.byte_vector_failures "string" P.String Bytes.to_string
     @ Random_objects.byte_vector_failures "bigstring" P.Bigstring (fun b ->
       bigstring (Bytes.to_string b)));
  Printf.printf "int_size %d, %d failures\n" Sys.int_size !failures;
  if !failures > 0 then exit 1
;;
