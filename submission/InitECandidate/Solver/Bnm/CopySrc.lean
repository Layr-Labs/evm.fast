import InitECandidate.Solver.SortAddr.Hit
import InitECandidate.Solver.Spec.Inv.HtabFind

/-!
# A completed `memcpy` with a nonzero length read its source

Every path through the installed `memcpy` body performs its first store at `dst + 0` with the
value `lds 1 (src + 0)` (aligned word loops) or `ld8 (src + 0)` (byte loops) before it can return,
unless the length is zero; a store completes only after its value was evaluated. So a returning call
with `n ≥ 1` read `src` (`Hit`: the word or its byte-aligned base is mapped). This is
`SortAddr.memcpy_spec` (the destination) with the source.
-/

set_option autoImplicit false
set_option maxHeartbeats 4000000

namespace InitECandidate.Solver.SortAddr
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Helpers

variable {σ : Type} {X : Ctx 64}

/-- A completed store or byte store evaluated its value. -/
theorem hoare_stO_ev {P : PanSemStateFiniteExact 64 σ → Prop}
    {Q : Option (PanSemResultExact 64) → PanSemStateFiniteExact 64 σ → Prop}
    {d i : MlS} {k : SK} {c : Nat} {e : ExpHOL 64}
    (h : ∀ s, InCtx s X → P s → ∀ v, ev s e = some v → ∀ m, Q none { s with memory := m }) :
    Hoare σ X P (stO d i k c e) Q := by
  cases k with
  | w =>
    show Hoare σ X P (.store (offI d i c) e) Q
    intro s hs hp
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.store _ e)]
    dsimp only
    split
    · split
      · rename_i v hv
        split
        · rename_i m _
          intro _
          exact h s hs hp v hv m
        · intro ht; exact absurd ht (by simp)
      · intro ht; exact absurd ht (by simp)
    · intro ht; exact absurd ht (by simp)
  | b =>
    show Hoare σ X P (.storeByte (offI d i c) e) Q
    intro s hs hp
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.storeByte _ e)]
    dsimp only
    split
    · split
      · rename_i v hv
        split
        · rename_i m _
          intro _
          exact h s hs hp _ hv m
        · intro ht; exact absurd ht (by simp)
      · intro ht; exact absurd ht (by simp)
    · intro ht; exact absurd ht (by simp)

theorem kbyte_dom {m : BitVec 64 → HolWordLab 64} {d : BitVec 64 → Prop} {be : Bool} {a : BitVec 64} {b : UInt8}
    (h : InitECandidate.Solver.Spec.Inv.kbyte m d be a = some b) : d (panByteAlignHOL a) := by
  classical
  unfold InitECandidate.Solver.Spec.Inv.kbyte panMemLoadByteHOL at h
  dsimp only at h
  split at h
  · assumption
  · cases h

/-- Evaluating the copied value at `src + i + c` hit that address. -/
theorem cpE_hit {s : PanSemStateFiniteExact 64 σ} {k : SK} {c : Nat} {S I : BitVec 64} {v : ValueHOL 64}
    (hs : s.locals.lookup sN = some (.val (.word S))) (hi : s.locals.lookup iN = some (.val (.word I)))
    (h : ev s (cpE k c) = some v) : Hit s.memaddrs (S + (I + BitVec.ofNat 64 c)) := by
  cases k with
  | w =>
    obtain ⟨w, hw, hm, -⟩ := ev_load_one h
    rw [ev_offI hs hi c] at hw
    cases hw
    exact Or.inl hm
  | b =>
    obtain ⟨w, hw, byte, hb, -⟩ := InitECandidate.Solver.Spec.Inv.ev_loadByte_inv h
    rw [ev_offI hs hi c] at hw
    cases hw
    exact Or.inr (kbyte_dom hb)

/-- Either the source was already read, or nothing happened yet. -/
def MS (X : Ctx 64) (S N : BitVec 64) (s : PanSemStateFiniteExact 64 σ) : Prop :=
  Hit X.memaddrs S ∨ (s.locals.lookup iN = some (.val (.word 0)) ∧
    s.locals.lookup sN = some (.val (.word S)) ∧ s.locals.lookup nN = some (.val (.word N)))

theorem ms_clk {S N : BitVec 64} (s : PanSemStateFiniteExact 64 σ) (h : MS X S N s) :
    MS X S N (decClockHOLFinite s) := h

theorem hoare_incS {P : PanSemStateFiniteExact 64 σ → Prop} {i : MlS} {K : Nat}
    {S N : BitVec 64} (hP : ∀ s, P s → Hit X.memaddrs S) :
    Hoare σ X P (incI i K) (fun r t => r = none ∧ MS X S N t) :=
  hoare_assign fun s _ hp _ _ _ => ⟨rfl, Or.inl (hP s hp)⟩

theorem hoare_blkS_rest {i d : MlS} {K : Nat} {S N : BitVec 64}
    (hS : Hit X.memaddrs S) (stores : List (SK × Nat × ExpHOL 64)) :
    Hoare σ X (fun _ => True) (blk d i K stores) (fun r t => r = none ∧ MS X S N t) := by
  induction stores with
  | nil => exact hoare_incS (fun _ _ => hS)
  | cons x rest ih =>
    obtain ⟨k, c, e⟩ := x
    refine hoare_seq (R := fun r _ => r = none) ?_ (fun r _ _ hr _ h => absurd h hr) ?_
    · exact hoare_stO_ev (fun _ _ _ _ _ _ => rfl)
    · exact hoare_pre ih (fun _ _ _ => trivial)

/-- A whole copy block from `MS`: it ends normally with the source read. -/
theorem hoare_blkS {S N : BitVec 64} {K : Nat} {k : SK} {rest : List (SK × Nat × ExpHOL 64)} :
    Hoare σ X (MS X S N) (blk dN iN K ((k, 0, cpE k 0) :: rest))
      (fun r t => r = none ∧ MS X S N t) := by
  refine hoare_seq (R := fun r _ => r = none ∧ Hit X.memaddrs S) ?_
    (fun r _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_stO_ev (fun s hs hj v hv m => ⟨rfl, ?_⟩)
    rcases hj with hj | ⟨hi, hsS, -⟩
    · exact hj
    · have := cpE_hit hsS hi hv
      simp only [BitVec.ofNat_eq_ofNat, BitVec.add_zero] at this
      rw [← hs.2.1]; exact this
  · intro s hs hp
    exact hoare_blkS_rest (S := S) (N := N) hp.2 rest s hs trivial

theorem cpL_cons (k : SK) (c : Nat) (cs : List Nat) :
    cpL k (c :: cs) = (k, c, cpE k c) :: cpL k cs := rfl

theorem hoare_wloopS {S N : BitVec 64} {c : ExpHOL 64} {K : Nat} {k : SK} {cs : List Nat} :
    Hoare σ X (MS X S N) (.while c (blk dN iN K (cpL k (0 :: cs))))
      (fun r t => r = none ∧ MS X S N t) := by
  refine hoare_while ms_clk ?_ (fun s _ h _ => ⟨rfl, h⟩)
  rw [cpL_cons]
  refine hoare_conseq hoare_blkS (fun s _ h => h.1) ?_
  intro r t _ _ ⟨hr, hj⟩
  subst hr
  exact ⟨fun _ => hj, fun h => by simp at h, fun h => by simp at h, fun _ h => by simp at h⟩

theorem hoare_lastloopS {S N : BitVec 64} (hN : 1 ≤ N.toNat) :
    Hoare σ X (MS X S N) (.while (ltN iN nN) (blk dN iN 1 (cpL .b [0])))
      (fun r t => r = none ∧ Hit X.memaddrs S) := by
  refine hoare_while (Q := fun r t => r = none ∧ Hit X.memaddrs S) ms_clk ?_ ?_
  · rw [cpL_cons]
    refine hoare_conseq hoare_blkS (fun s _ h => h.1) ?_
    intro r t _ _ ⟨hr, hj⟩
    subst hr
    exact ⟨fun _ => hj, fun h => by simp at h, fun h => by simp at h, fun _ h => by simp at h⟩
  · intro s _ hj hc
    refine ⟨rfl, ?_⟩
    rcases hj with hj | ⟨hi, -, hn⟩
    · exact hj
    · exfalso
      unfold ltN at hc
      rw [ev_cmp (ev_lw hi) (ev_lw hn)] at hc
      have h1 : wordCmpHOL .lower (0 : BitVec 64) N = true := by
        have h0 : (0 : BitVec 64).toNat = 0 := rfl
        simp only [wordCmpHOL, BitVec.lt_def, h0, decide_eq_true_eq]
        omega
      rw [h1] at hc
      simp at hc

theorem memcpy_body_src {S N : BitVec 64} (hN : 1 ≤ N.toNat) :
    Hoare σ X (fun s => s.locals.lookup sN = some (.val (.word S)) ∧
        s.locals.lookup nN = some (.val (.word N))) memcpyBody
      (fun r _ => ∀ v, r = some (.returned v) → Hit X.memaddrs S) := by
  unfold memcpyBody memSkel
  refine hoare_dec fun s _ ⟨hd, hn⟩ v hv _ => ?_
  rw [ev_cw] at hv
  cases hv
  refine hoare_pre (P := MS X S N) ?_ (fun t _ ht => ?_)
  · refine hoare_seq (R := fun r t => r = none ∧ MS X S N t) ?_
      (fun r _ _ hr _ h => absurd h.1 hr) ?_
    · refine hoare_ite ?_ ?_
      · refine hoare_seq (R := fun r t => r = none ∧ MS X S N t)
          (hoare_pre hoare_wloopS (fun _ _ h => h.1))
          (fun r _ _ hr _ h => absurd h.1 hr) ?_
        exact hoare_pre hoare_wloopS (fun _ _ h => h.2)
      · exact hoare_skip fun _ _ h => ⟨rfl, h.1⟩
    · refine hoare_seq (R := fun r t => r = none ∧ MS X S N t)
        (hoare_pre hoare_wloopS (fun _ _ h => h.2))
        (fun r _ _ hr _ h => absurd h.1 hr) ?_
      refine hoare_seq (R := fun r t => r = none ∧ Hit X.memaddrs S)
        (hoare_pre (hoare_lastloopS hN) (fun _ _ h => h.2))
        (fun r _ _ hr _ h => absurd h.1 hr) ?_
      exact hoare_return fun t _ h _ _ _ hv => h.2
  · subst ht
    right
    refine ⟨?_, ?_, ?_⟩
    · simp [setVarHOLFinite, FUPDATE]
    · rw [show (setVarHOLFinite iN (.val (.word (BitVec.ofNat 64 0))) s).locals.lookup sN =
          s.locals.lookup sN by
          simp [setVarHOLFinite, FUPDATE]; intro h; exact absurd h (by decide)]
      exact hd
    · rw [show (setVarHOLFinite iN (.val (.word (BitVec.ofNat 64 0))) s).locals.lookup nN =
          s.locals.lookup nN by
          simp [setVarHOLFinite, FUPDATE]; intro h; exact absurd h (by decide)]
      exact hn

/-- A call that returns, with length argument `≥ 1`, read its source argument. -/
def SrcHit (X : Ctx 64) (vs : List (ValueHOL 64)) : Prop :=
  ∀ S N : BitVec 64, vs[1]? = some (.val (.word S)) → vs[2]? = some (.val (.word N)) →
    1 ≤ N.toNat → Hit X.memaddrs S

theorem memcpy_src_spec (hC : X.code.lookup = guestCode) :
    FunSpec σ X (nm "memcpy") (fun vs _ r _ => ∀ v, r = .returned v → SrcHit X vs) := by
  intro vs body callee rs hl s hs hloc r hr v hrv S N h1 h2 hN
  rw [hC] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, hB, hCc⟩ :=
    lookupCode_three code_memcpy (by decide) (by decide) (by decide) hl
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at h1 h2
  subst h1 h2
  have hrun := memcpy_body_src (σ := σ) (X := X) hN s hs
    ⟨by rw [hloc]; exact hB, by rw [hloc]; exact hCc⟩ (by rw [hr, hrv]; trivial)
  exact hrun v (by rw [hr, hrv])

#print axioms memcpy_src_spec

end InitECandidate.Solver.SortAddr
