import InitECandidate.Solver.MemSafe.Hooks.Defs
import InitECandidate.Solver.MemSafe.HtabEntries.New

set_option autoImplicit false
set_option maxHeartbeats 0

open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.Spec.Inv
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types

namespace InitECandidate.Solver.MemSafe.CsrCost.Span
/-- Scratch lemma checked in an isolated Lean development run. Region ownership plus the concrete live address
span should improve the capacity bound. Not yet integrated into the execution-cost certificate. -/
theorem tableWF_count_of_span {σ : Type} {s : PanSemStateFiniteExact 64 σ}
    {T : BitVec 64} (h : TableWF s T)
    (hspan : ∀ a, TableRegion s.memory T a → a.toNat % 8 = 0 →
      heapBase ≤ a.toNat ∧ a.toNat < scratchEnd) :
    CNT s.memory T ≤ 4127616 := by
  rcases h with ⟨hsep, L, hshape, hextra⟩
  rcases hsep with ⟨ht, hn, ho, hk, hs, hkl, htb, hnb, hrest⟩
  let n := (hdr s.memory T 40).toNat
  let c := CAP s.memory T
  have hnlo : heapBase ≤ n := by
    apply (hspan (hdr s.memory T 40) (Or.inr (Or.inl ?_)) hn).1
    unfold InitECandidate.Solver.Spec.Inv.InR
    change n ≤ n ∧ n < n + 32 * (c + 1)
    omega
  let b : BitVec 64 := BitVec.ofNat 64 (n + 32 * c + 24)
  have hb : b.toNat = n + 32 * c + 24 := by
    simp only [b, BitVec.toNat_ofNat]
    change n + 32 * (c + 1) ≤ 2 ^ 64 at hnb
    omega
  have hba : b.toNat % 8 = 0 := by
    rw [hb]
    change n % 8 = 0 at hn
    omega
  have hbreg : TableRegion s.memory T b := by
    apply Or.inr
    apply Or.inl
    unfold InitECandidate.Solver.Spec.Inv.InR
    rw [hb]
    change n ≤ n + 32 * c + 24 ∧ n + 32 * c + 24 < n + 32 * (c + 1)
    omega
  have hbhi := (hspan b hbreg hba).2
  rw [hb] at hbhi
  have hnx := hextra.nx_le
  rcases hextra.free with ⟨fl, hfl, hnodup, hmem, hcnt⟩
  change NX s.memory T ≤ c + 1 at hnx
  unfold heapBase at hnlo
  unfold scratchEnd at hbhi
  omega

#print axioms tableWF_count_of_span

/-- Checked development lemma connecting from the allocation layout to table-region bounds. -/
theorem arrIn_live_span {σ : Type} {s : PanSemStateFiniteExact 64 σ}
    {p : Ptrs} {Γ : Gam} {o : Obj} (hp : p.Ordered)
    (hL : Layout guestC p Γ) (harr : Hooks.ArrIn Γ s.memory o) :
    ∀ a, TableRegion s.memory o.base a → a.toNat % 8 = 0 →
      heapBase ≤ a.toNat ∧ a.toNat < scratchEnd := by
  intro a hr ha
  obtain ⟨x, hx, hown, hlo, hhi⟩ := harr a hr ha
  have hlive := (hL.1 x hx).2.2.2.2
  unfold Region.Live at hlive
  unfold Ptrs.Ordered at hp
  change a.toNat < x.lo + x.size at hhi
  have hbase : heapBase ≤ InitECandidate.Solver.MemSafe.heapEnd := by decide
  have hend : InitECandidate.Solver.MemSafe.heapEnd ≤ scratchEnd := by decide
  split at hlive <;> omega

/-- Checked development bound for a table carried by the full memory-safety invariant. -/
theorem tabOK_count_live_span {σ : Type} {s : PanSemStateFiniteExact 64 σ}
    {p : Ptrs} {Γ : Gam} {o : Obj} (hp : p.Ordered)
    (hL : Layout guestC p Γ) (ht : Hooks.TabOK Γ s o) :
    CNT s.memory o.base ≤ 4127616 :=
  tableWF_count_of_span ht.1 (arrIn_live_span hp hL ht.2.1)

#print axioms tabOK_count_live_span

/-- Scratch wrapper exposing the count bound from the full invariant. -/
theorem g_table_count_live_span {σ : Type} {s : PanSemStateFiniteExact 64 σ}
    {H : Hooks σ} {Γ : Gam} {o : Obj} (hH : HtabEntries.HtabHooks H)
    (hG : G guestC H Γ s) (ho : o ∈ Γ) (ht : Hooks.hkOf o.ty = .tab) :
    CNT s.memory o.base ≤ 4127616 := by
  obtain ⟨p, hp, hord, hL, hfields, htags, hglobs, hw⟩ := hG
  exact tabOK_count_live_span hord hL (hH.get Γ s o ht (hw o ho)).2.2

#print axioms g_table_count_live_span

/-- Node, order, and key arrays must all fit within the same live span. -/
abbrev packedCap (keyLen : Nat) : Nat :=
  (scratchEnd - heapBase) / (2 * (40 + (keyLen + 7) / 8 * 8))

theorem array_extent {base : BitVec 64} {len lo hi : Nat}
    (hbase : base.toNat % 8 = 0) (hlen : 8 ≤ len) (halign : len % 8 = 0)
    (hhiAlign : hi % 8 = 0) (hnowrap : base.toNat + len ≤ 2 ^ 64)
    (hspan : ∀ a : BitVec 64, InR a base len → a.toNat % 8 = 0 → lo ≤ a.toNat ∧ a.toNat < hi) :
    lo ≤ base.toNat ∧ base.toNat + len ≤ hi := by
  have hlo := (hspan base (by unfold InR; omega) hbase).1
  let last := BitVec.ofNat 64 (base.toNat + len - 8)
  have hlast : last.toNat = base.toNat + len - 8 := by
    simp only [last, BitVec.toNat_ofNat]
    exact Nat.mod_eq_of_lt (by omega)
  have hlastIn : InR last base len := by unfold InR; rw [hlast]; omega
  have hlastAlign : last.toNat % 8 = 0 := by rw [hlast]; omega
  have hlastHi := (hspan last hlastIn hlastAlign).2
  rw [hlast] at hlastHi
  exact ⟨hlo, by omega⟩

/-- Charge space for all three disjoint arrays before bounding the leaf count. -/
theorem tableWF_count_of_packed_span {σ : Type} {s : State σ} {T : BitVec 64} {keyLen : Nat}
    (h : TableWF s T) (hkey : (hdr s.memory T 0).toNat = keyLen) (hkeyPos : 0 < keyLen)
    (hspan : ∀ a, TableRegion s.memory T a → a.toNat % 8 = 0 →
      heapBase ≤ a.toNat ∧ a.toNat < scratchEnd) :
    CNT s.memory T ≤ packedCap keyLen := by
  rcases h with ⟨hsep, L, _, hextra⟩
  rcases hsep with ⟨_, hn, ho, hk, hs, hks, _, hnb, hob, hkb, _, _, _, hno, hnk, hok⟩
  let c := CAP s.memory T
  let stride := (hdr s.memory T 8).toNat
  change stride % 8 = 0 at hs
  change (hdr s.memory T 0).toNat ≤ stride at hks
  rw [hkey] at hks
  have hstride : (keyLen + 7) / 8 * 8 ≤ stride := by omega
  have hspos : 8 ≤ stride := by omega
  have hkeyLen : 8 ≤ stride * (c + 1) :=
    Nat.le_trans hspos (Nat.le_mul_of_pos_right stride (by omega))
  have hiAligned : scratchEnd % 8 = 0 := by decide
  have hnFit := array_extent hn (len := 32 * (c + 1)) (by omega)
    (by omega) hiAligned hnb (fun a ha h8 => hspan a (Or.inr (Or.inl ha)) h8)
  have hoFit := array_extent ho (len := 8 * (c + 1)) (by omega)
    (by omega) hiAligned hob (fun a ha h8 => hspan a (Or.inr (Or.inr (Or.inl ha))) h8)
  have hkFit := array_extent hk hkeyLen
    (by rw [Nat.mul_mod, hs]; simp) hiAligned hkb
    (fun a ha h8 => hspan a (Or.inr (Or.inr (Or.inr ha))) h8)
  obtain ⟨hnlo, hnhi⟩ := hnFit
  obtain ⟨holo, hohi⟩ := hoFit
  obtain ⟨hklo, hkhi⟩ := hkFit
  have hbytes : 32 * (c + 1) + 8 * (c + 1) + stride * (c + 1) ≤ scratchEnd - heapBase := by
    unfold Disj at hno hnk hok
    change _ + 32 * (c + 1) ≤ _ ∨ _ + 8 * (c + 1) ≤ _ at hno
    change _ + 32 * (c + 1) ≤ _ ∨ _ + stride * (c + 1) ≤ _ at hnk
    change _ + 8 * (c + 1) ≤ _ ∨ _ + stride * (c + 1) ≤ _ at hok
    rcases hno with hno | hno <;> rcases hnk with hnk | hnk <;> rcases hok with hok | hok <;> omega
  rcases hextra.free with ⟨fl, _, _, _, hcnt⟩
  have hnx := hextra.nx_le
  have hcount : 2 * CNT s.memory T ≤ c + 1 := by change NX s.memory T ≤ c + 1 at hnx; omega
  have hkeys := Nat.mul_le_mul hstride hcount
  have hbudget : 40 * (2 * CNT s.memory T) + ((keyLen + 7) / 8 * 8) * (2 * CNT s.memory T) ≤
      scratchEnd - heapBase := by omega
  unfold packedCap
  apply (Nat.le_div_iff_mul_le (by omega)).2
  calc
    _ = (40 + (keyLen + 7) / 8 * 8) * (2 * CNT s.memory T) := by ac_rfl
    _ ≤ _ := by rw [Nat.add_mul]; exact hbudget

theorem g_table_count_packed_span {σ : Type} {s : State σ} {Γ : Gam} {o : Obj} {keyLen : Nat}
    {H : Hooks σ} (hH : HtabEntries.HtabHooks H) (hG : G guestC H Γ s) (ho : o ∈ Γ)
    (ht : Hooks.hkOf o.ty = .tab) (hkey : htKL o.ty = keyLen) (hkeyPos : 0 < keyLen)
    (hkeyLt : keyLen < 2 ^ 64) :
    CNT s.memory o.base ≤ packedCap keyLen := by
  obtain ⟨p, hp, hord, hL, hfields, htags, hglobs, hw⟩ := hG
  have tab := (hH.get Γ s o ht (hw o ho)).2.2
  have hkl := tab.2.2.2
  unfold Hooks.KLOK at hkl
  rw [hkey] at hkl
  have hlen : (hdr s.memory o.base 0).toNat = keyLen := by
    rw [hkl, BitVec.toNat_ofNat, Nat.mod_eq_of_lt hkeyLt]
  exact tableWF_count_of_packed_span tab.1 hlen hkeyPos (arrIn_live_span hord hL tab.2.1)

#print axioms tableWF_count_of_packed_span
#print axioms g_table_count_packed_span

end InitECandidate.Solver.MemSafe.CsrCost.Span
