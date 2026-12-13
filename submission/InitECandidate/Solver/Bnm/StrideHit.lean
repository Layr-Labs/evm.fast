import InitECandidate.Solver.Bnm.Rule
import InitECandidate.Solver.AddrDec.RuleK

/-! Use the full stride when a completed iteration hits a mapped address. -/
set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000

namespace InitECandidate.Solver.Bnm
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec InitECandidate.Solver.TxAl
open InitECandidate.Solver.AddrDec

variable {σ : Type}

theorem cost_while_hitK {c : ExpHOL 64} {base i : MlS} {k : Nat} {body : ProgHOL 64} {B : Nat}
    (hk1 : 1 ≤ k) (hk2 : k ≤ 4096)
    (hb : Cost σ guestCtx body B)
    (hhit : HitsAt (σ := σ) base i k body)
    (hsteps : stepsB i true body = true)
    (hkeeps : keepsB base body = true) :
    Cost σ guestCtx (.while c body) (((2 ^ 35 + 8 + (k - 1)) / k + 1) * (B + 1)) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  have hkN : (BitVec.ofNat 64 k).toNat = k := by
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]
  refine Cost.mono (cost_while_addrM (strideAddr base i k) lo (L + alignSlack 64) k k hk1
    (by unfold addrStepMax at hL; omega) hb (fun _ => rfl) ?_) ?_
  · intro t ht hc
    obtain ⟨R, I, hR, hI, hm⟩ := hhit t ht hc
    have hw : strideAddr base i k t = some (R + I * BitVec.ofNat 64 k) := by
      unfold strideAddr wordLocal; rw [hR, hI]
    refine ⟨R + I * BitVec.ofNat 64 k, hw, hit_offset hdom hLs hm,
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
    have hcount : (L + 8 + (k - 1)) / k ≤ (2 ^ 35 + 8 + (k - 1)) / k :=
      Nat.div_le_div_right (by omega)
    exact Nat.mul_le_mul_right _ (Nat.add_le_add_right hcount 1)

#print axioms cost_while_hitK

end InitECandidate.Solver.Bnm
