import InitECandidate.Solver.M6.TableSpan
import InitECandidate.Solver.MemSafe.Frames.FinRbFast

/-!
# Child access rollback with full table accounting

Specialize the conditional loop proof from MemSafe.Frames.FinRbFast.
Both truncated tables are live headers. Their mixed heap/scratch storage
satisfies TableSpan.count independently at the point of each call.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.M6.FrameRollback
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Frames
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Types InitECandidate.Solver.MemSafe.Hooks
open InitECandidate.Solver.MemSafe.HtabEntries

variable {σ : Type}

private theorem truncate_cost :
    Inv.CalleeCostP σ guestCtx (nm "htab_truncate")
      (fun vs s => ∃ T n, vs = [.val (.word T), .val (.word n)] ∧
        Spec.Inv.TableWF s T ∧ (Spec.Inv.hdr s.memory T 0).toNat ≤ 60 ∧
        Spec.Inv.cntOf s.memory T ≤ TableSpan.cap)
      ((TableSpan.cap + 1) * (Htab.bDelFast + 2)) := by
  let W : State σ → BitVec 64 → Prop := fun s T =>
    Spec.Inv.TableWF s T ∧ (Spec.Inv.hdr s.memory T 0).toNat ≤ 60 ∧
    Spec.Inv.cntOf s.memory T ≤ TableSpan.cap
  have hW : Spec.Inv.MemOnly W := fun s u T hm hma hbe ⟨h1, h2, h3⟩ =>
    ⟨Spec.Inv.tableWF_memOnly s u T hm hma hbe h1, by rw [hm]; exact h2, by rw [hm]; exact h3⟩
  have hdel : Spec.Inv.DelSpec σ guestCtx W := by
    intro vs body callee rs hl s hs hloc r hr T ⟨hwf, hkl, hcnt⟩ hpos hvs v hv
    obtain ⟨h1, h2, h3⟩ := Spec.Inv.delSpec_tableWF guestCtx_code vs body callee rs hl s hs hloc r hr T hwf hpos hvs v hv
    obtain ⟨-, -, hh, -⟩ := Spec.Inv.delSpecGen guestCtx_code vs body callee rs hl s hs hloc r hr T
      (Spec.Inv.lastKey s.memory T) hvs hwf v hv
    have h0 := hh 0 (by decide) (by decide) (by decide) (by decide)
    exact ⟨⟨h1, by rw [h0]; exact hkl, by omega⟩, h2, h3⟩
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two Spec.Inv.code_htab_truncate (by decide) hl
  have hstep := Spec.Inv.truncLoop_step hW hdel
  have hbodyC : Inv.CostP σ guestCtx (fun s => Spec.Inv.TrI W s ∧ CondTrue s Spec.Inv.truncCond)
      Spec.Inv.truncLoopBody (1 + Htab.bDelFast + 0) := by
    unfold Spec.Inv.truncLoopBody
    refine Inv.costP_dec fun s1 _ ⟨⟨T, N, hT, hN, hstr, hwf, hkl, hcnt⟩, _⟩ v1 _ _ => ?_
    refine Inv.costP_dec fun s2 _ h2 v2 _ _ => ?_
    subst s2
    refine Inv.costP_callD (Htab.htab_del_cost_fast (σ := σ)) ?_
    rintro u _ rfl vs' hvs' cal'
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs'
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    have hTu : (setVarHOLFinite (nm "leaf") v2 (setVarHOLFinite (nm "pos") v1 s1)).locals.lookup (nm "t") =
        some (.val (.word T)) :=
      (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hT)
    rw [ev_lv, hTu] at ha1; cases ha1
    obtain ⟨x2, y2, _, _, hxy2⟩ := Spec.Inv.ev_add2_inv ha2
    subst hxy2
    exact ⟨T, x2 + y2, rfl, Spec.Inv.tableWF_memOnly s1 _ T rfl rfl rfl hwf, hkl⟩
  have hwhile : Inv.CostP σ guestCtx (Spec.Inv.TrI W) (.while Spec.Inv.truncCond Spec.Inv.truncLoopBody)
      ((TableSpan.cap + 1) * ((1 + Htab.bDelFast + 0) + 1)) := by
    refine Inv.costP_while Spec.Inv.trμ TableSpan.cap
      (fun s ⟨T, N, h1, h2, h3, h4⟩ => ⟨T, N, h1, h2, h3, hW s _ T rfl rfl rfl h4⟩) (fun _ => rfl)
      hbodyC ?_ (fun s _ hI _ => Spec.Inv.trμ_le_of (fun _ _ h => h.2.2) hI) ?_
    · intro s hs hp ht hr
      exact (hstep (Spec.Inv.trμ s) s hs ⟨hp.1, hp.2, rfl⟩ ht hr).1
    · intro k s hs hp ht hr
      exact (hstep k s hs hp ht hr).2
  have hbody : Inv.CostP σ guestCtx (Spec.Inv.TrI W)
      (.seq (.while Spec.Inv.truncCond Spec.Inv.truncLoopBody) (.return (cw 0)))
      ((TableSpan.cap + 1) * ((1 + Htab.bDelFast + 0) + 1) + 0) :=
    Inv.costP_seq (R := fun _ => True) hwhile (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
  have hfin : Inv.CostP σ guestCtx (fun s => s.locals = callee ∧
      ∃ T n, [A, B] = [.val (.word T), .val (.word n)] ∧ W s T) Spec.Inv.truncBody
      ((TableSpan.cap + 1) * ((1 + Htab.bDelFast + 0) + 1) + 0) := ?_
  · exact hfin.mono (Nat.le_of_eq (by rw [Nat.add_zero, show 1 + Htab.bDelFast + 0 + 1 = Htab.bDelFast + 2 by omega]))
  refine Inv.costP_dec ?_
  intro s _ ⟨hloc, T, N, hAB, hWs⟩ v hv _
  simp only [List.cons.injEq, and_true] at hAB
  obtain ⟨rfl, rfl⟩ := hAB
  have hT : s.locals.lookup (nm "t") = some (.val (.word T)) := by rw [hloc]; exact hA
  have hN : s.locals.lookup (nm "n") = some (.val (.word N)) := by rw [hloc]; exact hB
  rw [Spec.Inv.ev_tLoad_inv hT hv]
  refine hbody.pre fun u _ hu => ?_
  subst hu
  refine ⟨T, N, ?_, ?_, ?_, hW s _ T rfl rfl rfl hWs⟩
  · rw [lk_set_ne _ _ (by decide)]; exact hT
  · rw [lk_set_ne _ _ (by decide)]; exact hN
  · rw [lk_set_self]; rfl

abbrev rollbackPrice : Nat := 2 + 2 * ((TableSpan.cap + 1) * (Htab.bDelFast + 2))

theorem rollback_cost {H : Hooks σ} (hF : FoldOK σ guestCtx guestC H) (hT : HtabHooks H) :
    CondCost σ guestCtx guestC H (nm "rollback_child_access") (sgRb tEV) (fun _ _ _ => True) rollbackPrice := by
  have hcall : ∀ {e : BitVec 64} {k th : Nat}, (k = 21 ∨ k = 22) → (guestC.ty tEV).slot k = .ptr th →
      th ∈ hdrTys → ∀ j : Nat,
      Inv.CostP σ guestCtx (PRb guestC H tEV e) (callD (nm "htab_truncate") [lLoad "child" (8 * k), lLoad "child" j])
        (1 + (TableSpan.cap + 1) * (Htab.bDelFast + 2) + 0) := by
    intro e k th hk hsl hth j
    refine Inv.costP_callD truncate_cost fun s _ hs vs hvs callee => ?_
    obtain ⟨v1, r1, rfl, h1, hr1⟩ := evs_cons_inv hvs
    obtain ⟨v2, r2, rfl, h2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    have hv1 := ev_lLoad_eq hs.1 h1; have hv2 := ev_lLoad_eq hs.1 h2
    subst hv1 hv2
    obtain ⟨-, Γ, hG, o, ho, rfl, hot⟩ := hs
    have hGe : G guestC H Γ (callEntryStateHOLFinite s callee) := (G_locFree hF.hH s _ _).mpr hG
    obtain ⟨o', ho', hb', ht', hwf⟩ := rb_tab hF hT hGe ho hot hk hsl hth
    have hcnt := TableSpan.count hT hGe ho' (by rw [ht']; exact hth)
    have hfp := Htab.findPre_of_G (K := 0) hT hGe ho' hb' (by rw [ht']; exact hkOf_of_tab hth)
    obtain ⟨_, _, hvs', _, hkl⟩ := hfp
    simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs'
    obtain ⟨rfl, -⟩ := hvs'
    exact ⟨_, _, rfl, hwf, hkl, hb' ▸ hcnt⟩
  have hcallH : ∀ {e : BitVec 64} {k th : Nat}, (k = 21 ∨ k = 22) → (guestC.ty tEV).slot k = .ptr th →
      th ∈ hdrTys → ∀ j : Nat,
      Hoare σ guestCtx (PRb guestC H tEV e) (callD (nm "htab_truncate") [lLoad "child" (8 * k), lLoad "child" j])
        (fun r t => r = none → PRb guestC H tEV e t) := by
    intro e k th hk hsl hth j
    have hcs := csumm_htab_truncate hF hT hth
    unfold CSumm SumSpecA at hcs
    refine hoare_callD hcs fun s _ hs vs hvs callee v st hR _ _ => ?_
    obtain ⟨v1, r1, rfl, h1, hr1⟩ := evs_cons_inv hvs
    obtain ⟨v2, r2, rfl, h2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    have hv1 := ev_lLoad_eq hs.1 h1; have hv2 := ev_lLoad_eq hs.1 h2
    subst hv1 hv2
    obtain ⟨hc, Γ, hG, o, ho, hob, hot⟩ := hs
    subst hob
    have hGe : G guestC H Γ (callEntryStateHOLFinite s callee) := (G_locFree hF.hH s _ _).mpr hG
    obtain ⟨o', ho', hb', ht', -⟩ := rb_tab hF hT hGe ho hot hk hsl hth
    obtain ⟨p, hp, -⟩ := id hG
    have hA : ArgsOK guestC Γ p (truncSig th).params
        [.val (.word (fld s.memory o.base (8 * k))), .val (.word (fld s.memory o.base j))] := by
      refine ⟨rfl, fun i pt w hpt hw => ?_⟩
      rcases i with _ | _ | i
      · simp only [truncSig, List.getElem?_cons_zero, Option.some.injEq] at hpt hw
        subst hpt hw; exact ⟨_, rfl, o', ho', hb', ht'⟩
      · simp only [truncSig, List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hpt
        subst hpt; trivial
      · simp [truncSig] at hpt
    obtain ⟨Γ', p1, p2, hc', -⟩ := hR (by simp [Good]) (not_abortive_ret v) Γ hGe
      ⟨p, (ptrsOf_congr rfl).trans hp, hA⟩
      (fun c hc hne => by
        simp only [capsHT, List.mem_cons, List.not_mem_nil, or_false] at hc
        rcases hc with rfl | rfl <;> exact absurd rfl hne)
    obtain ⟨-, -, -, hx, -, hGt, -⟩ := hc'
    obtain ⟨o2, ho2, hb2, ht2, -⟩ := hx o ho
    exact ⟨hc, Γ', (G_locFree hF.hH st _ _).mpr hGt, o2, ho2, hb2, ht2.trans hot⟩
  intro vs body callee rs hl
  rw [hF.hX] at hl
  obtain ⟨rfl, -, A, rfl, hsa, hla⟩ := lookupCode_one code_rb hl
  obtain ⟨e, rfl⟩ := val_of_shapeEq_one hsa
  have c1 := hcall (e := e) (k := 21) (Or.inl rfl) rfl (by decide) 264
  have c1h := hcallH (e := e) (k := 21) (Or.inl rfl) rfl (by decide) 264
  have c2 := hcall (e := e) (k := 22) (Or.inr rfl) rfl (by decide) 272
  have H0 : Inv.CostP σ guestCtx (PRb guestC H tEV e) rbBody rollbackPrice :=
    Inv.CostP.mono (Inv.costP_seq c1 c1h (Inv.costP_seq (R := fun _ => True) c2
      (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _)))) (by unfold rollbackPrice; omega)
  rintro s hs ⟨hloc, Γ, p, hG, -, ⟨-, hA⟩, -⟩ hg
  obtain ⟨w, hw, o, ho, hob, hot⟩ := hA 0 _ _ rfl rfl
  simp only [MemSafe.wordOf, Option.some.injEq] at hw
  subst hw
  exact H0 s hs ⟨by rw [hloc]; exact hla, Γ, hG, o, ho, hob, hot⟩ hg

#eval ("rollbackPrice", rollbackPrice)
#print axioms rollback_cost

end InitECandidate.Solver.M6.FrameRollback
