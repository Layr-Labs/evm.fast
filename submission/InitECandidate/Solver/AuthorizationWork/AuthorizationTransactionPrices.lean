import InitECandidate.Solver.AuthorizationWork.AuthorizationBothFinal

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace AuthorizationTransactionPrices
open InitECandidate.Solver.MemSafe

theorem regular :
    AuthorizationBothEntry2.pmcB (2 ^ 24 + 2) AuthorizationBothFinal.bOp ≤
      45526347325328826900880723716834891377 := by
  decide +kernel

theorem system :
    AuthorizationBothEntry2.pmcB 30000002 AuthorizationBothFinal.bOp ≤
      81407235482514867180279820780540614641 := by
  decide +kernel

#print axioms regular
#print axioms system
end AuthorizationTransactionPrices
