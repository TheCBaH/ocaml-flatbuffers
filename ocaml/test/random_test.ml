(* Copyright 2026 Vladimir N. Silyaev
   SPDX-License-Identifier: Apache-2.0 *)

let check () =
  Alcotest.(check (list string)) "no failures" [] (Random_objects.failures ())
;;

let test_cases = [ Alcotest.test_case "pack, verify, unpack" `Quick check ]
