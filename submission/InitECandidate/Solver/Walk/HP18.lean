import InitECandidate.Solver.Walk.HP17
import InitECandidate.Solver.Walk.HD18
import InitECandidate.Solver.Addr35.Step

/-! Replay chunk 18 with `Addr35.step35` (strided-address loops at the memory-domain bound `2^35 + 9`):
`key_to_nibbles` (both loops read `key + i`), then its callers `compact_to_nibbles` and `_decode_step`. -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk.HChunk

def hnames18 : List String := ["key_to_nibbles", "compact_to_nibbles", "_decode_step"]

theorem hp18 : (ThirdNamedCostReplay.entries hnames18).foldl InitECandidate.Solver.Addr35.step35 hd17 = hd18 := by
  decide_cbv

theorem hd18_sound {σ : Type} : InitECandidate.Solver.SourceCost.StateSound σ InitECandidate.Solver.SourceCost.guestCtx hd18 := by
  rw [← hp18]
  exact InitECandidate.Solver.Addr35.replay35_sound hnames18 hd17_sound

end InitECandidate.Solver.Walk.HChunk
