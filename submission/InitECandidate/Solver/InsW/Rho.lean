import InitECandidate.Solver.InsW.Phi

/-!
# A window-restricted quiet run for the trie insertion loop

The accepted measure of `_mpt_insert_node` charges the remaining run `rho` of *quiet* orbit points
`p ↦ nxt M p` (an extension node with an empty segment, memory unchanged), capped by `2 ^ 64 + 1`:
a longer run repeats a point (pigeonhole over all `2 ^ 64` words), and then the loop never ends
(`InsDoomed`). A quiet iteration loads the node `nxt M p` (`lds 1 (node + 0)`), so that node is a
word-aligned mapped address inside the bounded memory window. A run of `windowWords Lw + 1` quiet
points with such successors repeats a successor (`iterG_closedW`). This gives the cap of `rhoW`.
-/

set_option autoImplicit false
set_option maxHeartbeats 4000000
set_option maxRecDepth 100000

namespace InitECandidate.Solver.InsW
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec InitECandidate.Solver.Spec.Mpt

variable {σ : Type} {X : Ctx 64}

def inWin (lo : BitVec 64) (Lw : Nat) (a : BitVec 64) : Bool :=
  decide ((a - lo).toNat < Lw ∧ a.toNat % 8 = 0)

private theorem wordInWindow_of_inWin {lo : BitVec 64} {Lw : Nat} {a : BitVec 64}
    (h : inWin lo Lw a = true) : WordInWindow lo Lw a := by
  unfold inWin at h
  unfold WordInWindow
  exact of_decide_eq_true h

/-- A quiet orbit point whose successor lies in the window. -/
noncomputable def quietBW (lo : BitVec 64) (Lw : Nat) (M : Mem) (p : BitVec 64) : Bool :=
  quietB M p && inWin lo Lw (nxt M p)

/-- Remaining windowed quiet run from slot `S`, capped by `windowWords Lw + 1`. -/
noncomputable def rhoW (lo : BitVec 64) (Lw : Nat) (M : Mem) (S : BitVec 64) : Nat :=
  runLenG (width := 64) (quietBW lo Lw M) (nxt M) (windowWords Lw + 1) (S - 48)

theorem sub_inj {lo x y : BitVec 64} (h : (x - lo).toNat = (y - lo).toNat) : x = y := by
  have := BitVec.eq_of_toNat_eq h
  bv_omega

/-- Once the run reaches the cap, a repeated successor carries `Q` to the next point. -/
theorem iterG_closedW (G : BitVec 64 → BitVec 64) (v : BitVec 64) (Q : BitVec 64 → Bool)
    (lo : BitVec 64) (Lw : Nat) (hw : ∀ p, Q p = true → inWin lo Lw (G p) = true)
    (h : ∀ m ≤ windowWords Lw, Q (iterG G m v) = true) :
    Q (iterG G (windowWords Lw + 1) v) = true := by
  let n := windowWords Lw
  have hin : ∀ m ≤ n, WordInWindow lo Lw (iterG G (m + 1) v) := by
    intro m hm
    have hmapped : WordInWindow lo Lw (G (iterG G m v)) :=
      wordInWindow_of_inWin (hw _ (h m hm))
    exact hmapped
  have hpos : 0 < n := Nat.zero_lt_of_lt (window_index_lt (hin 0 (Nat.zero_le _)))
  obtain ⟨a, b, hab, hb, he⟩ := pigeon_nat n
    (fun m => if m ≤ n then ((iterG G (m + 1) v) - lo).toNat / 8 else 0)
    (by intro m; split
        · rename_i hm; exact window_index_lt (hin m hm)
        · exact hpos)
  have ha : a ≤ n := by omega
  simp only [if_pos ha, if_pos hb] at he
  have he' : iterG G (a + 1) v = iterG G (b + 1) v :=
    window_index_inj (hin a ha).2 (hin b hb).2 he
  change Q (iterG G (n + 1) v) = true
  have hK : n + 1 = (n - b) + (b + 1) := by omega
  have e1 : iterG G ((n - b) + (b + 1)) v = iterG G ((n - b) + (a + 1)) v := by
    rw [iterG_add G v (n - b) (b + 1), iterG_add G v (n - b) (a + 1), he']
  rw [hK, e1]
  exact h _ (by omega)

/-- A full windowed run stays full after one step. -/
theorem runLenW_full_step (G : BitVec 64 → BitVec 64) (Q : BitVec 64 → Bool) (lo : BitVec 64)
    (Lw : Nat) (hw : ∀ p, Q p = true → inWin lo Lw (G p) = true)
    (v : BitVec 64)
    (h : runLenG Q G (windowWords Lw + 1) v = windowWords Lw + 1) :
    runLenG Q G (windowWords Lw + 1) (G v) = windowWords Lw + 1 := by
  have hall := (runLenG_eq_iff Q G _ v).mp h
  rw [runLenG_eq_iff]
  intro m hm
  rw [iterG_succ']
  by_cases hlast : m + 1 < windowWords Lw + 1
  · exact hall (m + 1) hlast
  · have : m + 1 = windowWords Lw + 1 := by omega
    rw [this]
    exact iterG_closedW G v Q lo Lw hw (fun m hm => hall m (by omega))

theorem runLenW_step {Q : BitVec 64 → Bool} {G : BitVec 64 → BitVec 64} {N : Nat} {p : BitVec 64}
    (hq : Q p = true) (hlt : runLenG Q G (N + 1) p < N + 1) :
    runLenG Q G (N + 1) (G p) + 1 = runLenG Q G (N + 1) p := by
  have h1 : runLenG Q G (N + 1) p = runLenG Q G N (G p) + 1 := by
    rw [runLenG.eq_2, if_pos hq]
  rw [h1, runLenG_succ_of_lt _ _ _ _ (by omega)]

theorem quietBW_win {lo : BitVec 64} {Lw : Nat} {M : Mem} :
    ∀ p, quietBW lo Lw M p = true → inWin lo Lw (nxt M p) = true := by
  intro p h
  unfold quietBW at h
  exact (Bool.and_eq_true _ _ ▸ h).2

theorem quietBW_quiet {lo : BitVec 64} {Lw : Nat} {M : Mem} {p : BitVec 64}
    (h : quietBW lo Lw M p = true) : quietB M p = true := by
  unfold quietBW at h
  exact (Bool.and_eq_true _ _ ▸ h).1

def InsDoomedW (lo : BitVec 64) (Lw : Nat) (X : Ctx 64) (s : PanSemStateFiniteExact 64 σ) : Prop :=
  InCtx s X ∧ (∃ g : BitVec 64, s.locals.lookup go_ = some (.val (.word g)) ∧ g ≠ 0) ∧
    ∃ S N : BitVec 64, s.locals.lookup (nm "slot") = some (.val (.word S)) ∧
      s.locals.lookup (nm "node") = some (.val (.word N)) ∧ s.memory S = .word N ∧
      rhoW lo Lw s.memory S = windowWords Lw + 1

/-- **The doomed step**, windowed: the accepted `ins_doom` with `rhoW`. -/
theorem ins_doomW (hC : X.code.lookup = guestCode)
    (hinv : CalleeEscFree σ X (nm "node_invalidate"))
    (hcpl : CalleeEscFree σ X (nm "common_prefix_length")) (lo : BitVec 64) (Lw : Nat)
    (s : PanSemStateFiniteExact 64 σ)
    (hd : InsDoomedW lo Lw X s) : CondTrue s goCond ∧
      (Good (evaluateHOLFiniteState (decClockHOLFinite s) insLoopBody).1 →
        ((evaluateHOLFiniteState (decClockHOLFinite s) insLoopBody).1 = none ∨
          (evaluateHOLFiniteState (decClockHOLFinite s) insLoopBody).1 = some .continue) ∧
        InsDoomedW lo Lw X (evaluateHOLFiniteState (decClockHOLFinite s) insLoopBody).2) := by
  obtain ⟨hs, ⟨g, hg, hg0⟩, S, N, hS, hN, hMSN, hfull⟩ := hd
  refine ⟨cond_of_go hg hg0, fun hgood => ?_⟩
  set M := s.memory
  have hall := (runLenG_eq_iff (width := 64) (quietBW lo Lw M) (nxt M) _ (S - 48)).mp hfull
  have hLw : 1 ≤ windowWords Lw := by
    have hw := quietBW_win _ (hall 0 (by omega))
    exact Nat.succ_le_of_lt (Nat.zero_lt_of_lt
      (window_index_lt (wordInWindow_of_inWin hw)))
  have hq0 : QuietP M (S - 48) := quietB_iff.mp (quietBW_quiet (hall 0 (by omega)))
  have hq1 : QuietP M (nxt M (S - 48)) := quietB_iff.mp (quietBW_quiet (hall 1 (by omega)))
  have hnxt : nxt M (S - 48) = N := nxt_of hMSN
  unfold QuietP at hq0
  rw [hnxt] at hq0 hq1
  obtain ⟨hN0, -, hM2, hM40, hz⟩ := hq0
  rw [show S - 48 + 48 = S by bv_omega] at hz
  have hs' : InCtx (decClockHOLFinite s) X := hs
  have hquiet := ins_quiet (σ := σ) hC hinv hcpl hN0 hM2 hM40 (decClockHOLFinite s) hs'
    ⟨hN, rfl⟩ hgood
  obtain ⟨hr, hgo1⟩ := hquiet
  refine ⟨Or.inl hr, ?_⟩
  have hstep := ins_step (σ := σ) (X := X) hC (vn := s.locals.lookup (nm "node"))
    (vs := s.locals.lookup (nm "slot")) (vl := s.locals.lookup (nm "level"))
    (vk := s.locals.lookup (nm "klen")) (M := M) (decClockHOLFinite s) hs'
    ⟨⟨rfl, rfl, rfl, rfl⟩, rfl⟩ (by rw [hr]; trivial)
  generalize ht' : (evaluateHOLFiniteState (decClockHOLFinite s) insLoopBody).2 = t at hstep hgo1 ⊢
  rcases hstep with ⟨-, hp⟩ | ⟨v, hv⟩
  swap
  · rw [hr] at hv; cases hv
  rcases hp with hz' | hdp
  · rw [hz'] at hgo1
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hgo1
    exact absurd hgo1 (by decide)
  obtain ⟨N₁, S₁, Lv, K, off, pl, e1, e2, -, -, -, hgo', -, -, hsl', hn', hm', hcase⟩ := hdp
  rw [hN] at e1; rw [hS] at e2
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at e1 e2
  subst e1; subst e2
  obtain ⟨hoff, -, hM40', -⟩ : off = 48 ∧ M N = .word 2 ∧ M (N + 40) = .word pl ∧
      pl.toNat ≤ (K - Lv).toNat := by
    rcases hcase with ⟨_, _, h2⟩ | h
    · exact absurd hM2 h2
    · exact h
  subst hoff
  have hmem : t.memory = M := by rw [hm']; exact memAfter_eq hz fun _ => hMSN
  obtain ⟨hN'0, hM48, -, -, -⟩ := hq1
  refine ⟨?_, ⟨1, hgo', by decide⟩, N + 48, nxt M N, hsl', ?_, ?_, ?_⟩
  · rw [← ht']; exact inCtx_eval hs' _
  · rw [hn', zero3_48, hM48]
  · rw [hmem]; exact hM48
  · rw [hmem]
    unfold rhoW
    rw [show N + 48 - 48 = N by bv_omega, ← hnxt]
    exact runLenW_full_step _ _ lo Lw quietBW_win _ hfull

#print axioms ins_doomW

end InitECandidate.Solver.InsW
