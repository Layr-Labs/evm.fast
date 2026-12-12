import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.Divm.MulmodReplay
import InitECandidate.Solver.Divm.MulmodReplayFast
import InitECandidate.Solver.Divm.OpsReplay
import InitECandidate.Solver.MemSafe.D0.SdCode
import InitECandidate.Solver.Improvements.ThirdSourceAnalyzer
import InitECandidate.Solver.TxAl.Replay
import InitECandidate.Solver.Tight.KeccakFast
import InitECandidate.Solver.Band3.GetAcctFast2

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

/-- The transaction-replay table (walk table with fast secp256k1 recovery, fast keccak256, + fast account reads),
`recover_authority` replayed over it. -/
def st : TblState := ThirdNamedCostReplay.replayNamed ["fn_mul", "recover_authority", "validate_authorization_checks"]
  (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost
    InitECandidate.Solver.Walk.HChunk.hd23I
    (nm "secp256k1_recover") InitECandidate.Solver.Divm.MulmodReplayFast.recPFast)
    (nm "secp256k1_ecrecover") InitECandidate.Solver.Divm.MulmodReplayFast.ecrPFast)
    (nm "keccak256") InitECandidate.Solver.Tight.KeccakFast.bKeccakFast)
    (nm "get_account_optional") InitECandidate.Solver.Band3.GetAcctFast.pGetAcctOpt)
    (nm "get_account") InitECandidate.Solver.Band3.GetAcctFast.pGetAcct)
    (nm "account_exists") InitECandidate.Solver.Band3.GetAcctFast.pAcctExists)
    (nm "get_pre_state_account") InitECandidate.Solver.Band3.GetAcctFast2.pGetPreStateAcct)
    (nm "get_code") InitECandidate.Solver.Band3.GetAcctFast2.pGetCode)
    (nm "ext_code_of") InitECandidate.Solver.Band3.GetAcctFast.pExtCodeOf)

theorem st_sound {σ : Type} : StateSound σ guestCtx st :=
  ThirdNamedCostReplay.replayNamed_sound _
    (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
      (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
        InitECandidate.Solver.Walk.HChunk.hd23I_sound
        InitECandidate.Solver.Divm.MulmodReplayFast.secp256k1_recover_cost_fast)
        InitECandidate.Solver.Divm.MulmodReplayFast.secp256k1_ecrecover_cost_fast)
        InitECandidate.Solver.Tight.KeccakFast.keccak256_cost_fast)
        InitECandidate.Solver.Band3.GetAcctFast.get_account_optional_cost)
        InitECandidate.Solver.Band3.GetAcctFast.get_account_cost)
        InitECandidate.Solver.Band3.GetAcctFast.account_exists_cost)
        InitECandidate.Solver.Band3.GetAcctFast2.get_pre_state_account_cost)
        InitECandidate.Solver.Band3.GetAcctFast2.get_code_cost)
        InitECandidate.Solver.Band3.GetAcctFast.ext_code_of_cost)

def price : Option Nat := costA (fun f => st.1.lookup f) (fun f => st.2.1.contains f)
    (fun f => st.2.1.contains f || st.2.2.contains f) sdIter

#eval ("sdIter_price", price)
#eval ("sdValid_price", costA (fun f => st.1.lookup f) (fun f => st.2.1.contains f)
    (fun f => st.2.1.contains f || st.2.2.contains f) (.ite (.cmp .notEqual (lv (nm "cid_ok")) (cw 0)) sdValid .skip))
#eval ("account_exists", st.1.lookup (nm "account_exists"))
#eval ("get_pre_state_account", st.1.lookup (nm "get_pre_state_account"))
#eval ("get_code", st.1.lookup (nm "get_code"))

end AuthMulmod

#print axioms AuthMulmod.st_sound
