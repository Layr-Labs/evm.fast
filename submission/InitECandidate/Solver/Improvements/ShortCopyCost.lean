import InitECandidate.Solver.Improvements.AcceptedExactWhileCost
import InitECandidate.Solver.SourceCost.LoopExtra.AddrLoop
import InitECandidate.Solver.MemSafe.Helpers.Mem
import InitECandidate.Solver.Spec.Inv.CostI
import InitECandidate.Solver.SourceCost.OrbitChecks
import InitECandidate.Solver.MemSafe.Entry

/-! Adapt FixedZero (Apache-2.0) to variable lengths of at most 32 bytes
and the installed copy body. Addresses and alignment stay unrestricted. -/
set_option autoImplicit false
set_option maxRecDepth 100000
namespace ShortCopyCost
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Helpers
variable {σ : Type}

private abbrev State := PanSemStateFiniteExact 64 σ

private def indexBound (n : BitVec 64) (s : State (σ := σ)) : Prop :=
  s.locals.lookup nN = some (.val (.word n)) ∧
    ∃ i : BitVec 64, s.locals.lookup iN = some (.val (.word i)) ∧ i.toNat ≤ n.toNat

private theorem block_zero (K : Nat) (stores : List (SK × Nat × ExpHOL 64)) :
    Cost σ guestCtx (blk dN iN K stores) 0 := by
  induction stores with
  | nil => exact cost_assign _ _ _
  | cons cell rest ih =>
    rcases cell with ⟨kind, off, val⟩
    cases kind with
    | w => exact cost_seq (Bp := 0) (Bq := 0) (cost_store _ _) ih
    | b => exact cost_seq (Bp := 0) (Bq := 0) (cost_storeByte _ _) ih

private theorem guardSized {n : BitVec 64} {s : State (σ := σ)} {i : BitVec 64} {K : Nat}
    (hK : K ≤ 32) (hn32 : n.toNat ≤ 32) (hiN : i.toNat ≤ n.toNat)
    (hn : s.locals.lookup nN = some (.val (.word n)))
    (hi : s.locals.lookup iN = some (.val (.word i)))
    (hc : CondTrue s (geK nN iN K)) : i.toNat + K ≤ n.toNat := by
  obtain ⟨w, hw, hne⟩ := hc
  change ev s (geK nN iN K) = _ at hw
  unfold geK at hw
  rw [ev_cmp (ev_lw hn) (ev_add2 (ev_lw hi) (ev_cw _ _))] at hw
  have hkNat : (BitVec.ofNat 64 K).toNat = K := by
    simp only [BitVec.toNat_ofNat, Nat.reducePow]
    exact Nat.mod_eq_of_lt (by omega)
  have hsum : (i + BitVec.ofNat 64 K).toNat = i.toNat + K := by
    rw [BitVec.toNat_add, hkNat]
    exact Nat.mod_eq_of_lt (by omega)
  by_contra h
  have hf : wordCmpHOL .notLower n (i + BitVec.ofNat 64 K) = false := by
    simp only [wordCmpHOL, Bool.not_eq_false', decide_eq_true_eq, BitVec.lt_def]
    rw [hsum]
    change n.toNat < i.toNat + K
    omega
  rw [hf] at hw
  exact hne (by simpa using hw.symm)

private theorem guardByte {n : BitVec 64} {s : State (σ := σ)} {i : BitVec 64}
    (hn : s.locals.lookup nN = some (.val (.word n)))
    (hi : s.locals.lookup iN = some (.val (.word i)))
    (hc : CondTrue s (ltN iN nN)) : i.toNat + 1 ≤ n.toNat := by
  obtain ⟨w, hw, hne⟩ := hc
  change ev s (ltN iN nN) = _ at hw
  unfold ltN at hw
  rw [ev_cmp (ev_lw hi) (ev_lw hn)] at hw
  by_contra h
  have hf : wordCmpHOL .lower i n = false := by
    simp only [wordCmpHOL, decide_eq_false_iff_not]
    change ¬ i.toNat < n.toNat
    omega
  rw [hf] at hw
  exact hne (by simpa using hw.symm)

private theorem loop {n : BitVec 64} {K : Nat} {guard : ExpHOL 64} {stores : List (SK × Nat × ExpHOL 64)}
    (hK : 0 < K) (hMax : K ≤ 32) (hn32 : n.toNat ≤ 32)
    (hstep : Steps σ iN (· + BitVec.ofNat 64 K) (blk dN iN K stores))
    (hnox : NoExit σ (blk dN iN K stores))
    (hkeep : Keeps σ nN (blk dN iN K stores))
    (hguard : ∀ s : State (σ := σ), ∀ i : BitVec 64, indexBound n s →
      s.locals.lookup iN = some (.val (.word i)) → CondTrue s guard → i.toNat + K ≤ n.toNat) :
    Inv.CostP σ guestCtx (indexBound n) (.while guard (blk dN iN K stores)) 32 ∧
    Hoare σ guestCtx (indexBound n) (.while guard (blk dN iN K stores))
      (fun _ t => indexBound n t) := by
  let body := blk dN iN K stores
  let rank : State (σ := σ) → Nat := fun s => n.toNat - wordOf s iN
  have hstart {s : State (σ := σ)} (hs : indexBound n s) (hc : CondTrue s guard) :
      ∃ i : BitVec 64, s.locals.lookup iN = some (.val (.word i)) ∧ i.toNat + K ≤ n.toNat := by
    obtain ⟨hn, i, hi, hle⟩ := hs
    exact ⟨i, hi, hguard s i ⟨hn, i, hi, hle⟩ hi hc⟩
  have hnext {i : BitVec 64} (hi : i.toNat + K ≤ n.toNat) :
      (i + BitVec.ofNat 64 K).toNat = i.toNat + K := by
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (a := K) (by omega)]
    exact Nat.mod_eq_of_lt (by omega)
  have hinv : Hoare σ guestCtx (fun s => indexBound n s ∧ CondTrue s guard) body
      (fun r t => r = none ∨ r = some .continue → indexBound n t) := by
    intro s hs hp hg hr
    obtain ⟨i, hi, hle⟩ := hstart hp.1 hp.2
    refine ⟨(hkeep s (hr.imp id Or.inl)).trans hp.1.1, i + BitVec.ofNat 64 K, hstep s i hi hr, ?_⟩
    rw [hnext hle]
    exact hle
  refine ⟨?_, ?_⟩
  · change Inv.CostP σ guestCtx (indexBound n) (.while guard body) (32 * (0 + 1))
    refine AcceptedExactWhileCost.costP_while_exact rank 32 (fun _ h => h) (fun _ => rfl)
      (Inv.costP_of_cost (block_zero K stores)) hinv (fun s _ _ _ => (Nat.sub_le _ _).trans hn32) ?_ ?_
    · intro s _ hs hc
      obtain ⟨i, hi, hle⟩ := hstart hs hc
      change 0 < n.toNat - wordOf s iN
      simp only [wordOf, hi]
      omega
    · intro k s _ ⟨hs, hc, hRank⟩ _ hr
      obtain ⟨i, hi, hle⟩ := hstart hs hc
      have hi' := hstep s i hi hr
      simp only [rank, wordOf, hi] at hRank
      change n.toNat - wordOf (evaluateHOLFiniteState s (blk dN iN K stores)).2 iN < k
      simp only [wordOf, hi', hnext hle]
      omega
  · refine InitECandidate.Solver.Spec.hoare_while
      (I := indexBound n) (c := guard) (body := body) (Q := fun _ t => indexBound n t)
      (fun s h => h) ?_ ?_
    · intro s hs hp hg
      have hb := hinv s hs hp hg
      refine ⟨fun h => hb (Or.inl h), fun h => hb (Or.inr h), ?_, ?_⟩
      · intro h
        have hx := hnox s (by rw [h]; simp [Good])
        change (evaluateHOLFiniteState s body).1 = none ∨
          (evaluateHOLFiniteState s body).1 = some .continue at hx
        rw [h] at hx
        simp at hx
      · intro v h
        have hx := hnox s (by rw [h]; simp [Good])
        change (evaluateHOLFiniteState s body).1 = none ∨
          (evaluateHOLFiniteState s body).1 = some .continue at hx
        rw [h] at hx
        simp at hx
    · intro s _ hs _
      exact hs

private theorem wrap_loop {n : BitVec 64} {K : Nat} {guard : ExpHOL 64} {stores : List (SK × Nat × ExpHOL 64)}
    (hK : 0 < K) (hMax : K ≤ 32) (hn32 : n.toNat ≤ 32)
    (hstep : stepsWithB iN (isAddK iN (BitVec.ofNat 64 K)) (blk dN iN K stores) = true)
    (hnox : onlyExitsB false (blk dN iN K stores) = true)
    (hkeep : keepsB nN (blk dN iN K stores) = true)
    (hguard : ∀ s : State (σ := σ), ∀ i : BitVec 64, indexBound n s →
      s.locals.lookup iN = some (.val (.word i)) → CondTrue s guard → i.toNat + K ≤ n.toNat) :
    Inv.CostI σ guestCtx (indexBound n) (.while guard (blk dN iN K stores)) 32 :=
  loop hK hMax hn32 (stepsWithB_sound isAddK_sound _ hstep)
    (noExit_of_onlyExits (onlyExitsB_sound _ _ hnox)) (keepsB_sound _ _ hkeep) hguard

private theorem sized {n : BitVec 64} {K : Nat} {stores : List (SK × Nat × ExpHOL 64)}
    (hK : 0 < K) (hMax : K ≤ 32) (hn32 : n.toNat ≤ 32)
    (hstep : stepsWithB iN (isAddK iN (BitVec.ofNat 64 K)) (blk dN iN K stores) = true)
    (hnox : onlyExitsB false (blk dN iN K stores) = true)
    (hkeep : keepsB nN (blk dN iN K stores) = true) :
    Inv.CostI σ guestCtx (indexBound n) (.while (geK nN iN K) (blk dN iN K stores)) 32 :=
  wrap_loop hK hMax hn32 hstep hnox hkeep (by
    intro s i ⟨hn, j, hj, hle⟩ hi hc
    rw [hi] at hj
    cases hj
    exact guardSized hMax hn32 hle hn hi hc)

private theorem byte {n : BitVec 64} (hn32 : n.toNat ≤ 32) :
    Inv.CostI σ guestCtx (indexBound n) (.while (ltN iN nN) (blk dN iN 1 (cpL .b [0]))) 32 :=
  wrap_loop (by decide) (by decide) hn32 (by decide) (by decide) (by decide)
    (fun s i hs hi hc => guardByte hs.1 hi hc)

private theorem alignChoice {n : BitVec 64} {c : ExpHOL 64} {a : ProgHOL 64} {B : Nat}
    (h : Inv.CostI σ guestCtx (indexBound n) a B) :
    Inv.CostI σ guestCtx (indexBound n) (.ite c a .skip) B := by
  refine ⟨?_, InitECandidate.Solver.Spec.hoare_ite
    (hoare_pre h.2 (fun _ _ h' => h'.1))
    (InitECandidate.Solver.Spec.hoare_skip (fun _ _ h' => h'.1))⟩
  simpa only [Nat.max_zero] using Inv.costP_ite
    (h.1.pre (fun _ _ h' => h'.1)) (Inv.costP_of_cost (P := fun s => indexBound n s ∧
      ev s c = some (.val (.word 0))) (cost_skip (σ := σ) (X := guestCtx)))

theorem bodyCost {n : BitVec 64} (hn32 : n.toNat ≤ 32) :
    Inv.CostP σ guestCtx (fun s => s.locals.lookup nN = some (.val (.word n))) memcpyBody 128 := by
  unfold memcpyBody memSkel
  have halign := alignChoice (σ := σ) (c := .cmp .equal (.op .and [.op .or [lv dN, lv sN], cw 7]) (cw 0))
    (Inv.costI_seq (sized (σ := σ) (K := 32) (stores := cpL .w [0, 8, 16, 24])
        (by decide) (by decide) hn32 (by decide) (by decide) (by decide))
      (sized (K := 8) (stores := cpL .w [0]) (by decide) (by decide) hn32 (by decide) (by decide) (by decide)))
  have hbyteReturn := Inv.costP_seq (R := indexBound n) (byte (σ := σ) hn32).1
    (hoare_post (byte (σ := σ) hn32).2 (fun _ _ _ _ h _ => h))
    (Inv.costP_of_cost (cost_return (cw 0)))
  have hbyte8 := sized (σ := σ) (K := 8) (stores := cpL .b [0, 1, 2, 3, 4, 5, 6, 7])
    (by decide) (by decide) hn32 (by decide) (by decide) (by decide)
  have htail := Inv.costP_seq hbyte8.1
    (hoare_post hbyte8.2 (fun _ _ _ _ h _ => h)) hbyteReturn
  refine Inv.costP_dec (fun s _ hn v hv _ => ?_)
  rw [ev_cw] at hv
  cases hv
  exact (Inv.costP_seq halign.1 (hoare_post halign.2 (fun _ _ _ _ h _ => h)) htail).pre (by
    intro t _ ht
    subst t
    exact ⟨by rw [lk_set_ne _ _ (by decide : iN ≠ nN), hn],
      0, by simp [setVarHOLFinite, FUPDATE], Nat.zero_le _⟩)

def shortInputs (values : List (ValueHOL 64)) (_ : State (σ := σ)) : Prop :=
  ∃ d src : ValueHOL 64, ∃ n : BitVec 64, values = [d, src, .val (.word n)] ∧ n.toNat ≤ 32

theorem calleeCost : Inv.CalleeCostP σ guestCtx (nm "memcpy") shortInputs 128 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, _, _, hargs⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen code_memcpy hl
  rintro s hs ⟨hloc, d, src, n, rfl, hn⟩ hg
  apply bodyCost hn s hs _ hg
  rw [hloc]
  exact (hargs 2 (by decide) (by simp)).1

#print axioms calleeCost
end ShortCopyCost
