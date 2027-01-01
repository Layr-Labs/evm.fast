import InitECandidate.Solver.M6.CfFast65536
import InitECandidate.Solver.Dst.Msc
import InitECandidate.Solver.MemSafe.Frames.SCGuestJL
import InitECandidate.Solver.M6.GetAcctG

/-!
# `create_ether` under `G`

`create_ether(addr, amount) = a = get_account(addr); a = acct_copy(a); nb = u256_add(a.bal, amount);
a.bal = nb; modify_state_commit(addr, a)`.
The memory-safety checker (`ShardsJL.tab26`, the summary environment of `create_ether`) gives the
invariant at the `modify_state_commit` call, which is then priced under `G` (`HeapClear.msc_cost`).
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

def sh4Ce : ShapeHOL := .comb [.one, .one, .one, .one]
def pCE : List (MlS × ShapeHOL) := [(nm "addr", .one), (nm "amount", sh4Ce)]

def ceTail : ProgHOL 64 := .seq (cD "modify_state_commit" [lv (nm "addr"), lv (nm "a")]) (.return (cw 0))
def ceSt : ProgHOL 64 := .store (.op .add [lv (nm "a"), cw 8]) (lv (nm "nb"))
def ceK2 : ProgHOL 64 := .seq ceSt ceTail
def ceAdd : ProgHOL 64 :=
  .decCall (nm "nb") sh4Ce (nm "u256_add") [.load sh4Ce (.op .add [lv (nm "a"), cw 8]), lv (nm "amount")] ceK2
def ceCp : ProgHOL 64 := .call (some (some (.local, nm "a"), none)) (nm "acct_copy") [lv (nm "a")]
def ceK : ProgHOL 64 := .seq ceCp ceAdd
def ceBody : ProgHOL 64 := .decCall (nm "a") .one (nm "get_account") [lv (nm "addr")] ceK

theorem code_ce : guestCode (nm "create_ether") = some (pCE, ceBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_create_ether = (nm "create_ether", pCE, ceBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 396) (by decide)) ⟨_, rfl⟩ h

def ceSig : Sig := ⟨[(.buf 20), .any], [], [nm "journal_n"], true⟩

def ceCaps : List Cap :=
  [⟨nm "*", 10, [], true⟩, ⟨nm "*", 14, [], true⟩, ⟨nm "*", 11, [], true⟩, ⟨nm "*", 12, [], true⟩,
   ⟨nm "*", 42, [], true⟩, ⟨nm "*", 43, [], true⟩, ⟨nm "*", 44, [], true⟩, ⟨nm "*", 45, [], true⟩,
   ⟨nm "*", 55, [], true⟩, ⟨nm "*", 65, [], true⟩, ⟨nm "*", 66, [], true⟩, ⟨nm "*", 67, [], true⟩,
   ⟨nm "*", 68, [], true⟩, ⟨nm "*", 69, [], true⟩, ⟨nm "*", 70, [], true⟩, ⟨nm "*", 71, [], true⟩,
   ⟨nm "journal", 9, [], true⟩, ⟨nm "sk_buf", 24, [], false⟩]

def ceEnv : CEnv := ⟨upg guestC ceCaps, ShardsJL.tab26, ceSig, ceCaps⟩

def ceA0 : AEnv := initEnv pCE ceSig.params 0 ⟨[], []⟩

def ceAvs0 : List AV := [lv (nm "addr")].map (aev ceEnv.C ceA0 chkFuel)
def sgCGA : Sig := M6.GetAcctG.gaSig
theorem fe_cga : findEnt ceEnv ceA0 (nm "get_account") ceAvs0 =
    some (nm "get_account", M6.GetAcctG.gaSig, M6.GetAcctG.gaCaps) := by decide_cbv
def ceA1 : AEnv := bindRes ceA0 ceAvs0 sgCGA .one (nm "a")

def ceA2 : AEnv := ((chk ceEnv ceA1 ceCp).bind AOut.nrm).getD ⟨[], []⟩
theorem ceA2_eq : (chk ceEnv ceA1 ceCp).bind AOut.nrm = some ceA2 := by decide_cbv

def ceAvs2 : List AV := [.load sh4Ce (.op .add [lv (nm "a"), cw 8]), lv (nm "amount")].map (aev ceEnv.C ceA2 chkFuel)
def sgCAdd : Sig := (findSig ceEnv ceA2 (nm "u256_add") ceAvs2).getD ceSig
theorem fs_cadd : findSig ceEnv ceA2 (nm "u256_add") ceAvs2 = some sgCAdd := some_getD (by decide_cbv)
def ceA3 : AEnv := bindRes ceA2 ceAvs2 sgCAdd sh4Ce (nm "nb")

def ceA4 : AEnv := ((chk ceEnv ceA3 ceSt).bind AOut.nrm).getD ⟨[], []⟩
theorem ceA4_eq : (chk ceEnv ceA3 ceSt).bind AOut.nrm = some ceA4 := by decide_cbv

theorem fe_cmsc : findEnt ceEnv ceA4 (nm "modify_state_commit")
    ([lv (nm "addr"), lv (nm "a")].map (aev ceEnv.C ceA4 chkFuel)) =
    some (nm "modify_state_commit", mscSig, mscCaps) := by rfl

def bCE : Nat :=
  1 + M6.CfFast65536.bGaM6 + ((1 + Tight2.QuickCuts.bAcctCopyFast + 0) + (1 + 0 + (0 + ((1 + HeapClear.bMSC + 0) + 0))))

theorem ce_body (a : Act σ) (ha : ActOK a guestCtx) (hCb : a.Cb = guestC) (hHa : a.H = HRd σ)
    (hC : a.C = upg guestC ceCaps) (hsg : a.sg = ceSig) (hcp : a.caps = ceCaps)
    (Γ : Gam) (Θ : List (BitVec 64 × Nat)) :
    Inv.CostP σ guestCtx (IG a ceA0 Γ Θ) ceBody bCE := by
  have hE : ceEnv.C = a.C := hC.symm
  have hT : CTabSound σ guestCtx a.Cb a.H ceEnv.tab := by rw [hCb, hHa]; exact Frames.tab26_guestR
  have hsg' : ceEnv.sg = a.sg := hsg.symm
  have hcE : ceEnv.caps = a.caps := hcp.symm
  have hWS : WinSpecs σ guestCtx := winSpecs_guest guestCtx_code
  unfold ceBody bCE
  refine costP_dc_cond ha hE hT hsg' hcE fe_cga
    (by rw [hCb, hHa]; exact M6.CfFast65536.get_account_cost_m6) ?_ Γ Θ
  intro Γ Θ
  unfold ceK
  refine costP_seq_chk' ha hE hT hsg' hcE hWS (p := ceCp) ceA2_eq
    (fun _ _ => Inv.costP_of_cost (cost_call (Bh := 0) Tight2.QuickCuts.acct_copy_cost_fast (fun _ _ _ _ h => by cases h))) ?_ Γ Θ
  intro Γ Θ
  unfold ceAdd
  refine costP_dc_chk ha hE hT hsg' hcE fs_cadd
    (InitECandidate.Solver.Walk.hFind23_cost (f := nm "u256_add") (B := 0) (by decide_cbv)) ?_ Γ Θ
  intro Γ Θ
  unfold ceK2
  refine costP_seq_chk' ha hE hT hsg' hcE hWS (p := ceSt) ceA4_eq
    (fun _ _ => Inv.costP_of_cost (price_cost (by decide_cbv))) ?_ Γ Θ
  intro Γ Θ
  unfold ceTail
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (price_cost (by decide_cbv)))
  refine costP_call_chk ha hE hcE fe_cmsc ?_ Γ Θ
  rw [hCb, hHa]; exact HeapClear.msc_cost

/-- **`create_ether` under `G`** and its summary's capabilities. -/
theorem ce_cost : CondCost σ guestCtx guestC (HRd σ) (nm "create_ether") ceSig
    (fun _ s Γ => ReqOK ceCaps s Γ) bCE := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hcs : capsOK Types.guestC ceSig ceCaps = true := by decide
  have hcode : guestCtx.code.lookup (nm "create_ether") = some (pCE, ceBody, .one) := by
    rw [guestCtx_code]; exact code_ce
  intro vs body callee rs hl
  obtain ⟨rfl, -, hvl, hbind⟩ := lookupCode_gen hcode hl
  rintro s hs ⟨hloc, Γ, p1', hG, hps, hargs, hreq⟩ hgood
  obtain ⟨ha, hh⟩ := act_entry hF.hH hF.hC hF.hal hF.hAC hF.hNS hcs hG hps hargs hreq
  obtain ⟨Θ, hig⟩ := init_ig (a := actOf Types.guestC (HRd σ) ceSig ceCaps vs s Γ p1') hF.hH hh pCE
    (by show ceSig.params.length = pCE.length; decide) hvl hargs
    (fun i hi hv => by rw [hloc]; exact hbind i hi hv) 0 ⟨[], []⟩ []
    (Nat.zero_le _) ⟨rfl, fun k td hk => by simp at hk⟩ (fun x av hx => by simp at hx)
  simp only [List.drop_zero] at hig
  exact ce_body _ ha rfl rfl rfl rfl rfl Γ Θ s hs hig hgood

#eval ("bCE", bCE)
#print axioms ce_cost

end InitECandidate.Solver.Dst
