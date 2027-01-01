(* Schemas with a shared include use the same types. *)
module Rt = Flatbuffers.Runtime
module Color = Shared.Shared.Color
module Size = Shared.Shared.Size
module Perm = Shared.Shared.Perm
module Item = Shared.Shared.Item
module Vec = Shared.Shared.Vec
module Msg = Main.Main.Msg
module Holder = Other.Shared.Holder

let check name ok = if not ok then failwith name
let () =
  let b = Rt.Builder.create () in
  let name = Rt.String.create b "axe" in
  let item = Item.create ~name ~color:Color.red b in
  let vec = (1.5, Color.blue) in
  let ranked = Shared.Shared.Ranked.create ~rank:Size.large b in
  let by_color =
    Main.Main.ByColor.create_sorted_vector
      b
      [| Main.Main.ByColor.create ~color:Color.blue b
       ; Main.Main.ByColor.create ~color:Color.red b
      |]
  in
  let by_perm =
    Main.Main.ByPerm.create_sorted_vector b [| Perm.write, 2l; Perm.read, 1l |]
  in
  let pair = Color.red, Size.large, vec, [| Color.red; Color.green; Color.blue |] in
  let things =
    Msg.Builder.create_things
      b
      [| `Item item; `Vec (Vec.create b vec); `None_; `Text (Rt.String.create b "t") |]
  in
  let locals =
    Msg.Builder.create_locals
      b
      [| `Ranked ranked; `SharedItem item; `SharedVec (Vec.create b vec) |]
  in
  let msg =
    Msg.create
      ~maybe:Color.red
      ~perm:(Perm.union Perm.read Perm.write)
      ~item
      ~vec
      ~box:(vec, [| Size.small; Size.large |], [| vec; vec |])
      ~pair
      ~colors:(Color.Vector.create b [| Color.green; Color.red |])
      ~items:(Item.Vector.create b [| item |])
      ~vecs:(Vec.Vector.create b [| vec |])
      ~pairs:(Main.Main.Pair.Vector.create b [| pair |])
      ~by_color
      ~by_perm
      ~ranked:(Shared.Shared.Ranked.Vector.create b [| ranked |])
      ~thing:(`Item item)
      ~things
      ~local:(`SharedVec (Vec.create b vec))
      ~locals
      ~outer:pair
      b
  in
  (* The other schema's table takes the same offset. *)
  ignore (Holder.create ~item b);
  let buf = Msg.finish_buf Flatbuffers.Primitives.Bytes b msg in
  let obj =
    match Msg.root_verified Flatbuffers.Primitives.Bytes buf with
    | Ok (Rt.Root (buf, root)) ->
      check "default" (Msg.color buf root = Color.blue);
      check "maybe" (Msg.maybe buf root = Some Color.red);
      check
        "union"
        (Msg.thing
           ~item:(fun i -> Rt.String.to_string buf (Item.name buf i))
           ~default:Shared.Shared.Thing.to_string
           buf
           root
         = "axe");
      check
        "union vector"
        (Msg.things_to_list ~default:Shared.Shared.Thing.to_string buf root
         = [ "item"; "vec"; "none"; "text" ]);
      let by_color = Rt.Option.get (Msg.by_color buf root) in
      check
        "table key"
        (Rt.Option.is_some
           (Main.Main.ByColor.lookup_by_key buf by_color Color.blue));
      let by_perm = Rt.Option.get (Msg.by_perm buf root) in
      check
        "struct key"
        (Rt.Option.is_some
           (Main.Main.ByPerm.lookup_by_key buf by_perm Perm.write));
      Msg.unpack buf root
    | Error e -> failwith (Flatbuffers.Verifier.error_to_string e)
  in
  let again = Rt.Builder.create () in
  let copy =
    Msg.finish_buf Flatbuffers.Primitives.Bytes again (Msg.pack again obj)
  in
  let (Rt.Root (buf, root)) = Msg.root Flatbuffers.Primitives.Bytes copy in
  check "round trip" (Msg.unpack buf root = obj);
  check "enum in obj" (obj.colors = [| Color.green; Color.red |]);
  let (Rt.Mut_root (m, root)) =
    Msg.root_mut Flatbuffers.Primitives.Mutable.Bytes copy
  in
  let buf = Rt.read_only m in
  check "mutate" (Msg.Mutate.maybe m root Color.green);
  check "mutated" (Msg.maybe buf root = Some Color.green);
  let stored = Rt.Option.get (Msg.vec buf root) in
  Vec.Mutate.color m stored Color.green;
  check "mutated struct" (Vec.color buf stored = Color.green);
  check "default_obj" ((Msg.default_obj ()).color = Color.blue);
  ignore (Main.Main.Need.default_obj ());
  let b = Rt.Builder.create () in
  let item = Item.create ~name:(Rt.String.create b "axe") b in
  let holder = Holder.create ~item ~color:Color.green ~vec ~thing:(`Item item) b in
  let held = Holder.finish_buf Flatbuffers.Primitives.Bytes b holder in
  check
    "other schema"
    (match Holder.root_verified Flatbuffers.Primitives.Bytes held with
     | Ok (Rt.Root (buf, h)) ->
       Holder.color buf h = Color.green
       && Rt.Option.fold
            ~none:false
            ~some:(fun i -> Rt.String.to_string buf (Item.name buf i) = "axe")
            (Holder.item buf h)
     | Error _ -> false)
