import InitECandidate.Proofs.WordStages.Pass154_4
import InitECandidate.Proofs.WordStages.Pass863_9

/-!
# Build-order gate (no declarations)

The certificate's two largest early word-stage modules (`Pass154_4`, `Pass863_9`) each need about 31–38 GB of
private memory while they elaborate, and the verifier caps the whole parallel build at 112 GiB. Every root module
of `InitECandidate.Solver` imports this file, so no solver module starts elaborating until both have finished;
the solver's own heavy modules then never run alongside them. It adds no declarations.
-/
