import InitECandidate.Solver.Walk.HD17

/-! Literal table after replay chunk 18 (`Addr35.step35`): three new entries in front of `hd17`. -/

set_option autoImplicit false

namespace InitECandidate.Solver.Walk.HChunk
open InitECandidate.Solver.Spec

def hd18 : InitECandidate.Solver.SourceCost.TblState :=
  ([(nm "_decode_step", 91431263819973), (nm "compact_to_nibbles", 68719476759),
    (nm "key_to_nibbles", 68719476754)] ++ hd17.1, hd17.2)

end InitECandidate.Solver.Walk.HChunk
