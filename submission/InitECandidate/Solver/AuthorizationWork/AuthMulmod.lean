import InitECandidate.Solver.Divm.MulmodReplay
import InitECandidate.Solver.Divm.OpsReplay
import InitECandidate.Solver.MemSafe.D0.SdCode
import InitECandidate.Solver.Improvements.ThirdSourceAnalyzer

/-!
# The authorization loop body over the bounded-`u256_mulmod` table

`cost_costA_st` is `ThirdSourceAnalyzer.cost_guest_costA` for an arbitrary sound table. Over `MulmodB.state` (the tight
table with `u256_mulmod`, `p256_ec_mul2` and the signature-recovery chain replayed), one iteration `sdIter` of the
EIP-7702 authorization loop costs `1.36 × 10^39` (was `1.16 × 10^40`, dominated by `recover_authority`).
-/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace AuthMulmod
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules InitECandidate.Solver.MemSafe.D0

variable {σ : Type}

theorem cost_costA_st {st : TblState} (hs : StateSound σ guestCtx st) {p : ProgHOL 64} {B : Nat}
    (h : costA (fun g => st.1.lookup g) (fun g => st.2.1.contains g)
      (fun g => (st.2.1.contains g || st.2.2.contains g)) p = some B) :
    Cost σ guestCtx p B := by
  obtain ⟨ht, hef, hefz⟩ := hs
  have hefz' : ∀ g, (st.2.1.contains g || st.2.2.contains g) = true →
      EfArgZero σ guestCtx.code g 1 := by
    intro g hg
    rcases Bool.or_eq_true_iff.mp hg with hg | hg
    · exact efArgZero_of_ef hef hg 1
    · exact hefz g hg
  exact costA_sound ht hef hefz' guestCtx_bounded (Arith.guestArithTbls guestCtx_code)
    (InitECandidate.Solver.Spec.p256Rule guestCtx_code) p B h

def st : TblState := ThirdNamedCostReplay.replayNamed ["fn_mul", "secp256k1_recover", "secp256k1_ecrecover",
  "recover_authority"] InitECandidate.Solver.OpsR.state

theorem st_sound {σ : Type} : StateSound σ guestCtx st :=
  ThirdNamedCostReplay.replayNamed_sound _ InitECandidate.Solver.OpsR.state_sound

def price : Option Nat := costA (fun f => st.1.lookup f) (fun f => st.2.1.contains f)
    (fun f => st.2.1.contains f || st.2.2.contains f) sdIter

theorem iter_cost : Cost σ guestCtx sdIter 10717985835610842473983283276237685 :=
  cost_costA_st st_sound (by decide_cbv)

end AuthMulmod

#print axioms AuthMulmod.iter_cost
