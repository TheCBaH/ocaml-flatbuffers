open Flatbuffers

let () =
  print_endline "backend JsDataView";
  Js_bench.run Primitives.JsDataView (fun b ->
    Js_dataview.of_bytes b ~off:0 ~len:(Bytes.length b));
  print_endline "backend Bytes";
  Js_bench.run Primitives.Bytes Fun.id
;;
