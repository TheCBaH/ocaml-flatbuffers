open Random_objects

let dump name generate to_bytes =
  Printf.printf "let %s =\n  [|\n" name;
  for i = 0 to count - 1 do
    let st = make seed i in
    let obj = generate st in
    let size_prefixed = bool st in
    Printf.printf
      "    %b, %S;\n"
      size_prefixed
      (Bytes.to_string (to_bytes size_prefixed obj))
  done;
  print_endline "  |]"
;;

let () =
  dump "monster" monster (fun size_prefixed ->
    monster_to_bytes ~size_prefixed (Generated.Monster_test.Rt.Builder.create ()));
  dump "struct_vectors" struct_vectors (fun size_prefixed ->
    struct_vectors_to_bytes ~size_prefixed (Generated.Struct_vectors.Rt.Builder.create ()));
  dump "required" required (fun size_prefixed ->
    required_to_bytes ~size_prefixed (Generated.Required.Rt.Builder.create ()))
;;
