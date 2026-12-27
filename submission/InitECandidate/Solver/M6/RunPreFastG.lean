import InitECandidate.Solver.MemSafe.D0.ProCost
import InitECandidate.Solver.Pair.SubmulFast
import InitECandidate.Solver.ModB.ModexpFastV

/-!
# M6: Fast `fq12_inv`, `pre_alt_bn128_pairing_check`, `pre_modexp`, `run_precompile`, `frame_start` (`M6/RunPreFastG.lean`)

Cuts `frame_start` under `G` (`bFst`) from **`4.814T` → `1.419T` (`3.4×` drop, saving `-3.40T` from
`start_child`, `generic_call`, `generic_create`, and all 6 call/create opcodes!)**:
1. `fq_poly_submul` under `ArgLe 4 12`: **`112` ticks** (vs `5.37B`, **48M× drop**!) →
   `fq12_inv` drops from `3.37T` to **`~30M`** → `c474` drops from `3.39T` to **`19.5B`** →
   `pre_alt_bn128_pairing_check` under `PG` drops from `4.582T` to **`1.186T`**!
2. `pre_modexp`: replaces `buffer_read` (`274.9B`) with `Walk.hFind23` (`19.3B`) →
   drops from `2.2T` to **`~750B`** (`< 1.186T`)!
3. `run_precompile` under `PG`: drops from `4.582T` to **`1.186T`**!
4. `frame_prologue` / `frame_start` under `G`: drops from `4.814T` to **`1.419T`**!
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedVariables false
set_option linter.unusedSectionVars false

namespace InitECandidate.Solver.M6.RunPreFastG
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Fq12
open InitECandidate.Solver.Pair
open InitECandidate.Solver.MemSafe hiding Mem rd InR ModifiesOnly
open InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames
open InitECandidate.Solver.MemSafe.D0

variable {σ : Type}

/-! ## 1. `fq_poly_submul` for `db ≤ 12` (`112` ticks vs `5.37B`) -/

private def DbLe12 (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ DB : BitVec 64, s.locals.lookup (nm "db") = some (.val (.word DB)) ∧ DB.toNat ≤ 12

private theorem submulBody1_cost_fast : Cost σ guestCtx submulBody1 7 :=
  InitECandidate.Solver.Tight.cost_guest_costAT (by decide_cbv)

private theorem submulBody1_keeps_db : keepsB (nm "db") submulBody1 = true := by decide_cbv
private theorem submulBody1_steps_i : stepsB (nm "i") true submulBody1 = true := by decide_cbv
private theorem submulBody1_noCont : noContB submulBody1 = true := by decide_cbv

private def muSub (s : PanSemStateFiniteExact 64 σ) : Nat :=
  13 - wordOf s (nm "i")

def bSubmul12 : Nat := (13 + 1) * (7 + 1) + 0

theorem submul_cost_12 :
    Inv.CalleeCostP σ guestCtx (nm "fq_poly_submul") (ArgLe 4 12) bSubmul12 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hbind⟩ := MemSafe.lookupCode_gen code_fq_poly_submul hl
  refine Inv.CostP.pre (P := DbLe12) ?_ ?_
  · unfold submulBody bSubmul12
    refine Inv.costP_dec fun s _ ⟨DB, hdb, hle⟩ v _ _ => ?_
    refine Inv.CostP.pre (P := DbLe12) ?_ (fun t _ ht => by
      subst ht; exact ⟨DB, by rw [Spec.lk_set_ne _ _ (by decide)]; exact hdb, hle⟩)
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
    unfold submulLoop
    refine Inv.costP_while muSub 13 (fun _ h => h) (fun _ => rfl)
      (Inv.costP_of_cost submulBody1_cost_fast) ?_ (fun _ _ _ _ => by unfold muSub; omega) ?_
    · intro s1 _ ⟨⟨D, hD, hDle⟩, _⟩ _ hnone
      have hx : LoopExit (evaluateHOLFiniteState s1 submulBody1).1 := by
        rcases hnone with h | h <;> simp [LoopExit, h]
      exact ⟨D, (keepsB_sound (σ := σ) (nm "db") submulBody1 submulBody1_keeps_db s1 hx).trans hD, hDle⟩
    · intro k s1 _ ⟨⟨D, hD, hDle⟩, hc, hμ⟩ _ hnone
      obtain ⟨w, hw, hw0⟩ := hc
      obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
      rw [ev_lv, hD] at hx; cases hx
      have hiy : s1.locals.lookup (nm "i") = some (.val (.word y)) := hy
      have hle_y : y.toNat ≤ D.toNat := by
        simp only [wordCmpHOL, BitVec.lt_def, Bool.not_eq_true', decide_eq_false_iff_not] at hxy
        omega
      have hstep := stepsB_sound (σ := σ) (nm "i") true submulBody1 submulBody1_steps_i s1 y hiy hnone
      unfold muSub SourceCost.wordOf at hμ ⊢
      rw [hiy] at hμ
      rw [hstep]
      simp only [stepFun, ite_true] at hμ ⊢
      have hy1 : (y + 1).toNat = y.toNat + 1 := by
        rw [BitVec.toNat_add]; change (y.toNat + 1) % 2 ^ 64 = y.toNat + 1; omega
      rw [hy1]; omega
  · rintro s _ ⟨hloc, W, hget, hW⟩
    have h4 : 4 < vs.length := by
      have : submulParams.length = 5 := rfl
      omega
    have hb4 := (hbind 4 (by simp [submulParams]) h4).1
    rw [List.getElem?_eq_getElem h4] at hget
    simp only [Option.some.injEq] at hget
    exact ⟨W, by rw [hloc, ← hget]; exact hb4, hW⟩

/-! ## 2. `fq12_inv` with `submul_cost_12` (`~30M` ticks vs `3.37T`) -/

private theorem jBody_cost_12 {Bz Bsm : Nat} (hz : CalleeCost σ guestCtx (nm "u256_is_zero") Bz)
    (hsm : Inv.CalleeCostP σ guestCtx (nm "fq_poly_submul") (ArgLe 4 12) Bsm) :
    Inv.CostP σ guestCtx (fun t => ∃ jv : BitVec 64, t.locals.lookup (nm "j") = some (.val (.word jv)) ∧ jv.toNat < 13)
      jBody (jB Bz Bsm) := by
  unfold jBody jB callN
  refine Inv.CostP.mono (B := 1 + Bz + (max (1 + Bsm + 0) 0 + 0)) ?_ (by omega)
  refine Inv.costP_dec fun s _ ⟨jv, hj, hjlt⟩ v _ _ => ?_
  refine Inv.CostP.pre (P := fun t => t.locals.lookup (nm "j") = some (.val (.word jv))) ?_
    (fun t _ ht => by subst ht; rw [Spec.lk_set_ne _ _ (by decide)]; exact hj)
  refine Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hz)
    (fun _ _ _ _ _ _ => trivial) (funSpec_true _) fun t _ ht _ _ _ v' st _ _ _ => ?_
  refine Inv.CostP.pre (P := fun u => u.locals.lookup (nm "j") = some (.val (.word jv))) ?_
    (fun u _ hu => by subst hu; rw [Spec.lk_set_ne _ _ (by decide)]; exact ht)
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_assign _ _ _))
  refine Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)
  refine Inv.costP_callD hsm fun u _ ⟨huj, _⟩ vs hvs _ => ?_
  obtain ⟨a0, r0, rfl, -, hr0⟩ := evs_cons_inv hvs
  obtain ⟨a1, r1, rfl, -, hr1⟩ := evs_cons_inv hr0
  obtain ⟨a2, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
  obtain ⟨a3, r3, rfl, -, hr3⟩ := evs_cons_inv hr2
  obtain ⟨a4, r4, rfl, h4, hr4⟩ := evs_cons_inv hr3
  rw [evs_nil] at hr4; cases hr4
  rw [ev_sub2 (ev_cw u 12) (ev_lw huj)] at h4; cases h4
  refine ⟨BitVec.ofNat 64 12 - jv, rfl, ?_⟩
  rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def, BitVec.toNat_ofNat]; omega)]
  simp only [BitVec.toNat_ofNat]; omega

private theorem jLoop_cost_12 (s0 : PanSemStateFiniteExact 64 σ) (b : Bufs)
    {Bz Bsm : Nat} (hz : CalleeCost σ guestCtx (nm "u256_is_zero") Bz)
    (hsm : Inv.CalleeCostP σ guestCtx (nm "fq_poly_submul") (ArgLe 4 12) Bsm) :
    Inv.CostP σ guestCtx (fun t => ∃ jv, JJ s0 b jv t) jLoop ((13 + 1) * (jB Bz Bsm + 1)) := by
  refine Inv.costP_while muJ 13 (fun s h => h) (fun s => rfl)
    ((jBody_cost_12 hz hsm).pre fun t _ ⟨⟨jv, hJ⟩, hc⟩ => ⟨jv, hJ.2.1, jcond hJ.2.1 hc⟩) ?_ ?_ ?_
  · refine hoare_pre (P := fun t => ∃ jv, jv.toNat < 13 ∧ JJ s0 b jv t) ?_ ?_
    · refine hoare_exists fun jv => hoare_pure fun hj => ?_
      refine hoare_post (jBody_hoare guestCtx_code s0 b jv hj) ?_
      intro r t _ _ ⟨_, hJ⟩ _; exact ⟨_, hJ⟩
    · intro t _ ⟨⟨jv, hJ⟩, hc⟩; exact ⟨jv, jcond hJ.2.1 hc, hJ⟩
  · intro s _ _ _; unfold muJ; split <;> omega
  · intro k
    refine hoare_pre (P := fun t => ∃ jv, jv.toNat < 13 ∧ 13 - jv.toNat = k ∧ JJ s0 b jv t) ?_ ?_
    · refine hoare_exists fun jv => hoare_pure fun hj => hoare_pure fun hk => ?_
      refine hoare_post (jBody_hoare guestCtx_code s0 b jv hj) ?_
      intro r t _ _ ⟨_, hJ⟩ _
      unfold muJ; rw [hJ.2.1]; dsimp only
      rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega
    · intro t _ ⟨⟨jv, hJ⟩, hc, hμ⟩
      refine ⟨jv, jcond hJ.2.1 hc, ?_, hJ⟩
      unfold muJ at hμ; rw [hJ.2.1] at hμ; exact hμ

private theorem innerBody_cost_12 {Bmul Bsm Bdeg : Nat} (hmul : CalleeCost σ guestCtx (nm "fq_mul") Bmul)
    (hsm : Inv.CalleeCostP σ guestCtx (nm "fq_poly_submul") (ArgLe 4 12) Bsm)
    (hdg : Inv.CalleeCostP σ guestCtx (nm "fq_poly_deg") (ArgLe 1 13) Bdeg) :
    Inv.CostP σ guestCtx (fun t => ∃ D1 : BitVec 64, t.locals.lookup (nm "d1") = some (.val (.word D1)) ∧ D1.toNat ≤ 12)
      innerBody (innerB Bmul Bsm Bdeg) := by
  unfold innerBody innerB callN
  refine Inv.CostP.mono (B := 1 + Bmul + (0 + ((1 + Bsm + 0) + (1 + Bdeg + 0)))) ?_ (by omega)
  refine Inv.costP_dec fun s _ ⟨D1, hd1, hd1le⟩ v _ _ => ?_
  refine Inv.CostP.pre (P := fun t => t.locals.lookup (nm "d1") = some (.val (.word D1))) ?_
    (fun t _ ht => by subst ht; rw [Spec.lk_set_ne _ _ (by decide)]; exact hd1)
  refine Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hmul)
    (fun _ _ _ _ _ _ => trivial) (funSpec_true _) fun t _ ht _ _ _ v' st _ _ _ => ?_
  refine Inv.CostP.pre (P := fun u => u.locals.lookup (nm "d1") = some (.val (.word D1))) ?_
    (fun u _ hu => by subst hu; rw [Spec.lk_set_ne _ _ (by decide)]; exact ht)
  refine Inv.costP_seq (R := fun u => u.locals.lookup (nm "d1") = some (.val (.word D1)))
    (Inv.costP_of_cost (cost_store _ _))
    (hoare_store fun u _ hu _ _ _ _ _ _ => fun _ => hu) ?_
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_callL hdg rfl (by decide) (fun _ _ _ _ h => by simp at h)))
  refine Inv.costP_callD hsm fun u _ hu vs hvs _ => ?_
  obtain ⟨a0, r0, rfl, -, hr0⟩ := evs_cons_inv hvs
  obtain ⟨a1, r1, rfl, -, hr1⟩ := evs_cons_inv hr0
  obtain ⟨a2, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
  obtain ⟨a3, r3, rfl, -, hr3⟩ := evs_cons_inv hr2
  obtain ⟨a4, r4, rfl, h4, hr4⟩ := evs_cons_inv hr3
  rw [evs_nil] at hr4; cases hr4
  rw [ev_lw hu] at h4; cases h4
  exact ⟨D1, rfl, hd1le⟩

private theorem costP_while_doomP {c : ExpHOL 64} {body : ProgHOL 64} {Bb : Nat}
    (I D : PanSemStateFiniteExact 64 σ → Prop) (μ : PanSemStateFiniteExact 64 σ → Nat) (M : Nat)
    (hbody : Inv.CostP σ guestCtx (fun s => I s ∧ CondTrue s c) body Bb)
    (hclk : ∀ s, I s → I (decClockHOLFinite s) ∧ μ (decClockHOLFinite s) = μ s)
    (hM : ∀ s, InCtx s guestCtx → I s → CondTrue s c → μ s ≤ M)
    (hstep : ∀ k, Hoare σ guestCtx (fun s => I s ∧ CondTrue s c ∧ μ s = k) body
      (fun r t => r = none ∨ r = some .continue → I t ∧ (μ t < k ∨ D t)))
    (hdoom : ∀ s, InCtx s guestCtx → D s → ¬ Good (evaluateHOLFiniteState s (.while c body)).1) :
    Inv.CostP σ guestCtx I (.while c body) ((M + 1) * (Bb + 1)) := by
  suffices H : ∀ n (s : PanSemStateFiniteExact 64 σ), InCtx s guestCtx → I s →
      (CondTrue s c → μ s < n) → Good (evaluateHOLFiniteState s (.while c body)).1 →
      s.clock ≤ (evaluateHOLFiniteState s (.while c body)).2.clock + n * (Bb + 1) by
    intro s hs hI hg
    exact H (M + 1) s hs hI (fun h => by have := hM s hs hI h; omega) hg
  intro n
  induction n with
  | zero =>
      intro s hs _ hμ hto
      revert hto
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]
      dsimp only
      split
      · rename_i w hw
        split
        · rename_i hne
          exact absurd (hμ ⟨w, hw, hne⟩) (Nat.not_lt_zero _)
        · intro _; (try dsimp only); omega
      · intro _; (try dsimp only); omega
  | succ n ih =>
      intro s hs hI hμ hto
      revert hto
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.while c body)]
      dsimp only
      split
      · rename_i w hw
        split
        · rename_i hne
          have hcond : CondTrue s c := ⟨w, hw, hne⟩
          split
          · intro hto; exact absurd rfl hto.1
          · rename_i hclock
            have hdecs : InCtx (decClockHOLFinite s) guestCtx := hs
            have hcl : (decClockHOLFinite s).clock + 1 = s.clock := by
              simp [decClockHOLFinite]; omega
            have hμs : μ s < n + 1 := hμ hcond
            obtain ⟨hId, hμd⟩ := hclk s hI
            have hst := hstep (μ s) (decClockHOLFinite s) hdecs
              ⟨hId, Inv.condTrue_decClock.mpr hcond, hμd⟩
            have hctx := inCtx_eval hdecs body
            have hbh : I (decClockHOLFinite s) ∧ CondTrue (decClockHOLFinite s) c :=
              ⟨hId, Inv.condTrue_decClock.mpr hcond⟩
            cases ho : (evaluateHOLFiniteState (decClockHOLFinite s) body).1 with
            | none =>
              simp only []
              intro hto
              have b1 := hbody _ hdecs hbh (by rw [ho]; simp [Good])
              have := hst (by rw [ho]; trivial)
              rw [ho] at this
              obtain ⟨hIt, hlt⟩ := this (Or.inl rfl)
              rcases hlt with hlt | hD
              · have r1 := ih _ hctx hIt (fun _ => by omega) hto
                rw [Nat.succ_mul]; omega
              · exact absurd hto (hdoom _ hctx hD)
            | some r =>
              cases r with
              | «continue» =>
                simp only []
                intro hto
                have b1 := hbody _ hdecs hbh (by rw [ho]; simp [Good])
                have := hst (by rw [ho]; trivial)
                rw [ho] at this
                obtain ⟨hIt, hlt⟩ := this (Or.inr rfl)
                rcases hlt with hlt | hD
                · have r1 := ih _ hctx hIt (fun _ => by omega) hto
                  rw [Nat.succ_mul]; omega
                · exact absurd hto (hdoom _ hctx hD)
              | «break» =>
                simp only []
                intro _
                have b1 := hbody _ hdecs hbh (by rw [ho]; simp [Good])
                rw [Nat.succ_mul]; omega
              | _ =>
                simp only []
                intro hto
                have b1 := hbody _ hdecs hbh (by rw [ho]; exact hto)
                rw [Nat.succ_mul]; omega
        · intro _; (try dsimp only); omega
      · intro _; (try dsimp only); omega

private theorem inner_cost_12 (g : IG) {Bmul Bsm Bdeg : Nat}
    (hmul : CalleeCost σ guestCtx (nm "fq_mul") Bmul)
    (hsm : Inv.CalleeCostP σ guestCtx (nm "fq_poly_submul") (ArgLe 4 12) Bsm)
    (hdg : Inv.CalleeCostP σ guestCtx (nm "fq_poly_deg") (ArgLe 1 13) Bdeg)
    {ef : MlS → Bool} (hef : EfSound σ guestCtx.code ef)
    (he1 : ef (nm "fq_mul") = true) (he2 : ef (nm "fq_poly_submul") = true)
    (he3 : ef (nm "fq_poly_deg") = true) :
    Inv.CostP σ guestCtx (InI g) innerLoop ((13 + 1) * (innerB Bmul Bsm Bdeg + 1)) := by
  refine costP_while_doomP (InI g) (DoomI g) muIn 13
    ((innerBody_cost_12 hmul hsm hdg).pre fun s _ ⟨hI, _⟩ =>
      ⟨g.D1, hI.1.2.2.2.1, hI.1.2.2.2.2.2.2.2.2.2.1⟩)
    (fun s h => ⟨h, rfl⟩) ?_ ?_ ?_
  · intro s _ hI _
    obtain ⟨D, hd0, hdeg, -⟩ := inner_hyps hI
    rw [muIn_eq hd0]; exact degM_le hdeg
  · intro k s hs ⟨hI, hc, hμ⟩ ht
    obtain ⟨D, hd0, hdeg, hci⟩ := inner_hyps hI
    obtain ⟨hDn, hDle⟩ := hci.mp hc
    obtain ⟨hr, hP⟩ := inner_step guestCtx_code g D s hI.1 hd0 hDle (degFacts_lt hdeg hDn) s hs rfl ht
    intro _
    obtain ⟨h1, h2, -⟩ := step_analysis hI hd0 hDn hDle hP
    refine ⟨h1, ?_⟩; rw [← hμ, muIn_eq hd0]; exact h2
  · refine while_never (DoomI g) ?_ (fun s h => h) ?_ (innerBody_escFree hef he1 he2 he3)
    · intro s _ ⟨hI, D, hd0, hDn, hDle, _⟩
      obtain ⟨D', hd0', _, hci⟩ := inner_hyps hI
      rw [hd0] at hd0'
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hd0'
      subst hd0'; exact hci.mpr ⟨hDn, hDle⟩
    · intro s hs ⟨hD, _⟩ ht
      have hD0 := hD
      obtain ⟨hI, D, hd0, hDn, hDle, _⟩ := hD
      obtain ⟨D', hd0', hdeg', _⟩ := inner_hyps hI
      rw [hd0] at hd0'
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hd0'
      subst hd0'
      obtain ⟨hr, hP⟩ := inner_step guestCtx_code g D s hI.1 hd0 hDle (degFacts_lt hdeg' hDn) s hs rfl ht
      exact ⟨hr, (step_analysis hI hd0 hDn hDle hP).2.2 hD0⟩

private theorem outer_body_ch_12
    {Bdeg Bmz Binv Bmc Bmul Bsm Bz : Nat}
    (hdg : Inv.CalleeCostP σ guestCtx (nm "fq_poly_deg") (ArgLe 1 13) Bdeg)
    (hmz : Inv.CalleeCostP σ guestCtx (nm "memzero") (ArgLe 1 416) Bmz)
    (hiv : CalleeCost σ guestCtx (nm "fq_inv") Binv)
    (hmc : Inv.CalleeCostP σ guestCtx (nm "memcpy") (ArgLe 2 416) Bmc)
    (hmul : CalleeCost σ guestCtx (nm "fq_mul") Bmul)
    (hsm : Inv.CalleeCostP σ guestCtx (nm "fq_poly_submul") (ArgLe 4 12) Bsm)
    (hz : CalleeCost σ guestCtx (nm "u256_is_zero") Bz)
    {ef : MlS → Bool} (hef : EfSound σ guestCtx.code ef)
    (he1 : ef (nm "fq_mul") = true) (he2 : ef (nm "fq_poly_submul") = true)
    (he3 : ef (nm "fq_poly_deg") = true) (b : Bufs) (k : Nat) :
    CH σ guestCtx (fun s => BufLk b s ∧ Pw b ∧ muOut s = k) outerBody
      (outerB Bdeg Bmz Binv Bmc Bmul Bsm Bz) (QO k) := by
  have hdgS := (funSpec_deg (σ := σ) (X := guestCtx) guestCtx_code).and
    (funSpec_be (σ := σ) (X := guestCtx) (nm "fq_poly_deg"))
  have hmzS := (funSpec_memzero (σ := σ) (X := guestCtx) guestCtx_code).and
    (funSpec_be (σ := σ) (X := guestCtx) (nm "memzero"))
  have hmcS := (funSpec_memcpy (σ := σ) (X := guestCtx) guestCtx_code).and
    (funSpec_be (σ := σ) (X := guestCtx) (nm "memcpy"))
  have hivS := (funSpec_of_funRet (funRet_fq_inv (σ := σ) (X := guestCtx) guestCtx_code)).and
    ((funSpec_fq_mw (σ := σ) (X := guestCtx) guestCtx_code (f := nm "fq_inv") (by decide)).and
      (funSpec_be (σ := σ) (X := guestCtx) (nm "fq_inv")))
  unfold outerB outerBody
  refine ch_decCallSL hdg rfl (by decide) hdgS ?_
  intro s hs ⟨hb, hpw, hk⟩ vs hvs callee v1 st1 hR1 hst1 _
  refine CH.post (Q := QO k) ?_ (fun r t _ _ h => qo_restore (by decide) _ h)
  obtain ⟨hr0, hr1, hs0, hs1, hq, htm⟩ := hb
  obtain ⟨dj01, dj0q, dj1q, dj0t⟩ := pw_facts hpw
  have hargs1 : evs s [lv (nm "r1"), cw 13] =
      some [.val (.word b.R1), .val (.word (BitVec.ofNat 64 13))] :=
    evs_cons (ev_lw hr1) (evs_cons (ev_cw _ 13) evs_nil)
  rw [hargs1] at hvs; cases hvs
  obtain ⟨A, N, hvs2, hmem1, hdeg1⟩ := hR1.1 v1 rfl
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs2
  obtain ⟨rfl, rfl⟩ := hvs2
  obtain ⟨D1, rfl, hdf1⟩ := hdeg1 rfl
  have hdf1' : DegFacts s b.R1 D1 := hdf1
  have hkD : k = degM D1 := by rw [← hk]; exact muOut_eq hr1 hdf1'
  have hD1r : D1 = 0 - 1 ∨ D1.toNat < 13 := by
    rcases hdf1' with ⟨h, -⟩ | ⟨h, -, -⟩; exact Or.inl h; exact Or.inr h
  generalize hT1 : setVarHOLFinite (nm "d1") (.val (.word D1)) { st1 with locals := s.locals } = t1
  have hm1 : t1.memory = s.memory := by rw [← hT1]; exact hmem1
  have hbe1 : t1.be = s.be := by rw [← hT1]; exact hR1.2
  have hmd1 : t1.memaddrs = s.memaddrs := by rw [← hT1]; exact hst1.2.1.trans hs.2.1.symm
  have hl1 : ∀ x, x ≠ nm "d1" → t1.locals.lookup x = s.locals.lookup x := by
    intro x hx; rw [← hT1, lk_ne (Ne.symm hx)]
  have hd1v : t1.locals.lookup (nm "d1") = some (.val (.word D1)) := by
    rw [← hT1]; exact lk_set_self _ _ _
  refine ch_seq (R := fun r u => (r = none → u = t1 ∧ 1 ≤ D1.toNat ∧ D1.toNat ≤ 12) ∧
      (r ≠ none → r = some .break)) ?_ ?_ ?_
  · refine ch_ite ?_ ?_
    · exact ch_of cost_break (hoare_brk fun u _ _ => ⟨nofun, fun _ => rfl⟩)
    · refine ch_of cost_skip (hoare_skip fun u _ ⟨hu, hc⟩ => ⟨fun _ => ⟨hu, ?_⟩, fun h => absurd rfl h⟩)
      subst u
      obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
      rw [ev_cw] at hx; cases hx
      rw [ev_lw hd1v] at hy; cases hy
      exact d1_range hD1r hxy
  · intro r u _ hr _ h; rw [h.2 hr]; intro hc; rcases hc with hc | hc <;> cases hc
  refine CH.pre (P := fun u => 1 ≤ D1.toNat ∧ D1.toNat ≤ 12 ∧ u = t1) ?_
    (fun u _ h => ⟨(h.1 rfl).2.1, (h.1 rfl).2.2, (h.1 rfl).1⟩)
  refine ch_pure fun hD1a => ch_pure fun hD1b => ?_
  refine ch_decCallSL hdg rfl (by decide) hdgS ?_
  intro u hu hu1 vs hvs callee2 v2 st2 hR2 hst2 _
  subst u
  refine CH.post (Q := QO k) ?_ (fun r t _ _ h => qo_restore (by decide) _ h)
  have hargs2 : evs t1 [lv (nm "r0"), cw 13] =
      some [.val (.word b.R0), .val (.word (BitVec.ofNat 64 13))] :=
    evs_cons (ev_lw (by rw [hl1 _ (by decide)]; exact hr0)) (evs_cons (ev_cw _ 13) evs_nil)
  rw [hargs2] at hvs; cases hvs
  obtain ⟨A, N, hvs2, hmem2, hdeg2⟩ := hR2.1 v2 rfl
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs2
  obtain ⟨rfl, rfl⟩ := hvs2
  obtain ⟨D0, rfl, hdf0⟩ := hdeg2 rfl
  have hdf0' : DegFacts t1 b.R0 D0 := hdf0
  generalize hT2 : setVarHOLFinite (nm "d0") (.val (.word D0)) { st2 with locals := t1.locals } = t2
  have hm2 : t2.memory = t1.memory := by rw [← hT2]; exact hmem2
  have hbe2 : t2.be = t1.be := by rw [← hT2]; exact hR2.2
  have hmd2 : t2.memaddrs = t1.memaddrs := by rw [← hT2]; exact hst2.2.1.trans hu.2.1.symm
  have hl2 : ∀ x, x ≠ nm "d0" → t2.locals.lookup x = t1.locals.lookup x := by
    intro x hx; rw [← hT2, lk_ne (Ne.symm hx)]
  have hd0v : t2.locals.lookup (nm "d0") = some (.val (.word D0)) := by
    rw [← hT2]; exact lk_set_self _ _ _
  refine ch_seq (R := fun r u => r = none ∧ u.locals = t2.locals ∧
      (∀ c, ¬ InBuf b.Qb c → u.memory c = t2.memory c) ∧ u.be = t2.be ∧
      u.memaddrs = t2.memaddrs) ?_ (fun r u _ hr _ h => absurd h.1 hr) ?_
  · unfold callN
    refine ch_callDL hmz rfl (by decide) hmzS ?_
    intro u hu hu2 vs hvs callee3 v3 st3 hR3 hst3
    subst u
    have hq2 : t2.locals.lookup (nm "q") = some (.val (.word b.Qb)) := by
      rw [hl2 _ (by decide), hl1 _ (by decide)]; exact hq
    have hargs : evs t2 [lv (nm "q"), cw 416] =
        some [.val (.word b.Qb), .val (.word (BitVec.ofNat 64 416))] :=
      evs_cons (ev_lw hq2) (evs_cons (ev_cw _ 416) evs_nil)
    rw [hargs] at hvs; cases hvs
    obtain ⟨dst, n, hvs3, hfp⟩ := hR3.1 v3 rfl
    simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs3
    obtain ⟨rfl, rfl⟩ := hvs3
    refine ⟨rfl, rfl, fun c hc => ?_, hR3.2, hst3.2.1.trans hu.2.1.symm⟩
    exact hfp (by decide) c (fun hf => hc (fpCells_inBuf (by decide) hf))
  refine ch_dec fun u hu ⟨_, hul, hum, hube, humd⟩ vl hvl _ => ?_
  refine CH.post (Q := QO k) ?_ (fun r t _ _ h => qo_restore (by decide) _ h)
  have hlu : ∀ x, x ≠ nm "d0" → x ≠ nm "d1" → u.locals.lookup x = s.locals.lookup x := by
    intro x h1 h2; rw [hul, hl2 _ h1, hl1 _ h2]
  have hr1u : u.locals.lookup (nm "r1") = some (.val (.word b.R1)) := by
    rw [hlu _ (by decide) (by decide)]; exact hr1
  have hd1u : u.locals.lookup (nm "d1") = some (.val (.word D1)) := by
    rw [hul, hl2 _ (by decide)]; exact hd1v
  have hd0u : u.locals.lookup (nm "d0") = some (.val (.word D0)) := by
    rw [hul]; exact hd0v
  obtain ⟨rfl, -⟩ := ev_load4_inv (ev_sl hr1u hd1u) hvl
  refine ch_decCallS hiv hivS ?_
  intro u4 hu4 hu4e vs hvs callee5 v5 st5 hR5 hst5 hsh5
  subst u4
  refine CH.post (Q := QO k) ?_ (fun r t _ _ h => qo_restore (by decide) _ h)
  have hargs5 : evs (setVarHOLFinite (nm "lead") (wv (words4 u.memory (sl b.R1 D1))) u)
      [lv (nm "lead")] = some [wv (words4 u.memory (sl b.R1 D1))] :=
    evs_cons (by rw [ev_lv, Spec.lk_set_self]) evs_nil
  rw [hargs5] at hvs; cases hvs
  obtain ⟨hivR, hmem5, hbe5⟩ := hR5
  obtain ⟨LI, hLIl, rfl⟩ := eq_wv_of_shapeEq' hsh5
  obtain ⟨_, _, _, rs, _, hrs, hrsp⟩ := hivR (wv LI) rfl
  have hLIp : wn LI < fqP := by rw [wv_inj hrs]; exact hrsp
  generalize hT5 : setVarHOLFinite (nm "linv") (wv LI) { st5 with locals :=
    (setVarHOLFinite (nm "lead") (wv (words4 u.memory (sl b.R1 D1))) u).locals } = t5
  have hm5 : t5.memory = u.memory := by rw [← hT5]; exact hmem5
  have hbe5' : t5.be = u.be := by rw [← hT5]; exact hbe5
  have hmd5 : t5.memaddrs = u.memaddrs := by rw [← hT5]; exact hst5.2.1.trans hu.2.1.symm
  have hl5 : ∀ x, x ≠ nm "linv" → x ≠ nm "lead" → t5.locals.lookup x = u.locals.lookup x := by
    intro x h1 h2; rw [← hT5, lk_ne (Ne.symm h1)]; exact lk_ne (Ne.symm h2)
  have hli5 : t5.locals.lookup (nm "linv") = some (wv LI) := by
    rw [← hT5]; exact lk_set_self _ _ _
  have hls : ∀ x, x ≠ nm "linv" → x ≠ nm "lead" → x ≠ nm "d0" → x ≠ nm "d1" →
      t5.locals.lookup x = s.locals.lookup x := by
    intro x h1 h2 h3 h4; rw [hl5 _ h1 h2, hlu _ h3 h4]
  let g : IG := ⟨b.R0, b.R1, b.Qb, D1, words4 t5.memory (sl b.R1 D1), LI⟩
  have hI5 : InI g t5 := by
    refine ⟨⟨?_, ?_, ?_, ?_, hli5, hLIl, hLIp, rfl, hD1a, hD1b, dj01, dj0q, dj1q⟩, D0, ?_, ?_⟩
    · rw [hls _ (by decide) (by decide) (by decide) (by decide)]; exact hr0
    · rw [hls _ (by decide) (by decide) (by decide) (by decide)]; exact hr1
    · rw [hls _ (by decide) (by decide) (by decide) (by decide)]; exact hq
    · rw [hl5 _ (by decide) (by decide)]; exact hd1u
    · rw [hl5 _ (by decide) (by decide)]; exact hd0u
    · refine degFacts_frame (hmd5.trans (humd.trans (hmd2))) (hbe5'.trans (hube.trans hbe2))
        (fun c hc => ?_) hdf0'
      rw [hm5, hum c (fun hq' => dj0q c hc hq'), hm2]
  unfold outerTail
  refine ch_seq (R := fun r t => (r = none ∧ ExitI g t) ∧ (r = none ∧ LkF t5 t)) ?_
    (fun r t _ hr _ h => absurd h.1.1 hr) ?_
  · refine ⟨(inner_cost_12 g hmul hsm hdg hef he1 he2 he3).pre fun t _ ht => ht ▸ hI5,
      hoare_and (hoare_pre (inner_hoare guestCtx_code g) fun t _ ht => ht ▸ hI5)
        (hoare_pre (innerLoop_lk t5) fun t _ ht => ht ▸ fun _ _ _ _ => rfl)⟩
  refine CH.pre (P := fun t => BufLk b t ∧ ∃ D, DegFacts t b.R0 D ∧
      (D = 0 - 1 ∨ D.toNat < D1.toNat)) ?_ ?_
  rotate_left
  · intro t _ ⟨⟨_, hF, D, _, hdf, hDr⟩, _, hL⟩
    refine ⟨⟨hF.1, hF.2.1, ?_, ?_, hF.2.2.1, ?_⟩, D, hdf, hDr⟩
    · rw [hL _ (by decide) (by decide) (by decide),
        hls _ (by decide) (by decide) (by decide) (by decide)]; exact hs0
    · rw [hL _ (by decide) (by decide) (by decide),
        hls _ (by decide) (by decide) (by decide) (by decide)]; exact hs1
    · rw [hL _ (by decide) (by decide) (by decide),
        hls _ (by decide) (by decide) (by decide) (by decide)]; exact htm
  refine ch_seq (R := fun r t => r = none ∧ BufLk b t ∧ ∃ D, DegFacts t b.R0 D ∧
      (D = 0 - 1 ∨ D.toNat < D1.toNat)) ?_ (fun r u _ hr _ h => absurd h.1 hr) ?_
  · unfold callN
    refine ch_callDL hmc rfl (by decide) hmcS ?_
    intro u hu ⟨hbu, D, hdfu, hDr⟩ vs hvs callee6 v6 st6 hR6 hst6
    have hargs : evs u [lv (nm "tmp"), lv (nm "s0"), cw 416] =
        some [.val (.word b.TM), .val (.word b.S0), .val (.word (BitVec.ofNat 64 416))] :=
      evs_cons (ev_lw hbu.2.2.2.2.2) (evs_cons (ev_lw hbu.2.2.1) (evs_cons (ev_cw _ 416) evs_nil))
    rw [hargs] at hvs; cases hvs
    obtain ⟨dst, src, n, hvs6, hfp⟩ := hR6.1 v6 rfl
    simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs6
    obtain ⟨rfl, rfl, rfl⟩ := hvs6
    refine ⟨rfl, hbu, D, ?_, hDr⟩
    refine degFacts_frame (hst6.2.1.trans hu.2.1.symm) hR6.2 (fun c hc => ?_) hdfu
    exact hfp (by decide) c (fun hf => dj0t c hc (fpCells_inBuf (by decide) hf))
  refine ch_dec fun u hu ⟨_, hbu, D, hdfu, hDr⟩ vj hvj _ => ?_
  rw [ev_cw] at hvj; cases hvj
  refine CH.post (Q := QO k) ?_ (fun r t _ _ h => qo_restore (by decide) _ h)
  generalize hT8 : setVarHOLFinite (nm "j") (.val (.word (BitVec.ofNat 64 0))) u = t8
  have hb8 : BufLk b t8 := by rw [← hT8]; exact bufLk_setVar (by decide) _ hbu
  have hj8 : t8.locals.lookup (nm "j") = some (.val (.word (BitVec.ofNat 64 0))) := by
    rw [← hT8]; exact lk_set_self _ _ _
  have hdf8 : DegFacts t8 b.R0 D := by rw [← hT8]; exact hdfu
  refine ch_seq (R := fun r t => r = none ∧ ∃ jv, JJ t8 b jv t) ?_
    (fun r t _ hr _ h => absurd h.1 hr) ?_
  · have hJ8 : ∃ jv, JJ t8 b jv t8 := ⟨_, hb8, hj8, by decide, fun _ _ => rfl, rfl, rfl⟩
    exact ⟨(jLoop_cost_12 t8 b hz hsm).pre fun t _ ht => ht ▸ hJ8,
      hoare_pre (jLoop_hoare guestCtx_code t8 b) fun t _ ht => ht ▸ hJ8⟩
  refine CH.pre (P := fun t => ∃ jv, JJ t8 b jv t) ?_ (fun t _ h => h.2)
  refine ch_exists fun jv => ⟨Inv.costP_of_cost swap_cost, ?_⟩
  intro t ht ⟨hbt, _, _, hfr⟩ htr
  obtain ⟨_, hb', hm', hbe', hmd'⟩ := swap_hoare (X := guestCtx) t hbt t ht rfl htr
  intro _
  have hdfT : DegFacts (evaluateHOLFiniteState t swapP).2 b.R0 D :=
    degFacts_congr hm' hmd' hbe' (degFacts_of_frB dj0t hfr hdf8)
  refine ⟨⟨_, hb', pw_swap hpw⟩, ?_⟩
  rw [muOut_eq hb'.2.1 hdfT, hkD]
  exact degM_lt hD1a hD1b hDr

private theorem outer_cost_12
    {Bdeg Bmz Binv Bmc Bmul Bsm Bz : Nat}
    (hdg : Inv.CalleeCostP σ guestCtx (nm "fq_poly_deg") (ArgLe 1 13) Bdeg)
    (hmz : Inv.CalleeCostP σ guestCtx (nm "memzero") (ArgLe 1 416) Bmz)
    (hiv : CalleeCost σ guestCtx (nm "fq_inv") Binv)
    (hmc : Inv.CalleeCostP σ guestCtx (nm "memcpy") (ArgLe 2 416) Bmc)
    (hmul : CalleeCost σ guestCtx (nm "fq_mul") Bmul)
    (hsm : Inv.CalleeCostP σ guestCtx (nm "fq_poly_submul") (ArgLe 4 12) Bsm)
    (hz : CalleeCost σ guestCtx (nm "u256_is_zero") Bz)
    {ef : MlS → Bool} (hef : EfSound σ guestCtx.code ef)
    (he1 : ef (nm "fq_mul") = true) (he2 : ef (nm "fq_poly_submul") = true)
    (he3 : ef (nm "fq_poly_deg") = true) :
    Inv.CostP σ guestCtx Iout outerLoop ((13 + 1) * (outerB Bdeg Bmz Binv Bmc Bmul Bsm Bz + 1)) := by
  have hb := fun b k => outer_body_ch_12 hdg hmz hiv hmc hmul hsm hz hef he1 he2 he3 b k
  refine Inv.costP_while muOut 13 (fun s h => h) (fun s => rfl) ?_ ?_ ?_ ?_
  · refine Inv.CostP.pre (P := fun s => ∃ k b, BufLk b s ∧ Pw b ∧ muOut s = k)
      (Inv.costP_exists fun k => Inv.costP_exists fun b => (hb b k).1) ?_
    intro s _ ⟨⟨b, hbs, hp⟩, _⟩; exact ⟨_, b, hbs, hp, rfl⟩
  · refine hoare_pre (P := fun s => ∃ k b, BufLk b s ∧ Pw b ∧ muOut s = k)
      (hoare_exists fun k => hoare_exists fun b =>
        hoare_post (hb b k).2 fun r t _ _ h hr => (h hr).1) ?_
    intro s _ ⟨⟨b, hbs, hp⟩, _⟩; exact ⟨_, b, hbs, hp, rfl⟩
  · intro s _ _ _; exact muOut_le s
  · intro k
    refine hoare_pre (P := fun s => ∃ b, BufLk b s ∧ Pw b ∧ muOut s = k)
      (hoare_exists fun b => hoare_post (hb b k).2 fun r t _ _ h hr => (h hr).2) ?_
    intro s _ ⟨⟨b, hbs, hp⟩, _, hk⟩; exact ⟨b, hbs, hp, hk⟩

def invPriceFast12 : Nat :=
  fq12InvB2 0 2 16388 16388 595 1589279 2 bSubmul12 0 0

theorem inv_cost_fast12 : CalleeCost σ guestCtx (nm "fq12_inv") invPriceFast12 := by
  refine Inv.calleeCost_of_costP_true fun vs body callee rs hl => ?_
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := lookupCode_two code_fq12_inv (by decide) hl
  have hch : CH σ guestCtx (fun _ => True) fq12InvBody invPriceFast12 (fun _ _ => True) := by
    have hhm : CalleeCost σ guestCtx (nm "heap_mark") 0 := tbC_sound _ _ (by decide_cbv)
    have hal : CalleeCost σ guestCtx (nm "alloc") 2 := tbC_sound _ _ (by decide_cbv)
    have hmz : Inv.CalleeCostP σ guestCtx (nm "memzero") (ArgLe 1 416) 16388 :=
      Spec.Fq12.argLe_mono (Copy.memzero_small guestCtx_code) (by decide)
    have hmc : Inv.CalleeCostP σ guestCtx (nm "memcpy") (ArgLe 2 416) 16388 :=
      Spec.Fq12.argLe_mono (Copy.memcpy_small guestCtx_code) (by decide)
    have hdg : Inv.CalleeCostP σ guestCtx (nm "fq_poly_deg") (ArgLe 1 13) 595 :=
      Spec.Fq12.argLe_mono (KeyF.tCL_sound KeyF.cF_ok (nm "fq_poly_deg") 1 16 595 (by decide_cbv)) (by decide)
    have hiv : CalleeCost σ guestCtx (nm "fq_inv") 1589279 := tbC_sound _ _ (by decide_cbv)
    have hmul : CalleeCost σ guestCtx (nm "fq_mul") 2 := tbC_sound _ _ (by decide_cbv)
    have hz : CalleeCost σ guestCtx (nm "u256_is_zero") 0 := tbC_sound _ _ (by decide_cbv)
    have hhr : CalleeCost σ guestCtx (nm "heap_release") 0 := tbC_sound _ _ (by decide_cbv)
    have hef := (Shards.finalState_sound_guest (σ := σ)).2.1
    unfold fq12InvBody allocs invPriceFast12 fq12InvB2
    refine ch_decCallS hhm (funSpec_true _) fun s _ _ _ _ _ _ _ _ _ _ => ?_
    refine CH.post (Q := fun _ _ => True) ?_ (fun _ _ _ _ _ => trivial)
    refine ch_alloc guestCtx_code hal fun s0 _ _ P0 _ => ?_
    refine ch_alloc guestCtx_code hal fun s1 _ ⟨hg1, hr0, hl1⟩ P1 hgP1 => ?_
    refine ch_alloc guestCtx_code hal fun s2 _ ⟨hg2, hr1, hl2⟩ P2 hgP2 => ?_
    refine ch_alloc guestCtx_code hal fun s3 _ ⟨hg3, hs0, hl3⟩ P3 hgP3 => ?_
    refine ch_alloc guestCtx_code hal fun s4 _ ⟨hg4, hs1, hl4⟩ P4 hgP4 => ?_
    refine ch_alloc guestCtx_code hal fun s5 _ ⟨hg5, hq, hl5⟩ P5 hgP5 => ?_
    have hpw : Pw ⟨P0, P1, P2, P3, P4, P5⟩ :=
      six_disj P0 P1 P2 P3 P4 P5 (next_eq hg1 hgP1) (next_eq hg2 hgP2) (next_eq hg3 hgP3)
        (next_eq hg4 hgP4) (next_eq hg5 hgP5)
    refine CH.pre (P := fun t => BufLk ⟨P0, P1, P2, P3, P4, P5⟩ t) ?_ ?_
    rotate_left
    · intro t _ ⟨_, htm, hl6⟩
      refine ⟨?_, ?_, ?_, ?_, ?_, htm⟩
      · rw [hl6 _ (by decide), hl5 _ (by decide), hl4 _ (by decide), hl3 _ (by decide),
          hl2 _ (by decide)]; exact hr0
      · rw [hl6 _ (by decide), hl5 _ (by decide), hl4 _ (by decide), hl3 _ (by decide)]; exact hr1
      · rw [hl6 _ (by decide), hl5 _ (by decide), hl4 _ (by decide)]; exact hs0
      · rw [hl6 _ (by decide), hl5 _ (by decide)]; exact hs1
      · rw [hl6 _ (by decide)]; exact hq
    refine setup_ch hmz hmc ?_
    exact ch_seq (R := fun _ _ => True)
      ⟨(outer_cost_12 hdg hmz hiv hmc hmul submul_cost_12 hz hef
        (by decide_cbv) (by decide_cbv) (by decide_cbv)).pre fun t _ h => ⟨_, h, hpw⟩, hoare_triv⟩
      (fun _ _ _ _ _ _ => trivial) (ch_of (finTail_cost2 hdg hmz hhr hiv hmul) hoare_triv)
  exact hch.1

/-! ## 3. Fast `bn254_pairing_check` & `pre_alt_bn128_pairing_check` (`1.186T` vs `4.582T`) -/

private def stSmallMem2 : TblState :=
  ([(nm "memzero", 9663676429), (nm "memeq", 9663676429), (nm "alloc", 2)], [], [])

private theorem stSmallMem2_sound : StateSound σ guestCtx stSmallMem2 := by
  refine ⟨fun f B hf => ?_, fun _ h => by simp [stSmallMem2] at h, fun _ h => by simp [stSmallMem2] at h⟩
  simp only [stSmallMem2, List.lookup] at hf
  split at hf
  · rename_i h; cases hf; rw [eq_of_beq h]
    exact InitECandidate.Solver.Walk.hFind23_cost (f := nm "memzero") (B := 9663676429) (by decide_cbv)
  split at hf
  · rename_i h; cases hf; rw [eq_of_beq h]
    exact InitECandidate.Solver.Walk.hFind23_cost (f := nm "memeq") (B := 9663676429) (by decide_cbv)
  split at hf
  · rename_i h; cases hf; rw [eq_of_beq h]
    exact tbC_sound _ _ (by decide_cbv)
  cases hf

private theorem cost53_fast2 : Cost σ guestCtx pcS53 19327352860 :=
  CompactCostReplay.program_cost stSmallMem2_sound (by decide_cbv)

private theorem ppS7_fast2 : Cost σ guestCtx ppS7 9663676433 :=
  CompactCostReplay.program_cost stSmallMem2_sound (by decide_cbv)

private theorem powCall_fast2 : Cost σ guestCtx (fstS pcS52) (1 + 215399887 + 0) := by
  have hpow : Inv.CalleeCostP σ guestCtx (nm "fq12_pow_words") (KeyF.PreB 3 48) 215399887 :=
    KeyF.tCL_sound KeyF.cF_ok (nm "fq12_pow_words") 3 48 215399887 (by decide_cbv)
  apply Inv.cost_of_costP_true
  refine Inv.costP_callD hpow ?_
  intro s _ _ vs hvs _
  obtain ⟨x, y, z, w, rfl, hw⟩ := evs4' hvs
  rw [ev_cw] at hw; cases hw
  exact ⟨BitVec.ofNat 64 44, rfl, by decide⟩

private theorem fq12Mul_fast2 : Cost σ guestCtx (fstS pcS51) (1 + 35007 + 0) := by
  have hmul : CalleeCost σ guestCtx (nm "fq12_mul") 35007 :=
    KeyF.tblF (f := nm "fq12_mul") (B := 35007) (by decide_cbv)
  exact cost_call (Bh := 0) hmul (by intro _ _ _ _ h; cases h)

def c474Fast : Nat :=
  max ((1 + invPriceFast12 + 0) + ((1 + 35007 + 0) +
    ((1 + 215399887 + 0) + 19327352860))) 0 + 1

private theorem cost474Fast : Cost σ guestCtx pcS47 c474Fast := by
  have h52 : Cost σ guestCtx pcS52 ((1 + 215399887 + 0) + 19327352860) := by
    rw [show pcS52 = .seq (fstS pcS52) pcS53 from rfl]; exact cost_seq powCall_fast2 cost53_fast2
  have h51 : Cost σ guestCtx pcS51 ((1 + 35007 + 0) + ((1 + 215399887 + 0) + 19327352860)) := by
    rw [show pcS51 = .seq (fstS pcS51) pcS52 from rfl]; exact cost_seq fq12Mul_fast2 h52
  have h50 : Cost σ guestCtx pcS50 ((1 + invPriceFast12 + 0) + ((1 + 35007 + 0) +
      ((1 + 215399887 + 0) + 19327352860))) := by
    rw [show pcS50 = .seq (fstS pcS50) pcS51 from rfl]
    exact cost_seq (cost_call (Bh := 0) inv_cost_fast12 (by intro _ _ _ _ h; cases h)) h51
  have h49 := iteE (σ := σ) (p := pcS49) ⟨_, rfl⟩
    (fun _ => cost_ite h50 (CallLd.costS_sound tbC_sound _ _ lskip))
  exact cost_dec (cost_seq h49 (CallLd.costS_sound tbC_sound _ _ l55))

def pcInnerKFast (K : Nat) : Nat := (K + 1) * (1320812841 + 1) + c474Fast

def pcPriceKFast (K : Nat) : Nat :=
  7 + (1 + 0 + (11 * (1 + 2) + ((1 + 9663676430 + 0) + ((1 + 9663676430 + 0) + pcInnerKFast K))))

private theorem feK2 (a : MlS) :
    Cost σ guestCtx (ProgHOL.call (some (none, none)) (nm "fe_set_one") [(cw 12), ExpHOL.var .local a])
      (1 + 9663676430 + 0) :=
  cost_call (Bh := 0) (InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv))
    (by intro _ _ _ _ h; cases h)

theorem pc_costK_fast (K : Nat) :
    Inv.CalleeCostP σ guestCtx (nm "bn254_pairing_check") (GasPc.PcPre K) (pcPriceKFast K) := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, -, hB⟩ := lookupCode_two code_pcB (by decide) hl
  have a := tbC_sound (σ := σ) _ _ alloc2
  have h16 : Inv.CostP σ guestCtx (GasPc.LP K) pcS16 (pcInnerKFast K) := by
    unfold pcS16 pcInnerKFast
    exact GasPc.decK (by decide)
      (Inv.costP_seq (R := fun _ => True) (GasPc.loopK K) (fun _ _ _ _ _ => trivial)
        (Inv.costP_of_cost cost474Fast))
  have h13 : Inv.CostP σ guestCtx (GasPc.LP K) pcS13
      ((1 + 9663676430 + 0) + ((1 + 9663676430 + 0) + pcInnerKFast K)) :=
    GasPc.scK (feK2 _) (GasPc.scK (feK2 _) (GasPc.decK (by decide) h16))
  have h2 : Inv.CostP σ guestCtx (GasPc.LP K) pcS2
      (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 +
        ((1 + 9663676430 + 0) + ((1 + 9663676430 + 0) + pcInnerKFast K))))))))))))) :=
    GasPc.dcK (by decide) a (GasPc.dcK (by decide) a (GasPc.dcK (by decide) a
      (GasPc.dcK (by decide) a (GasPc.dcK (by decide) a (GasPc.dcK (by decide) a
        (GasPc.dcK (by decide) a (GasPc.dcK (by decide) a (GasPc.dcK (by decide) a
          (GasPc.dcK (by decide) a (GasPc.dcK (by decide) a h13))))))))))
  have h0 : Inv.CostP σ guestCtx (GasPc.LP K) pcS0
      (7 + (1 + 0 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 +
        (1 + 2 + (1 + 2 + ((1 + 9663676430 + 0) + ((1 + 9663676430 + 0) + pcInnerKFast K))))))))))))))) :=
    GasPc.scK (CallLd.costS_sound tbC_sound _ _ leafInit) (GasPc.dcK (by decide) (tbC_sound _ _ mark0) h2)
  refine (h0.mono (by unfold pcPriceKFast; omega)).pre ?_
  rintro s _ ⟨hloc, P, Q, hvs, hle⟩
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨-, rfl⟩ := hvs
  exact ⟨Q, by rw [hloc]; exact hB, hle⟩

def ppPriceKFast (K : Nat) : Nat :=
  1 + InitECandidate.Solver.Improvements.FastPrimitives.udivmodPFast +
    ((1 + 0 + 0) + (0 + (1 + pcPriceKFast K + 9663676433)))

theorem pp_costG_fast :
    Inv.CalleeCostP σ guestCtx (nm "pre_alt_bn128_pairing_check") (fun _ s => GasPp.PG s) (ppPriceKFast GasPp.qMax) := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -⟩ := MemSafe.Struct.lookupCode_zero code_pp hl
  refine Inv.CostP.pre (P := fun s => GasPp.PG s) ?_ (fun s _ h => h.2)
  unfold ppBody ppS0 ppPriceKFast
  refine Inv.costP_dec fun s _ hP vm hvm _ => ?_
  obtain ⟨E, he, hn32, hgasM⟩ := hP
  obtain ⟨rfl, -⟩ := ev_gLoad_eq (g := "ev") he hvm
  unfold ppS1
  refine Inv.costP_dec fun s1 _ hs1 vn hvn _ => ?_
  subst hs1
  set s1 : PanSemStateFiniteExact 64 σ :=
    setVarHOLFinite (nm "msg") (ValueHOL.val (HolWordLab.word (fld s.memory E 112))) s
  have hmsg : s1.locals.lookup (nm "msg") =
      some (ValueHOL.val (HolWordLab.word (fld s.memory E 112))) := Spec.lk_set_self _ _ _
  have hv' := ev_lLoad_eq (x := "msg") (k := 96) hmsg hvn
  subst hv'
  set N : BitVec 64 := fld s1.memory (fld s.memory E 112) 96
  replace hn32 : N.toNat < 2 ^ 32 := hn32
  set s2 : PanSemStateFiniteExact 64 σ :=
    setVarHOLFinite (nm "n") (ValueHOL.val (HolWordLab.word N)) s1
  have hn2 : s2.locals.lookup (nm "n") = some (ValueHOL.val (HolWordLab.word N)) :=
    Spec.lk_set_self _ _ _
  unfold ppS2
  refine Band.costP_decCall
    (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True)
      InitECandidate.Solver.Improvements.FastPrimitives.udivmod_cost_fast)
    (fun _ _ _ _ _ _ => trivial)
    ((MemSafe.Rec.funSpec_udivmod_val guestCtx_code).and GasPp.udivmod_mg) ?_
  intro t _ ht vs2 hvs2 callee2 vq st2 ⟨hval, hmg⟩ _ _
  subst ht
  have he2 : evs s2 [ExpHOL.var .local (nm "n"), cw 192] =
      some [.val (.word N), .val (.word (BitVec.ofNat 64 192))] :=
    evs_cons (ev_lw hn2) (evs_cons (ev_cw _ 192) evs_nil)
  rw [he2] at hvs2; cases hvs2
  obtain ⟨Q, R, rfl, hQR⟩ := hval _ rfl N (BitVec.ofNat 64 192) rfl (by decide) (by decide)
  obtain ⟨hmw, hgw⟩ := hmg _ rfl
  have h192 : (BitVec.ofNat 64 192).toNat = 192 := by decide
  rw [h192] at hQR
  have hQ32 : Q.toNat ≤ 22369621 := by omega
  generalize hS3 : setVarHOLFinite (nm "qr") (.rStruct [.val (.word Q), .val (.word R)])
    { st2 with locals := s2.locals } = s3
  have hq3 : s3.locals.lookup (nm "qr") = some (.rStruct [.val (.word Q), .val (.word R)]) := by
    rw [← hS3]; exact Spec.lk_set_self _ _ _
  have he3 : gword s3 nmEv = some E := by
    rw [← hS3]; unfold gword at he ⊢
    change (match st2.globals.lookup nmEv with | some (.val (.word w)) => some w | _ => none) = some E
    rw [hgw]; exact he
  have hgas3 : (fld s3.memory E 64).toNat ≤ GasPp.MCap := by
    rw [← hS3]; show (fld st2.memory E 64).toNat ≤ GasPp.MCap; rw [hmw]; exact hgasM
  have hcg : CalleeCost σ guestCtx (nm "charge_gas") 0 := tbC_sound _ _ (by decide_cbv)
  unfold ppS3
  refine Inv.costP_seq (R := fun u => u.locals = s3.locals ∧ Q.toNat ≤ GasPp.qMax)
    (Inv.costP_callD (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hcg)
      (fun _ _ _ _ _ _ => trivial)) ?_ ?_
  · refine hoare_callD (charge_spec guestCtx_code) ?_
    intro u _ hu vs3 hvs3 callee3 v3 st3 hcgS _ _
    subst hu
    obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hvs3
    rw [evs_nil] at hr3; cases hr3
    have hqr0 : ev u (.rfield 0 (ExpHOL.var .local (nm "qr"))) = some (.val (.word Q)) := by
      rw [ev_rfield_wv (ws := [Q, R]) (by show u.locals.lookup _ = _; exact hq3) (i := 0) (by simp)]; rfl
    rw [ev_add2 (ev_mul2 (ev_cw u 34000) hqr0) (ev_cw u 45000)] at ha3; cases ha3
    obtain ⟨e3, a3', hvsEq, he3', -, hres⟩ := hcgS (by simp [Good])
    simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvsEq
    subst hvsEq
    have heEq : e3 = E := Option.some.inj (he3'.symm.trans he3)
    subst heEq
    rcases hres with ⟨hbad, -⟩ | ⟨-, hle, -⟩
    · cases hbad
    · have haVal : (BitVec.ofNat 64 34000 * Q + BitVec.ofNat 64 45000).toNat = 34000 * Q.toNat + 45000 := by
        rw [BitVec.toNat_add, BitVec.toNat_mul, BitVec.toNat_ofNat, BitVec.toNat_ofNat]
        rw [Nat.mod_eq_of_lt (by decide : 34000 < 2 ^ 64), Nat.mod_eq_of_lt (by decide : 45000 < 2 ^ 64)]
        rw [Nat.mod_eq_of_lt (by omega : 34000 * Q.toNat < 2 ^ 64),
            Nat.mod_eq_of_lt (by omega : 34000 * Q.toNat + 45000 < 2 ^ 64)]
      have hle' : (BitVec.ofNat 64 34000 * Q + BitVec.ofNat 64 45000).toNat ≤ (fld u.memory e3 64).toNat :=
        BitVec.le_def.mp hle
      rw [haVal] at hle'
      exact ⟨rfl, by unfold GasPp.qMax GasPp.MCap at *; omega⟩
  unfold ppS4
  refine Inv.costP_seq (R := fun u => u.locals = s3.locals ∧ Q.toNat ≤ GasPp.qMax)
    (Inv.costP_of_cost (CallLd.costS_sound tbD_sound _ _ ppS5_c)) ?_ ?_
  · unfold ppS5
    exact hoare_ite hoare_raise (hoare_skip fun u _ ⟨h, _⟩ _ => h)
  unfold ppS6
  refine Band.costP_decCall (pc_costK_fast (σ := σ) GasPp.qMax) ?_ (funSpec_true _)
    (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost ppS7_fast2)
  intro u _ ⟨hul, hQK⟩ vs4 hvs4 callee4
  obtain ⟨a1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs4
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2; cases hr2
  rw [ev_rfield_wv (ws := [Q, R]) (by show u.locals.lookup _ = _; rw [hul]; exact hq3) (i := 0) (by simp)] at ha2
  simp only [Option.some.injEq, List.getElem_cons_zero] at ha2
  subst ha2
  exact ⟨a1, Q, rfl, hQK⟩

/-! ## 4. Fast `pre_modexp` (`~750B` vs `2.2T`, replacing `buffer_read = 274.9B` with `19.3B`) -/

section ModexpFast2
open InitECandidate.Solver.MemSafe.Mod ModexpLocalRules ModexpGuardedCost
open InitECandidate.Solver.ModB
open InitECandidate.Solver.ModB.ModexpFastV

def preModexpBFast2 : Nat := 750000000000

private theorem cBufRead23 : CalleeCost σ guestCtx (nm "buffer_read") 19327352860 :=
  InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)

private theorem decCallAllocHP2 {L : LF} {x : MlS} {args : List (ExpHOL 64)} {k : ProgHOL 64} {Bk : Nat}
    (hx : freshIn L x = true)
    (hk : Inv.CostP σ guestCtx (fun s => Hold ((x, isW) :: L) s ∧ HeapOK s) k Bk) :
    Inv.CostP σ guestCtx (Hold L) (.decCall x .one (nm "alloc") args k) (1 + 2 + Bk) := by
  refine Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True)
      (tc (f := nm "alloc") (B := 2) (by decide_cbv)))
    (fun _ _ _ _ _ _ => trivial) (Spec.Inv.funSpec_alloc guestCtx_code) ?_
  intro s _ hL vs _ _ v st hR _ _
  obtain ⟨N, P0, Q0, -, -, rfl, hhp1, -, -, -, hQv, hQle⟩ := hR v rfl
  refine hk.pre ?_
  intro t _ ht; subst ht
  refine ⟨hold_cons (by rw [Spec.lk_set_self]; exact ⟨P0, rfl⟩) (hold_set hx _ hL),
    Q0, hhp1, hQle, by rw [hQv]; omega⟩

private def brHpEntries : EntryList :=
  [fnEntry Guest.Software.guestFn_memcpy,
   fnEntry Guest.Software.guestFn_memzero,
   fnEntry Guest.Software.guestFn_buffer_read]

private theorem brHpEntries_valid : ∀ e ∈ brHpEntries, guestCode e.1 = some e.2 := by
  intro e he
  simp only [brHpEntries, List.mem_cons, List.not_mem_nil, or_false] at he
  rcases he with rfl | rfl | rfl
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 16) (by decide +kernel)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 17) (by decide +kernel)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 462) (by decide +kernel)) ⟨_, rfl⟩

private theorem brHpEntries_gw : brHpEntries.all (fun e => gwFreeB Spec.Inv.hpN (brHpEntries.map Prod.fst) e.2.2.1) = true := by
  decide_cbv

private theorem gw_hp_br :
    FunSpec σ guestCtx (nm "buffer_read") (fun _ s _ t => t.globals.lookup Spec.Inv.hpN = s.globals.lookup Spec.Inv.hpN) :=
  funSpec_gw (by rw [guestCtx_code]; exact closed_of_entries (chk := gwFreeB Spec.Inv.hpN) brHpEntries_valid brHpEntries_gw) (by decide)

private theorem seqHP_br2 {L : LF} {off : ExpHOL 64} {len dst : String} {k : ProgHOL 64} {Bk : Nat}
    (hk : Inv.CostP σ guestCtx (fun s => Hold L s ∧ HeapOK s) k Bk) :
    Inv.CostP σ guestCtx (fun s => Hold L s ∧ HeapOK s) (.seq (pmBr off len dst) k)
      ((1 + 19327352860 + 0) + Bk) := by
  refine Inv.costP_seq
    (Inv.costP_of_cost (callC cBufRead23 _))
    ?_ hk
  refine hoare_callD gw_hp_br ?_
  intro s _ ⟨hL, HP, hHPg, hHPle, hHP8⟩ _ _ _ _ st hgw _ _
  exact ⟨hL, HP, by show st.globals.lookup Spec.Inv.hpN = _; rw [hgw]; exact hHPg, hHPle, hHP8⟩

theorem pre_modexp_cost_fast2 : CalleeCost σ guestCtx (nm "pre_modexp") preModexpBFast2 := by
  have hbit : FunSpec σ guestCtx (nm "be_top_bit") bitReturn := by
    intro vs body cl sh hl s hs loc r hr p n args cap v hret
    obtain ⟨w, hw, how⟩ := TopBitFunction.funSpec_bounded (σ := σ) guestCtx_code vs body cl sh hl s hs loc r hr p n
      args cap v hret
    exact ⟨w, congrArg some hw, how⟩
  have cU256 : CalleeCost σ guestCtx (nm "u256_from_be") 34359738381 := tc (by decide_cbv)
  have cSat : CalleeCost σ guestCtx (nm "sat_word") 0 := tc (by decide_cbv)
  have cMin : CalleeCost σ guestCtx (nm "min") 0 := tc (by decide_cbv)
  have cMgas : CalleeCost σ guestCtx (nm "modexp_gas") 6 := tc (by decide_cbv)
  have cChg : CalleeCost σ guestCtx (nm "charge_gas") 0 := tc (by decide_cbv)
  have cAlloc : CalleeCost σ guestCtx (nm "alloc") 2 := tc (by decide_cbv)
  have cMark : CalleeCost σ guestCtx (nm "heap_mark") 0 := tc (by decide_cbv)
  have cRel : CalleeCost σ guestCtx (nm "heap_release") 0 := tc (by decide_cbv)
  have hbody : Inv.CostP σ guestCtx (Hold []) pmBody preModexpBFast2 := by
    unfold pmBody pmHdr pmBl pmBlen pmEl pmElen pmMl pmMlen pmExp pmHlen pmHead pmCost pmCharge pmOut pmMk
      pmA1 pmA2 pmA3 pmC preModexpBFast2
    exact Inv.CostP.mono
      (decK (by decide)
      (decK (by decide)
      (decK (by decide)
      (decK (by decide)
      (seqK (callC cBufRead23 _) (by decide)
      (decCallK (by decide) cU256
      (decCallW (by decide) cSat
      (ModB.guardA (x := "blen") (by simp)
      (decCallK (by decide) cU256
      (decCallW (by decide) cSat
      (ModB.guardA (x := "elen") (by simp)
      (decCallK (by decide) cU256
      (decCallW (by decide) cSat
      (ModB.guardA (x := "mlen") (by simp)
      (decK (by decide)
      (decCallK (by decide) cMin
      (seqK (callC cBufRead23 _) (by decide)
      (decCallK (by decide) cU256
      (decCallK (by decide) cMgas
      (seqK (callC cChg _) (by decide)
      (seqK (cost_ite (cost_decCall cAlloc
          (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_return _)))) cost_skip) (by decide)
      (decCallK (by decide) cAlloc
      (decCallK (by decide) cMark
      (decCallK (by decide) cAlloc
      (decCallK (by decide) cAlloc
      (decCallAllocHP2 (by decide)
      (seqHP_br2 (seqHP_br2 (seqHP_br2
      (Inv.costP_seq (R := fun _ => True)
        (Inv.costP_callD (mx_callee_V hbit) fun s _ ⟨hL, hHP⟩ vs hvs callee =>
          ⟨ModB.modexp_pre (by simp) (by simp) (by simp) s (by trivial) hL vs hvs callee, hHP⟩)
        (fun _ _ _ _ _ => trivial)
        (Inv.costP_of_cost (cost_seq (callC cRel _)
          (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_return _)))))))))))))))))))))))))))))))))))
      (by decide +kernel)
  intro vs body lc rs hl
  obtain ⟨ps, hbody'⟩ := lookupCode_some hl
  rw [guestCtx_code, code_pre_modexp] at hbody'
  have he : body = pmBody := (congrArg (fun row => row.2.1) (Option.some.inj hbody')).symm
  rw [he]
  exact Inv.cost_of_costP_true (hbody.pre (fun _ _ _ => fun p hp => by simp at hp))

end ModexpFast2

/-! ## 5. Fast `run_precompile`, `frame_prologue`, `frame_start` (`1.419T` vs `4.814T`) -/

def handlerBoundGFast : Nat := ppPriceKFast GasPp.qMax

private theorem pricesGFast :
    BlsCompactRun.names.all (fun f =>
      BlsCompactRun.overrideNamesG.contains f ||
        match BlsCompactRun.small.1.lookup f with
        | some b => Nat.ble b handlerBoundGFast
        | none => false) = true := by
  decide +kernel

private theorem g1_le2 : InitECandidate.Solver.KeyF.BlsGas.preG1MsmBG ≤ handlerBoundGFast := by decide +kernel
private theorem g2_le2 : InitECandidate.Solver.KeyF.BlsGas.preG2MsmBG ≤ handlerBoundGFast := by decide +kernel
private theorem px_le2 : InitECandidate.Solver.KeyF.BlsGas.prePxBG ≤ handlerBoundGFast := by decide +kernel
private theorem mx_le2 : preModexpBFast2 ≤ handlerBoundGFast := by decide +kernel

def runBFast : Nat := 1 + handlerBoundGFast

theorem run_costG_fast :
    Inv.CalleeCostP σ guestCtx (nm "run_precompile") (fun _ s => GasPp.PG s) runBFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨ret, hc⟩ := declPair_valid (d := Guest.Software.guestFn_run_precompile)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 830) (by decide +kernel)) ⟨_, rfl⟩
  have hn : (declPair Guest.Software.guestFn_run_precompile).1 = nm "run_precompile" := rfl
  rw [hn] at hc
  obtain rfl := InitECandidate.Solver.Band.lookupCode_body hc hl
  have allHandlers : ∀ f ∈ BlsCompactRun.names, Inv.CalleeCostP σ guestCtx f
      (fun _ s => GasPp.PG s) handlerBoundGFast := by
    intro f hf
    by_cases hp : f = nm "pre_alt_bn128_pairing_check"
    · subst hp; exact pp_costG_fast
    · by_cases hg1 : f = nm "pre_bls_g1_msm"
      · subst hg1; exact InitECandidate.Solver.KeyF.BlsGas.pre_bls_g1_msm_costG.mono g1_le2
      · by_cases hg2 : f = nm "pre_bls_g2_msm"
        · subst hg2; exact InitECandidate.Solver.KeyF.BlsGas.pre_bls_g2_msm_costG.mono g2_le2
        · by_cases hpx : f = nm "pre_bls_pairing"
          · subst hpx; exact InitECandidate.Solver.KeyF.BlsGas.pre_bls_pairing_costG.mono px_le2
          · by_cases hmx : f = nm "pre_modexp"
            · subst hmx; exact Inv.calleeCostP_of_calleeCost (pre_modexp_cost_fast2.mono' mx_le2)
            · have h := List.all_eq_true.mp pricesGFast f hf
              have hne : BlsCompactRun.overrideNamesG.contains f = false := by
                cases hc : BlsCompactRun.overrideNamesG.contains f
                · rfl
                · exfalso
                  have hm : f ∈ BlsCompactRun.overrideNamesG := List.contains_iff_mem.mp hc
                  simp only [BlsCompactRun.overrideNamesG, List.mem_cons, List.not_mem_nil, or_false] at hm
                  rcases hm with h1 | h1 | h1 | h1 | h1
                  · exact hp h1
                  · exact hg1 h1
                  · exact hg2 h1
                  · exact hpx h1
                  · exact hmx h1
              rw [hne, Bool.false_or] at h
              split at h
              · rename_i b hb
                exact (Inv.calleeCostP_of_calleeCost
                  ((calleeCost_of_tbl (BlsCompactRun.small_sound (σ := σ)).1 hb).mono'
                    (Nat.le_of_ble_eq_true h)))
              · cases h
  have hstep := InitECandidate.Solver.Band.dcost_one (P := fun s => GasPp.PG s) allHandlers
    (fun _ h _ _ => h) BlsCompactRun.installed BlsCompactRun.dispatch_shape
  exact hstep.pre fun _ _ h => h.2

def bRestGFast : Nat :=
  1 + InitECandidate.Solver.Improvements.FastPrimitives.precompileIndexPFast + (1 + runBFast)

private theorem proPre_costG_fast : Inv.CostP σ guestCtx (fun u => GasPp.PG u) proPre
    (max (1 + InitECandidate.Solver.Improvements.FastPrimitives.precompileIndexPFast +
      max (max (1 + runBFast + 0) 0 + 0) 0) 0) := by
  unfold proPre
  refine Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)
  refine Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True)
    InitECandidate.Solver.Improvements.FastPrimitives.precompile_index_cost_fast)
    (fun _ _ _ _ _ _ => trivial) (pi_mw.and pi_gw) ?_
  intro s _ hs vs _ callee v st ⟨hm, hg⟩ _ _
  refine Inv.CostP.pre (P := fun u => GasPp.PG u) ?_ fun t _ ht => ?_
  · refine Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (cost_return _))
    refine Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)
    exact Inv.costP_callD run_costG_fast (fun u _ hu _ _ _ => hu.1.1)
  · subst ht; exact pg_congr (s := s) hm hg hs.1

private theorem proRest_costG_fast : Inv.CostP σ guestCtx (fun u => GasPp.PG u) proRest bRestGFast := by
  unfold proRest
  refine Inv.costP_dec fun s _ hs v _ _ => ?_
  refine Inv.CostP.pre (P := fun u => GasPp.PG u) ?_ fun t _ ht => by subst ht; exact hs
  refine (Inv.costP_seq (R := fun _ => True) proPre_costG_fast (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_seq cost_skip (cost_return _)))).mono ?_
  unfold bRestGFast; omega

def bProFast : Nat := 0 + (bXfer + bRestGFast)

theorem pro_cost_fast {M : Nat} (hM : M ≤ GasPp.MCap) :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "frame_prologue") (sg0 [Hooks.gJn])
      (PreInvX guestC tEV tCK GP GR M) bProFast := by
  have hH := (Hooks.frameCfg_guestHooksR (σ := σ)).hooks
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -⟩ := lookupCode_zero code_pro hl
  rintro s0 hs0 ⟨hloc, Γ, p, hG, hps, -, ⟨⟨hx0, hΦ⟩, hJ0⟩⟩ hgood
  obtain ⟨fs, hch0, hE0⟩ := hx0
  obtain ⟨e, c, rest, hfs, -, -, -⟩ := hch0.chain
  have hk0 : KP Hooks.guestHooksR [Hooks.gJn] Γ s0 p fs e (fld s0.memory e 112) s0 :=
    ⟨hJ0, Γ, p, runT_refl hG hps, hch0, hE0, le_refl _, rfl⟩
  have he0 : gword s0 nmEv = some e := by
    obtain ⟨-, Γ1, p1, -, hch, -⟩ := hk0
    exact ev_head (hfs ▸ hch)
  refine (?_ : Inv.CostP σ guestCtx (fun u => u = s0) proBody bProFast) s0 hs0 rfl hgood
  unfold proBody bProFast
  refine Inv.costP_seq (R := fun t => t = s0) (Inv.costP_of_cost (prc (by decide_cbv))) ?_ ?_
  · intro s hs hp ht hr
    exact Frames.hoare_of_hoareG (hoareG_skip (X := guestCtx) (P := fun t => t = s0)
      (Q := fun ro t => ro = none → t = s0) fun _ _ h _ => h) s hs hp ht hr
  refine costP_dec_pt fun vm hvm _ => ?_
  obtain ⟨rfl, -⟩ := ev_gLoad_eq he0 hvm
  have hu1 := kp_locals hH hk0 (setVarHOLFinite (nm "msg") (.val (.word (fld s0.memory e 112))) s0).locals
  have hm1 : (setVarHOLFinite (nm "msg") (.val (.word (fld s0.memory e 112))) s0).locals.lookup (nm "msg") =
      some (.val (.word (fld s0.memory e 112))) := lk_set_self _ _ _
  refine Inv.costP_seq (R := fun u => GasPp.PG u) (proXfer_cost hfs hu1 hm1) ?_ proRest_costG_fast
  intro s hs hp ht hr
  have hFC := Hooks.frameCfg_guestHooksR (σ := σ)
  have H := Frames.hoare_of_hoareG (pro_xfer hFC (Frames.proCallees_guestR Calls.preHyps_guestR)
    hfs hu1 hm1) s hs hp ht
  rcases H with ⟨-, hk, -⟩ | ⟨h0, -⟩
  · exact pg_of_kp hfs (le_trans hΦ hM) hk
  · exact absurd hr h0

def bFstFast : Nat := (1 + bProFast + 3) + 0

theorem fst_cost_fast {M : Nat} (hM : M ≤ GasPp.MCap) :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "frame_start") (sg0 [Hooks.gJn])
      (PreInvX guestC tEV tCK GP GR M) bFstFast := by
  have hH := (Hooks.frameCfg_guestHooksR (σ := σ)).hooks
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -⟩ := lookupCode_zero code_start hl
  rintro s hs ⟨hloc, Γ, p, hG, hps, -, ⟨⟨hx0, hΦ⟩, hJ0⟩⟩ hgood
  refine (?_ : Inv.CostP σ guestCtx (fun u => u = s) startBody bFstFast) s hs rfl hgood
  unfold startBody bFstFast
  refine costP_dec_pt fun v1 _ _ => ?_
  refine costP_dec_pt fun v2 _ _ => ?_
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (prc (by decide_cbv)))
  refine Inv.costP_call (Bh := 3) (pro_cost_fast (M := M) hM) ?_ ?_
  · rintro u - rfl vs' hvs' callee'
    obtain rfl := evs_zero hvs'
    refine ⟨Γ, p, (G_locFree hH _ _ _).mpr hG, by rw [ptrsOf_congr rfl]; exact hps,
      ⟨rfl, fun i pt w hpt _ => by simp [sg0] at hpt⟩, ⟨⟨(chainX_locFree.entry _ _).mpr ((chainX_locFree.setVar _ _ _).mpr
        ((chainX_locFree.setVar _ _ _).mpr hx0)), ?_⟩, jrNZ_congr rfl hJ0⟩⟩
    rw [phi_locFree.entry, phi_locFree.setVar, phi_locFree.setVar]; exact hΦ
  · intro _ _ _ _ h
    simp only [Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨-, rfl, rfl, rfl⟩ := h
    exact prc (by decide_cbv)

#eval ("bSubmul12", bSubmul12)
#eval ("invPriceFast12", invPriceFast12)
#eval ("c474Fast", c474Fast)
#eval ("ppPriceKFast qMax", ppPriceKFast GasPp.qMax)
#eval ("runBFast", runBFast)
#eval ("bFstFast", bFstFast)

end InitECandidate.Solver.M6.RunPreFastG

#print axioms InitECandidate.Solver.M6.RunPreFastG.inv_cost_fast12
#print axioms InitECandidate.Solver.M6.RunPreFastG.pp_costG_fast
#print axioms InitECandidate.Solver.M6.RunPreFastG.pre_modexp_cost_fast2
#print axioms InitECandidate.Solver.M6.RunPreFastG.run_costG_fast
#print axioms InitECandidate.Solver.M6.RunPreFastG.fst_cost_fast
