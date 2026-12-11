import InitECandidate.Solver.Divm.Mulmod
import InitECandidate.Solver.P256.Mul2

/-!
# Signature recovery and P-256 verification with the bounded `u256_mulmod`

The tight table with `u256_mulmod ≤ mmB` (`MulmodB.mm_callee`) and `p256_ec_mul2 ≤ m2Price` (`P256.m2_cost`), replayed
(minimum-preserving) through the scalar multiplications `fn_mul`, `secp256k1_recover`, `secp256k1_ecrecover`,
`pre_ecrecover`, `p256_verify`, `pre_p256verify`, `op_mulmod` and `recover_authority`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MulmodB
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

def replayNames : List String :=
  ["p256_fp_inv", "p256_ec_double", "p256_ec_add_affine", "p256_ec_to_affine", "p256_on_curve",
   "fn_mul", "secp256k1_recover", "secp256k1_ecrecover", "pre_ecrecover",
   "p256_verify", "pre_p256verify", "op_mulmod", "recover_authority"]

def state : TblState :=
  ThirdNamedCostReplay.replayNamed replayNames
    (overrideCost (overrideCost (overrideCost (overrideCost InitECandidate.Solver.Tight.state
      (nm "p256_fp_mul") InitECandidate.Solver.P256.fpMulPrice)
      (nm "p256_fp_sqr") InitECandidate.Solver.P256.fpMulPrice)
      (nm "p256_ec_mul2") InitECandidate.Solver.P256.m2Price)
      (nm "u256_mulmod") mmB)

theorem state_sound {σ : Type} : StateSound σ guestCtx state :=
  ThirdNamedCostReplay.replayNamed_sound replayNames
    (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound InitECandidate.Solver.Tight.state_sound
      InitECandidate.Solver.P256.fp_mul_cost)
      InitECandidate.Solver.P256.fp_sqr_cost)
      InitECandidate.Solver.P256.m2_cost)
      mm_callee)

abbrev ecrecP : Nat := 14056418985815950548528
abbrev p256P : Nat := 5294215803133239167156
abbrev mulmodOpP : Nat := 2600990914942802594978
abbrev recAuthP : Nat := 17358386175147399241653

theorem ecrec_cost {σ : Type} : CalleeCost σ guestCtx (nm "pre_ecrecover") ecrecP :=
  calleeCost_of_tbl (state_sound (σ := σ)).1 (by decide_cbv)
theorem p256_cost {σ : Type} : CalleeCost σ guestCtx (nm "pre_p256verify") p256P :=
  calleeCost_of_tbl (state_sound (σ := σ)).1 (by decide_cbv)
theorem opmm_cost {σ : Type} : CalleeCost σ guestCtx (nm "op_mulmod") mulmodOpP :=
  calleeCost_of_tbl (state_sound (σ := σ)).1 (by decide_cbv)
theorem recauth_cost {σ : Type} : CalleeCost σ guestCtx (nm "recover_authority") recAuthP :=
  calleeCost_of_tbl (state_sound (σ := σ)).1 (by decide_cbv)

#print axioms ecrec_cost

end InitECandidate.Solver.MulmodB
