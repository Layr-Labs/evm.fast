import InitECandidate.Solver.Dst.MeDefs
import InitECandidate.Solver.Walk.H23A
import InitECandidate.Solver.MemSafe.Stor3.Sd

/-!
# `move_ether` under `G`

The memory-safety checker (`ShardsJL.tab26`, `move_ether`'s summary environment) gives the invariant
at both `modify_state_commit` calls, which are then priced under `G` (`msc_cost`).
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

abbrev meSg : Sig := Stor3.meSg
abbrev meCaps : List Cap := Stor3.meCaps

def meEnv : CEnv := ⟨upg guestC meCaps, ShardsJL.tab26, meSg, meCaps⟩

def eA0 : AEnv := initEnv pME meSg.params 0 ⟨[], []⟩
def eAv0 : List AV := [lv (nm "sender")].map (aev meEnv.C eA0 chkFuel)
def sgEGA : Sig := (findSig meEnv eA0 (nm "get_account") eAv0).getD meSg
theorem fs_ega : findSig meEnv eA0 (nm "get_account") eAv0 = some sgEGA := some_getD (by decide_cbv)
def eA1 : AEnv := bindRes eA0 eAv0 sgEGA .one (nm "s")

def eAv1 : List AV := [ld8 "s", lv (nm "amount")].map (aev meEnv.C eA1 chkFuel)
def sgELT : Sig := (findSig meEnv eA1 (nm "u256_lt") eAv1).getD meSg
theorem fs_elt : findSig meEnv eA1 (nm "u256_lt") eAv1 = some sgELT := some_getD (by decide_cbv)
def eA2 : AEnv := bindRes eA1 eAv1 sgELT .one (nm "lt")

def eA3 : AEnv := ((chk meEnv eA2 meIte).bind AOut.nrm).getD ⟨[], []⟩
theorem eA3_eq : (chk meEnv eA2 meIte).bind AOut.nrm = some eA3 := by decide_cbv
def eA4 : AEnv := ((chk meEnv eA3 meCp1).bind AOut.nrm).getD ⟨[], []⟩
theorem eA4_eq : (chk meEnv eA3 meCp1).bind AOut.nrm = some eA4 := by decide_cbv

def eAv4 : List AV := [ld8 "s", lv (nm "amount")].map (aev meEnv.C eA4 chkFuel)
def sgESB : Sig := (findSig meEnv eA4 (nm "u256_sub") eAv4).getD meSg
theorem fs_esb : findSig meEnv eA4 (nm "u256_sub") eAv4 = some sgESB := some_getD (by decide_cbv)
def eA5 : AEnv := bindRes eA4 eAv4 sgESB sh4 (nm "nb")

def eA6 : AEnv := ((chk meEnv eA5 meSt1).bind AOut.nrm).getD ⟨[], []⟩
theorem eA6_eq : (chk meEnv eA5 meSt1).bind AOut.nrm = some eA6 := by decide_cbv

theorem fe_m1 : findEnt meEnv eA6 (nm "modify_state_commit")
    ([lv (nm "sender"), lv (nm "s")].map (aev meEnv.C eA6 chkFuel)) =
    some (nm "modify_state_commit", mscSig, mscCaps) := by decide_cbv
def eA7 : AEnv := ((chk meEnv eA6 meM1).bind AOut.nrm).getD ⟨[], []⟩
theorem eA7_eq : (chk meEnv eA6 meM1).bind AOut.nrm = some eA7 := by decide_cbv

def eAv7 : List AV := [lv (nm "recipient")].map (aev meEnv.C eA7 chkFuel)
def sgEGR : Sig := (findSig meEnv eA7 (nm "get_account") eAv7).getD meSg
theorem fs_egr : findSig meEnv eA7 (nm "get_account") eAv7 = some sgEGR := some_getD (by decide_cbv)
def eA8 : AEnv := bindRes eA7 eAv7 sgEGR .one (nm "r")

def eA9 : AEnv := ((chk meEnv eA8 meCp2).bind AOut.nrm).getD ⟨[], []⟩
theorem eA9_eq : (chk meEnv eA8 meCp2).bind AOut.nrm = some eA9 := by decide_cbv
def eA10 : AEnv := ((chk meEnv eA9 meAdd).bind AOut.nrm).getD ⟨[], []⟩
theorem eA10_eq : (chk meEnv eA9 meAdd).bind AOut.nrm = some eA10 := by decide_cbv
def eA11 : AEnv := ((chk meEnv eA10 meSt2).bind AOut.nrm).getD ⟨[], []⟩
theorem eA11_eq : (chk meEnv eA10 meSt2).bind AOut.nrm = some eA11 := by decide_cbv

theorem fe_m2 : findEnt meEnv eA11 (nm "modify_state_commit")
    ([lv (nm "recipient"), lv (nm "r")].map (aev meEnv.C eA11 chkFuel)) =
    some (nm "modify_state_commit", mscSig, mscCaps) := by decide_cbv

def bGA : Nat := 617135823335240190965227

def bME : Nat :=
  1 + bGA + (1 + 0 + (0 + (9663676434 + (1 + 0 + (0 + ((1 + bMSC + 0) +
    (1 + bGA + (9663676434 + (1 + (0 + ((1 + bMSC + 0) + 0)))))))))))

theorem me_body (a : Act σ) (ha : ActOK a guestCtx) (hCb : a.Cb = guestC) (hHa : a.H = HRd σ)
    (hC : a.C = upg guestC meCaps) (hsg : a.sg = meSg) (hcp : a.caps = meCaps)
    (Γ : Gam) (Θ : List (BitVec 64 × Nat)) :
    Inv.CostP σ guestCtx (IG a eA0 Γ Θ) meBody bME := by
  have hE : meEnv.C = a.C := hC.symm
  have hT : CTabSound σ guestCtx a.Cb a.H meEnv.tab := by rw [hCb, hHa]; exact Frames.tab26_guestR
  have hsg' : meEnv.sg = a.sg := hsg.symm
  have hcE : meEnv.caps = a.caps := hcp.symm
  have hWS : WinSpecs σ guestCtx := winSpecs_guest guestCtx_code
  have hmsc : CondCost σ guestCtx a.Cb a.H (nm "modify_state_commit") mscSig
      (fun _ s Γ => ReqOK mscCaps s Γ) bMSC := by rw [hCb, hHa]; exact msc_cost
  unfold meBody bME
  refine costP_dc_chk ha hE hT hsg' hcE fs_ega
    (InitECandidate.Solver.Walk.hFind23_cost (f := nm "get_account") (B := bGA) (by decide_cbv)) ?_ Γ Θ
  intro Γ Θ
  unfold meLt
  refine costP_dc_chk ha hE hT hsg' hcE fs_elt
    (InitECandidate.Solver.Walk.hFind23_cost (f := nm "u256_lt") (B := 0) (by decide_cbv)) ?_ Γ Θ
  intro Γ Θ
  unfold meK0
  refine costP_seq_chk' ha hE hT hsg' hcE hWS (p := meIte) eA3_eq
    (fun _ _ => Inv.costP_of_cost (price_cost (by decide_cbv))) ?_ Γ Θ
  intro Γ Θ
  refine costP_seq_chk' ha hE hT hsg' hcE hWS (p := meCp1) eA4_eq
    (fun _ _ => Inv.costP_of_cost (price_cost (by decide_cbv))) ?_ Γ Θ
  intro Γ Θ
  unfold meNb
  refine costP_dc_chk ha hE hT hsg' hcE fs_esb
    (InitECandidate.Solver.Walk.hFind23_cost (f := nm "u256_sub") (B := 0) (by decide_cbv)) ?_ Γ Θ
  intro Γ Θ
  unfold meK1
  refine costP_seq_chk' ha hE hT hsg' hcE hWS (p := meSt1) eA6_eq
    (fun _ _ => Inv.costP_of_cost (price_cost (by decide_cbv))) ?_ Γ Θ
  intro Γ Θ
  unfold meK2
  refine costP_seq_chk' ha hE hT hsg' hcE hWS (p := meM1) eA7_eq
    (fun Γ Θ => costP_call_chk ha hE hcE fe_m1 hmsc Γ Θ) ?_ Γ Θ
  intro Γ Θ
  refine costP_dc_chk ha hE hT hsg' hcE fs_egr
    (InitECandidate.Solver.Walk.hFind23_cost (f := nm "get_account") (B := bGA) (by decide_cbv)) ?_ Γ Θ
  intro Γ Θ
  unfold meR
  refine costP_seq_chk' ha hE hT hsg' hcE hWS (p := meCp2) eA9_eq
    (fun _ _ => Inv.costP_of_cost (price_cost (by decide_cbv))) ?_ Γ Θ
  intro Γ Θ
  refine costP_seq_chk' ha hE hT hsg' hcE hWS (p := meAdd) eA10_eq
    (fun _ _ => Inv.costP_of_cost (Walk.cost_guest_costAH23 (by decide_cbv))) ?_ Γ Θ
  intro Γ Θ
  refine costP_seq_chk' ha hE hT hsg' hcE hWS (p := meSt2) eA11_eq
    (fun _ _ => Inv.costP_of_cost (price_cost (by decide_cbv))) ?_ Γ Θ
  intro Γ Θ
  unfold meTl
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (price_cost (by decide_cbv)))
  exact costP_call_chk ha hE hcE fe_m2 hmsc Γ Θ

/-- **`move_ether` under `G`** and its summary's capabilities. -/
theorem me_cost : CondCost σ guestCtx guestC (HRd σ) (nm "move_ether") meSg
    (fun _ s Γ => ReqOK meCaps s Γ) bME := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hcs : capsOK Types.guestC meSg meCaps = true := by decide
  have hcode : guestCtx.code.lookup (nm "move_ether") = some (pME, meBody, .one) := by
    rw [guestCtx_code]; exact code_me
  intro vs body callee rs hl
  obtain ⟨rfl, -, hvl, hbind⟩ := lookupCode_gen hcode hl
  rintro s hs ⟨hloc, Γ, p1', hG, hps, hargs, hreq⟩ hgood
  obtain ⟨ha, hh⟩ := act_entry hF.hH hF.hC hF.hal hF.hAC hF.hNS hcs hG hps hargs hreq
  obtain ⟨Θ, hig⟩ := init_ig (a := actOf Types.guestC (HRd σ) meSg meCaps vs s Γ p1') hF.hH hh pME
    (by show meSg.params.length = pME.length; decide) hvl hargs
    (fun i hi hv => by rw [hloc]; exact hbind i hi hv) 0 ⟨[], []⟩ []
    (Nat.zero_le _) ⟨rfl, fun k td hk => by simp at hk⟩ (fun x av hx => by simp at hx)
  simp only [List.drop_zero] at hig
  exact me_body _ ha rfl rfl rfl rfl rfl Γ Θ s hs hig hgood

end InitECandidate.Solver.Dst

#print axioms InitECandidate.Solver.Dst.me_cost
