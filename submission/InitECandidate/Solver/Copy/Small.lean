import InitECandidate.Solver.Improvements.BoundedCopyCosts

/-!
# `memcpy` with a short length

`memcpy(dst, src, n)` runs four counter loops (`while i + 32 <=+ n`, `while i + 8 <=+ n` twice, `while i <+ n`),
each stepping `i` by its block size from `0`. With `n ≤ 4096` the counter stays `≤ n` (`J`), so each loop runs at
most `4097` times (`cnt_loop`); the loop bodies cost nothing (stores and one assignment). `memcpy_small`:
`CalleeCostP … "memcpy" (n ≤ 4096) smallCopy` (the unconditional price is `4 (2^35 + 9)`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Copy
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Helpers

variable {σ : Type} {X : Ctx 64}

theorem steps_add_k (i : MlS) (k : Nat) :
    Steps σ i (· + BitVec.ofNat 64 k) (.assign .local i (.op .add [.var .local i, cw k]) : ProgHOL 64) := by
  intro s v hv _
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  simp [cw, evalHOLExact, evalListHOLExact, hv, wordOpHOL, wordOp, valueIsWord, valueWord,
    isValidValueHOLFinite, lookupKvarHOLFinite, setKvarHOLFinite, shapeOfHOLExact, shapeEqHOL,
    setVarHOLFinite, FUPDATE]

/-! ## Bodies never break -/

def NoBrk (p : ProgHOL 64) : Prop :=
  ∀ s : PanSemStateFiniteExact 64 σ, (evaluateHOLFiniteState s p).1 ≠ some .break

theorem nb_store (a e : ExpHOL 64) : NoBrk (σ := σ) (.store a e) := by
  intro s
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  dsimp only
  split <;> (try split) <;> (try split) <;> simp

theorem nb_storeByte (a e : ExpHOL 64) : NoBrk (σ := σ) (.storeByte a e) := by
  intro s
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  dsimp only
  split <;> (try split) <;> (try split) <;> simp

theorem nb_assign (x : MlS) (e : ExpHOL 64) : NoBrk (σ := σ) (.assign .local x e) := by
  intro s
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  dsimp only
  split <;> (try split) <;> (try split) <;> simp

theorem nb_seq {a b : ProgHOL 64} (ha : NoBrk (σ := σ) a) (hb : NoBrk (σ := σ) b) : NoBrk (σ := σ) (.seq a b) := by
  intro s
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq a b)]
  dsimp only
  cases h : (evaluateHOLFiniteState s a).1 with
  | none => simp only; exact hb _
  | some r => simp only [h]; intro e; exact ha s (by rw [h]; exact e)

/-! ## Counted loops under `i ≤ n ≤ 4096` -/

/-- The counter `i` is at most the length word `N`. -/
def J (N : BitVec 64) (s : PanSemStateFiniteExact 64 σ) : Prop :=
  s.locals.lookup nN = some (.val (.word N)) ∧ ∃ w : BitVec 64, s.locals.lookup iN = some (.val (.word w)) ∧
    w.toNat ≤ N.toNat

def mu (N : BitVec 64) (s : PanSemStateFiniteExact 64 σ) : Nat :=
  match s.locals.lookup iN with
  | some (.val (.word w)) => N.toNat - w.toNat
  | _ => 0

theorem cnt_loop {c : ExpHOL 64} {body : ProgHOL 64} {N : BitVec 64} {K : Nat} (hN : N.toNat ≤ 4096)
    (hK : 1 ≤ K) (hK2 : K ≤ 32)
    (hcond : ∀ s : PanSemStateFiniteExact 64 σ, ∀ w : BitVec 64, s.locals.lookup nN = some (.val (.word N)) →
      s.locals.lookup iN = some (.val (.word w)) → w.toNat ≤ N.toNat → CondTrue s c → w.toNat + K ≤ N.toNat)
    (hb : Cost σ X body 0) (hs : Steps σ iN (· + BitVec.ofNat 64 K) body) (hk : Keeps σ nN body)
    (_hnc : NoCont σ body) (hnb : NoBrk (σ := σ) body) :
    Inv.CostP σ X (J N) (.while c body) ((4096 + 1) * (0 + 1)) ∧
      Hoare σ X (J N) (.while c body) (fun r t => r = none → J N t) := by
  have hsucc : ∀ w : BitVec 64, w.toNat + K ≤ N.toNat → (w + BitVec.ofNat 64 K).toNat = w.toNat + K := by
    intro w hw
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (a := K) (by omega), Nat.mod_eq_of_lt (by omega)]
  have step : ∀ s : PanSemStateFiniteExact 64 σ, J N s → CondTrue s c →
      ((evaluateHOLFiniteState s body).1 = none ∨ (evaluateHOLFiniteState s body).1 = some .continue) →
      J N (evaluateHOLFiniteState s body).2 ∧ mu N (evaluateHOLFiniteState s body).2 < mu N s := by
    intro s ⟨hn, w, hw, hle⟩ hc hr
    have hle' := hcond s w hn hw hle hc
    have hi := hs s w hw hr
    have hn' := hk s (by rcases hr with h | h <;> simp [LoopExit, h])
    refine ⟨⟨hn'.trans hn, w + BitVec.ofNat 64 K, hi, by rw [hsucc w hle']; omega⟩, ?_⟩
    simp only [mu, hi, hw, hsucc w hle']
    omega
  refine ⟨?_, ?_⟩
  · refine Inv.costP_while (mu N) 4096 (fun s h => h) (fun s => rfl) (Inv.costP_of_cost hb) ?_ ?_ ?_
    · intro s _ ⟨hj, hc⟩ _ hr
      exact (step s hj hc hr).1
    · intro s _ ⟨hn, w, hw, hle⟩ _
      simp only [mu, hw]
      omega
    · intro k s _ ⟨hj, hc, hk'⟩ _ hr
      have := (step s hj hc hr).2
      omega
  · refine hoare_while (fun s h => h) ?_ (fun s _ hj _ _ => hj)
    intro s _ ⟨hj, hc⟩ _
    refine ⟨fun h => (step s hj hc (Or.inl h)).1, fun h => (step s hj hc (Or.inr h)).1,
      fun h => absurd h (hnb s), fun v h hn => by rw [h] at hn; cases hn⟩

/-! ## The copy blocks -/

theorem blk_steps (d i : MlS) (K : Nat) (hdi : True) :
    ∀ ss : List (SK × Nat × ExpHOL 64), Steps σ i (· + BitVec.ofNat 64 K) (blk d i K ss)
  | [] => steps_add_k i K
  | (k, c, e) :: rest => by
    refine steps_seq_right ?_ ?_ (blk_steps d i K hdi rest)
    · cases k
      · exact keepsB_sound i (stO d i .w c e) rfl
      · exact keepsB_sound i (stO d i .b c e) rfl
    · cases k
      · exact noContB_sound (stO d i .w c e) rfl
      · exact noContB_sound (stO d i .b c e) rfl

theorem blk_nb (d i : MlS) (K : Nat) : ∀ ss : List (SK × Nat × ExpHOL 64), NoBrk (σ := σ) (blk d i K ss)
  | [] => nb_assign _ _
  | (k, c, e) :: rest => by
    refine nb_seq ?_ (blk_nb d i K rest)
    cases k
    · exact nb_store _ _
    · exact nb_storeByte _ _

theorem blk_zero (d i : MlS) (K : Nat) : ∀ ss : List (SK × Nat × ExpHOL 64), Cost σ X (blk d i K ss) 0
  | [] => cost_assign _ _ _
  | (k, c, e) :: rest => by
    cases k
    · exact cost_seq (Bp := 0) (Bq := 0) (cost_store _ _) (blk_zero d i K rest)
    · exact cost_seq (Bp := 0) (Bq := 0) (cost_storeByte _ _) (blk_zero d i K rest)

theorem blk_nc (d i : MlS) (K : Nat) : ∀ ss : List (SK × Nat × ExpHOL 64), NoCont σ (blk d i K ss)
  | [] => noContB_sound (incI i K) rfl
  | (k, c, e) :: rest => by
    have h1 : NoCont σ (stO d i k c e) := by
      cases k
      · exact noContB_sound (stO d i .w c e) rfl
      · exact noContB_sound (stO d i .b c e) rfl
    intro s
    show (evaluateHOLFiniteState s (.seq (stO d i k c e) (blk d i K rest))).1 ≠ _
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq _ _)]
    dsimp only
    cases h : (evaluateHOLFiniteState s (stO d i k c e)).1 with
    | none => simp only; exact blk_nc d i K rest _
    | some r => simp only [h]; intro e'; exact h1 s (by rw [h, e'])

theorem geK_cond {N : BitVec 64} {K : Nat} (hN : N.toNat ≤ 4096) (hK : K ≤ 32) :
    ∀ s : PanSemStateFiniteExact 64 σ, ∀ w : BitVec 64, s.locals.lookup nN = some (.val (.word N)) →
      s.locals.lookup iN = some (.val (.word w)) → w.toNat ≤ N.toNat → CondTrue s (geK nN iN K) →
      w.toNat + K ≤ N.toNat := by
  intro s w hn hw hle ⟨v, hv, hv0⟩
  obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hv hv0
  rw [ev_lv, hn] at hx; cases hx
  rw [ev_add2 (show ev s (lv iN) = some (.val (.word w)) by rw [ev_lv]; exact hw) (ev_cw s K)] at hy; cases hy
  simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Bool.not_eq_true', decide_eq_false_iff_not,
    BitVec.lt_def, BitVec.toNat_add, BitVec.toNat_ofNat] at hxy
  rw [Nat.mod_eq_of_lt (a := K) (by omega), Nat.mod_eq_of_lt (by omega)] at hxy
  omega

theorem ltN_cond {N : BitVec 64} :
    ∀ s : PanSemStateFiniteExact 64 σ, ∀ w : BitVec 64, s.locals.lookup nN = some (.val (.word N)) →
      s.locals.lookup iN = some (.val (.word w)) → w.toNat ≤ N.toNat → CondTrue s (ltN iN nN) →
      w.toNat + 1 ≤ N.toNat := by
  intro s w hn hw hle ⟨v, hv, hv0⟩
  obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hv hv0
  rw [ev_lv, hw] at hx; cases hx
  rw [ev_lv, hn] at hy; cases hy
  simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, decide_eq_true_eq, BitVec.lt_def] at hxy
  omega

theorem loopK {N : BitVec 64} (hN : N.toNat ≤ 4096) {K : Nat} (hK : 1 ≤ K) (hK2 : K ≤ 32)
    (ss : List (SK × Nat × ExpHOL 64)) (hkn : keepsB nN (blk dN iN K ss) = true) :
    Inv.CostP σ X (J N) (.while (geK nN iN K) (blk dN iN K ss)) ((4096 + 1) * (0 + 1)) ∧
      Hoare σ X (J N) (.while (geK nN iN K) (blk dN iN K ss)) (fun r t => r = none → J N t) :=
  cnt_loop hN hK hK2 (geK_cond hN hK2) (blk_zero _ _ _ ss) (blk_steps _ _ _ trivial ss) (keepsB_sound _ _ hkn)
    (blk_nc _ _ _ ss) (blk_nb _ _ _ ss)

theorem loop1 {N : BitVec 64} (hN : N.toNat ≤ 4096) (ss : List (SK × Nat × ExpHOL 64))
    (hkn : keepsB nN (blk dN iN 1 ss) = true) :
    Inv.CostP σ X (J N) (.while (ltN iN nN) (blk dN iN 1 ss)) ((4096 + 1) * (0 + 1)) ∧
      Hoare σ X (J N) (.while (ltN iN nN) (blk dN iN 1 ss)) (fun r t => r = none → J N t) :=
  cnt_loop hN (by decide) (by decide) ltN_cond (blk_zero _ _ _ ss) (blk_steps _ _ _ trivial ss)
    (keepsB_sound _ _ hkn) (blk_nc _ _ _ ss) (blk_nb _ _ _ ss)

theorem seqJ {N : BitVec 64} {a b : ProgHOL 64} {Ba Bb : Nat}
    (ha : Inv.CostP σ X (J N) a Ba ∧ Hoare σ X (J N) a (fun r t => r = none → J N t))
    (hb : Inv.CostP σ X (J N) b Bb) : Inv.CostP σ X (J N) (.seq a b) (Ba + Bb) :=
  Inv.costP_seq ha.1 ha.2 hb

theorem hseqJ {N : BitVec 64} {a b : ProgHOL 64}
    (ha : Hoare σ X (J N) a (fun r t => r = none → J N t))
    (hb : Hoare σ X (J N) b (fun r t => r = none → J N t)) :
    Hoare σ X (J N) (.seq a b) (fun r t => r = none → J N t) :=
  hoare_seq ha (fun _ _ _ hr _ _ hn => absurd hn hr) (hoare_pre hb fun _ _ h => h rfl)

abbrev W : Nat := (4096 + 1) * (0 + 1)
abbrev smallCopy : Nat := max (W + W) 0 + (W + (W + 0))

theorem copy_small {N : BitVec 64} (hN : N.toNat ≤ 4096) :
    Inv.CostP σ X (fun s => s.locals.lookup nN = some (.val (.word N))) memcpyBody smallCopy := by
  unfold memcpyBody memSkel
  refine Inv.costP_dec fun s _ hn v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  refine Inv.CostP.pre (P := J N) ?_ ?_
  · have l32 := loopK (σ := σ) (X := X) hN (K := 32) (by decide) (by decide) (cpL .w [0, 8, 16, 24]) (by decide_cbv)
    have l8 := loopK (σ := σ) (X := X) hN (K := 8) (by decide) (by decide) (cpL .w [0]) (by decide_cbv)
    have l8b := loopK (σ := σ) (X := X) hN (K := 8) (by decide) (by decide) (cpL .b [0, 1, 2, 3, 4, 5, 6, 7]) (by decide_cbv)
    have l1 := loop1 (σ := σ) (X := X) hN (cpL .b [0]) (by decide_cbv)
    refine Inv.costP_seq (R := J N) (Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)) ?_ ?_
    · exact Inv.CostP.pre (seqJ l32 l8.1) (fun t _ h => h.1)
    · exact hoare_ite (hoare_pre (hseqJ l32.2 l8.2) (fun t _ h => h.1)) (hoare_skip fun t _ h _ => h.1)
    · exact seqJ l8b (seqJ l1 (Inv.costP_of_cost (cost_return _)))
  · rintro t _ rfl
    exact ⟨by simp only [setVarHOLFinite]; rw [lookup_update_ne _ _ (by decide)]; exact hn, BitVec.ofNat 64 0, lk_set_self _ _ _, by simp⟩

def CopyPre (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ N : BitVec 64, vs[2]? = some (.val (.word N)) ∧ N.toNat ≤ 4096

theorem memcpy_small (hC : X.code.lookup = guestCode) :
    Inv.CalleeCostP σ X (nm "memcpy") CopyPre smallCopy := by
  intro vs body callee rs hl
  rw [hC] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, -, hC⟩ :=
    lookupCode_three code_memcpy (by decide) (by decide) (by decide) hl
  intro s hs ⟨hloc, N, hN, hle⟩ hg
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hN
  subst hN
  exact copy_small hle s hs (show s.locals.lookup nN = _ by rw [hloc]; exact hC) hg

end InitECandidate.Solver.Copy
