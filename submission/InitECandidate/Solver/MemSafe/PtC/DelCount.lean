import InitECandidate.Solver.Tight2.Band6AmGm
import InitECandidate.Solver.Improvements.HeapCharge.Journal
import InitECandidate.Solver.DeletionWork.CompactDeletionBody
import InitECandidate.Solver.MemSafe.Ptx.PtT3
import InitECandidate.Solver.MemSafe.Ptx.PtU3

/-!
# The deletion table's count is bounded by the allocatable region

Every 8-aligned cell of the deletion table's `TableRegion` (`tHTs20`) lies in an object of `Γ'`,
hence inside `[heapBase, scratchEnd)` (`264,167,424` bytes). By `Sep` on the four pairwise disjoint
regions (header `88`, nodes `32*(C+1)`, order `8*(C+1)`, keys `S*(C+1)` with `S ≥ 24`) and
`2 * CNT ≤ C + 1`, exclude the live journal as a fifth
disjoint interval. This leaves at most 1,932,735 deletion entries.
-/

set_option autoImplicit false
set_option maxRecDepth 100000

namespace InitECandidate.Solver.MemSafe.PtC
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types InitECandidate.Solver.MemSafe.Ptx

variable {σ : Type}

abbrev delCap : Nat := 1932735

private theorem disj5_le {lo hi a1 l1 a2 l2 a3 l3 a4 l4 j n : Nat}
    (hl1 : 0 < l1) (hl2 : 0 < l2) (hl3 : 0 < l3) (hl4 : 0 < l4) (hn : 0 < n)
    (h1 : lo ≤ a1 ∧ a1 + l1 ≤ hi) (h2 : lo ≤ a2 ∧ a2 + l2 ≤ hi)
    (h3 : lo ≤ a3 ∧ a3 + l3 ≤ hi) (h4 : lo ≤ a4 ∧ a4 + l4 ≤ hi)
    (hj : lo ≤ j ∧ j + n ≤ hi)
    (d12 : Inv.Disj a1 l1 a2 l2) (d13 : Inv.Disj a1 l1 a3 l3) (d14 : Inv.Disj a1 l1 a4 l4)
    (d23 : Inv.Disj a2 l2 a3 l3) (d24 : Inv.Disj a2 l2 a4 l4) (d34 : Inv.Disj a3 l3 a4 l4)
    (d1 : Inv.Disj a1 l1 j n) (d2 : Inv.Disj a2 l2 j n)
    (d3 : Inv.Disj a3 l3 j n) (d4 : Inv.Disj a4 l4 j n) :
    l1 + (l2 + (l3 + l4)) + n ≤ hi - lo := by
  have h := Tight2.disj_list_sum_le (lo := lo) (hi := hi)
    [(a1,l1),(a2,l2),(a3,l3),(a4,l4),(j,n)]
  simp only [List.mem_cons, List.not_mem_nil, or_false, List.pairwise_cons, List.Pairwise.nil,
    and_true, forall_eq_or_imp, forall_eq, List.map_cons, List.map_nil, List.sum_cons,
    List.sum_nil, Nat.add_zero] at h
  simpa only [Nat.add_assoc] using
    h ⟨⟨hl1,h1⟩, ⟨hl2,h2⟩, ⟨hl3,h3⟩, ⟨hl4,h4⟩, ⟨hn,hj⟩⟩
      ⟨⟨d12,d13,d14,d1⟩, ⟨d23,d24,d2⟩, ⟨d34,d3⟩, d4, fun _ h => h.elim⟩

/-- If two aligned intervals overlap, the later start is an aligned cell in both. -/
private theorem excludes_journal {base : BitVec 64} {len : Nat} {J : Obj}
    (hb : base.toNat % 8 = 0) (hj : J.lo % 8 = 0) (hl : 0 < len) (hn : 0 < J.size)
    (hex : ∀ a, Inv.InR a base len → a.toNat % 8 = 0 → a.toNat < J.lo ∨ J.hi ≤ a.toNat) :
    Inv.Disj base.toNat len J.lo J.size := by
  unfold Inv.Disj
  by_cases h : J.lo ≤ base.toNat
  · have := hex base (by unfold Inv.InR; omega) hb
    unfold Obj.hi Obj.lo at *; omega
  · by_cases hsep : base.toNat + len ≤ J.lo
    · exact Or.inl hsep
    unfold Obj.lo at hsep
    have := hex J.base (by unfold Inv.InR; unfold Obj.lo at h; omega) hj
    unfold Obj.hi Obj.lo at *; omega

private theorem interval_in_alloc {base : BitVec 64} {len : Nat}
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
  have hse : scratchEnd % 8 = 0 := by decide
  omega

theorem del_cnt_small {Γ' : Gam} {t : State σ} {D : Obj}
    (hG : G guestC (Hooks.guestHooksR (σ := σ)) Γ' t) (hJrn : Eb.HasJournal Γ') (hD : D ∈ Γ') (hty : D.ty = tHTs20) :
    Inv.CNT t.memory D.base ≤ delCap := by
  obtain ⟨p, -, hord, hL, -⟩ := id hG
  have hT := del_tabOK hG hD hty
  obtain ⟨hwf, harr, -, hkl⟩ := hT
  have hkl0 : (Inv.hdr t.memory D.base 0).toNat = 20 := by
    have hk20 : htKL D.ty = 20 := by rw [hty]; decide
    rw [hkl, hk20]; decide
  have hspan : ∀ a : BitVec 64, Inv.TableRegion t.memory D.base a → a.toNat % 8 = 0 →
      heapBase ≤ a.toNat ∧ a.toNat < scratchEnd := by
    intro a hr ha8
    obtain ⟨x, hx, -, hlo, hhi⟩ := harr a hr ha8
    have hbd := Struct.obj_bounds hord hL hx
    unfold Obj.lo at hlo; unfold Obj.hi at hhi
    exact ⟨le_trans hbd.1 hlo, lt_of_lt_of_le hhi hbd.2.1⟩
  rcases hwf with ⟨hsep, _, hshape, hextra⟩
  rcases hsep with ⟨ht, hn, ho, hk, hs, hks, htb, hnb, hob, hkb, htn, hto, htk, hno, hnk, hok⟩
  set c := Inv.CAP t.memory D.base
  set S := (Inv.hdr t.memory D.base 8).toNat
  have hS24 : 24 ≤ S := by omega
  have hT_in := interval_in_alloc ht (by omega) (by omega) htb
    (fun a hr ha => hspan a (Or.inl hr) ha)
  have hN_in := interval_in_alloc hn (by omega) (by omega) hnb
    (fun a hr ha => hspan a (Or.inr (Or.inl hr)) ha)
  have hO_in := interval_in_alloc ho (by omega) (by omega) hob
    (fun a hr ha => hspan a (Or.inr (Or.inr (Or.inl hr))) ha)
  have hS8 : 8 ≤ S := by omega
  have hK_in := interval_in_alloc hk
    (Nat.dvd_iff_mod_eq_zero.mp (Nat.dvd_mul_right_of_dvd (Nat.dvd_iff_mod_eq_zero.mpr hs) _))
    (Nat.le_trans hS8 (Nat.le_mul_of_pos_right S (Nat.succ_pos c))) hkb
    (fun a hr ha => hspan a (Or.inr (Or.inr (Or.inr hr))) ha)
  obtain ⟨J, hJ, hJt, hJs⟩ := hJrn
  have hJa : J.lo % 8 = 0 := (hL.1 J hJ).1
  have hJb : heapBase ≤ J.lo ∧ J.lo + J.size ≤ scratchEnd :=
    ⟨(Struct.obj_bounds hord hL hJ).1, (Struct.obj_bounds hord hL hJ).2.1⟩
  have hex : ∀ a, Inv.TableRegion t.memory D.base a → a.toNat % 8 = 0 →
      a.toNat < J.lo ∨ J.hi ≤ a.toNat := by
    intro a hr ha
    obtain ⟨x,hx,hown,hlo,hhi⟩ := harr a hr ha
    have hne : x ≠ J := by
      intro he
      subst x
      rcases hown with hb | ht' | ht'
      · have hDJ : D ≠ J := fun e => by subst D; rw [hJt] at hty; contradiction
        have hd := MemSafe.layout_disj hL hD hJ hDJ
        have hdpos := (hL.1 D hD).2.2.1
        unfold Obj.hi Obj.lo at hd; rw [hb] at hd; omega
      · have hmin := tOwn_ge D.base
        have : tJOURNAL < ownBase := by decide
        omega
      · exact (by decide : tJOURNAL ≠ tHTAs) (hJt.symm.trans ht'.1)
    have hd := MemSafe.layout_disj hL hx hJ hne
    omega
  have hsum := disj5_le (by omega) (by omega) (by omega)
    (Nat.mul_pos (by omega) (Nat.succ_pos c)) (by omega)
    hT_in hN_in hO_in hK_in hJb htn hto htk hno hnk hok
    (excludes_journal ht hJa (by omega) (by omega) (fun a hr => hex a (Or.inl hr)))
    (excludes_journal hn hJa (by omega) (by omega) (fun a hr => hex a (Or.inr (Or.inl hr))))
    (excludes_journal ho hJa (by omega) (by omega) (fun a hr => hex a (Or.inr (Or.inr (Or.inl hr)))))
    (excludes_journal hk hJa (Nat.mul_pos (by omega) (Nat.succ_pos c)) (by omega)
      (fun a hr => hex a (Or.inr (Or.inr (Or.inr hr)))))
  have hnx := hextra.nx_le
  rcases hextra.free with ⟨fl, -, -, -, hcnt⟩
  have h2cnt : 2 * Inv.CNT t.memory D.base ≤ c + 1 := by omega
  have hmul1 : 64 * (2 * Inv.CNT t.memory D.base) ≤ 64 * (c + 1) :=
    Nat.mul_le_mul_left _ h2cnt
  have hmul2 : 64 * (c + 1) ≤ (40 + S) * (c + 1) :=
    Nat.mul_le_mul_right _ (by omega)
  have hexp : 32 * (c + 1) + 8 * (c + 1) + S * (c + 1) = (40 + S) * (c + 1) := by
    rw [← Nat.add_mul, ← Nat.add_mul]
  have hsum' : 88 + (32 * (c + 1) + 8 * (c + 1) + S * (c + 1)) + J.size ≤ scratchEnd - heapBase := by
    simpa [Nat.add_assoc] using hsum
  rw [hexp] at hsum'
  have hspan_val : scratchEnd - heapBase = 264167424 := by decide
  unfold delCap
  omega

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
