(* Copyright 2026 Vladimir N. Silyaev
   SPDX-License-Identifier: Apache-2.0 *)

module Monster = Fixtures.Monster_test.MyGame.Example.Monster

let p = Flatbuffers.Primitives.Bytes

(* Fails to type-check if the second module defines has_identifier. *)
module Without = struct
  let has_identifier = `Absent
end

module Extension_only = struct
  include Without
  include Generated.Extension_only.Root
end

module Neither = struct
  include Without
  include Generated.String_union.Envelope
end

let _ : [ `Absent ] list = [ Extension_only.has_identifier; Neither.has_identifier ]

let check_identifier_only () =
  let open Generated.Union_vector in
  let open UnionVector in
  let b = Rt.Builder.create () in
  let required = Inventory.Builder.create_required_items b [||] in
  let items = Inventory.Builder.(start b |> add_required_items required |> finish) in
  let buf = Inventory.finish_buf p b items in
  Alcotest.(check bool) "present" true (Inventory.has_identifier p buf);
  Bytes.set buf 4 '?';
  Alcotest.(check bool) "absent" false (Inventory.has_identifier p buf)
;;

let check_short_buffer () =
  List.iter
    (fun length ->
       Alcotest.(check bool)
         (Printf.sprintf "%d bytes" length)
         false
         (Monster.has_identifier p (Bytes.make length 'M')))
    [ 0; 4; 7 ]
;;

let test_cases =
  [ Alcotest.test_case "identifier without extension" `Quick check_identifier_only
  ; Alcotest.test_case "short buffer" `Quick check_short_buffer
  ]
;;
