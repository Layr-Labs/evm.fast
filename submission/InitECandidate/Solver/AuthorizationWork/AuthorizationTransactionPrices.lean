import InitECandidate.Solver.AuthorizationWork.AuthorizationBothFinal

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace AuthorizationTransactionPrices
open InitECandidate.Solver.MemSafe

theorem regular :
    AuthorizationBothEntry2.pmcB (2 ^ 24 + 2) AuthorizationBothFinal.bOp ≤
      630629542675023074332810261381351219989 := by
  decide +kernel

theorem system :
    AuthorizationBothEntry2.pmcB 30000002 AuthorizationBothFinal.bOp ≤
      1115474625672708804595742445215287587861 := by
  decide +kernel

#print axioms regular
#print axioms system
end AuthorizationTransactionPrices
