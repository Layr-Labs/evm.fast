import InitECandidate.Solver.Rlp.TwS2
import InitECandidate.Solver.Wit.DecFast

/-!
# Fast `trie_walk` and `trie_lookup` via `memeq` at `n ≤ 64` and mutually-exclusive branch max

1. `memeq_64`: bounds `memeq(a, b, n)` for `n ≤ 64` using stride-divided loop measures
   `(N - i) / K`: `3 + 9 + 9 + 65 = 86` ticks (down from `KeyL.eqP = 16,388`, a `190×` drop).
2. `twBody_costP_fast`: uses `Wit.DecFast.costP_brSeq` (since `twLeaf` always returns) so the
   leaf and extension `memeq` calls take `max` instead of `+`, dropping `twLB2` from `32,782`
   to `90` (`364×` drop).
3. `tl_callee_fast`: drops `trie_lookup` from `7.33 × 10^16` to `~2.04 × 10^14` (`360×` drop).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Rlp.TwFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Helpers
open InitECandidate.Solver.Copy
open InitECandidate.Solver.KeyL
open InitECandidate.Solver.Rlp

variable {σ : Type}

/-! ## 1. `memeq` for `n ≤ 64`: `86` ticks -/

private def muDiv (N : BitVec 64) (K : Nat) (s : PanSemStateFiniteExact 64 σ) : Nat :=
  match s.locals.lookup iN with
  | some (.val (.word w)) => (N.toNat - w.toNat) / K
  | _ => 0

private theorem cnt_loop_div {c : ExpHOL 64} {body : ProgHOL 64} {N : BitVec 64} {M K : Nat}
    (hN : N.toNat ≤ M) (hM : M < 2 ^ 63) (hK : 1 ≤ K) (hK2 : K ≤ 32)
    (hcond : ∀ s : PanSemStateFiniteExact 64 σ, ∀ w : BitVec 64, s.locals.lookup nN = some (.val (.word N)) →
      s.locals.lookup iN = some (.val (.word w)) → w.toNat ≤ N.toNat → CondTrue s c → w.toNat + K ≤ N.toNat)
    (hb : Cost σ guestCtx body 0) (hs : Steps σ iN (· + BitVec.ofNat 64 K) body) (hk : Keeps σ nN body)
    (hnb : NoBrk (σ := σ) body) :
    Inv.CostP σ guestCtx (J N) (.while c body) ((M / K + 1) * (0 + 1)) ∧
      Hoare σ guestCtx (J N) (.while c body) (QJ N) := by
  have hsucc : ∀ w : BitVec 64, w.toNat + K ≤ N.toNat → (w + BitVec.ofNat 64 K).toNat = w.toNat + K := by
    intro w hw
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (a := K) (by omega), Nat.mod_eq_of_lt (by omega)]
  have step : ∀ s : PanSemStateFiniteExact 64 σ, J N s → CondTrue s c →
      ((evaluateHOLFiniteState s body).1 = none ∨ (evaluateHOLFiniteState s body).1 = some .continue) →
      J N (evaluateHOLFiniteState s body).2 ∧ muDiv N K (evaluateHOLFiniteState s body).2 < muDiv N K s := by
    intro s ⟨hn, w, hw, hle⟩ hc hr
    have hle' := hcond s w hn hw hle hc
    have hi := hs s w hw hr
    have hn' := hk s (by rcases hr with h | h <;> simp [LoopExit, h])
    refine ⟨⟨hn'.trans hn, w + BitVec.ofNat 64 K, hi, by rw [hsucc w hle']; omega⟩, ?_⟩
    simp only [muDiv, hi, hw, hsucc w hle']
    have hsub : N.toNat - (w.toNat + K) = (N.toNat - w.toNat) - K := by omega
    rw [hsub]
    have hge : K ≤ N.toNat - w.toNat := by omega
    have hadd : ((N.toNat - w.toNat) - K + K) / K = ((N.toNat - w.toNat) - K) / K + 1 :=
      Nat.add_div_right _ (by omega)
    rw [Nat.sub_add_cancel hge] at hadd
    omega
  refine ⟨?_, ?_⟩
  · refine Inv.costP_while (muDiv N K) (M / K) (fun _ h => h) (fun _ => rfl) (Inv.costP_of_cost hb)
      (fun s _ ⟨hj, hc⟩ _ hr => (step s hj hc hr).1)
      (fun s _ ⟨_, w, hw, _⟩ _ => by
        simp only [muDiv, hw]
        exact Nat.div_le_div_right (by omega))
      (fun k s _ ⟨hj, hc, hmu⟩ _ hr => by rw [← hmu]; exact (step s hj hc hr).2)
  · intro s hs' hJ htr
    have hloop : ∀ n (t : PanSemStateFiniteExact 64 σ), InCtx t guestCtx → J N t → t.clock < n →
        Tracked (evaluateHOLFiniteState t (.while c body)).1 →
        (evaluateHOLFiniteState t (.while c body)).1 = none →
        J N (evaluateHOLFiniteState t (.while c body)).2 := by
      intro n
      induction n with
      | zero => intro t _ _ h; omega
      | succ n ih =>
        intro t ht hJt hclk htr' hnone
        revert htr' hnone
        rw [evaluateHOLFiniteState_eq_evaluate_def t (.while c body)]
        dsimp only
        split
        · rename_i w hw
          split
          · rename_i hne
            split
            · intro h; simp at h
            · rename_i hc0
              have hdt : InCtx (decClockHOLFinite t) guestCtx := ht
              have hcl : (evaluateHOLFiniteState (decClockHOLFinite t) body).2.clock < n := by
                have hle := evaluateHOLFiniteState_clock_le (decClockHOLFinite t) body
                have hdec : (decClockHOLFinite t).clock = t.clock - 1 := rfl
                omega
              cases hr : (evaluateHOLFiniteState (decClockHOLFinite t) body).1 with
              | none =>
                intro htr1 hnone1
                exact ih _ (inCtx_eval hdt body)
                  (step (decClockHOLFinite t) hJt (Inv.condTrue_decClock.mpr ⟨w, hw, hne⟩) (Or.inl hr)).1 hcl htr1 hnone1
              | some res =>
                cases res with
                | «continue» =>
                  intro htr1 hnone1
                  exact ih _ (inCtx_eval hdt body)
                    (step (decClockHOLFinite t) hJt (Inv.condTrue_decClock.mpr ⟨w, hw, hne⟩) (Or.inr hr)).1 hcl htr1 hnone1
                | «break» => exact absurd hr (hnb (decClockHOLFinite t))
                | _ => intro _ h; simp at h
          · intro _ _; exact hJt
        · intro h; simp at h
    exact hloop (s.clock + 1) s hs' hJ (Nat.lt_succ_self _) htr

private theorem loopP64 {N : BitVec 64} (hN : N.toNat ≤ 64) {K : Nat} (hK : 1 ≤ K) (hK2 : K ≤ 32) {body : ProgHOL 64}
    (hz : CompactCostReplay.price ([], [], []) body = some 0) (hsk : skB K body = true)
    (hkn : keepsB nN body = true) (hnb : nbB body = true) :
    Inv.CostP σ guestCtx (J N) (.while (geK nN iN K) body) ((64 / K + 1) * (0 + 1)) ∧
      Hoare σ guestCtx (J N) (.while (geK nN iN K) body) (QJ N) :=
  cnt_loop_div hN (by decide) hK hK2 (geK_cond (by omega) hK2) (free hz) (skB_sound K body hsk)
    (keepsB_sound _ _ hkn) (nbB_sound body hnb)

private theorem loop1P64 {N : BitVec 64} (hN : N.toNat ≤ 64) {body : ProgHOL 64}
    (hz : CompactCostReplay.price ([], [], []) body = some 0) (hsk : skB 1 body = true)
    (hkn : keepsB nN body = true) (hnb : nbB body = true) :
    Inv.CostP σ guestCtx (J N) (.while (ltN iN nN) body) ((64 / 1 + 1) * (0 + 1)) ∧
      Hoare σ guestCtx (J N) (.while (ltN iN nN) body) (QJ N) :=
  cnt_loop_div hN (by decide) (by decide) (by decide) ltN_cond (free hz) (skB_sound 1 body hsk)
    (keepsB_sound _ _ hkn) (nbB_sound body hnb)

abbrev eqP64 : Nat := max (0 + (0 + (0 + (3 + 9)))) 0 + (9 + (65 + 0))

def EqPre64 (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ N : BitVec 64, vs[2]? = some (.val (.word N)) ∧ N.toNat ≤ 64

private theorem eq_64 {N : BitVec 64} (hN : N.toNat ≤ 64) :
    Inv.CostP σ guestCtx (fun s => s.locals.lookup nN = some (.val (.word N))) memeqBody eqP64 := by
  unfold memeqBody eqP64
  refine Inv.costP_dec fun s _ hn v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  refine Inv.CostP.pre (P := J N) ?_ ?_
  · refine Inv.costP_seq (R := J N) (Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)) ?_ ?_
    · exact Inv.CostP.pre (seqP (fastP (by decide) (by decide_cbv)) (seqP (fastP (by decide) (by decide_cbv))
        (seqP (fastP (by decide) (by decide_cbv)) (seqP (loopP64 hN (K := 32) (by decide) (by decide)
          (by decide_cbv) (by decide_cbv) (by decide_cbv) (by decide_cbv))
          (loopP64 hN (K := 8) (by decide) (by decide)
          (by decide_cbv) (by decide_cbv) (by decide_cbv) (by decide_cbv)))))).1 (fun t _ h => h.1)
    · exact hoare_ite (hoare_pre (seqP (fastP (by decide) (by decide_cbv)) (seqP (fastP (by decide) (by decide_cbv))
        (seqP (fastP (by decide) (by decide_cbv)) (seqP (loopP64 hN (K := 32) (by decide) (by decide)
          (by decide_cbv) (by decide_cbv) (by decide_cbv) (by decide_cbv))
          (loopP64 hN (K := 8) (by decide) (by decide)
          (by decide_cbv) (by decide_cbv) (by decide_cbv) (by decide_cbv)))))).2 (fun t _ h => h.1))
        (hoare_skip fun t _ h _ => h.1)
    · exact seqJ (loopP64 hN (K := 8) (by decide) (by decide)
          (by decide_cbv) (by decide_cbv) (by decide_cbv) (by decide_cbv))
        (seqJ (loop1P64 hN (by decide_cbv) (by decide_cbv) (by decide_cbv) (by decide_cbv))
          (Inv.costP_of_cost (cost_return _)))
  · rintro t _ rfl
    exact ⟨by simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hn,
      BitVec.ofNat 64 0, lk_set_self _ _ _, by simp⟩

theorem memeq_64 : Inv.CalleeCostP σ guestCtx (nm "memeq") EqPre64 eqP64 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, -, hC⟩ :=
    lookupCode_three code_memeq (by decide) (by decide) (by decide) hl
  intro s hs ⟨hloc, N, hN, hle⟩ hg
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hN
  subst hN
  exact eq_64 hle s hs (show s.locals.lookup nN = _ by rw [hloc]; exact hC) hg

/-! ## 2. `twLoopBody` with `memeq_64` and mutually-exclusive `max` (`twLBFast = 90`) -/

private theorem leaf_costP64 :
    Inv.CostP σ guestCtx (fun s => TI s.locals) twLeaf (1 + eqP64 + 1 + 1) := by
  unfold twLeaf
  refine Inv.costP_dec fun s _ hT v _ _ => ?_
  refine (Inv.costP_seq (Ba := 1 + eqP64 + 1) (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_return _))).mono (by omega)
  refine (Inv.costP_ite (Ba := 1 + eqP64 + 1) ?_ (Inv.costP_of_cost cost_skip)).mono (by omega)
  refine Band.costP_decCall (Pre := EqPre64) (Bk := 1) memeq_64 ?_ (funSpec_true _)
    (fun _ _ _ _ _ _ _ _ _ _ _ => (Inv.costP_of_cost (cost_ite (cost_return _) cost_skip)).mono (by omega))
  rintro t _ ⟨rfl, hc⟩ vs hvs callee
  obtain ⟨P, N, hp, hn, hPN, hN⟩ := hT
  obtain ⟨w3, hw3, h3⟩ := evs3_third hvs
  obtain ⟨w, hw, hw0⟩ := hc
  obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
  have hy' := ev_sub2 (s := setVarHOLFinite (nm "rl") v s)
    (SortAddr.ev_lk (SortAddr.lk_upd (by decide) hn)) (SortAddr.ev_lk (SortAddr.lk_upd (by decide) hp))
  rw [hy'] at hy; cases hy; rw [hx] at hw3; cases hw3
  refine ⟨x, h3, ?_⟩
  have : x = N - P := by simpa [wordCmpHOL] using hxy
  rw [this, sub_small hPN]
  omega

private theorem ext_costP64 :
    Inv.CostP σ guestCtx (fun s => TI s.locals) twExt (1 + eqP64 + 1) := by
  unfold twExt
  refine Inv.costP_dec fun s _ hT v _ _ => ?_
  obtain ⟨P, N, hp, hn, hPN, hN⟩ := hT
  refine (Inv.costP_seq (Ba := 0) (Bb := 1 + eqP64 + 1) (R := fun t => t = setVarHOLFinite (nm "sl") v s ∧
      ev t (.cmp .lower (.op .sub [lv (nm "nlen"), lv (nm "pos")]) (lv (nm "sl"))) =
        some (.val (.word 0)))
    ((Inv.costP_of_cost (cost_ite (cost_return _) cost_skip)).mono (by omega)) ?_ ?_).mono (by omega)
  · refine hoare_ite (hoare_return fun _ _ _ _ _ h => by simp at h) ?_
    exact hoare_skip fun t _ h _ => h
  refine Band.costP_decCall (Pre := EqPre64) (Bk := 1) memeq_64 ?_ (funSpec_true _)
    (fun _ _ _ _ _ _ _ _ _ _ _ => (Inv.costP_of_cost
      (cost_seq (cost_ite (cost_return _) cost_skip) (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)))).mono
        (by omega))
  rintro t _ ⟨rfl, hc⟩ vs hvs callee
  obtain ⟨w3, hw3, h3⟩ := evs3_third hvs
  obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
  have hx' := ev_sub2 (s := setVarHOLFinite (nm "sl") v s)
    (SortAddr.ev_lk (SortAddr.lk_upd (by decide) hn)) (SortAddr.ev_lk (SortAddr.lk_upd (by decide) hp))
  rw [hx'] at hx; cases hx; rw [hy] at hw3; cases hw3
  refine ⟨y, h3, ?_⟩
  have := sub_small hPN
  simp [wordCmpHOL, BitVec.lt_def] at hxy
  omega

abbrev twLBFast : Nat := 1 + bFail + max (1 + eqP64 + 2) (1 + eqP64 + 1)

theorem twBody_costP_fast :
    Inv.CostP σ guestCtx (fun s => TI s.locals) twLoopBody twLBFast := by
  have hf : CalleeCost σ guestCtx (nm "mpt_fail") bFail :=
    InitECandidate.Solver.Walk.W6.hFind_cost (f := nm "mpt_fail") (B := bFail) (by decide_cbv)
  unfold twLoopBody twLBFast
  refine Inv.costP_dec fun s _ hT v _ _ => ?_
  have hT' : TI (setVarHOLFinite (nm "k") v s).locals := ti_upd (by decide) (by decide) hT
  refine Inv.costP_seq (Ba := 1 + bFail) (R := fun t => TI t.locals)
    ((Inv.costP_of_cost (cost_ite (cost_call (Bh := 0) hf (fun _ _ _ _ h => by simp at h)) cost_skip)).mono
      (by omega)) ?_ ?_
  · refine hoare_pre (P := fun t => TI t.locals) ?_ (fun t _ h => by subst h; exact hT')
    refine hoare_ite ?_ (hoare_skip fun t _ h _ => h.1)
    exact hoare_callD (funSpec_true _) fun t _ h _ _ _ _ _ _ _ => fun _ => h.1
  -- `if k == 0 { twLeaf } ; if k == 1 { twExt } else { twBranch }`: `twLeaf` always returns!
  refine Wit.DecFast.costP_brSeq (R := fun t => TI t.locals) ?_
    (Inv.CostP.pre leaf_costP64 (fun t _ h => h.1)) (fun _ h _ => h) ?_
  · unfold twLeaf
    refine hoare_dec fun t _ _ w _ _ => ?_
    refine hoare_seq (R := fun _ _ => True) (fun _ _ _ _ => trivial)
      (fun _ _ _ hr _ _ => hr) ?_
    exact hoare_return fun _ _ _ _ _ => by simp
  · refine (Inv.costP_ite (Inv.CostP.pre ext_costP64 (fun t _ h => h.1))
      (Inv.CostP.pre (Inv.costP_of_cost ?_) (fun _ _ _ => trivial))).mono (Nat.le_of_eq (Nat.max_eq_left
        (Nat.zero_le _)))
    unfold twBranch
    exact (cost_seq (cost_ite (cost_dec (cost_seq (cost_ite (cost_return _) cost_skip)
      (cost_return _))) cost_skip) (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))).mono (by omega)

abbrev twPFast : Nat := (64 * (2 ^ 35 + 1 + 1) + (2 ^ 35 + 1) + 1) * (twLBFast + 1) + 0

theorem tw_callee_fast : Inv.CalleeCostP σ guestCtx (nm "trie_walk") TwPre twPFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, -, hCl⟩ :=
    lookupCode_three code_trie_walk (by decide) (by decide) (by decide) hl
  have hw := tw_while_costNP (σ := σ) (guest_domIn' rfl) (by decide) twBody_costP_fast
  unfold twBody
  refine Inv.costP_dec fun s _ ⟨hloc, N, hN, hle⟩ v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hN
  subst hN
  refine Inv.CostP.pre (P := fun t => twA guestCtx.memaddrs t ≤ 64 ∧ TI t.locals)
    (Inv.costP_seq (R := fun _ => True) (fun t ht hI hg => (hw t ht hI hg).1)
      (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))) ?_
  rintro t _ rfl
  have hnl : (setVarHOLFinite (nm "pos") (.val (.word (BitVec.ofNat 64 0))) s).locals.lookup (nm "nlen") =
      some (.val (.word N)) := by
    rw [TxAl.lk_setVar_ne (by decide), hloc]; exact hCl
  have hpos : (setVarHOLFinite (nm "pos") (.val (.word (BitVec.ofNat 64 0))) s).locals.lookup (nm "pos") =
      some (.val (.word (BitVec.ofNat 64 0))) := lk_set_self _ _ _
  refine ⟨?_, ⟨BitVec.ofNat 64 0, N, hpos, hnl, by simp, hle⟩⟩
  unfold twA
  rw [wl_of hnl, wl_of hpos]
  refine (cnt_le_n _ _ _).trans ?_
  simpa using hle

abbrev tlPFast : Nat := (1 + 68719476754 + 0) + (1 + twPFast + 0)

theorem tl_callee_fast : CalleeCost σ guestCtx (nm "trie_lookup") tlPFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := lookupCode_two code_tl (by decide) hl
  refine Inv.cost_of_costP_true ?_
  refine Inv.costP_seq (R := fun _ => True)
    (Inv.costP_of_cost (cost_call
      (InitECandidate.Solver.Walk.hFind_cost (f := nm "key_to_nibbles") (B := 68719476754) (by decide_cbv))
      (by intro _ _ _ _ h; cases h)))
    (fun _ _ _ _ _ => trivial) ?_
  refine Inv.costP_call (Pre := TwPre) tw_callee_fast ?_ (fun _ _ _ _ h => by cases h)
  intro s _ _ vs hvs _
  obtain ⟨a1, r1, rfl, -, h1⟩ := evs_cons_inv hvs
  obtain ⟨a2, r2, rfl, -, h2⟩ := evs_cons_inv h1
  obtain ⟨a3, r3, rfl, h3, -⟩ := evs_cons_inv h2
  rw [ev_cw] at h3; cases h3
  exact ⟨_, rfl, by decide⟩

#eval ("eqP64", eqP64)
#eval ("twLBFast", twLBFast)
#eval ("tlPFast", tlPFast)
#print axioms tl_callee_fast

end InitECandidate.Solver.Rlp.TwFast
