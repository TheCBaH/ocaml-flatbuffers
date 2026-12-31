(* Copyright 2026 Vladimir N. Silyaev
   SPDX-License-Identifier: Apache-2.0 *)

module Root = Generated.Names.Names.Root
module Rt = Generated.Names.Rt

let p = Flatbuffers.Primitives.Bytes

let check_file_strings () =
  Alcotest.(check (option string)) "identifier" (Some "a\"\\b") Root.identifier;
  Alcotest.(check (option string)) "extension" (Some "x\"y\\") Root.extension
;;

let check_union_members () =
  let open Generated.Names.Names in
  let original : Root.obj =
    { any = `T { String_.value = 1l }
    ; many = [| `B { String_.value = 2l }; `I { String_.value = 3l } |]
    ; keys = [||]
    ; other = None
    ; color = Color.red
    }
  in
  let b = Rt.Builder.create () in
  let buf = Root.pack b original |> Root.finish_buf p b in
  let (Rt.Root (buf, root)) = Root.root p buf in
  Alcotest.(check bool) "round trip" true (Root.unpack buf root = original)
;;

let test_cases =
  [ Alcotest.test_case "escaped file strings" `Quick check_file_strings
  ; Alcotest.test_case "union member names" `Quick check_union_members
  ]
;;
