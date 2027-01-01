(* Writes FlexBuffers for flexbuffers.cpp to read and rebuild. *)

module F = Random_objects.Flex

let () =
  let dir = Sys.argv.(1) in
  let write name ?share_strings value =
    let oc = open_out_bin (Filename.concat dir name) in
    output_bytes oc (F.to_bytes ?share_strings value);
    close_out oc
  in
  write "document" F.document;
  write "shared" ~share_strings:true F.shared;
  write "empty" F.empty;
  (* Lengths and offsets past 16 bits. *)
  write "large" (F.Vector [| F.String (String.make 70000 'x'); F.Int 1L |]);
  write
    "empty_typed"
    (F.Vector
       [| F.Ints (false, [||])
        ; F.Uints (false, [||])
        ; F.Floats (false, [||])
        ; F.Bools [||]
       |]);
  for i = 0 to Random_objects.count - 1 do
    write
      (Printf.sprintf "random_%03d" i)
      (F.random (Random_objects.make Random_objects.seed i))
  done
;;
