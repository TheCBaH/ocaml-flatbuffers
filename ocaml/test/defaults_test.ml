(* Copyright 2026 Vladimir N. Silyaev
   SPDX-License-Identifier: Apache-2.0 *)

open Generated.Defaults

let p = Flatbuffers.Primitives.Bytes

(* The binary32 value closest to [x], as a binary32 field reads back. *)
let f x = Int32.float_of_bits (Int32.bits_of_float x)

let fields =
  Defaults.
    [ "f_zero", (fun (Rt.Root (b, o)) -> f_zero b o), Builder.add_f_zero, f 0.
    ; ( "f_integral"
      , (fun (Rt.Root (b, o)) -> f_integral b o)
      , Builder.add_f_integral
      , f (-3.) )
    ; "f_small", (fun (Rt.Root (b, o)) -> f_small b o), Builder.add_f_small, f 1e-8
    ; "f_tenth", (fun (Rt.Root (b, o)) -> f_tenth b o), Builder.add_f_tenth, f 0.1
    ; "f_large", (fun (Rt.Root (b, o)) -> f_large b o), Builder.add_f_large, f 1234567.891
    ; "f_nan", (fun (Rt.Root (b, o)) -> f_nan b o), Builder.add_f_nan, nan
    ; "f_inf", (fun (Rt.Root (b, o)) -> f_inf b o), Builder.add_f_inf, infinity
    ; ( "f_neg_inf"
      , (fun (Rt.Root (b, o)) -> f_neg_inf b o)
      , Builder.add_f_neg_inf
      , neg_infinity )
    ; "d_zero", (fun (Rt.Root (b, o)) -> d_zero b o), Builder.add_d_zero, 0.
    ; "d_integral", (fun (Rt.Root (b, o)) -> d_integral b o), Builder.add_d_integral, 5.
    ; "d_small", (fun (Rt.Root (b, o)) -> d_small b o), Builder.add_d_small, 1e-8
    ; "d_tenth", (fun (Rt.Root (b, o)) -> d_tenth b o), Builder.add_d_tenth, 0.1
    ; ( "d_full"
      , (fun (Rt.Root (b, o)) -> d_full b o)
      , Builder.add_d_full
      , 3.141592653589793 )
    ; "d_large", (fun (Rt.Root (b, o)) -> d_large b o), Builder.add_d_large, 1234567.891
    ; "d_huge", (fun (Rt.Root (b, o)) -> d_huge b o), Builder.add_d_huge, -1e300
    ; "d_nan", (fun (Rt.Root (b, o)) -> d_nan b o), Builder.add_d_nan, nan
    ; "d_inf", (fun (Rt.Root (b, o)) -> d_inf b o), Builder.add_d_inf, infinity
    ; ( "d_neg_inf"
      , (fun (Rt.Root (b, o)) -> d_neg_inf b o)
      , Builder.add_d_neg_inf
      , neg_infinity )
    ]
;;

let build add =
  let b = Rt.Builder.create () in
  let root = Defaults.Builder.(start b |> add |> finish) in
  Defaults.finish_buf p b root
;;

let read get buf = get (Defaults.root p buf)

(* Exact, but with all nans equal. *)
let exact = Alcotest.testable Fmt.float Float.equal

let check_absent () =
  let buf = build Fun.id in
  List.iter
    (fun (name, get, _, default) -> Alcotest.check exact name default (read get buf))
    fields
;;

let check_elision () =
  let empty = build Fun.id in
  List.iter
    (fun (name, get, add, default) ->
       Alcotest.(check bytes) (name ^ " elided") empty (build (add default));
       let other = if Float.equal default 1. then 2. else 1. in
       Alcotest.check exact (name ^ " stored") other (read get (build (add other))))
    fields
;;

let check_strings () =
  let (Rt.Root (b, o) as root) = Defaults.root p (build Fun.id) in
  ignore (root : Defaults.t Rt.root);
  let obj = Defaults.unpack b o in
  let default = Defaults.default_obj () in
  List.iter
    (fun (name, expected, accessor, unpacked, default) ->
       Alcotest.(check string) name expected accessor;
       Alcotest.(check string) (name ^ ", unpack") expected unpacked;
       Alcotest.(check string) (name ^ ", default_obj") expected default)
    [ "s_word", "some", Defaults.s_word_or_default b o, obj.s_word, default.s_word
    ; ( "s_escapes"
      , "q\"uo\\te\n\t\xc3\xa9A (* *)"
      , Defaults.s_escapes_or_default b o
      , obj.s_escapes
      , default.s_escapes )
    ; "s_null", "null", Defaults.s_null_or_default b o, obj.s_null, default.s_null
    ; "s_zero", "0", Defaults.s_zero_or_default b o, obj.s_zero, default.s_zero
    ]
;;

let test_cases =
  [ Alcotest.test_case "absent fields read the default" `Quick check_absent
  ; Alcotest.test_case "default values are elided" `Quick check_elision
  ; Alcotest.test_case "string defaults" `Quick check_strings
  ]
;;
