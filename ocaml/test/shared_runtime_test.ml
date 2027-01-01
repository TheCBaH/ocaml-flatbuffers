(* Two generated schemas, one builder: a string and a vector built once are used
   by tables of both. The rejected uses are in types/test.sh. *)
module A = Generated.Alpha.Alpha.Msg
module B = Generated.Beta.Beta.Envelope
module Item = Generated.Beta.Beta.Item
module Rt = Flatbuffers.Runtime
module P = Flatbuffers.Primitives

(* [Intf] still describes the runtime. *)
module _ : Rt.Intf = Rt

let count needle haystack =
  let n = String.length needle in
  let rec go i acc =
    if i + n > String.length haystack
    then acc
    else go (i + 1) (if String.sub haystack i n = needle then acc + 1 else acc)
  in
  go 0 0
;;

let () =
  let b = Generated.Alpha.Rt.Builder.create () in
  let title = Generated.Alpha.Rt.String.create b "shared-string" in
  let values = Generated.Alpha.Rt.Int.Vector.create b [| 1l; 2l; 3l |] in
  let _ : A.t Rt.wip =
    A.Builder.(start b |> add_title title |> add_values values |> finish)
  in
  let item = Item.Builder.(start b |> add_name title |> finish) in
  let other = Generated.Beta.Rt.String.create_shared b "other" in
  let envelope =
    B.Builder.(
      start b
      |> add_note title
      |> add_again other
      |> add_values values
      |> add_item item
      |> finish)
  in
  let buf = B.finish_buf P.Bytes b envelope in
  assert (B.verify P.Bytes buf = Ok ());
  let (Rt.Root (view, root)) = B.root P.Bytes buf in
  let str o = Rt.String.to_string view (Rt.Option.get o) in
  assert (str (B.note view root) = "shared-string");
  assert (str (Item.name view (Rt.Option.get (B.item view root))) = "shared-string");
  assert (count "shared-string" (Bytes.to_string buf) = 1);
  assert (
    Rt.Int.Vector.to_array view (Rt.Option.get (B.values view root)) = [| 1l; 2l; 3l |]);
  print_endline "Two schemas share a builder"
;;
