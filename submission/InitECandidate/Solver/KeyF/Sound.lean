import InitECandidate.Solver.KeyF.CostF
import InitECandidate.Solver.Copy.Small

/-!
# Soundness of `costF`
-/

set_option autoImplicit false
set_option maxHeartbeats 4000000

namespace InitECandidate.Solver.KeyF
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.KeyL (Fact Fact.e Fact.vars matchF matchF_eq)

variable {σ : Type}

theorem qf_ret {L' : List BFact} {v : ValueHOL 64} {t : PanSemStateFiniteExact 64 σ} :
    QF L' (some (.returned v)) t :=
  And.intro (fun h => by cases h) (And.intro (by simp) (by simp))

theorem qf_none {L' : List BFact} {t : PanSemStateFiniteExact 64 σ} (h : FL t L') : QF L' none t :=
  And.intro (fun _ => h) (And.intro (by simp) (by simp))

/-- An atomic statement that keeps the facts' locals, never breaks, never continues. -/
theorem atom {p : ProgHOL 64} {L : List BFact} (hnb : Copy.NoBrk (σ := σ) p) (hnc : noContB p = true) :
    Hoare σ guestCtx (fun s => FL s L) p (QF (keepF L p)) := by
  intro s _ hp _
  exact And.intro (fun hn => fl_keep hp (fun z hz => keepsB_sound (σ := σ) z p hz s (Or.inl hn)))
    (And.intro (hnb s) (noContB_sound p hnc s))

theorem costF_sound (tU : MlS → Option Nat) (tC : MlS → Nat → Nat → Option Nat) (htU : TblSound σ guestCtx tU)
    (htC : ∀ f i b p, tC f i b = some p → Inv.CalleeCostP σ guestCtx f (PreB i b) p) :
    ∀ (p : ProgHOL 64) (L : List BFact) (B : Nat) (L' : List BFact), costF tU tC L p = some (B, L') →
      Inv.CostP σ guestCtx (fun s => FL s L) p B ∧ Hoare σ guestCtx (fun s => FL s L) p (QF L')
  | .skip, L, B, L', h => by
      simp only [costF, Option.some.injEq, Prod.mk.injEq] at h
      obtain ⟨rfl, rfl⟩ := h
      exact ⟨Inv.costP_of_cost cost_skip, hoare_skip fun s _ hs => qf_none hs⟩
  | .store a e, L, B, L', h => by
      simp only [costF, Option.some.injEq, Prod.mk.injEq] at h
      obtain ⟨rfl, rfl⟩ := h
      exact ⟨Inv.costP_of_cost (cost_store _ _), atom (Copy.nb_store a e) rfl⟩
  | .storeByte a e, L, B, L', h => by
      simp only [costF, Option.some.injEq, Prod.mk.injEq] at h
      obtain ⟨rfl, rfl⟩ := h
      exact ⟨Inv.costP_of_cost (cost_storeByte _ _), atom (Copy.nb_storeByte a e) rfl⟩
  | .return e, L, B, L', h => by
      simp only [costF, Option.some.injEq, Prod.mk.injEq] at h
      obtain ⟨rfl, rfl⟩ := h
      exact ⟨Inv.costP_of_cost (cost_return _), hoare_return fun _ _ _ _ _ => qf_ret⟩
  | .assign .local x e, L, B, L', h => by
      simp only [costF, Option.some.injEq, Prod.mk.injEq] at h
      obtain ⟨rfl, rfl⟩ := h
      exact ⟨Inv.costP_of_cost (cost_assign _ _ _), hoare_assign fun s _ hs v hv _ => qf_none (fl_asg hs hv)⟩
  | .seq a b, L, B, L', h => by
      simp only [costF] at h
      split at h
      · rename_i x La ha
        split at h
        · rename_i y Lb hb
          simp only [Option.some.injEq, Prod.mk.injEq] at h
          obtain ⟨rfl, rfl⟩ := h
          obtain ⟨ca, ha'⟩ := costF_sound tU tC htU htC a L x La ha
          obtain ⟨cb, hb'⟩ := costF_sound tU tC htU htC b La y Lb hb
          refine ⟨Inv.costP_seq ca (hoare_post ha' fun r t _ _ hq hr => hq.1 hr) cb, ?_⟩
          refine hoare_seq ha' (fun r t _ hr _ hq => And.intro (fun hn => absurd hn hr) hq.2) ?_
          exact hoare_pre hb' (fun t _ hq => hq.1 rfl)
        · cases h
      · cases h
  | .ite c a b, L, B, L', h => by
      simp only [costF] at h
      split at h
      · rename_i x La y Lb ha hb
        simp only [Option.some.injEq, Prod.mk.injEq] at h
        obtain ⟨rfl, rfl⟩ := h
        obtain ⟨ca, ha'⟩ := costF_sound tU tC htU htC a _ x La ha
        obtain ⟨cb, hb'⟩ := costF_sound tU tC htU htC b L y Lb hb
        refine ⟨Inv.costP_ite (Inv.CostP.pre ca (fun _ _ h => fl_addEq h.1 h.2))
          (Inv.CostP.pre cb (fun _ _ h => h.1)), ?_⟩
        refine hoare_ite ?_ ?_
        · intro s hs hp ht
          have hq := ha' s hs (fl_addEq hp.1 hp.2) ht
          refine And.intro (fun hn => ?_) hq.2
          split
          · rename_i hnf
            exact absurd hn (InitECandidate.Solver.Fe.nf_sound a hnf s)
          · split
            · exact hq.1 hn
            · exact fl_mergeL (hq.1 hn)
        · intro s hs hp ht
          have hq := hb' s hs hp.1 ht
          refine And.intro (fun hn => ?_) hq.2
          split
          · exact hq.1 hn
          · split
            · rename_i _ hnf
              exact absurd hn (InitECandidate.Solver.Fe.nf_sound b hnf s)
            · exact fl_mergeR (hq.1 hn)
      · cases h
  | .dec x sh e b, L, B, L', h => by
      simp only [costF] at h
      split at h
      · rename_i y Lb hb
        simp only [Option.some.injEq, Prod.mk.injEq] at h
        obtain ⟨rfl, rfl⟩ := h
        obtain ⟨cb, hb'⟩ := costF_sound tU tC htU htC b _ y Lb hb
        refine ⟨Inv.costP_dec fun s _ hs v hv _ => Inv.CostP.pre cb ?_, ?_⟩
        · rintro t _ rfl
          exact fl_asg hs hv
        · refine hoare_dec fun s _ hs v hv _ => ?_
          refine hoare_conseq hb' (fun t _ ht => ht ▸ fl_asg hs hv) ?_
          intro r t _ _ hq
          refine And.intro (fun hn => fl_drop (hq.1 hn) fun z hz => ?_) hq.2
          exact lookup_resVarEq_ne _ _ (Ne.symm hz)
      · cases h
  | .decCall x sh f args k, L, B, L', h => by
      simp only [costF] at h
      split at h
      · rename_i bf y Lk hf hk
        simp only [Option.some.injEq, Prod.mk.injEq] at h
        obtain ⟨rfl, rfl⟩ := h
        obtain ⟨Pre, hPre, hpre⟩ := price_calleeF tU tC htU htC hf
        obtain ⟨ck, hk'⟩ := costF_sound tU tC htU htC k _ y Lk hk
        refine ⟨FourthConditionalCallCost.costP_decCall hPre (fun s _ hs vs hvs callee => hpre s hs vs hvs callee)
          (funSpec_true _) ?_, ?_⟩
        · intro s _ hs vs _ cl v st _ _ _
          refine Inv.CostP.pre ck ?_
          rintro t _ rfl
          exact fl_drop hs (fun y hy => by rw [lk_set_ne _ v (Ne.symm hy)])
        · refine hoare_decCallS (funSpec_true _) fun s _ hs vs _ cl v st _ _ _ => ?_
          refine hoare_conseq hk' (fun t _ ht => ?_) ?_
          · rw [ht]
            exact fl_drop hs (fun y hy => by rw [lk_set_ne _ v (Ne.symm hy)])
          · intro r t _ _ hq
            refine And.intro (fun hn => fl_drop (hq.1 hn) fun z hz => ?_) hq.2
            exact lookup_resVarEq_ne _ _ (Ne.symm hz)
      · cases h
  | .call (some (none, none)) f args, L, B, L', h => by
      simp only [costF] at h
      obtain ⟨bf, hf, hbl⟩ := Option.map_eq_some_iff.mp h
      simp only [Prod.mk.injEq] at hbl
      obtain ⟨rfl, rfl⟩ := hbl
      obtain ⟨Pre, hPre, hpre⟩ := price_calleeF tU tC htU htC hf
      refine ⟨Inv.costP_callD hPre (fun s _ hs vs hvs callee => hpre s hs vs hvs callee), ?_⟩
      exact hoare_callD (funSpec_true _) fun s _ hs _ _ _ _ st _ _ =>
        qf_none (fl_congr (s := s) (t := { st with locals := s.locals }) (fun _ => rfl) hs)
  | .call (some (some (.local, r), none)) f args, L, B, L', h => by
      simp only [costF] at h
      obtain ⟨bf, hf, hbl⟩ := Option.map_eq_some_iff.mp h
      simp only [Prod.mk.injEq] at hbl
      obtain ⟨rfl, rfl⟩ := hbl
      obtain ⟨Pre, hPre, hpre⟩ := price_calleeF tU tC htU htC hf
      refine ⟨Inv.costP_call (Bh := 0) hPre (fun s _ hs vs hvs callee => hpre s hs vs hvs callee)
        (by intro _ _ _ _ h; cases h), ?_⟩
      exact hoare_callA (k := .local) (funSpec_true _) fun s _ hs _ _ _ v st _ _ _ =>
        qf_none (fl_drop hs (fun y hy => lk_set_ne _ v (Ne.symm hy)))
  | .call none f args, L, B, L', h => by
      simp only [costF] at h
      obtain ⟨bf, hf, hbl⟩ := Option.map_eq_some_iff.mp h
      simp only [Prod.mk.injEq] at hbl
      obtain ⟨rfl, rfl⟩ := hbl
      obtain ⟨Pre, hPre, hpre⟩ := price_calleeF tU tC htU htC hf
      refine ⟨Inv.costP_call (Bh := 0) hPre (fun s _ hs vs hvs callee => hpre s hs vs hvs callee)
        (by intro _ _ _ _ h; cases h), ?_⟩
      exact hoare_tailCall (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ => qf_ret
  | .while c body, L, B, L', h => by
      simp only [costF] at h
      split at h
      · rename_i i n hm
        have hc := matchL_eq hm
        simp only at hc
        subst hc
        split at h
        · rename_i hcond
          simp only [Bool.and_eq_true, decide_eq_true_eq] at hcond
          split at h
          · rename_i Bb Lb' hb
            simp only [Option.some.injEq, Prod.mk.injEq] at h
            obtain ⟨rfl, rfl⟩ := h
            obtain ⟨cb, hb'⟩ := costF_sound tU tC htU htC body _ Bb Lb' hb
            obtain ⟨c1, h1⟩ := loop_upC hcond.1 hcond.2 cb hb'
            exact ⟨Inv.CostP.pre c1 (fun s _ hs => fl_sub hs (keepF_sub L body)),
              hoare_pre h1 (fun s _ hs => fl_sub hs (keepF_sub L body))⟩
          · cases h
        · cases h
      · rename_i i x hm
        have hc := matchL_eq hm
        simp only at hc
        subst hc
        split at h
        · rename_i bx hbx
          split at h
          · rename_i hcond
            simp only [Bool.and_eq_true, decide_eq_true_eq] at hcond
            split at h
            · rename_i Bb Lb' hb
              simp only [Option.some.injEq, Prod.mk.injEq] at h
              obtain ⟨rfl, rfl⟩ := h
              obtain ⟨cb, hb'⟩ := costF_sound tU tC htU htC body _ Bb Lb' hb
              obtain ⟨c1, h1⟩ := loop_upLt (bndOf_mem hbx) hcond.1 hcond.2 cb hb'
              exact ⟨Inv.CostP.pre c1 (fun s _ hs => fl_sub hs (keepF_sub L body)),
                hoare_pre h1 (fun s _ hs => fl_sub hs (keepF_sub L body))⟩
            · cases h
          · cases h
        · cases h
      · rename_i i x hm
        have hc := matchL_eq hm
        simp only at hc
        subst hc
        split at h
        · rename_i bx hbx
          split at h
          · rename_i hcond
            simp only [Bool.and_eq_true, decide_eq_true_eq] at hcond
            split at h
            · rename_i Bb Lb' hb
              simp only [Option.some.injEq, Prod.mk.injEq] at h
              obtain ⟨rfl, rfl⟩ := h
              obtain ⟨cb, hb'⟩ := costF_sound tU tC htU htC body _ Bb Lb' hb
              obtain ⟨c1, h1⟩ := loop_upLe (bndOf_mem hbx) hcond.1 hcond.2 cb hb'
              exact ⟨Inv.CostP.pre c1 (fun s _ hs => fl_sub hs (keepF_sub L body)),
                hoare_pre h1 (fun s _ hs => fl_sub hs (keepF_sub L body))⟩
            · cases h
          · cases h
        · cases h
      · rename_i i hm
        have hc := matchL_eq hm
        simp only at hc
        subst hc
        split at h
        · rename_i bi hbi
          split at h
          · rename_i hcond
            simp only [Bool.and_eq_true, decide_eq_true_eq] at hcond
            split at h
            · rename_i Bb Lb' hb
              simp only [Option.some.injEq, Prod.mk.injEq] at h
              obtain ⟨rfl, rfl⟩ := h
              obtain ⟨cb, hb'⟩ := costF_sound tU tC htU htC body _ Bb Lb' hb
              obtain ⟨c1, h1⟩ := loop_down hcond.1 hcond.2 cb hb'
              have hpre : ∀ s : PanSemStateFiniteExact 64 σ, FL s L → FL s ((Fact.v i, bi) :: keepF L body) := by
                intro s hs f hf
                simp only [List.mem_cons] at hf
                rcases hf with rfl | hf
                · exact hs _ (bndOf_mem hbi)
                · exact hs f (keepF_sub L body f hf)
              exact ⟨Inv.CostP.pre c1 (fun s _ hs => hpre s hs), hoare_pre h1 (fun s _ hs => hpre s hs)⟩
            · cases h
          · cases h
        · cases h
      · rename_i i x hm
        have hc := matchL_eq hm
        simp only at hc
        subst hc
        split at h
        · rename_i b hbd
          split at h
          · rename_i hcond
            simp only [Bool.and_eq_true, decide_eq_true_eq] at hcond
            split at h
            · rename_i Bb Lb' hb
              simp only [Option.some.injEq, Prod.mk.injEq] at h
              obtain ⟨rfl, rfl⟩ := h
              obtain ⟨cb, hb'⟩ := costF_sound tU tC htU htC body _ Bb Lb' hb
              obtain ⟨c1, h1⟩ := loop_upSub hcond.1.1 hcond.1.2 hcond.2 cb hb'
              have hpre : ∀ s : PanSemStateFiniteExact 64 σ, FL s L → FL s ((Fact.d x i, b) :: keepF L body) := by
                intro s hs f hf
                simp only [List.mem_cons] at hf
                rcases hf with rfl | hf
                · exact hs _ (bndOf_mem hbd)
                · exact hs f (keepF_sub L body f hf)
              exact ⟨Inv.CostP.pre c1 (fun s _ hs => hpre s hs), hoare_pre h1 (fun s _ hs => hpre s hs)⟩
            · cases h
          · cases h
        · cases h
      · cases h
  | .tick, L, B, L', h | .break, L, B, L', h | .continue, L, B, L', h | .annot _ _, L, B, L', h
  | .primitive _ _ _, L, B, L', h | .store32 _ _, L, B, L', h | .extCall _ _ _ _ _, L, B, L', h
  | .raise _ _, L, B, L', h | .shMemLoad _ _ _ _, L, B, L', h | .shMemStore _ _ _, L, B, L', h
  | .assign .global _ _, L, B, L', h | .call (some (_, some _)) _ _, L, B, L', h
  | .call (some (some (.global, _), none)) _ _, L, B, L', h => by simp [costF] at h

end InitECandidate.Solver.KeyF
