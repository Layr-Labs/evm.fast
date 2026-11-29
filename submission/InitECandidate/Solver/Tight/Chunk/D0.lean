import InitECandidate.Solver.Tight.Step

/-! Literal table after replay chunk 0 (entries in front of `Tight.primBase`). -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight.Chunk
open InitECandidate.Solver.Spec

def d0 : InitECandidate.Solver.SourceCost.TblState :=
  InitECandidate.Solver.Tight.mk
    []
    []
    []

end InitECandidate.Solver.Tight.Chunk
