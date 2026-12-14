import InitECandidate.Solver.Htab.FastG
import InitECandidate.Solver.MemSafe.Bal.PreRead

/-!
# `record_pre_state_read` under `G` with the typed `htab_set` price (`Band6/RprG.lean`)

`record_pre_state_read(addr)` is `htab_set(bs[9], addr, 1); return 0`. Under `G` with `bs` a `tBS`
object of `Γ`, the field `bs[9]` is a `tHTb20` object of `Γ` (field typing of `bsTy`), so the insertion
costs `Htab.bSetFast` (instead of the all-states `180,388,626,655`).
-/

set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option linter.unusedSectionVars false
set_option linter.unusedVariables false

namespace InitECandidate.Solver.MemSafe.Bal
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.HtabEntries InitECandidate.Solver.MemSafe.Hooks
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

abbrev bRprG : Nat := (1 + Htab.bSetFast + 0) + 0

theorem rprBody_costG {Γ0 : Gam} {s0 : State σ} (hG0 : G guestC (guestHooksR (σ := σ)) Γ0 s0)
    {B : Obj} (hB : B ∈ Γ0) (hBt : B.ty = tBS) (hbs : gword s0 (nm "bs") = some B.base)
    {ADDR : BitVec 64} (hla : s0.locals.lookup (nm "addr") = some (.val (.word ADDR))) :
    Spec.Inv.CostP σ guestCtx (fun u => u = s0) rprBody bRprG := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  have hbs' : s0.globals.lookup (nm "bs") = some (.val (.word B.base)) := AllocImpl.lookup_of_gword hbs
  unfold rprBody bRprG
  refine Spec.Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Spec.Inv.costP_of_cost (cost_return _))
  refine Spec.Inv.costP_callD (Htab.htab_set_cost_fast (σ := σ)) ?_
  rintro s _ hsEq vs hvs callee
  subst s
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
  rw [evs_nil] at hr3
  cases hr3
  have ha1' := lp_ev_ld (ev_add2 (ev_gv hbs') (ev_cw _ 72)) ha1
  subst ha1'
  rw [Mpt.Leaves.ev_lv' hla] at ha2
  cases ha2
  rw [ev_cw] at ha3
  cases ha3
  obtain ⟨qT, hqT, hordT, hLayT, hFlT, -, -, hW⟩ := id hG0
  have hsz : 8 * 9 + 8 ≤ B.size := by
    have := (hLayT.1 B hB).2.2.2.1
    rw [hBt] at this
    have h80 : (guestC.ty tBS).minSz = 80 := by decide
    omega
  have hfit := hFlT B hB 9 hsz
  rw [hBt, show (guestC.ty tBS) = bsTy from rfl] at hfit
  obtain ⟨T1, hT1, hT1b, hT1t⟩ : ∃ T1 ∈ Γ0, T1.base = rd s0.memory (B.cell 9) ∧ T1.ty = tHTb20 := by
    have : bsTy.slot 9 = .ptr tHTb20 := by decide
    rw [this] at hfit
    exact hfit
  have hcell : B.cell 9 = B.base + BitVec.ofNat 64 72 := by unfold Obj.cell; rfl
  rw [hcell] at hT1b
  exact Htab.newLeafPre_of_G htabHooks_guestR (Struct.G_congr (s := s0) hH rfl rfl rfl rfl hG0) hT1 hT1b
    (by rw [hT1t]; exact hkOf_of_tab (by decide))

/-- **`record_pre_state_read` under `G`**: `bRprG` ticks. -/
theorem rpr_calleeG :
    Spec.Inv.CalleeCostP σ guestCtx (nm "record_pre_state_read")
      (fun vs s => ∃ Γ p ADDR, vs = [.val (.word ADDR)] ∧
        G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        BsNN s Γ ∧ SrcKey Γ ADDR 20 tHTb20) bRprG := by
  have hF := Rec.foldOK_guestR (σ := σ)
  intro vs body callee rs hl
  have hl' := hl
  rw [hF.hX] at hl'
  obtain ⟨rfl, -, A, rfl, sa, hA⟩ := lookupCode_one code_record_pre_state_read hl'
  intro s0 hs ⟨hloc, Γ0, p0, ADDR, hvs, hG0, hp0, ⟨B, hB, hBt, hbs⟩, hkey⟩
  simp only [List.cons.injEq, and_true] at hvs
  subst hvs
  exact rprBody_costG hG0 hB hBt hbs (by rw [hloc]; exact hA) s0 hs rfl

#eval ("bRprG", bRprG)

end InitECandidate.Solver.MemSafe.Bal

#print axioms InitECandidate.Solver.MemSafe.Bal.rpr_calleeG
