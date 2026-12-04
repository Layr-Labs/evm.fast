import InitECandidate.Solver.AddrDec.RuleK
import InitECandidate.Solver.Bnm.Rule
import InitECandidate.Solver.MemSafe.Inc.Code
import InitECandidate.Solver.Walk.H23A

/-!
# The child-logs loop of `incorporate_child_on_success`, counted by its 8-byte stride

`while i < n { log_append(ev, lds 1 (p + i * 8)); i = i + 1 }`: a completed iteration evaluated the argument
`lds 1 (p + i * 8)`, so it hit that mapped address (`callLd_hits`); `i` steps by one and `p` is kept. With
`cost_while_hitK` (`cost_while_hit` measured in strides, `AddrDec.cost_while_addrM`) the loop runs at most
`(2^35 + 15) / 8 + 1 = 2^32 + 2` times instead of the analyzer's `2^64`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.Inc
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec InitECandidate.Solver.AddrDec

variable {σ : Type}

theorem ld_ev_hit {t : PanSemStateFiniteExact 64 σ} {e : ExpHOL 64} {v : ValueHOL 64}
    (h : ev t (.load .one e) = some v) : ∃ w, ev t e = some (.val (.word w)) ∧ t.memaddrs w := by
  simp only [ev, evalHOLExact] at h
  split at h
  · split at h
    · rename_i w hw
      refine ⟨w, hw, ?_⟩
      rw [memLoadHOLExact] at h
      split at h
      · rename_i hd; exact hd
      · simp at h
    · simp at h
  · simp at h

theorem callD2_ld (t : PanSemStateFiniteExact 64 σ) (f : MlS) (a e : ExpHOL 64)
    (hc : (evaluateHOLFiniteState t (callD f [a, .load .one e])).1 = none) :
    ∃ v, ev t (.load .one e) = some v := by
  revert hc
  unfold callD
  rw [evaluateHOLFiniteState_eq_evaluate_def t (.call _ _ _)]
  dsimp only
  split
  · simp
  · rename_i vs hvs
    intro _
    have h : evs t [a, .load .one e] = some vs := hvs
    obtain ⟨v1, vs1, -, -, h2⟩ := evs_cons_inv h
    obtain ⟨v2, -, -, h3, -⟩ := evs_cons_inv h2
    exact ⟨v2, h3⟩

theorem callLd_hits {f base i : MlS} {k : Nat} {a : ExpHOL 64} {rest : ProgHOL 64} :
    Bnm.HitsAt (σ := σ) base i k
      (.seq (callD f [a, .load .one (.op .add [.var .local base, .panop .mul [.var .local i, cw k]])]) rest) := by
  intro t ht hc
  have h1 := seq_completes (noCont_call (fun _ _ _ _ h => by cases h)) hc
  obtain ⟨v, hv⟩ := callD2_ld t f a _ h1
  obtain ⟨w, hw, hm⟩ := ld_ev_hit hv
  obtain ⟨R, I, hR, hI, rfl⟩ := Bnm.stride_inv hw
  exact ⟨R, I, hR, hI, Or.inl (ht.2.1 ▸ hm)⟩

theorem cost_while_hitK {c : ExpHOL 64} {base i : MlS} {k : Nat} {body : ProgHOL 64} {B : Nat}
    (hk1 : 1 ≤ k) (hk2 : k ≤ 4096)
    (hb : Cost σ guestCtx body B)
    (hhit : Bnm.HitsAt (σ := σ) base i k body)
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
    exact Nat.mul_le_mul_right _ (Nat.succ_le_succ (Nat.div_le_div_right (by omega)))

def icsLoopBody : ProgHOL 64 :=
  .seq (callD (nm "log_append") [gev, .load .one (.op .add [lv (nm "p"), .panop .mul [lv (nm "i"), cw 8]])])
    (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1]))

theorem icsLoop_eq : icsLoop = .while (.cmp .less (lv (nm "i")) (lv (nm "n"))) icsLoopBody := rfl

#eval Walk.costFinH23 icsLoopBody

abbrev icsBodyB : Nat := 9663676435

abbrev icsLoopB : Nat := ((2 ^ 35 + 8 + (8 - 1)) / 8 + 1) * (icsBodyB + 1)

theorem icsLoop_costK : Cost σ guestCtx icsLoop icsLoopB := by
  rw [icsLoop_eq]
  exact cost_while_hitK (by decide) (by decide) (Walk.cost_guest_costAH23 (by decide_cbv))
    callLd_hits (by decide_cbv) (by decide_cbv)

#eval icsLoopB

end InitECandidate.Solver.MemSafe.Inc

#print axioms InitECandidate.Solver.MemSafe.Inc.icsLoop_costK
