import InitECandidate.Solver.MemSafe.Wg.CostGpr4

/-!
# Wg: closed forms of the bounds, and the statements delivered

* `Wg.hypWd (hSft) (hK) (hgs) : Eb.HypWd σ`
* `Wg.hypGpr4 (hSft) (hPuc) (hK) : Wg.HypGpr4 σ` (`Eb.HypGpr` with the four address globals in the precondition)
* `Wg.hypWdCost (hSft) (hK) (hgs) : Eb.HypWdCost σ bWd`, with closed form `bWd_eq`
* `Wg.hypGprCost (hPucC : Eb.HypPucCost σ Bpuc) (hSft) (hPuc) (hK) : Wg.HypGprCost4 σ (bGpr (bCsr Bpuc))`,
  `bGpr (bCsr Bpuc) = K + 4 * Bpuc` (`bGpr_bCsr_eq`)
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.Wg

theorem bWd_eq : bWd = 15825481850081134449790221588904939296372 := by
  decide +kernel

theorem bGpr_bCsr_eq (Bpuc : Nat) : bGpr (bCsr Bpuc) = 10186840233337149136064625026341194 + 4 * Bpuc := by
  have h : bGpr (bCsr 0) = 10186840233337149136064625026341194 := by decide_cbv
  have e : bGpr (bCsr Bpuc) = bGpr (bCsr 0) + 4 * Bpuc := by
    unfold bGpr bGprTail bCsr
    omega
  rw [e, h]

end InitECandidate.Solver.MemSafe.Wg

#print axioms InitECandidate.Solver.MemSafe.Wg.bWd_eq
#print axioms InitECandidate.Solver.MemSafe.Wg.bGpr_bCsr_eq
