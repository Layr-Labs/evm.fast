import InitECandidate.Solver.Dst.Inc
import InitECandidate.Solver.MemSafe.Sc.Final
import InitECandidate.Solver.Walk.H23A
import InitECandidate.Solver.MemSafe.Frames.FinCost
import InitECandidate.Solver.Band3.GetAcctFast
import InitECandidate.Solver.Tight.KeccakFast

/-!
# `set_code` under `G`

`set_code`'s memory-safety proof (`Sc.top_sound`: the fold checker plus the hand `then` branch) gives the
activation invariant at `var a = get_account(addr)`; from there the checker threads it to the
`modify_state_commit` call, which is priced under `G` (`msc_cost`).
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
open InitECandidate.Solver.MemSafe.Sc

variable {σ : Type} {X : Ctx 64}

/-- A checked `decCall` of an unconditionally priced callee, keeping a local invariant `F` of the
    caller's locals that the binding of `x` preserves. -/
theorem costP_dcF {a : Act σ} (ha : ActOK a X) {E : CEnv} (hE : E.C = a.C)
    (hT : CTabSound σ X a.Cb a.H E.tab) (hsg : E.sg = a.sg) (hcE : E.caps = a.caps)
    {x : MlS} {sh : ShapeHOL} {f : MlS} {args : List (ExpHOL 64)} {k : ProgHOL 64} {A : AEnv}
    {sg : Sig} (hfs : findSig E A f (args.map (aev E.C A chkFuel)) = some sg) {Bf Bk : Nat}
    (hf : CalleeCost σ X f Bf) (F : MemSafe.WaveHelpers.LocalsH → Prop)
    (hF : ∀ (u : State σ) v, F u.locals → F (setVarHOLFinite x v u).locals)
    (hk : ∀ Γ Θ, Inv.CostP σ X
      (fun t => IG a (bindRes A (args.map (aev E.C A chkFuel)) sg sh x) Γ Θ t ∧ F t.locals) k Bk)
    (Γ : Gam) (Θ : List (BitVec 64 × Nat)) :
    Inv.CostP σ X (fun t => IG a A Γ Θ t ∧ F t.locals) (.decCall x sh f args k) (1 + Bf + Bk) := by
  obtain ⟨cs, hmem, -, -, -, hcs⟩ := findSig_spec hfs
  have hfS := summ_funSpec (hT f sg cs hmem)
  refine Band.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hf)
    (fun _ _ _ _ _ _ => trivial) hfS ?_
  intro s hs ⟨hig, hFs⟩ vs hvs callee v st hR hst hsh
  obtain ⟨p, hh, ht, hl⟩ := hig
  obtain ⟨Γ', q', hext, hh', ht', hm, hret⟩ :=
    call_core ha hE hsg hh ht hl hs hfs hvs hcs hcE hR (by simp [Good]) (by simp [Abortive])
  obtain ⟨hlen, hvok⟩ := evs_aev hh.1 hl (ns_of ha hs) _ vs hvs
  have hav := avs_vok (C := a.C) hlen hvok
  rw [← hE] at hav
  have hh2 := heap_congr (s := st) (t := { st with locals := s.locals }) ha.hH rfl rfl rfl rfl hh'
  obtain ⟨Θ1, -, hig1⟩ := bindRes_sound ha.hH hh2 ht' (locals_ext hext hl)
    (heap_ord hh) hh.2.2.1 hm (hret v rfl) hav hsh x
  refine (hk Γ' Θ1).pre ?_
  rintro t - rfl
  exact ⟨hig1, hF { st with locals := s.locals } v hFs⟩

theorem lenL_setU {x : MlS} (hx : x ≠ nm "code_len") (u : State σ) (v : ValueHOL 64)
    (h : LenL u.locals) : LenL (setVarHOLFinite x v u).locals := lenL_set hx h

/-- The tail `var a = get_account(addr); a = acct_copy(a); st a + 48, h; modify_state_commit(addr, a); return 0`. -/
def tA0 : AEnv := AjN
def tAvs0 : List AV := [lv (nm "addr")].map (aev scE.C tA0 chkFuel)
def tSgGA : Sig := (findSig scE tA0 (nm "get_account") tAvs0).getD scSig
theorem t_fs_ga : findSig scE tA0 (nm "get_account") tAvs0 = some tSgGA := some_getD (by decide_cbv)
def tA1 : AEnv := bindRes tA0 tAvs0 tSgGA .one (nm "a")
def tCp : ProgHOL 64 := .call (some (some (.local, nm "a"), none)) (nm "acct_copy") [lv (nm "a")]
def tSt : ProgHOL 64 := .store (.op .add [lv (nm "a"), cw 48]) (lv (nm "h"))
def tA2 : AEnv := ((chk scE tA1 tCp).bind AOut.nrm).getD ⟨[], []⟩
theorem tA2_eq : (chk scE tA1 tCp).bind AOut.nrm = some tA2 := by decide_cbv
def tA3 : AEnv := ((chk scE tA2 tSt).bind AOut.nrm).getD ⟨[], []⟩
theorem tA3_eq : (chk scE tA2 tSt).bind AOut.nrm = some tA3 := by decide_cbv
theorem t_fe_msc : findEnt scE tA3 (nm "modify_state_commit")
    ([lv (nm "addr"), lv (nm "a")].map (aev scE.C tA3 chkFuel)) =
    some (nm "modify_state_commit", mscSig, mscCaps) := by rfl

def bScT : Nat := 1 + InitECandidate.Solver.Band3.GetAcctFast.pGetAcct + (9663676434 + (0 + ((1 + bMSC + 0) + 0)))

def bSC : Nat := 1 + 2 + ((1 + InitECandidate.Solver.Tight.KeccakFast.bKeccakFast + 0) + (1 + 9663676429 + (234075717926 + bScT)))

theorem sc_body (a : Act σ) (ha : ActOK a guestCtx) (hCb : a.Cb = guestC) (hHa : a.H = HRd σ)
    (hC : a.C = upg guestC scCaps) (hsg : a.sg = scSig) (hcp : a.caps = scCaps)
    (Γ : Gam) (Θ : List (BitVec 64 × Nat)) :
    Inv.CostP σ guestCtx (fun t => IG a Ai Γ Θ t ∧ LenL t.locals) scBody bSC := by
  have hE : scE.C = a.C := hC.symm
  have hT : CTabSound σ guestCtx a.Cb a.H scE.tab := by rw [hCb, hHa]; exact Frames.tab26_guestR
  have hsg' : scE.sg = a.sg := hsg.symm
  have hcE : scE.caps = a.caps := hcp.symm
  have hWS : WinSpecs σ guestCtx := winSpecs_guest guestCtx_code
  have hH : a.H = Hooks.guestHooksR (σ := σ) := hHa
  have hX : guestCtx.code.lookup = guestCode := guestCtx_code
  unfold scBody bSC
  refine costP_dcF ha hE hT hsg' hcE fs_a32
    (InitECandidate.Solver.Walk.hFind23_cost (f := nm "alloc") (B := 2) (by decide_cbv)) LenL
    (lenL_setU (x := nm "h") (by decide)) ?_ Γ Θ
  intro Γ Θ
  -- keccak256(code, code_len, h)
  refine Inv.costP_seq (R := fun t => ∃ Γ Θ, IG a A1 Γ Θ t ∧ LenL t.locals)
    (Inv.costP_of_cost (cost_call (Bh := 0) InitECandidate.Solver.Tight.KeccakFast.keccak256_cost_fast
      (by intro _ _ _ _ h; cases h))) ?_ ?_
  · intro s hs hp ht hr
    have H := Frames.hoare_of_hoareG (callx ha hE hT hsg' hcE fs_kc scE.sg.ret LenL Γ Θ) s hs hp ht
    rw [hr] at H
    obtain ⟨⟨B, Γ', Θ', hB, -, hig⟩, hF⟩ := H
    cases hB
    exact ⟨Γ', Θ', hig, hF rfl⟩
  intro s hs ⟨Γ1, Θ1, hP⟩ hg
  refine (?_ : Inv.CostP σ guestCtx (fun t => IG a A1 Γ1 Θ1 t ∧ LenL t.locals) scEq _) s hs hP hg
  unfold scEq
  refine costP_dcF ha hE hT hsg' hcE fs_me
    (InitECandidate.Solver.Walk.hFind23_cost (f := nm "memeq") (B := 9663676429) (by decide_cbv)) LenL
    (lenL_setU (x := nm "eq") (by decide)) ?_ Γ1 Θ1
  intro Γ Θ
  -- the `if eq == 0 { … }` (the hand-proved `then` branch keeps the activation invariant)
  refine Inv.costP_seq (R := fun t => ∃ Γ Θ, IG a AjN Γ Θ t)
    (Inv.costP_of_cost (Walk.cost_guest_costAH23 (p := scIte) (by decide_cbv))) ?_ ?_
  · intro s hs hp ht hr
    have H := Frames.hoare_of_hoareG (ite_sound ha hE hT hsg' hcE hWS hH hX Γ Θ) s hs hp ht
    rw [hr, oite_eq] at H
    obtain ⟨B, Γ', Θ', hB, -, hig⟩ := H
    cases hB
    exact ⟨Γ', Θ', hig⟩
  intro s hs ⟨Γ2, Θ2, hP⟩ hg
  refine (?_ : Inv.CostP σ guestCtx (IG a tA0 Γ2 Θ2) scTail _) s hs hP hg
  unfold scTail bScT
  refine costP_dc_chk ha hE hT hsg' hcE t_fs_ga
    InitECandidate.Solver.Band3.GetAcctFast.get_account_cost ?_ Γ2 Θ2
  intro Γ Θ
  refine costP_seq_chk' ha hE hT hsg' hcE hWS (p := tCp) tA2_eq
    (fun _ _ => Inv.costP_of_cost (price_cost (by decide_cbv))) ?_ Γ Θ
  intro Γ Θ
  refine costP_seq_chk' ha hE hT hsg' hcE hWS (p := tSt) tA3_eq
    (fun _ _ => Inv.costP_of_cost (price_cost (by decide_cbv))) ?_ Γ Θ
  intro Γ Θ
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (price_cost (by decide_cbv)))
  refine costP_call_chk ha hE hcE t_fe_msc ?_ Γ Θ
  rw [hCb, hHa]; exact msc_cost

/-- **`set_code` under `G`**, its summary's capabilities and the code-length bound. -/
theorem sc_cost : CondCost σ guestCtx guestC (HRd σ) (nm "set_code") scSig
    (fun vs s Γ => ReqOK scCaps s Γ ∧ LenOK vs) bSC := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hcs : capsOK Types.guestC scSig scCaps = true := by decide
  have hcode : guestCtx.code.lookup (nm "set_code") = some (scParams, scBody, .one) := by
    rw [guestCtx_code]; exact code_sc
  intro vs body callee rs hl
  obtain ⟨rfl, -, hvl, hbind⟩ := lookupCode_gen hcode hl
  rintro s hs ⟨hloc, Γ, p1', hG, hps, hargs, hreq, hlenOK⟩ hgood
  obtain ⟨ha, hh⟩ := act_entry hF.hH hF.hC hF.hal hF.hAC hF.hNS hcs hG hps hargs hreq
  obtain ⟨Θ, hig⟩ := init_ig (a := actOf Types.guestC (HRd σ) scSig scCaps vs s Γ p1') hF.hH hh scParams
    (by show scSig.params.length = scParams.length; decide) hvl hargs
    (fun i hi hv => by rw [hloc]; exact hbind i hi hv) 0 ⟨[], []⟩ []
    (Nat.zero_le _) ⟨rfl, fun k td hk => by simp at hk⟩ (fun x av hx => by simp at hx)
  simp only [List.drop_zero] at hig
  have hLen : LenL s.locals := by
    obtain ⟨n, hn, hb⟩ := hlenOK
    have h2 : 2 < vs.length := (List.getElem?_eq_some_iff.mp hn).1
    have hv2 : vs[2] = .val (.word n) := (List.getElem?_eq_some_iff.mp hn).2
    have := (hbind 2 (by simp [scParams]) h2).1
    rw [hv2] at this
    exact ⟨n, by rw [hloc]; exact this, hb⟩
  exact sc_body _ ha rfl rfl rfl rfl rfl Γ Θ s hs ⟨hig, hLen⟩ hgood

end InitECandidate.Solver.Dst

#print axioms InitECandidate.Solver.Dst.sc_cost
