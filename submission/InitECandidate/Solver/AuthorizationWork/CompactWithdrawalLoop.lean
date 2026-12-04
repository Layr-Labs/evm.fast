import InitECandidate.Solver.AuthorizationWork.CompactWithdrawalBody
import InitECandidate.Solver.AuthorizationWork.AccountWithdrawalCosts

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0

namespace CompactWithdrawalLoop
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Eb
open InitECandidate.Solver.MemSafe.Wg

theorem loop_cost {σ : Type} {E : EbE σ} {En : Env} {S : FS} {nwd : BitVec 64}
    (hn : nwd.toNat ≤ 5719505) (hEn : En (nm "nwd") = some (.val (.word nwd))) :
    Inv.CostP σ guestCtx (PA E (EnI En 0) S) wdS5 21071286587823369904183016571406649480 := by
  have hLoop := AccountWithdrawalCosts.loop_costN (E := E) (S := S) 5719505
    CompactWithdrawalBody.body_cost hn hEn
  have hPrice : 5719505 * (3684110178734588028891139455495 + 1) =
      21071286587823369904183016571406649480 := by decide +kernel
  exact hPrice ▸ hLoop

#print axioms loop_cost
end CompactWithdrawalLoop
