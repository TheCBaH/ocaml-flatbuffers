(* A table and its namespace's table refer to each other by the right types. *)
module Rt = Flatbuffers.Runtime
module Owner = Cycles.Cycles.Owner

let _ : 'b Rt.buf -> ('b, Owner.t) Rt.fb -> ('b, Owner.Part.t) Rt.fbopt = Owner.part
let _ : 'b Rt.buf -> ('b, Owner.Part.t) Rt.fb -> ('b, Owner.t) Rt.fbopt = Owner.Part.up
