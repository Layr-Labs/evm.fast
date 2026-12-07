import InitECandidate.Solver.MemSafe.CsrCost.Span

set_option autoImplicit false

namespace BuilderSharedCapacity

structure ByteRange where
  start : Nat
  bytes : Nat

def ByteRange.stop (r : ByteRange) : Nat := r.start + r.bytes

def Separates (a b : ByteRange) : Prop := a.stop ≤ b.start ∨ b.stop ≤ a.start
private def ByStart (a b : ByteRange) : Bool := decide (a.start ≤ b.start)

private theorem orderedBudget {ranges : List ByteRange} {lo hi : Nat}
    (hOrder : ranges.Pairwise (fun a b => a.stop ≤ b.start))
    (hSpan : ∀ r ∈ ranges, lo ≤ r.start ∧ r.stop ≤ hi) :
    (ranges.map ByteRange.bytes).sum ≤ hi - lo := by
  induction ranges generalizing lo with
  | nil => simp
  | cons range rest ih =>
    rw [List.pairwise_cons] at hOrder
    have hHead := hSpan range (by simp)
    have hRest := ih hOrder.2 (fun r hr => ⟨hOrder.1 r hr, (hSpan r (by simp [hr])).2⟩)
    change lo ≤ range.start ∧ range.start + range.bytes ≤ hi at hHead
    change (rest.map ByteRange.bytes).sum ≤ hi - (range.start + range.bytes) at hRest
    simp only [List.map_cons, List.sum_cons]
    omega

/-- Nonoverlapping positive-width ranges fit in a single span. -/
theorem disjointBudget {ranges : List ByteRange} {lo hi : Nat}
    (hDisj : ranges.Pairwise Separates)
    (hSpan : ∀ r ∈ ranges, 0 < r.bytes ∧ lo ≤ r.start ∧ r.stop ≤ hi) :
    (ranges.map ByteRange.bytes).sum ≤ hi - lo := by
  let sorted := ranges.mergeSort ByStart
  have hPerm : sorted.Perm ranges := List.mergeSort_perm ranges ByStart
  have hSort : sorted.Pairwise (fun a b => a.start ≤ b.start) := by
    have h := List.pairwise_mergeSort (le := ByStart)
      (by
        intro a b c h₁ h₂
        simp only [ByStart, decide_eq_true_eq] at h₁ h₂ ⊢
        exact Nat.le_trans h₁ h₂)
      (fun a b => by simp [ByStart]; omega) ranges
    simpa only [ByStart, decide_eq_true_eq] using h
  have hDisj' := (hPerm.symm.pairwise_iff (fun h : Separates _ _ => h.symm)).mp hDisj
  have hSorted : sorted.Pairwise (fun a b => a.stop ≤ b.start) := by
    apply List.pairwise_iff_forall_sublist.mpr
    intro a b hSub
    have hAB := hSort.forall_sublist hSub
    have hB := (hSpan b (hPerm.mem_iff.mp (hSub.subset (by simp)))).1
    rcases hDisj'.forall_sublist hSub with h | h
    · exact h
    · unfold ByteRange.stop at h
      omega
  have hBudget := orderedBudget hSorted (fun r hr => (hSpan r (hPerm.mem_iff.mp hr)).2)
  exact (hPerm.map ByteRange.bytes).sum_nat ▸ hBudget

/-- The sum of the two leaf footprints is bounded by the one shared span. -/
theorem combinedTableCounts {outer inner : List ByteRange} {accounts slots : Nat}
    (hOuter : outer.Pairwise Separates) (hInner : inner.Pairwise Separates)
    (hCross : ∀ o ∈ outer, ∀ i ∈ inner, Separates o i)
    (hSpan : ∀ r ∈ outer ++ inner, 0 < r.bytes ∧ 2701131776 ≤ r.start ∧ r.stop ≤ 2965299200)
    (hAccounts : 128 * accounts ≤ (outer.map ByteRange.bytes).sum)
    (hSlots : 144 * slots ≤ (inner.map ByteRange.bytes).sum) :
    128 * accounts + 144 * slots ≤ 264167424 := by
  have hBoth := List.pairwise_append.mpr ⟨hOuter, hInner, hCross⟩
  have hBudget := disjointBudget hBoth hSpan
  rw [List.map_append, List.sum_append] at hBudget
  omega

private theorem productAtMostSquare {a b midpoint : Nat}
    (ha : a ≤ midpoint) (hTotal : a + b ≤ 2 * midpoint) :
    a * b ≤ midpoint * midpoint := by
  let gap := midpoint - a
  have hGap : a + gap = midpoint := by dsimp [gap]; omega
  have hb : b ≤ midpoint + gap := by dsimp [gap]; omega
  calc
    a * b ≤ a * (midpoint + gap) := Nat.mul_le_mul_left _ hb
    _ = a * midpoint + a * gap := Nat.mul_add ..
    _ ≤ a * midpoint + midpoint * gap := Nat.add_le_add_left (Nat.mul_le_mul_right gap ha) _
    _ = midpoint * midpoint := by rw [Nat.mul_comm a midpoint, ← Nat.mul_add, hGap]

private theorem productOfSumBound {a b midpoint : Nat} (hTotal : a + b ≤ 2 * midpoint) :
    a * b ≤ midpoint * midpoint := by
  by_cases h : a ≤ midpoint
  · exact productAtMostSquare h hTotal
  · rw [Nat.mul_comm a b]
    exact productAtMostSquare (by omega) (by omega)

/-- Joint allocation caps the product even when several outer rows visit the same inner table. -/
theorem slotVisits {accounts slots : Nat}
    (h : 128 * accounts + 144 * slots ≤ 264167424) :
    accounts * slots ≤ 946511880192 := by
  have hh : 8 * accounts + 9 * slots ≤ 2 * 8255232 := by omega
  have hp := productOfSumBound hh
  have he (a b : Nat) : (8 * a) * (9 * b) = 72 * (a * b) := by
    change (8 * a) * (9 * b) = (8 * 9) * (a * b)
    ac_rfl
  rw [he] at hp
  omega

/-- Charge a uniform slot limit once per outer row using the saved outer count. -/
def innerCap (accounts : Nat) : Nat := (264167424 - 128 * accounts) / 144

theorem fitsInnerCap {accounts slots : Nat}
    (h : 128 * accounts + 144 * slots ≤ 264167424) :
    slots ≤ innerCap accounts := by
  unfold innerCap
  omega

theorem totalSlotVisits {accounts : Nat} (h : accounts ≤ 2063808) :
    accounts * innerCap accounts ≤ 946511880192 := by
  apply slotVisits
  unfold innerCap
  omega

theorem nestedLoopBudget {accounts : Nat} (h : accounts ≤ 2063808) (rowCost slotCost : Nat) :
    accounts * (rowCost + innerCap accounts * slotCost) ≤
      2063808 * rowCost + 946511880192 * slotCost := by
  rw [Nat.mul_add, ← Nat.mul_assoc]
  exact Nat.add_le_add (Nat.mul_le_mul_right rowCost h)
    (Nat.mul_le_mul_right slotCost (totalSlotVisits h))

#print axioms disjointBudget
#print axioms combinedTableCounts
#print axioms slotVisits
#print axioms fitsInnerCap
#print axioms totalSlotVisits
#print axioms nestedLoopBudget
end BuilderSharedCapacity

set_option autoImplicit false

namespace BuilderTableSnapshot
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types InitECandidate.Solver.MemSafe.Hooks
open InitECandidate.Solver.Spec.Inv (Disj TableRegion)

private theorem heapOwnerNoScratch {Γ : Gam} {p : Ptrs} {owner array : Obj}
    (hp : p.Ordered) (hL : Layout guestC p Γ) (ho : owner ∈ Γ) (ha : array ∈ Γ)
    (ht : owner.ty = tHTt20) (haTy : array.ty = tHTAs) (hend : array.hi = owner.lo) :
    False := by
  have hoLive := (hL.1 owner ho).2.2.2.2
  have haLive := (hL.1 array ha).2.2.2.2
  have hoPos := (hL.1 owner ho).2.2.1
  rw [ht, ty_HTt20] at hoLive
  rw [haTy, ty_HTAs] at haLive
  change heapBase ≤ owner.lo ∧ owner.lo + owner.size ≤ p.hp at hoLive
  change p.sp ≤ array.lo ∧ array.lo + array.size ≤ scratchEnd at haLive
  change array.lo + array.size = owner.lo at hend
  unfold Ptrs.Ordered at hp
  omega

/-- An old live heap table's region cannot overlap a different current table's region.
The outer table may have changed its header or grown since the snapshot. Extension preserves the old owners. -/
theorem oldOuterDisjoint {σ : Type} {Γ₀ Γ : Gam} {p₀ : Ptrs} {s₀ s : State σ}
    {outer inner : Obj} {a : BitVec 64}
    (hord : p₀.Ordered) (hL : Layout guestC p₀ Γ₀) (hExt : Ext Γ₀ Γ)
    (ho : outer.ty = tHTt20) (hi : inner.ty = tHTh32)
    (hOld : tabW Γ₀ s₀ outer) (hNow : tabW Γ s inner)
    (haOld : TableRegion s₀.memory outer.base a) (haNow : TableRegion s.memory inner.base a) :
    False := by
  have hoTab : hkOf outer.ty = .tab := by rw [ho]; decide
  have hiTab : hkOf inner.ty = .tab := by rw [hi]; decide
  obtain ⟨outer', ho', hbO, htO, _⟩ := hExt outer hOld.1
  obtain ⟨x, hx, hOwn, _, hxLo, hxHi⟩ := tab_obj hOld hoTab haOld
  obtain ⟨y, hy, hyOwn, _, hyLo, hyHi⟩ := tab_obj hNow hiTab haNow
  obtain ⟨x', hx', hbX, htX, hSize⟩ := hExt x hx
  have hxLo' : x'.lo ≤ a.toNat := by simpa only [Obj.lo, hbX] using hxLo
  have hxHi' : a.toNat < x'.hi := by
    change a.toNat < x.base.toNat + x.size at hxHi
    change a.toNat < x'.base.toNat + x'.size
    rw [hbX]
    omega
  have hxOwn' : Owns outer' x' := by
    rcases hOwn with hBase | hType | ⟨hScratch, hEnd⟩
    · exact Or.inl (hbX.trans (hBase.trans hbO.symm))
    · exact Or.inr (Or.inl (by rw [htX, hbO, hType]))
    · exact False.elim (heapOwnerNoScratch hord hL hOld.1 hx ho hScratch hEnd)
  have he := gam_eq hNow.2.1 hx' hy hxLo' hxHi' hyLo hyHi
  have hoTab' : hkOf outer'.ty = .tab := by rw [htO]; exact hoTab
  have hEq := own_unique hNow.2.1 ho' hNow.1 hoTab' hiTab hx' hxOwn' (by simpa only [he] using hyOwn)
  have htypes : tHTt20 = tHTh32 := ho.symm.trans (htO.symm.trans ((congrArg Obj.ty hEq).trans hi))
  exact (by decide : tHTt20 ≠ tHTh32) htypes

/-- Convert disjoint byte membership into disjoint interval bounds. -/
private theorem disjOfCells {base₁ base₂ : BitVec 64} {bytes₁ bytes₂ : Nat}
    (h₁ : 0 < bytes₁) (h₂ : 0 < bytes₂)
    (h : ∀ a, Spec.Inv.InR a base₁ bytes₁ → Spec.Inv.InR a base₂ bytes₂ → False) :
    Disj base₁.toNat bytes₁ base₂.toNat bytes₂ := by
  unfold Disj
  by_cases hLeft : base₁.toNat + bytes₁ ≤ base₂.toNat
  · exact Or.inl hLeft
  · right
    by_contra hRight
    by_cases hOrder : base₁.toNat ≤ base₂.toNat
    · exact h base₂ (by unfold Spec.Inv.InR; omega) (by unfold Spec.Inv.InR; omega)
    · exact h base₁ (by unfold Spec.Inv.InR; omega) (by unfold Spec.Inv.InR; omega)

theorem oldOuterArrayDisjoint {σ : Type} {Γ₀ Γ : Gam} {p₀ : Ptrs} {s₀ s : State σ}
    {outer inner : Obj} {base₁ base₂ : BitVec 64} {bytes₁ bytes₂ : Nat}
    (hord : p₀.Ordered) (hL : Layout guestC p₀ Γ₀) (hExt : Ext Γ₀ Γ)
    (ho : outer.ty = tHTt20) (hi : inner.ty = tHTh32)
    (hOld : tabW Γ₀ s₀ outer) (hNow : tabW Γ s inner)
    (h₁ : 0 < bytes₁) (h₂ : 0 < bytes₂)
    (hOuter : ∀ a, Spec.Inv.InR a base₁ bytes₁ → TableRegion s₀.memory outer.base a)
    (hInner : ∀ a, Spec.Inv.InR a base₂ bytes₂ → TableRegion s.memory inner.base a) :
    Disj base₁.toNat bytes₁ base₂.toNat bytes₂ :=
  disjOfCells h₁ h₂ (fun a a₁ a₂ => oldOuterDisjoint hord hL hExt ho hi hOld hNow
    (hOuter a a₁) (hInner a a₂))

#print axioms oldOuterDisjoint
#print axioms oldOuterArrayDisjoint
end BuilderTableSnapshot

set_option autoImplicit false

namespace BuilderTableSnapshot
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types InitECandidate.Solver.MemSafe.Hooks
open InitECandidate.Solver.Spec.Inv (CAP CNT NX hdr TableRegion TableWF)
open BuilderSharedCapacity

private structure Segment where
  base : BitVec 64
  bytes : Nat

private def Segment.range (s : Segment) : ByteRange := ⟨s.base.toNat, s.bytes⟩

private def arrays (m : Mem) (T : BitVec 64) : List Segment :=
  [⟨hdr m T 40, 32 * (CAP m T + 1)⟩,
   ⟨hdr m T 48, 8 * (CAP m T + 1)⟩,
   ⟨hdr m T 32, (hdr m T 8).toNat * (CAP m T + 1)⟩]

private theorem inTableRegion {m : Mem} {T a : BitVec 64} {segment : Segment}
    (hSegment : segment ∈ arrays m T) (ha : Spec.Inv.InR a segment.base segment.bytes) :
    TableRegion m T a := by
  simp only [arrays, List.mem_cons, List.not_mem_nil, or_false] at hSegment
  rcases hSegment with rfl | rfl | rfl
  · exact Or.inr (Or.inl ha)
  · exact Or.inr (Or.inr (Or.inl ha))
  · exact Or.inr (Or.inr (Or.inr ha))

private theorem arrayFacts {σ : Type} {s : State σ} {T : BitVec 64} {keyLen : Nat}
    (h : TableWF s T) (hkey : (hdr s.memory T 0).toNat = keyLen) (hkeyPos : 0 < keyLen)
    (hSpan : ∀ a, TableRegion s.memory T a → a.toNat % 8 = 0 → heapBase ≤ a.toNat ∧ a.toNat < scratchEnd) :
    let ranges := (arrays s.memory T).map Segment.range
    ranges.Pairwise Separates ∧
      (∀ r ∈ ranges, 0 < r.bytes ∧ heapBase ≤ r.start ∧ r.stop ≤ scratchEnd) ∧
      40 * (2 * CNT s.memory T) + ((keyLen + 7) / 8 * 8) * (2 * CNT s.memory T) ≤
        (ranges.map ByteRange.bytes).sum := by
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
  have hKeyAlign : (stride * (c + 1)) % 8 = 0 := by rw [Nat.mul_mod, hs]; simp
  have hiAligned : scratchEnd % 8 = 0 := by decide
  have hnFit := CsrCost.Span.array_extent hn (len := 32 * (c + 1)) (by omega) (by omega) hiAligned hnb
    (fun a ha h8 => hSpan a (Or.inr (Or.inl ha)) h8)
  have hoFit := CsrCost.Span.array_extent ho (len := 8 * (c + 1)) (by omega) (by omega) hiAligned hob
    (fun a ha h8 => hSpan a (Or.inr (Or.inr (Or.inl ha))) h8)
  have hkFit := CsrCost.Span.array_extent hk hkeyLen hKeyAlign hiAligned hkb
    (fun a ha h8 => hSpan a (Or.inr (Or.inr (Or.inr ha))) h8)
  refine ⟨?_, ?_, ?_⟩
  · simp only [arrays, List.map_cons, List.map_nil]
    apply List.Pairwise.cons
    · intro other hother
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hother
      rcases hother with rfl | rfl
      · exact hno
      · exact hnk
    · apply List.Pairwise.cons
      · intro other hother
        simp only [List.mem_cons, List.not_mem_nil, or_false] at hother
        subst other
        exact hok
      · exact List.pairwise_singleton _ _
  · intro r hr
    simp only [arrays, List.map_cons, List.map_nil, List.mem_cons, List.not_mem_nil, or_false] at hr
    rcases hr with rfl | rfl | rfl
    · exact ⟨by change 0 < 32 * (c + 1); omega, hnFit⟩
    · exact ⟨by change 0 < 8 * (c + 1); omega, hoFit⟩
    · exact ⟨by change 0 < stride * (c + 1); omega, hkFit⟩
  · rcases hextra.free with ⟨fl, _, _, _, hcnt⟩
    have hnx := hextra.nx_le
    have hc : 2 * CNT s.memory T ≤ c + 1 := by change NX s.memory T ≤ c + 1 at hnx; omega
    have hKeySpace := Nat.mul_le_mul hstride hc
    change _ ≤ 32 * (c + 1) + (8 * (c + 1) + (stride * (c + 1) + 0))
    omega

/-- Old outer entries and current inner slots share the available allocation span. -/
theorem snapshotCountBound {σ : Type} {Γ₀ Γ : Gam} {p₀ p : Ptrs} {s₀ s : State σ} {outer inner : Obj}
    (hord₀ : p₀.Ordered) (hord : p.Ordered)
    (hL₀ : Layout guestC p₀ Γ₀) (hL : Layout guestC p Γ)
    (hExt : Ext Γ₀ Γ) (ho : outer.ty = tHTt20) (hi : inner.ty = tHTh32)
    (hOld : tabW Γ₀ s₀ outer) (hNow : tabW Γ s inner) :
    128 * CNT s₀.memory outer.base + 144 * CNT s.memory inner.base ≤ 264167424 := by
  have hOldOK := hOld.2.2
  have hNowOK := hNow.2.2
  have kOld : (hdr s₀.memory outer.base 0).toNat = 20 := by
    have h := hOldOK.2.2.2
    unfold KLOK at h
    rw [ho] at h
    exact (congrArg BitVec.toNat h).trans (by decide)
  have kNow : (hdr s.memory inner.base 0).toNat = 32 := by
    have h := hNowOK.2.2.2
    unfold KLOK at h
    rw [hi] at h
    exact (congrArg BitVec.toNat h).trans (by decide)
  obtain ⟨posOld, spanOld, lenOld⟩ := arrayFacts hOldOK.1 kOld (by decide)
    (CsrCost.Span.arrIn_live_span hord₀ hL₀ hOldOK.2.1)
  obtain ⟨posNow, spanNow, lenNow⟩ := arrayFacts hNowOK.1 kNow (by decide)
    (CsrCost.Span.arrIn_live_span hord hL hNowOK.2.1)
  refine combinedTableCounts posOld posNow ?_ ?_ ?_ ?_
  · intro o hO i hI
    obtain ⟨oa, hoa, rfl⟩ := List.mem_map.mp hO
    obtain ⟨ia, hia, rfl⟩ := List.mem_map.mp hI
    exact oldOuterArrayDisjoint hord₀ hL₀ hExt ho hi hOld hNow
      (spanOld _ hO).1 (spanNow _ hI).1
      (fun a ha => inTableRegion hoa ha) (fun a ha => inTableRegion hia ha)
  · intro r hr
    rcases List.mem_append.mp hr with ht | ht
    · exact spanOld r ht
    · exact spanNow r ht
  · have h := lenOld
    change 40 * (2 * CNT s₀.memory outer.base) + 24 * (2 * CNT s₀.memory outer.base) ≤ _ at h
    omega
  · have h := lenNow
    change 40 * (2 * CNT s.memory inner.base) + 32 * (2 * CNT s.memory inner.base) ≤ _ at h
    omega

#print axioms snapshotCountBound
end BuilderTableSnapshot
