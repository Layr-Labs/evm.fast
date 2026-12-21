import InitECandidate.Solver.RvBound.LoopCost
import Flapjack.Pancake.Proofs.LoopLive.Optimise

/-!
# `optimiseHOL` (`loop_call` + `loop_live` + `mark_all`) preserves `loopRvBudget`

Proves `loopRvBudget_optimise`: for every non-error, non-break, non-continue, non-`none`
execution of a Loop program `prog`, `loopRvBudget Sc Sl Sr (optimiseHOL prog) s = loopRvBudget Sc Sl Sr prog s`.
-/

set_option autoImplicit false

namespace InitECandidate.Solver.RvBound

open Flapjack Flapjack.LoopSemStateFiniteExact Flapjack.Compiler.Encoders.Asm

section
variable {width : Nat} [NeZero width] {F : Type}
variable (Sc Sl Sr : Nat)

/-- `markAllHOL` preserves `loopRvBudget` unconditionally. -/
theorem loopRvBudget_markAll :
    ∀ (prog : HolLoopProg width) (s : LoopSemStateFiniteExact width F),
      loopRvBudget Sc Sl Sr (markAllHOL prog).1 s = loopRvBudget Sc Sl Sr prog s := by
  intro prog s
  induction hcl : (s.clock, sizeOf prog) using
      (Prod.lex Nat.lt_wfRel Nat.lt_wfRel).wf.induction generalizing prog s with
  | _ mm ih =>
  subst hcl
  have ih' : ∀ q u,
      Prod.Lex (· < ·) (· < ·) (u.clock, sizeOf q) (s.clock, sizeOf prog) →
      loopRvBudget Sc Sl Sr (markAllHOL q).1 u = loopRvBudget Sc Sl Sr q u :=
    fun q u hlt => ih _ hlt q u rfl
  cases prog with
  | seq c1 c2 =>
    have hseq : loopRvBudget Sc Sl Sr (.seq (markAllHOL c1).1 (markAllHOL c2).1) s =
        loopRvBudget Sc Sl Sr (.seq c1 c2) s := by
      rw [loopRvBudget_seq_eq, loopRvBudget_seq_eq]
      have he1 : evaluate (markAllHOL c1).1 s = evaluate c1 s :=
        mark_correct c1 s _ _ rfl
      rw [he1]
      have hb1 := ih' c1 s (Prod.Lex.right _ (by simp; omega))
      rcases h1 : evaluate c1 s with ⟨r1, s1⟩
      cases r1 with
      | some _ => exact hb1
      | none =>
        have hclk1 := evaluate_clock_snd c1 s; rw [h1] at hclk1
        have hlt2 : Prod.Lex (· < ·) (· < ·) (s1.clock, sizeOf c2)
            (s.clock, sizeOf (HolLoopProg.seq c1 c2)) := by
          rcases Nat.lt_or_eq_of_le hclk1 with hlt | heq
          · exact Prod.Lex.left _ _ hlt
          · exact heq ▸ Prod.Lex.right _ (by simp; omega)
        simp only [hb1, ih' c2 s1 hlt2]
    simp only [markAllHOL]
    split
    · rw [loopRvBudget_mark]; exact hseq
    · exact hseq
  | ite cmp r1 ri c1 c2 live =>
    have hite : loopRvBudget Sc Sl Sr (.ite cmp r1 ri (markAllHOL c1).1 (markAllHOL c2).1 live) s =
        loopRvBudget Sc Sl Sr (.ite cmp r1 ri c1 c2 live) s := by
      rw [loopRvBudget.eq_def, loopRvBudget.eq_def]; simp only
      cases sptLookup r1 s.locals with
      | none => rfl
      | some x =>
        cases getVarImm ri s with
        | none => simp
        | some y =>
          cases x with
          | loc _ _ => simp
          | word wx =>
            cases y with
            | loc _ _ => simp
            | word wy =>
              simp only
              split
              · exact ih' c1 s (Prod.Lex.right _ (by simp; omega))
              · exact ih' c2 s (Prod.Lex.right _ (by simp; omega))
    simp only [markAllHOL]
    split
    · rw [loopRvBudget_mark]; exact hite
    · exact hite
  | mark body =>
    simp only [markAllHOL, loopRvBudget_mark]
    exact ih' body s (Prod.Lex.right _ (by simp))
  | loop liveIn body liveOut =>
    simp only [markAllHOL]
    rw [loopRvBudget_loop_eq, loopRvBudget_loop_eq]
    rcases hcr : cutRes liveIn (none, s) with ⟨r0, s1⟩
    cases r0 with
    | some _ => rfl
    | none =>
      simp only
      have hs1 := cutRes_none_clock hcr
      have heB : evaluate (markAllHOL body).1 s1 = evaluate body s1 := mark_correct body s1 _ _ rfl
      rw [heB]
      have hbB := ih' body s1 (Prod.Lex.left _ _ hs1)
      rcases hb : evaluate body s1 with ⟨rb, s2⟩
      have hs2 : s2.clock < s.clock := by
        have := evaluate_clock_snd body s1; rw [hb] at this; dsimp only at this; omega
      have hbL : loopRvBudget Sc Sl Sr (.loop liveIn (markAllHOL body).1 liveOut) s2 =
          loopRvBudget Sc Sl Sr (.loop liveIn body liveOut) s2 := by
        simpa [markAllHOL] using ih' (.loop liveIn body liveOut) s2 (Prod.Lex.left _ _ hs2)
      cases rb with
      | none =>
        by_cases h0 : s2.clock = 0 <;> simp [h0, hbB, hbL]
      | some v =>
        cases v with
        | «continue» n =>
          cases n with
          | zero => by_cases h0 : s2.clock = 0 <;> simp [h0, hbB, hbL]
          | succ _ => exact hbB
        | _ => exact hbB
  | call ret dest args handler =>
    cases handler with
    | none => simp [markAllHOL]
    | some hd =>
      rcases hd with ⟨e, h, r, lo⟩
      have hP : loopRvBudget Sc Sl Sr (.call ret dest args (some (e, (markAllHOL h).1, (markAllHOL r).1, lo))) s =
          loopRvBudget Sc Sl Sr (.call ret dest args (some (e, h, r, lo))) s := by
        rw [loopRvBudget_call_eq, loopRvBudget_call_eq]
        cases getVars args s with
        | none => rfl
        | some av =>
          simp only
          cases findCode dest av s.code with
          | none => rfl
          | some ep =>
            rcases ep with ⟨env, pr⟩
            cases ret with
            | none => rfl
            | some rl =>
              rcases rl with ⟨ns, live⟩
              simp only
              by_cases hnd : ¬ ns.Nodup
              · simp [hnd]
              simp only [hnd, ↓reduceIte]
              rcases hcr : cutRes live (none, s) with ⟨r0, s1⟩
              cases r0 with
              | some _ => rfl
              | none =>
                simp only
                have hs1 := cutRes_none_clock hcr
                rcases hcal : evaluate pr { s1 with locals := env } with ⟨rc, st⟩
                have hst : st.clock < s.clock := by
                  have := evaluate_clock_snd pr { s1 with locals := env }; rw [hcal] at this; dsimp only at this; omega
                cases rc with
                | none => rfl
                | some rv =>
                  cases rv with
                  | result retvs =>
                    simp only
                    by_cases hlen : retvs.length ≠ ns.length
                    · simp [hlen]
                    · simp only [hlen, ↓reduceIte]
                      have h1 := ih' r (setVars ns retvs { st with locals := s1.locals })
                        (Prod.Lex.left _ _ (by simp [setVars]; exact hst))
                      simp only [h1]
                  | exception exn =>
                    simp only
                    have h1 := ih' h (setVar e exn { st with locals := s1.locals })
                      (Prod.Lex.left _ _ (by simp [setVar]; exact hst))
                    simp only [h1]
                  | _ => rfl
      simp only [markAllHOL]
      split
      · rw [loopRvBudget_mark]; exact hP
      · exact hP
  | _ => simp [markAllHOL, loopRvBudget]

private theorem sptLookup_sptListDelete_not_mem {α : Type} :
    ∀ (ns : List Nat) (t : Spt α) (k : Nat),
      k ∉ ns → sptLookup k (sptListDelete ns t) = sptLookup k t
  | [], _, _, _ => rfl
  | a :: as, t, k, hk => by
      simp only [List.mem_cons, not_or] at hk
      simp only [sptListDelete]
      rw [sptLookup_sptListDelete_not_mem as _ k hk.2, sptLookup_sptDelete, if_neg hk.1]

private theorem sptLookup_sptAlistInsert_mem_eq {α : Type} :
    ∀ (ns : List Nat) (vs : List α) (m1 m2 : Spt α) (k : Nat),
      vs.length = ns.length → k ∈ ns →
      sptLookup k (LoopSemStateFiniteExact.sptAlistInsert ns vs m1) =
        sptLookup k (LoopSemStateFiniteExact.sptAlistInsert ns vs m2)
  | [], _, _, _, _, _, hk => by cases hk
  | a :: as, [], _, _, _, hlen, _ => by simp at hlen
  | a :: as, v :: vs, m1, m2, k, hlen, hk => by
      simp only [LoopSemStateFiniteExact.sptAlistInsert, sptLookup_sptInsert]
      by_cases hka : k = a
      · simp [hka]
      · simp only [hka, ↓reduceIte]
        have hkm : k ∈ as := by simp [hka] at hk; exact hk
        exact sptLookup_sptAlistInsert_mem_eq as vs m1 m2 k (by simpa using hlen) hkm

private theorem sptSubsetLive_of_sub_inter {α : Type} (sloc locals : Spt α)
    (live pre r : NumSet)
    (hsubL : sptSubsetLive live sloc)
    (hsub : sptSubspt (sptInter sloc (sptUnion pre (sptInter live r))) locals) :
    sptSubsetLive (sptInter live r) locals := by
  intro k hk
  have hkl : (sptLookup k live).isSome = true := by
    simp only [sptMem, sptDomain, sptLookup_sptInter] at hk
    cases hl1 : sptLookup k live with
    | none => rw [hl1] at hk; simp at hk
    | some _ => rfl
  have hks := hsubL k hkl
  have hm : sptMem k (sptInter sloc (sptUnion pre (sptInter live r))) := by
    have hkr : (sptLookup k (sptInter live r)).isSome = true := hk
    simp only [sptMem, sptDomain] at hks ⊢
    rw [sptLookup_sptInter, sptLookup_sptUnion]
    cases sptLookup k pre <;> simp [hkr, hks]
  exact (hsub k hm).1

private theorem cutRes_eq_none_iff {width : Nat} [NeZero width] {F : Type}
    (live : NumSet) (s s1c : LoopSemStateFiniteExact width F) :
    cutRes live (none, s) = (none, s1c) ↔
    sptSubsetLive live s.locals ∧ s.clock ≠ 0 ∧ s1c = decClock { s with locals := sptInter s.locals live } := by
  constructor
  · intro hcr
    unfold cutRes at hcr; simp only at hcr
    cases hcs : cutState live s with
    | none => simp [hcs] at hcr
    | some cs =>
      simp only [hcs] at hcr
      unfold cutState at hcs; split at hcs
      · cases hcs
        by_cases hz : s.clock = 0
        · simp [hz] at hcr
        · simp only [hz, ↓reduceIte, Prod.mk.injEq, true_and] at hcr
          exact ⟨‹_›, hz, hcr.symm⟩
      · cases hcs
  · rintro ⟨hsub, hsz, rfl⟩
    unfold cutRes; simp only
    rw [cutState_of_subset live s hsub]; simp [hsz]

private theorem sptSubspt_lookup {α : Type} {a b : Spt α} {l : NumSet}
    (h : sptSubspt (sptInter a l) b) {k : Nat} (hl : (sptLookup k l).isSome = true)
    {v : α} (ha : sptLookup k a = some v) : sptLookup k b = some v := by
  have hm : sptMem k (sptInter a l) := by
    simp [sptMem, sptDomain, sptLookup_sptInter, hl, ha]
  have hsub := h k hm
  simpa [sptLookup_sptInter, hl, ha] using hsub.2

private theorem sptSubspt_inter_subset {α : Type} {a b : Spt α} {l1 l2 : NumSet}
    (h : sptSubspt (sptInter a l2) b) (hsub : ∀ k, (sptLookup k l1).isSome = true → (sptLookup k l2).isSome = true) :
    sptSubspt (sptInter a l1) b := by
  intro k hk
  have hl1 : (sptLookup k l1).isSome = true := by
    simp only [sptMem, sptDomain, sptLookup_sptInter] at hk
    split at hk <;> simp_all
  have hl2 := hsub k hl1
  have hm2 : sptMem k (sptInter a l2) := by
    simp only [sptMem, sptDomain, sptLookup_sptInter, hl1, hl2, ↓reduceIte] at hk ⊢; exact hk
  obtain ⟨hb, heq⟩ := h k hm2
  refine ⟨hb, ?_⟩
  simp only [sptLookup_sptInter, hl1, hl2, ↓reduceIte] at heq ⊢
  exact heq

set_option maxHeartbeats 800000 in
/-- `shrinkHOL` preserves `loopRvBudget` on every non-error execution under the `loopLive`
live-locals relation. -/
theorem loopRvBudget_shrink :
    ∀ (prog : HolLoopProg width) (s : LoopSemStateFiniteExact width F)
      (res : Option (LoopResultExact width)) (s1 : LoopSemStateFiniteExact width F)
      (lt : List (NumSet × NumSet)) (locals : Spt (WordLocW width))
      (prog1 : HolLoopProg width) (l1 l0 : NumSet),
      evaluate prog s = (res, s1) ∧ res ≠ some .error ∧ shrinkHOL lt prog l0 = (prog1, l1) ∧
        sptSubspt (sptInter s.locals l1) locals →
      loopRvBudget Sc Sl Sr prog1 { s with locals := locals } = loopRvBudget Sc Sl Sr prog s := by
  intro prog s
  induction hcl : (s.clock, sizeOf prog) using
      (Prod.lex Nat.lt_wfRel Nat.lt_wfRel).wf.induction generalizing prog s with
  | _ mm ih =>
  subst hcl
  have ih' : ∀ q u rq uq lt' locs' q1 l1' l0',
      Prod.Lex (· < ·) (· < ·) (u.clock, sizeOf q) (s.clock, sizeOf prog) →
      evaluate q u = (rq, uq) ∧ rq ≠ some .error ∧ shrinkHOL lt' q l0' = (q1, l1') ∧
        sptSubspt (sptInter u.locals l1') locs' →
      loopRvBudget Sc Sl Sr q1 { u with locals := locs' } = loopRvBudget Sc Sl Sr q u :=
    fun q u rq uq lt' locs' q1 l1' l0' hlt h => ih _ hlt q u rfl rq uq lt' locs' q1 l1' l0' h
  rintro res s1 lt locals prog1 l1 l0 ⟨hev, hne, hsh, hsub⟩
  cases prog with
  | skip | fail | primitive _ _ _ | arith _ | store _ _ | setGlobal _ _ | load32 _ _ | loadByte _ _
  | store32 _ _ | storeByte _ _ | «break» _ | «continue» _ | «return» _ | tick | ffi _ _ _ _ _ _ =>
    simp only [shrinkHOL, Prod.mk.injEq] at hsh
    obtain ⟨rfl, rfl⟩ := hsh
    simp [loopRvBudget]
  | assign n e =>
    simp only [shrinkHOL] at hsh
    split at hsh <;> (simp only [Prod.mk.injEq] at hsh; obtain ⟨rfl, rfl⟩ := hsh; simp [loopRvBudget])
  | locValue n m =>
    simp only [shrinkHOL] at hsh
    split at hsh <;> (simp only [Prod.mk.injEq] at hsh; obtain ⟨rfl, rfl⟩ := hsh; simp [loopRvBudget])
  | raise _ =>
    simp only [shrinkHOL, Prod.mk.injEq] at hsh; obtain ⟨rfl, rfl⟩ := hsh; simp [loopRvBudget]
  | shMem _ _ _ =>
    simp only [shrinkHOL, Prod.mk.injEq] at hsh; obtain ⟨rfl, rfl⟩ := hsh; simp [loopRvBudget]
  | mark p =>
    simp only [shrinkHOL] at hsh
    rw [evaluate] at hev
    rw [loopRvBudget_mark]
    exact ih' p s res s1 lt locals prog1 l1 l0 (Prod.Lex.right _ (by simp)) ⟨hev, hne, hsh, hsub⟩
  | seq c1 c2 =>
    simp only [shrinkHOL] at hsh
    rcases hsh2 : shrinkHOL lt c2 l0 with ⟨p2', l2'⟩
    rcases hsh1 : shrinkHOL lt c1 l2' with ⟨p1', l1'⟩
    simp only [hsh2, hsh1, Prod.mk.injEq] at hsh
    obtain ⟨rfl, rfl⟩ := hsh
    rw [evaluate_seq] at hev
    rcases he1 : evaluate c1 s with ⟨r1, s1'⟩
    rw [he1] at hev
    have hr1ne : r1 ≠ some .error := by
      rintro rfl; simp only [Prod.mk.injEq] at hev; exact hne hev.1.symm
    obtain ⟨nl1, he1', hpost1⟩ := loopLive_compile_correct c1 s r1 s1' lt locals p1' l1' l2'
      ⟨he1, hr1ne, hsh1, hsub⟩
    have hb1 := ih' c1 s r1 s1' lt locals p1' l1' l2' (Prod.Lex.right _ (by simp; omega))
      ⟨he1, hr1ne, hsh1, hsub⟩
    rw [loopRvBudget_seq_eq, loopRvBudget_seq_eq, he1, he1']
    cases r1 with
    | some _ => exact hb1
    | none =>
      have hc1 := evaluate_clock_snd c1 s; rw [he1] at hc1
      have hlt2 : Prod.Lex (· < ·) (· < ·) (s1'.clock, sizeOf c2)
          (s.clock, sizeOf (HolLoopProg.seq c1 c2)) := by
        rcases Nat.lt_or_eq_of_le hc1 with hlt | heq
        · exact Prod.Lex.left _ _ hlt
        · exact heq ▸ Prod.Lex.right _ (by simp; omega)
      have hb2 := ih' c2 s1' res s1 lt nl1 p2' l2' l0 hlt2 ⟨hev, hne, hsh2, hpost1⟩
      simp only [hb1, hb2]
  | ite cmp r1 ri c1 c2 live =>
    rw [shrinkHOL.eq_def] at hsh; simp only at hsh
    rcases hsh1 : shrinkHOL lt c1 (sptInter l0 live) with ⟨p1', l1'⟩
    rcases hsh2 : shrinkHOL lt c2 (sptInter l0 live) with ⟨p2', l2'⟩
    simp only [hsh1, hsh2, Prod.mk.injEq] at hsh
    obtain ⟨rfl, rfl⟩ := hsh
    rw [evaluate] at hev
    rw [loopRvBudget.eq_def, loopRvBudget.eq_def]; simp only
    cases hx : sptLookup r1 s.locals with
    | none => simp [hx] at hev; exact absurd hev.1.symm hne
    | some xv =>
      cases xv with
      | loc _ _ => simp [hx] at hev; exact absurd hev.1.symm hne
      | word x =>
        have hxr1 : sptLookup r1 locals = some (.word x) :=
          sptSubspt_lookup hsub (by simp [sptLookup_sptInsert]) hx
        cases hy : LoopSemStateFiniteExact.getVarImm ri s with
        | none => simp [hx, hy] at hev; exact absurd hev.1.symm hne
        | some yv =>
          cases yv with
          | loc _ _ => simp [hx, hy] at hev; exact absurd hev.1.symm hne
          | word y =>
            have hyr : LoopSemStateFiniteExact.getVarImm ri { s with locals := locals } = some (.word y) := by
              cases ri with
              | imm w => simpa [LoopSemStateFiniteExact.getVarImm] using hy
              | reg r2 =>
                simp only [LoopSemStateFiniteExact.getVarImm] at hy ⊢
                exact sptSubspt_lookup hsub
                  (by simp only [sptLookup_sptInsert, sptLookup_sptUnion]; by_cases h : r2 = r1 <;> simp [h]) hy
            rw [hxr1, hyr]
            simp only [hx, hy] at hev ⊢
            by_cases hc : wordCmpHOL cmp x y = true
            · simp only [hc, ↓reduceIte] at hev ⊢
              rcases hc1 : evaluate c1 s with ⟨rc1, sc1⟩
              rw [hc1] at hev
              have hrc1ne : rc1 ≠ some .error := by
                rintro rfl; simp [cutRes] at hev; exact hne hev.1.symm
              have hsub1 : sptSubspt (sptInter s.locals l1') locals :=
                sptSubspt_inter_subset hsub (fun k hk => by
                  simp only [sptLookup_sptInsert, sptLookup_sptUnion]
                  split; · rfl
                  · cases hA : sptLookup k (match ri with | .reg r => sptInsert r () .ln | _ => .ln) <;>
                      cases hB : sptLookup k l1' <;> simp_all)
              exact ih' c1 s rc1 sc1 lt locals p1' l1' (sptInter l0 live)
                (Prod.Lex.right _ (by simp; omega)) ⟨hc1, hrc1ne, hsh1, hsub1⟩
            · simp only [hc, Bool.false_eq_true, ↓reduceIte] at hev ⊢
              rcases hc2 : evaluate c2 s with ⟨rc2, sc2⟩
              rw [hc2] at hev
              have hrc2ne : rc2 ≠ some .error := by
                rintro rfl; simp [cutRes] at hev; exact hne hev.1.symm
              have hsub2 : sptSubspt (sptInter s.locals l2') locals :=
                sptSubspt_inter_subset hsub (fun k hk => by
                  simp only [sptLookup_sptInsert, sptLookup_sptUnion]
                  split; · rfl
                  · cases hA : sptLookup k (match ri with | .reg r => sptInsert r () .ln | _ => .ln) <;>
                      cases hB : sptLookup k l1' <;> cases hC : sptLookup k l2' <;> simp_all)
              exact ih' c2 s rc2 sc2 lt locals p2' l2' (sptInter l0 live)
                (Prod.Lex.right _ (by simp; omega)) ⟨hc2, hrc2ne, hsh2, hsub2⟩
  | loop liveIn body liveOut =>
    have hshOrig := hsh
    simp only [shrinkHOL] at hsh
    -- Unified treatment of the fixedpoint=some and fixedpoint=none branches:
    have hbodyShrink : ∃ liveIn' l2t body' lbody',
        prog1 = .loop liveIn' body' (sptInter liveOut l0) ∧
        l1 = liveIn' ∧
        (∀ k, (sptLookup k liveIn').isSome = true → (sptLookup k liveIn).isSome = true) ∧
        shrinkHOL ((liveIn', l2t) :: lt) body (sptUnion liveIn (sptInter liveOut l0)) =
          (body', lbody') ∧
        (∀ k, (sptLookup k lbody').isSome = true → (sptLookup k liveIn).isSome = true →
          (sptLookup k liveIn').isSome = true) := by
      cases hfp : fixedpointHOL lt liveIn .ln (sptUnion liveIn (sptInter liveOut l0)) body with
      | some bl =>
        rcases bl with ⟨b', l0'⟩
        simp only [hfp, Prod.mk.injEq] at hsh
        obtain ⟨rfl, rfl⟩ := hsh
        have hshr := fixedpoint_thm lt liveIn .ln (sptUnion liveIn (sptInter liveOut l0)) body l0' b' hfp
        refine ⟨sptInter liveIn l0', sptUnion liveIn (sptInter liveOut l0), b', l0', rfl, rfl, ?_, hshr, ?_⟩
        · intro k hk; simp only [sptLookup_sptInter] at hk; split at hk <;> simp_all
        · intro k hk1 hk2; simp [sptLookup_sptInter, hk1, hk2]
      | none =>
        simp only [hfp] at hsh
        rcases hsb : shrinkHOL ((liveIn, sptInter liveOut l0) :: lt) body
            (sptUnion liveIn (sptInter liveOut l0)) with ⟨b', lb'⟩
        simp only [hsb, Prod.mk.injEq] at hsh
        obtain ⟨rfl, rfl⟩ := hsh
        exact ⟨liveIn, sptInter liveOut l0, b', lb', rfl, rfl, fun _ h => h, hsb, fun _ _ h => h⟩
    obtain ⟨liveIn', l2t, body', lbody', rfl, heql1, hliveSub, hshrB, hlbSub⟩ := hbodyShrink
    subst l1
    rw [evaluate] at hev
    rw [loopRvBudget_loop_eq, loopRvBudget_loop_eq]
    rcases hcr : cutRes liveIn (none, s) with ⟨rc, s1c⟩
    rw [hcr] at hev
    cases rc with
    | some v =>
      by_cases hto : v = .timeOut
      · subst hto
        have hs0 : s.clock = 0 := by
          unfold cutRes at hcr; simp only at hcr
          cases hcs : cutState liveIn s with
          | none => simp [hcs] at hcr
          | some cs =>
            simp only [hcs] at hcr; have := cutState_clock hcs
            by_cases h0 : cs.clock = 0
            · omega
            · simp [h0] at hcr
        have hcr' : (cutRes liveIn' (none, { s with locals := locals })).1 ≠ none := by
          unfold cutRes; simp only
          cases hcs' : cutState liveIn' { s with locals := locals } with
          | none => simp
          | some cs' =>
            have := cutState_clock hcs'; simp [this, hs0]
        cases hcr2 : cutRes liveIn' (none, { s with locals := locals }) with
        | mk r2 _ => cases r2 with | none => exact absurd rfl (by rw [hcr2] at hcr'; exact hcr') | some _ => rfl
      · exfalso
        unfold cutRes at hcr; simp only at hcr
        cases hcs : cutState liveIn s with
        | none =>
          simp only [hcs, Prod.mk.injEq] at hcr
          obtain ⟨hv, _⟩ := hcr
          rw [← hv] at hev
          simp only [Prod.mk.injEq] at hev
          exact hne hev.1.symm
        | some cs =>
          simp only [hcs] at hcr
          by_cases h0 : cs.clock = 0
          · simp only [h0, ↓reduceIte, Prod.mk.injEq] at hcr; exact hto (Option.some.inj hcr.1.symm)
          · simp [h0] at hcr
    | none =>
      have ⟨hsubL, hsz, hs1eq⟩ : sptSubsetLive liveIn s.locals ∧ s.clock ≠ 0 ∧
          s1c = decClock { s with locals := sptInter s.locals liveIn } := by
        unfold cutRes at hcr; simp only at hcr
        cases hcs : cutState liveIn s with
        | none => simp [hcs] at hcr
        | some cs =>
          simp only [hcs] at hcr
          unfold cutState at hcs; split at hcs
          · cases hcs
            by_cases hz : s.clock = 0
            · simp [hz] at hcr
            · simp only [hz, ↓reduceIte, Prod.mk.injEq, true_and] at hcr
              exact ⟨‹_›, hz, hcr.symm⟩
          · cases hcs
      subst hs1eq
      have hsubL' : sptSubsetLive liveIn' locals := by
        intro k hk
        have hkl := hliveSub k hk
        have hmem : sptMem k (sptInter s.locals liveIn') := by
          have := hsubL k hkl
          simp only [sptMem, sptDomain] at hk this ⊢
          simp only [sptLookup_sptInter, hk, ↓reduceIte]
          exact this
        exact (hsub k hmem).1
      have hcr' : cutRes liveIn' (none, { s with locals := locals }) =
          (none, decClock { s with locals := sptInter locals liveIn' }) := by
        unfold cutRes; simp only
        rw [cutState_of_subset liveIn' { s with locals := locals } hsubL']
        simp [hsz]
      rw [hcr']
      simp only at hev ⊢
      have hsubB : sptSubspt (sptInter (decClock { s with locals := sptInter s.locals liveIn }).locals lbody')
          (decClock { s with locals := sptInter locals liveIn' }).locals := by
        intro k hk
        simp only [decClock, sptMem, sptDomain, sptLookup_sptInter] at hk ⊢
        split at hk
        · rename_i hlb
          split at hk
          · rename_i hli
            have hli' := hlbSub k hlb hli
            have hm : sptMem k (sptInter s.locals liveIn') := by
              simp [sptMem, sptDomain, sptLookup_sptInter, hli', hk]
            obtain ⟨hb, heq⟩ := hsub k hm
            simp only [sptLookup_sptInter, hli', hlb, hli, ↓reduceIte] at heq ⊢
            exact ⟨hb, heq⟩
          · simp at hk
        · simp at hk
      rcases heB : evaluate body (decClock { s with locals := sptInter s.locals liveIn }) with ⟨rb, s2⟩
      have hfix1 : fixClock (decClock { s with locals := sptInter s.locals liveIn })
          (evaluate body (decClock { s with locals := sptInter s.locals liveIn })) = (rb, s2) := by
        rw [fix_clock_evaluate, heB]
      rw [hfix1] at hev
      have hrbne : rb ≠ some .error := by
        rintro rfl; simp [LoopSemStateFiniteExact.exitLoop] at hev; exact hne hev.1.symm
      obtain ⟨nl2, heB', hpostB⟩ := loopLive_compile_correct body
        (decClock { s with locals := sptInter s.locals liveIn }) rb s2
        ((liveIn', l2t) :: lt) (sptInter locals liveIn') body' lbody'
        (sptUnion liveIn (sptInter liveOut l0)) ⟨heB, hrbne, hshrB, hsubB⟩
      have hdecEq : ({ decClock { s with locals := sptInter s.locals liveIn } with
          locals := sptInter locals liveIn' } : LoopSemStateFiniteExact width F) =
          decClock { s with locals := sptInter locals liveIn' } := rfl
      rw [hdecEq] at heB'
      rw [heB']
      have hbudB := ih' body (decClock { s with locals := sptInter s.locals liveIn }) rb s2
        ((liveIn', l2t) :: lt) (sptInter locals liveIn') body' lbody'
        (sptUnion liveIn (sptInter liveOut l0))
        (Prod.Lex.left _ _ (by simp [decClock]; omega)) ⟨heB, hrbne, hshrB, hsubB⟩
      rw [hdecEq] at hbudB
      have hs2clk : s2.clock < s.clock := by
        have := evaluate_clock_snd body (decClock { s with locals := sptInter s.locals liveIn })
        rw [heB] at this; simp [decClock] at this; omega
      have hreenter : sptSubspt (sptInter s2.locals liveIn') nl2 →
          evaluate (.loop liveIn body liveOut) s2 = (res, s1) →
          (if s2.clock = 0 then loopRvBudget Sc Sl Sr body' (decClock { s with locals := sptInter locals liveIn' })
           else loopRvBudget Sc Sl Sr body' (decClock { s with locals := sptInter locals liveIn' }) + (Sl + 2) +
             loopRvBudget Sc Sl Sr (.loop liveIn' body' (sptInter liveOut l0)) { s2 with locals := nl2 }) =
          (if s2.clock = 0 then loopRvBudget Sc Sl Sr body (decClock { s with locals := sptInter s.locals liveIn })
           else loopRvBudget Sc Sl Sr body (decClock { s with locals := sptInter s.locals liveIn }) + (Sl + 2) +
             loopRvBudget Sc Sl Sr (.loop liveIn body liveOut) s2) := by
        intro hsub2 hevL
        by_cases h0 : s2.clock = 0
        · simp [h0, hbudB]
        · simp only [h0, ↓reduceIte]
          have hbudL := ih' (.loop liveIn body liveOut) s2 res s1 lt nl2
            (.loop liveIn' body' (sptInter liveOut l0)) liveIn' l0
            (Prod.Lex.left _ _ hs2clk) ⟨hevL, hne, hshOrig, hsub2⟩
          rw [hbudB, hbudL]
      cases rb with
      | none =>
        have hsub2 : sptSubspt (sptInter s2.locals liveIn') nl2 :=
          sptSubspt_inter_subset hpostB (fun k hk => by
            have := hliveSub k hk
            simp only [sptLookup_sptUnion]
            cases hli : sptLookup k liveIn <;> simp_all)
        exact hreenter hsub2 hev
      | some v =>
        cases v with
        | «continue» n =>
          cases n with
          | zero =>
            simp only [sptOel] at hpostB
            exact hreenter hpostB hev
          | succ _ => exact hbudB
        | _ => exact hbudB
  | call ret dest argvars handler =>
    rw [evaluate] at hev
    rw [loopRvBudget_call_eq]
    cases hgv : getVars argvars s with
    | none => simp [hgv] at hev; exact absurd hev.1.symm hne
    | some argvals =>
      simp only [hgv] at hev ⊢
      cases hfc : findCode dest argvals s.code with
      | none => simp [hfc] at hev; exact absurd hev.1.symm hne
      | some ep =>
        rcases ep with ⟨env, pr⟩
        simp only [hfc] at hev ⊢
        have hgvSub : ∀ l', sptSubspt (sptInter s.locals (sptUnion (sptFromAList (argvars.map fun x => (x, ()))) l')) locals →
            getVars argvars { s with locals := locals } = some argvals := by
          intro l' hsu
          clear hev hsh hsub ih ih' hfc
          induction argvars generalizing argvals with
          | nil => simp [LoopSemStateFiniteExact.getVars] at hgv ⊢; exact hgv
          | cons a as ihA =>
            simp only [LoopSemStateFiniteExact.getVars] at hgv ⊢
            cases ha : sptLookup a s.locals with
            | none => simp [ha] at hgv
            | some va =>
              rw [ha] at hgv
              cases has : getVars as s with
              | none => simp [has] at hgv
              | some vas =>
                rw [has] at hgv; cases hgv
                have ha' : sptLookup a locals = some va :=
                  sptSubspt_lookup hsu (by simp [sptLookup_sptUnion, sptLookup_sptFromAList, sptAListLookup]) ha
                have hsu' : sptSubspt (sptInter s.locals (sptUnion (sptFromAList (as.map fun x => (x, ()))) l')) locals :=
                  sptSubspt_inter_subset hsu (fun k hk => by
                    simp only [sptLookup_sptUnion, sptLookup_sptFromAList] at hk ⊢
                    simp only [List.map, sptAListLookup]
                    by_cases hka : k = a <;> simp [hka, hk])
                rw [ha', ihA vas has hsu']; rfl
        cases ret with
        | none =>
          simp only [shrinkHOL, Prod.mk.injEq] at hsh
          obtain ⟨rfl, rfl⟩ := hsh
          by_cases hh : handler.isSome = true
          · simp [hh] at hev; exact absurd hev.1.symm hne
          have hhn : handler = none := by cases handler <;> simp_all
          subst hhn
          rw [loopRvBudget_call_eq, hgvSub l0 hsub]
          simp only [hfc, LoopSemStateFiniteExact.decClock]
        | some rl =>
          rcases rl with ⟨ns, live⟩
          by_cases hnd : ¬ ns.Nodup
          · simp [hnd] at hev; exact absurd hev.1.symm hne
          simp only [hnd, ↓reduceIte] at hev ⊢
          cases handler with
          | none =>
            simp only [shrinkHOL, Prod.mk.injEq] at hsh
            obtain ⟨rfl, rfl⟩ := hsh
            rw [loopRvBudget_call_eq, hgvSub _ hsub]
            simp only [hfc, hnd, ↓reduceIte]
            rcases hcr : cutRes live (none, s) with ⟨rc, s1c⟩
            rw [hcr] at hev
            cases rc with
            | some v =>
              by_cases hto : v = .timeOut
              · subst hto
                have hs0 : s.clock = 0 := by
                  unfold cutRes at hcr; simp only at hcr
                  cases hcs : cutState live s with
                  | none => simp [hcs] at hcr
                  | some cs =>
                    simp only [hcs] at hcr; have := cutState_clock hcs
                    by_cases h0 : cs.clock = 0
                    · omega
                    · simp [h0] at hcr
                cases hcr2 : cutRes (sptListDelete ns (sptInter l0 live)) (none, { s with locals := locals }) with
                | mk r2 _ =>
                  cases r2 with
                  | some _ => rfl
                  | none =>
                    exfalso; unfold cutRes at hcr2; simp only at hcr2
                    cases hcs2 : cutState (sptListDelete ns (sptInter l0 live)) { s with locals := locals } with
                    | none => rw [hcs2] at hcr2; simp at hcr2
                    | some cs2 => have := cutState_clock hcs2; rw [hcs2] at hcr2; simp [this, hs0] at hcr2
              · exfalso
                unfold cutRes at hcr; simp only at hcr
                cases hcs : cutState live s with
                | none =>
                  simp only [hcs, Prod.mk.injEq] at hcr
                  obtain ⟨hv, _⟩ := hcr
                  rw [← hv] at hev
                  simp only [Prod.mk.injEq] at hev; exact hne hev.1.symm
                | some cs =>
                  simp only [hcs] at hcr
                  by_cases h0 : cs.clock = 0
                  · simp only [h0, ↓reduceIte, Prod.mk.injEq] at hcr; exact hto (Option.some.inj hcr.1.symm)
                  · simp [h0] at hcr
            | none =>
              have ⟨hsubL, hsz, hs1eq⟩ : sptSubsetLive live s.locals ∧ s.clock ≠ 0 ∧
                  s1c = decClock { s with locals := sptInter s.locals live } := by
                unfold cutRes at hcr; simp only at hcr
                cases hcs : cutState live s with
                | none => simp [hcs] at hcr
                | some cs =>
                  simp only [hcs] at hcr
                  unfold cutState at hcs; split at hcs
                  · cases hcs
                    by_cases hz : s.clock = 0
                    · simp [hz] at hcr
                    · simp only [hz, ↓reduceIte, Prod.mk.injEq, true_and] at hcr; exact ⟨‹_›, hz, hcr.symm⟩
                  · cases hcs
              subst hs1eq
              have hsubL' : sptSubsetLive (sptListDelete ns (sptInter l0 live)) locals := by
                intro k hk
                have hdel_sub : ∀ (xs : List Nat) (t : NumSet),
                    (sptLookup k (sptListDelete xs t)).isSome = true → (sptLookup k t).isSome = true := by
                  intro xs
                  induction xs with
                  | nil => intro t h; exact h
                  | cons x xs ihX =>
                    intro t h
                    simp only [sptListDelete] at h
                    have := ihX (sptDelete x t) h
                    rw [sptLookup_sptDelete] at this
                    split at this <;> simp_all
                have hkl : (sptLookup k live).isSome = true := by
                  have h1 := hdel_sub ns (sptInter l0 live) hk
                  simp only [sptLookup_sptInter] at h1
                  cases hlk0 : sptLookup k l0 <;> simp [hlk0] at h1 ⊢
                  exact h1
                have hm : sptMem k (sptInter s.locals (sptUnion (sptFromAList (argvars.map fun x => (x, ())))
                    (sptListDelete ns (sptInter l0 live)))) := by
                  have := hsubL k hkl
                  simp only [sptMem, sptDomain] at hk this ⊢
                  rw [sptLookup_sptInter, sptLookup_sptUnion]
                  cases sptLookup k (sptFromAList (argvars.map fun x => (x, ()))) <;> simp [hk, this]
                exact (hsub k hm).1
              have hcr' : cutRes (sptListDelete ns (sptInter l0 live)) (none, { s with locals := locals }) =
                  (none, decClock { s with locals := sptInter locals (sptListDelete ns (sptInter l0 live)) }) := by
                unfold cutRes; simp only
                rw [cutState_of_subset _ { s with locals := locals } hsubL']; simp [hsz]
              rw [hcr']
              simp only [LoopSemStateFiniteExact.decClock]
          | some hd =>
            rcases hd with ⟨e, h, r, lo⟩
            simp only [shrinkHOL] at hsh
            rcases hshR : shrinkHOL lt r l0 with ⟨r', l2⟩
            rcases hshH : shrinkHOL lt h l0 with ⟨h', l3⟩
            simp only [hshR, hshH, Prod.mk.injEq] at hsh
            obtain ⟨rfl, rfl⟩ := hsh
            let l1' := sptInter live (sptUnion (sptListDelete ns l2) (sptDelete e l3))
            have hsub1 : sptSubspt (sptInter s.locals (sptUnion (sptFromAList (argvars.map fun x => (x, ()))) l1')) locals := hsub
            rw [loopRvBudget_call_eq, hgvSub l1' hsub1]
            simp only [hfc, hnd, ↓reduceIte]
            rcases hcr : cutRes live (none, s) with ⟨rc, s1c⟩
            rw [hcr] at hev
            cases rc with
            | some v =>
              by_cases hto : v = .timeOut
              · subst hto
                have hs0 : s.clock = 0 := by
                  unfold cutRes at hcr; simp only at hcr
                  cases hcs : cutState live s with
                  | none => simp [hcs] at hcr
                  | some cs =>
                    simp only [hcs] at hcr; have := cutState_clock hcs
                    by_cases h0 : cs.clock = 0
                    · omega
                    · simp [h0] at hcr
                cases hcr2 : cutRes l1' (none, { s with locals := locals }) with
                | mk r2 _ =>
                  cases r2 with
                  | some _ => rfl
                  | none =>
                    exfalso; unfold cutRes at hcr2; simp only at hcr2
                    cases hcs2 : cutState l1' { s with locals := locals } with
                    | none => rw [hcs2] at hcr2; simp at hcr2
                    | some cs2 => have := cutState_clock hcs2; rw [hcs2] at hcr2; simp [this, hs0] at hcr2
              · exfalso
                unfold cutRes at hcr; simp only at hcr
                cases hcs : cutState live s with
                | none =>
                  simp only [hcs, Prod.mk.injEq] at hcr
                  obtain ⟨hv, _⟩ := hcr
                  rw [← hv] at hev
                  simp only [Prod.mk.injEq] at hev; exact hne hev.1.symm
                | some cs =>
                  simp only [hcs] at hcr
                  by_cases h0 : cs.clock = 0
                  · simp only [h0, ↓reduceIte, Prod.mk.injEq] at hcr; exact hto (Option.some.inj hcr.1.symm)
                  · simp [h0] at hcr
            | none =>
              obtain ⟨hsubL, hsz, hs1eq⟩ := (cutRes_eq_none_iff live s s1c).mp hcr
              subst hs1eq
              have hsubL' : sptSubsetLive l1' locals :=
                sptSubsetLive_of_sub_inter s.locals locals live
                  (sptFromAList (argvars.map fun x => (x, ())))
                  (sptUnion (sptListDelete ns l2) (sptDelete e l3)) hsubL hsub1
              have hcr' : cutRes l1' (none, { s with locals := locals }) =
                  (none, decClock { s with locals := sptInter locals l1' }) :=
                (cutRes_eq_none_iff l1' { s with locals := locals } _).mpr ⟨hsubL', hsz, rfl⟩
              rw [hcr']
              dsimp only at hev ⊢
              have hstEq : ({ decClock { s with locals := sptInter locals l1' } with locals := env } :
                  LoopSemStateFiniteExact width F) =
                  { decClock { s with locals := sptInter s.locals live } with locals := env } := rfl
              rw [hstEq]
              rcases hcal : evaluate pr { decClock { s with locals := sptInter s.locals live } with locals := env } with ⟨rc, st⟩
              have hfix1 : fixClock { decClock { s with locals := sptInter s.locals live } with locals := env }
                  (evaluate pr { decClock { s with locals := sptInter s.locals live } with locals := env }) = (rc, st) := by
                rw [fix_clock_evaluate, hcal]
              rw [hfix1] at hev
              have hstclk : st.clock < s.clock := by
                have := evaluate_clock_snd pr { decClock { s with locals := sptInter s.locals live } with locals := env }
                rw [hcal] at this; simp [decClock] at this; omega
              cases rc with
              | none => rfl
              | some rv =>
                cases rv with
                | result retvs =>
                  simp only at hev ⊢
                  by_cases hlenR : retvs.length ≠ ns.length
                  · simp [hlenR]
                  simp only [hlenR, decClock, ↓reduceIte] at hev ⊢
                  rcases heR : evaluate r (setVars ns retvs { st with locals := sptInter s.locals live }) with ⟨rr, sr⟩
                  rw [heR] at hev
                  have hrrne : rr ≠ some .error := by
                    rintro rfl; simp [cutRes] at hev; exact hne hev.1.symm
                  have hsubR : sptSubspt (sptInter (setVars ns retvs { st with locals := sptInter s.locals live }).locals l2)
                      (setVars ns retvs { st with locals := sptInter locals l1' }).locals := by
                    intro k hk
                    simp only [setVars, sptMem, sptDomain, sptLookup_sptInter] at hk ⊢
                    split at hk
                    · rename_i hl2
                      by_cases hkm : k ∈ ns
                      · have hzip := sptLookup_sptAlistInsert_mem_eq ns retvs (sptInter s.locals live)
                          (sptInter locals l1') k (by omega) hkm
                        rw [hzip] at hk ⊢
                        exact ⟨hk, by rw [if_pos hl2]⟩
                      · rw [LoopSemStateFiniteExact.sptLookup_sptAlistInsert_not_mem k ns retvs _ hkm] at hk ⊢
                        rw [LoopSemStateFiniteExact.sptLookup_sptAlistInsert_not_mem k ns retvs _ hkm]
                        simp only [sptLookup_sptInter] at hk
                        split at hk
                        · rename_i hlive
                          have hdel : (sptLookup k (sptListDelete ns l2)).isSome = true := by
                            rw [sptLookup_sptListDelete_not_mem ns l2 k hkm]; exact hl2
                          have hl1k : (sptLookup k l1').isSome = true := by
                            simp only [l1', sptLookup_sptInter, sptLookup_sptUnion]
                            cases hld : sptLookup k (sptListDelete ns l2) with
                            | none => simp [hld] at hdel
                            | some _ => simp [hlive]
                          have hm : sptMem k (sptInter s.locals (sptUnion (sptFromAList (argvars.map fun x => (x, ()))) l1')) := by
                            simp only [sptMem, sptDomain, sptLookup_sptInter, sptLookup_sptUnion]
                            cases sptLookup k (sptFromAList (argvars.map fun x => (x, ()))) <;> simp [hl1k, hk]
                          obtain ⟨hb, heq⟩ := hsub1 k hm
                          simp only [sptLookup_sptInter, sptLookup_sptUnion] at heq
                          have heq' : sptLookup k locals = sptLookup k s.locals := by
                            cases hpf : sptLookup k (sptFromAList (argvars.map fun x => (x, ()))) <;>
                              simp [hpf, hl1k] at heq <;> exact heq
                          simp only [sptLookup_sptInter, hlive, hl1k, hl2, ↓reduceIte]
                          exact ⟨hb, heq'⟩
                        · simp at hk
                    · simp at hk
                  have hbudR := ih' r (setVars ns retvs { st with locals := sptInter s.locals live })
                    rr sr lt (setVars ns retvs { st with locals := sptInter locals l1' }).locals
                    r' l2 l0 (Prod.Lex.left _ _ (by simp [setVars]; exact hstclk))
                    ⟨heR, hrrne, hshR, hsubR⟩
                  have hEqR : ({ setVars ns retvs { st with locals := sptInter s.locals live } with
                      locals := (setVars ns retvs { st with locals := sptInter locals l1' }).locals } :
                      LoopSemStateFiniteExact width F) =
                      setVars ns retvs { st with locals := sptInter locals l1' } := rfl
                  rw [hEqR] at hbudR
                  rw [hbudR]
                | exception exn =>
                  simp only [decClock] at hev ⊢
                  rcases heH : evaluate h (setVar e exn { st with locals := sptInter s.locals live }) with ⟨rh, sh⟩
                  rw [heH] at hev
                  have hrhne : rh ≠ some .error := by
                    rintro rfl; simp [cutRes] at hev; exact hne hev.1.symm
                  have hsubH : sptSubspt (sptInter (setVar e exn { st with locals := sptInter s.locals live }).locals l3)
                      (setVar e exn { st with locals := sptInter locals l1' }).locals := by
                    intro k hk
                    simp only [setVar, sptMem, sptDomain, sptLookup_sptInter] at hk ⊢
                    split at hk
                    · rename_i hl3
                      by_cases hke : k = e
                      · subst hke; simp [sptLookup_sptInsert, hl3]
                      · simp only [sptLookup_sptInsert, hke, ↓reduceIte, sptLookup_sptInter] at hk ⊢
                        split at hk
                        · rename_i hlive
                          have hdel : (sptLookup k (sptDelete e l3)).isSome = true := by
                            rw [sptLookup_sptDelete]; simp [hke, hl3]
                          have hl1k : (sptLookup k l1').isSome = true := by
                            simp only [l1', sptLookup_sptInter, sptLookup_sptUnion]
                            cases sptLookup k (sptListDelete ns l2) <;> simp [hdel, hlive]
                          have hm : sptMem k (sptInter s.locals (sptUnion (sptFromAList (argvars.map fun x => (x, ()))) l1')) := by
                            simp only [sptMem, sptDomain, sptLookup_sptInter, sptLookup_sptUnion]
                            cases sptLookup k (sptFromAList (argvars.map fun x => (x, ()))) <;> simp [hl1k, hk]
                          obtain ⟨hb, heq⟩ := hsub1 k hm
                          simp only [sptLookup_sptInter, sptLookup_sptUnion] at heq
                          have heq' : sptLookup k locals = sptLookup k s.locals := by
                            cases hpf : sptLookup k (sptFromAList (argvars.map fun x => (x, ()))) <;>
                              simp [hpf, hl1k] at heq <;> exact heq
                          simp only [hl1k, hl3, hlive, ↓reduceIte]
                          exact ⟨hb, heq'⟩
                        · simp at hk
                    · simp at hk
                  have hbudH := ih' h (setVar e exn { st with locals := sptInter s.locals live })
                    rh sh lt (setVar e exn { st with locals := sptInter locals l1' }).locals
                    h' l3 l0 (Prod.Lex.left _ _ (by simp [setVar]; exact hstclk))
                    ⟨heH, hrhne, hshH, hsubH⟩
                  have hEqH : ({ setVar e exn { st with locals := sptInter s.locals live } with
                      locals := (setVar e exn { st with locals := sptInter locals l1' }).locals } :
                      LoopSemStateFiniteExact width F) =
                      setVar e exn { st with locals := sptInter locals l1' } := rfl
                  rw [hEqH] at hbudH
                  rw [hbudH]
                | _ => rfl

/-- `loopCallCompHOL` preserves `loopRvBudget` on every non-error execution under `labelsInHOL`. -/
theorem loopRvBudget_loopCall :
    ∀ (prog : HolLoopProg width) (s : LoopSemStateFiniteExact width F)
      (res : Option (LoopResultExact width)) (s1 : LoopSemStateFiniteExact width F)
      (l : Spt Nat) (p : HolLoopProg width) (nl : Spt Nat),
      evaluate prog s = (res, s1) ∧ res ≠ some .error ∧ loopCallCompHOL l prog = (p, nl) ∧
        labelsInHOL l s.locals →
      loopRvBudget Sc Sl Sr p s = loopRvBudget Sc Sl Sr prog s := by
  intro prog s
  induction hcl : (s.clock, sizeOf prog) using
      (Prod.lex Nat.lt_wfRel Nat.lt_wfRel).wf.induction generalizing prog s with
  | _ mm ih =>
  subst hcl
  have ih' : ∀ q u rq uq l' p' nl',
      Prod.Lex (· < ·) (· < ·) (u.clock, sizeOf q) (s.clock, sizeOf prog) →
      evaluate q u = (rq, uq) ∧ rq ≠ some .error ∧ loopCallCompHOL l' q = (p', nl') ∧
        labelsInHOL l' u.locals →
      loopRvBudget Sc Sl Sr p' u = loopRvBudget Sc Sl Sr q u :=
    fun q u rq uq l' p' nl' hlt h => ih _ hlt q u rfl rq uq l' p' nl' h
  rintro res s1 l p nl ⟨hev, hne, hcc, hlab⟩
  cases prog with
  | skip | fail | primitive _ _ _ | arith _ | store _ _ | setGlobal _ _ | load32 _ _ | loadByte _ _
  | store32 _ _ | storeByte _ _ | «break» _ | «continue» _ | «return» _ | tick | locValue _ _
  | ffi _ _ _ _ _ _ =>
    rw [loopCallCompHOL.eq_def] at hcc
    simp only at hcc
    have hp : p = _ := (Prod.mk.inj hcc).1.symm
    subst hp; rfl
  | assign n e =>
    cases e <;> (simp only [loopCallCompHOL, Prod.mk.injEq] at hcc; obtain ⟨rfl, _⟩ := hcc; simp)
  | raise _ =>
    simp only [loopCallCompHOL, Prod.mk.injEq] at hcc; obtain ⟨rfl, rfl⟩ := hcc; simp [loopRvBudget]
  | shMem _ _ _ =>
    simp only [loopCallCompHOL, Prod.mk.injEq] at hcc; obtain ⟨rfl, rfl⟩ := hcc; simp [loopRvBudget]
  | mark body =>
    simp only [loopCallCompHOL] at hcc
    rcases hcb : loopCallCompHOL l body with ⟨np, nl'⟩
    simp only [hcb, Prod.mk.injEq] at hcc; obtain ⟨rfl, rfl⟩ := hcc
    rw [evaluate] at hev; rw [loopRvBudget_mark, loopRvBudget_mark]
    exact ih' body s res s1 l np nl' (Prod.Lex.right _ (by simp)) ⟨hev, hne, hcb, hlab⟩
  | seq c1 c2 =>
    simp only [loopCallCompHOL] at hcc
    rcases hc1 : loopCallCompHOL l c1 with ⟨np, nl1⟩
    rcases hc2 : loopCallCompHOL nl1 c2 with ⟨nq, nl2⟩
    simp only [hc1, hc2, Prod.mk.injEq] at hcc; obtain ⟨rfl, rfl⟩ := hcc
    rw [evaluate_seq] at hev
    rcases he1 : evaluate c1 s with ⟨r1, s1'⟩
    rw [he1] at hev
    have hr1ne : r1 ≠ some .error := by
      rintro rfl; simp only [Prod.mk.injEq] at hev; exact hne hev.1.symm
    obtain ⟨he1', hlab1⟩ := loopCall_compile_correct c1 s r1 s1' l np nl1 ⟨he1, hr1ne, hc1, hlab⟩
    have hb1 := ih' c1 s r1 s1' l np nl1 (Prod.Lex.right _ (by simp; omega)) ⟨he1, hr1ne, hc1, hlab⟩
    rw [loopRvBudget_seq_eq, loopRvBudget_seq_eq, he1, he1']
    cases r1 with
    | some _ => exact hb1
    | none =>
      have hclk1 := evaluate_clock_snd c1 s; rw [he1] at hclk1
      have hlt2 : Prod.Lex (· < ·) (· < ·) (s1'.clock, sizeOf c2)
          (s.clock, sizeOf (HolLoopProg.seq c1 c2)) := by
        rcases Nat.lt_or_eq_of_le hclk1 with hlt | heq
        · exact Prod.Lex.left _ _ hlt
        · exact heq ▸ Prod.Lex.right _ (by simp; omega)
      simp only [hb1, ih' c2 s1' res s1 nl1 nq nl2 hlt2 ⟨hev, hne, hc2, hlab1⟩]
  | ite cmp r1 ri c1 c2 live =>
    simp only [loopCallCompHOL] at hcc
    rcases hc1 : loopCallCompHOL l c1 with ⟨np, _⟩
    rcases hc2 : loopCallCompHOL l c2 with ⟨nq, _⟩
    simp only [hc1, hc2, Prod.mk.injEq] at hcc; obtain ⟨rfl, rfl⟩ := hcc
    rw [evaluate] at hev
    rw [loopRvBudget, loopRvBudget]
    cases hx : sptLookup r1 s.locals with
    | none => simp [hx] at hev; exact absurd hev.1.symm hne
    | some xv =>
      cases xv with
      | loc _ _ => simp [hx] at hev; exact absurd hev.1.symm hne
      | word x =>
        cases hy : getVarImm ri s with
        | none => simp [hx, hy] at hev; exact absurd hev.1.symm hne
        | some yv =>
          cases yv with
          | loc _ _ => simp [hx, hy] at hev; exact absurd hev.1.symm hne
          | word y =>
            simp only [hx, hy] at hev ⊢
            by_cases hc : wordCmpHOL cmp x y = true
            · simp only [hc, ↓reduceIte] at hev ⊢
              rcases he1 : evaluate c1 s with ⟨r1', s1'⟩; rw [he1] at hev
              have hr1ne : r1' ≠ some .error := by
                rintro rfl; simp [cutRes] at hev; exact hne hev.1.symm
              exact ih' c1 s r1' s1' l np _ (Prod.Lex.right _ (by simp; omega)) ⟨he1, hr1ne, hc1, hlab⟩
            · simp only [hc, Bool.false_eq_true, ↓reduceIte] at hev ⊢
              rcases he2 : evaluate c2 s with ⟨r2', s2'⟩; rw [he2] at hev
              have hr2ne : r2' ≠ some .error := by
                rintro rfl; simp [cutRes] at hev; exact hne hev.1.symm
              exact ih' c2 s r2' s2' l nq _ (Prod.Lex.right _ (by simp; omega)) ⟨he2, hr2ne, hc2, hlab⟩
  | loop liveIn body liveOut =>
    simp only [loopCallCompHOL] at hcc
    rcases hcb : loopCallCompHOL .ln body with ⟨np, _⟩
    simp only [hcb, Prod.mk.injEq] at hcc; obtain ⟨rfl, rfl⟩ := hcc
    rw [evaluate] at hev
    rw [loopRvBudget_loop_eq, loopRvBudget_loop_eq]
    rcases hcr : cutRes liveIn (none, s) with ⟨r0, s1c⟩
    rw [hcr] at hev
    cases r0 with
    | some _ => rfl
    | none =>
      simp only at hev ⊢
      have hs1 := cutRes_none_clock hcr
      rcases heB : evaluate body s1c with ⟨rb, s2⟩
      have hfix1 : fixClock s1c (evaluate body s1c) = (rb, s2) := by
        rw [fix_clock_evaluate, heB]
      rw [hfix1] at hev
      have hrbne : rb ≠ some .error := by
        rintro rfl; simp [LoopSemStateFiniteExact.exitLoop] at hev; exact hne hev.1.symm
      have hln : labelsInHOL .ln s1c.locals := fun n x h => by simp [sptLookup] at h
      obtain ⟨heB', _⟩ := loopCall_compile_correct body s1c rb s2 .ln np _ ⟨heB, hrbne, hcb, hln⟩
      rw [heB']
      have hbB := ih' body s1c rb s2 .ln np _ (Prod.Lex.left _ _ hs1) ⟨heB, hrbne, hcb, hln⟩
      have hs2 : s2.clock < s.clock := by
        have := evaluate_clock_snd body s1c; rw [heB] at this; dsimp only at this; omega
      have hln2 : labelsInHOL .ln s2.locals := fun n x h => by simp [sptLookup] at h
      cases rb with
      | none =>
        by_cases h0 : s2.clock = 0
        · simp [h0, hbB]
        · simp only [h0, ↓reduceIte]
          have hbL := ih' (.loop liveIn body liveOut) s2 res s1 .ln (.loop liveIn np liveOut) .ln
            (Prod.Lex.left _ _ hs2) ⟨hev, hne, by simp [loopCallCompHOL, hcb], hln2⟩
          rw [hbB, hbL]
      | some v =>
        cases v with
        | «continue» n =>
          cases n with
          | zero =>
            by_cases h0 : s2.clock = 0
            · simp [h0, hbB]
            · simp only [h0, ↓reduceIte]
              have hbL := ih' (.loop liveIn body liveOut) s2 res s1 .ln (.loop liveIn np liveOut) .ln
                (Prod.Lex.left _ _ hs2) ⟨hev, hne, by simp [loopCallCompHOL, hcb], hln2⟩
              rw [hbB, hbL]
          | succ _ => exact hbB
        | _ => exact hbB
  | call ret dest argvars handler =>
    -- `loopCallCompHOL` only converts `dest = none` with known last arg label to `dest = some n`
    -- with `argvars.dropLast`, which evaluates to the exact same `findCode` target!
    rw [loopCallCompHOL.eq_def] at hcc; simp only at hcc
    cases dest with
    | some d =>
      simp only [Prod.mk.injEq] at hcc; obtain ⟨rfl, rfl⟩ := hcc; rfl
    | none =>
      cases hlast : argvars.getLast? with
      | none =>
        have hnil : argvars = [] := by
          cases argvars with
          | nil => rfl
          | cons a as => simp at hlast
        subst hnil
        rw [evaluate.eq_def] at hev
        simp only [LoopSemStateFiniteExact.getVars, LoopSemStateFiniteExact.findCode] at hev
        exact absurd (Prod.mk.inj hev).1.symm hne
      | some last =>
        simp only [hlast] at hcc
        cases hlk : sptLookup last l with
        | none =>
          simp only [hlk, Prod.mk.injEq] at hcc; obtain ⟨rfl, rfl⟩ := hcc; rfl
        | some n =>
          simp only [hlk, Prod.mk.injEq] at hcc; obtain ⟨rfl, rfl⟩ := hcc
          rw [evaluate] at hev
          cases hgv : LoopSemStateFiniteExact.getVars argvars s with
          | none => simp [hgv] at hev; exact absurd hev.1.symm hne
          | some argvals =>
            have hsplit : argvars = argvars.dropLast ++ [last] := by
              clear hev hne hlab hlk hgv ih ih'
              induction argvars with
              | nil => simp at hlast
              | cons a as ihA =>
                cases as with
                | nil => simp at hlast; subst hlast; rfl
                | cons b bs =>
                  simp only [List.getLast?_cons_cons] at hlast
                  simp only [List.dropLast_cons_cons, List.cons_append]
                  exact congrArg (a :: ·) (ihA hlast)
            have hlocLast : sptLookup last s.locals = some (.loc n 0) := hlab last n hlk
            have hgvSplit : LoopSemStateFiniteExact.getVars argvars.dropLast s = some argvals.dropLast ∧
                argvals = argvals.dropLast ++ [.loc n 0] := by
              have hgv' := hgv
              rw [hsplit] at hgv'
              clear hev hne hlab hlk hlast hsplit ih ih'
              suffices ∀ (xs : List Nat) (ys : List (WordLocW width)),
                  LoopSemStateFiniteExact.getVars (xs ++ [last]) s = some ys →
                  LoopSemStateFiniteExact.getVars xs s = some ys.dropLast ∧ ys = ys.dropLast ++ [.loc n 0] from
                this argvars.dropLast argvals hgv'
              intro xs
              induction xs with
              | nil =>
                intro ys h
                simp [LoopSemStateFiniteExact.getVars, hlocLast] at h
                subst ys; simp [LoopSemStateFiniteExact.getVars]
              | cons x xs ihX =>
                intro ys h
                simp only [List.cons_append] at h
                rw [LoopSemStateFiniteExact.getVars] at h
                rw [LoopSemStateFiniteExact.getVars]
                cases hx : sptLookup x s.locals with
                | none => rw [hx] at h; simp at h
                | some vx =>
                  rw [hx] at h
                  cases hxs : LoopSemStateFiniteExact.getVars (xs ++ [last]) s with
                  | none => rw [hxs] at h; simp at h
                  | some vxs =>
                    rw [hxs] at h; simp only [Option.bind_some, Option.map_some, Option.some.injEq] at h
                    subst ys
                    obtain ⟨h1, h2⟩ := ihX vxs hxs
                    have hneV : vxs ≠ [] := by intro h0; rw [h0] at h2; simp at h2
                    rw [List.dropLast_cons_of_ne_nil hneV]
                    exact ⟨by rw [h1]; rfl, congrArg (vx :: ·) h2⟩
            have hfcEq : findCode (some n) argvals.dropLast s.code =
                findCode none argvals s.code := by
              have hlastApp : ∀ (xs : List (WordLocW width)) (x : WordLocW width) (hne : xs ++ [x] ≠ []),
                  (xs ++ [x]).getLast hne = x := by
                intro xs x
                induction xs with
                | nil => intro _; rfl
                | cons a as ihA =>
                  intro _
                  simp only [List.cons_append]
                  have hne' : as ++ [x] ≠ [] := by simp
                  rw [List.getLast_cons hne']
                  exact ihA hne'
              have hdlApp : ∀ (xs : List (WordLocW width)) (x : WordLocW width),
                  (xs ++ [x]).dropLast = xs := by
                intro xs x
                induction xs with
                | nil => rfl
                | cons a as ihA =>
                  simp only [List.cons_append]
                  rw [List.dropLast_cons_of_ne_nil (by simp)]
                  exact congrArg (a :: ·) ihA
              rw [hgvSplit.2]
              unfold findCode
              cases hdl : argvals.dropLast with
              | nil =>
                simp only [List.nil_append]
                have hgl : ([WordLocW.loc n 0] : List (WordLocW width)).getLast (by simp) = .loc n 0 := rfl
                have hdl0 : ([WordLocW.loc n 0] : List (WordLocW width)).dropLast = [] := rfl
                have hlen0 : ([WordLocW.loc n 0] : List (WordLocW width)).length = 1 := rfl
                rw [hgl, hdl0, hlen0]
                simp only
                cases hlkC : sptLookup n s.code with
                | none => rfl
                | some pb => rcases pb with ⟨ps, b⟩; cases ps <;> simp
              | cons a as =>
                simp only [List.cons_append]
                have hgl := hlastApp (a :: as) (.loc n 0) (by simp)
                have hdl' := hdlApp (a :: as) (.loc n 0)
                simp only [List.cons_append] at hgl hdl'
                rw [hgl, hdl']
                simp only
                cases hlkC : sptLookup n s.code with
                | none => rfl
                | some pb => rcases pb with ⟨ps, b⟩; simp
            rw [loopRvBudget_call_eq, loopRvBudget_call_eq, hgv, hgvSplit.1]
            simp only [hfcEq]

/-- **`optimiseHOL` preserves `loopRvBudget`.** -/
theorem loopRvBudget_optimise (prog : HolLoopProg width) (s : LoopSemStateFiniteExact width F)
    (res : Option (LoopResultExact width)) (s1 : LoopSemStateFiniteExact width F)
    (h : evaluate prog s = (res, s1) ∧ res ≠ some .error ∧ (∀ n, res ≠ some (.break n)) ∧
      (∀ n, res ≠ some (.continue n)) ∧ res ≠ none) :
    loopRvBudget Sc Sl Sr (optimiseHOL prog) s = loopRvBudget Sc Sl Sr prog s := by
  obtain ⟨he, hne, hnb, hnc, hnn⟩ := h
  rcases hq : loopCallCompHOL (.ln : Spt Nat) prog with ⟨q, r⟩
  have hln : labelsInHOL (.ln : Spt Nat) s.locals := fun n x h => by simp [sptLookup] at h
  obtain ⟨hq', _⟩ := loopCall_compile_correct prog s res s1 .ln q r ⟨he, hne, hq, hln⟩
  have hbud1 := loopRvBudget_loopCall Sc Sl Sr prog s res s1 .ln q r ⟨he, hne, hq, hln⟩
  rcases hs : shrinkHOL [] q .ln with ⟨p', l1'⟩
  have hsub : sptSubspt (sptInter s.locals l1') s.locals := by
    intro k hk
    cases hl : (sptLookup k l1').isSome with
    | false => simp [sptMem, sptDomain, sptLookup_sptInter, hl] at hk
    | true =>
      have hk' : sptMem k s.locals := by simpa [sptMem, sptDomain, sptLookup_sptInter, hl] using hk
      exact ⟨hk', by rw [sptLookup_sptInter, if_pos hl]⟩
  have hbud2 := loopRvBudget_shrink Sc Sl Sr q s res s1 [] s.locals p' l1' .ln ⟨hq', hne, hs, hsub⟩
  have hbud3 := loopRvBudget_markAll Sc Sl Sr p' s
  simp only [optimiseHOL, hq, compHOL, hs]
  exact hbud3.trans (hbud2.trans hbud1)

end

end InitECandidate.Solver.RvBound
