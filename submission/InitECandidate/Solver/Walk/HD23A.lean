import InitECandidate.Solver.Walk.HBase23

/-! Literal table after replay chunk 23A (`AddrX.stepX` over `hd23a`): new entries in front. -/

set_option autoImplicit false

namespace InitECandidate.Solver.Walk.HChunk
open InitECandidate.Solver.Spec

def hd23A : InitECandidate.Solver.SourceCost.TblState :=
  ([(nm "htab_new_leaf", 38654705731), (nm "htab_new_internal", 28991029301), (nm "htab_new_node", 28991029300), (nm "htab_grow", 28991029299)] ++ hd23a.1, hd23a.2)

end InitECandidate.Solver.Walk.HChunk
