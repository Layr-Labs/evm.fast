import InitECandidate.Solver.Dst.Ds
import InitECandidate.Solver.Tight2.QuickCuts
import InitECandidate.Solver.Dst.Kit
import InitECandidate.Solver.Dst.MCode
import InitECandidate.Solver.M6.GetAcctG2

/-!
# `destroy_account` and `modify_state_commit` under `G`

`destroy_account(addr) = destroy_storage(addr); set_account(addr, ACCT_NONE)` needs `G` only at entry.
`modify_state_commit(addr, a) = set_account(addr, a); if acct_is_empty(a) { destroy_account(addr) }` needs `G`
after `set_account`, which the memory-safety checker gives (`modify_state_commit`'s own capability summary
environment, `ShardsJL.tab26`).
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

open AcceptedCostOverrideRules in
def costsM : TblState :=
  ([(nm "acct_copy", 9663676433), (nm "get_account", 617135823335240190965227),
    (nm "acct_is_empty", 9663676431), (nm "set_account", 234075717923)], [], [])

open AcceptedCostOverrideRules in
theorem costsM_sound : StateSound σ guestCtx costsM :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty
    (InitECandidate.Solver.Walk.hFind23_cost (f := nm "set_account") (B := 234075717923) (by decide_cbv)))
    (InitECandidate.Solver.Walk.hFind23_cost (f := nm "acct_is_empty") (B := 9663676431) (by decide_cbv)))
    (InitECandidate.Solver.Walk.hFind23_cost (f := nm "get_account") (B := 617135823335240190965227)
      (by decide_cbv)))
    (InitECandidate.Solver.Walk.hFind23_cost (f := nm "acct_copy") (B := 9663676433) (by decide_cbv))

theorem price_cost {p : ProgHOL 64} {B : Nat} (h : CompactCostReplay.price costsM p = some B) :
    Cost σ guestCtx p B := CompactCostReplay.program_cost costsM_sound h

theorem argsOK_any1' {C : Cfg} {Γ : Gam} {p : Ptrs} {v : ValueHOL 64} : ArgsOK C Γ p [.any] [v] := by
  refine ⟨rfl, fun i pt v' hp hv => ?_⟩
  rcases i with _ | i
  · simp at hp; subst hp; trivial
  · simp at hp

def daSig : Sig := ⟨[(.buf 20)], [], [nm "journal_n"], true⟩
def daCaps : List Cap := [⟨nm "sk_buf", 24, [], false⟩, ⟨nm "*", 10, [], true⟩, ⟨nm "*", 14, [], true⟩, ⟨nm "*", 11, [], true⟩, ⟨nm "*", 12, [], true⟩, ⟨nm "*", 42, [], true⟩, ⟨nm "*", 43, [], true⟩, ⟨nm "*", 44, [], true⟩, ⟨nm "*", 45, [], true⟩, ⟨nm "*", 55, [], true⟩, ⟨nm "*", 65, [], true⟩, ⟨nm "*", 66, [], true⟩, ⟨nm "*", 67, [], true⟩, ⟨nm "*", 68, [], true⟩, ⟨nm "*", 69, [], true⟩, ⟨nm "*", 70, [], true⟩, ⟨nm "*", 71, [], true⟩, ⟨nm "journal", 9, [], true⟩]
def daEnv : CEnv := ⟨upg guestC daCaps, ShardsJL.tab26, daSig, daCaps⟩
def daA0 : AEnv := initEnv p1 daSig.params 0 ⟨[], []⟩
def daS1 : ProgHOL 64 := cD "destroy_storage" [lv (nm "addr")]
def daA1 : AEnv := ((chk daEnv daA0 daS1).bind AOut.nrm).getD ⟨[], []⟩
theorem daA1_eq : (chk daEnv daA0 daS1).bind AOut.nrm = some daA1 := by decide_cbv
def dsSigTab : Sig := ⟨[.any], [], [nm "journal_n"], true⟩
def dsCapsTab : List Cap := [⟨nm "sk_buf", 24, [], false⟩, ⟨nm "*", 10, [], true⟩, ⟨nm "*", 14, [], true⟩, ⟨nm "*", 11, [], true⟩, ⟨nm "*", 12, [], true⟩, ⟨nm "*", 42, [], true⟩, ⟨nm "*", 43, [], true⟩, ⟨nm "*", 44, [], true⟩, ⟨nm "*", 45, [], true⟩, ⟨nm "*", 55, [], true⟩, ⟨nm "*", 65, [], true⟩, ⟨nm "*", 66, [], true⟩, ⟨nm "*", 67, [], true⟩, ⟨nm "*", 68, [], true⟩, ⟨nm "*", 69, [], true⟩, ⟨nm "*", 70, [], true⟩, ⟨nm "*", 71, [], true⟩, ⟨nm "journal", 9, [], true⟩]
theorem da_fe_ds : findEnt daEnv daA0 (nm "destroy_storage") ([lv (nm "addr")].map (aev daEnv.C daA0 chkFuel)) =
    some (nm "destroy_storage", dsSigTab, dsCapsTab) := by decide_cbv
def saCapsTab : List Cap := [⟨nm "journal", 9, [], true⟩, ⟨nm "*", 10, [], true⟩, ⟨nm "*", 14, [], true⟩, ⟨nm "*", 11, [], true⟩, ⟨nm "*", 42, [], true⟩, ⟨nm "*", 43, [], true⟩, ⟨nm "*", 44, [], true⟩, ⟨nm "*", 45, [], true⟩, ⟨nm "*", 55, [], true⟩, ⟨nm "*", 65, [], true⟩, ⟨nm "*", 66, [], true⟩, ⟨nm "*", 67, [], true⟩, ⟨nm "*", 68, [], true⟩, ⟨nm "*", 69, [], true⟩, ⟨nm "*", 70, [], true⟩, ⟨nm "*", 71, [], true⟩]
theorem da_fe_sa : findEnt daEnv daA1 (nm "set_account") ([lv (nm "addr"), cw 1].map (aev daEnv.C daA1 chkFuel)) =
    some (nm "set_account", M6.GetAcctG2.setAcctSig, saCapsTab) := by decide_cbv

theorem reqOK_jCaps_of_jr {cs : List Cap} {th : Nat} (hmem : HtabEntries.capJw ∈ cs)
    {s : State σ} {Γ : Gam} (h : ReqOK cs s Γ) : ReqOK (HtabEntries.jCaps th) s Γ := by
  intro c hc hne
  simp only [HtabEntries.jCaps, HtabEntries.capsHT, List.mem_cons, List.not_mem_nil, or_false] at hc
  rcases hc with rfl | rfl | rfl
  · exact h HtabEntries.capJw hmem hne
  · exact absurd rfl hne
  · exact absurd rfl hne

def bDA : Nat := (1 + bDSJ + 0) + ((1 + M6.GetAcctG2.bSetAcctG + 0) + 0)

theorem da_body (a : Act σ) (ha : ActOK a guestCtx) (hCb : a.Cb = guestC) (hHa : a.H = HRd σ)
    (hC : a.C = upg guestC daCaps) (hsg : a.sg = daSig) (hcp : a.caps = daCaps)
    (Γ : Gam) (Θ : List (BitVec 64 × Nat)) :
    Inv.CostP σ guestCtx (IG a daA0 Γ Θ) daBody bDA := by
  have hE : daEnv.C = a.C := hC.symm
  have hT : CTabSound σ guestCtx a.Cb a.H daEnv.tab := by rw [hCb, hHa]; exact Frames.tab26_guestR
  have hsg' : daEnv.sg = a.sg := hsg.symm
  have hcE : daEnv.caps = a.caps := hcp.symm
  have hWS : WinSpecs σ guestCtx := winSpecs_guest guestCtx_code
  unfold daBody bDA
  refine costP_seq_chk' ha hE hT hsg' hcE hWS (p := daS1) daA1_eq
    (fun Γ Θ => costP_call_chk ha hE hcE da_fe_ds (by
      rw [hCb, hHa]
      exact ds_cost_J dsSigTab _ (fun _ _ _ h => reqOK_jCaps_of_jr (by decide) h)) Γ Θ) ?_ Γ Θ
  intro Γ Θ
  unfold daTail
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (price_cost (by decide_cbv)))
  refine costP_call_chk ha hE hcE da_fe_sa ?_ Γ Θ
  rw [hCb, hHa]
  exact fun vs body callee rs hl => (M6.GetAcctG2.set_account_cost_G (σ := σ) vs body callee rs hl).pre
    fun s _ ⟨hloc, Γ, p, hG, hp, ha, hpre⟩ => ⟨hloc, Γ, p, hG, hp, ha, reqOK_jCaps_of_jr (by decide) hpre⟩

/-- **`destroy_account` under `G`** and its summary's capabilities. -/
theorem da_cost : CondCost σ guestCtx guestC (HRd σ) (nm "destroy_account") daSig
    (fun _ s Γ => ReqOK daCaps s Γ) bDA := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hcs : capsOK Types.guestC daSig daCaps = true := by decide
  have hcode : guestCtx.code.lookup (nm "destroy_account") = some (p1, daBody, .one) := by
    rw [guestCtx_code]; exact code_da
  intro vs body callee rs hl
  obtain ⟨rfl, -, hvl, hbind⟩ := lookupCode_gen hcode hl
  rintro s hs ⟨hloc, Γ, p1', hG, hps, hargs, hreq⟩ hgood
  obtain ⟨ha, hh⟩ := act_entry hF.hH hF.hC hF.hal hF.hAC hF.hNS hcs hG hps hargs hreq
  obtain ⟨Θ, hig⟩ := init_ig (a := actOf Types.guestC (HRd σ) daSig daCaps vs s Γ p1') hF.hH hh p1
    (by show daSig.params.length = p1.length; decide) hvl hargs
    (fun i hi hv => by rw [hloc]; exact hbind i hi hv) 0 ⟨[], []⟩ []
    (Nat.zero_le _) ⟨rfl, fun k td hk => by simp at hk⟩ (fun x av hx => by simp at hx)
  simp only [List.drop_zero] at hig
  exact da_body _ ha rfl rfl rfl rfl rfl Γ Θ s hs hig hgood

def mscSig : Sig := ⟨[(.buf 20), .any], [], [nm "journal_n"], true⟩

def mscCaps : List Cap := [⟨nm "journal", 9, [], true⟩, ⟨nm "*", 10, [], true⟩, ⟨nm "*", 14, [], true⟩, ⟨nm "*", 11, [], true⟩, ⟨nm "*", 42, [], true⟩, ⟨nm "*", 43, [], true⟩, ⟨nm "*", 44, [], true⟩, ⟨nm "*", 45, [], true⟩, ⟨nm "*", 55, [], true⟩, ⟨nm "*", 65, [], true⟩, ⟨nm "*", 66, [], true⟩, ⟨nm "*", 67, [], true⟩, ⟨nm "*", 68, [], true⟩, ⟨nm "*", 69, [], true⟩, ⟨nm "*", 70, [], true⟩, ⟨nm "*", 71, [], true⟩, ⟨nm "sk_buf", 24, [], false⟩, ⟨nm "*", 12, [], true⟩]

def mscEnv : CEnv := ⟨upg guestC mscCaps, ShardsJL.tab26, mscSig, mscCaps⟩

def mA0 : AEnv := initEnv p2 mscSig.params 0 ⟨[], []⟩

def mS1 : ProgHOL 64 := cD "set_account" [lv (nm "addr"), lv (nm "a")]

theorem fe_sa : findEnt mscEnv mA0 (nm "set_account") ([lv (nm "addr"), lv (nm "a")].map (aev mscEnv.C mA0 chkFuel)) =
    some (nm "set_account", M6.GetAcctG2.setAcctSig, saCapsTab) := by decide_cbv

def mA1 : AEnv := ((chk mscEnv mA0 mS1).bind AOut.nrm).getD ⟨[], []⟩

theorem mA1_eq : (chk mscEnv mA0 mS1).bind AOut.nrm = some mA1 := by decide_cbv

def mAvs : List AV := [lv (nm "a")].map (aev mscEnv.C mA1 chkFuel)

def sgAIE : Sig := (findSig mscEnv mA1 (nm "acct_is_empty") mAvs).getD mscSig

theorem some_getD {α : Type} {o : Option α} {d : α} (h : o.isSome = true) : o = some (o.getD d) := by
  cases o with
  | none => cases h
  | some x => rfl

theorem fs_aie : findSig mscEnv mA1 (nm "acct_is_empty") mAvs = some sgAIE :=
  some_getD (by decide_cbv)

def mA2 : AEnv := bindRes mA1 mAvs sgAIE .one (nm "e")

theorem fe_da : findEnt mscEnv mA2 (nm "destroy_account") ([lv (nm "addr")].map (aev mscEnv.C mA2 chkFuel)) =
    some (nm "destroy_account", daSig, daCaps) := by
  decide_cbv

def bMSC : Nat := (1 + M6.GetAcctG2.bSetAcctG + 0) + (1 + Tight2.QuickCuts.bAcctIsEmptyFast + (max (1 + bDA + 0) 0 + 0))

theorem msc_body (a : Act σ) (ha : ActOK a guestCtx) (hCb : a.Cb = guestC) (hHa : a.H = HRd σ)
    (hC : a.C = upg guestC mscCaps) (hsg : a.sg = mscSig) (hcp : a.caps = mscCaps)
    (Γ : Gam) (Θ : List (BitVec 64 × Nat)) :
    Inv.CostP σ guestCtx (IG a mA0 Γ Θ) mscBody bMSC := by
  have hE : mscEnv.C = a.C := hC.symm
  have hT : CTabSound σ guestCtx a.Cb a.H mscEnv.tab := by rw [hCb, hHa]; exact Frames.tab26_guestR
  have hsg' : mscEnv.sg = a.sg := hsg.symm
  have hcE : mscEnv.caps = a.caps := hcp.symm
  have hWS : WinSpecs σ guestCtx := winSpecs_guest guestCtx_code
  unfold mscBody bMSC
  refine costP_seq_chk' ha hE hT hsg' hcE hWS (p := mS1) mA1_eq
    (fun Γ Θ => costP_call_chk ha hE hcE fe_sa (by
      rw [hCb, hHa]
      exact fun vs body callee rs hl => (M6.GetAcctG2.set_account_cost_G (σ := σ) vs body callee rs hl).pre
        fun s _ ⟨hloc, Γ, p, hG, hp, ha, hpre⟩ => ⟨hloc, Γ, p, hG, hp, ha, reqOK_jCaps_of_jr (by decide) hpre⟩) Γ Θ) ?_ Γ Θ
  intro Γ Θ
  unfold mscE
  refine costP_dc_chk ha hE hT hsg' hcE fs_aie Tight2.QuickCuts.acct_is_empty_cost_fast ?_ Γ Θ
  intro Γ Θ
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (price_cost (by decide_cbv)))
  unfold mscIte
  refine Inv.costP_ite ((costP_call_chk ha hE hcE fe_da (by rw [hCb, hHa]; exact da_cost) Γ Θ).pre (fun s _ h => h.1))
    ((Inv.costP_of_cost (price_cost (by decide_cbv))).pre (fun s _ h => h.1))

/-- **`modify_state_commit` under `G`** and its summary's capabilities. -/
theorem msc_cost : CondCost σ guestCtx guestC (HRd σ) (nm "modify_state_commit") mscSig
    (fun _ s Γ => ReqOK mscCaps s Γ) bMSC := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hcs : capsOK Types.guestC mscSig mscCaps = true := by decide
  have hcode : guestCtx.code.lookup (nm "modify_state_commit") = some (p2, mscBody, .one) := by
    rw [guestCtx_code]; exact code_msc
  intro vs body callee rs hl
  obtain ⟨rfl, -, hvl, hbind⟩ := lookupCode_gen hcode hl
  rintro s hs ⟨hloc, Γ, p1, hG, hps, hargs, hreq⟩ hgood
  obtain ⟨ha, hh⟩ := act_entry hF.hH hF.hC hF.hal hF.hAC hF.hNS hcs hG hps hargs hreq
  obtain ⟨Θ, hig⟩ := init_ig (a := actOf Types.guestC (HRd σ) mscSig mscCaps vs s Γ p1) hF.hH hh p2
    (by show mscSig.params.length = p2.length; decide) hvl hargs
    (fun i hi hv => by rw [hloc]; exact hbind i hi hv) 0 ⟨[], []⟩ []
    (Nat.zero_le _) ⟨rfl, fun k td hk => by simp at hk⟩ (fun x av hx => by simp at hx)
  simp only [List.drop_zero] at hig
  exact msc_body _ ha rfl rfl rfl rfl rfl Γ Θ s hs hig hgood

end InitECandidate.Solver.Dst

#print axioms InitECandidate.Solver.Dst.da_cost
#print axioms InitECandidate.Solver.Dst.msc_cost
