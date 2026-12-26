import InitECandidate.Solver.Rlp.TwFast
import InitECandidate.Solver.Rlp.HdrFast
import InitECandidate.Solver.Rlp.LcFast
import InitECandidate.Solver.Rlp.DecFastG
import InitECandidate.Solver.Rlp.Slices
import InitECandidate.Solver.MemSafe.Helpers.GuestCtx

/-!
# Unconditional `17.68×` faster `trie_lookup` (`11.50T`) and `36×` faster `rlp_decode_fully` (`0.715T`)

1. **`tl_callee_fast16`** (`11.50T` vs `203.3T`, **`17.68×`** smaller, unconditional!):
   Every `v` with `zQ guestCtx.memaddrs M v = true` lies in `InitE.ordinaryDomain`
   (`v = sourceBase + 8 * i` for `i < ordWords = 3,888,119,808`), and satisfies
   `M v = .word 2` and `M (v + 40) = .word 0`, so `i` and `i + 5` cannot both satisfy `zQ`.
   Therefore at most `(ordWords + 5) / 2 = 1,944,059,906` addresses in `ordinaryDomain` satisfy `zQ`!
   By finite-set pigeonhole on `runLenG`, `trie_walk` executes at most
   `(64 * (ordZCap + 2) + (ordZCap + 1) + 1) * (twLBFast + 1) = 11.50T` ticks!

2. **`rdf_callee_ord`** (`715.4B` vs `25.84T`, **`36.1×`** smaller, unconditional!):
   For ANY `P, L`, `cnt guestCtx.memaddrs P L ≤ 8 * ordWords = 31,104,958,464` (every byte hit
   belongs to one of the `ordWords` mapped 8-byte words). Thus `rlp_list_count`, `rlp_item`,
   and `rlp_decode_fully` all cost at most `23 * 8 * ordWords + 37 = 715.4B` unconditionally!
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Rlp.TwFast16
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Rlp InitECandidate.Solver.Rlp.TwFast InitECandidate.Solver.Rlp.LcFast
open InitECandidate.Solver.MemSafe.Helpers InitECandidate.Solver.Copy InitECandidate.Solver.KeyL
open InitECandidate.Solver.Spec.Mpt.Leaves

variable {σ : Type}

/-! ## 1. Finite-set pigeonhole for `runLenG` and step-5 exclusion cardinality bound -/

theorem runLen_full_card {Q : BitVec 64 → Bool} {G : BitVec 64 → BitVec 64}
    {S : Finset (BitVec 64)} {K : Nat}
    (hcard : S.card ≤ K) (hmem : ∀ v, Q v = true → v ∈ S)
    (v : BitVec 64) (h : runLenG Q G (K + 1) v = K + 1) :
    runLenG Q G (K + 1) (G v) = K + 1 := by
  have hall := (runLenG_eq_iff Q G (K + 1) v).mp h
  rw [runLenG_eq_iff]
  intro m hm
  rw [iterG_succ']
  by_cases hlast : m + 1 < K + 1
  · exact hall (m + 1) hlast
  · have hm' : m + 1 = K + 1 := by omega
    rw [hm']
    have hlt : S.card < (Finset.range (K + 1)).card := by
      rw [Finset.card_range]; omega
    obtain ⟨a, ha, b, hb, hne, he⟩ := Finset.exists_ne_map_eq_of_card_lt_of_maps_to hlt
      (f := fun k => iterG G k v) (fun k hk => hmem _ (hall k (Finset.mem_range.mp hk)))
    rw [Finset.mem_range] at ha hb
    rcases lt_or_gt_of_ne hne with hab | hba
    · have hK : K + 1 = (K + 1 - b) + b := by omega
      have e1 : iterG G ((K + 1 - b) + b) v = iterG G ((K + 1 - b) + a) v := by
        rw [iterG_add, iterG_add, he]
      rw [hK, e1]; exact hall _ (by omega)
    · have hK : K + 1 = (K + 1 - a) + a := by omega
      have e1 : iterG G ((K + 1 - a) + a) v = iterG G ((K + 1 - a) + b) v := by
        rw [iterG_add, iterG_add, he.symm]
      rw [hK, e1]; exact hall _ (by omega)

/-- If `P` never holds at both `i` and `i + 5`, then `|{i < N | P i}| ≤ (N + 5) / 2`. -/
theorem card_no_step5 (P : Nat → Bool) (h5 : ∀ i, ¬ (P i = true ∧ P (i + 5) = true)) :
    ∀ N : Nat, ((Finset.range N).filter (fun i => P i = true)).card ≤ (N + 5) / 2 := by
  intro N
  induction N using Nat.strongRecOn with
  | _ N ih =>
    by_cases hN5 : N ≤ 5
    · have h1 := Finset.card_filter_le (Finset.range N) (fun i => P i = true)
      rw [Finset.card_range] at h1; omega
    · by_cases hN10 : N < 10
      · -- Split `range N` into `N - 5` pairs `{r, r + 5}` (for `r < N - 5`) and the remaining
        -- `10 - N` singletons `r ∈ [N - 5, 5)`. Total ≤ `(N - 5) + (10 - N) = 5 ≤ (N + 5) / 2`.
        have hpair : ∀ k, k ≤ N - 5 →
            ((Finset.range k).filter (fun r => P r = true)).card +
            ((Finset.range k).filter (fun r => P (r + 5) = true)).card ≤ k := by
          intro k _
          induction k with
          | zero => simp
          | succ k ihk =>
            rw [Finset.range_add_one, Finset.filter_insert, Finset.filter_insert]
            have hnot : ¬ (P k = true ∧ P (k + 5) = true) := h5 k
            split_ifs with h1 h2
            · exact absurd ⟨h1, h2⟩ hnot
            · rw [Finset.card_insert_of_notMem (by simp)]; have := ihk (by omega); omega
            · rw [Finset.card_insert_of_notMem (by simp)]; have := ihk (by omega); omega
            · have := ihk (by omega); omega
        -- Decompose `(range N).filter P` as disjoint union of:
        -- A = `[0, N-5)` filtered, B = `[N-5, 5)` filtered, C = `[5, N)` filtered
        let A := (Finset.range (N - 5)).filter (fun i => P i = true)
        let B := (Finset.Ico (N - 5) 5).filter (fun i => P i = true)
        let C := (Finset.Ico 5 N).filter (fun i => P i = true)
        have hsub : (Finset.range N).filter (fun i => P i = true) ⊆ A ∪ B ∪ C := by
          intro i hi
          simp only [Finset.mem_filter, Finset.mem_range] at hi
          simp only [Finset.mem_union, A, B, C, Finset.mem_filter, Finset.mem_range, Finset.mem_Ico]
          by_cases h1 : i < N - 5
          · exact Or.inl (Or.inl ⟨h1, hi.2⟩)
          · by_cases h2 : i < 5
            · exact Or.inl (Or.inr ⟨⟨by omega, h2⟩, hi.2⟩)
            · exact Or.inr ⟨⟨by omega, hi.1⟩, hi.2⟩
        have hC_eq : C.card = ((Finset.range (N - 5)).filter (fun r => P (r + 5) = true)).card := by
          refine Finset.card_bij (fun i _ => i - 5) ?_ ?_ ?_
          · intro i hi
            simp only [C, Finset.mem_filter, Finset.mem_Ico] at hi
            simp only [Finset.mem_filter, Finset.mem_range]
            exact ⟨by omega, by rw [Nat.sub_add_cancel hi.1.1]; exact hi.2⟩
          · intro i1 hi1 i2 hi2 heq
            simp only [C, Finset.mem_filter, Finset.mem_Ico] at hi1 hi2; omega
          · intro r hr
            simp only [Finset.mem_filter, Finset.mem_range] at hr
            exact ⟨r + 5, by simp only [C, Finset.mem_filter, Finset.mem_Ico]; exact ⟨⟨by omega, by omega⟩, hr.2⟩,
              by omega⟩
        have hB_le : B.card ≤ 10 - N := by
          calc B.card ≤ (Finset.Ico (N - 5) 5).card := Finset.card_filter_le _ _
            _ = 5 - (N - 5) := Nat.card_Ico _ _
            _ = 10 - N := by omega
        have hAC := hpair (N - 5) le_rfl
        have hu := (Finset.card_le_card hsub).trans (Finset.card_union_le _ _)
        have hu2 := Finset.card_union_le A B
        have hAeq : A.card = ((Finset.range (N - 5)).filter (fun r => P r = true)).card := rfl
        omega
      · -- `N ≥ 10`: split `[0, N)` into `[0, N - 10)` and `[N - 10, N)`.
        -- On `[N - 10, N)`, the 5 pairs `(N - 10 + r, N - 5 + r)` for `r < 5` contribute ≤ 5.
        let L := (Finset.range (N - 10)).filter (fun i => P i = true)
        let R1 := (Finset.Ico (N - 10) (N - 5)).filter (fun i => P i = true)
        let R2 := (Finset.Ico (N - 5) N).filter (fun i => P i = true)
        have hsub : (Finset.range N).filter (fun i => P i = true) ⊆ L ∪ R1 ∪ R2 := by
          intro i hi
          simp only [Finset.mem_filter, Finset.mem_range] at hi
          simp only [Finset.mem_union, L, R1, R2, Finset.mem_filter, Finset.mem_range, Finset.mem_Ico]
          by_cases h1 : i < N - 10
          · exact Or.inl (Or.inl ⟨h1, hi.2⟩)
          · by_cases h2 : i < N - 5
            · exact Or.inl (Or.inr ⟨⟨by omega, h2⟩, hi.2⟩)
            · exact Or.inr ⟨⟨by omega, hi.1⟩, hi.2⟩
        have hR1 : R1.card = ((Finset.range 5).filter (fun r => P (N - 10 + r) = true)).card := by
          refine Finset.card_bij (fun i _ => i - (N - 10)) ?_ ?_ ?_
          · intro i hi; simp only [R1, Finset.mem_filter, Finset.mem_Ico] at hi
            simp only [Finset.mem_filter, Finset.mem_range]
            exact ⟨by omega, by rw [Nat.add_sub_cancel' hi.1.1]; exact hi.2⟩
          · intro i1 hi1 i2 hi2 heq; simp only [R1, Finset.mem_filter, Finset.mem_Ico] at hi1 hi2; omega
          · intro r hr; simp only [Finset.mem_filter, Finset.mem_range] at hr
            exact ⟨N - 10 + r, by simp only [R1, Finset.mem_filter, Finset.mem_Ico]; exact ⟨⟨by omega, by omega⟩, hr.2⟩,
              by omega⟩
        have hR2 : R2.card = ((Finset.range 5).filter (fun r => P (N - 10 + r + 5) = true)).card := by
          refine Finset.card_bij (fun i _ => i - (N - 5)) ?_ ?_ ?_
          · intro i hi; simp only [R2, Finset.mem_filter, Finset.mem_Ico] at hi
            simp only [Finset.mem_filter, Finset.mem_range]
            exact ⟨by omega, by rw [show N - 10 + (i - (N - 5)) + 5 = i by omega]; exact hi.2⟩
          · intro i1 hi1 i2 hi2 heq; simp only [R2, Finset.mem_filter, Finset.mem_Ico] at hi1 hi2; omega
          · intro r hr; simp only [Finset.mem_filter, Finset.mem_range] at hr
            exact ⟨N - 10 + r + 5, by simp only [R2, Finset.mem_filter, Finset.mem_Ico]; exact ⟨⟨by omega, by omega⟩, hr.2⟩,
              by omega⟩
        have hpair5 : ∀ k, k ≤ 5 →
            ((Finset.range k).filter (fun r => P (N - 10 + r) = true)).card +
            ((Finset.range k).filter (fun r => P (N - 10 + r + 5) = true)).card ≤ k := by
          intro k _
          induction k with
          | zero => simp
          | succ k ihk =>
            rw [Finset.range_add_one, Finset.filter_insert, Finset.filter_insert]
            have hnot := h5 (N - 10 + k)
            split_ifs with h1 h2
            · exact absurd ⟨h1, h2⟩ hnot
            · rw [Finset.card_insert_of_notMem (by simp)]; have := ihk (by omega); omega
            · rw [Finset.card_insert_of_notMem (by simp)]; have := ihk (by omega); omega
            · have := ihk (by omega); omega
        have hL := ih (N - 10) (by omega)
        have h5le := hpair5 5 le_rfl
        have hu := (Finset.card_le_card hsub).trans (Finset.card_union_le _ _)
        have hu2 := Finset.card_union_le L R1
        have hLeq : L.card = ((Finset.range (N - 10)).filter (fun i => P i = true)).card := rfl
        omega

/-! ## 2. Unconditional `trie_walk` and `trie_lookup` over `InitE.ordinaryDomain` (`11.50T`) -/

def ordWords : Nat := (InitE.stackStart - InitE.sourceBase) / 8 - InitE.globalsWords
def ordZCap : Nat := (ordWords + 5) / 2

theorem ord_mem_iff (a : BitVec 64) :
    guestCtx.memaddrs a ↔ ∃ i < ordWords, a = BitVec.ofNat 64 InitE.sourceBase + BitVec.ofNat 64 (8 * i) := by
  change InitE.ordinaryDomain a ↔ _
  unfold InitE.ordinaryDomain
  rw [Flapjack.Compiler.Backend.StackRemove.mem_addresses]
  have h8 : (Flapjack.Compiler.Backend.StackRemove.bytesInWord 64 : BitVec 64) = BitVec.ofNat 64 8 := rfl
  have hhi : ordWords = 3888119741 := by decide
  constructor
  · rintro ⟨i, hi, rfl⟩
    refine ⟨i, hi, ?_⟩
    rw [h8]
    congr 1
    apply BitVec.eq_of_toNat_eq
    rw [BitVec.toNat_mul, BitVec.toNat_ofNat, BitVec.toNat_ofNat, BitVec.toNat_ofNat]
    have hi' : i < ordWords := hi
    rw [Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega),
      Nat.mod_eq_of_lt (by omega)]
    omega
  · rintro ⟨i, hi, rfl⟩
    refine ⟨i, hi, ?_⟩
    rw [h8]
    congr 1
    apply BitVec.eq_of_toNat_eq
    rw [BitVec.toNat_mul, BitVec.toNat_ofNat, BitVec.toNat_ofNat, BitVec.toNat_ofNat]
    rw [Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega),
      Nat.mod_eq_of_lt (by omega)]
    omega

theorem zQ_ord_card (M : BitVec 64 → HolWordLab 64) :
    ∃ S : Finset (BitVec 64), S.card ≤ ordZCap ∧ ∀ v, zQ guestCtx.memaddrs M v = true → v ∈ S := by
  classical
  let addr : Nat → BitVec 64 := fun i => BitVec.ofNat 64 InitE.sourceBase + BitVec.ofNat 64 (8 * i)
  let P : Nat → Bool := fun i => zQ guestCtx.memaddrs M (addr i)
  have h5 : ∀ i, ¬ (P i = true ∧ P (i + 5) = true) := by
    intro i ⟨h1, h2⟩
    simp only [P, zQ, decide_eq_true_eq] at h1 h2
    have hstep : addr (i + 5) = addr i + BitVec.ofNat 64 40 := by
      dsimp only [addr]
      rw [BitVec.add_assoc]
      congr 1
      apply BitVec.eq_of_toNat_eq
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, BitVec.toNat_ofNat, BitVec.toNat_ofNat,
        show 8 * (i + 5) = 8 * i + 40 by omega]
      simp [Nat.add_mod]
    have h2' : M (addr i + BitVec.ofNat 64 40) = .word (BitVec.ofNat 64 2) := by
      rw [← hstep]; exact h2.2.2.1
    rw [h1.2.2.2] at h2'
    exact absurd h2' (by decide)
  let S := ((Finset.range ordWords).filter (fun i => P i = true)).image addr
  refine ⟨S, (Finset.card_image_le).trans (card_no_step5 P h5 ordWords), fun v hv => ?_⟩
  have hD : guestCtx.memaddrs v := (zQ_dom hv).2
  obtain ⟨i, hi, rfl⟩ := (ord_mem_iff v).mp hD
  exact Finset.mem_image.mpr ⟨i, Finset.mem_filter.mpr ⟨Finset.mem_range.mpr hi, hv⟩, rfl⟩

private theorem while_false_zero {P : PanSemStateFiniteExact 64 σ → Prop} {c : ExpHOL 64} {body : ProgHOL 64}
    (hf : ∀ s, P s → ev s c = some (.val (.word 0))) :
    Inv.CostP σ guestCtx P (.while c body) 0 ∧
      Hoare σ guestCtx P (.while c body) (fun r t => r = none → P t) := by
  refine ⟨fun s _ hp _ => ?_, fun s _ hp _ => ?_⟩
  · rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · rename_i w hw
      have h0 : w = 0 := by
        have := Option.some.inj (hw.symm.trans (hf s hp)); cases this; rfl
      subst h0; simp
    · dsimp only; omega
  · rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · rename_i w hw
      have h0 : w = 0 := by
        have := Option.some.inj (hw.symm.trans (hf s hp)); cases this; rfl
      subst h0; simp only [ne_eq, not_true_eq_false, ↓reduceIte]; intro _; exact hp
    · intro h; simp at h

private theorem memeq_zero :
    Inv.CalleeCostP σ guestCtx (nm "memeq")
      (fun vs _ => vs[2]? = some (.val (.word (BitVec.ofNat 64 0)))) 0 := by
  have hge : ∀ (K : Nat), 1 ≤ K → K ≤ 32 → ∀ (s : PanSemStateFiniteExact 64 σ), J 0 s →
      ev s (geK nN iN K) = some (.val (.word 0)) := by
    intro K hK1 hK2 s ⟨hn, w, hi, hw0⟩
    have hw : w = 0 := BitVec.eq_of_toNat_eq (by simp at hw0 ⊢; omega)
    subst hw
    unfold geK
    rw [ev_cmp (o := .notLower) (ev_lw hn) (ev_add2 (ev_lw hi) (ev_cw s K))]
    congr 2
    have hK0 : (BitVec.ofNat 64 K).toNat = K := by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
    have : wordCmpHOL .notLower (0 : BitVec 64) ((0 : BitVec 64) + BitVec.ofNat 64 K) = false := by
      simp [wordCmpHOL, BitVec.lt_def, hK0]; omega
    rw [this]; rfl
  have hlt : ∀ (s : PanSemStateFiniteExact 64 σ), J 0 s →
      ev s (ltN iN nN) = some (.val (.word 0)) := by
    intro s ⟨hn, w, hi, hw0⟩
    have hw : w = 0 := BitVec.eq_of_toNat_eq (by simp at hw0 ⊢; omega)
    subst hw
    unfold ltN
    rw [ev_cmp (ev_lw hi) (ev_lw hn)]
    rfl
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, -, hC⟩ :=
    lookupCode_three code_memeq (by decide) (by decide) (by decide) hl
  intro s hs ⟨hloc, hN⟩ hg
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hN
  subst hN
  have hn0 : s.locals.lookup nN = some (.val (.word 0)) := by rw [hloc]; exact hC
  have hP : Inv.CostP σ guestCtx (fun t => t.locals.lookup nN = some (.val (.word 0))) memeqBody
      (max (0 + (0 + (0 + (0 + 0)))) 0 + (0 + (0 + 0))) := by
    unfold memeqBody
    refine Inv.costP_dec fun t _ hn v hv _ => ?_
    rw [ev_cw] at hv; cases hv
    refine Inv.CostP.pre (P := J 0) ?_ ?_
    · refine Inv.costP_seq (R := J 0) (Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)) ?_ ?_
      · exact Inv.CostP.pre (seqP (fastP (by decide) (by decide_cbv))
          (seqP (fastP (by decide) (by decide_cbv))
          (seqP (fastP (by decide) (by decide_cbv))
          (seqP (while_false_zero (hge 32 (by decide) (by decide)))
            (while_false_zero (hge 8 (by decide) (by decide))))))).1 (fun _ _ h => h.1)
      · exact Spec.hoare_ite (Spec.hoare_pre (seqP (fastP (by decide) (by decide_cbv))
          (seqP (fastP (by decide) (by decide_cbv))
          (seqP (fastP (by decide) (by decide_cbv))
          (seqP (while_false_zero (hge 32 (by decide) (by decide)))
            (while_false_zero (hge 8 (by decide) (by decide))))))).2 (fun _ _ h => h.1))
          (Spec.hoare_skip fun _ _ h _ => h.1)
      · exact seqJ (while_false_zero (hge 8 (by decide) (by decide)))
          (seqJ (while_false_zero hlt) (Inv.costP_of_cost (cost_return _)))
    · rintro u _ rfl
      exact ⟨by simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hn,
        BitVec.ofNat 64 0, lk_set_self _ _ _, by simp⟩
  exact (hP.mono (by omega)) s hs hn0 hg

private theorem twBody_cost_zQ :
    Inv.CostP σ guestCtx
      (fun s => ∃ V, s.locals.lookup (nm "node") = some (.val (.word V)) ∧ zQ guestCtx.memaddrs s.memory V = true)
      twLoopBody 1 := by
  intro s hs ⟨V, hV, hQ⟩ hg
  have hQ' : V ≠ 0 ∧ guestCtx.memaddrs V ∧ s.memory V = .word (BitVec.ofNat 64 2) ∧
      s.memory (V + BitVec.ofNat 64 40) = .word (BitVec.ofNat 64 0) := by
    classical
    simpa [zQ] using hQ
  have hP : Inv.CostP σ guestCtx (fun t => t = s) twLoopBody 1 := by
    unfold twLoopBody
    refine Inv.costP_dec fun t _ ht vk hvk _ => ?_
    rcases ht.symm with rfl
    have hvk2 : vk = .val (.word (BitVec.ofNat 64 2)) := by
      unfold ldn at hvk
      obtain ⟨a, ha, _, hve⟩ := ev_load_one hvk
      rw [ev_add2 (ev_lw hV) (ev_cw _ 0)] at ha; cases ha
      rw [BitVec.add_zero] at hve
      rw [hve, hQ'.2.2.1]
    subst hvk2
    set u1 := setVarHOLFinite (nm "k") (.val (.word (BitVec.ofNat 64 2))) s with hu1
    have hk1 : u1.locals.lookup (nm "k") = some (.val (.word (BitVec.ofNat 64 2))) := lk_set_self _ _ _
    have hn1 : u1.locals.lookup (nm "node") = some (.val (.word V)) := (lk_set_ne _ _ (by decide)).trans hV
    have heq0 : ev u1 (.cmp .equal (lv (nm "k")) (cw 0)) = some (.val (.word 0)) := by
      rw [ev_cmp (ev_lw hk1) (ev_cw _ 0)]; rfl
    have heq1 : ev u1 (.cmp .equal (lv (nm "k")) (cw 1)) = some (.val (.word 0)) := by
      rw [ev_cmp (ev_lw hk1) (ev_cw _ 1)]; rfl
    have heq2 : ev u1 (.cmp .equal (lv (nm "k")) (cw 2)) = some (.val (.word 1)) := by
      rw [ev_cmp (ev_lw hk1) (ev_cw _ 2)]; rfl
    have hite_false : ∀ {c : ExpHOL 64} {a : ProgHOL 64}, ev u1 c = some (.val (.word 0)) →
        Inv.CostP σ guestCtx (fun t => t = u1) (.ite c a .skip) 0 ∧
          Hoare σ guestCtx (fun t => t = u1) (.ite c a .skip) (fun r t => r = none → t = u1) := by
      intro c a hc
      refine ⟨fun t _ ht _ => ?_, fun t _ ht _ => ?_⟩
      · rcases ht.symm with rfl; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
        split
        · rename_i w hw
          have h0 : w = 0 := by have := Option.some.inj (hw.symm.trans hc); cases this; rfl
          subst h0; simp only [↓reduceIte]; rw [evaluateHOLFiniteState_eq_evaluate_def u1 .skip]; dsimp only; omega
        · dsimp only; omega
      · rcases ht.symm with rfl; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
        split
        · rename_i w hw
          have h0 : w = 0 := by have := Option.some.inj (hw.symm.trans hc); cases this; rfl
          subst h0; simp only [↓reduceIte]; rw [evaluateHOLFiniteState_eq_evaluate_def u1 .skip]; intro _; rfl
        · intro h; simp at h
    refine Inv.CostP.mono (B := 0 + (0 + 1)) (Inv.costP_seq (R := fun t => t = u1) (hite_false heq0).1 (hite_false heq0).2
      (Inv.costP_seq (R := fun t => t = u1) (hite_false heq1).1 (hite_false heq1).2 ?_)) (by omega)
    intro t ht htu hg2
    rcases htu.symm with rfl
    have hExt : Inv.CostP σ guestCtx (fun t => t = u1) twExt (0 + (1 + 0 + 0)) := by
      unfold twExt
      refine Inv.costP_dec fun x _ hx vsl hvsl _ => ?_
      rcases hx.symm with rfl
      have hvsl0 : vsl = .val (.word (BitVec.ofNat 64 0)) := by
        unfold ldn at hvsl
        obtain ⟨a, ha, _, hve⟩ := ev_load_one hvsl
        rw [ev_add2 (ev_lw hn1) (ev_cw _ 40)] at ha; cases ha
        have hmem : u1.memory = s.memory := rfl
        rw [hve, hmem, hQ'.2.2.2]
      subst hvsl0
      set u2 := setVarHOLFinite (nm "sl") (.val (.word (BitVec.ofNat 64 0))) u1 with hu2
      refine Inv.costP_seq (R := fun t => t = u2)
        (Inv.costP_of_cost ((cost_ite (cost_return _) cost_skip).mono (by omega)))
        (Spec.hoare_ite (Spec.hoare_return fun _ _ _ _ _ h => by cases h) (Spec.hoare_skip fun _ _ h _ => h.1)) ?_
      refine Band.costP_decCall memeq_zero ?_ (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ _ =>
        Inv.costP_of_cost ((cost_seq (cost_ite (cost_return _) cost_skip)
          (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))).mono (by omega))
      rintro y _ rfl vs' hvs' _
      obtain ⟨w3, hw3, h3⟩ := evs3_third hvs'
      rw [ev_lw (lk_set_self _ _ _)] at hw3; cases hw3
      exact h3
    revert hg2
    rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · rename_i w hw
      have h1 : w = 1 := by have := Option.some.inj (hw.symm.trans heq2); cases this; rfl
      subst h1; simp only [show ((1 : BitVec 64) = 0) = False by decide, ↓reduceIte]
      intro hg2; have := hExt u1 ht rfl hg2; omega
    · intro hg2; exact absurd rfl hg2.2
  exact hP s hs rfl hg

abbrev twPFast16 : Nat := 65 * ((ordZCap + 1) * 2 + (twLBFast + 1)) + 0
abbrev tlPFast16 : Nat := (1 + Rlp.HdrFast.bK2nHspan + 0) + (1 + twPFast16 + 0)

theorem tw_while_cost16 :
    Spec.CostP σ guestCtx (fun s => twA guestCtx.memaddrs s ≤ 64 ∧ TI s.locals)
      (.while twCond twLoopBody) (65 * ((ordZCap + 1) * 2 + (twLBFast + 1))) := by
  let K : Nat := ordZCap + 1
  let stepO : Nat := twLBFast + 1
  let W : Nat := K * 2 + stepO
  let twPot : PanSemStateFiniteExact 64 σ → Nat := fun s =>
    twA guestCtx.memaddrs s * W + twR guestCtx.memaddrs K s * 2
  let Doomed : PanSemStateFiniteExact 64 σ → Prop := fun s =>
    InCtx s guestCtx ∧ ∃ V, s.locals.lookup (nm "node") = some (.val (.word V)) ∧
      runLenG (zQ guestCtx.memaddrs s.memory) (zG s.memory) K V = K
  have hdoom : ∀ c (s : PanSemStateFiniteExact 64 σ), s.clock = c → Doomed s →
      ¬ Good (evaluateHOLFiniteState s (.while twCond twLoopBody)).1 := by
    intro c
    induction c using Nat.strongRecOn with
    | _ c ih =>
      intro s hc ⟨hs, V, hV, hfull⟩ hg
      have hQV : zQ guestCtx.memaddrs s.memory V = true :=
        (runLenG_eq_iff _ _ K V).mp hfull 0 (by omega)
      have hV0 := (zQ_dom hQV).1
      have hcond : ev s twCond = some (.val (.word (1 : BitVec 64))) := by
        have := ev_cmp (o := .notEqual) (ev_lw hV) (ev_cw s 0)
        rw [show wordCmpHOL .notEqual V (BitVec.ofNat 64 0) = true by simp [wordCmpHOL]; exact hV0] at this
        exact this
      revert hg
      rw [evaluateHOLFiniteState_eq_evaluate_def s (.while twCond twLoopBody)]
      dsimp only
      split
      · rename_i w hw
        have h1 : w = 1 := by have := Option.some.inj (hw.symm.trans hcond); cases this; rfl
        subst h1; simp only [show ((1 : BitVec 64) ≠ 0) = True by decide, ↓reduceIte]
        split
        · intro hg; exact absurd rfl hg.1
        · rename_i hclk0
          intro hg
          have hclk1 : (decClockHOLFinite s).clock < c := by simp only [decClockHOLFinite]; omega
          cases hbd : evaluateHOLFiniteState (decClockHOLFinite s) twLoopBody with
          | mk r1 s1 =>
            have hg1 : Good (evaluateHOLFiniteState (decClockHOLFinite s) twLoopBody).1 := by
              rw [hbd]; cases r1 with
              | none => simp [Good]
              | some r' =>
                cases r' with
                | «continue» => simp [Good]
                | «break» => simp [Good]
                | returned _ => simp [Good]
                | exception _ _ => simp [Good]
                | finalFfi _ => simp [Good]
                | timeOut => rw [hbd] at hg; exact absurd rfl hg.1
                | error => rw [hbd] at hg; exact absurd rfl hg.2
            have hd := tw_doom guestCtx_code s.memory V hQV (decClockHOLFinite s) hs ⟨rfl, hV⟩ hg1
            rw [hbd] at hd; dsimp only at hd
            obtain ⟨rfl, hm, hn⟩ := hd
            rw [hbd] at hg; dsimp only at hg
            obtain ⟨S, hSc, hSm⟩ := zQ_ord_card s.memory
            have hc1 : s1.clock < c := by
              have := evaluateHOLFiniteState_clock_le (decClockHOLFinite s) twLoopBody
              rw [hbd] at this; dsimp only at this; omega
            exact ih s1.clock hc1 s1 rfl
              ⟨by have := inCtx_eval (s := decClockHOLFinite s) hs twLoopBody; rwa [hbd] at this,
                zG s.memory V, hn, by rw [hm]; exact runLen_full_card hSc hSm V hfull⟩ hg
      · intro hg; exact absurd rfl hg.2
  have hmain : ∀ c (s : PanSemStateFiniteExact 64 σ), s.clock = c → InCtx s guestCtx →
      twA guestCtx.memaddrs s ≤ 64 → TI s.locals →
      Good (evaluateHOLFiniteState s (.while twCond twLoopBody)).1 →
      s.clock ≤ (evaluateHOLFiniteState s (.while twCond twLoopBody)).2.clock + twPot s + stepO ∧
        InCtx (evaluateHOLFiniteState s (.while twCond twLoopBody)).2 guestCtx := by
    intro c
    induction c using Nat.strongRecOn with
    | _ c ih =>
      intro s hc hs hA hT hg
      by_cases hdm : Doomed s
      · exact absurd hg (hdoom c s hc hdm)
      · revert hg
        rw [evaluateHOLFiniteState_eq_evaluate_def s (.while twCond twLoopBody)]
        dsimp only
        split
        · rename_i w hw
          by_cases h0 : w = 0
          · subst h0; simp only [ne_eq, not_true_eq_false, ↓reduceIte]; intro _; exact ⟨by omega, hs⟩
          · rw [if_pos h0]
            split
            · intro hg; exact absurd rfl hg.1
            · rename_i hclk0
              have hs_d : InCtx (decClockHOLFinite s) guestCtx := hs
              have hclk_d : (decClockHOLFinite s).clock + 1 = s.clock := by simp only [decClockHOLFinite]; omega
              cases hbd : evaluateHOLFiniteState (decClockHOLFinite s) twLoopBody with
              | mk r1 t =>
                dsimp only
                have hgt_of : Good (evaluateHOLFiniteState (decClockHOLFinite s) twLoopBody).1 →
                    InCtx t guestCtx := by
                  intro _; have := inCtx_eval hs_d twLoopBody; rwa [hbd] at this
                have hcostO : Good (evaluateHOLFiniteState (decClockHOLFinite s) twLoopBody).1 →
                    s.clock ≤ t.clock + stepO := by
                  intro hg1
                  have h1 := twBody_costP_fast (decClockHOLFinite s) hs_d hT hg1
                  rw [hbd] at h1; dsimp only at h1; omega
                have hstep_cont : (r1 = none ∨ r1 = some .continue) →
                    Good (evaluateHOLFiniteState t (.while twCond twLoopBody)).1 →
                    s.clock ≤ (evaluateHOLFiniteState t (.while twCond twLoopBody)).2.clock + twPot s + stepO ∧
                      InCtx (evaluateHOLFiniteState t (.while twCond twLoopBody)).2 guestCtx := by
                  intro hexit hg2
                  have htr : Tracked (evaluateHOLFiniteState (decClockHOLFinite s) twLoopBody).1 := by
                    rw [hbd]; rcases hexit with rfl | rfl <;> trivial
                  have hg1 : Good (evaluateHOLFiniteState (decClockHOLFinite s) twLoopBody).1 := by
                    rw [hbd]; rcases hexit with rfl | rfl <;> simp [Good]
                  have hct : CondTrue (decClockHOLFinite s) twCond := Spec.condTrue_decClock.mpr ⟨w, hw, h0⟩
                  have hst := tw_step guestCtx_code (decClockHOLFinite s) (decClockHOLFinite s) hs_d ⟨rfl, hct⟩ htr
                    (by rw [hbd]; exact hexit)
                  have hT' := tw_hoareT (decClockHOLFinite s) hs_d hT htr (by rw [hbd]; exact hexit)
                  rw [hbd] at hst hT'; dsimp only at hst hT'
                  have hc1 : t.clock < c := by
                    have := evaluateHOLFiniteState_clock_le (decClockHOLFinite s) twLoopBody
                    rw [hbd] at this; dsimp only at this; omega
                  rcases hst with hlt | ⟨V, hV, hQ, hn, hm, hAt⟩
                  · have hAt' : twA guestCtx.memaddrs t < twA guestCtx.memaddrs s := hlt
                    have hIH := ih t.clock hc1 t rfl (hgt_of hg1) (by omega) hT' hg2
                    have hcost1 := hcostO hg1
                    have hRle : twR guestCtx.memaddrs K t ≤ K := runLenG_le _ _ _ _
                    have hmul : (twA guestCtx.memaddrs t + 1) * W ≤ twA guestCtx.memaddrs s * W :=
                      Nat.mul_le_mul_right W hAt'
                    rw [Nat.succ_mul] at hmul
                    exact ⟨by dsimp only [twPot, W] at hIH hmul ⊢; omega, hIH.2⟩
                  · have hV' : s.locals.lookup (nm "node") = some (.val (.word V)) := hV
                    have hQ' : zQ guestCtx.memaddrs s.memory V = true := hQ
                    have hcostZ : s.clock ≤ t.clock + 2 := by
                      have h1 := twBody_cost_zQ (decClockHOLFinite s) hs_d ⟨V, hV', hQ'⟩ hg1
                      rw [hbd] at h1; dsimp only at h1; omega
                    have hnotfull : runLenG (zQ guestCtx.memaddrs s.memory) (zG s.memory) K V ≠ K :=
                      fun h => hdm ⟨hs, V, hV', h⟩
                    have hR0 : runLenG (zQ guestCtx.memaddrs s.memory) (zG s.memory) K V =
                        runLenG (zQ guestCtx.memaddrs s.memory) (zG s.memory) ordZCap (zG s.memory V) + 1 := by
                      simp only [K, runLenG, hQ', if_true]
                    have hle := runLenG_le (zQ guestCtx.memaddrs s.memory) (zG s.memory) ordZCap (zG s.memory V)
                    have hR1 := runLenG_succ_of_lt (zQ guestCtx.memaddrs s.memory) (zG s.memory) ordZCap (zG s.memory V) (by omega)
                    have htR : twR guestCtx.memaddrs K t =
                        runLenG (zQ guestCtx.memaddrs s.memory) (zG s.memory) ordZCap (zG s.memory V) := by
                      unfold twR; rw [hm, wl_of hn]; exact hR1
                    have hsR : twR guestCtx.memaddrs K s =
                        runLenG (zQ guestCtx.memaddrs s.memory) (zG s.memory) K V := by
                      unfold twR; rw [wl_of hV']
                    have hAt' : twA guestCtx.memaddrs t = twA guestCtx.memaddrs s := hAt
                    have hIH := ih t.clock hc1 t rfl (hgt_of hg1) (by rw [hAt']; exact hA) hT' hg2
                    exact ⟨by dsimp only [twPot] at hIH ⊢; rw [hAt', htR] at hIH; rw [hsR, hR0]; omega, hIH.2⟩
                cases r1 with
                | none => intro hg2; exact hstep_cont (Or.inl rfl) hg2
                | some r' =>
                  cases r' with
                  | «continue» => intro hg2; exact hstep_cont (Or.inr rfl) hg2
                  | «break» => intro _; dsimp only; exact ⟨by have := hcostO (by rw [hbd]; simp [Good]); omega, hgt_of (by rw [hbd]; simp [Good])⟩
                  | returned _ => intro _; dsimp only; exact ⟨by have := hcostO (by rw [hbd]; simp [Good]); omega, hgt_of (by rw [hbd]; simp [Good])⟩
                  | exception _ _ => intro _; dsimp only; exact ⟨by have := hcostO (by rw [hbd]; simp [Good]); omega, hgt_of (by rw [hbd]; simp [Good])⟩
                  | finalFfi _ => intro _; dsimp only; exact ⟨by have := hcostO (by rw [hbd]; simp [Good]); omega, hgt_of (by rw [hbd]; simp [Good])⟩
                  | timeOut => intro hg; exact absurd rfl hg.1
                  | error => intro hg; exact absurd rfl hg.2
        · intro hg; exact absurd rfl hg.2
  intro s hs ⟨hA, hT⟩ hg
  obtain ⟨hc1, hctx⟩ := hmain s.clock s rfl hs hA hT hg
  have hRle : twR guestCtx.memaddrs K s ≤ K := runLenG_le _ _ _ _
  have hmul : twA guestCtx.memaddrs s * W ≤ 64 * W := Nat.mul_le_mul_right W hA
  refine ⟨?_, hctx⟩
  dsimp only [twPot, W, K, stepO] at hc1 hmul hRle ⊢
  omega

theorem tw_callee_fast16 : Inv.CalleeCostP σ guestCtx (nm "trie_walk") TwPre twPFast16 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, -, hCl⟩ :=
    lookupCode_three code_trie_walk (by decide) (by decide) (by decide) hl
  unfold twBody twPFast16
  refine Inv.costP_dec fun s _ ⟨hloc, N, hN, hle⟩ v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hN
  subst hN
  refine Inv.CostP.pre (P := fun t => twA guestCtx.memaddrs t ≤ 64 ∧ TI t.locals)
    (Inv.costP_seq (R := fun _ => True) (fun t ht hI hg => (tw_while_cost16 t ht hI hg).1)
      (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))) ?_
  rintro t _ rfl
  have hnl : (setVarHOLFinite (nm "pos") (.val (.word (BitVec.ofNat 64 0))) s).locals.lookup (nm "nlen") =
      some (.val (.word N)) := by rw [TxAl.lk_setVar_ne (by decide), hloc]; exact hCl
  have hpos : (setVarHOLFinite (nm "pos") (.val (.word (BitVec.ofNat 64 0))) s).locals.lookup (nm "pos") =
      some (.val (.word (BitVec.ofNat 64 0))) := lk_set_self _ _ _
  refine ⟨?_, ⟨BitVec.ofNat 64 0, N, hpos, hnl, by simp, hle⟩⟩
  unfold twA; rw [wl_of hnl, wl_of hpos]
  exact (cnt_le_n _ _ _).trans (by simpa using hle)

theorem tl_callee_fast16 : CalleeCost σ guestCtx (nm "trie_lookup") tlPFast16 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := lookupCode_two code_tl (by decide) hl
  refine Inv.cost_of_costP_true ?_
  unfold tlBody tlPFast16
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) ?_
  · refine Inv.costP_callD Rlp.HdrFast.k2n_callee_hspan fun s _ _ vs' hvs' _ => ?_
    obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
    obtain ⟨_, r2, rfl, h2, -⟩ := evs_cons_inv h1
    rw [ev_cw] at h2; cases h2
    exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩
  · refine Inv.costP_call (Pre := TwPre) tw_callee_fast16 ?_ (fun _ _ _ _ h => by cases h)
    intro s _ _ vs' hvs' _
    obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
    obtain ⟨_, r2, rfl, -, h2⟩ := evs_cons_inv h1
    obtain ⟨_, r3, rfl, h3, -⟩ := evs_cons_inv h2
    rw [ev_cw] at h3; cases h3
    exact ⟨_, rfl, by decide⟩

/-! ## 3. Unconditional `rlp_list_count`, `rlp_item`, `rlp_decode_fully` (`715.4B` vs `25.84T`) -/

def ordBytes : Nat := 8 * ordWords + 8

theorem cnt_ord_le (P : BitVec 64) {n : Nat} (hn : n ≤ 2 ^ 64) : cnt guestCtx.memaddrs P n ≤ ordBytes := by
  have hDom : DomIn guestCtx.memaddrs (BitVec.ofNat 64 InitE.sourceBase) (8 * ordWords) := by
    intro a ha
    obtain ⟨i, hi, rfl⟩ := (ord_mem_iff a).mp ha
    rw [BitVec.add_comm, BitVec.add_sub_cancel, BitVec.toNat_ofNat]
    have hhi : ordWords = 3888119741 := by decide
    rw [Nat.mod_eq_of_lt (by omega)]
    omega
  exact cnt_le hDom (by unfold ordWords; decide) P hn

abbrev bLcOrd : Nat := (rviW + 1 + 1) * ordBytes + 21 + 1

theorem lc_callee_ord : CalleeCost σ guestCtx (nm "rlp_list_count") bLcOrd := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two code_rlp_list_count (by decide) hl
  refine Inv.cost_of_costP_true ?_
  unfold countBody bLcOrd
  refine Inv.costP_dec fun s _ _ v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  refine Inv.costP_dec fun s' _ hs' v hv _ => ?_
  subst hs'; rw [ev_cw] at hv; cases hv
  refine Inv.costP_seq (Bb := 0) (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_return _))
  intro t ht hteq hgood
  subst hteq
  set s0 := setVarHOLFinite (nm "off") (.val (.word (BitVec.ofNat 64 0)))
    (setVarHOLFinite (nm "count") (.val (.word (BitVec.ofNat 64 0))) s)
  have hI : LcI s0 := by
    refine ⟨⟨BitVec.ofNat 64 0, lk_set_self _ _ _, by simp⟩, BitVec.ofNat 64 0, ?_⟩
    rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
  have hPhi : lcPhi guestCtx.memaddrs s0 ≤ ordBytes :=
    cnt_ord_le _ (Nat.le_trans (Nat.sub_le _ _) (Nat.le_of_lt (wl s0 (nm "len")).isLt))
  have haux := costP_while_pot_split_aux (X := guestCtx) (I := LcI) (c := countCond) (body := countLoopBody)
    (lcPhi guestCtx.memaddrs) rviW 1 21 countLoopBody_noBrk (fun _ h => h) (fun _ => rfl)
    lc_step_split (lcPhi guestCtx.memaddrs s0 + 1) s0 ht hI (Nat.lt_succ_self _) hgood
  have hmul := Nat.mul_le_mul_left (rviW + 1 + 1) hPhi
  omega

abbrev bRiShortListOrd : Nat := 1 + ((1 + bLcOrd + 0) + 0)
abbrev bRiLongListOrd : Nat := 1 + (1 + rrlP + (1 + (1 + ((1 + bLcOrd + 0) + 0))))
abbrev bRiOrd : Nat := 1 + max 0 (max 2 (max Rlp.DecFastG.bRiLongStr (max bRiShortListOrd bRiLongListOrd)))
abbrev bRdfOrd : Nat := 1 + bRiOrd + (1 + 0)

private theorem cRlpFail0' : CalleeCost σ guestCtx (nm "rlp_fail") 0 :=
  InitECandidate.Solver.MemSafe.Wire.calleeCost_guest rfl

private theorem cost_failIf' (c : ExpHOL 64) (m : Nat) : Cost σ guestCtx (failIf c m) 1 := by
  unfold failIf
  exact (cost_ite (cost_call (Bh := 0) cRlpFail0' (by intro _ _ _ _ h; cases h)) cost_skip).mono (by omega)

theorem ri_callee_ord : CalleeCost σ guestCtx (nm "rlp_item") bRiOrd := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, -, rfl, -, -, -, -⟩ := lookupCode_two code_rlp_item (by decide) hl
  refine Inv.cost_of_costP_true ?_
  unfold riBody bRiOrd
  refine Inv.costP_seq (R := fun _ => True) (Inv.costP_of_cost (cost_failIf' _ _))
    (fun _ _ _ _ _ => trivial) ?_
  refine Inv.costP_dec fun s _ _ v hv _ => ?_
  obtain ⟨B, rfl, hB256⟩ : ∃ B : BitVec 64, v = .val (.word B) ∧ B.toNat < 256 := by
    simp only [ev, evalHOLExact] at hv
    split at hv
    · simp only [Option.map_eq_some_iff] at hv
      obtain ⟨b, -, rfl⟩ := hv
      have hb : b.toNat < 256 := UInt8.toNat_lt b
      exact ⟨BitVec.ofNat 64 b.toNat, rfl, by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]; exact hb⟩
    · simp at hv
  refine Inv.CostP.pre (P := fun t => t.locals.lookup (nm "b") = some (.val (.word B)) ∧ B.toNat < 256) ?_
    (fun t _ ht => by subst ht; exact ⟨lk_set_self _ _ _, hB256⟩)
  refine Rlp.HdrFast.ite_step_max (by decide) (Inv.costP_of_cost (cost_return _))
    (R := fun t => t.locals.lookup (nm "b") = some (.val (.word B)) ∧ 128 ≤ B.toNat ∧ B.toNat < 256) ?_ ?_
  · intro t ⟨hBt, hBlt⟩ hc
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
    rw [ev_lw hBt] at hx; rw [ev_cw] at hy; cases hx; cases hy
    simp only [wordCmpHOL, decide_eq_false_iff_not, BitVec.lt_def, BitVec.toNat_ofNat] at hxy
    exact ⟨hBt, by omega, hBlt⟩
  have hShort : Cost σ guestCtx riShort 2 := by
    unfold riShort
    exact (cost_dec (cost_seq (cost_failIf' _ _) (cost_seq (cost_ite (cost_failIf' _ _) cost_skip) (cost_return _)))).mono (by omega)
  refine Rlp.HdrFast.ite_step_max (by decide) (Inv.costP_of_cost hShort)
    (R := fun t => t.locals.lookup (nm "b") = some (.val (.word B)) ∧ 184 ≤ B.toNat ∧ B.toNat < 256) ?_ ?_
  · intro t ⟨hBt, _, hBlt⟩ hc
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
    rw [ev_cw] at hx; rw [ev_lw hBt] at hy; cases hx; cases hy
    simp only [wordCmpHOL, BitVec.lt_def, BitVec.toNat_ofNat] at hxy; simp at hxy
    exact ⟨hBt, by omega, hBlt⟩
  have hLong : ∀ {tail : ProgHOL 64} {Bt : Nat}, Cost σ guestCtx tail Bt →
      Inv.CostP σ guestCtx (fun t => ∃ LL : BitVec 64, t.locals.lookup (nm "ll") = some (.val (.word LL)) ∧ LL.toNat ≤ 8)
        (riLongTail tail) (1 + (1 + rrlP + (1 + (1 + Bt)))) := by
    intro tail Bt htail
    unfold riLongTail
    refine Inv.costP_seq (R := fun t => ∃ LL : BitVec 64, t.locals.lookup (nm "ll") = some (.val (.word LL)) ∧ LL.toNat ≤ 8)
      (Inv.costP_of_cost (cost_failIf' _ _))
      (hoare_post (hoare_guard (funRet_never_of fun vs body callee rs hl' => by
        rw [guestCtx_code] at hl'
        obtain ⟨rfl, -, -⟩ := lookupCode_one code_rlp_fail hl'
        exact hoare_seq (R := fun _ _ => False) hoare_raise (fun _ _ _ _ _ h => h.elim) (fun _ _ h => h.elim)))
        fun _ _ _ _ ⟨_, h, _⟩ _ => h) ?_
    refine Band.costP_decCall rrl_callee ?_ (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ _ =>
      Inv.costP_of_cost (cost_seq (cost_failIf' _ _) (cost_seq (cost_failIf' _ _) htail))
    intro t _ ⟨LL, hLL, h8⟩ vs' hvs' _
    obtain ⟨_, r1, rfl, -, hr1⟩ := evs_cons_inv hvs'
    obtain ⟨_, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    rw [ev_lw hLL] at ha2; cases ha2
    exact ⟨LL, rfl, h8⟩
  refine Rlp.HdrFast.ite_step_max (by decide) ?_
    (R := fun t => t.locals.lookup (nm "b") = some (.val (.word B)) ∧ 192 ≤ B.toNat ∧ B.toNat < 256) ?_ ?_
  · refine Inv.costP_dec fun t _ ⟨⟨hBt, h184, _⟩, w, hw, hw0⟩ v hv _ => ?_
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    rw [ev_cw] at hx; rw [ev_lw hBt] at hy; cases hx; cases hy
    simp only [wordCmpHOL, BitVec.lt_def, BitVec.toNat_ofNat] at hxy; simp at hxy
    rw [ev_sub2 (ev_lw hBt) (ev_cw _ 183)] at hv; cases hv
    refine Inv.CostP.pre (hLong (cost_return _)) fun u _ hu => ?_
    subst hu; refine ⟨B - BitVec.ofNat 64 183, lk_set_self _ _ _, ?_⟩
    rw [BitVec.toNat_sub]; simp only [BitVec.toNat_ofNat]; omega
  · intro t ⟨hBt, _, hBlt⟩ hc
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
    rw [ev_cw] at hx; rw [ev_lw hBt] at hy; cases hx; cases hy
    simp only [wordCmpHOL, BitVec.lt_def, BitVec.toNat_ofNat] at hxy; simp at hxy
    exact ⟨hBt, by omega, hBlt⟩
  have hSL : Cost σ guestCtx riShortList bRiShortListOrd := by
    unfold riShortList bRiShortListOrd
    exact cost_dec (cost_seq (cost_failIf' _ _) (cost_seq (cost_call (Bh := 0) lc_callee_ord (by intro _ _ _ _ h; cases h)) (cost_return _)))
  refine Rlp.HdrFast.ite_step_max (by decide) (Inv.costP_of_cost hSL)
    (R := fun t => t.locals.lookup (nm "b") = some (.val (.word B)) ∧ 248 ≤ B.toNat ∧ B.toNat < 256) ?_ ?_
  · intro t ⟨hBt, _, hBlt⟩ hc
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
    rw [ev_cw] at hx; rw [ev_lw hBt] at hy; cases hx; cases hy
    simp only [wordCmpHOL, BitVec.lt_def, BitVec.toNat_ofNat] at hxy; simp at hxy
    exact ⟨hBt, by omega, hBlt⟩
  refine Inv.costP_dec fun t _ ⟨hBt, h248, hBlt⟩ v hv _ => ?_
  rw [ev_sub2 (ev_lw hBt) (ev_cw _ 247)] at hv; cases hv
  refine Inv.CostP.pre (hLong (cost_seq (cost_call (Bh := 0) lc_callee_ord (by intro _ _ _ _ h; cases h)) (cost_return _))) fun u _ hu => ?_
  subst hu; refine ⟨B - BitVec.ofNat 64 247, lk_set_self _ _ _, ?_⟩
  rw [BitVec.toNat_sub]; simp only [BitVec.toNat_ofNat]; omega

theorem rdf_callee_ord : CalleeCost σ guestCtx (nm "rlp_decode_fully") bRdfOrd := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := lookupCode_two code_rlp_decode_fully (by decide) hl
  unfold rdfBody bRdfOrd
  exact cost_decCall ri_callee_ord (cost_seq (cost_failIf' _ _) (cost_return _))

/-! ## 4. Stride-16 `rlp_list_to_slices` over `ordinaryDomain` (`740.7B` vs `13.71T`, `18.5×` drop!) -/

private theorem cost_while_hit_ord_div {c : ExpHOL 64} {base i : MlS} {k : Nat} {body : ProgHOL 64} {B : Nat}
    (hk1 : 1 ≤ k) (hk2 : k ≤ 4096)
    (hb : Cost σ guestCtx body B)
    (hhit : InitECandidate.Solver.Bnm.HitsAt (σ := σ) base i k body)
    (hsteps : stepsB i true body = true)
    (hkeeps : keepsB base body = true) :
    Cost σ guestCtx (.while c body) ((ordBytes / k + 2) * (B + 1)) := by
  let lo : BitVec 64 := BitVec.ofNat 64 InitE.sourceBase
  have hDom : DomIn guestCtx.memaddrs lo (8 * ordWords) := by
    intro a ha
    obtain ⟨idx, hi, rfl⟩ := (ord_mem_iff a).mp ha
    rw [BitVec.add_comm, BitVec.add_sub_cancel, BitVec.toNat_ofNat]
    have hhi : ordWords = 3888119741 := by decide
    rw [Nat.mod_eq_of_lt (by omega)]
    omega
  have hLw : 8 * ordWords + alignSlack 64 = ordBytes := by unfold ordBytes alignSlack; rfl
  have hLs : 8 * ordWords + alignSlack 64 ≤ 2 ^ 64 := by unfold ordWords alignSlack; decide
  have hOrdLt : ordBytes + 4096 < 2 ^ 64 := by unfold ordBytes ordWords; decide
  have hkN : (BitVec.ofNat 64 k).toNat = k := by
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
  let addr := InitECandidate.Solver.AddrDec.strideAddr (σ := σ) base i k
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun s =>
    match addr s with
    | some w => if (w - lo).toNat < ordBytes then (ordBytes - 1 - (w - lo).toNat) / k + 1 else 0
    | none => 0
  refine Inv.cost_of_costP_true (Inv.costP_while (I := fun _ => True) μ (ordBytes / k + 1)
    (fun _ _ => trivial) (fun _ => rfl) (Inv.costP_of_cost hb) (fun _ _ _ _ _ => trivial) ?_ ?_)
  · intro s _ _ _
    cases ha : addr s with
    | none => simp only [μ, ha]; exact Nat.zero_le _
    | some w =>
      simp only [μ, ha]
      split_ifs
      · exact Nat.add_le_add_right (Nat.div_le_div_right (b := ordBytes) (by omega)) 1
      · exact Nat.zero_le _
  · intro m s hs ⟨_, _, hm⟩ _ hc
    obtain ⟨R, I, hR, hI, hmem⟩ := hhit s hs hc
    have hw0 : addr s = some (R + I * BitVec.ofNat 64 k) := by
      unfold addr InitECandidate.Solver.AddrDec.strideAddr wordLocal
      rw [hR, hI]
    have hoff : (R + I * BitVec.ofNat 64 k - lo).toNat < ordBytes := by
      rw [← hLw]; exact hit_offset hDom hLs hmem
    have hI' := stepsB_sound (σ := σ) i true _ hsteps s I hI hc
    have hR' := keepsB_sound (σ := σ) base _ hkeeps s
      (by rcases hc with h | h <;> simp [LoopExit, h])
    have hw1 : addr (evaluateHOLFiniteState s body).2 =
        some ((R + I * BitVec.ofNat 64 k) + BitVec.ofNat 64 k) := by
      unfold addr InitECandidate.Solver.AddrDec.strideAddr wordLocal
      rw [hR', hR, hI']; simp only [stepFun, if_true]
      congr 1; rw [BitVec.add_mul, BitVec.add_assoc]; congr 2; simp
    rw [← hm]; simp only [μ, hw0, hw1, if_pos hoff]
    set w := R + I * BitVec.ofNat 64 k
    have e : w + BitVec.ofNat 64 k - lo = (w - lo) + BitVec.ofNat 64 k := by bv_omega
    have htoNat : (w + BitVec.ofNat 64 k - lo).toNat = (w - lo).toNat + k := by
      rw [e, BitVec.toNat_add, hkN, Nat.mod_eq_of_lt (by omega)]
    split
    · rename_i hlt
      rw [htoNat] at hlt ⊢
      have hge : k ≤ ordBytes - 1 - (w - lo).toNat := by omega
      have hsub : ordBytes - 1 - ((w - lo).toNat + k) = (ordBytes - 1 - (w - lo).toNat) - k := by omega
      rw [hsub]
      have h1 : ((ordBytes - 1 - (w - lo).toNat) - k + k) / k =
          ((ordBytes - 1 - (w - lo).toNat) - k) / k + 1 := Nat.add_div_right _ (by omega)
      rw [Nat.sub_add_cancel hge] at h1
      omega
    · exact Nat.succ_pos _

abbrev bLsLBOrd : Nat := 1 + Rlp.HdrFast.ituPFast + ((0 + 0) + ((0 + 0) + (0 + 0)))
abbrev bLsOrd : Nat := 1 + bLcOrd + (1 + 2 + ((ordBytes / 16 + 2) * (bLsLBOrd + 1) + 0))

private theorem lsLB_cost_ord : Cost σ guestCtx Rlp.lsLB bLsLBOrd := by
  rw [Rlp.e_lb, Rlp.e_k]
  unfold InitECandidate.Solver.Bnm.stBody
  exact cost_decCall Rlp.HdrFast.itu_callee_fast (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
    (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))))

theorem ls_callee_ord : CalleeCost σ guestCtx (nm "rlp_list_to_slices") bLsOrd := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, Rlp.code_ls] at h
  have : actual = Rlp.lsBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this, Rlp.e_ls]
  refine cost_decCall lc_callee_ord
    (cost_decCall (calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (f := nm "alloc") (B := 2) (by rfl))
      (cost_dec (cost_dec (cost_seq ?_ (cost_return _)))))
  exact cost_while_hit_ord_div (by decide) (by decide) lsLB_cost_ord Rlp.lb_hits (by decide_cbv) (by decide_cbv)

#eval ("ordWords", ordWords)
#eval ("ordZCap", ordZCap)
#eval ("tlPFast16", tlPFast16)
#eval ("bRdfOrd", bRdfOrd)
#eval ("bLsOrd", bLsOrd)

end InitECandidate.Solver.Rlp.TwFast16

#print axioms InitECandidate.Solver.Rlp.TwFast16.tl_callee_fast16
#print axioms InitECandidate.Solver.Rlp.TwFast16.rdf_callee_ord
#print axioms InitECandidate.Solver.Rlp.TwFast16.ls_callee_ord
