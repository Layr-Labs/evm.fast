import InitECandidate.Solver.Dst.Code
import InitECandidate.Solver.MemSafe.Stor4.Get
import InitECandidate.Solver.MemSafe.CsrCost.Span
import InitECandidate.Solver.Band.Rules

/-!
# `destroy_storage` under `G`: the loop runs at most `4127616` times

Under `G`, `ts` is a `tTS` object, so `outer = M(ts + 32)` is a `tHTt20` table; a found `htab_get(outer, addr)`
value is a `tHTh32` table (`Stor4.funSpec_get_fits`), whose count word `M(inner + 24)` is at most `4127616`
(`CsrCost.Span.g_table_count_live_span`). `cap` is that count and the body keeps it, so the loop runs at
most `4127616` iterations instead of the generic `2 ^ 64 + 1`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Dst
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types

variable {σ : Type}

abbrev HRd (σ : Type) : Hooks σ := Hooks.guestHooksR (σ := σ)

/-- `outer = lds(ts + 32)` is a `tHTt20` table. -/
theorem outer_fits {s : State σ} (hctx : InCtx s guestCtx) {Γ : Gam} (hG : G guestC (HRd σ) Γ s)
    {v : ValueHOL 64} (hv : ev s (.load .one (.op .add [.var .global (nm "ts"), cw 32])) = some v) :
    ∃ T, v = .val (.word T) ∧ Fits Γ (.ptr tHTt20) T := by
  obtain ⟨w, hw, hmem, rfl⟩ := ev_load_one hv
  obtain ⟨x, y, hx, hy, hxy⟩ := Inv.ev_add2_inv hw
  rw [ev_cw] at hy
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hy hxy
  subst hy hxy
  change s.globals.lookup (nm "ts") = _ at hx
  obtain ⟨p, hp, hord, hL, hF, hT, hGl, hW⟩ := hG
  obtain ⟨v0, hv0, hfit⟩ := hGl (nm "ts") _ gt_ts
  have hv0x : v0 = x := by
    unfold gword at hv0; rw [hx] at hv0; exact (Option.some.inj hv0).symm
  subst hv0x
  have hma : guestCtx.memaddrs (v0 + BitVec.ofNat 64 32) := by rw [← hctx.2.1]; exact hmem
  have hhb := nullSafe_guestCtx _ hma
  rcases hfit with hnull | ⟨o, ho, hob, hot⟩
  · exfalso
    unfold nullMax at hnull; unfold heapBase at hhb
    rw [BitVec.toNat_add] at hhb
    simp only [BitVec.toNat_ofNat] at hhb
    rw [Nat.mod_eq_of_lt (a := 32) (by norm_num), Nat.mod_eq_of_lt (by omega)] at hhb
    omega
  · have hsz : o.HasSlot 4 := by
      have h1 := (hL.1 o ho).2.2.2.1
      rw [hot] at h1
      have : (guestC.ty tTS).minSz = 72 := rfl
      unfold Obj.HasSlot; omega
    have hfo := hF o ho 4 hsz
    rw [hot] at hfo
    have hsl : (guestC.ty tTS).slot 4 = .ptr tHTt20 := by decide
    rw [hsl] at hfo
    have hcell : o.cell 4 = o.base + BitVec.ofNat 64 32 := rfl
    rw [hcell, hob] at hfo
    refine ⟨rd s.memory (o.base + BitVec.ofNat 64 32), ?_, ?_⟩
    · rw [hob]; unfold rd; cases s.memory (v0 + BitVec.ofNat 64 32); rfl
    · rw [hob]; exact hfo

open AcceptedCostOverrideRules in
def costsT : TblState := ([(nm "jdel", 97710506100)], [], [])

open AcceptedCostOverrideRules in
theorem costsT_sound : StateSound σ guestCtx costsT :=
  overrideCost_sound stateSound_empty
    (InitECandidate.Solver.Walk.hFind23_cost (f := nm "jdel") (B := 97710506100) (by decide_cbv))

def bTail : Nat := 97710506101

theorem tail_cost : Cost σ guestCtx dsTail bTail :=
  CompactCostReplay.program_cost costsT_sound (by decide_cbv)

theorem chk_cost : Cost σ guestCtx dsChk 0 :=
  CompactCostReplay.program_cost costsT_sound (by decide_cbv)

def CC : Nat := 4127616

def bInner : Nat := CC * (bBody + 1) + bTail

/-- From `m = <a, b>` with `M(b + 24) ≤ 4127616`: `inner = b; cap = M(b + 24); i = 0; loop; tail`. -/
theorem inner_costP :
    Inv.CostP σ guestCtx (fun t => ∃ a b : BitVec 64, t.locals.lookup (nm "m") = some (wv [a, b]) ∧
      Inv.CNT t.memory b ≤ CC) dsInner bInner := by
  unfold dsInner bInner
  refine Inv.costP_dec ?_
  rintro s hctx ⟨a, b, hm, hc⟩ v hv -
  have hx : ev s (lv (nm "m")) = some (wv [a, b]) := hm
  have e : ev s (.rfield 1 (lv (nm "m"))) = some (.val (.word b)) :=
    ev_rfield_wv (ws := [a, b]) hx (i := 1) (by simp)
  rw [e] at hv
  cases hv
  unfold dsCap
  refine Inv.costP_dec ?_
  rintro s1 hctx1 rfl v1 hv1 -
  obtain ⟨w, hw, hmem, rfl⟩ := ev_load_one hv1
  obtain ⟨x, y, hx1, hy, hxy⟩ := Inv.ev_add2_inv hw
  rw [ev_cw] at hy
  have hx1' : ev (setVarHOLFinite (nm "inner") (.val (.word b)) s) (lv (nm "inner")) =
      some (.val (.word b)) := by
    rw [ev_lv]; exact lk_set_self _ _ _
  rw [hx1'] at hx1
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hy hxy hx1
  subst hy hxy hx1
  unfold dsAfterCap
  refine Inv.costP_dec ?_
  rintro s2 hctx2 rfl v2 hv2 -
  rw [ev_cw] at hv2
  cases hv2
  refine Inv.costP_seq (R := fun _ => True) ((while_costP (C := CC) (by unfold CC; norm_num)).pre ?_)
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost tail_cost)
  rintro t - rfl
  refine ⟨rd s.memory (b + BitVec.ofNat 64 24), BitVec.ofNat 64 0, ?_, lk_set_self _ _ _, ?_, by simp⟩
  · rw [lk_set_ne _ _ (by decide), lk_set_self]
    show some (ValueHOL.val (s.memory (b + BitVec.ofNat 64 24))) = _
    unfold rd; cases s.memory (b + BitVec.ofNat 64 24); rfl
  · exact hc

/-- The signature used for the conditional cost (one unconstrained parameter). -/
def sgDS : Sig := ⟨[.any], [], [], true⟩

def bDS : Nat := 1 + 44023414832 + (0 + bInner)

theorem ds_cost (sg : Sig) (Pre : List (ValueHOL 64) → State σ → Gam → Prop) :
    CondCost σ guestCtx guestC (HRd σ) (nm "destroy_storage") sg Pre bDS := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, rfl, hshA, hcA⟩ := lookupCode_one code_ds hl
  obtain ⟨K, rfl⟩ : ∃ K, A = .val (.word K) := by
    cases A with
    | val w => cases w with | word K => exact ⟨K, rfl⟩
    | _ => simp [shapeOfHOLExact, shapeEqHOL] at hshA
  unfold dsBody
  refine Inv.costP_dec ?_
  rintro s hctx ⟨hloc, Γ, p, hG, -, -, -⟩ v hv -
  obtain ⟨T, rfl, hT⟩ := outer_fits hctx hG hv
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  unfold dsM bDS
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost
      (InitECandidate.Solver.Walk.hFind23_cost (f := nm "htab_get") (B := 44023414832) (by decide_cbv)))
    (fun _ _ _ _ _ _ => trivial)
    (FunSpec.and (HtabEntries.funSpec_get_j guestCtx_code) Stor4.funSpec_get_fits) ?_
  rintro s1 hctx1 rfl vs1 hvs1 callee1 v1 st ⟨⟨hmem, -, -, -, -⟩, hfits⟩ hst hsh
  obtain ⟨u1, vs', rfl, h1, h2⟩ := evs_cons_inv hvs1
  obtain ⟨u2, vs'', rfl, h2', h3⟩ := evs_cons_inv h2
  rw [evs_nil] at h3
  cases h3
  have e1 : ev (setVarHOLFinite (nm "outer") (.val (.word T)) s) (lv (nm "outer")) =
      some (.val (.word T)) := by
    rw [ev_lv]; exact lk_set_self _ _ _
  have e2 : ev (setVarHOLFinite (nm "outer") (.val (.word T)) s) (lv (nm "addr")) =
      some (.val (.word K)) := by
    show (setVarHOLFinite (nm "outer") (.val (.word T)) s).locals.lookup (nm "addr") = _
    rw [lk_set_ne _ _ (by decide), hloc]; exact hcA
  rw [e1] at h1; rw [e2] at h2'
  cases h1; cases h2'
  obtain ⟨ws, hlen, rfl⟩ := eq_wv_of_shapeEq' (k := 2) hsh
  obtain ⟨a, b, rfl⟩ : ∃ a b, ws = [a, b] := by
    match ws, hlen with
    | [a, b], _ => exact ⟨a, b, rfl⟩
  have hGe : G guestC (HRd σ) Γ (callEntryStateHOLFinite (setVarHOLFinite (nm "outer") (.val (.word T)) s) callee1) :=
    InitECandidate.Solver.MemSafe.G_congr hH rfl rfl rfl rfl hG
  have hfb := hfits Γ hGe T K rfl hT _ rfl a b rfl
  refine Inv.costP_seq (R := fun t => ∃ a b : BitVec 64, t.locals.lookup (nm "m") = some (wv [a, b]) ∧
      Inv.CNT t.memory b ≤ CC) (Inv.costP_of_cost chk_cost) ?_ inner_costP
  -- the check: a normal exit means `a ≠ 0`
  unfold dsChk
  refine hoare_ite (hoare_return fun _ _ _ _ _ h => by simp at h) (hoare_skip ?_)
  rintro t - ⟨rfl, hc⟩ -
  obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
  have hm : ev (setVarHOLFinite (nm "m") (wv [a, b]) { st with locals := (setVarHOLFinite (nm "outer")
      (.val (.word T)) s).locals }) (lv (nm "m")) = some (wv [a, b]) := by
    rw [ev_lv]; exact lk_set_self _ _ _
  have e0 : ev (setVarHOLFinite (nm "m") (wv [a, b]) { st with locals := (setVarHOLFinite (nm "outer")
      (.val (.word T)) s).locals }) (.rfield 0 (lv (nm "m"))) = some (.val (.word a)) :=
    ev_rfield_wv (ws := [a, b]) hm (i := 0) (by simp)
  rw [e0] at hx; rw [ev_cw] at hy
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hx hy
  subst hx hy
  have ha : a ≠ 0 := equal_false hxy
  obtain ⟨o, ho, hob, hot⟩ := hfb ha
  refine ⟨a, b, lk_set_self _ _ _, ?_⟩
  have hcnt := CsrCost.Span.g_table_count_live_span Hooks.htabHooks_guestR hG ho
    (by rw [hot]; exact Hooks.hkOf_of_tab (by decide))
  rw [hob] at hcnt
  show Inv.CNT st.memory b ≤ CC
  rw [hmem]; exact hcnt

end InitECandidate.Solver.Dst

#print axioms InitECandidate.Solver.Dst.outer_fits
#print axioms InitECandidate.Solver.Dst.inner_costP
#print axioms InitECandidate.Solver.Dst.ds_cost
