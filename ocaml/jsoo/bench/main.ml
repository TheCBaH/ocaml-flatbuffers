open Flatbuffers

let () =
  print_endline "backend Bigstring";
  Js_bench.run Primitives.Bigstring (fun b ->
    Bigstringaf.of_string ~off:0 ~len:(Bytes.length b) (Bytes.to_string b));
  print_endline "backend Bytes";
  Js_bench.run Primitives.Bytes Fun.id
;;
