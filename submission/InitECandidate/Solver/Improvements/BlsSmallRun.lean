import InitECandidate.Solver.Improvements.ModexpDispatchPrice
import InitECandidate.Solver.ModB.Pre
import InitECandidate.Solver.Improvements.ScalarMsmPre
import InitECandidate.Solver.Band.Disp
import InitECandidate.Solver.Band.DispPrices
import InitECandidate.Solver.Improvements.BlsSmallPre
import InitECandidate.Solver.Improvements.CompactCostReplay
import InitECandidate.Solver.Pair.PrePc
import InitECandidate.Solver.Pair.PcCost4
import InitECandidate.Solver.Pair.PreAddFast
import InitECandidate.Solver.Tight.Find
import InitECandidate.Solver.Divm.MulmodReplay
import InitECandidate.Solver.Divm.MulmodReplayFast
import InitECandidate.Solver.Ripemd.Cost
import InitECandidate.Solver.Ripemd.Fast
import InitECandidate.Solver.KeyF.IsoMap
import InitECandidate.Solver.Improvements.FastCryptoPre
/-! The dispatch table and its proof come from the candidate’s Apache-2.0 BlsSmallRun.
The installed call-return branches all exit, so one handler suffices. -/
set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
namespace BlsCompactRun
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open AcceptedCostOverrideRules
private def small : TblState :=
  ([(nm "pre_bls_pairing", 8167749792553252),
    (nm "pre_p256verify", 253197987549285),
    (nm "pre_bls_map_fp2_to_g2", 164262798),
    (nm "pre_bls_map_fp_to_g1", 8436880),
    (nm "pre_bls_g2_msm", 12583359359057101),
    (nm "pre_bls_g2_add", 6201626),
    (nm "pre_bls_g1_msm", 3948320084069958),
    (nm "pre_bls_g1_add", 5999312),
    (nm "pre_kzg_point_evaluation", 108631130091),
    (nm "pre_blake2f", 57982058700),
    (nm "pre_modexp", 43224000000000000),
    (nm "pre_alt_bn128_pairing_check", 236372082595750103),
    (nm "pre_alt_bn128_mul", 309726972819),
    (nm "pre_alt_bn128_add", 274880923196),
    (nm "pre_identity", 4),
    (nm "pre_ripemd160", 384399574774),
    (nm "pre_sha256", 20401094723),
    (nm "pre_ecrecover", 482493951114)], [], [])

private theorem small_sound {σ : Type} : StateSound σ guestCtx small := by
  unfold small
  exact (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty
    (InitECandidate.Solver.Divm.MulmodReplayFast.ecrec_cost_fast : CalleeCost σ guestCtx (nm "pre_ecrecover") 482493951114))
    (InitECandidate.Solver.Improvements.FastCryptoPre.pre_sha256_cost_fast : CalleeCost σ guestCtx (nm "pre_sha256") 20401094723))
    (InitECandidate.Solver.Ripemd.Fast.pre_ripemd160_cost_fast : CalleeCost σ guestCtx (nm "pre_ripemd160") 384399574774))
    (CompactCostReplay.accepted (f := nm "pre_identity") (B := 4) (by decide_cbv)))
    (InitECandidate.Solver.Pair.pre_alt_bn128_add_cost_fast : CalleeCost σ guestCtx (nm "pre_alt_bn128_add") 274880923196))
    (InitECandidate.Solver.Pair.pre_alt_bn128_mul_cost_fast : CalleeCost σ guestCtx (nm "pre_alt_bn128_mul") 309726972819))
    (InitECandidate.Solver.Pair.pp_cost4 : CalleeCost σ guestCtx (nm "pre_alt_bn128_pairing_check") 236372082595750103))
    (InitECandidate.Solver.ModB.pre_cost : CalleeCost σ guestCtx (nm "pre_modexp") 43224000000000000))
    (InitECandidate.Solver.Improvements.FastCryptoPre.pre_blake2f_cost_fast : CalleeCost σ guestCtx (nm "pre_blake2f") 57982058700))
    InitECandidate.Solver.KeyF.kzgPre)
    InitECandidate.Solver.KeyF.IsoMap.g1AddPre_fast)
    InitECandidate.Solver.KeyF.g1msmPre)
    InitECandidate.Solver.KeyF.IsoMap.g2AddPre_fast)
    InitECandidate.Solver.KeyF.g2msmPre)
    InitECandidate.Solver.KeyF.IsoMap.mapG1Pre_fast)
    InitECandidate.Solver.KeyF.IsoMap.mapG2Pre_fast)
    (InitECandidate.Solver.Divm.MulmodReplayFast.p256_cost_fast : CalleeCost σ guestCtx (nm "pre_p256verify") 253197987549285))
    InitECandidate.Solver.KeyF.pxPre)


open Flapjack.Pancake.PanLang (MlS ProgHOL)
open InitECandidate.Solver.Band

def handlerBound : Nat := 236372082595750103
private def names : List MlS := small.1.map Prod.fst
private def below (f : MlS) : Bool :=
  match small.1.lookup f with
  | some b => Nat.ble b handlerBound
  | none => false

private theorem prices : names.all below = true := by decide +kernel

private theorem handler {σ : Type} {f : MlS} (hf : f ∈ names) :
    CalleeCost σ guestCtx f handlerBound := by
  have h := List.all_eq_true.mp prices f hf
  unfold below at h
  split at h
  · rename_i b hb
    exact (calleeCost_of_tbl (small_sound (σ := σ)).1 hb).mono' (Nat.le_of_ble_eq_true h)
  · cases h

private abbrev installed := (declPair Guest.Software.guestFn_run_precompile).2.2

private theorem dispatch_shape : dchkB names installed = true := by decide +kernel

/-- The installed run_precompile body invokes at most one handler. -/
theorem run_cost {σ : Type} : CalleeCost σ guestCtx (nm "run_precompile")
    236372082595750104 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨ret, hc⟩ := declPair_valid (d := Guest.Software.guestFn_run_precompile)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 830) (by decide)) ⟨_, rfl⟩
  have hn : (declPair Guest.Software.guestFn_run_precompile).1 = nm "run_precompile" := rfl
  rw [hn] at hc
  obtain rfl := lookupCode_body hc hl
  have allHandlers : ∀ f ∈ names, Inv.CalleeCostP σ guestCtx f (fun _ _ => True) handlerBound :=
    fun _ hf => Inv.calleeCostP_of_calleeCost (handler hf)
  have hstep := dcost_one (P := fun _ => True) allHandlers (fun _ _ _ _ => True.intro) installed dispatch_shape
  intro s hs hg
  exact ⟨hstep s hs trivial hg, inCtx_eval hs _⟩

#print axioms run_cost
end BlsCompactRun
