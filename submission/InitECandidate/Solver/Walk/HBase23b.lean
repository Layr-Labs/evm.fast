import InitECandidate.Solver.Walk.HtabSet3

/-! `hd23b`: `hd23A` with `htab_set ≤ 1.8e11` (`Walk/HtabSet3`) in front. -/

set_option autoImplicit false

namespace InitECandidate.Solver.Walk.HChunk
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

def hd23b : TblState := overrideCost hd23A (nm "htab_set") 180388626654

theorem hd23b_sound {σ : Type} : StateSound σ guestCtx hd23b :=
  overrideCost_sound hd23A_sound (InitECandidate.Solver.Walk.hsP3_eq ▸ InitECandidate.Solver.Walk.hs_cost3)

end InitECandidate.Solver.Walk.HChunk
