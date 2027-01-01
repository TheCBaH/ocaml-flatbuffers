(* Build a Monster, pass it through a Uint8Array, then verify and read it. *)

open Js_of_ocaml
module P = Flatbuffers.Primitives
module Rt = Monster.Rt
open Monster.MyGame.Sample

(* Build with a JS string, finish to a Uint8Array and read it back from a view
   at a non-zero byteOffset. *)
let round_trip create =
  let b = Rt.Builder.create () in
  let name = create b in
  let root = Monster.Builder.(start b |> add_name name |> finish) in
  let a = Flatbuffers_jsoo.finish_uint8Array Monster.finish_buf b root in
  let frame = new%js Typed_array.uint8Array (a##.length + 3) in
  frame##set_fromTypedArray a 3;
  let view = frame##subarray 3 frame##.length in
  let (Rt.Root (buf, m)) = Flatbuffers_jsoo.root_of_uint8Array Monster.root view in
  let name = Monster.name buf m |> Rt.Option.get in
  ( Rt.String.to_string buf name
  , Js.to_string
      (Js.Unsafe.global##.JSON##stringify
         (Flatbuffers_jsoo.js_string Rt.String.to_string buf name)) )
;;

let check_string msg create ~bytes ~js =
  let actual_bytes, actual_js = round_trip create in
  if actual_bytes <> bytes || actual_js <> "\"" ^ js ^ "\"" then failwith msg
;;

let strings () =
  let js_string s b =
    Flatbuffers_jsoo.create_js_string Rt.String.create b (Js.string s)
  in
  let text = "A\xc3\xa9\xe2\x82\xac\xf0\x9f\x98\x80" in
  check_string "non-ASCII" (js_string text) ~bytes:text ~js:text;
  check_string
    "lone surrogate"
    (fun b ->
       Flatbuffers_jsoo.create_js_string
         Rt.String.create
         b
         (Js.Unsafe.js_expr {|"a\ud800b"|}))
    ~bytes:"a\xef\xbf\xbdb"
    ~js:"a\xef\xbf\xbdb";
  (* Stored bytes are kept; only the JS view replaces them. *)
  let invalid = "a\xffb\xc3" in
  check_string
    "invalid UTF-8"
    (fun b -> Rt.String.create b invalid)
    ~bytes:invalid
    ~js:"a\xef\xbf\xbdb\xef\xbf\xbd"
;;

let () =
  let b = Rt.Builder.create () in
  let name = Rt.String.create b "Orc" in
  let root = Monster.Builder.(start b |> add_hp 300 |> add_name name |> finish) in
  let message = Bytes.to_string (Monster.finish_buf P.Bytes b root) in
  (* A view at a non-zero byteOffset, as received from a framed stream. *)
  let len = String.length message in
  let frame = Bigstringaf.create (len + 8) in
  String.iteri (fun i c -> Bigstringaf.set frame (i + 8) c) message;
  let view = (Flatbuffers_jsoo.to_uint8Array frame)##subarray 8 (len + 8) in
  let buf = Flatbuffers_jsoo.of_uint8Array view in
  (match Monster.verify P.Bigstring buf with
   | Ok () -> ()
   | Error e -> failwith (Flatbuffers.Verifier.error_to_string e));
  let (Rt.Root (buf', m)) = Monster.root P.Bigstring buf in
  assert (Monster.hp buf' m = 300);
  assert (Rt.String.to_string buf' (Rt.Option.get (Monster.name buf' m)) = "Orc");
  Typed_array.set view 0 0xff;
  assert (Bigstringaf.get frame 8 = '\xff');
  assert (Bigstringaf.get buf 0 = '\xff');
  strings ();
  print_endline "consumer: ok"
;;
