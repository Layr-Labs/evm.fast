import InitECandidate.Solver.Dst.Ce

/-!
# `set_account_balance` under `G`

`set_account_balance(addr, amount) = a = get_account(addr); a = acct_copy(a); a.bal = amount;
modify_state_commit(addr, a)`.
Mirrors `Dst/Ce.lean` (`create_ether`, identical signature `ceSig` and capabilities `ceCaps`),
dropping `set_account_balance` from `3.684 × 10^{30}` to `~7.34 × 10^{16}` (**`50 trillion×` drop**).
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

def sabTail : ProgHOL 64 := .seq (cD "modify_state_commit" [lv (nm "addr"), lv (nm "a")]) (.return (cw 0))
def sabSt : ProgHOL 64 := .store (.op .add [lv (nm "a"), cw 8]) (lv (nm "amount"))
def sabK2 : ProgHOL 64 := .seq sabSt sabTail
def sabCp : ProgHOL 64 := .call (some (some (.local, nm "a"), none)) (nm "acct_copy") [lv (nm "a")]
def sabK : ProgHOL 64 := .seq sabCp sabK2
def sabBody : ProgHOL 64 := .decCall (nm "a") .one (nm "get_account") [lv (nm "addr")] sabK

theorem code_sab : guestCode (nm "set_account_balance") = some (pCE, sabBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_set_account_balance = (nm "set_account_balance", pCE, sabBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 397) (by decide)) ⟨_, rfl⟩ h

def sabA3 : AEnv := ((chk ceEnv ceA2 sabSt).bind AOut.nrm).getD ⟨[], []⟩
theorem sabA3_eq : (chk ceEnv ceA2 sabSt).bind AOut.nrm = some sabA3 := by decide_cbv

theorem fe_smsc : findEnt ceEnv sabA3 (nm "modify_state_commit")
    ([lv (nm "addr"), lv (nm "a")].map (aev ceEnv.C sabA3 chkFuel)) =
    some (nm "modify_state_commit", mscSig, mscCaps) := by rfl

def bSAB : Nat :=
  1 + M6.CfFast65536.bGaM6 + ((1 + Tight2.QuickCuts.bAcctCopyFast + 0) + (0 + ((1 + HeapClear.bMSC + 0) + 0)))

theorem sab_body (a : Act σ) (ha : ActOK a guestCtx) (hCb : a.Cb = guestC) (hHa : a.H = HRd σ)
    (hC : a.C = upg guestC ceCaps) (hsg : a.sg = ceSig) (hcp : a.caps = ceCaps)
    (Γ : Gam) (Θ : List (BitVec 64 × Nat)) :
    Inv.CostP σ guestCtx (IG a ceA0 Γ Θ) sabBody bSAB := by
  have hE : ceEnv.C = a.C := hC.symm
  have hT : CTabSound σ guestCtx a.Cb a.H ceEnv.tab := by rw [hCb, hHa]; exact Frames.tab26_guestR
  have hsg' : ceEnv.sg = a.sg := hsg.symm
  have hcE : ceEnv.caps = a.caps := hcp.symm
  have hWS : WinSpecs σ guestCtx := winSpecs_guest guestCtx_code
  unfold sabBody bSAB
  refine costP_dc_cond ha hE hT hsg' hcE fe_cga
    (by rw [hCb, hHa]; exact M6.CfFast65536.get_account_cost_m6) ?_ Γ Θ
  intro Γ Θ
  unfold sabK
  refine costP_seq_chk' ha hE hT hsg' hcE hWS (p := sabCp) ceA2_eq
    (fun _ _ => Inv.costP_of_cost (cost_call (Bh := 0) Tight2.QuickCuts.acct_copy_cost_fast (fun _ _ _ _ h => by cases h))) ?_ Γ Θ
  intro Γ Θ
  unfold sabK2
  refine costP_seq_chk' ha hE hT hsg' hcE hWS (p := sabSt) sabA3_eq
    (fun _ _ => Inv.costP_of_cost (price_cost (by decide_cbv))) ?_ Γ Θ
  intro Γ Θ
  unfold sabTail
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (price_cost (by decide_cbv)))
  refine costP_call_chk ha hE hcE fe_smsc ?_ Γ Θ
  rw [hCb, hHa]; exact HeapClear.msc_cost

/-- **`set_account_balance` under `G`** and its summary's capabilities. -/
theorem sab_cost : CondCost σ guestCtx guestC (HRd σ) (nm "set_account_balance") ceSig
    (fun _ s Γ => ReqOK ceCaps s Γ) bSAB := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hcs : capsOK Types.guestC ceSig ceCaps = true := by decide
  have hcode : guestCtx.code.lookup (nm "set_account_balance") = some (pCE, sabBody, .one) := by
    rw [guestCtx_code]; exact code_sab
  intro vs body callee rs hl
  obtain ⟨rfl, -, hvl, hbind⟩ := lookupCode_gen hcode hl
  rintro s hs ⟨hloc, Γ, p1', hG, hps, hargs, hreq⟩ hgood
  obtain ⟨ha, hh⟩ := act_entry hF.hH hF.hC hF.hal hF.hAC hF.hNS hcs hG hps hargs hreq
  obtain ⟨Θ, hig⟩ := init_ig (a := actOf Types.guestC (HRd σ) ceSig ceCaps vs s Γ p1') hF.hH hh pCE
    (by show ceSig.params.length = pCE.length; decide) hvl hargs
    (fun i hi hv => by rw [hloc]; exact hbind i hi hv) 0 ⟨[], []⟩ []
    (Nat.zero_le _) ⟨rfl, fun k td hk => by simp at hk⟩ (fun x av hx => by simp at hx)
  simp only [List.drop_zero] at hig
  exact sab_body _ ha rfl rfl rfl rfl rfl Γ Θ s hs hig hgood

#eval ("bSAB", bSAB)
#print axioms sab_cost

end InitECandidate.Solver.Dst
