import InitECandidate.Solver.Divm.Divm16
import InitECandidate.Solver.Divm.EcMul2Fast
import InitECandidate.Solver.P256.Mul2
import InitECandidate.Solver.Tight.KeccakFast
import InitECandidate.Solver.Improvements.FastCryptoPre

/-!
# Fast signature recovery, P-256 verification, `op_mulmod`, and `op_addmod`

Replays `Tight.state` overridden with:
* `fp_pow ≤ 3,328` (`Improvements/FastCryptoPre.lean`)
* `u256_from_be`, `memcpy`, `memzero`, `memeq` from `Walk.hFind23`
* `u256_mulmod ≤ D16.mmPFast`, `u256_addmod ≤ D16.amPFast`
* `ec_mul2 ≤ EcMul2Fast.ecMul2Price`, `keccak256 ≤ Tight.KeccakFast.bKeccakFast`
* `p256_fp_mul / p256_fp_sqr / p256_ec_mul2` (`P256/Mul2.lean`)

Drops:
* `pre_ecrecover`: `3.14e20 → 4.82e11` (`650 million×`)
* `pre_p256verify`: `9.22e19 → 2.53e14` (`364,000×`)
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Divm.MulmodReplayFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (MlS)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

def replayNames : List String :=
  ["fp_sqrt", "secp256k1_decompress_r",
   "p256_fp_inv", "p256_ec_double", "p256_ec_add_affine", "p256_ec_to_affine", "p256_on_curve",
   "secp256k1_address_of_point", "fn_mul", "secp256k1_recover", "secp256k1_ecrecover", "pre_ecrecover",
   "p256_verify", "pre_p256verify", "op_mulmod", "op_addmod", "recover_authority"]

def state : TblState :=
  ThirdNamedCostReplay.replayNamed replayNames
    (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost
      InitECandidate.Solver.Tight.state
      (nm "fp_pow") InitECandidate.Solver.Improvements.FastCryptoPre.fpPowPFast)
      (nm "u256_from_be") 34359738381)
      (nm "memcpy") 9663676429)
      (nm "memzero") 9663676429)
      (nm "memeq") 9663676429)
      (nm "p256_fp_mul") InitECandidate.Solver.P256.fpMulPrice)
      (nm "p256_fp_sqr") InitECandidate.Solver.P256.fpMulPrice)
      (nm "p256_ec_mul2") InitECandidate.Solver.P256.m2Price)
      (nm "u256_mulmod") D16.mmPFast)
      (nm "u256_addmod") D16.amPFast)
      (nm "ec_mul2") EcMul2Fast.ecMul2Price)
      (nm "keccak256") Tight.KeccakFast.bKeccakFast)

theorem state_sound {σ : Type} : StateSound σ guestCtx state :=
  ThirdNamedCostReplay.replayNamed_sound replayNames
    (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
      (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
        (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
          InitECandidate.Solver.Tight.state_sound
          InitECandidate.Solver.Improvements.FastCryptoPre.fp_pow_cost_fast)
          (InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)))
          (InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)))
          (InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)))
          (InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)))
          InitECandidate.Solver.P256.fp_mul_cost)
          InitECandidate.Solver.P256.fp_sqr_cost)
          InitECandidate.Solver.P256.m2_cost)
          D16.u256_mulmod_cost_fast)
          D16.u256_addmod_cost_fast)
          EcMul2Fast.ec_mul2_cost_fast)
          Tight.KeccakFast.keccak256_cost_fast)

abbrev ecrecPFast : Nat := 482493951114
abbrev p256PFast : Nat := 253197987549285
abbrev mulmodOpPFast : Nat := 137438957682
abbrev addmodOpPFast : Nat := 137438956058
abbrev recAuthPFast : Nat := 202914185231401010439
abbrev recPFast : Nat := 34364592970
abbrev ecrPFast : Nat := 94873152503

private def expectedPairs : List (MlS × Nat) :=
  [(nm "pre_ecrecover", ecrecPFast),
   (nm "pre_p256verify", p256PFast),
   (nm "op_mulmod", mulmodOpPFast),
   (nm "op_addmod", addmodOpPFast),
   (nm "recover_authority", recAuthPFast),
   (nm "secp256k1_recover", recPFast),
   (nm "secp256k1_ecrecover", ecrPFast)]

private theorem expected_all :
    expectedPairs.all (fun p => state.1.lookup p.1 == some p.2) = true := by
  decide_cbv

private theorem expected_cost {σ : Type} {f : MlS} {B : Nat} (h : (f, B) ∈ expectedPairs) :
    CalleeCost σ guestCtx f B :=
  calleeCost_of_tbl (state_sound (σ := σ)).1
    (beq_iff_eq.mp (List.all_eq_true.mp expected_all (f, B) h))

theorem ecrec_cost_fast {σ : Type} : CalleeCost σ guestCtx (nm "pre_ecrecover") ecrecPFast :=
  expected_cost (by simp [expectedPairs])
theorem p256_cost_fast {σ : Type} : CalleeCost σ guestCtx (nm "pre_p256verify") p256PFast :=
  expected_cost (by simp [expectedPairs])
theorem opmm_cost_fast {σ : Type} : CalleeCost σ guestCtx (nm "op_mulmod") mulmodOpPFast :=
  expected_cost (by simp [expectedPairs])
theorem opam_cost_fast {σ : Type} : CalleeCost σ guestCtx (nm "op_addmod") addmodOpPFast :=
  expected_cost (by simp [expectedPairs])
theorem recauth_cost_fast {σ : Type} : CalleeCost σ guestCtx (nm "recover_authority") recAuthPFast :=
  expected_cost (by simp [expectedPairs])
theorem secp256k1_recover_cost_fast {σ : Type} : CalleeCost σ guestCtx (nm "secp256k1_recover") recPFast :=
  expected_cost (by simp [expectedPairs])
theorem secp256k1_ecrecover_cost_fast {σ : Type} : CalleeCost σ guestCtx (nm "secp256k1_ecrecover") ecrPFast :=
  expected_cost (by simp [expectedPairs])

#print axioms ecrec_cost_fast
#print axioms p256_cost_fast
#print axioms opmm_cost_fast
#print axioms opam_cost_fast
#print axioms recauth_cost_fast

end InitECandidate.Solver.Divm.MulmodReplayFast
