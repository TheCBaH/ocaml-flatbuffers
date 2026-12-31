(* Copyright 2026 Vladimir N. Silyaev
   SPDX-License-Identifier: Apache-2.0 *)

(* Write an empty Defaults table to the given file and print what its fields
   read as, in the format of defaults.cpp. *)

open Generated.Defaults

let print name x =
  if Float.is_nan x
  then Printf.printf "%s nan\n" name
  else Printf.printf "%s %016Lx\n" name (Int64.bits_of_float x)
;;

let print_string name = function
  | None -> Printf.printf "%s absent\n" name
  | Some s ->
    Printf.printf "%s " name;
    String.iter (fun c -> Printf.printf "%02x" (Char.code c)) s;
    print_newline ()
;;

let () =
  let p = Flatbuffers.Primitives.Bytes in
  let b = Rt.Builder.create () in
  let root = Defaults.Builder.(start b |> finish) in
  let buf = Defaults.finish_buf p b root in
  let oc = open_out_bin Sys.argv.(1) in
  output_bytes oc buf;
  close_out oc;
  let (Rt.Root (b, o)) = Defaults.root p buf in
  let open Defaults in
  print "f_zero" (f_zero b o);
  print "f_integral" (f_integral b o);
  print "f_small" (f_small b o);
  print "f_tenth" (f_tenth b o);
  print "f_large" (f_large b o);
  print "f_nan" (f_nan b o);
  print "f_inf" (f_inf b o);
  print "f_neg_inf" (f_neg_inf b o);
  print "d_zero" (d_zero b o);
  print "d_integral" (d_integral b o);
  print "d_small" (d_small b o);
  print "d_tenth" (d_tenth b o);
  print "d_full" (d_full b o);
  print "d_large" (d_large b o);
  print "d_huge" (d_huge b o);
  print "d_nan" (d_nan b o);
  print "d_inf" (d_inf b o);
  print "d_neg_inf" (d_neg_inf b o);
  let optional s = Rt.Option.fold ~none:None ~some:(Fun.const (Some "stored")) s in
  print_string "s_word" (Some (s_word_or_default b o));
  print_string "s_escapes" (Some (s_escapes_or_default b o));
  print_string "s_null" (Some (s_null_or_default b o));
  print_string "s_empty" (Some (s_empty_or_default b o));
  print_string "s_none" (optional (s_none b o))
;;
