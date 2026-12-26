import InitECandidate.Solver.Dst.Inc
import InitECandidate.Solver.MemSafe.Sc.Final
import InitECandidate.Solver.Walk.H23A
import InitECandidate.Solver.MemSafe.Frames.FinCost
import InitECandidate.Solver.M6.GetAcctG
import InitECandidate.Solver.M6.GetAcctG2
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
open InitECandidate.Solver.MemSafe.MptH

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
def tSgGA : Sig := M6.GetAcctG.gaSig
theorem t_fe_ga : findEnt scE tA0 (nm "get_account") tAvs0 =
    some (nm "get_account", M6.GetAcctG.gaSig, M6.GetAcctG.gaCaps) := by decide_cbv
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

def scJsArgs : List (ExpHOL 64) := [.load .one (.op .add [.var .global (nm "ts"), cw 48]), lv (nm "h"), lv (nm "sl")]
theorem sc_fe_js : findEnt scE AJ (nm "jset") (scJsArgs.map (aev scE.C AJ chkFuel)) =
    some (nm "jset", HtabEntries.jsetSig tHTc32, HtabEntries.jCaps tHTc32) := by decide_cbv

def bScIte : Nat := max (1 + 2 + (0 + (0 + (1 + M6.GetAcctG2.bJsetG + 0)))) 0

private theorem scIte_costP (a : Act σ) (ha : ActOK a guestCtx) (hCb : a.Cb = guestC) (hHa : a.H = HRd σ)
    (hC : a.C = upg guestC scCaps) (hsg : a.sg = scSig) (hcp : a.caps = scCaps)
    (Γ : Gam) (Θ : List (BitVec 64 × Nat)) :
    Inv.CostP σ guestCtx (fun t => IG a A2 Γ Θ t ∧ LenL t.locals) scIte bScIte := by
  have hE : scE.C = a.C := hC.symm
  have hT : CTabSound σ guestCtx a.Cb a.H scE.tab := by rw [hCb, hHa]; exact Frames.tab26_guestR
  have hsg' : scE.sg = a.sg := hsg.symm
  have hcE : scE.caps = a.caps := hcp.symm
  have hH : a.H = Hooks.guestHooksR (σ := σ) := hHa
  have hX : guestCtx.code.lookup = guestCode := guestCtx_code
  have hgr : a.sg.grows = true := by rw [← hsg']; rfl
  unfold scIte bScIte
  refine Inv.costP_ite ?_ ((Inv.costP_of_cost cost_skip).pre (fun _ _ h => h.1))
  refine Inv.CostP.pre (P := fun s => IG a A2 Γ Θ s ∧ LenL s.locals) ?_ (fun _ _ h => h.1)
  obtain ⟨cs, hmem, -, -, -, hcs⟩ := findSig_spec fs_a16
  have hAS : AllocSpec σ guestCtx (nm "alloc") .heap := allocSpec_alloc hX
  have hf := summ_funSpec (hT (nm "alloc") allocSig cs hmem)
  unfold scThen
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost (InitECandidate.Solver.Walk.hFind23_cost (f := nm "alloc") (B := 2) (by decide_cbv)))
    (fun _ _ _ _ _ _ => trivial) (hf.and hAS) ?_
  intro s hs ⟨⟨p, hh, ht, hl⟩, hLen⟩ vs hvs callee v st ⟨hR, hLc'⟩ _ hsh
  obtain ⟨Γ', q', hext, hh', ht', hm, hret⟩ := call_core ha hE hsg' hh ht hl hs fs_a16 hvs hcs hcE
    hR (by simp [Good]) (by simp [Abortive])
  obtain ⟨hlen, hvok⟩ := evs_aev hh.1 hl (ns_of ha hs) _ vs hvs
  have hav := avs_vok (C := a.C) hlen hvok; rw [← hE] at hav
  have hh2 := heap_congr (s := st) (t := { st with locals := s.locals }) ha.hH rfl rfl rfl rfl hh'
  obtain ⟨Θ1, hp1, hig1⟩ := bindRes_sound ha.hH hh2 ht' (locals_ext hext hl)
    (heap_ord hh) hh.2.2.1 hm (hret v rfl) hav hsh (nm "sl")
  have hvs' : vs = [.val (.word (BitVec.ofNat 64 16))] := by
    have := hvs; rw [evs_cons (ev_cw s 16) evs_nil] at this; exact (Option.some.inj this).symm
  obtain ⟨Ar, rfl⟩ := val_of_shapeEq_one' hsh
  have hord_p := heap_ord hh; have hord_q := heap_ord hh'; have hm0 : a.p0.Mono p := hh.2.2.1
  have hfb : FreshBuf Γ' p q' Ar 16 :=
    freshSz_sound (avs := argsA16.map (aev scE.C A2 chkFuel)) (rt := allocSig.ret) (n := 16) (by rfl) (hret _ rfl) hav
  have hB : BlkF Ar 16 Γ' q' := fun z hz => ⟨(hfb.2 z hz).2, fresh_alloc hord_p (hfb.2 z hz).1⟩
  have hnA : ∀ x : BitVec 64, Overlap Ar.toNat 16 x → ¬ a.p0.Allocated x.toNat := fun z hz =>
    fresh_not_alloc ha.hord0 hord_q (mono_trans hm0 hm) (fresh_mono hm0 (hfb.2 z hz).1)
  have hstat : heapBase ≤ Ar.toNat ∧ Ar.toNat + 16 ≤ heapEnd := by
    have hpt : ptrsOf (callEntryStateHOLFinite s callee) = some p := hh.2.1
    obtain ⟨-, -, p', hp', -, -, hvv⟩ := hLc' (by simp [Good]) _ p hvs' hpt hord_p
    obtain ⟨Ar', hAr', -, hlive, -⟩ := hvv _ rfl
    simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hAr'; subst hAr'
    have hp2 : p' = q' := Option.some.inj (hp'.symm.trans hh'.2.1); subst hp2
    simp only [Region.Live] at hlive; obtain ⟨b1, b2, -⟩ := hord_q
    have : (BitVec.ofNat 64 16).toNat = 16 := rfl; omega
  have hDis : ∀ (k : Nat) (td : TD) (qk : BitVec 64), A2.T[k]? = some (some td) →
      Θ1[k]? = some (qk, td.size) → ∀ x, Overlap qk.toNat td.size x → ¬ Overlap Ar.toNat 16 x := by
    intro k td qk hk hqk x hx hxb
    obtain ⟨q0, hq0, hok⟩ := ht.2 k td hk
    have h1 := prefix_getElem? hp1 hq0; rw [h1] at hqk
    simp only [Option.some.injEq, Prod.mk.injEq] at hqk; obtain ⟨rfl, -⟩ := hqk
    obtain ⟨p1, hp1', hordp, hL, -⟩ := hh.1
    have hpp : p1 = p := Option.some.inj (hp1'.symm.trans hh.2.1); subst hpp
    rcases hok.1 x hx with ⟨o, ho, k', hk', _, he⟩ | ⟨-, hal⟩
    · obtain ⟨hc, -⟩ := cell_toNat hord_p hL ho hk'
      refine (hfb.2 x hxb).2 ?_
      obtain ⟨o', ho', hb, -, hs'⟩ := hext o ho
      refine ⟨o', ho', ?_, ?_⟩
      · rw [he, hc]; unfold Obj.lo at *; rw [hb]; unfold Obj.HasSlot at hk'; omega
      · rw [he, hc]; unfold Obj.lo Obj.hi at *; rw [hb]; unfold Obj.HasSlot at hk'; omega
    · exact fresh_not_alloc hord_p hord_q hm (hfb.2 x hxb).1 hal
  obtain ⟨q1, hhh, htt, hll⟩ := hig1
  have hq1 : q1 = q' := Option.some.inj (hhh.2.1.symm.trans hh2.2.1); subst q1
  have hLen1 : LenL (setVarHOLFinite (nm "sl") (.val (.word Ar)) { st with locals := s.locals }).locals := by
    obtain ⟨n, hn, hb⟩ := hLen; exact ⟨n, by rw [lk_set_ne _ _ (by decide)]; exact hn, hb⟩
  have hsl1 := lk_set_self { st with locals := s.locals } (nm "sl") (.val (.word Ar))
  have hrng : Ar.toNat + 16 < 2 ^ 64 := by
    have : heapEnd < 2 ^ 64 := by decide
    omega
  refine Inv.CostP.pre (P := fun t => BlkI a Γ' q' Ar (fun _ => False) t ∧ CR a Γ' Θ1 q' Ar t) ?_
    (fun t _ ht' => by subst ht'; exact ⟨⟨hhh, hB, hnA, fun i hi => hi.elim⟩, htt, hll, hLen1, hsl1⟩)
  refine Inv.costP_seq (R := fun t => BlkI a Γ' q' Ar (fun i => False ∨ i = 0) t ∧ CR a Γ' Θ1 q' Ar t)
    (Inv.costP_of_cost (cost_store _ _)) ?_ ?_
  · intro t ht' hp' htr hr
    have H := Frames.hoare_of_hoareG (st_blk (X := guestCtx) ha (R := CR a Γ' Θ1 q' Ar) (fun t mem h => cr_mem t mem h)
      (j := 0) hrng (fun i hi => hi.elim) (by omega)
      (fun s _ hcr w hw => by rw [ev_lw hcr.2.2.2] at hw; cases hw; simp)
      (fun s _ hcr v hv => by
        obtain ⟨u, hu, w, rfl, -⟩ := hcr.2.1 (nm "code") .top a3L_code
        rw [ev_lv, hu] at hv; cases hv; exact ⟨w, rfl, fun h => absurd h (by decide)⟩)) t ht' hp' htr
    rw [hr] at H; exact H.1 rfl
  refine Inv.costP_seq (R := fun t => BlkI a Γ' q' Ar (fun i => (False ∨ i = 0) ∨ i = 1) t ∧ CR a Γ' Θ1 q' Ar t)
    (Inv.costP_of_cost (cost_store _ _)) ?_ ?_
  · intro t ht' hp' htr hr
    have H := Frames.hoare_of_hoareG (st_blk (X := guestCtx) ha (R := CR a Γ' Θ1 q' Ar) (fun t mem h => cr_mem t mem h)
      (j := 1) hrng (fun i hi => by rcases hi with (h | h) | h <;> first | exact h.elim | omega) (by omega)
      (fun s _ hcr w hw => by rw [ev_add2 (ev_lw hcr.2.2.2) (ev_cw _ 8)] at hw; cases hw; rfl)
      (fun s _ hcr v hv => by
        obtain ⟨n, hn, hb⟩ := hcr.2.2.1; rw [ev_lv, hn] at hv; cases hv; exact ⟨n, rfl, fun _ => hb⟩)) t ht' hp' htr
    rw [hr] at H; exact H.1 rfl
  intro t ht' ⟨⟨hh_t, hB_t, hnA_t, hmem_t⟩, hT3, hl3, _, hsl_t⟩ hg
  have hcnt : (rd t.memory (Ar + BitVec.ofNat 64 8)).toNat ≤ 2 ^ 32 := hmem_t 1 (Or.inr rfl) rfl
  obtain ⟨_, higA⟩ := adopt_sound ha hC hH hgr hh_t hT3 hl3 hB_t hnA_t hstat hfb.1 hsl_t hcnt hDis
  exact costP_call_chk ha hE hcE sc_fe_js
    (by rw [hCb, hHa]; exact M6.GetAcctG2.jset_cost_G (th := tHTc32) (by decide) (by decide)) _ Θ1 t ht' higA hg

def bScT : Nat := 1 + M6.GetAcctG.bGaG + (9663676434 + (0 + ((1 + bMSC + 0) + 0)))

def bSC : Nat := 1 + 2 + ((1 + InitECandidate.Solver.Tight.KeccakFast.bKeccakFast + 0) + (1 + 9663676429 + (bScIte + bScT)))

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
  -- the `if eq == 0 { … }` (priced via `M6.GetAcctG2.jset_cost_G`, `23.59M` vs `234B`!)
  refine Inv.costP_seq (R := fun t => ∃ Γ Θ, IG a AjN Γ Θ t)
    (scIte_costP a ha hCb hHa hC hsg hcp Γ Θ) ?_ ?_
  · intro s hs hp ht hr
    have H := Frames.hoare_of_hoareG (ite_sound ha hE hT hsg' hcE hWS hH hX Γ Θ) s hs hp ht
    rw [hr, oite_eq] at H
    obtain ⟨B, Γ', Θ', hB, -, hig⟩ := H
    cases hB
    exact ⟨Γ', Θ', hig⟩
  intro s hs ⟨Γ2, Θ2, hP⟩ hg
  refine (?_ : Inv.CostP σ guestCtx (IG a tA0 Γ2 Θ2) scTail _) s hs hP hg
  unfold scTail bScT
  refine costP_dc_cond ha hE hT hsg' hcE t_fe_ga
    (by rw [hCb, hHa]; exact M6.GetAcctG.get_account_cost_G) ?_ Γ2 Θ2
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
