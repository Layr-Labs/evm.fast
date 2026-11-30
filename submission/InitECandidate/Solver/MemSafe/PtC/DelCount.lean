import InitECandidate.Solver.DeletionWork.CompactDeletionBody
import InitECandidate.Solver.MemSafe.Ptx.PtT3

/-!
# The deletion table's count is bounded by the allocatable region

Every order cell `hdr 48 + 8 i` (`i < CNT`) of the deletion table is a frozen cell `K.Y`, hence allocated at the
anchor (`K.hY`). Allocated cells lie in `[heapBase, scratchEnd)` (the allocator pointers are ordered), the cells
are 8-aligned and pairwise distinct, so there are at most `(scratchEnd - heapBase) / 8 = 33020928` of them.
-/

set_option autoImplicit false
set_option maxRecDepth 100000

namespace InitECandidate.Solver.MemSafe.PtC
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Ptx

variable {σ : Type}

theorem cnt_small {K : TlCtx σ} {d : BitVec 64} (hF : DelPreF K d) :
    Inv.CNT K.E.s0.memory d ≤ 33020928 := by
  set N := Inv.CNT K.E.s0.memory d with hN
  set O := Inv.hdr K.E.s0.memory d 48 with hO
  have hN32 : N ≤ 2 ^ 32 := hF.cnt
  have hord := K.ord
  have hcell : ∀ i, i < N → heapBase ≤ (O + BitVec.ofNat 64 (8 * i)).toNat ∧
      (O + BitVec.ofNat 64 (8 * i)).toNat < scratchEnd ∧ (O + BitVec.ofNat 64 (8 * i)).toNat % 8 = 0 := by
    intro i hi
    have hy := hF.ord i (by rw [← hN] at *; exact hi)
    rw [← hO] at hy
    obtain ⟨-, hal⟩ := K.hY _ hy
    have h8 := K.hY8 _ hy
    unfold Ptrs.Allocated at hal
    unfold Ptrs.Ordered at hord
    refine ⟨?_, ?_, h8⟩ <;> rcases hal with h | h | h <;> omega
  let f : Nat → Nat := fun i => ((O + BitVec.ofNat 64 (8 * i)).toNat - heapBase) / 8
  have hmaps : ∀ i ∈ Finset.range N, f i ∈ Finset.range 33020928 := by
    intro i hi
    rw [Finset.mem_range] at hi ⊢
    obtain ⟨h1, h2, -⟩ := hcell i hi
    have : scratchEnd - heapBase = 264167424 := by decide
    simp only [f]
    omega
  have hinj : Set.InjOn f (Finset.range N) := by
    intro i hi j hj hij
    simp only [Finset.coe_range, Set.mem_Iio] at hi hj
    obtain ⟨a1, -, a3⟩ := hcell i hi
    obtain ⟨b1, -, b3⟩ := hcell j hj
    have hb8 : heapBase % 8 = 0 := by decide
    have heq : (O + BitVec.ofNat 64 (8 * i)).toNat = (O + BitVec.ofNat 64 (8 * j)).toNat := by
      simp only [f] at hij; omega
    have hbv : BitVec.ofNat 64 (8 * i) = BitVec.ofNat 64 (8 * j) := by
      have := BitVec.eq_of_toNat_eq heq
      have h2 := congrArg (fun x => x - O) this
      simpa using h2
    have := congrArg BitVec.toNat hbv
    rw [BitVec.toNat_ofNat, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)] at this
    omega
  have := Finset.card_le_card_of_injOn f hmaps hinj
  simpa using this

#print axioms cnt_small

end InitECandidate.Solver.MemSafe.PtC
