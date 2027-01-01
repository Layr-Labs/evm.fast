import InitECandidate.Solver.Dst.HeapClear
import InitECandidate.Solver.Dst.Msc
import InitECandidate.Solver.M6.GetAcctG
import InitECandidate.Solver.M6.CfFast65536

/-!
# `clear_account_preserving_balance` under `G`

`destroy_storage(addr); a = get_account(addr); a = acct_copy(a); a.nonce = 0; a.code_hash = empty;
modify_state_commit(addr, a)`: the checker's invariant (its own summary environment, `ShardsJL.tab26`) gives
`G` and the callee capabilities at both conditional calls.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedVariables false
set_option linter.unusedSectionVars false

namespace InitECandidate.Solver.Dst
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types

variable {σ : Type}

def clSig : Sig := ⟨[(.buf 20)], [], [nm "journal_n"], true⟩

def clCaps : List Cap := [⟨nm "sk_buf", 24, [], false⟩, ⟨nm "*", 10, [], true⟩, ⟨nm "*", 14, [], true⟩, ⟨nm "*", 11, [], true⟩, ⟨nm "*", 12, [], true⟩, ⟨nm "*", 42, [], true⟩, ⟨nm "*", 43, [], true⟩, ⟨nm "*", 44, [], true⟩, ⟨nm "*", 45, [], true⟩, ⟨nm "*", 55, [], true⟩, ⟨nm "*", 65, [], true⟩, ⟨nm "*", 66, [], true⟩, ⟨nm "*", 67, [], true⟩, ⟨nm "*", 68, [], true⟩, ⟨nm "*", 69, [], true⟩, ⟨nm "*", 70, [], true⟩, ⟨nm "*", 71, [], true⟩, ⟨nm "journal", 9, [], true⟩]

def clEnv : CEnv := ⟨upg guestC clCaps, ShardsJL.tab26, clSig, clCaps⟩

def cA0 : AEnv := initEnv p1 clSig.params 0 ⟨[], []⟩

def cS1 : ProgHOL 64 := cD "destroy_storage" [lv (nm "addr")]
def cA1 : AEnv := ((chk clEnv cA0 cS1).bind AOut.nrm).getD ⟨[], []⟩
theorem cA1_eq : (chk clEnv cA0 cS1).bind AOut.nrm = some cA1 := by decide_cbv

theorem fe_ds : findEnt clEnv cA0 (nm "destroy_storage") ([lv (nm "addr")].map (aev clEnv.C cA0 chkFuel)) =
    some (nm "destroy_storage", dsSigTab, dsCapsTab) := by
  decide_cbv

def cAvs1 : List AV := [lv (nm "addr")].map (aev clEnv.C cA1 chkFuel)
def sgGA : Sig := M6.GetAcctG.gaSig
theorem fe_ga : findEnt clEnv cA1 (nm "get_account") cAvs1 =
    some (nm "get_account", M6.GetAcctG.gaSig, M6.GetAcctG.gaCaps) := by decide_cbv
def cA2 : AEnv := bindRes cA1 cAvs1 sgGA .one (nm "a")

def cS3 : ProgHOL 64 := .call (some (some (.local, nm "a"), none)) (nm "acct_copy") [lv (nm "a")]
def cA3 : AEnv := ((chk clEnv cA2 cS3).bind AOut.nrm).getD ⟨[], []⟩
theorem cA3_eq : (chk clEnv cA2 cS3).bind AOut.nrm = some cA3 := by decide_cbv

def cS4 : ProgHOL 64 := .store (.op .add [lv (nm "a"), cw 0]) (cw 0)
def cA4 : AEnv := ((chk clEnv cA3 cS4).bind AOut.nrm).getD ⟨[], []⟩
theorem cA4_eq : (chk clEnv cA3 cS4).bind AOut.nrm = some cA4 := by decide_cbv

def cS5 : ProgHOL 64 := .store (.op .add [lv (nm "a"), cw 48]) (.var .global (nm "empty_code_hash"))
def cA5 : AEnv := ((chk clEnv cA4 cS5).bind AOut.nrm).getD ⟨[], []⟩
theorem cA5_eq : (chk clEnv cA4 cS5).bind AOut.nrm = some cA5 := by decide_cbv

def cAvs5 : List AV := [lv (nm "addr"), lv (nm "a")].map (aev clEnv.C cA5 chkFuel)
theorem fe_msc : findEnt clEnv cA5 (nm "modify_state_commit") cAvs5 =
    some (nm "modify_state_commit", mscSig, mscCaps) := by rfl

def bCL : Nat :=
  (1 + HeapClear.bDSJ + 0) + (1 + M6.CfFast65536.bGaM6 + ((1 + Tight2.QuickCuts.bAcctCopyFast + 0) + (0 + (0 + ((1 + HeapClear.bMSC + 0) + 0)))))

theorem cl_body (a : Act σ) (ha : ActOK a guestCtx) (hCb : a.Cb = guestC) (hHa : a.H = HRd σ)
    (hC : a.C = upg guestC clCaps) (hsg : a.sg = clSig) (hcp : a.caps = clCaps)
    (Γ : Gam) (Θ : List (BitVec 64 × Nat)) :
    Inv.CostP σ guestCtx (IG a cA0 Γ Θ) clBody bCL := by
  have hE : clEnv.C = a.C := hC.symm
  have hT : CTabSound σ guestCtx a.Cb a.H clEnv.tab := by rw [hCb, hHa]; exact Frames.tab26_guestR
  have hsg' : clEnv.sg = a.sg := hsg.symm
  have hcE : clEnv.caps = a.caps := hcp.symm
  have hWS : WinSpecs σ guestCtx := winSpecs_guest guestCtx_code
  unfold clBody bCL
  refine costP_seq_chk' ha hE hT hsg' hcE hWS (p := cS1) cA1_eq
    (fun Γ Θ => costP_call_chk ha hE hcE fe_ds (by
      rw [hCb, hHa]; exact HeapClear.ds_cost_J dsSigTab _ (fun _ _ _ h => reqOK_jCaps_of_jr (by decide) h)) Γ Θ)
    ?_ Γ Θ
  intro Γ Θ
  unfold clGet
  refine costP_dc_cond ha hE hT hsg' hcE fe_ga
    (by rw [hCb, hHa]; exact M6.CfFast65536.get_account_cost_m6) ?_ Γ Θ
  intro Γ Θ
  unfold clCopy
  refine costP_seq_chk' ha hE hT hsg' hcE hWS (A := cA2) (p := cS3) cA3_eq
    (fun _ _ => Inv.costP_of_cost (cost_call (Bh := 0) Tight2.QuickCuts.acct_copy_cost_fast (fun _ _ _ _ h => by cases h))) ?_ Γ Θ
  intro Γ Θ
  unfold clSt1
  refine costP_seq_chk' ha hE hT hsg' hcE hWS (p := cS4) cA4_eq
    (fun _ _ => Inv.costP_of_cost (price_cost (by decide_cbv))) ?_ Γ Θ
  intro Γ Θ
  unfold clSt2
  refine costP_seq_chk' ha hE hT hsg' hcE hWS (p := cS5) cA5_eq
    (fun _ _ => Inv.costP_of_cost (price_cost (by decide_cbv))) ?_ Γ Θ
  intro Γ Θ
  unfold clTail
  refine Inv.costP_seq (R := fun _ => True) (costP_call_chk ha hE hcE fe_msc ?_ Γ Θ)
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (price_cost (by decide_cbv)))
  rw [hCb, hHa]; exact HeapClear.msc_cost

/-- **`clear_account_preserving_balance` under `G`** and its summary's capabilities. -/
theorem cl_cost : CondCost σ guestCtx guestC (HRd σ) (nm "clear_account_preserving_balance") clSig
    (fun _ s Γ => ReqOK clCaps s Γ) bCL := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hcs : capsOK Types.guestC clSig clCaps = true := by decide
  have hcode : guestCtx.code.lookup (nm "clear_account_preserving_balance") = some (p1, clBody, .one) := by
    rw [guestCtx_code]; exact code_cl
  intro vs body callee rs hl
  obtain ⟨rfl, -, hvl, hbind⟩ := lookupCode_gen hcode hl
  rintro s hs ⟨hloc, Γ, p, hG, hps, hargs, hreq⟩ hgood
  obtain ⟨ha, hh⟩ := act_entry hF.hH hF.hC hF.hal hF.hAC hF.hNS hcs hG hps hargs hreq
  obtain ⟨Θ, hig⟩ := init_ig (a := actOf Types.guestC (HRd σ) clSig clCaps vs s Γ p) hF.hH hh p1
    (by show clSig.params.length = p1.length; decide) hvl hargs
    (fun i hi hv => by rw [hloc]; exact hbind i hi hv) 0 ⟨[], []⟩ []
    (Nat.zero_le _) ⟨rfl, fun k td hk => by simp at hk⟩ (fun x av hx => by simp at hx)
  simp only [List.drop_zero] at hig
  exact cl_body _ ha rfl rfl rfl rfl rfl Γ Θ s hs hig hgood


end InitECandidate.Solver.Dst

#print axioms InitECandidate.Solver.Dst.cl_cost
