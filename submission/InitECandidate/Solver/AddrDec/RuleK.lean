import InitECandidate.Solver.AddrDec.Rule

/-!
# Strided-load loops, bounded by the memory domain divided by the stride

`cost_while_addrM`: an address loop whose hit address moves up by at least `m` per completed iteration
runs at most `(L + m - 1) / m + 1` times. `cost_while_ldK` is `cost_while_ld` with that count:
`(2 ^ 35 + 8 + k - 1) / k + 1` iterations instead of `2 ^ 35 + 9` (for `k = 8`: `2 ^ 32 + 2`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000

namespace InitECandidate.Solver.AddrDec
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec InitECandidate.Solver.TxAl

variable {σ : Type}

theorem cost_while_addrM {X : Ctx 64} {c : ExpHOL 64} {body : ProgHOL 64} {B : Nat}
    (addr : PanSemStateFiniteExact 64 σ → Option (BitVec 64)) (lo : BitVec 64)
    (L K m : Nat) (hm : 1 ≤ m) (hLK : L + K ≤ 2 ^ 64) (hb : Cost σ X body B)
    (hdecA : ∀ s, addr (decClockHOLFinite s) = addr s)
    (hacc : ∀ t, InCtx t X → Completes t body →
      ∃ w, addr t = some w ∧ (w - lo).toNat < L ∧
        ∃ d : BitVec 64, m ≤ d.toNat ∧ d.toNat ≤ K ∧
          addr (evaluateHOLFiniteState t body).2 = some (w + d)) :
    Cost σ X (.while c body) (((L + (m - 1)) / m + 1) * (B + 1)) := by
  have hmp : 0 < m := by omega
  refine cost_while (fun s => match addr s with | some w => (L - (w - lo).toNat + (m - 1)) / m | none => 0)
    ((L + (m - 1)) / m) hb (fun s _ _ => ?_) ?_
  · (try dsimp only)
    split
    · exact Nat.div_le_div_right (by omega)
    · exact Nat.zero_le _
  intro s hs _ _ hexit
  obtain ⟨w, hw, hwL, d, hd1, hdK, hw'⟩ := hacc (decClockHOLFinite s) hs hexit
  rw [hdecA] at hw
  (try dsimp only)
  rw [hw, hw']
  have hsum : (w + d - lo).toNat = (w - lo).toNat + d.toNat := by
    rw [add_sub_comm', BitVec.toNat_add, Nat.mod_eq_of_lt (by omega)]
  simp only [hsum]
  generalize (w - lo).toNat = o at hwL ⊢
  generalize d.toNat = e at hd1 hdK ⊢
  by_cases hle : o + e ≤ L
  · have h1 : (L - (o + e) + (m - 1) + m) / m = (L - (o + e) + (m - 1)) / m + 1 :=
      Nat.add_div_right _ hmp
    have h2 : (L - (o + e) + (m - 1) + m) / m ≤ (L - o + (m - 1)) / m :=
      Nat.div_le_div_right (by omega)
    omega
  · have h1 : (L - (o + e) + (m - 1)) / m = 0 := by
      rw [show L - (o + e) = 0 by omega]
      exact Nat.div_eq_of_lt (by omega)
    have h2 : 1 ≤ (L - o + (m - 1)) / m := by
      rw [Nat.le_div_iff_mul_le hmp]; omega
    omega

theorem cost_while_ldK {c : ExpHOL 64} {x base i : MlS} {k : Nat} {rest : ProgHOL 64} {B : Nat}
    (hk1 : 1 ≤ k) (hk2 : k ≤ 4096)
    (hb : Cost σ guestCtx (ldBody x base i k rest) B)
    (hsteps : stepsB i true (ldBody x base i k rest) = true)
    (hkeeps : keepsB base (ldBody x base i k rest) = true) :
    Cost σ guestCtx (.while c (ldBody x base i k rest)) (((2 ^ 35 + 8 + (k - 1)) / k + 1) * (B + 1)) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  have hkN : (BitVec.ofNat 64 k).toNat = k := by
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
  refine Cost.mono (cost_while_addrM (strideAddr base i k) lo (L + alignSlack 64) k k hk1
    (by unfold addrStepMax at hL; omega) hb (fun _ => rfl) ?_) ?_
  · intro t ht hc
    obtain ⟨R, I, hR, hI, hm⟩ := ld_hit hc
    have hw : strideAddr base i k t = some (R + I * BitVec.ofNat 64 k) := by
      unfold strideAddr wordLocal; rw [hR, hI]
    refine ⟨R + I * BitVec.ofNat 64 k, hw, hit_offset hdom hLs (Or.inl (ht.2.1 ▸ hm)),
      BitVec.ofNat 64 k, by omega, by omega, ?_⟩
    have hI' := stepsB_sound (σ := σ) i true _ hsteps t I hI hc
    have hR' := keepsB_sound (σ := σ) base _ hkeeps t
      (by rcases hc with h | h <;> simp [LoopExit, h])
    unfold strideAddr wordLocal
    rw [hR', hR, hI']
    simp only [stepFun, if_true]
    congr 1
    rw [BitVec.add_mul, BitVec.add_assoc]
    congr 2
    simp
  · rw [hsl]
    exact Nat.mul_le_mul_right _ (Nat.succ_le_succ (Nat.div_le_div_right (by omega)))

end InitECandidate.Solver.AddrDec
