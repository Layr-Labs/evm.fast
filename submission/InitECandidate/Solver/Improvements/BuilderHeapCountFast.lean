import InitECandidate.Solver.Improvements.BuilderTableLocalFacts
import InitECandidate.Solver.MemSafe.Hooks.Defs
import InitECandidate.Solver.MemSafe.HtabEntries.New

/-!
# Tighter heap hash-table count bounds (`BuilderHeapCountFast`)

For a heap hash table (`(guestC.ty o.ty).region = .heap`):
1. Every 8-aligned cell of `TableRegion` belongs to an object owned by `o` (`Owns o x`).
   Since `o` itself is in `.heap`, every `tOwn o.base` array is in `.heap`, and a scratch array
   `tHTAs` cannot satisfy `x.hi = o.lo` (as `heapEnd ≤ x.lo < x.hi` while `o.lo < heapEnd`),
   all four disjoint regions of `TableRegion` lie inside `[heapBase, heapEnd)` (`251,658,240` bytes).
2. By `Sep`, the four regions (header `88`, nodes `32*(C+1)`, order `8*(C+1)`, keys `S*(C+1)`)
   are pairwise disjoint, with `S % 8 = 0` and `htKL o.ty ≤ S` (via `KLOK`).
3. With `2 * CNT ≤ NX ≤ C + 1`:
   - For `htKL = 20` (`tHTh20`, `tHTt20`, `tHTb20`): `S ≥ 24`, so `88 + 64*(C+1) ≤ 251,658,240`,
     giving `CNT ≤ 1,966,079` (`cap20`, down `2.10×` from `4,127,616`).
   - For `htKL = 32` (`tHTh32`): `S ≥ 32`, so `88 + 72*(C+1) ≤ 251,658,240`,
     giving `CNT ≤ 1,747,626` (`cap32`, down `2.36×` from `4,127,616`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace BuilderHeapCountFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ExpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Hooks

abbrev cap20 : Nat := 1966079
abbrev cap32 : Nat := 1747626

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

private theorem interval_in_heap {base : BitVec 64} {len : Nat}
    (halign : base.toNat % 8 = 0) (hlen8 : len % 8 = 0) (hlen_pos : 8 ≤ len)
    (hbound : base.toNat + len ≤ 2 ^ 64)
    (hspan : ∀ a : BitVec 64, Inv.InR a base len → a.toNat % 8 = 0 →
      heapBase ≤ a.toNat ∧ a.toNat < heapEnd) :
    heapBase ≤ base.toNat ∧ base.toNat + len ≤ heapEnd := by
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
  have hhe : heapEnd % 8 = 0 := by decide
  omega

/-- Every 8-aligned cell of a heap table's `TableRegion` lies inside `[heapBase, heapEnd)`. -/
theorem arrIn_heap_span {σ : Type} {s : PanSemStateFiniteExact 64 σ}
    {p : Ptrs} {Γ : Gam} {o : Obj} (hp : p.Ordered)
    (hL : Layout guestC p Γ) (ho : o ∈ Γ) (hgam : Hooks.GamOK Γ)
    (hreg : (guestC.ty o.ty).region = .heap)
    (harr : Hooks.ArrIn Γ s.memory o) :
    ∀ a, Inv.TableRegion s.memory o.base a → a.toNat % 8 = 0 →
      heapBase ≤ a.toNat ∧ a.toNat < heapEnd := by
  intro a hr ha
  obtain ⟨x, hx, hown, hlo, hhi⟩ := harr a hr ha
  have hox := hL.1 x hx
  have hoo := hL.1 o ho
  have hxreg : (guestC.ty x.ty).region = .heap := by
    rcases hown with hbase | hty | ⟨hty, hxh⟩
    · by_cases hxo : x = o
      · subst hxo; exact hreg
      · exfalso
        have hdisj := hgam.2 x hx o ho hxo
        have hxlo : x.base.toNat = o.base.toNat := congrArg BitVec.toNat hbase
        unfold Obj.hi Obj.lo at hdisj
        have hxpos := hox.2.2.1
        have hopos := hoo.2.2.1
        omega
    · rw [hty]; exact own_region (tOwn_ge o.base)
    · exfalso
      have hsr : (guestC.ty tHTAs).region = .scratch := by decide
      have hxlive := hox.2.2.2.2
      rw [hty, hsr] at hxlive
      have holive := hoo.2.2.2.2
      rw [hreg] at holive
      unfold Region.Live at hxlive holive
      unfold Ptrs.Ordered at hp
      unfold Obj.hi at hxh
      unfold Obj.lo at hxh hxlive holive
      have hxpos := hox.2.2.1
      have hopos := hoo.2.2.1
      omega
  have hxlive := hox.2.2.2.2
  rw [hxreg] at hxlive
  unfold Region.Live at hxlive
  unfold Ptrs.Ordered at hp
  unfold Obj.hi at hhi
  unfold Obj.lo at hlo hxlive
  omega

/-- Combined 4-region capacity/count bound for a heap table with `minStride ≤ S` (with `8 ≤ minStride`). -/
theorem tableWF_count_of_heap_stride {σ : Type} {s : PanSemStateFiniteExact 64 σ}
    {T : BitVec 64} {minStride : Nat} (hms : 8 ≤ minStride)
    (h : Inv.TableWF s T)
    (hkl_min : minStride ≤ (Inv.hdr s.memory T 8).toNat)
    (hspan : ∀ a, Inv.TableRegion s.memory T a → a.toNat % 8 = 0 →
      heapBase ≤ a.toNat ∧ a.toNat < heapEnd) :
    88 + (40 + minStride) * (2 * Inv.CNT s.memory T) ≤ heapEnd - heapBase := by
  rcases h with ⟨hsep, L, hshape, hextra⟩
  rcases hsep with ⟨ht, hn, ho, hk, hs, hkl, htb, hnb, hob, hkb, htn, hto, htk, hno, hnk, hok⟩
  set c := Inv.CAP s.memory T
  set S := (Inv.hdr s.memory T 8).toNat
  have hT := interval_in_heap ht (by omega) (by omega) htb
    (fun a hr ha => hspan a (Or.inl hr) ha)
  have hN := interval_in_heap hn (by omega) (by omega) hnb
    (fun a hr ha => hspan a (Or.inr (Or.inl hr)) ha)
  have hO := interval_in_heap ho (by omega) (by omega) hob
    (fun a hr ha => hspan a (Or.inr (Or.inr (Or.inl hr))) ha)
  have hS8 : 8 ≤ S := by omega
  have hK := interval_in_heap hk (Nat.dvd_iff_mod_eq_zero.mp (Nat.dvd_mul_right_of_dvd (Nat.dvd_iff_mod_eq_zero.mpr hs) _))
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
  have hsum' : 88 + (32 * (c + 1) + 8 * (c + 1) + S * (c + 1)) ≤ heapEnd - heapBase := by
    simpa [Nat.add_assoc] using hsum
  rw [hexp] at hsum'
  omega

/-- Count bound for a heap table with `htKL o.ty = 20` (`tHTh20`, `tHTt20`, `tHTb20`). -/
theorem g_table_count_heap20 {σ : Type} {s : PanSemStateFiniteExact 64 σ}
    {H : Hooks σ} {Γ : Gam} {o : Obj} (hH : HtabEntries.HtabHooks H)
    (hG : G guestC H Γ s) (ho : o ∈ Γ) (ht : hkOf o.ty = .tab)
    (hreg : (guestC.ty o.ty).region = .heap) (hkl : htKL o.ty = 20) :
    Inv.CNT s.memory o.base ≤ cap20 := by
  obtain ⟨p, hp, hord, hL, hfields, htags, hglobs, hw⟩ := hG
  have htabW := hH.get Γ s o ht (hw o ho)
  have hgam := htabW.2.1
  have htab := htabW.2.2
  have hkl0 : (Inv.hdr s.memory o.base 0).toNat = 20 := by
    rw [htab.2.2.2, hkl]; decide
  have hs := htab.1.1.2.2.2.2.1
  have hle := htab.1.1.2.2.2.2.2.1
  have hS24 : 24 ≤ (Inv.hdr s.memory o.base 8).toNat := by omega
  have hbound := tableWF_count_of_heap_stride (minStride := 24) (by omega) htab.1 hS24
    (arrIn_heap_span hord hL ho hgam hreg htab.2.1)
  have hspan : heapEnd - heapBase = 251658240 := by decide
  rw [hspan] at hbound
  unfold cap20
  omega

/-- Count bound for a heap table with `htKL o.ty = 32` (`tHTh32`). -/
theorem g_table_count_heap32 {σ : Type} {s : PanSemStateFiniteExact 64 σ}
    {H : Hooks σ} {Γ : Gam} {o : Obj} (hH : HtabEntries.HtabHooks H)
    (hG : G guestC H Γ s) (ho : o ∈ Γ) (ht : hkOf o.ty = .tab)
    (hreg : (guestC.ty o.ty).region = .heap) (hkl : htKL o.ty = 32) :
    Inv.CNT s.memory o.base ≤ cap32 := by
  obtain ⟨p, hp, hord, hL, hfields, htags, hglobs, hw⟩ := hG
  have htabW := hH.get Γ s o ht (hw o ho)
  have hgam := htabW.2.1
  have htab := htabW.2.2
  have hkl0 : (Inv.hdr s.memory o.base 0).toNat = 32 := by
    rw [htab.2.2.2, hkl]; decide
  have hle := htab.1.1.2.2.2.2.2.1
  have hS32 : 32 ≤ (Inv.hdr s.memory o.base 8).toNat := by omega
  have hbound := tableWF_count_of_heap_stride (minStride := 32) (by omega) htab.1 hS32
    (arrIn_heap_span hord hL ho hgam hreg htab.2.1)
  have hspan : heapEnd - heapBase = 251658240 := by decide
  rw [hspan] at hbound
  unfold cap32
  omega

theorem count_load_20 {σ : Type} {Γ : Gam} {s : State σ} {o : Obj}
    {table : ExpHOL 64} {v : ValueHOL 64}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s) (ho : o ∈ Γ)
    (hkind : hkOf o.ty = .tab) (hreg : (guestC.ty o.ty).region = .heap) (hkl : htKL o.ty = 20)
    (ht : ev s table = some (.val (.word o.base)))
    (hv : ev s (.load .one (.op .add [table, .const 24])) = some v) :
    ∃ cw : BitVec 64, v = .val (.word cw) ∧ cw.toNat ≤ cap20 := by
  obtain ⟨w, hw, _, rfl⟩ := ev_load_one hv
  rw [ev_add2 ht (ev_const (s := s) (24 : BitVec 64))] at hw
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
  subst w
  refine ⟨rd s.memory (o.base + BitVec.ofNat 64 24), ?_, ?_⟩
  · exact congrArg ValueHOL.val (mem_rd s.memory (o.base + BitVec.ofNat 64 24))
  · exact g_table_count_heap20 (htabHooks_guestR (σ := σ)) hG ho hkind hreg hkl

theorem count_load_32 {σ : Type} {Γ : Gam} {s : State σ} {o : Obj}
    {table : ExpHOL 64} {v : ValueHOL 64}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s) (ho : o ∈ Γ)
    (hkind : hkOf o.ty = .tab) (hreg : (guestC.ty o.ty).region = .heap) (hkl : htKL o.ty = 32)
    (ht : ev s table = some (.val (.word o.base)))
    (hv : ev s (.load .one (.op .add [table, .const 24])) = some v) :
    ∃ cw : BitVec 64, v = .val (.word cw) ∧ cw.toNat ≤ cap32 := by
  obtain ⟨w, hw, _, rfl⟩ := ev_load_one hv
  rw [ev_add2 ht (ev_const (s := s) (24 : BitVec 64))] at hw
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
  subst w
  refine ⟨rd s.memory (o.base + BitVec.ofNat 64 24), ?_, ?_⟩
  · exact congrArg ValueHOL.val (mem_rd s.memory (o.base + BitVec.ofNat 64 24))
  · exact g_table_count_heap32 (htabHooks_guestR (σ := σ)) hG ho hkind hreg hkl

#print axioms count_load_20
#print axioms count_load_32
end BuilderHeapCountFast
