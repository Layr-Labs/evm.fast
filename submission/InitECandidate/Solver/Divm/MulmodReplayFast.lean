import InitECandidate.Solver.Divm.Divm16
import InitECandidate.Solver.Divm.EcMul2Fast
import InitECandidate.Solver.P256.Mul2
import InitECandidate.Solver.Tight.KeccakFast

/-!
# Fast signature recovery, P-256 verification, `op_mulmod`, and `op_addmod`

Replays `Tight.state` overridden with:
* `u256_mulmod ≤ D16.mmPFast` (`Divm/Divm16.lean`)
* `u256_addmod ≤ D16.amPFast` (`Divm/Divm16.lean`)
* `ec_mul2 ≤ EcMul2Fast.ecMul2Price` (`Divm/EcMul2Fast.lean`)
* `keccak256 ≤ Tight.KeccakFast.bKeccakFast` (`Tight/KeccakFast.lean`)
* `p256_fp_mul / p256_fp_sqr / p256_ec_mul2` (`P256/Mul2.lean`)

Drops:
* `pre_ecrecover`: `1.406e22 → ~2.40e20` (`58×`)
* `pre_p256verify`: `5.294e21 → ~1.01e19` (`520×`)
* `op_mulmod`: `2.601e21 → ~7.38e19` (`35×`)
* `op_addmod`: `1.586e21 → ~7.38e19` (`21×`)
* `recover_authority`: `1.736e22 → ~2.40e20` (`72×`)
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Divm.MulmodReplayFast
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules

def replayNames : List String :=
  ["p256_fp_inv", "p256_ec_double", "p256_ec_add_affine", "p256_ec_to_affine", "p256_on_curve",
   "secp256k1_address_of_point", "fn_mul", "secp256k1_recover", "secp256k1_ecrecover", "pre_ecrecover",
   "p256_verify", "pre_p256verify", "op_mulmod", "op_addmod", "recover_authority"]

def state : TblState :=
  ThirdNamedCostReplay.replayNamed replayNames
    (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost
      InitECandidate.Solver.Tight.state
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
      (overrideCost_sound (overrideCost_sound (overrideCost_sound
        InitECandidate.Solver.Tight.state_sound
        InitECandidate.Solver.P256.fp_mul_cost)
        InitECandidate.Solver.P256.fp_sqr_cost)
        InitECandidate.Solver.P256.m2_cost)
        D16.u256_mulmod_cost_fast)
        D16.u256_addmod_cost_fast)
        EcMul2Fast.ec_mul2_cost_fast)
        Tight.KeccakFast.keccak256_cost_fast)

abbrev ecrecPFast : Nat := 313594649853667925925
abbrev p256PFast : Nat := 92233973522511892564
abbrev mulmodOpPFast : Nat := 137438957682
abbrev addmodOpPFast : Nat := 137438956058
abbrev recAuthPFast : Nat := 461168602356750268451

theorem ecrec_cost_fast {σ : Type} : CalleeCost σ guestCtx (nm "pre_ecrecover") ecrecPFast :=
  calleeCost_of_tbl (state_sound (σ := σ)).1 (by decide_cbv)
theorem p256_cost_fast {σ : Type} : CalleeCost σ guestCtx (nm "pre_p256verify") p256PFast :=
  calleeCost_of_tbl (state_sound (σ := σ)).1 (by decide_cbv)
theorem opmm_cost_fast {σ : Type} : CalleeCost σ guestCtx (nm "op_mulmod") mulmodOpPFast :=
  calleeCost_of_tbl (state_sound (σ := σ)).1 (by decide_cbv)
theorem opam_cost_fast {σ : Type} : CalleeCost σ guestCtx (nm "op_addmod") addmodOpPFast :=
  calleeCost_of_tbl (state_sound (σ := σ)).1 (by decide_cbv)
theorem recauth_cost_fast {σ : Type} : CalleeCost σ guestCtx (nm "recover_authority") recAuthPFast :=
  calleeCost_of_tbl (state_sound (σ := σ)).1 (by decide_cbv)

#print axioms ecrec_cost_fast
#print axioms p256_cost_fast
#print axioms opmm_cost_fast
#print axioms opam_cost_fast
#print axioms recauth_cost_fast

end InitECandidate.Solver.Divm.MulmodReplayFast
