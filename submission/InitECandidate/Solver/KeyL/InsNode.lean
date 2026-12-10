import InitECandidate.Solver.MemSafe.Helpers.GuestCtx
import InitECandidate.Solver.KeyL.Ins
import InitECandidate.Solver.KeyL.Loop
import InitECandidate.Solver.InsW.Cost
import InitECandidate.Solver.SourceCost.Shards.All

/-!
# `_mpt_insert_node` with a conditional loop body

`InsW.insert_costW` with the loop body priced under the fact `klen - level ≤ 4096`, which the loop invariant
`InsIW` gives while `go ≠ 0` (`fl_of_insIW`), through `Spec.Mpt.costP_while_doomedP`.
-/

set_option autoImplicit false
set_option maxHeartbeats 8000000
set_option maxRecDepth 100000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.KeyL
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec InitECandidate.Solver.Spec.Mpt
open InitECandidate.Solver.InsW

variable {σ : Type}

theorem fl_of_insIW {s : PanSemStateFiniteExact 64 σ} (hI : InsIW s) (hc : CondTrue s goCond) :
    FL s [.d (nm "klen") (nm "level")] := by
  intro f hf
  simp only [List.mem_cons, List.not_mem_nil, or_false] at hf
  subst hf
  intro v hv
  obtain ⟨a, b, ha, hb, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_sub2_inv (s := s) hv
  obtain ⟨g, hg, hg0⟩ := go_of_cond hc
  have h64 := hI.2 (by rw [wl_of hg]; exact hg0)
  rw [wl_of (show s.locals.lookup (nm "klen") = _ from ha), wl_of (show s.locals.lookup (nm "level") = _ from hb)] at h64
  exact ⟨a - b, rfl, by omega⟩

theorem insert_costK {Bb : Nat}
    (hb : Inv.CostP σ guestCtx (fun s => FL s [.d (nm "klen") (nm "level")]) insLoopBody Bb)
    (heInv : CalleeEscFree σ guestCtx (nm "node_invalidate"))
    (heCpl : CalleeEscFree σ guestCtx (nm "common_prefix_length")) :
    Inv.CalleeCostP σ guestCtx (nm "_mpt_insert_node") InsPreW
      ((insMbW LwMax + 1) * (Bb + 1)) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hL64 : L + 64 < 2 ^ 64 := by unfold addrStepMax alignSlack at hL; omega
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hbind⟩ := MemSafe.lookupCode_gen code_mpt_insert_node hl
  have H := hdecI_of_hoare (σ := σ) (X := guestCtx) (c := goCond) (body := insLoopBody) InsIW
    (insMuW lo (L + 64)) (fun s => ¬ InsDoomedW lo (L + 64) guestCtx s) (fun _ h => h) (fun _ => rfl) (fun _ h hd => h hd)
    (ins_decW guestCtx_code hdom MemSafe.Helpers.alignedDom_guestCtx hL64)
  have hloop : CostP σ guestCtx InsIW (.while goCond insLoopBody)
      ((insMbW (L + 64) + 1) * (Bb + 1)) :=
    costP_while_doomedP InsIW (insMuW lo (L + 64)) (insMbW (L + 64)) (InsDoomedW lo (L + 64) guestCtx)
      (Inv.CostP.pre hb (fun s _ h => fl_of_insIW h.1 h.2)) (fun _ h => h)
      (fun s _ hI _ _ => insMuW_le hI) (fun s hs hI hc _ hnd hexit => H s hs hI hc hnd hexit)
      (ins_doomW guestCtx_code heInv heCpl lo (L + 64))
  intro s hs ⟨hloc, K, Lv, hK, hLv, hA⟩ hg
  have h2 : 2 < vs.length := by
    rcases vs with _ | ⟨_, _ | ⟨_, _ | ⟨_, _⟩⟩⟩ <;> simp_all
  have h3 : 3 < vs.length := by
    rcases vs with _ | ⟨_, _ | ⟨_, _ | ⟨_, _ | ⟨_, _⟩⟩⟩⟩ <;> simp_all
  have hk : s.locals.lookup (nm "klen") = some (.val (.word K)) := by
    rw [hloc]
    have := (hbind 2 (by rw [hlen]; exact h2) h2).1
    rw [List.getElem?_eq_getElem h2] at hK
    simp only [Option.some.injEq] at hK
    rw [← hK]; exact this
  have hlv : s.locals.lookup (nm "level") = some (.val (.word Lv)) := by
    rw [hloc]
    have := (hbind 3 (by rw [hlen]; exact h3) h3).1
    rw [List.getElem?_eq_getElem h3] at hLv
    simp only [Option.some.injEq] at hLv
    rw [← hLv]; exact this
  have main : CostP σ guestCtx (fun t => t.locals.lookup (nm "klen") = some (.val (.word K)) ∧
      t.locals.lookup (nm "level") = some (.val (.word Lv))) insBody
      ((insMbW (L + 64) + 1) * (Bb + 1)) := by
    unfold insBody
    refine costP_dec (P' := fun t => t.locals.lookup (nm "klen") = some (.val (.word K)) ∧
      t.locals.lookup (nm "level") = some (.val (.word Lv))) ?_
      (fun s _ ⟨h1, h2⟩ _ _ _ => ⟨by rw [lk_set_ne _ _ (by decide)]; exact h1,
        by rw [lk_set_ne _ _ (by decide)]; exact h2⟩)
    refine costP_dec (P' := fun t => t.locals.lookup (nm "slot") = some (.val (.word 0)) ∧
      t.locals.lookup (nm "klen") = some (.val (.word K)) ∧
      t.locals.lookup (nm "level") = some (.val (.word Lv))) ?_
      (fun s _ ⟨h1, h2⟩ v hv _ => by
        rw [ev_cw] at hv; cases hv
        exact ⟨lk_set_self _ _ _, by rw [lk_set_ne _ _ (by decide)]; exact h1,
          by rw [lk_set_ne _ _ (by decide)]; exact h2⟩)
    refine costP_dec (P' := InsIW) ?_ (fun s _ ⟨hs0, h1, h2⟩ v _ _ => ⟨Or.inr fun S N e1 _ e3 _ => ?_,
      fun _ => ?_⟩)
    · have := costP_seq_cost hloop (cost_return (σ := σ) (X := guestCtx) (lv (nm "result")))
      simpa using this
    · rw [lk_set_ne _ _ (by decide), hs0] at e1
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at e1
      exact absurd e1.symm e3
    · rw [wl_of (show (setVarHOLFinite (nm "go") v s).locals.lookup (nm "klen") =
          some (.val (.word K)) by rw [lk_set_ne _ _ (by decide)]; exact h1),
        wl_of (show (setVarHOLFinite (nm "go") v s).locals.lookup (nm "level") =
          some (.val (.word Lv)) by rw [lk_set_ne _ _ (by decide)]; exact h2)]
      exact hA
  have := (main s hs ⟨hk, hlv⟩ hg).1
  have hmono : (insMbW (L + 64) + 1) * (Bb + 1) ≤
      (insMbW LwMax + 1) * (Bb + 1) :=
    Nat.mul_le_mul_right _ (by have := insMbW_mono (show L + 64 ≤ LwMax by unfold LwMax; omega); omega)
  omega


/-- The insertion loop body under `klen - level ≤ 4096`. -/
theorem insBody_cost : Inv.CostP σ guestCtx (fun s => FL s [.d (nm "klen") (nm "level")]) insLoopBody 36897 :=
  costK_sound tU1 (tCof tcl1) st1_sound.1 (tCof_sound tcl1_ok) insLoopBody [.d (nm "klen") (nm "level")] 36897 (by decide_cbv)

abbrev insPriceK : Nat := (insMbW LwMax + 1) * (36897 + 1)

theorem insert_cost_key : Inv.CalleeCostP σ guestCtx (nm "_mpt_insert_node") InsPreW insPriceK :=
  insert_costK insBody_cost
    (calleeEscFree_of_ef (Shards.finalState_sound_guest (σ := σ)).2.1 (by decide_cbv))
    (calleeEscFree_of_ef (Shards.finalState_sound_guest (σ := σ)).2.1 (by decide_cbv))

#print axioms insert_cost_key
end InitECandidate.Solver.KeyL
