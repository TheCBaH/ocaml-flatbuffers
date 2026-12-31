(* Copyright 2026 Vladimir N. Silyaev
   SPDX-License-Identifier: Apache-2.0 *)

(* The OCaml side of test.sh, which passes the buffers through flatc.

   [interop write DIR] builds buffers from random objects.
   [interop check IN OUT] reads the buffers flatc rebuilt from their JSON,
   compares them with the same objects and builds them again. *)

module R = Random_objects

let count = 100

let write_file path buf =
  let oc = open_out_bin path in
  output_bytes oc buf;
  close_out oc
;;

let read_file path =
  let ic = open_in_bin path in
  let buf = Bytes.create (in_channel_length ic) in
  really_input ic buf 0 (Bytes.length buf);
  close_in ic;
  buf
;;

let () =
  let kind prefix extension generate ~to_bytes ~of_bytes ~canonical =
    for i = 0 to count - 1 do
      let name = Printf.sprintf "%s_%03d.%s" prefix i extension in
      let obj = generate (R.make ~json:true R.seed i) in
      match Sys.argv with
      | [| _; "write"; dir |] -> write_file (Filename.concat dir name) (to_bytes obj)
      | [| _; "check"; input; output |] ->
        (try
           let read = of_bytes (read_file (Filename.concat input name)) in
           R.equal (canonical obj) (canonical read);
           write_file (Filename.concat output name) (to_bytes read)
         with
         | e -> failwith (name ^ ": " ^ Printexc.to_string e))
      | _ -> failwith "usage: interop write DIR | interop check IN OUT"
    done
  in
  kind
    "monster"
    "mon"
    R.monster
    ~to_bytes:(fun obj ->
      R.monster_to_bytes (Generated.Monster_test.Rt.Builder.create ()) obj)
    ~of_bytes:(fun buf -> R.monster_of_bytes buf)
    ~canonical:R.canonical_monster;
  kind
    "struct_vectors"
    "bin"
    R.struct_vectors
    ~to_bytes:(fun obj ->
      R.struct_vectors_to_bytes (Generated.Struct_vectors.Rt.Builder.create ()) obj)
    ~of_bytes:(fun buf -> R.struct_vectors_of_bytes buf)
    ~canonical:Fun.id;
  kind
    "required"
    "bin"
    R.required
    ~to_bytes:(fun obj ->
      R.required_to_bytes (Generated.Required.Rt.Builder.create ()) obj)
    ~of_bytes:(fun buf -> R.required_of_bytes buf)
    ~canonical:Fun.id
;;
