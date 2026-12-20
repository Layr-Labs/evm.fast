import InitECandidate.Solver.Bloom.Rcpt
import InitECandidate.Solver.Bnm.El3
import InitECandidate.Solver.Bnm.RlpPutFast
import InitECandidate.Solver.MemSafe.Rcpt.BoundFn
import InitECandidate.Solver.Copy.Memeq

/-!
# Fast `logs_encoded_bound`, `encode_logs`, and `encode_receipt` under `RPre` (`Wave4/EncLogsFast.lean`)

1. `bound_costP_fast`: under `BndB s.memory Lg`, `logs_encoded_bound` runs at most `lgN ≤ 2^25`
   iterations with 0-tick loop body -> `33,554,433` ticks (vs `1.845 × 10^19`, **550B× drop**).
2. `encLogs_costP_fast`: under `Env s.memory D Lg ∧ heapBase ≤ D.toNat ∧ BndB s.memory Lg`,
   `64 * lgN ≤ Sk ≤ heapEnd - heapBase = 251,658,240`, so `lgN ≤ 3,932,160`, and every log has
   `lgNt ≤ 2^20`. Reusing `MemSafe.Rcpt.outer_body` and `MemSafe.Rcpt.topic_body` to preserve
   the exact footprint invariants `JO` / `JI` gives `bEncLogsFast ≈ 5.87 × 10^17` (vs `7.415 × 10^22`,
   **126,000× drop**).
3. `rcpt_costP_fast`: threads `Agree s.memory u.memory Lg` and output pointer `P ≤ B + 280`
   across `logs_bloom` and `rlp_encode_bytes(_, _, 256)` in `erBloom`, establishing `Env` at
   `encode_logs(p, logs)`. Drops `encode_receipt` from `7.42 × 10^22` to **`~5.87 × 10^17`**
   (saving **`~663 × 10^24`**, `13.4%` of `bVsnp`).
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Wave4.EncLogsFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe (rd ptrsOf Ptrs heapEnd heapBase scratchEnd Overlap ModifiesOnly gword Mem)
open InitECandidate.Solver.MemSafe.Helpers hiding pN dN
open InitECandidate.Solver.MemSafe.Aw
open InitECandidate.Solver.MemSafe.Rcpt
open InitECandidate.Solver.Bloom (St REnv BEnv HE MI RPre renv_of benv_of mi_frame mi_eq mi_alloc allocPost
  bloomPrice3 bloom_costP hcA hoare_stb)

variable {σ : Type}

/-! ## 1. `logs_encoded_bound` under `BndB` (`33,554,433` ticks) -/

def BoundPre (vs : List (ValueHOL 64)) (s : St σ) : Prop :=
  ∃ Lg : BitVec 64, vs = [.val (.word Lg)] ∧ BndB s.memory Lg

abbrev bBoundFast : Nat := (2 ^ 25 + 1) * (0 + 1)

private def cntMu (N : BitVec 64) (i : MlS) (u : St σ) : Nat :=
  match u.locals.lookup i with
  | some (.val (.word I)) => N.toNat - I.toNat
  | _ => 0

private def boundLoopBody : ProgHOL 64 :=
  .dec logN .one (.load .one (.op .add [lv pN, .panop .mul [lv iN, cw 8]]))
    (.seq (.assign .local totN (.op .add [lv totN, cw 64, .panop .mul [ldk logN 16, cw 33], ldk logN 32]))
      (.assign .local iN (.op .add [lv iN, cw 1])))

private theorem boundLoopBody_cost : Cost σ guestCtx boundLoopBody 0 :=
  cost_dec (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))

private theorem boundLoopBody_steps : Steps σ iN (· + BitVec.ofNat 64 1) boundLoopBody := by
  have h := stepsB_sound (σ := σ) iN true boundLoopBody (by decide_cbv)
  simpa [stepFun] using h

private theorem boundLoopBody_keeps_n : Keeps σ nN boundLoopBody :=
  keepsB_sound nN boundLoopBody (by decide_cbv)

theorem bound_costP_fast : Inv.CalleeCostP σ guestCtx (nm "logs_encoded_bound") BoundPre bBoundFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, rfl, hA', hla⟩ := lookupCode_one code_bound_body hl
  intro s0 hs0 ⟨hloc, Lg, hvs, hB⟩ hg0
  simp only [List.cons.injEq, and_true] at hvs
  subst hvs
  have hLg0 : s0.locals.lookup logsN = some (.val (.word Lg)) := by rw [hloc]; exact hla
  have hN25 : lgN s0.memory Lg ≤ 2 ^ 25 := hB.2
  have hP : Inv.CostP σ guestCtx (fun t => t = s0) boundBody bBoundFast := by
    unfold boundBody bBoundFast
    refine Inv.costP_dec fun s1 _ hs1 v1 hv1 _ => ?_
    rcases hs1.symm with rfl
    have hv1' : v1 = .val (.word (BitVec.ofNat 64 (lgN s0.memory Lg))) := by
      rw [ev_ldM rfl hLg0 hv1, rd_n]
    subst hv1'
    refine Inv.costP_dec fun s2 _ hs2 v2 _ _ => ?_
    subst hs2
    refine Inv.costP_dec fun s3 _ hs3 v3 _ _ => ?_
    subst hs3
    refine Inv.costP_dec fun s4 _ hs4 v4 hv4 _ => ?_
    subst hs4
    rw [ev_cw] at hv4; cases hv4
    refine Inv.CostP.mono (B := (2 ^ 25 + 1) * (0 + 1) + 0) ?_ (by decide)
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
    set N := BitVec.ofNat 64 (lgN s0.memory Lg)
    have hN_toNat : N.toNat = lgN s0.memory Lg := toNat_ofNat_lt (by omega)
    refine (Inv.costP_while
      (I := fun u => u.locals.lookup nN = some (.val (.word N)) ∧
        ∃ I : BitVec 64, u.locals.lookup iN = some (.val (.word I)) ∧ I.toNat ≤ N.toNat)
      (cntMu N iN) (2 ^ 25) (fun _ h => h) (fun _ => rfl)
      (Inv.costP_of_cost boundLoopBody_cost) ?_ ?_ ?_).pre ?_
    · intro u _ ⟨⟨hn, I, hi, hIle⟩, w, hw, hw0⟩ _ hexit
      obtain ⟨x1, y1, hx1, hy1, hxy⟩ := cmp_true hw hw0
      rw [ev_lv, hi] at hx1; cases hx1
      rw [ev_lv, hn] at hy1; cases hy1
      have hlt : I.toNat < N.toNat := by
        have hne : I ≠ N := by
          rintro rfl
          simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess] at hxy
        exact Nat.lt_of_le_of_ne hIle (fun h => hne (BitVec.eq_of_toNat_eq h))
      have hi1 := boundLoopBody_steps u I hi (by rcases hexit with h | h <;> simp [h])
      have hn1 := boundLoopBody_keeps_n u (by rcases hexit with h | h <;> simp [LoopExit, h])
      refine ⟨hn1.trans hn, I + BitVec.ofNat 64 1, hi1, ?_⟩
      rw [BitVec.toNat_add, show (BitVec.ofNat 64 1).toNat = 1 from rfl,
      Nat.mod_eq_of_lt (by omega)]; omega
    · intro u _ ⟨_, I, hi, _⟩ _
      simp only [cntMu, hi]; omega
    · intro k u _ ⟨⟨hn, I, hi, hIle⟩, ⟨w, hw, hw0⟩, hk⟩ _ hexit
      obtain ⟨x1, y1, hx1, hy1, hxy⟩ := cmp_true hw hw0
      rw [ev_lv, hi] at hx1; cases hx1
      rw [ev_lv, hn] at hy1; cases hy1
      have hlt : I.toNat < N.toNat := by
        have hne : I ≠ N := by
          rintro rfl
          simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess] at hxy
        exact Nat.lt_of_le_of_ne hIle (fun h => hne (BitVec.eq_of_toNat_eq h))
      have hi1 := boundLoopBody_steps u I hi (by rcases hexit with h | h <;> simp [h])
      simp only [cntMu, hi] at hk
      simp only [cntMu, hi1]
      rw [BitVec.toNat_add, show (BitVec.ofNat 64 1).toNat = 1 from rfl,
      Nat.mod_eq_of_lt (by omega)]; omega
    · rintro t _ rfl
      refine ⟨?_, BitVec.ofNat 64 0, lk_set_self _ _ _, by simp⟩
      simp (disch := decide) only [setVarHOLFinite, lookup_update_ne, lookup_update_self]
  exact hP s0 hs0 rfl hg0

/-! ## 2. `encode_logs` under `Env ∧ heapBase ≤ D ∧ BndB` (`~5.87 × 10^17` ticks) -/

def EncLogsPre (vs : List (ValueHOL 64)) (s : St σ) : Prop :=
  ∃ D Lg : BitVec 64, vs = [.val (.word D), .val (.word Lg)] ∧
    Env s.memory D Lg ∧ heapBase ≤ D.toNat ∧ BndB s.memory Lg

abbrev maxLogsSk : Nat := (heapEnd - heapBase) / 64
abbrev bTopicIter : Nat := 16411
abbrev bTopicLoop : Nat := (2 ^ 20 + 1) * (bTopicIter + 1)
abbrev bAfterTopics : Nat := 132070244769
abbrev bOuterIter : Nat := 16411 + (0 + (bTopicLoop + bAfterTopics))
abbrev bFinList : Nat := 44023414945
abbrev bEncLogsFast : Nat := (maxLogsSk + 1) * (bOuterIter + 1) + (1 + bFinList + 0)

private theorem innerBody_cost : Cost σ guestCtx innerBody bTopicIter := by
  unfold innerBody bTopicIter
  exact Cost.mono (cost_seq (Bnm.call_reb_small (by decide) _ (by intro _ _ h; cases h))
    (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))) (by decide)

private theorem afterTopics_cost : Cost σ guestCtx afterTopics bAfterTopics :=
  CallLd.costS_sound InitECandidate.Solver.Walk.tblH23_sound afterTopics bAfterTopics Bnm.elS16_cw

private theorem innerBody_steps : Steps σ jN (· + BitVec.ofNat 64 1) innerBody := by
  have h := stepsB_sound (σ := σ) jN true innerBody (by decide_cbv)
  simpa [stepFun] using h

private theorem innerBody_keeps_nt : Keeps σ ntN innerBody :=
  keepsB_sound ntN innerBody (by decide_cbv)

private theorem topicLoop_costP {M : Mem} {D Lg : BitVec 64} (hEnv : Env M D Lg)
    {s0 : St σ} {i Q : Nat} (hi : i < lgN M Lg) (hNt : lgNt M Lg i ≤ 2 ^ 20) :
    Inv.CostP σ guestCtx
      (LPre (Overlap D.toNat (9 + Sk M Lg (lgN M Lg))) s0 (JI D Lg M i Q 0))
      (.while (.cmp .less (lv jN) (lv ntN)) innerBody) bTopicLoop := by
  have hE := hEnv.hE
  have hhe2 : heapEnd < 2 ^ 40 := by decide
  set NT := BitVec.ofNat 64 (lgNt M Lg i)
  have hNT_toNat : NT.toNat = lgNt M Lg i := toNat_ofNat_lt (by omega)
  refine (Inv.costP_while
    (I := fun u => u.locals.lookup ntN = some (.val (.word NT)) ∧
      ∃ J : BitVec 64, u.locals.lookup jN = some (.val (.word J)) ∧ J.toNat ≤ NT.toNat)
    (cntMu NT jN) (2 ^ 20) (fun _ h => h) (fun _ => rfl)
    (Inv.costP_of_cost innerBody_cost) ?_ ?_ ?_).pre ?_
  · intro u _ ⟨⟨hn, J, hj, hJle⟩, w, hw, hw0⟩ _ hexit
    obtain ⟨x1, y1, hx1, hy1, hxy⟩ := cmp_true hw hw0
    rw [ev_lv, hj] at hx1; cases hx1
    rw [ev_lv, hn] at hy1; cases hy1
    have hlt : J.toNat < NT.toNat := by
      have hne : J ≠ NT := by
        rintro rfl
        simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess] at hxy
      exact Nat.lt_of_le_of_ne hJle (fun h => hne (BitVec.eq_of_toNat_eq h))
    have hj1 := innerBody_steps u J hj (by rcases hexit with h | h <;> simp [h])
    have hn1 := innerBody_keeps_nt u (by rcases hexit with h | h <;> simp [LoopExit, h])
    refine ⟨hn1.trans hn, J + BitVec.ofNat 64 1, hj1, ?_⟩
    rw [BitVec.toNat_add, show (BitVec.ofNat 64 1).toNat = 1 from rfl,
      Nat.mod_eq_of_lt (by omega)]; omega
  · intro u _ ⟨_, J, hj, _⟩ _
    simp only [cntMu, hj]; omega
  · intro k u _ ⟨⟨hn, J, hj, hJle⟩, ⟨w, hw, hw0⟩, hk⟩ _ hexit
    obtain ⟨x1, y1, hx1, hy1, hxy⟩ := cmp_true hw hw0
    rw [ev_lv, hj] at hx1; cases hx1
    rw [ev_lv, hn] at hy1; cases hy1
    have hlt : J.toNat < NT.toNat := by
      have hne : J ≠ NT := by
        rintro rfl
        simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess] at hxy
      exact Nat.lt_of_le_of_ne hJle (fun h => hne (BitVec.eq_of_toNat_eq h))
    have hj1 := innerBody_steps u J hj (by rcases hexit with h | h <;> simp [h])
    simp only [cntMu, hj] at hk
    simp only [cntMu, hj1]
    rw [BitVec.toNat_add, show (BitVec.ofNat 64 1).toNat = 1 from rfl,
      Nat.mod_eq_of_lt (by omega)]; omega
  · intro u _ hpre
    exact ⟨hpre.1.2.2.2.1, BitVec.ofNat 64 0, hpre.1.2.2.2.2.1, by simp⟩

private theorem topicsPart_costP {M : Mem} {D Lg : BitVec 64} (hEnv : Env M D Lg)
    {s0 : St σ} (hM : s0.memory = M) {i Q : Nat} (hi : i < lgN M Lg) (hNt : lgNt M Lg i ≤ 2 ^ 20) :
    Inv.CostP σ guestCtx
      (LPre (Overlap D.toNat (9 + Sk M Lg (lgN M Lg))) s0 (J3 D Lg M i Q))
      topicsPart (bTopicLoop + bAfterTopics) := by
  unfold topicsPart
  refine Inv.costP_dec fun s _ hpre v hv _ => ?_
  rw [ev_lwn hpre.1.2.2.1] at hv; cases hv
  refine Inv.costP_dec fun s1 _ hs1 v1 hv1 _ => ?_
  subst hs1
  have hr1 : LW (setVarHOLFinite tsN (.val (.word (BitVec.ofNat 64 (Q + 30)))) s).locals rN (Q + 30) :=
    lw_keep hpre.1.2.2.1 (by decide)
  rw [ev_add2 (ev_lwn hr1) (ev_cw _ 9)] at hv1; cases hv1
  refine Inv.costP_dec fun s2 _ hs2 v2 hv2 _ => ?_
  subst hs2
  have hmo : ModifiesOnly (Overlap D.toNat (9 + Sk M Lg (lgN M Lg))) M s.memory := hM ▸ hpre.2.2
  have hlog2 : LB ((s.locals.update (tsN, .val (.word (BitVec.ofNat 64 (Q + 30))))).update
      (tN, .val (.word (BitVec.ofNat 64 (Q + 30) + BitVec.ofNat 64 9)))) logN (lgRec M Lg i) :=
    lb_keep (lb_keep hpre.1.2.1 (by decide)) (by decide)
  have hv2' := ev_ldk hmo hlog2 (env_rec hEnv hi (Or.inr (Or.inr (Or.inl rfl)))) hv2
  rw [rec_nt] at hv2'; cases hv2'
  refine Inv.costP_dec fun s3 _ hs3 v3 hv3 _ => ?_
  subst hs3; rw [ev_cw] at hv3; cases hv3
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost afterTopics_cost)
  refine (topicLoop_costP hEnv (s0 := s0) (Q := Q) hi hNt).pre ?_
  rintro t _ rfl
  refine ⟨⟨?_, ?_, ?_, ?_, lw_set, Nat.zero_le _⟩, hpre.2⟩
  · have hJ := hpre.1
    simp (disch := decide) only [setVarHOLFinite, J3, MemSafe.Rcpt.JO, LB, LW, lookup_update_ne] at hJ ⊢
    exact hJ
  · simp (disch := decide) only [setVarHOLFinite, LW, lookup_update_ne, lookup_update_self]
  · simp (disch := decide) only [setVarHOLFinite, LW, lookup_update_ne, lookup_update_self, ofNat_add_ofNat']
  · simp (disch := decide) only [setVarHOLFinite, LW, lookup_update_ne, lookup_update_self]

private theorem outerBody_costP {M : Mem} {D Lg : BitVec 64} (hEnv : Env M D Lg)
    {s0 : St σ} (hM : s0.memory = M) {i Q : Nat} (hi : i < lgN M Lg) (hNt : lgNt M Lg i ≤ 2 ^ 20) :
    Inv.CostP σ guestCtx
      (LPre (Overlap D.toNat (9 + Sk M Lg (lgN M Lg))) s0 (fun m => JO D Lg M i Q m ∧ i < lgN M Lg))
      outerBody bOuterIter := by
  have hE := hEnv.hE
  have hhe : heapEnd + 1000 < scratchEnd := heapEnd_lt
  have hhe2 : heapEnd < 2 ^ 40 := by decide
  unfold outerBody bOuterIter
  refine Inv.costP_dec fun s _ hpre v hv _ => ?_
  have hmo : ModifiesOnly (Overlap D.toNat (9 + Sk M Lg (lgN M Lg))) M s.memory := hM ▸ hpre.2.2
  have hv' := ev_arr hEnv hmo hpre.1.1.2.2.2.1 hpre.1.1.2.2.2.2.2.1 hi hv
  subst hv'
  refine Inv.costP_dec fun s1 _ hs1 v1 hv1 _ => ?_
  subst hs1
  have hq1 : LW (setVarHOLFinite logN (.val (.word (lgRec M Lg i))) s).locals qN Q :=
    lw_keep hpre.1.1.2.2.2.2.1 (by decide)
  rw [ev_add2 (ev_lwn hq1) (ev_cw _ 9)] at hv1; cases hv1
  set s2 := setVarHOLFinite rN (.val (.word (BitVec.ofNat 64 Q + BitVec.ofNat 64 9)))
    (setVarHOLFinite logN (.val (.word (lgRec M Lg i))) s)
  have hrebc : Inv.CalleeCostP σ guestCtx (nm "rlp_encode_bytes")
      (fun vs _ => ∃ n : BitVec 64, vs[2]? = some (.val (.word n)) ∧ n.toNat ≤ 4096)
      Bnm.RlpSmall.rebSmallPrice := by
    intro vs bd cal rs hl u hu ⟨hloc, n, hn, hn4⟩ hg
    exact Bnm.RlpSmall.rlp_encode_bytes_small_cost vs bd cal rs hl u hu ⟨hloc, n, hn, hn4⟩ hg
  refine (Band.costP_decCall hrebc ?_ (footRet_rlp_encode_bytes guestCtx_code alignedDom_guestCtx)
    (Bk := 0 + (bTopicLoop + bAfterTopics)) ?_).mono
    (by unfold Bnm.RlpSmall.rebSmallPrice; omega)
  · rintro u _ rfl vs1 hvs1 _
    obtain ⟨_, r1, rfl, -, hr1⟩ := evs_cons_inv hvs1
    obtain ⟨_, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
    obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
    rw [evs_nil] at hr3; cases hr3
    rw [ev_cw] at ha3; cases ha3
    exact ⟨BitVec.ofNat 64 20, rfl, by decide⟩
  · rintro u _ rfl vs1 hvs1 cal1 v2 st hR _ _
    obtain ⟨v_r, v_a, v_n, rfl, hr_ev, ha_ev, hn_ev⟩ := evs_three hvs1
    have hr2 : LW s2.locals rN (Q + 9) := by
      unfold LW s2; simp only [setVarHOLFinite, lookup_update_self, ofNat_add_ofNat']
    rw [ev_lwn hr2] at hr_ev; cases hr_ev
    rw [ev_cw] at hn_ev; cases hn_ev
    have hb := iter_bound hi hpre.1.1.2.2.2.2.2.2.2.2
    have hnd := nd_le hEnv hi
    have h20 : (BitVec.ofNat 64 20).toNat = 20 := toNat_ofNat_lt (by omega)
    obtain ⟨hgl, hmo2, hret⟩ := hR (by simp [Good])
      ⟨BitVec.ofNat 64 (Q + 9), BitVec.ofNat 64 20, by simp [MemSafe.argW, MemSafe.wordOf],
       by simp [MemSafe.argW, MemSafe.wordOf], by rw [toNat_ofNat_lt (by omega), h20, hdr20]; omega⟩
    obtain ⟨k, hk, _, _, k3⟩ := hret _ rfl (BitVec.ofNat 64 20) (by simp [MemSafe.argW, MemSafe.wordOf])
    rw [h20] at k3
    have hk21 : k = 21 := by have := k3 (by omega); rw [hdr20] at this; omega
    subst hk21; subst hk
    refine Inv.costP_seq (R := LPre (Overlap D.toNat (9 + Sk M Lg (lgN M Lg))) s0 (J3 D Lg M i Q))
      (Inv.costP_of_cost (cost_assign _ _ _)) ?_ (topicsPart_costP hEnv hM hi hNt)
    refine hoare_assign fun t _ ht vv hvv _ _ => ?_
    subst ht
    have hr3 : LW (setVarHOLFinite wN (.val (.word (BitVec.ofNat 64 21))) { st with locals := s2.locals }).locals
        rN (Q + 9) := lw_keep hr2 (by decide)
    have hw3 : LW (setVarHOLFinite wN (.val (.word (BitVec.ofNat 64 21))) { st with locals := s2.locals }).locals
        wN 21 := lw_set
    rw [ev_add2 (ev_lwn hr3) (ev_lwn hw3)] at hvv; cases hvv
    refine ⟨⟨?_, ?_, ?_, hi⟩, hgl.trans hpre.2.1, hpre.2.2.trans ?_⟩
    · have hJO := hpre.1.1
      simp (disch := decide) only [setVarHOLFinite, s2, MemSafe.Rcpt.JO, LB, LW, lookup_update_ne] at hJO ⊢
      exact hJO
    · simp (disch := decide) only [setVarHOLFinite, s2, LB, lookup_update_ne, lookup_update_self]
    · simp (disch := decide) only [setVarHOLFinite, LW, lookup_update_self, ofNat_add_ofNat']
    · intro a ha
      apply hmo2 a
      rintro ⟨D2, N2, hD2, hN2, hov⟩
      simp only [MemSafe.argW, MemSafe.wordOf, List.getElem?_cons_zero, List.getElem?_cons_succ,
        Option.some.injEq] at hD2 hN2
      subst hD2 hN2
      rw [toNat_ofNat_lt (by omega), h20, hdr20] at hov
      exact ha (ovl_sub hov (by have := hpre.1.1.2.2.2.2.2.2.2.1; omega) (by omega))

theorem encLogs_costP_fast :
    Inv.CalleeCostP σ guestCtx (nm "encode_logs") EncLogsPre bEncLogsFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, Bb, rfl, hA', hB', hla, hlb⟩ := lookupCode_two code_encode_logs (by decide) hl
  intro s0 hs0 ⟨hloc, D, Lg, hvs, hEnv, hDbase, hBnd⟩ hg0
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  set M := s0.memory with hMdef
  have hM : s0.memory = M := rfl
  have hE := hEnv.hE
  have hN64 : 64 * lgN M Lg ≤ Sk M Lg (lgN M Lg) := sk_ge M Lg _
  have hNmax : lgN M Lg ≤ maxLogsSk := by unfold maxLogsSk; omega
  have hNlt63 : lgN M Lg < 2 ^ 63 := by unfold maxLogsSk at hNmax; unfold heapEnd heapBase at hNmax; omega
  let Rf : BitVec 64 → Prop := Overlap D.toNat (9 + Sk M Lg (lgN M Lg))
  have hP : Inv.CostP σ guestCtx (fun t => t = s0) encodeLogsBody bEncLogsFast := by
    unfold encodeLogsBody bEncLogsFast
    refine Inv.costP_dec fun s1 _ hs1 v1 hv1 _ => ?_
    rcases hs1.symm with rfl
    have hD0 : LB s0.locals MemSafe.Helpers.dN D := by rw [hloc]; exact hla
    have hL0 : LB s0.locals logsN Lg := by rw [hloc]; exact hlb
    have hv1' := ev_ldk (fun _ _ => rfl) hL0 (env_hdr hEnv (k := 8) (Or.inr rfl)) hv1
    rw [rd_n] at hv1'; subst hv1'
    refine Inv.costP_dec fun s2 _ hs2 v2 hv2 _ => ?_
    subst hs2
    have hv2' := ev_ldk (fun _ _ => rfl) (lb_keep hL0 (by decide)) (env_hdr hEnv (k := 0) (Or.inl rfl)) hv2
    rw [rd_p] at hv2'; subst hv2'
    refine Inv.costP_dec fun s3 _ hs3 v3 hv3 _ => ?_
    subst hs3
    have hD2 : LB (setVarHOLFinite pN (.val (.word (lgP M Lg)))
        (setVarHOLFinite nN (.val (.word (BitVec.ofNat 64 (lgN M Lg)))) s0)).locals MemSafe.Helpers.dN D :=
      lb_keep (lb_keep hD0 (by decide)) (by decide)
    change ev (setVarHOLFinite pN (.val (.word (lgP M Lg)))
        (setVarHOLFinite nN (.val (.word (BitVec.ofNat 64 (lgN M Lg)))) s0))
      (.op .add [lv MemSafe.Helpers.dN, cw 9]) = some v3 at hv3
    rw [ev_add2 (ev_lb hD2) (ev_cw _ 9), D_add9] at hv3
    cases hv3
    refine Inv.costP_dec fun s4 _ hs4 v4 hv4 _ => ?_
    subst hs4; rw [ev_cw] at hv4; cases hv4
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (cost_decCall
        (InitECandidate.Solver.Walk.tblH23_sound (nm "rlp_finish_list") bFinList (by decide_cbv))
        (cost_return _)))
    -- Outer loop: `while i < n` with invariant `∃ i Q, LPre Rf s0 (JO D Lg M i Q)` and measure `lgN M Lg - i`
    let I : St σ → Prop := fun u => ∃ i Q, LPre Rf s0 (JO D Lg M i Q) u
    let μ : St σ → Nat := fun u =>
      match u.locals.lookup iN with
      | some (.val (.word W)) => lgN M Lg - W.toNat
      | _ => 0
    refine (Inv.costP_while (I := I) μ maxLogsSk
      (fun u ⟨i, Q, h⟩ => ⟨i, Q, h.1, h.2⟩) (fun _ => rfl) ?_ ?_ ?_ ?_).pre ?_
    · -- body cost
      intro u hu ⟨⟨i, Q, hpre⟩, hc⟩ hg
      have hi : i < lgN M Lg :=
        lt_of_cond hpre.1.2.2.2.2.2.1 hpre.1.2.2.1 (by have := hpre.1.2.2.2.2.2.2.1; omega) (by omega) hc
      exact outerBody_costP hEnv hM hi (hBnd.1 i hi).1 u hu ⟨⟨hpre.1, hi⟩, hpre.2⟩ hg
    · -- body preserves I
      intro u hu ⟨⟨i, Q, hpre⟩, hc⟩ htr hexit
      have hi : i < lgN M Lg :=
        lt_of_cond hpre.1.2.2.2.2.2.1 hpre.1.2.2.1 (by have := hpre.1.2.2.2.2.2.2.1; omega) (by omega) hc
      have hH := outer_body (Ret := fun _ => False) guestCtx_code alignedDom_guestCtx hEnv hM i Q u hu
        ⟨⟨hpre.1, hi⟩, hpre.2⟩ (by rcases hexit with h | h <;> rw [h] <;> simp [Good])
      rcases hexit with h | h
      · obtain ⟨Q', hQ'⟩ := hH.1.2.1 h
        exact ⟨i + 1, Q', hQ', hH.1.1.1, hH.1.1.2⟩
      · exfalso; exact absurd h (noContB_sound outerBody (by decide_cbv) u)
    · -- μ ≤ maxLogsSk
      intro u _ ⟨i, Q, hpre⟩ _
      have hiL : u.locals.lookup iN = some (.val (.word (BitVec.ofNat 64 i))) := hpre.1.2.2.2.2.2.1
      simp only [μ, hiL]; omega
    · -- μ decreases
      intro k u hu ⟨⟨i, Q, hpre⟩, hc, hk⟩ htr hexit
      have hi : i < lgN M Lg :=
        lt_of_cond hpre.1.2.2.2.2.2.1 hpre.1.2.2.1 (by have := hpre.1.2.2.2.2.2.2.1; omega) (by omega) hc
      have hH := outer_body (Ret := fun _ => False) guestCtx_code alignedDom_guestCtx hEnv hM i Q u hu
        ⟨⟨hpre.1, hi⟩, hpre.2⟩ (by rcases hexit with h | h <;> rw [h] <;> simp [Good])
      rcases hexit with h | h
      · obtain ⟨Q', hQ'⟩ := hH.1.2.1 h
        have hi0 : u.locals.lookup iN = some (.val (.word (BitVec.ofNat 64 i))) := hpre.1.2.2.2.2.2.1
        have hi1 : (evaluateHOLFiniteState u outerBody).2.locals.lookup iN =
            some (.val (.word (BitVec.ofNat 64 (i + 1)))) := hQ'.2.2.2.2.2.1
        simp only [μ, hi0] at hk
        simp only [μ, hi1]
        rw [toNat_ofNat_lt (by omega)] at hk
        rw [toNat_ofNat_lt (by omega)]
        omega
      · exfalso; exact absurd h (noContB_sound outerBody (by decide_cbv) u)
    · rintro t _ rfl
      refine ⟨0, D.toNat + 9, ⟨?_, ?_, ?_, ?_, ?_, lw_set, Nat.zero_le _, Nat.le_refl _, by simp [Sk]⟩,
        rfl, fun _ _ => rfl⟩
      · simp (disch := decide) only [setVarHOLFinite, LB, lookup_update_ne]; exact hD0
      · simp (disch := decide) only [setVarHOLFinite, LB, lookup_update_ne]; exact hL0
      · simp (disch := decide) only [setVarHOLFinite, LW, lookup_update_ne, lookup_update_self, M]
      · simp (disch := decide) only [setVarHOLFinite, LB, lookup_update_ne, lookup_update_self, M]
      · simp (disch := decide) only [setVarHOLFinite, LW, lookup_update_ne, lookup_update_self]
  exact hP s0 hs0 rfl hg0

private def noRetB : ProgHOL 64 → Bool
  | .seq a b => noRetB a && noRetB b
  | .ite _ a b => noRetB a && noRetB b
  | .dec _ _ _ b => noRetB b
  | .while _ b => noRetB b
  | .decCall _ _ _ _ b => noRetB b
  | .call none _ _ => false
  | .call (some (_, some (_, _, h))) _ _ => noRetB h
  | .return _ => false
  | .shMemLoad _ _ _ _ => false
  | .shMemStore _ _ _ => false
  | _ => true

private theorem noRetB_sound (k : Nat) (p : ProgHOL 64) (hp : noRetB p = true)
    (s : St σ) (hclk : s.clock ≤ k) (v' : ValueHOL 64) :
    (evaluateHOLFiniteState s p).1 ≠ some (.returned v') := by
  match p with
  | .return _ => simp [noRetB] at hp
  | .shMemLoad _ _ _ _ => simp [noRetB] at hp
  | .shMemStore _ _ _ => simp [noRetB] at hp
  | .skip => rw [evaluateHOLFiniteState_skip]; simp
  | .break | .continue | .annot _ _ => rw [evaluateHOLFiniteState_eq_evaluate_def]; simp
  | .tick => rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only; split <;> simp
  | .raise _ _ | .assign _ _ _ | .store _ _ | .store32 _ _ | .storeByte _ _
  | .extCall _ _ _ _ _ | .primitive _ _ _ =>
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    repeat' (split <;> try simp)
    all_goals try simp
  | .dec n _ _ b =>
    simp only [noRetB] at hp
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split; · simp
    rename_i v _
    split; · exact noRetB_sound k b hp (setVarHOLFinite n v s) hclk v'
    · simp
  | .ite _ a b =>
    simp only [noRetB, Bool.and_eq_true] at hp
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · split
      · exact noRetB_sound k b hp.2 _ hclk v'
      · exact noRetB_sound k a hp.1 _ hclk v'
    · simp
  | .seq a b =>
    simp only [noRetB, Bool.and_eq_true] at hp
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    cases h1 : evaluateHOLFiniteState s a with
    | mk r1 t1 =>
      dsimp only
      cases r1 with
      | none =>
        have hle := evaluateHOLFiniteState_clock_le s a; rw [h1] at hle; dsimp only at hle
        exact noRetB_sound k b hp.2 t1 (by omega) v'
      | some rv =>
        have ha := noRetB_sound k a hp.1 s hclk v'
        rw [h1] at ha; exact ha
  | .while c b =>
    simp only [noRetB] at hp
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · split
      · split
        · simp
        · rename_i hclk0
          cases h1 : evaluateHOLFiniteState (decClockHOLFinite s) b with
          | mk r1 t1 =>
            dsimp only
            have hlt0 : (decClockHOLFinite s).clock < k := by simp [decClockHOLFinite]; omega
            have hlt1 : t1.clock < k := by
              have := evaluateHOLFiniteState_clock_le (decClockHOLFinite s) b
              rw [h1] at this; simp only [decClockHOLFinite] at this; omega
            cases r1 with
            | none => exact noRetB_sound t1.clock (.while c b) (by simpa [noRetB] using hp) t1 le_rfl v'
            | some rv =>
              cases rv with
              | «continue» => exact noRetB_sound t1.clock (.while c b) (by simpa [noRetB] using hp) t1 le_rfl v'
              | «break» => simp
              | returned w =>
                have hb := noRetB_sound (decClockHOLFinite s).clock b hp (decClockHOLFinite s) le_rfl w
                rw [h1] at hb; exact absurd rfl hb
              | _ => simp
      · simp
    · simp
  | .decCall _ _ _ _ b =>
    simp only [noRetB] at hp
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split; · simp
    split; · simp
    split; · simp
    rename_i body callee rs _ hclk0
    cases hbe : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
    | mk rb st =>
      dsimp only
      cases rb with
      | none => simp
      | some rv =>
        cases rv with
        | returned w =>
          dsimp only; split
          · have hle := evaluateHOLFiniteState_clock_le (callEntryStateHOLFinite s callee) body
            rw [hbe] at hle; simp only [callEntryStateHOLFinite] at hle
            exact noRetB_sound k b hp (setVarHOLFinite _ w { st with locals := s.locals }) (by simp only [setVarHOLFinite]; omega) v'
          · simp
        | _ => simp
  | .call ret _ _ =>
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split; · simp
    split; · simp
    split; · simp
    rename_i body callee rs _ hclk0
    cases hbe : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
    | mk rb st =>
      cases ret with
      | none => simp [noRetB] at hp
      | some pair =>
        rcases pair with ⟨tg, hdl⟩
        cases hdl with
        | none =>
          cases rb with
          | none => simp
          | some rv =>
            cases rv with
            | returned _ =>
              dsimp only; split
              · cases tg with
                | none => simp
                | some tg' => rcases tg' with ⟨kv, g⟩; dsimp only; split <;> simp
              · simp
            | _ => simp
        | some tr =>
          rcases tr with ⟨eid', evn, h⟩
          simp only [noRetB] at hp
          cases rb with
          | none => simp
          | some rv =>
            cases rv with
            | returned _ =>
              dsimp only; split
              · cases tg with
                | none => simp
                | some tg' => rcases tg' with ⟨kv, g⟩; dsimp only; split <;> simp
              · simp
            | exception eid ev =>
              dsimp only; split
              · split
                · split
                  · have hlt : st.clock < k := by
                      have := evaluateHOLFiniteState_clock_le (callEntryStateHOLFinite s callee) body
                      rw [hbe] at this; simp only [callEntryStateHOLFinite] at this; omega
                    exact noRetB_sound st.clock h hp (setVarHOLFinite evn ev { st with locals := s.locals }) le_rfl v'
                  · simp
                · simp
              · simp
            | _ => simp
termination_by (k, sizeOf p)
decreasing_by
  all_goals simp_wf
  all_goals first
    | exact Prod.Lex.left _ _ (by simp only [callEntryStateHOLFinite, decClockHOLFinite] at *; omega)
    | exact Prod.Lex.right _ (by omega)

private def noBrkW : ProgHOL 64 → Bool
  | .seq a b => noBrkW a && noBrkW b
  | .ite _ a b => noBrkW a && noBrkW b
  | .dec _ _ _ b => noBrkW b
  | .while _ _ => true
  | .decCall _ _ _ _ b => noBrkW b
  | .call (some (_, some (_, _, h))) _ _ => noBrkW h
  | .break => false
  | .shMemLoad _ _ _ _ => false
  | .shMemStore _ _ _ => false
  | _ => true

private theorem noBrkW_sound (k : Nat) (p : ProgHOL 64) (hp : noBrkW p = true)
    (s : St σ) (hclk : s.clock ≤ k) :
    (evaluateHOLFiniteState s p).1 ≠ some .break := by
  match p with
  | .break => simp [noBrkW] at hp
  | .shMemLoad _ _ _ _ => simp [noBrkW] at hp
  | .shMemStore _ _ _ => simp [noBrkW] at hp
  | .skip => rw [evaluateHOLFiniteState_skip]; simp
  | .continue | .annot _ _ => rw [evaluateHOLFiniteState_eq_evaluate_def]; simp
  | .return _ =>
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · simp
    · split <;> simp
  | .tick => rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only; split <;> simp
  | .raise _ _ | .assign _ _ _ | .store _ _ | .store32 _ _ | .storeByte _ _
  | .extCall _ _ _ _ _ | .primitive _ _ _ =>
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    repeat' (split <;> try simp)
    all_goals try simp
  | .dec n _ _ b =>
    simp only [noBrkW] at hp
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split; · simp
    rename_i v _
    split; · exact noBrkW_sound k b hp (setVarHOLFinite n v s) hclk
    · simp
  | .ite _ a b =>
    simp only [noBrkW, Bool.and_eq_true] at hp
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · split
      · exact noBrkW_sound k b hp.2 _ hclk
      · exact noBrkW_sound k a hp.1 _ hclk
    · simp
  | .seq a b =>
    simp only [noBrkW, Bool.and_eq_true] at hp
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    cases h1 : evaluateHOLFiniteState s a with
    | mk r1 t1 =>
      dsimp only
      cases r1 with
      | none =>
        have hle := evaluateHOLFiniteState_clock_le s a; rw [h1] at hle; dsimp only at hle
        exact noBrkW_sound k b hp.2 t1 (by omega)
      | some rv =>
        have ha := noBrkW_sound k a hp.1 s hclk
        rw [h1] at ha; exact ha
  | .while c b =>
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · split
      · split
        · simp
        · rename_i hclk0
          cases h1 : evaluateHOLFiniteState (decClockHOLFinite s) b with
          | mk r1 t1 =>
            dsimp only
            have hlt1 : t1.clock < k := by
              have := evaluateHOLFiniteState_clock_le (decClockHOLFinite s) b
              rw [h1] at this; simp only [decClockHOLFinite] at this; omega
            cases r1 with
            | none => exact noBrkW_sound t1.clock (.while c b) rfl t1 le_rfl
            | some rv =>
              cases rv with
              | «continue» => exact noBrkW_sound t1.clock (.while c b) rfl t1 le_rfl
              | «break» => simp
              | _ => simp
      · simp
    · simp
  | .decCall _ _ _ _ b =>
    simp only [noBrkW] at hp
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split; · simp
    split; · simp
    split; · simp
    rename_i body callee rs _ hclk0
    cases hbe : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
    | mk rb st =>
      dsimp only
      cases rb with
      | none => simp
      | some rv =>
        cases rv with
        | returned w =>
          dsimp only; split
          · have hle := evaluateHOLFiniteState_clock_le (callEntryStateHOLFinite s callee) body
            rw [hbe] at hle; simp only [callEntryStateHOLFinite] at hle
            exact noBrkW_sound k b hp (setVarHOLFinite _ w { st with locals := s.locals }) (by simp only [setVarHOLFinite]; omega)
          · simp
        | _ => simp
  | .call ret _ _ =>
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split; · simp
    split; · simp
    split; · simp
    rename_i body callee rs _ hclk0
    cases hbe : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
    | mk rb st =>
      cases ret with
      | none =>
        cases rb with
        | none => simp
        | some rv => cases rv with | returned _ => dsimp only; split <;> simp | _ => simp
      | some pair =>
        rcases pair with ⟨tg, hdl⟩
        cases hdl with
        | none =>
          cases rb with
          | none => simp
          | some rv =>
            cases rv with
            | returned _ =>
              dsimp only; split
              · cases tg with | none => simp | some tg' => rcases tg' with ⟨kv, g⟩; dsimp only; split <;> simp
              · simp
            | _ => simp
        | some tr =>
          rcases tr with ⟨eid', evn, h⟩
          simp only [noBrkW] at hp
          cases rb with
          | none => simp
          | some rv =>
            cases rv with
            | returned _ =>
              dsimp only; split
              · cases tg with | none => simp | some tg' => rcases tg' with ⟨kv, g⟩; dsimp only; split <;> simp
              · simp
            | exception eid ev =>
              dsimp only; split
              · split
                · split
                  · have hlt : st.clock < k := by
                      have := evaluateHOLFiniteState_clock_le (callEntryStateHOLFinite s callee) body
                      rw [hbe] at this; simp only [callEntryStateHOLFinite] at this; omega
                    exact noBrkW_sound st.clock h hp (setVarHOLFinite evn ev { st with locals := s.locals }) le_rfl
                  · simp
                · simp
              · simp
            | _ => simp
termination_by (k, sizeOf p)
decreasing_by
  all_goals simp_wf
  all_goals first
    | exact Prod.Lex.left _ _ (by simp only [callEntryStateHOLFinite, decClockHOLFinite] at *; omega)
    | exact Prod.Lex.right _ (by omega)

/-! ## 3. `logs_bloom` preserves `HE` (`Agree` + globals) on return -/

theorem bloom_funSpec_he :
    FunSpec σ guestCtx (nm "logs_bloom") (fun vs s r t =>
      ∀ L O ks kp p, vs = [.val (.word L), .val (.word O)] → BEnv s s.memory L O ks kp p →
        ∀ v, r = .returned v → HE s s.memory L t) := by
  intro vs body callee rs hl s0 hs0 hloc r hr L O ks kp p hvs hE v hv
  subst hv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, h1, h2⟩ := lookupCode_two Bloom.installed_bloom (by decide) hl
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  have hlo : s0.locals.lookup (nm "out") = some (.val (.word O)) := by rw [hloc]; exact h2
  have hll : s0.locals.lookup (nm "logs") = some (.val (.word L)) := by rw [hloc]; exact h1
  have hH : Hoare σ guestCtx (fun t => t = s0) Bloom.body (fun r' t => ∀ v', r' = some (.returned v') → HE s0 s0.memory L t) := by
    unfold Bloom.body
    refine hoare_seq
      (R := fun r' t => r' = none ∧ t.locals = s0.locals ∧ HE s0 s0.memory L t) ?_
      (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_callD ((Spec.Mpt.Leaves.footD_memzero guestCtx_code alignedDom_guestCtx
        Spec.Mpt.Leaves.domTop_guestCtx).and (MemSafe.WaveHelpers.funSpec_aligned alignedDom_guestCtx _)) ?_
      intro t _ ht vs' hvs' _ v' st ⟨hR, hal⟩ _
      subst ht
      obtain ⟨va, vb, rfl, ha, hb⟩ := InitECandidate.Solver.Spec.Mpt.Leaves.evs_two_inv' hvs'
      unfold Bloom.lx at ha; rw [ev_lv, hlo] at ha; rw [ev_cw] at hb; cases ha; cases hb
      obtain ⟨-, hgl, hmo, -⟩ := hR (by simp [Good]) O (BitVec.ofNat 64 256) rfl
      have h256 : (BitVec.ofNat 64 256).toNat = 256 := by decide
      rw [h256] at hmo
      refine ⟨rfl, rfl, fun g => by simp only; rw [hgl]; rfl, fun c hc => ?_⟩
      by_cases h8 : c.toNat % 8 = 0
      · exact hmo c (hE.safe c hc h8).2.1
      · exact hal (fun _ => True) (fun a h => absurd trivial h) c (fun h => h8 h.2)
    · refine hoare_dec fun t1 _ ⟨_, hl1, hH1⟩ v1 hv1 _ => ?_
      have hlg1 : t1.locals.lookup (nm "logs") = some (.val (.word L)) := by rw [hl1]; exact hll
      have hv1' := Bloom.ev_ld (ev_add2 (ev_lw hlg1) (ev_cw t1 8)) hv1
      rw [Bloom.rd_ag hH1.2 (Bloom.pcc_hdr8 _ _)] at hv1'; subst hv1'
      refine hoare_dec fun t2 _ ht2 v2 hv2 _ => ?_
      subst ht2
      have hv2' := Bloom.ev_ld (ev_add2 (ev_lw (by rw [lk_set_ne _ _ (by decide)]; exact hlg1)) (ev_cw _ 0)) hv2
      change v2 = .val (.word (rd t1.memory _)) at hv2'
      rw [Bloom.rd_ag hH1.2 (Bloom.pcc_hdr0 _ _)] at hv2'; subst hv2'
      refine hoare_dec fun t3 _ ht3 v3 hv3 _ => ?_
      subst ht3; rw [ev_cw] at hv3; cases hv3
      refine hoare_post (hoare_seq
        (R := fun r' t => r' = none ∧ HE s0 s0.memory L t) ?_
        (fun _ _ _ hr' _ h => absurd h.1 hr')
        (hoare_return fun _ _ h _ _ => fun _ _ => h.2)) (fun _ _ _ _ h => h)
      refine hoare_pre (P := Bloom.IOut s0 s0.memory O L) ?_ ?_
      · refine hoare_while (I := Bloom.IOut s0 s0.memory O L) (fun _ h => h) ?_ (fun _ _ h _ => ⟨rfl, h.2.1⟩)
        intro u hu ⟨hIO, hc⟩ htr
        have hstep := Bloom.hoare_outer hE (Bloom.iMu (rd s0.memory (L + BitVec.ofNat 64 8)) u) u hu ⟨hIO, hc, rfl⟩ htr
        refine ⟨fun h => (hstep (Or.inl h)).1, fun h => (hstep (Or.inr h)).1,
          fun h => absurd h (noBrkW_sound u.clock Bloom.outerBody (by decide_cbv) u le_rfl),
          fun v' h => absurd h (noRetB_sound u.clock Bloom.outerBody (by decide_cbv) u le_rfl v')⟩
      · rintro t _ rfl
        have hlo1 : t1.locals.lookup (nm "out") = some (.val (.word O)) := by rw [hl1]; exact hlo
        refine ⟨⟨?_, ?_, ?_, ?_⟩, hH1, BitVec.ofNat 64 0, lk_set_self _ _ _, by simp⟩
        · simp (disch := decide) only [setVarHOLFinite, lookup_update_ne, lookup_update_self]; exact hlo1
        · simp (disch := decide) only [setVarHOLFinite, lookup_update_ne, lookup_update_self]; exact hlg1
        · simp (disch := decide) only [setVarHOLFinite, lookup_update_ne, lookup_update_self]
        · simp (disch := decide) only [setVarHOLFinite, lookup_update_ne, lookup_update_self]
  exact hH s0 hs0 rfl (by rw [hr]; trivial) v hr

/-! ## 4. `encode_receipt` under `RPre` (`~5.87 × 10^17` ticks) -/

abbrev erEndPrice : Nat := 1 + bFinList + 0
abbrev erBloomPrice4 : Nat :=
  1 + 2 + ((1 + bloomPrice3 + 0) + (16411 + (0 + ((1 + bEncLogsFast + 0) + (0 + erEndPrice)))))
abbrev midPrice4 : Nat := 0 + (0 + ((1 + 20 + 0) + (0 + erBloomPrice4)))
abbrev rcptPrice4 : Nat := 1 + bBoundFast + (1 + 2 + midPrice4)

private theorem erEnd_cost : Cost σ guestCtx erEnd erEndPrice := by
  unfold erEnd erEndPrice
  exact cost_seq (cost_call (Bh := 0)
      (InitECandidate.Solver.Walk.tblH23_sound (nm "rlp_finish_list") bFinList (by decide_cbv))
      (by intro _ _ _ _ h; cases h))
    (cost_seq (cost_ite (cost_seq (cost_storeByte _ _) (cost_return _)) cost_skip) (cost_return _))

private theorem env_of_agree {M0 M : Mem} {Lg D : BitVec 64} {p0 : Ptrs}
    (hag : Agree M0 M Lg)
    (hpcc : ∀ c, PCc M0 Lg c → c.toNat + 8 ≤ p0.hp ∨ heapEnd ≤ c.toNat)
    (hD0 : p0.hp ≤ D.toNat) (hDE : D.toNat + 9 + Sk M0 Lg (lgN M0 Lg) ≤ heapEnd) :
    Env M D Lg := by
  have hSk : Sk M Lg (lgN M Lg) = Sk M0 Lg (lgN M0 Lg) := by
    rw [lgN_congr hag]
    exact sk_congr hag (lgN M0 Lg) (Nat.le_refl _)
  refine ⟨by rw [hSk]; exact hDE, fun c hc => ?_⟩
  rw [hSk]
  have hc0 := pcc_back hag hc
  rcases hpcc c hc0 with h1 | h2
  · exact Or.inl (by omega)
  · exact Or.inr (by omega)

private theorem bndB_congr {M0 M : Mem} {Lg : BitVec 64} (hag : Agree M0 M Lg) (h : BndB M0 Lg) :
    BndB M Lg := by
  refine ⟨fun i hi => ?_, by rw [lgN_congr hag]; exact h.2⟩
  rw [lgN_congr hag] at hi
  rw [lgNt_congr hag hi, lgDn_congr hag hi]
  exact h.1 i hi

private theorem erBloom_costP_fast {s : St σ} {Lg ks kp : BitVec 64} {p0 : Ptrs}
    (hR : REnv s Lg ks kp p0) {L0 : Bloom.Lc} {P1 : Nat}
    (hlg : L0.lookup logsN = some (.val (.word Lg)))
    (hp1 : L0.lookup pN = some (.val (.word (BitVec.ofNat 64 P1))))
    (hP1_lo : p0.hp ≤ P1)
    (hP1_hi : P1 + 268 + Sk s.memory Lg (lgN s.memory Lg) ≤ heapEnd) :
    Inv.CostP σ guestCtx (fun t => MI s p0 t ∧ t.locals = L0) erBloom erBloomPrice4 := by
  have hhe : heapEnd < 2 ^ 40 := by decide
  have hse : heapEnd + 1000 < scratchEnd := heapEnd_lt
  have hhb : heapBase ≤ p0.hp := hR.ord.1
  unfold erBloom erBloomPrice4
  -- 1. bloom = alloc(256)
  refine Spec.Mpt.costP_decCall hcA (MemSafe.allocSpec_alloc guestCtx_code)
    fun t _ ⟨hMI, hl⟩ vs hvs c v st hR2 _ => ?_
  rw [evs_cons (ev_cw _ 256) evs_nil] at hvs; cases hvs
  obtain ⟨hMI', q, p', rfl, hq8, hq0, hp', hord', hp0', hq2⟩ :=
    mi_alloc (mi_eq hMI rfl rfl) (by decide) (allocPost hR2)
  have h256 : (BitVec.ofNat 64 256).toNat = 256 := by decide
  rw [h256] at hq2
  set u1 := setVarHOLFinite bloomN (.val (.word q)) { st with locals := t.locals }
  have hlg1 : u1.locals.lookup logsN = some (.val (.word Lg)) := by
    rw [lk_set_ne _ _ (by decide)]; simp only; rw [hl]; exact hlg
  have hp1_1 : u1.locals.lookup pN = some (.val (.word (BitVec.ofNat 64 P1))) := by
    rw [lk_set_ne _ _ (by decide)]; simp only; rw [hl]; exact hp1
  have hbl1 : u1.locals.lookup bloomN = some (.val (.word q)) := lk_set_self _ _ _
  have hBenv1 : BEnv u1 u1.memory Lg q ks kp p' :=
    benv_of hR (mi_eq hMI' rfl rfl) hq0 (by have := hord'.2.1; omega) hp' hord' hp0'
  have hag1 : Agree s.memory u1.memory Lg := fun c hc => hMI'.2.1 c (by
    rintro ⟨h1, h2⟩; rcases (hR.pcc c hc).1 with h | h <;> omega)
  have hag1_symm : Agree u1.memory s.memory Lg := fun c hc => (hag1 c (pcc_back hag1 hc)).symm
  -- 2. logs_bloom(logs, bloom)
  refine Inv.costP_seq (R := fun u => Agree s.memory u.memory Lg ∧ u.locals = u1.locals)
    (Inv.costP_callD bloom_costP ?_) ?_ ?_
  · rintro u _ rfl vs' hvs' cal'
    obtain ⟨va, vb, rfl, ha, hb⟩ := InitECandidate.Solver.Spec.Mpt.Leaves.evs_two_inv' hvs'
    rw [ev_lw hlg1] at ha; rw [ev_lw hbl1] at hb; cases ha; cases hb
    exact ⟨Lg, q, ks, kp, p', rfl,
      benv_of hR (mi_eq hMI' rfl rfl) hq0 (by have := hord'.2.1; omega) hp' hord' hp0'⟩
  · refine hoare_callD bloom_funSpec_he fun u _ hu vs' hvs' cal' v' st' hHE _ _ => ?_
    subst hu
    obtain ⟨va, vb, rfl, ha, hb⟩ := InitECandidate.Solver.Spec.Mpt.Leaves.evs_two_inv' hvs'
    rw [ev_lw hlg1] at ha; rw [ev_lw hbl1] at hb; cases ha; cases hb
    have hhe' := hHE Lg q ks kp p' rfl
      (benv_of hR (mi_eq hMI' rfl rfl) hq0 (by have := hord'.2.1; omega) hp' hord' hp0') v' rfl
    refine ⟨fun c hc => (hhe'.2 c (pcc_back hag1_symm hc)).trans (hag1 c hc), rfl⟩
  -- 3. w = rlp_encode_bytes(p, bloom, 256)
  refine Inv.costP_seq
    (R := fun u => Agree s.memory u.memory Lg ∧
      u.locals = u1.locals.update (wN, .val (.word (BitVec.ofNat 64 259))))
    (Inv.costP_of_cost (Bnm.call_reb_small (by decide) _ (by intro _ _ h; cases h))) ?_ ?_
  · refine hoare_callA (footRet_rlp_encode_bytes guestCtx_code alignedDom_guestCtx)
      fun u _ ⟨hag2, hl2⟩ vs' hvs' cal' v' st' hFR _ _ _ => ?_
    obtain ⟨v1, v2, v3, rfl, e1, e2, e3⟩ := evs_three hvs'
    rw [ev_lw (by rw [hl2]; exact hp1_1)] at e1
    rw [ev_cw] at e3; cases e1; cases e3
    have h256' : (BitVec.ofNat 64 256).toNat = 256 := by decide
    have hP1t : (BitVec.ofNat 64 P1).toNat = P1 := toNat_ofNat_lt (by omega)
    have hhdr256 : hdrLen 256 = 3 := by unfold hdrLen; decide_cbv
    obtain ⟨_, hmo3, hret3⟩ := hFR (by simp [Good])
      ⟨BitVec.ofNat 64 P1, BitVec.ofNat 64 256, by simp [MemSafe.argW, MemSafe.wordOf],
       by simp [MemSafe.argW, MemSafe.wordOf], by rw [hP1t, h256', hhdr256]; omega⟩
    obtain ⟨k, hk, _, _, k3⟩ := hret3 v' rfl (BitVec.ofNat 64 256) (by simp [MemSafe.argW, MemSafe.wordOf])
    rw [h256', hhdr256] at k3
    have hk259 : k = 259 := k3 (by omega)
    subst hk259; subst hk
    refine ⟨fun c hc => ?_, by simp only [setKvarHOLFinite, setVarHOLFinite]; rw [hl2]⟩
    rw [← hag2 c hc]
    apply hmo3 c
    rintro ⟨D2, N2, hD2, hN2, hov⟩
    simp only [MemSafe.argW, MemSafe.wordOf, List.getElem?_cons_zero, List.getElem?_cons_succ,
      Option.some.injEq] at hD2 hN2
    subst hD2 hN2
    rw [hP1t, h256', hhdr256] at hov
    unfold Overlap at hov
    rcases (hR.pcc c hc).1 with h1 | h2 <;> omega
  -- 4. p = p + w
  refine Inv.costP_seq
    (R := fun u => Agree s.memory u.memory Lg ∧
      u.locals.lookup pN = some (.val (.word (BitVec.ofNat 64 (P1 + 259)))) ∧
      u.locals.lookup logsN = some (.val (.word Lg)))
    (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_
  · refine hoare_assign fun u _ ⟨hag3, hl3⟩ vv hvv _ _ => ?_
    have hp_u : u.locals.lookup pN = some (.val (.word (BitVec.ofNat 64 P1))) := by
      rw [hl3, Bloom.lk_upd_ne (by decide)]; exact hp1_1
    have hw_u : u.locals.lookup wN = some (.val (.word (BitVec.ofNat 64 259))) := by
      rw [hl3]; exact lookup_update_self _ _ _
    rw [ev_add2 (ev_lw hp_u) (ev_lw hw_u), ofNat_add_ofNat'] at hvv; cases hvv
    refine ⟨hag3, lk_set_self _ _ _, ?_⟩
    rw [lk_set_ne _ _ (by decide), hl3, Bloom.lk_upd_ne (by decide)]; exact hlg1
  -- 5. w = encode_logs(p, logs)
  refine Inv.costP_seq (R := fun _ => True)
    (Inv.costP_call encLogs_costP_fast ?_ (by intro _ _ _ _ h; cases h))
    (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_seq (cost_assign _ _ _) erEnd_cost))
  intro u _ ⟨hag4, hpu, hlgu⟩ vs' hvs' _
  obtain ⟨va, vb, rfl, ha, hb⟩ := InitECandidate.Solver.Spec.Mpt.Leaves.evs_two_inv' hvs'
  rw [ev_lw hpu] at ha; rw [ev_lw hlgu] at hb; cases ha; cases hb
  have hP2t : (BitVec.ofNat 64 (P1 + 259)).toNat = P1 + 259 := toNat_ofNat_lt (by omega)
  refine ⟨BitVec.ofNat 64 (P1 + 259), Lg, rfl,
    env_of_agree hag4 (fun c hc => (hR.pcc c hc).1) (by rw [hP2t]; omega) (by rw [hP2t]; omega),
    by rw [hP2t]; omega, bndB_congr hag4 hR.bnd⟩

private theorem mid_costP_fast {s t5 : St σ} {Lg CG ks kp : BitVec 64} {p0 : Ptrs}
    (hR : REnv s Lg ks kp p0) {P : BitVec 64} {B : Nat} (hMI : MI s p0 t5)
    (hp : t5.locals.lookup pN = some (.val (.word P))) (hP : P.toNat = B + 10) (hB8 : B % 8 = 0)
    (hB0 : p0.hp ≤ B) (hBE : B + 416 + Sk s.memory Lg (lgN s.memory Lg) ≤ heapEnd)
    (hlg : t5.locals.lookup logsN = some (.val (.word Lg)))
    (hcg : t5.locals.lookup cgN = some (.val (.word CG))) :
    Inv.CostP σ guestCtx (fun t => t = t5) Bloom.erMid midPrice4 := by
  have hhe : heapEnd < 2 ^ 40 := by decide
  have hse : heapEnd + 64 ≤ scratchEnd := by decide
  unfold Bloom.erMid midPrice4
  -- 1. status byte
  refine Inv.costP_seq (R := fun t => MI s p0 t ∧ t.locals = t5.locals.update (nm "w", .val (.word (BitVec.ofNat 64 1))))
    (Inv.costP_of_cost (CallLd.costG_sound Bloom.tbR_sound (B := 0) (by decide_cbv))) ?_ ?_
  · refine hoare_ite ?_ ?_ <;>
    · refine hoare_seq (hoare_stb hp hP hB8 hB0 (by omega) (fun t h => h.1) hMI)
        (fun r _ _ hr _ h => absurd h.1 hr) ?_
      refine hoare_assign fun t _ ⟨_, hMI', hl'⟩ v hv _ => ?_
      rw [ev_cw] at hv; cases hv
      intro _
      exact ⟨mi_eq hMI' rfl rfl, by simp only [setVarHOLFinite]; rw [hl']⟩
  -- 2. p = p + w (`B + 11`)
  refine Inv.costP_seq (R := fun t => MI s p0 t ∧ t.locals = (t5.locals.update (nm "w", .val (.word (BitVec.ofNat 64 1)))).update
      (pN, .val (.word (P + BitVec.ofNat 64 1))))
    (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_
  · refine hoare_assign fun t _ ⟨hMI', hl'⟩ v hv _ => ?_
    have h1 : t.locals.lookup pN = some (.val (.word P)) := by rw [hl', Bloom.lk_upd_ne (by decide)]; exact hp
    have h2 : t.locals.lookup (nm "w") = some (.val (.word (BitVec.ofNat 64 1))) := by rw [hl']; exact lookup_update_self _ _ _
    rw [ev_add2 (ev_lw h1) (ev_lw h2)] at hv; cases hv
    intro _
    exact ⟨mi_eq hMI' rfl rfl, by simp only [setVarHOLFinite]; rw [hl']⟩
  -- 3. w = rlp_encode_word(p, cumulative_gas) (`≤ 20` ticks, returns `w1 ≤ 9`)
  have hP1 : (P + BitVec.ofNat 64 1).toNat = B + 11 := by
    rw [BitVec.toNat_add, show (BitVec.ofNat 64 1).toNat = 1 from rfl,
      Nat.mod_eq_of_lt (by omega)]; omega
  refine Inv.costP_seq (R := fun t => MI s p0 t ∧ ∃ w1 : BitVec 64, w1.toNat ≤ 9 ∧ t.locals =
      ((t5.locals.update (nm "w", .val (.word (BitVec.ofNat 64 1)))).update
        (pN, .val (.word (P + BitVec.ofNat 64 1)))).update (nm "w", .val (.word w1)))
    (Inv.costP_of_cost (cost_call (Bh := 0) Bnm.RlpPutFast.rlp_encode_word_cost (by intro _ _ _ _ h; cases h))) ?_ ?_
  · refine hoare_callA ((footRet_rlp_encode_word guestCtx_code alignedDom_guestCtx).and
      Bnm.RlpPutFast.rlp_encode_word_spec)
      fun t _ ⟨hMI', hl'⟩ vs hvs c v st ⟨hR', hWspec⟩ _ _ _ => ?_
    obtain ⟨w1, rfl, hw1⟩ := hWspec v rfl
    have h1 : t.locals.lookup pN = some (.val (.word (P + BitVec.ofNat 64 1))) := by
      rw [hl']; exact lookup_update_self _ _ _
    have h2 : t.locals.lookup cgN = some (.val (.word CG)) := by
      rw [hl', Bloom.lk_upd_ne (by decide), Bloom.lk_upd_ne (by decide)]; exact hcg
    obtain ⟨va, vb, rfl, ha, hb⟩ := InitECandidate.Solver.Spec.Mpt.Leaves.evs_two_inv' hvs
    rw [ev_lw h1] at ha; rw [ev_lw h2] at hb; cases ha; cases hb
    have hwl := MemSafe.Helpers.wordLen_le CG.isLt
    obtain ⟨hg, hmo, -⟩ := hR' (by simp [Good])
      ⟨P + BitVec.ofNat 64 1, by simp [MemSafe.argW, MemSafe.wordOf], fun W hW => by
        simp [MemSafe.argW, MemSafe.wordOf] at hW; subst hW; omega⟩
    refine ⟨mi_frame hMI' (fun g => by simp only [setKvarHOLFinite, setVarHOLFinite]; rw [hg]; rfl)
      (fun a ha => ?_), w1, hw1, by simp only [setKvarHOLFinite, setVarHOLFinite]; rw [hl']; rfl⟩
    apply hmo
    rintro ⟨D, W, hD, hW, h8, h1', h2'⟩
    simp [MemSafe.argW, MemSafe.wordOf] at hD hW; subst hD hW
    exact ha ⟨by omega, by omega⟩
  -- 4. p = p + w (`B + 11 + w1`, with `w1 ≤ 9`)
  refine Inv.costP_seq (R := fun t => ∃ w1 : BitVec 64, w1.toNat ≤ 9 ∧ MI s p0 t ∧ t.locals =
      ((((t5.locals.update (nm "w", .val (.word (BitVec.ofNat 64 1)))).update
        (pN, .val (.word (P + BitVec.ofNat 64 1)))).update (nm "w", .val (.word w1))).update
        (pN, .val (.word (BitVec.ofNat 64 (B + 11 + w1.toNat))))))
    (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_
  · refine hoare_assign fun t _ ⟨hMI', w1, hw1, hl'⟩ v' hv' _ _ => ?_
    have hp_t : t.locals.lookup pN = some (.val (.word (P + BitVec.ofNat 64 1))) := by
      rw [hl', Bloom.lk_upd_ne (by decide)]; exact lookup_update_self _ _ _
    have hw_t : t.locals.lookup (nm "w") = some (.val (.word w1)) := by
      rw [hl']; exact lookup_update_self _ _ _
    rw [ev_add2 (ev_lw hp_t) (ev_lw hw_t)] at hv'; cases hv'
    have hadd_eq : P + BitVec.ofNat 64 1 + w1 = BitVec.ofNat 64 (B + 11 + w1.toNat) := by
      apply BitVec.eq_of_toNat_eq
      rw [BitVec.toNat_add, hP1, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
    rw [hadd_eq]
    exact ⟨w1, hw1, mi_eq hMI' rfl rfl, by simp only [setVarHOLFinite]; rw [hl']⟩
  -- 5. erBloom
  refine Inv.costP_exists fun w1 => ?_
  refine Inv.CostP.pre (P := fun t => w1.toNat ≤ 9 ∧ (MI s p0 t ∧ t.locals =
      ((((t5.locals.update (nm "w", .val (.word (BitVec.ofNat 64 1)))).update
        (pN, .val (.word (P + BitVec.ofNat 64 1)))).update (nm "w", .val (.word w1))).update
        (pN, .val (.word (BitVec.ofNat 64 (B + 11 + w1.toNat)))))))
    ?_ (fun _ _ ⟨h1, h2, h3⟩ => ⟨h1, h2, h3⟩)
  intro t ht ⟨hw1, hMI', hl'⟩ hg
  exact erBloom_costP_fast hR (P1 := B + 11 + w1.toNat)
    (by repeat (rw [Bloom.lk_upd_ne (by decide)]); exact hlg)
    (lookup_update_self _ _ _) (by omega) (by omega) t ht ⟨hMI', hl'⟩ hg

theorem rcpt_body_costP_fast {s : St σ} {Lg CG ks kp : BitVec 64} {p0 : Ptrs}
    (hR : REnv s Lg ks kp p0)
    (hlg : s.locals.lookup logsN = some (.val (.word Lg)))
    (hcg : s.locals.lookup cgN = some (.val (.word CG))) :
    Inv.CostP σ guestCtx (fun t => t = s) erBody rcptPrice4 := by
  have hMI0 : MI s p0 s := ⟨fun _ _ => rfl, fun _ _ => rfl, p0, hR.ptrs, hR.ord, Nat.le_refl _⟩
  have hS : Sk s.memory Lg (lgN s.memory Lg) ≤ 2 ^ 56 :=
    sk_small hR.bnd.2 (fun i hi => lgWb_le _ _ _ (hR.bnd.1 i hi).1 (hR.bnd.1 i hi).2) (Nat.le_refl _)
  have hhe : heapEnd < 2 ^ 40 := by decide
  unfold erBody rcptPrice4
  -- 1. bound = logs_encoded_bound(logs)
  refine Band.costP_decCall bound_costP_fast ?_ (funSpec_bound guestCtx_code) ?_
  · rintro s1 _ rfl vs1 hvs1 _
    rw [evs_cons (ev_lw hlg) evs_nil] at hvs1; cases hvs1
    exact ⟨Lg, rfl, hR.bnd⟩
  · intro s1 _ hs1 vs1 hvs1 c1 v1 st1 hR1 _ _
    subst s1
    rw [evs_cons (ev_lw hlg) evs_nil] at hvs1; cases hvs1
    obtain ⟨hg1, hm1, hv1⟩ := hR1 (by simp [Good]) Lg (by simp [MemSafe.argW, MemSafe.wordOf]) hR.bnd
    have hv1' := hv1 v1 rfl
    have e1 : (callEntryStateHOLFinite s c1).memory = s.memory := rfl
    rw [e1] at hv1'; subst hv1'
    have hMI1 : MI s p0 st1 := mi_eq hMI0 hg1 hm1
    -- 2. buf = alloc(bound + 400)
    refine Spec.Mpt.costP_decCall hcA (MemSafe.allocSpec_alloc guestCtx_code)
      fun s2 _ hs2 vs2 hvs2 c2 v2 st2 hR2 _ => ?_
    subst s2
    rw [evs_cons (ev_add2 (ev_lw (lk_set_self _ _ _)) (ev_cw _ 400)) evs_nil] at hvs2; cases hvs2
    have hn : (BitVec.ofNat 64 (16 + Sk s.memory Lg (lgN s.memory Lg)) + BitVec.ofNat 64 400).toNat =
        416 + Sk s.memory Lg (lgN s.memory Lg) := by
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, BitVec.toNat_ofNat]; omega
    obtain ⟨hMI2, B, p1, rfl, hB8, hB0, hp1, hord1, hp10, hB1⟩ :=
      mi_alloc (mi_eq hMI1 rfl rfl) (by omega) (allocPost hR2)
    rw [hn] at hB1
    have hpe := hord1.2.1
    refine Inv.costP_dec fun t3 _ ht3 v3 hv3 _ => ?_
    subst t3; rw [ev_add2 (ev_lw (lk_set_self _ _ _)) (ev_cw _ 1)] at hv3; cases hv3
    refine Inv.costP_dec fun t4 _ ht4 v4 hv4 _ => ?_
    subst t4; rw [ev_add2 (ev_lw (lk_set_self _ _ _)) (ev_cw _ 9)] at hv4; cases hv4
    refine Inv.costP_dec fun t5 _ ht5 v5 hv5 _ => ?_
    subst t5; rw [ev_cw] at hv5; cases hv5
    have hP : (B + BitVec.ofNat 64 1 + BitVec.ofNat 64 9).toNat = B.toNat + 10 := by
      rw [BitVec.toNat_add, BitVec.toNat_add, BitVec.toNat_ofNat, BitVec.toNat_ofNat]; omega
    exact mid_costP_fast hR (mi_eq hMI2 rfl rfl)
      (by rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _) hP hB8 hB0 (by omega)
      (by simp (disch := decide) only [setVarHOLFinite, lookup_update_ne]; exact hlg)
      (by simp (disch := decide) only [setVarHOLFinite, lookup_update_ne]; exact hcg)

/-- **`encode_receipt` under `Bloom.RPre`**: `rcptPrice4 ≈ 5.87 × 10^17`
(down from `7.42 × 10^22`, saving `~663 × 10^24` across 8,940 transactions). -/
theorem rcpt_costP_fast : Inv.CalleeCostP σ guestCtx (nm "encode_receipt") RPre rcptPrice4 := by
  intro vs bd callee rs hl s hs ⟨hloc, Γ, h0, p, Lg, hG, hp, hh0, harg, hLK⟩
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A0, B0, C0, D0, rfl, hA', hB', hC', hD', hla, hlb, hlc, hld⟩ :=
    MemSafe.Bn.lookupCode_four code_encode_receipt (by decide) hl
  obtain ⟨CG, rfl⟩ := val_of_shapeEq_one hC'
  obtain ⟨Lg', rfl⟩ := val_of_shapeEq_one hD'
  simp only [MemSafe.argW, MemSafe.wordOf, List.getElem?_cons_succ, List.getElem?_cons_zero,
    Option.some.injEq] at harg
  subst harg
  obtain ⟨ks, kp, hRE⟩ := renv_of hG hp hh0 hLK
  exact rcpt_body_costP_fast hRE (by rw [hloc]; exact hld) (by rw [hloc]; exact hlc) s hs rfl

#eval ("bBoundFast", bBoundFast)
#eval ("bEncLogsFast", bEncLogsFast)
#eval ("rcptPrice4", rcptPrice4)
#print axioms bound_costP_fast
#print axioms encLogs_costP_fast
#print axioms rcpt_costP_fast

end InitECandidate.Solver.Wave4.EncLogsFast
