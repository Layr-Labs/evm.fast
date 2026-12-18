import InitECandidate.Solver.RvBound.LabCost
import InitECandidate.Proofs.CompactComputation

/-!
# Per-line weighted byte checks: section checker and list composition

Re-exports `RvBound.secLinesWeightOkB` and `RvBound.linesWeightOkB` (the Boolean checker
of `RvBound.LinesWeightOk`: every target line has `(lineBytes line).length ≤ 4 * lineWeight line`)
for parallel per-section kernel checks.
-/

namespace InitECandidate.Solver.LineBound

export InitECandidate.Solver.RvBound
  (LinesWeightOk lineWeightOkB secLinesWeightOkB linesWeightOkB
   linesWeightOkB_nil linesWeightOkB_cons linesWeightOkB_append linesWeightOk_of_b)

end InitECandidate.Solver.LineBound

#print axioms InitECandidate.Solver.LineBound.linesWeightOkB_cons
#print axioms InitECandidate.Solver.LineBound.linesWeightOkB_append
