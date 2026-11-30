import InitECandidate.Solver.Pair.Rule

/-!
# The pairing pair loop: iterations bounded by the memory domain divided by the 192-byte stride

`cost_while_addr192`: as `cost_while_addr`, but every completed iteration moves the address by at least `192`, so
the measure `⌈(L - offset) / 192⌉` falls by one per iteration and the loop runs at most `⌈L / 192⌉ + 1` times.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000

namespace InitECandidate.Solver.Pair
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

theorem cost_while_addr192 {X : Ctx 64} {c : ExpHOL 64} {body : ProgHOL 64} {B : Nat}
    (addr : PanSemStateFiniteExact 64 σ → Option (BitVec 64)) (lo : BitVec 64)
    (L K : Nat) (hLK : L + K ≤ 2 ^ 64) (hb : Cost σ X body B)
    (hdecA : ∀ s, addr (decClockHOLFinite s) = addr s)
    (hacc : ∀ t, InCtx t X → Completes t body →
      ∃ w, addr t = some w ∧ (w - lo).toNat < L ∧
        ∃ d : BitVec 64, 192 ≤ d.toNat ∧ d.toNat ≤ K ∧
          addr (evaluateHOLFiniteState t body).2 = some (w + d)) :
    Cost σ X (.while c body) (((L + 191) / 192 + 1) * (B + 1)) := by
  refine cost_while (fun s => match addr s with | some w => (L - (w - lo).toNat + 191) / 192 | none => 0)
    ((L + 191) / 192) hb (fun s _ _ => by (try dsimp only); split <;> omega) ?_
  intro s hs _ _ hexit
  obtain ⟨w, hw, hwL, d, hd1, hdK, hw'⟩ := hacc (decClockHOLFinite s) hs hexit
  rw [hdecA] at hw
  (try dsimp only)
  rw [hw, hw']
  have hsum : (w + d - lo).toNat = (w - lo).toNat + d.toNat := by
    rw [add_sub_comm', BitVec.toNat_add, Nat.mod_eq_of_lt (by omega)]
  simp only [hsum]
  omega

theorem cost_while_plD {c : ExpHOL 64} {k : ProgHOL 64} {B : Nat}
    (hb : Cost σ guestCtx (plBody k) B)
    (hsteps : stepsB (nm "i") true (plBody k) = true)
    (hkeeps : keepsB (nm "pairs") (plBody k) = true) :
    Cost σ guestCtx (.while c (plBody k)) (((2 ^ 35 + 8 + 191) / 192 + 1) * (B + 1)) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  refine Cost.mono (cost_while_addr192 plAddr lo (L + alignSlack 64) 192
    (by unfold addrStepMax at hL; omega) hb (fun _ => rfl) ?_) ?_
  · intro t ht hc
    have hR0 : ∃ R, t.locals.lookup (nm "pairs") = some (.val (.word R)) := by
      unfold plBody Completes at hc
      revert hc
      rw [evaluateHOLFiniteState_eq_evaluate_def t (.dec _ _ _ _)]
      dsimp only
      split
      · intro h; rcases h with h | h <;> simp at h
      · rename_i v hv
        intro _
        obtain ⟨x, y, hx, -, -⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv hv
        exact ⟨x, hx⟩
    have hI0 : ∃ I, t.locals.lookup (nm "i") = some (.val (.word I)) := by
      unfold plBody Completes at hc
      revert hc
      rw [evaluateHOLFiniteState_eq_evaluate_def t (.dec _ _ _ _)]
      dsimp only
      split
      · intro h; rcases h with h | h <;> simp at h
      · rename_i v hv
        intro _
        obtain ⟨x, y, -, hy, -⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv hv
        obtain ⟨a, b, ha, -, -⟩ := InitECandidate.Solver.Spec.Inv.ev_mul2_inv hy
        exact ⟨a, ha⟩
    obtain ⟨R, hR⟩ := hR0
    obtain ⟨I, hI⟩ := hI0
    have htr : Tracked (evaluateHOLFiniteState t (plBody k)).1 := by
      rcases hc with h | h <;> rw [h] <;> trivial
    have hm := pl_hit (σ := σ) k R I t ht ⟨hR, hI⟩ htr
    have hw : plAddr t = some (R + I * BitVec.ofNat 64 192) := by
      unfold plAddr wordLocal; rw [hR, hI]
    refine ⟨R + I * BitVec.ofNat 64 192, hw, hit_offset hdom hLs hm,
      BitVec.ofNat 64 192, by decide, by decide, ?_⟩
    have hI' := stepsB_sound (σ := σ) (nm "i") true _ hsteps t I hI hc
    have hR' := keepsB_sound (σ := σ) (nm "pairs") _ hkeeps t
      (by rcases hc with h | h <;> simp [LoopExit, h])
    unfold plAddr wordLocal
    rw [hR', hR, hI']
    simp only [stepFun, if_true]
    congr 1
    rw [BitVec.add_mul, BitVec.add_assoc]
    congr 2
  · rw [hsl]
    exact Nat.mul_le_mul_right _ (by omega)

#print axioms cost_while_plD

end InitECandidate.Solver.Pair
