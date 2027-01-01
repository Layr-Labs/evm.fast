import InitECandidate.Solver.MemSafe.CsrCost.Span
import InitECandidate.Solver.Improvements.BuilderHeapCountFast

/-!
# Full table footprint across heap and scratch

A header can be in scratch while its growing arrays have moved to the heap.
This variant of BuilderHeapCountFast charges all four disjoint regions
against the combined live span. Every guest table has at least 20 key bytes,
so an aligned entry takes at least 24 key bytes plus 32 node and 8 order
bytes. The capacity invariant requires at least two entries per live key.
-/
set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000

namespace InitECandidate.Solver.M6.TableSpan
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Hooks

abbrev cap : Nat := (scratchEnd - heapBase - 88) / 128

private theorem disj3_sum_le {lo hi a1 l1 a2 l2 a3 l3 : Nat}
    (h1 : lo ≤ a1 ∧ a1 + l1 ≤ hi) (h2 : lo ≤ a2 ∧ a2 + l2 ≤ hi) (h3 : lo ≤ a3 ∧ a3 + l3 ≤ hi)
    (d12 : Inv.Disj a1 l1 a2 l2) (d13 : Inv.Disj a1 l1 a3 l3) (d23 : Inv.Disj a2 l2 a3 l3) :
    l1 + l2 + l3 ≤ hi - lo := by
  unfold Inv.Disj at d12 d13 d23
  rcases d12 with _ | _ <;> rcases d13 with _ | _ <;> rcases d23 with _ | _ <;> omega

private theorem disj4_sum_le {lo hi a1 l1 a2 l2 a3 l3 a4 l4 : Nat}
    (hl1 : 0 < l1) (hl2 : 0 < l2) (hl3 : 0 < l3) (hl4 : 0 < l4)
    (h1 : lo ≤ a1 ∧ a1 + l1 ≤ hi) (h2 : lo ≤ a2 ∧ a2 + l2 ≤ hi)
    (h3 : lo ≤ a3 ∧ a3 + l3 ≤ hi) (h4 : lo ≤ a4 ∧ a4 + l4 ≤ hi)
    (d12 : Inv.Disj a1 l1 a2 l2) (d13 : Inv.Disj a1 l1 a3 l3) (d14 : Inv.Disj a1 l1 a4 l4)
    (d23 : Inv.Disj a2 l2 a3 l3) (d24 : Inv.Disj a2 l2 a4 l4) (d34 : Inv.Disj a3 l3 a4 l4) :
    l1 + l2 + l3 + l4 ≤ hi - lo := by
  have push : ∀ {a l b lb : Nat}, 0 < lb → a ≤ b → Inv.Disj a l b lb → a + l ≤ b := by
    intro a l b lb hlb hab hd; unfold Inv.Disj at hd; rcases hd with h | h <;> omega
  by_cases h1m : a1 ≤ a2 ∧ a1 ≤ a3 ∧ a1 ≤ a4
  · have := disj3_sum_le (lo := a1 + l1) (hi := hi)
      ⟨push hl2 h1m.1 d12, h2.2⟩ ⟨push hl3 h1m.2.1 d13, h3.2⟩ ⟨push hl4 h1m.2.2 d14, h4.2⟩
      d23 d24 d34
    omega
  · by_cases h2m : a2 ≤ a1 ∧ a2 ≤ a3 ∧ a2 ≤ a4
    · have := disj3_sum_le (lo := a2 + l2) (hi := hi)
        ⟨push hl1 h2m.1 (Or.symm d12), h1.2⟩ ⟨push hl3 h2m.2.1 d23, h3.2⟩ ⟨push hl4 h2m.2.2 d24, h4.2⟩
        d13 d14 d34
      omega
    · by_cases h3m : a3 ≤ a1 ∧ a3 ≤ a2 ∧ a3 ≤ a4
      · have := disj3_sum_le (lo := a3 + l3) (hi := hi)
          ⟨push hl1 h3m.1 (Or.symm d13), h1.2⟩ ⟨push hl2 h3m.2.1 (Or.symm d23), h2.2⟩ ⟨push hl4 h3m.2.2 d34, h4.2⟩
          d12 d14 d24
        omega
      · have h4m : a4 ≤ a1 ∧ a4 ≤ a2 ∧ a4 ≤ a3 := by omega
        have := disj3_sum_le (lo := a4 + l4) (hi := hi)
          ⟨push hl1 h4m.1 (Or.symm d14), h1.2⟩ ⟨push hl2 h4m.2.1 (Or.symm d24), h2.2⟩
          ⟨push hl3 h4m.2.2 (Or.symm d34), h3.2⟩
          d12 d13 d23
        omega

private theorem interval_in_span {base : BitVec 64} {len : Nat}
    (halign : base.toNat % 8 = 0) (hlen8 : len % 8 = 0) (hlen_pos : 8 ≤ len)
    (hbound : base.toNat + len ≤ 2 ^ 64)
    (hspan : ∀ a : BitVec 64, Inv.InR a base len → a.toNat % 8 = 0 →
      heapBase ≤ a.toNat ∧ a.toNat < scratchEnd) :
    heapBase ≤ base.toNat ∧ base.toNat + len ≤ scratchEnd := by
  have hlo : heapBase ≤ base.toNat := by
    apply (hspan base _ halign).1
    unfold Inv.InR; omega
  let b : BitVec 64 := BitVec.ofNat 64 (base.toNat + len - 8)
  have hb : b.toNat = base.toNat + len - 8 := by
    simp only [b, BitVec.toNat_ofNat]; omega
  have hba : b.toNat % 8 = 0 := by rw [hb]; omega
  have hbr : Inv.InR b base len := by unfold Inv.InR; rw [hb]; omega
  have hhi := (hspan b hbr hba).2
  rw [hb] at hhi
  have hhe : scratchEnd % 8 = 0 := by decide
  omega

private theorem tableWF_count_of_span_stride {σ : Type} {s : PanSemStateFiniteExact 64 σ}
    {T : BitVec 64} {minStride : Nat} (hms : 8 ≤ minStride)
    (h : Inv.TableWF s T)
    (hkl_min : minStride ≤ (Inv.hdr s.memory T 8).toNat)
    (hspan : ∀ a, Inv.TableRegion s.memory T a → a.toNat % 8 = 0 →
      heapBase ≤ a.toNat ∧ a.toNat < scratchEnd) :
    88 + (40 + minStride) * (2 * Inv.CNT s.memory T) ≤ scratchEnd - heapBase := by
  rcases h with ⟨hsep, L, hshape, hextra⟩
  rcases hsep with ⟨ht, hn, ho, hk, hs, hkl, htb, hnb, hob, hkb, htn, hto, htk, hno, hnk, hok⟩
  set c := Inv.CAP s.memory T
  set S := (Inv.hdr s.memory T 8).toNat
  have hT := interval_in_span ht (by omega) (by omega) htb
    (fun a hr ha => hspan a (Or.inl hr) ha)
  have hN := interval_in_span hn (by omega) (by omega) hnb
    (fun a hr ha => hspan a (Or.inr (Or.inl hr)) ha)
  have hO := interval_in_span ho (by omega) (by omega) hob
    (fun a hr ha => hspan a (Or.inr (Or.inr (Or.inl hr))) ha)
  have hS8 : 8 ≤ S := by omega
  have hK := interval_in_span hk (Nat.dvd_iff_mod_eq_zero.mp (Nat.dvd_mul_right_of_dvd (Nat.dvd_iff_mod_eq_zero.mpr hs) _))
    (by exact Nat.le_trans hS8 (Nat.le_mul_of_pos_right S (Nat.succ_pos c))) hkb
    (fun a hr ha => hspan a (Or.inr (Or.inr (Or.inr hr))) ha)
  have hsum := disj4_sum_le (by omega) (by omega) (by omega)
    (Nat.mul_pos (by omega) (Nat.succ_pos c))
    hT hN hO hK htn hto htk hno hnk hok
  have hnx := hextra.nx_le
  rcases hextra.free with ⟨fl, -, -, -, hcnt⟩
  have h2cnt : 2 * Inv.CNT s.memory T ≤ c + 1 := by omega
  have hmul1 : (40 + minStride) * (2 * Inv.CNT s.memory T) ≤ (40 + minStride) * (c + 1) :=
    Nat.mul_le_mul_left _ h2cnt
  have hmul2 : (40 + minStride) * (c + 1) ≤ (40 + S) * (c + 1) :=
    Nat.mul_le_mul_right _ (by omega)
  have hexp : 32 * (c + 1) + 8 * (c + 1) + S * (c + 1) = (40 + S) * (c + 1) := by
    rw [← Nat.add_mul, ← Nat.add_mul]
  have hsum' : 88 + (32 * (c + 1) + 8 * (c + 1) + S * (c + 1)) ≤ scratchEnd - heapBase := by
    simpa [Nat.add_assoc] using hsum
  rw [hexp] at hsum'
  omega

theorem count {σ : Type} {s : PanSemStateFiniteExact 64 σ}
    {H : Hooks σ} {Γ : Gam} {o : Obj} (hH : HtabEntries.HtabHooks H)
    (hG : G guestC H Γ s) (ho : o ∈ Γ) (ht : o.ty ∈ hdrTys) :
    Inv.CNT s.memory o.base ≤ cap := by
  obtain ⟨p, _, hord, hL, _, _, _, hw⟩ := hG
  have htab := (hH.get Γ s o (hkOf_of_tab ht) (hw o ho)).2.2
  have hmin : ∀ t ∈ hdrTys, 20 ≤ (BitVec.ofNat 64 (htKL t)).toNat := by decide +kernel
  have hkl : 20 ≤ (Inv.hdr s.memory o.base 0).toNat := by
    rw [htab.2.2.2]; exact hmin _ ht
  have hs := htab.1.1.2.2.2.2.1
  have hle := htab.1.1.2.2.2.2.2.1
  have hS24 : 24 ≤ (Inv.hdr s.memory o.base 8).toNat := by omega
  have hbound := tableWF_count_of_span_stride (minStride := 24) (by omega) htab.1 hS24
    (CsrCost.Span.arrIn_live_span hord hL htab.2.1)
  unfold cap
  omega

#eval ("combined cap", cap)
end InitECandidate.Solver.M6.TableSpan
