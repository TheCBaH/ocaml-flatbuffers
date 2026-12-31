(* Copyright 2026 Vladimir N. Silyaev
   SPDX-License-Identifier: Apache-2.0 *)

(* Node benchmarks shared by the js_of_ocaml and Melange backends. *)

module P = Flatbuffers.Primitives
module M = Monster_test.MyGame.Example
module S = Monster_test.Rt
module Sv = Struct_vectors
module F = Bench.BenchmarksFlatbuffers

let time f n =
  let start = Sys.time () in
  for _ = 1 to n do
    ignore (Sys.opaque_identity (f ()))
  done;
  Sys.time () -. start
;;

(* Best of five runs of at least 0.1 s each. *)
let bench name f =
  let rec calibrate n = if time f n < 0.1 then calibrate (2 * n) else n in
  let n = calibrate 1 in
  let best = ref infinity in
  for _ = 1 to 5 do
    best := Float.min !best (time f n)
  done;
  Printf.printf "%-16s %12.1f ns\n%!" name (!best *. 1e9 /. float_of_int n)
;;

let fb_encode b =
  let open F in
  let module Rt = Bench.Rt in
  Rt.Builder.reset b;
  let vec =
    Array.init 3 (fun i ->
      let foo =
        ( Int64.(add 0xABADCAFEABADCAFEL (of_int i))
        , 10000 + i
        , Char.(code '@' + i)
        , Int32.(add 1000000l (of_int i)) )
      in
      let bar =
        foo, Int32.(add 123456l (of_int i)), 3.14159 +. Float.of_int i, 10000 + i
      in
      let name = Rt.String.create b "Hello, world!" in
      FooBar.Builder.(
        start b
        |> add_sibling bar
        |> add_name name
        |> add_rating (3.1415432432445543543 +. Float.of_int i)
        |> add_postfix Char.(chr (code '!' + i))
        |> finish))
  in
  let location = Rt.String.create b "http://google.com/flatbuffers/" in
  let foobarvec = FooBar.Vector.create b vec in
  FooBarContainer.Builder.(
    start b
    |> add_list foobarvec
    |> add_initialized true
    |> add_fruit Enum.bananas
    |> add_location location
    |> finish)
;;

let fb_use buf fbc =
  let open F in
  let module Rt = Bench.Rt in
  let sum = ref 0 in
  sum := !sum + (FooBarContainer.initialized buf fbc |> Bool.to_int);
  sum := !sum + (FooBarContainer.location buf fbc |> Rt.Option.get |> Rt.String.length buf);
  sum := !sum + (FooBarContainer.fruit buf fbc :> int);
  let list = FooBarContainer.list buf fbc |> Rt.Option.get in
  for i = 0 to FooBar.Vector.length buf list - 1 do
    let fb = FooBar.Vector.get buf list i in
    sum := !sum + (FooBar.name buf fb |> Rt.Option.get |> Rt.String.length buf);
    sum := !sum + Char.code (FooBar.postfix buf fb);
    sum := !sum + Float.to_int (FooBar.rating buf fb);
    let b = FooBar.sibling buf fb |> Rt.Option.get in
    sum := !sum + Float.to_int (Bar.ratio buf b);
    sum := !sum + Bar.size buf b;
    sum := !sum + Int32.to_int (Bar.time buf b);
    let f = Bar.parent buf b in
    sum := !sum + Foo.count buf f;
    sum := !sum + Int64.to_int (Foo.id buf f);
    sum := !sum + Int32.to_int (Foo.length buf f);
    sum := !sum + Foo.prefix buf f
  done;
  !sum
;;

let doubles = Array.init 1000 (fun i -> float_of_int i *. 1.25)

let vecs =
  Array.init 1000 (fun i ->
    let x = float_of_int i in
    x, x +. 0.5, x +. 0.25)
;;

let bytes4k = Array.init 4096 (fun i -> Char.unsafe_chr (i land 0xff))
let long_string = String.init 65536 (fun i -> Char.unsafe_chr (32 + (i mod 95)))
let short_strings = Array.init 100 (fun i -> Printf.sprintf "string number %d" i)

let run (type b) (prim : b P.t) (load : bytes -> b) =
  let fb = Bench.Rt.Builder.create () in
  let fb_write () = fb_encode fb |> F.FooBarContainer.finish_buf prim fb in
  let message =
    Bench.Rt.Builder.reset fb;
    load (fb_encode fb |> F.FooBarContainer.finish_buf P.Bytes fb)
  in
  let (Bench.Rt.Root (buf, c)) = F.FooBarContainer.root prim message in
  assert (fb_use buf c = Int64.to_int 218812692406581874L);
  bench "fb read" (fun () -> fb_use buf c);
  bench "fb write" fb_write;
  let sb = S.Builder.create ~init_capacity:(1 lsl 17) () in
  let monster add prim =
    let name = S.String.create sb "bench" in
    let add = add () in
    let t = M.Monster.Builder.(start sb |> add_name name |> add |> finish) in
    M.Monster.finish_buf prim sb t
  in
  (* Returns the loaded message; times the build on the way. *)
  let monster_case case add =
    bench (case ^ " write") (fun () -> monster add prim);
    M.Monster.root prim (load (monster add P.Bytes))
  in
  let (S.Root (buf, m)) =
    monster_case "double" (fun () ->
      let v = S.Double.Vector.create sb doubles in
      M.Monster.Builder.add_vector_of_doubles v)
  in
  bench "double read" (fun () ->
    let v = S.Option.get (M.Monster.vector_of_doubles buf m) in
    let sum = ref 0. in
    for i = 0 to S.Double.Vector.length buf v - 1 do
      sum := !sum +. S.Double.Vector.get buf v i
    done;
    !sum);
  let (S.Root (buf, m)) =
    monster_case "ubyte" (fun () ->
      let v = S.UByte.Vector.create sb bytes4k in
      M.Monster.Builder.add_inventory v)
  in
  bench "ubyte read" (fun () ->
    let v = S.Option.get (M.Monster.inventory buf m) in
    let sum = ref 0 in
    for i = 0 to S.UByte.Vector.length buf v - 1 do
      sum := !sum + Char.code (S.UByte.Vector.get buf v i)
    done;
    !sum);
  let (S.Root (buf, m)) =
    monster_case "strings" (fun () ->
      let v = S.String.Vector.create sb (Array.map (S.String.create sb) short_strings) in
      M.Monster.Builder.add_testarrayofstring v)
  in
  bench "strings read" (fun () ->
    let v = S.Option.get (M.Monster.testarrayofstring buf m) in
    let sum = ref 0 in
    for i = 0 to S.String.Vector.length buf v - 1 do
      sum := !sum + String.length (S.String.to_string buf (S.String.Vector.get buf v i))
    done;
    !sum);
  let write prim =
    let name = S.String.create sb long_string in
    let t = M.Monster.Builder.(start sb |> add_name name |> finish) in
    M.Monster.finish_buf prim sb t
  in
  let (S.Root (buf, m)) = M.Monster.root prim (load (write P.Bytes)) in
  bench "64k string read" (fun () ->
    String.length (S.String.to_string buf (M.Monster.name buf m)));
  bench "64k string write" (fun () -> write prim);
  let vb = Sv.Rt.Builder.create ~init_capacity:(1 lsl 14) () in
  let write prim =
    let v = Sv.Vec3.Vector.create vb vecs in
    let t = Sv.Root.Builder.(start vb |> add_vecs v |> finish) in
    Sv.Root.finish_buf prim vb t
  in
  let (Sv.Rt.Root (buf, r)) = Sv.Root.root prim (load (write P.Bytes)) in
  bench "float read" (fun () ->
    let v = Sv.Rt.Option.get (Sv.Root.vecs buf r) in
    let sum = ref 0. in
    for i = 0 to Sv.Vec3.Vector.length buf v - 1 do
      let e = Sv.Vec3.Vector.get buf v i in
      sum := !sum +. Sv.Vec3.x buf e +. Sv.Vec3.y buf e +. Sv.Vec3.z buf e
    done;
    !sum);
  bench "float write" (fun () -> write prim)
;;
