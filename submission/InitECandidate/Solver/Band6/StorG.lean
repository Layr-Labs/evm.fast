import InitECandidate.Solver.Htab.FastG
import InitECandidate.Solver.MemSafe.Bal.GetPreStor

/-!
# `stor_lookup` under `G` with the typed `htab_get` price (`Band6/StorG.lean`)

`stor_lookup(outer, addr, key)` is `m = htab_get(outer, addr); if m.0 == 0 return <0,0>;
v = htab_get(m.1, key); return v`. When `outer` is a `tHTbt20` object of `Γ` in a `G` state, the found
value `m.1` is a `tHTb32` object (value typing of `tHTbt20`, `funSpec_get_fits`), so both lookups cost
`Htab.bGetFast` (instead of the all-states `88,046,829,666` of the whole function).
-/

set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option linter.unusedSectionVars false
set_option linter.unusedVariables false
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.Bal
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.HtabEntries InitECandidate.Solver.MemSafe.Hooks
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

def stlBody : ProgHOL 64 :=
  .decCall (nm "m") (.comb [.one, .one]) (nm "htab_get") [lv (nm "outer"), lv (nm "addr")]
    (.seq (.ite (.cmp .equal (.rfield 0 (lv (nm "m"))) (cw 0)) (.return (.rstruct [cw 0, cw 0])) .skip)
      (.decCall (nm "v") (.comb [.one, .one]) (nm "htab_get") [.rfield 1 (lv (nm "m")), lv (nm "key")]
        (.return (lv (nm "v")))))

theorem entry_stor_lookup : fnEntry Guest.Software.guestFn_stor_lookup =
    (nm "stor_lookup", [(nm "outer", .one), (nm "addr", .one), (nm "key", .one)], stlBody,
      .comb [.one, .one]) := by
  conv => lhs; cbv
  conv => rhs; cbv

theorem code_stor_lookup : guestCode (nm "stor_lookup") =
    some ([(nm "outer", .one), (nm "addr", .one), (nm "key", .one)], stlBody, .comb [.one, .one]) :=
  code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 377) (by decide)) ⟨_, rfl⟩
    entry_stor_lookup

abbrev bStlG : Nat := 1 + Htab.bGetFast + (max 0 0 + (1 + Htab.bGetFast + 0))

/-- Precondition: the outer table is a `tHTbt20` object of a `G` typing. -/
def StlPreG (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
    ∃ T ∈ Γ, T.ty = tHTbt20 ∧ ∃ ADDR KEY : BitVec 64,
      vs = [.val (.word T.base), .val (.word ADDR), .val (.word KEY)]

theorem stlBody_costG {Γ0 : Gam} {s0 : State σ} (hG0 : G guestC (guestHooksR (σ := σ)) Γ0 s0)
    {T0 : Obj} (hT0 : T0 ∈ Γ0) (hT0t : T0.ty = tHTbt20) {ADDR KEY : BitVec 64}
    (hlo : s0.locals.lookup (nm "outer") = some (.val (.word T0.base)))
    (hla : s0.locals.lookup (nm "addr") = some (.val (.word ADDR)))
    (hlk : s0.locals.lookup (nm "key") = some (.val (.word KEY))) :
    Spec.Inv.CostP σ guestCtx (fun u => u = s0) stlBody bStlG := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  unfold stlBody bStlG
  refine Band.costP_decCall (Htab.htab_get_cost_fast (σ := σ)) ?_ (FunSpec.and (funSpec_get_j (σ := σ) hF.hX)
    (funSpec_get_fits (σ := σ) (th := tHTbt20) (by decide))) ?_
  · intro s _ hsEq vs hvs callee
    subst s
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2
    cases hr2
    rw [Mpt.Leaves.ev_lv' hlo] at ha1
    rw [Mpt.Leaves.ev_lv' hla] at ha2
    cases ha1; cases ha2
    exact Htab.findPre_of_G htabHooks_guestR (Struct.G_congr (s := s0) hH rfl rfl rfl rfl hG0)
      hT0 rfl (by rw [hT0t]; exact hkOf_of_tab (by decide))
  intro s _ hsEq vs hvs callee v st hR _ hsh
  subst s
  obtain ⟨⟨hm, hgl, hd, hbe, hRet⟩, hFit⟩ := hR
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2
  cases hr2
  rw [Mpt.Leaves.ev_lv' hlo] at ha1
  rw [Mpt.Leaves.ev_lv' hla] at ha2
  cases ha1; cases ha2
  obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' (k := 2) (by
    have := (shapeEqHOL_eq_true _ _).mp hsh
    exact (shapeEqHOL_eq_true _ _).mpr this)
  match ws, hws with
  | [a, b], _ =>
  have hgs : st.globals = s0.globals := AllocImpl.hfm_ext (funext hgl)
  have hGe : G guestC (guestHooksR (σ := σ)) Γ0 (callEntryStateHOLFinite s0 callee) :=
    Struct.G_congr (s := s0) hH rfl rfl rfl rfl hG0
  set u1 := setVarHOLFinite (nm "m") (wv [a, b]) { st with locals := s0.locals } with hu1
  have hG1 : G guestC (guestHooksR (σ := σ)) Γ0 u1 := Struct.G_congr (s := s0) hH hm hgs hd hbe hG0
  have hm1 : u1.locals.lookup (nm "m") = some (wv [a, b]) := lk_set_self _ _ _
  have hk1 : u1.locals.lookup (nm "key") = some (.val (.word KEY)) := (lk_set_ne _ _ (by decide)).trans hlk
  refine Spec.Inv.costP_seq (R := fun t => t = u1 ∧ a ≠ 0)
    (Spec.Inv.costP_ite (Spec.Inv.costP_of_cost (cost_return _)) (Spec.Inv.costP_of_cost cost_skip)) ?_ ?_
  · refine hoare_ite ?_ ?_
    · exact hoare_return fun t _ _ v' hv' h => by cases h
    · refine hoare_skip fun t _ ⟨ht, h0⟩ _ => ?_
      subst ht
      obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false h0
      rw [ev_rfield_wv (ws := [a, b]) (by rw [ev_lv]; exact hm1) (i := 0) (by simp)] at hx
      cases hx
      rw [ev_cw] at hy
      cases hy
      refine ⟨rfl, fun h0' => ?_⟩
      subst h0'
      simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL] at hxy
  refine Spec.Inv.CostP.pre (P := fun t => t = u1 ∧ a ≠ 0) ?_ (fun t _ h => h)
  refine Band.costP_decCall (Htab.htab_get_cost_fast (σ := σ)) ?_ (funSpec_true _)
    (fun _ _ _ _ _ _ _ _ _ _ _ => Spec.Inv.costP_of_cost (cost_return _))
  rintro t _ ⟨rfl, ha0⟩ vs2 hvs2 callee2
  have hfit := hFit Γ0 hGe T0.base ADDR rfl ⟨T0, hT0, rfl, hT0t⟩ _ rfl a b rfl ha0
  have hvk : valK tHTbt20 = .ptr tHTb32 := by decide
  rw [hvk] at hfit
  obtain ⟨o, ho, hob, hot⟩ := hfit
  obtain ⟨c1, q1, rfl, hc1, hq1⟩ := evs_cons_inv hvs2
  obtain ⟨c2, q2, rfl, hc2, hq2⟩ := evs_cons_inv hq1
  rw [evs_nil] at hq2
  cases hq2
  rw [ev_rfield_wv (ws := [a, b]) (by rw [ev_lv]; exact hm1) (i := 1) (by simp)] at hc1
  cases hc1
  rw [Mpt.Leaves.ev_lv' hk1] at hc2
  cases hc2
  exact Htab.findPre_of_G htabHooks_guestR (Struct.G_congr (s := u1) hH rfl rfl rfl rfl hG1)
    ho hob (by rw [hot]; exact hkOf_of_tab (by decide))

/-- **`stor_lookup` under `G`**: `bStlG` ticks. -/
theorem stl_calleeG :
    Spec.Inv.CalleeCostP σ guestCtx (nm "stor_lookup") StlPreG bStlG := by
  have hF := Rec.foldOK_guestR (σ := σ)
  intro vs body callee rs hl
  have hl' := hl
  rw [hF.hX] at hl'
  obtain ⟨rfl, -, A, B, C', rfl, sa, sb, sc, hA, hB, hC⟩ :=
    Spec.lookupCode_three code_stor_lookup (by decide) (by decide) (by decide) hl'
  intro s0 hs ⟨hloc, Γ0, p0, hG0, hp0, T0, hT0, hT0t, ADDR, KEY, hvs⟩
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  exact stlBody_costG hG0 hT0 hT0t (by rw [hloc]; exact hA) (by rw [hloc]; exact hB)
    (by rw [hloc]; exact hC) s0 hs rfl

/-- `bs[4]` (`BS_STOR_WRITES`) of a `tBS` object is a `tHTbt20` object. -/
theorem bs4_tab {Γ : Gam} {s : State σ} (hG : G guestC (guestHooksR (σ := σ)) Γ s)
    {B : Obj} (hB : B ∈ Γ) (hBt : B.ty = tBS) :
    ∃ T ∈ Γ, T.base = rd s.memory (B.base + BitVec.ofNat 64 32) ∧ T.ty = tHTbt20 := by
  obtain ⟨qT, hqT, hordT, hLayT, hFlT, -⟩ := id hG
  have hsz : 8 * 4 + 8 ≤ B.size := by
    have := (hLayT.1 B hB).2.2.2.1
    rw [hBt] at this
    have h80 : (guestC.ty tBS).minSz = 80 := by decide
    omega
  have hfit := hFlT B hB 4 hsz
  rw [hBt, show (guestC.ty tBS) = bsTy from rfl] at hfit
  have : bsTy.slot 4 = .ptr tHTbt20 := by decide
  rw [this] at hfit
  obtain ⟨T1, hT1, hT1b, hT1t⟩ := hfit
  have hcell : B.cell 4 = B.base + BitVec.ofNat 64 32 := by unfold Obj.cell; rfl
  rw [hcell] at hT1b
  exact ⟨T1, hT1, hT1b, hT1t⟩

#eval ("bStlG", bStlG)

end InitECandidate.Solver.MemSafe.Bal

#print axioms InitECandidate.Solver.MemSafe.Bal.stl_calleeG
