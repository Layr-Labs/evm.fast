import InitECandidate.Solver.MemSafe.Aw.Bloom
import InitECandidate.Solver.SourceCost.LoopExtra.AddrLoop
import InitECandidate.Solver.Spec.Inv.HtabCode

/-! Both receipt loops read the current log pointer from a mapped
word and advance to the next pointer. The domain of the guest therefore
bounds the outer loop even when the log count is unknown. -/

set_option autoImplicit false
set_option maxRecDepth 1024
set_option maxHeartbeats 200000

namespace ReceiptMappedRows
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Helpers (iN nN)
open InitECandidate.Solver.MemSafe.Aw

variable {σ : Type}

abbrev State := PanSemStateFiniteExact 64 σ

private def logPointer : ExpHOL 64 :=
  .load .one (.op .add [lv pN, .panop .mul [lv iN, cw 8]])

private def rowAddress (s : State (σ := σ)) : Option (BitVec 64) := do
  let base ← wordLocal s pN
  let index ← wordLocal s iN
  return base + index * 8

private theorem row_access {s : State (σ := σ)} {tail : ProgHOL 64}
    (hc : Completes s (.dec logN .one logPointer tail)) :
    ∃ base index : BitVec 64,
      s.locals.lookup pN = some (.val (.word base)) ∧
      s.locals.lookup iN = some (.val (.word index)) ∧
      s.memaddrs (base + index * 8) := by
  unfold Completes at hc
  rw [evaluateHOLFiniteState_eq_evaluate_def] at hc
  dsimp only at hc
  split at hc
  · simp at hc
  · rename_i v hv
    obtain ⟨w, hw, hm, _⟩ := ev_load_one hv
    obtain ⟨base, offset, hb, hoff, he⟩ := Inv.ev_add2_inv hw
    obtain ⟨i, k, hi, hk, hEq⟩ := Inv.ev_mul2_inv hoff
    rw [ev_cw] at hk
    cases hk
    have hOffset : offset = i * BitVec.ofNat 64 8 := by
      simpa only [ValueHOL.val.injEq, HolWordLab.word.injEq] using hEq
    subst offset
    rw [ev_lv] at hb hi
    cases he
    exact ⟨base, i, hb, hi, hm⟩

private theorem row_loop_cost {tail : ProgHOL 64} {B : Nat}
    (hb : Cost σ guestCtx (.dec logN .one logPointer tail) B)
    (hstep : Steps σ iN (· + 1) (.dec logN .one logPointer tail))
    (hkeep : Keeps σ pN (.dec logN .one logPointer tail)) :
    Cost σ guestCtx (.while (.cmp .less (lv iN) (lv nN)) (.dec logN .one logPointer tail))
      ((2 ^ 35 + 1) * (B + 1)) := by
  obtain ⟨L, hL, ⟨lo, hd⟩, _, hcap⟩ := guestCtx_bounded
  refine (cost_while_addr rowAddress lo L 8 (by unfold addrStepMax at hL; omega)
    hb (fun _ => rfl) ?_).mono ?_
  · intro s hs hc
    obtain ⟨base, i, hb, hi, hm⟩ := row_access hc
    have hindex := hstep s i hi hc
    have hbase := hkeep s (hc.imp id Or.inl)
    rw [hb] at hbase
    have hNext : base + (i + 1) * 8 = base + i * 8 + 8 := by bv_omega
    refine ⟨base + i * 8, ?_, hd _ (hs.2.1 ▸ hm), 8, by decide, by decide, ?_⟩
    · simp [rowAddress, wordLocal, hb, hi]
    · unfold rowAddress wordLocal
      rw [hbase, hindex]
      exact congrArg some hNext
  · exact Nat.mul_le_mul_right _ (Nat.add_le_add_right hcap 1)

theorem encode_loop_cost {B : Nat} (hb : Cost σ guestCtx outerBody B) :
    Cost σ guestCtx (.while (.cmp .less (lv iN) (lv nN)) outerBody)
      ((2 ^ 35 + 1) * (B + 1)) :=
  row_loop_cost hb (stepsB_sound iN true outerBody (by decide))
    (keepsB_sound pN outerBody (by decide))

theorem bloom_loop_cost {B : Nat} (hb : Cost σ guestCtx lbOuter B) :
    Cost σ guestCtx (.while (.cmp .less (lv iN) (lv nN)) lbOuter)
      ((2 ^ 35 + 1) * (B + 1)) :=
  row_loop_cost hb (stepsB_sound iN true lbOuter (by decide))
    (keepsB_sound pN lbOuter (by decide))

#print axioms encode_loop_cost
#print axioms bloom_loop_cost
end ReceiptMappedRows
