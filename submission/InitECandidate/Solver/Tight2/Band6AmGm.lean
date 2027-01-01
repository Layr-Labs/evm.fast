import InitECandidate.Solver.Tight2.Band6ListFast
import InitECandidate.Solver.Improvements.BuilderHeapCountFast
import InitECandidate.Solver.Copy.Tiny

/-!
# Cut 6B-1: Disjoint-Heap AM-GM Bound for `update_builder_from_tx` (`Band6AmGm.lean`)

In `ubLoop2` of `update_builder_from_tx`, these heap objects coexist in `Γ` with
19 different non-null global buffer types. The latter reserve at least 12,096 bytes.
- The account-write table (`tHTh20`) and journal together have footprint `≥ 88 + 128 * W`.
- `outer` (`O : tHTt20`): owned heap objects of total size `≥ 88 + 128 * X` (`OwnedFootprint tHTt20 OW (88 + 128 * X)`),
- `inner` (`I : tHTh32`): owned heap objects of total size `≥ 88 + 144 * Y` (`OwnedFootprint tHTh32 CIN (88 + 144 * Y)`),
- `l`'s backing array (`A : tLSTAb` for `L : tLSTc`): size `≥ 40 * lN(L)`.

Because `OwnedFootprint` is a pure `Gam`-only predicate, it is preserved unconditionally by `Ext Γ Γ'`
across EVERY call in `ubLoop2` (`htab_item`, `idx_start_storage`, `u256_eq`, `add_storage_write`,
`remove_storage_write`). Combining all disjoint heap objects in `[heapBase, heapEnd)` (`251,658,240` bytes):
  `12096 + 264 + 128 * (W + X) + 144 * Y + 40 * lN(L) ≤ 251,658,240`.

For a fixed per-iteration price C, combine C and the list length before applying AM-GM.
With H = 251658240 - 12096 - 264, the three terms 128(W+X), 144Y and 40(C + lN(L)) sum to at most
H + 40C. This bounds both parts of the cost at one common maximum.
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight2
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv
open InitECandidate.Solver.MemSafe hiding Mem rd InR ModifiesOnly
open InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Hooks
open InitECandidate.Solver.MemSafe.HtabEntries
open InitECandidate.Solver.MemSafe.Bal
open InitECandidate.Solver.Band6.KeepStCnt
open InitECandidate.Solver.Band6
open InitECandidate.Solver.HpAm

variable {σ : Type}

/-! ## 1. Disjoint interval list sum and AM-GM arithmetic inequalities -/

private theorem list_exists_min_fst :
    ∀ (ls : List (Nat × Nat)), ls ≠ [] →
      ∃ (m : Nat × Nat) (rest : List (Nat × Nat)),
        m ∈ ls ∧ (∀ p ∈ rest, p ∈ ls) ∧
        (ls.map Prod.snd).sum = m.2 + (rest.map Prod.snd).sum ∧
        rest.length + 1 = ls.length ∧
        (∀ p ∈ ls, m.1 ≤ p.1) ∧
        (ls.Pairwise (fun p q => Inv.Disj p.1 p.2 q.1 q.2) →
          (∀ p ∈ rest, Inv.Disj m.1 m.2 p.1 p.2) ∧
          rest.Pairwise (fun p q => Inv.Disj p.1 p.2 q.1 q.2))
  | [], h => absurd rfl h
  | [x], _ => ⟨x, [], by simp, by simp, by simp, by simp, by simp, fun _ => ⟨by simp, .nil⟩⟩
  | x :: y :: xs, _ => by
    obtain ⟨m, rest, hm, hsub, hsum, hlen, hle, hpw⟩ := list_exists_min_fst (y :: xs) (by simp)
    by_cases hxm : x.1 ≤ m.1
    · refine ⟨x, y :: xs, by simp, fun p hp => List.mem_cons_of_mem _ hp, by simp, by simp, ?_, ?_⟩
      · intro p hp
        rcases List.mem_cons.mp hp with rfl | hp'
        · exact le_rfl
        · exact le_trans hxm (hle p hp')
      · intro hP
        cases hP with
        | cons h1 h2 => exact ⟨h1, h2⟩
    · refine ⟨m, x :: rest, List.mem_cons_of_mem _ hm, ?_, ?_, ?_, ?_, ?_⟩
      · intro p hp
        rcases List.mem_cons.mp hp with rfl | hp'
        · exact List.mem_cons_self ..
        · exact List.mem_cons_of_mem _ (hsub p hp')
      · simp only [List.map_cons, List.sum_cons] at hsum ⊢; omega
      · simp only [List.length_cons] at hlen ⊢; omega
      · intro p hp
        rcases List.mem_cons.mp hp with rfl | hp'
        · omega
        · exact hle p hp'
      · intro hP
        cases hP with
        | cons hx hys =>
          obtain ⟨hmr, hpr⟩ := hpw hys
          refine ⟨?_, List.pairwise_cons.mpr ⟨fun p hp => hx p (hsub p hp), hpr⟩⟩
          intro p hp
          rcases List.mem_cons.mp hp with rfl | hp'
          · exact (hx m hm).symm
          · exact hmr p hp'

private theorem disj_list_sum_le_aux :
    ∀ (n : Nat) {lo hi : Nat} (ls : List (Nat × Nat)),
      ls.length = n →
      (∀ p ∈ ls, 0 < p.2 ∧ lo ≤ p.1 ∧ p.1 + p.2 ≤ hi) →
      ls.Pairwise (fun p q => Inv.Disj p.1 p.2 q.1 q.2) →
      (ls.map Prod.snd).sum ≤ hi - lo
  | 0, _, _, ls, hlen, _, _ => by
      cases ls with
      | nil => simp
      | cons _ _ => simp at hlen
  | n + 1, lo, hi, ls, hlen, hbnd, hpw => by
      have hne : ls ≠ [] := fun h => by subst h; simp at hlen
      obtain ⟨m, rest, hm, hsub, hsum, hrl, hle, hdisj⟩ := list_exists_min_fst ls hne
      obtain ⟨hmd, hpr⟩ := hdisj hpw
      have hm_b := hbnd m hm
      have hrest_b : ∀ p ∈ rest, 0 < p.2 ∧ m.1 + m.2 ≤ p.1 ∧ p.1 + p.2 ≤ hi := by
        intro p hp
        have hpb := hbnd p (hsub p hp)
        have hmp := hle p (hsub p hp)
        have hd := hmd p hp
        unfold Inv.Disj at hd
        refine ⟨hpb.1, ?_, hpb.2.2⟩
        rcases hd with h | h <;> omega
      have hih := disj_list_sum_le_aux n (lo := m.1 + m.2) (hi := hi) rest (by omega) hrest_b hpr
      rw [hsum]; omega

theorem disj_list_sum_le {lo hi : Nat} (ls : List (Nat × Nat))
    (hbnd : ∀ p ∈ ls, 0 < p.2 ∧ lo ≤ p.1 ∧ p.1 + p.2 ≤ hi)
    (hpw : ls.Pairwise (fun p q => Inv.Disj p.1 p.2 q.1 q.2)) :
    (ls.map Prod.snd).sum ≤ hi - lo :=
  disj_list_sum_le_aux ls.length ls rfl hbnd hpw

/-- Elementary quadratic AM-GM in `Nat`: `4 * a * b ≤ (a + b) ^ 2`. -/
theorem amgm_quad_le (a b : Nat) : 4 * a * b ≤ (a + b) * (a + b) := by
  have h : (a : Int) * a - 2 * a * b + b * b = (a - b) * (a - b) := by ring
  have hnn : (0 : Int) ≤ ((a : Int) - b) * ((a : Int) - b) := mul_self_nonneg _
  zify; linarith

/-- Elementary cubic AM-GM in `Nat`: `27 * a * b * b ≤ 4 * (a + b) ^ 3`. -/
theorem amgm_cubic_le (a b : Nat) :
    27 * a * b * b ≤ 4 * (a + b) * (a + b) * (a + b) := by
  have hid : (4 : Int) * (a + b) * (a + b) * (a + b) - 27 * a * b * b =
      (a + 4 * b) * (2 * a - b) * (2 * a - b) := by ring
  have h1 : (0 : Int) ≤ (a : Int) + 4 * b := by positivity
  have h2 : (0 : Int) ≤ (2 * (a : Int) - b) * (2 * (a : Int) - b) := mul_self_nonneg _
  have h3 : (0 : Int) ≤ ((a : Int) + 4 * b) * ((2 * (a : Int) - b) * (2 * (a : Int) - b)) :=
    mul_nonneg h1 h2
  zify; linarith

abbrev H_amgm : Nat := heapSpanBytes - 12096 - 176
abbrev tripleBudget : Nat := heapSpanBytes - 12096 - 264
abbrev lst40CapXY (X Y : Nat) : Nat := (tripleBudget - 128 * X - 144 * Y) / 40

theorem lst40CapXY_le (X Y : Nat) : lst40CapXY X Y ≤ lst40MaxN := by
  unfold lst40CapXY tripleBudget lst40MaxN
  exact Nat.div_le_div_right (by omega)

/-- Shift the heap budget by the fixed cost expressed in units of 40-byte records.
This makes the inner count and the entire per-record cost share a single bound. -/
abbrev jointBudget (C_base : Nat) : Nat := tripleBudget + 40 * C_base

abbrev bIterX (C_base X : Nat) : Nat :=
  2 + (jointBudget C_base - 128 * X) * (jointBudget C_base - 128 * X) / (4 * 144 * 40)

abbrev bL2NAmGm (C_base : Nat) : Nat :=
  3 * BuilderHeapCountFast.cap20 +
  jointBudget C_base * jointBudget C_base * jointBudget C_base / (27 * 128 * 144 * 40)

theorem amgm_inner_le (C_base X Y : Nat) (hXY : 128 * X + 144 * Y ≤ tripleBudget) :
    2 + Y * (C_base + lst40CapXY X Y) ≤ bIterX C_base X := by
  have hsum : 144 * Y + 40 * (C_base + lst40CapXY X Y) ≤ jointBudget C_base - 128 * X := by
    unfold jointBudget lst40CapXY
    omega
  unfold bIterX
  refine Nat.add_le_add_left ((Nat.le_div_iff_mul_le (by omega)).mpr ?_) _
  have hmul : Y * (C_base + lst40CapXY X Y) * (4 * 144 * 40) =
      4 * (144 * Y) * (40 * (C_base + lst40CapXY X Y)) := by ring
  rw [hmul]
  exact le_trans (amgm_quad_le _ _) (Nat.mul_le_mul hsum hsum)

theorem amgm_outer_le (C_base X : Nat) (hXcap : X ≤ BuilderHeapCountFast.cap20)
    (hX : 128 * X ≤ jointBudget C_base) :
    X * (bIterX C_base X + 1) ≤ bL2NAmGm C_base := by
  set W := jointBudget C_base
  set R := W - 128 * X
  have hsum : 128 * X + R = W := by omega
  have hcub : X * ((R * R) / (4 * 144 * 40)) ≤ (W * W * W) / (27 * 128 * 144 * 40) := by
    refine (Nat.le_div_iff_mul_le (by omega)).mpr ?_
    have hdiv : (4 * 144 * 40) * ((R * R) / (4 * 144 * 40)) ≤ R * R := Nat.mul_div_le _ _
    have hmul : 4 * (X * ((R * R) / (4 * 144 * 40)) * (27 * 128 * 144 * 40)) =
        27 * (128 * X) * ((4 * 144 * 40) * ((R * R) / (4 * 144 * 40))) := by ring
    have hle1 : 27 * (128 * X) * ((4 * 144 * 40) * ((R * R) / (4 * 144 * 40))) ≤
        27 * (128 * X) * (R * R) := Nat.mul_le_mul_left _ hdiv
    have hle2 : 27 * (128 * X) * (R * R) = 27 * (128 * X) * R * R := by ring
    have hc := amgm_cubic_le (128 * X) R
    rw [hsum] at hc
    have hle3 : 4 * W * W * W = 4 * (W * W * W) := by ring
    omega
  have hexp : X * (bIterX C_base X + 1) =
      3 * X + X * ((R * R) / (4 * 144 * 40)) := by
    unfold bIterX; ring
  rw [hexp]
  exact Nat.add_le_add (Nat.mul_le_mul_left 3 hXcap) hcub

/-! ## 2. Pure `Gam`-monotonic `OwnedFootprint` & simultaneous heap disjointness -/

/-- `Γ` contains objects with distinct bases belonging to table `base` (either header `th` at `base`,
or owned array `tOwn base`) whose sizes sum to at least `B`. Purely `Gam`-only and monotonic under `Ext`. -/
def OwnedFootprint (th : Nat) (base : BitVec 64) (B : Nat) (Γ : Gam) : Prop :=
  ∃ xs : List Obj, xs.Pairwise (fun a b => a.base ≠ b.base) ∧
    (∀ x ∈ xs, x ∈ Γ ∧ ((x.base = base ∧ x.ty = th) ∨ x.ty = tOwn base)) ∧
    B ≤ (xs.map Obj.size).sum

theorem ownedFootprint_ext {th : Nat} {base : BitVec 64} {B : Nat} {Γ Γ' : Gam}
    (hx : Ext Γ Γ') (h : OwnedFootprint th base B Γ) : OwnedFootprint th base B Γ' := by
  obtain ⟨xs, hpw, hmem, hsum⟩ := h
  suffices ∀ (ys : List Obj), ys.Pairwise (fun a b => a.base ≠ b.base) →
      (∀ x ∈ ys, x ∈ Γ ∧ ((x.base = base ∧ x.ty = th) ∨ x.ty = tOwn base)) →
      ∃ zs : List Obj, zs.Pairwise (fun a b => a.base ≠ b.base) ∧
        (∀ z ∈ zs, z ∈ Γ' ∧ ((z.base = base ∧ z.ty = th) ∨ z.ty = tOwn base)) ∧
        (ys.map Obj.size).sum ≤ (zs.map Obj.size).sum ∧
        ∀ z ∈ zs, ∃ y ∈ ys, z.base = y.base by
    obtain ⟨zs, hpw', hmem', hsum', -⟩ := this xs hpw hmem
    exact ⟨zs, hpw', hmem', le_trans hsum hsum'⟩
  intro ys
  induction ys with
  | nil => intro _ _; exact ⟨[], .nil, by simp, le_rfl, by simp⟩
  | cons y ys ih =>
    intro hpw hmem
    rw [List.pairwise_cons] at hpw
    have hy := hmem y (List.mem_cons_self ..)
    obtain ⟨y', hy', hy'b, hy't, hy'sz⟩ := hx y hy.1
    obtain ⟨zs, hzpw, hzmem, hzsum, hzb⟩ := ih hpw.2 (fun x hx => hmem x (List.mem_cons_of_mem _ hx))
    refine ⟨y' :: zs, List.pairwise_cons.mpr ⟨fun z hz => ?_, hzpw⟩, ?_, ?_, ?_⟩
    · obtain ⟨w, hw, hwb⟩ := hzb z hz
      rw [hy'b, hwb]; exact hpw.1 w hw
    · intro z hz
      rcases List.mem_cons.mp hz with rfl | hz'
      · exact ⟨hy', hy.2.imp (fun ⟨hb, ht⟩ => ⟨hy'b.trans hb, hy't.trans ht⟩) (fun ht => hy't.trans ht)⟩
      · exact hzmem z hz'
    · simp only [List.map_cons, List.sum_cons]; omega
    · intro z hz
      rcases List.mem_cons.mp hz with rfl | hz'
      · exact ⟨y, List.mem_cons_self .., hy'b⟩
      · obtain ⟨w, hw, hwb⟩ := hzb z hz'
        exact ⟨w, List.mem_cons_of_mem _ hw, hwb⟩

private def dedupBase : List Obj → List Obj
  | [] => []
  | x :: xs => if xs.any (fun y => y.base == x.base) then dedupBase xs else x :: dedupBase xs

private theorem dedupBase_sub : ∀ (xs : List Obj) {x : Obj}, x ∈ dedupBase xs → x ∈ xs
  | [], _, h => by simp [dedupBase] at h
  | y :: ys, x, h => by
    simp only [dedupBase] at h
    split at h
    · exact List.mem_cons_of_mem _ (dedupBase_sub ys h)
    · rcases List.mem_cons.mp h with rfl | h'
      · exact List.mem_cons_self ..
      · exact List.mem_cons_of_mem _ (dedupBase_sub ys h')

private theorem dedupBase_mem_base : ∀ (xs : List Obj) {x : Obj}, x ∈ xs → ∃ z ∈ dedupBase xs, z.base = x.base
  | [], _, h => by cases h
  | y :: ys, x, h => by
    simp only [dedupBase]
    rcases List.mem_cons.mp h with rfl | h'
    · split
      · rename_i hany
        obtain ⟨w, hw, hwb⟩ := List.any_eq_true.mp hany
        obtain ⟨z, hz, hzb⟩ := dedupBase_mem_base ys hw
        exact ⟨z, hz, hzb.trans (beq_iff_eq.mp hwb)⟩
      · exact ⟨x, List.mem_cons_self .., rfl⟩
    · split
      · exact dedupBase_mem_base ys h'
      · obtain ⟨z, hz, hzb⟩ := dedupBase_mem_base ys h'
        exact ⟨z, List.mem_cons_of_mem _ hz, hzb⟩

private theorem dedupBase_pairwise : ∀ (xs : List Obj), (dedupBase xs).Pairwise (fun a b => a.base ≠ b.base)
  | [] => .nil
  | y :: ys => by
    simp only [dedupBase]
    split
    · exact dedupBase_pairwise ys
    · rename_i hno
      refine List.pairwise_cons.mpr ⟨fun z hz => ?_, dedupBase_pairwise ys⟩
      have hzy : z ∈ ys := dedupBase_sub ys hz
      intro heq
      have : ys.any (fun w => w.base == y.base) = true :=
        List.any_eq_true.mpr ⟨z, hzy, beq_iff_eq.mpr heq.symm⟩
      exact hno this

private theorem interval_in_heap' {base : BitVec 64} {len : Nat}
    (halign : base.toNat % 8 = 0) (hlen8 : len % 8 = 0) (hlen_pos : 8 ≤ len)
    (hbound : base.toNat + len ≤ 2 ^ 64)
    (hspan : ∀ a : BitVec 64, Inv.InR a base len → a.toNat % 8 = 0 →
      MemSafe.heapBase ≤ a.toNat ∧ a.toNat < MemSafe.heapEnd) :
    MemSafe.heapBase ≤ base.toNat ∧ base.toNat + len ≤ MemSafe.heapEnd := by
  have hlo : MemSafe.heapBase ≤ base.toNat := (hspan base (by unfold Inv.InR; omega) halign).1
  let b : BitVec 64 := BitVec.ofNat 64 (base.toNat + len - 8)
  have hb : b.toNat = base.toNat + len - 8 := by simp only [b, BitVec.toNat_ofNat]; omega
  have hba : b.toNat % 8 = 0 := by rw [hb]; omega
  have hbr : Inv.InR b base len := by unfold Inv.InR; rw [hb]; omega
  have hhi := (hspan b hbr hba).2
  rw [hb] at hhi
  have hhe : MemSafe.heapEnd % 8 = 0 := by decide
  omega

private theorem table_four_intervals {Γ : Gam} {s : State σ} {o : Obj} {minStride : Nat}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s) (ho : o ∈ Γ)
    (hkind : hkOf o.ty = .tab) (hreg : (guestC.ty o.ty).region = .heap)
    (hms : 8 ≤ minStride) (hkl_min : minStride ≤ (Inv.hdr s.memory o.base 8).toNat) :
    ∃ ls : List (Nat × Nat),
      (∀ p ∈ ls, 0 < p.2 ∧ p.1 % 8 = 0 ∧ p.2 % 8 = 0 ∧
        MemSafe.heapBase ≤ p.1 ∧ p.1 + p.2 ≤ MemSafe.heapEnd ∧
        ∀ m : Nat, p.1 ≤ m → m < p.1 + p.2 → m % 8 = 0 →
          ∃ x ∈ Γ, (x = o ∨ x.ty = tOwn o.base) ∧ x.lo ≤ m ∧ m < x.hi) ∧
      ls.Pairwise (fun p q => Inv.Disj p.1 p.2 q.1 q.2) ∧
      88 + (40 + minStride) * (2 * Inv.CNT s.memory o.base) ≤ (ls.map Prod.snd).sum := by
  obtain ⟨p, hp, hord, hL, -, -, -, hw⟩ := id hG
  have htabW := (htabHooks_guestR (σ := σ)).get Γ s o hkind (hw o ho)
  have hgam := htabW.2.1
  have htab := htabW.2.2
  have hspan := BuilderHeapCountFast.arrIn_heap_span hord hL ho hgam hreg htab.2.1
  rcases htab.1 with ⟨hsep, L, hshape, hextra⟩
  rcases hsep with ⟨ht, hn, ho_al, hk, hs, hkl, htb, hnb, hob, hkb, htn, hto, htk, hno, hnk, hok⟩
  set c := Inv.CAP s.memory o.base
  set S := (Inv.hdr s.memory o.base 8).toNat
  have hS8 : 8 ≤ S := by omega
  have hS_len8 : (S * (c + 1)) % 8 = 0 :=
    Nat.dvd_iff_mod_eq_zero.mp (Nat.dvd_mul_right_of_dvd (Nat.dvd_iff_mod_eq_zero.mpr hs) _)
  have hS_pos : 8 ≤ S * (c + 1) := Nat.le_trans hS8 (Nat.le_mul_of_pos_right S (Nat.succ_pos c))
  have hT := interval_in_heap' ht (by omega) (by omega) htb (fun a hr ha => hspan a (Or.inl hr) ha)
  have hN := interval_in_heap' hn (by omega) (by omega) hnb (fun a hr ha => hspan a (Or.inr (Or.inl hr)) ha)
  have hO := interval_in_heap' ho_al (by omega) (by omega) hob (fun a hr ha => hspan a (Or.inr (Or.inr (Or.inl hr))) ha)
  have hK := interval_in_heap' hk hS_len8 hS_pos hkb (fun a hr ha => hspan a (Or.inr (Or.inr (Or.inr hr))) ha)
  have hcover : ∀ {base : BitVec 64} {len : Nat},
      base.toNat + len ≤ MemSafe.heapEnd →
      (∀ a : BitVec 64, Inv.InR a base len → Inv.TableRegion s.memory o.base a) →
      ∀ m : Nat, base.toNat ≤ m → m < base.toNat + len → m % 8 = 0 →
        ∃ x ∈ Γ, (x = o ∨ x.ty = tOwn o.base) ∧ x.lo ≤ m ∧ m < x.hi := by
    intro base len hbe hregR m hm1 hm2 hm8
    have hhe64 : MemSafe.heapEnd < 2 ^ 64 := by decide
    let a : BitVec 64 := BitVec.ofNat 64 m
    have ha_nat : a.toNat = m := by simp only [a, BitVec.toNat_ofNat]; exact Nat.mod_eq_of_lt (by omega)
    have hr : Inv.InR a base len := by unfold Inv.InR; rw [ha_nat]; omega
    obtain ⟨x, hx, hown, hlo, hhi⟩ := htab.2.1 a (hregR a hr) (by rw [ha_nat]; exact hm8)
    rw [ha_nat] at hlo hhi
    refine ⟨x, hx, ?_, hlo, hhi⟩
    rcases hown with hbase | hty | ⟨hty, hxh⟩
    · left
      by_contra hne
      have hdisj := hgam.2 x hx o ho hne
      have hxlo : x.base.toNat = o.base.toNat := congrArg BitVec.toNat hbase
      have hxpos := (hL.1 x hx).2.2.1
      have hopos := (hL.1 o ho).2.2.1
      unfold Obj.hi Obj.lo at hdisj
      omega
    · right; exact hty
    · exfalso
      have hsr : (guestC.ty tHTAs).region = .scratch := by decide
      have hxlive := (hL.1 x hx).2.2.2.2
      rw [hty, hsr] at hxlive
      have holive := (hL.1 o ho).2.2.2.2
      rw [hreg] at holive
      unfold Region.Live at hxlive holive
      unfold Ptrs.Ordered at hord
      unfold Obj.hi at hxh; unfold Obj.lo at hxh hxlive holive
      have hxpos := (hL.1 x hx).2.2.1
      have hopos := (hL.1 o ho).2.2.1
      omega
  refine ⟨[(o.base.toNat, 88),
           ((Inv.hdr s.memory o.base 40).toNat, 32 * (c + 1)),
           ((Inv.hdr s.memory o.base 48).toNat, 8 * (c + 1)),
           ((Inv.hdr s.memory o.base 32).toNat, S * (c + 1))], ?_, ?_, ?_⟩
  · intro q hq
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hq
    rcases hq with rfl | rfl | rfl | rfl
    · exact ⟨by omega, ht, by omega, hT.1, hT.2, hcover hT.2 (fun _ hr => Or.inl hr)⟩
    · exact ⟨by omega, hn, by omega, hN.1, hN.2, hcover hN.2 (fun _ hr => Or.inr (Or.inl hr))⟩
    · exact ⟨by omega, ho_al, by omega, hO.1, hO.2, hcover hO.2 (fun _ hr => Or.inr (Or.inr (Or.inl hr)))⟩
    · exact ⟨by omega, hk, hS_len8, hK.1, hK.2, hcover hK.2 (fun _ hr => Or.inr (Or.inr (Or.inr hr)))⟩
  · simp only [List.pairwise_cons, List.mem_cons, List.not_mem_nil, or_false, List.Pairwise.nil, and_true]
    exact ⟨fun q hq => by rcases hq with rfl | rfl | rfl; exact htn; exact hto; exact htk,
           fun q hq => by rcases hq with rfl | rfl; exact hno; exact hnk,
           fun q hq => by subst hq; exact hok,
           fun _ hq => False.elim hq⟩
  · simp only [List.map_cons, List.map_nil, List.sum_cons, List.sum_nil, Nat.add_zero]
    have hnx := hextra.nx_le
    rcases hextra.free with ⟨fl, -, -, -, hcnt⟩
    have h2cnt : 2 * Inv.CNT s.memory o.base ≤ c + 1 := by omega
    have hmul1 : (40 + minStride) * (2 * Inv.CNT s.memory o.base) ≤ (40 + minStride) * (c + 1) :=
      Nat.mul_le_mul_left _ h2cnt
    have hmul2 : (40 + minStride) * (c + 1) ≤ (40 + S) * (c + 1) :=
      Nat.mul_le_mul_right _ (by omega)
    have hexp : 32 * (c + 1) + 8 * (c + 1) + S * (c + 1) = (40 + S) * (c + 1) := by
      rw [← Nat.add_mul, ← Nat.add_mul]
    omega

private def slotsOf (lo len : Nat) : Finset Nat := Finset.Ico (lo / 8) ((lo + len) / 8)

private theorem mem_slotsOf {lo len k : Nat} (hlo : lo % 8 = 0) (hlen : len % 8 = 0) :
    k ∈ slotsOf lo len ↔ lo ≤ 8 * k ∧ 8 * k < lo + len := by
  unfold slotsOf
  rw [Finset.mem_Ico]
  omega

private theorem card_slotsOf {lo len : Nat} (hlo : lo % 8 = 0) (hlen : len % 8 = 0) :
    8 * (slotsOf lo len).card = len := by
  unfold slotsOf
  rw [Nat.card_Ico]
  omega

private def unionSlots (ls : List (Nat × Nat)) : Finset Nat :=
  ls.foldr (fun p acc => slotsOf p.1 p.2 ∪ acc) ∅

private theorem mem_unionSlots {ls : List (Nat × Nat)} {k : Nat} :
    k ∈ unionSlots ls ↔ ∃ p ∈ ls, k ∈ slotsOf p.1 p.2 := by
  induction ls with
  | nil => simp [unionSlots]
  | cons p ps ih =>
    simp only [unionSlots, List.foldr_cons, Finset.mem_union, List.mem_cons, exists_eq_or_imp]
    exact or_congr_right ih

private theorem card_unionSlots_disj :
    ∀ (ls : List (Nat × Nat)),
      (∀ p ∈ ls, p.1 % 8 = 0 ∧ p.2 % 8 = 0) →
      ls.Pairwise (fun p q => Inv.Disj p.1 p.2 q.1 q.2) →
      8 * (unionSlots ls).card = (ls.map Prod.snd).sum
  | [], _, _ => by simp [unionSlots]
  | p :: ps, hal, hpw => by
    rw [List.pairwise_cons] at hpw
    have hp := hal p (List.mem_cons_self ..)
    have hps := fun q hq => hal q (List.mem_cons_of_mem _ hq)
    have hdisj : Disjoint (slotsOf p.1 p.2) (unionSlots ps) := by
      rw [Finset.disjoint_left]
      intro k hkp hkps
      obtain ⟨q, hq, hkq⟩ := mem_unionSlots.mp hkps
      have hqal := hps q hq
      have h1 := (mem_slotsOf hp.1 hp.2).mp hkp
      have h2 := (mem_slotsOf hqal.1 hqal.2).mp hkq
      have hd := hpw.1 q hq
      unfold Inv.Disj at hd
      rcases hd with h | h <;> omega
    change 8 * (slotsOf p.1 p.2 ∪ unionSlots ps).card = p.2 + (ps.map Prod.snd).sum
    rw [Finset.card_union_of_disjoint hdisj, Nat.mul_add, card_slotsOf hp.1 hp.2,
      card_unionSlots_disj ps hps hpw.2]

private theorem card_unionSlots_le :
    ∀ (ls : List (Nat × Nat)),
      (∀ p ∈ ls, p.1 % 8 = 0 ∧ p.2 % 8 = 0) →
      8 * (unionSlots ls).card ≤ (ls.map Prod.snd).sum
  | [], _ => by simp [unionSlots]
  | p :: ps, hal => by
    have hp := hal p (List.mem_cons_self ..)
    have hps := fun q hq => hal q (List.mem_cons_of_mem _ hq)
    simp only [unionSlots, List.foldr_cons, List.map_cons, List.sum_cons]
    have h1 := Finset.card_union_le (slotsOf p.1 p.2) (unionSlots ps)
    have ih := card_unionSlots_le ps hps
    have hcard := card_slotsOf hp.1 hp.2
    unfold unionSlots at ih h1
    omega

/-- Any heap table `o ∈ Γ` witnesses `OwnedFootprint o.ty o.base (88 + (40 + minStride) * (2 * CNT)) Γ`. -/
theorem ownedFootprint_of_G {Γ : Gam} {s : State σ} {o : Obj} {minStride : Nat}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s) (ho : o ∈ Γ)
    (hkind : hkOf o.ty = .tab) (hreg : (guestC.ty o.ty).region = .heap)
    (hms : 8 ≤ minStride) (hkl_min : minStride ≤ (Inv.hdr s.memory o.base 8).toNat) :
    OwnedFootprint o.ty o.base (88 + (40 + minStride) * (2 * Inv.CNT s.memory o.base)) Γ := by
  obtain ⟨ls, hls_b, hls_pw, hls_sum⟩ := table_four_intervals hG ho hkind hreg hms hkl_min
  obtain ⟨p, -, hord, hLay, -⟩ := id hG
  have hgam : GamOK Γ := gamOK_of_layout hLay
  let filt := Γ.filter (fun x => decide ((x.base = o.base ∧ x.ty = o.ty) ∨ x.ty = tOwn o.base))
  let xs := dedupBase filt
  have hxs_mem : ∀ x ∈ xs, x ∈ Γ ∧ ((x.base = o.base ∧ x.ty = o.ty) ∨ x.ty = tOwn o.base) := by
    intro x hx
    have hf := List.mem_filter.mp (dedupBase_sub filt hx)
    exact ⟨hf.1, of_decide_eq_true hf.2⟩
  refine ⟨xs, dedupBase_pairwise filt, hxs_mem, ?_⟩
  let xsI := xs.map (fun x => (x.lo, x.size))
  have hxsI_al : ∀ q ∈ xsI, q.1 % 8 = 0 ∧ q.2 % 8 = 0 := by
    intro q hq
    obtain ⟨x, hx, rfl⟩ := List.mem_map.mp hq
    have hxl := hLay.1 x (hxs_mem x hx).1
    exact ⟨hxl.1, hxl.2.1⟩
  have hsub : unionSlots ls ⊆ unionSlots xsI := by
    intro k hk
    obtain ⟨q, hq, hkq⟩ := mem_unionSlots.mp hk
    have hqb := hls_b q hq
    have hkm := (mem_slotsOf hqb.2.1 hqb.2.2.1).mp hkq
    obtain ⟨x, hxΓ, hxown, hxlo, hxhi⟩ := hqb.2.2.2.2.2 (8 * k) hkm.1 hkm.2 (by omega)
    have hxf : x ∈ filt := by
      refine List.mem_filter.mpr ⟨hxΓ, decide_eq_true ?_⟩
      rcases hxown with rfl | ht
      · exact Or.inl ⟨rfl, rfl⟩
      · exact Or.inr ht
    obtain ⟨z, hz, hzb⟩ := dedupBase_mem_base filt hxf
    have hzΓ := (hxs_mem z hz).1
    have hzx : z = x := by
      by_contra hne
      have hd := hgam.2 z hzΓ x hxΓ hne
      have hzpos := (hLay.1 z hzΓ).2.2.1
      have hxpos := (hLay.1 x hxΓ).2.2.1
      have hloeq : z.base.toNat = x.base.toNat := congrArg BitVec.toNat hzb
      unfold Obj.hi Obj.lo at hd
      omega
    subst hzx
    refine mem_unionSlots.mpr ⟨(z.lo, z.size), List.mem_map_of_mem (f := fun x : Obj => (x.lo, x.size)) hz, ?_⟩
    have hzl := hLay.1 z hzΓ
    refine (mem_slotsOf hzl.1 hzl.2.1).mpr ⟨hxlo, ?_⟩
    unfold Obj.hi at hxhi; exact hxhi
  have hcard_le := Finset.card_le_card hsub
  have hls_card := card_unionSlots_disj ls (fun q hq => ⟨(hls_b q hq).2.1, (hls_b q hq).2.2.1⟩) hls_pw
  have hxs_card := card_unionSlots_le xsI hxsI_al
  have hmap : (xsI.map Prod.snd).sum = (xs.map Obj.size).sum := by
    simp [xsI, List.map_map, Function.comp_def]
  omega

theorem ownedFootprint_20 {Γ : Gam} {s : State σ} {O : Obj}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s) (hO : O ∈ Γ) (hOt : O.ty = tHTt20) :
    OwnedFootprint tHTt20 O.base (88 + 128 * Inv.CNT s.memory O.base) Γ := by
  obtain ⟨-, -, -, -, -, -, -, hw⟩ := id hG
  have hko : hkOf O.ty = .tab := by rw [hOt]; decide
  have hreg : (guestC.ty O.ty).region = .heap := by rw [hOt]; decide
  have htab := ((htabHooks_guestR (σ := σ)).get Γ s O hko (hw O hO)).2.2
  have hkl0 : (Inv.hdr s.memory O.base 0).toNat = 20 := by
    rw [htab.2.2.2, hOt]; decide
  have hs := htab.1.1.2.2.2.2.1
  have hle := htab.1.1.2.2.2.2.2.1
  have hS24 : 24 ≤ (Inv.hdr s.memory O.base 8).toNat := by omega
  have hfp := ownedFootprint_of_G hG hO hko hreg (by omega) hS24
  rw [hOt] at hfp
  simpa [show (40 + 24) * (2 * Inv.CNT s.memory O.base) = 128 * Inv.CNT s.memory O.base by omega] using hfp

theorem ownedFootprint_32 {Γ : Gam} {s : State σ} {I : Obj}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s) (hI : I ∈ Γ) (hIt : I.ty = tHTh32) :
    OwnedFootprint tHTh32 I.base (88 + 144 * Inv.CNT s.memory I.base) Γ := by
  obtain ⟨-, -, -, -, -, -, -, hw⟩ := id hG
  have hko : hkOf I.ty = .tab := by rw [hIt]; decide
  have hreg : (guestC.ty I.ty).region = .heap := by rw [hIt]; decide
  have htab := ((htabHooks_guestR (σ := σ)).get Γ s I hko (hw I hI)).2.2
  have hkl0 : (Inv.hdr s.memory I.base 0).toNat = 32 := by
    rw [htab.2.2.2, hIt]; decide
  have hle := htab.1.1.2.2.2.2.2.1
  have hS32 : 32 ≤ (Inv.hdr s.memory I.base 8).toNat := by omega
  have hfp := ownedFootprint_of_G hG hI hko hreg (by omega) hS32
  rw [hIt] at hfp
  simpa [show (40 + 32) * (2 * Inv.CNT s.memory I.base) = 144 * Inv.CNT s.memory I.base by omega] using hfp

/-- Combined pure-`Gam` footprint predicate for `(OW, CIN, X, Y)` in `ubLoop2`. -/
def HasFP (OW CIN : BitVec 64) (X Y : Nat) (Γ : Gam) : Prop :=
  (∃ O ∈ Γ, O.base = OW ∧ O.ty = tHTt20) ∧
  (∃ I ∈ Γ, I.base = CIN ∧ I.ty = tHTh32) ∧
  OwnedFootprint tHTt20 OW (88 + 128 * X) Γ ∧
  OwnedFootprint tHTh32 CIN (88 + 144 * Y) Γ

theorem hasFP_ext {OW CIN : BitVec 64} {X Y : Nat} {Γ Γ' : Gam}
    (hx : Ext Γ Γ') (h : HasFP OW CIN X Y Γ) : HasFP OW CIN X Y Γ' := by
  obtain ⟨⟨O, hO, hOb, hOt⟩, ⟨I, hI, hIb, hIt⟩, hFO, hFI⟩ := h
  obtain ⟨O', hO', hO'b, hO't, -⟩ := hx O hO
  obtain ⟨I', hI', hI'b, hI't, -⟩ := hx I hI
  exact ⟨⟨O', hO', hO'b.trans hOb, hO't.trans hOt⟩,
         ⟨I', hI', hI'b.trans hIb, hI't.trans hIt⟩,
         ownedFootprint_ext hx hFO, ownedFootprint_ext hx hFI⟩

private theorem obj_heap_bnd {p : Ptrs} {Γ : Gam} {x : Obj}
    (hord : p.Ordered) (hLay : Layout guestC p Γ) (hx : x ∈ Γ)
    (hreg : (guestC.ty x.ty).region = .heap) :
    0 < x.size ∧ MemSafe.heapBase ≤ x.lo ∧ x.lo + x.size ≤ MemSafe.heapEnd := by
  have hxl := hLay.1 x hx
  have hlive := hxl.2.2.2.2
  rw [hreg] at hlive
  simp only [Region.Live] at hlive
  unfold Ptrs.Ordered at hord
  exact ⟨hxl.2.2.1, hlive.1, by omega⟩

private theorem disj_of_ne_objs {p : Ptrs} {Γ : Gam} {a b : Obj}
    (hLay : Layout guestC p Γ) (ha : a ∈ Γ) (hb : b ∈ Γ) (hne : a ≠ b) :
    Inv.Disj a.lo a.size b.lo b.size := by
  have hgam := gamOK_of_layout hLay
  have hd := hgam.2 a ha b hb hne
  unfold Inv.Disj; unfold Obj.hi at hd; exact hd

private theorem objs_disj_sum_le {p : Ptrs} {Γ : Gam} (hord : p.Ordered) (hLay : Layout guestC p Γ)
    (objs : List Obj) (hmem : ∀ x ∈ objs, x ∈ Γ ∧ (guestC.ty x.ty).region = .heap)
    (hpw : objs.Pairwise (fun a b => a ≠ b)) :
    (objs.map Obj.size).sum ≤ heapSpanBytes := by
  let ls := objs.map (fun x => (x.lo, x.size))
  have hbnd : ∀ q ∈ ls, 0 < q.2 ∧ MemSafe.heapBase ≤ q.1 ∧ q.1 + q.2 ≤ MemSafe.heapEnd := by
    intro q hq
    obtain ⟨x, hx, rfl⟩ := List.mem_map.mp hq
    exact obj_heap_bnd hord hLay (hmem x hx).1 (hmem x hx).2
  have hpw' : ls.Pairwise (fun a b => Inv.Disj a.1 a.2 b.1 b.2) := by
    clear hbnd
    induction objs with
    | nil => exact .nil
    | cons x xs ih =>
      rw [List.pairwise_cons] at hpw
      simp only [ls, List.map_cons, List.pairwise_cons]
      refine ⟨fun q hq => ?_, ih (fun y hy => hmem y (List.mem_cons_of_mem _ hy)) hpw.2⟩
      obtain ⟨y, hy, rfl⟩ := List.mem_map.mp hq
      exact disj_of_ne_objs hLay (hmem x (List.mem_cons_self ..)).1 (hmem y (List.mem_cons_of_mem _ hy)).1 (hpw.1 y hy)
  have htot := disj_list_sum_le ls hbnd hpw'
  have hsum : (ls.map Prod.snd).sum = (objs.map Obj.size).sum := by
    simp [ls, List.map_map, Function.comp_def]
  rw [hsum] at htot
  exact htot

/-- One nonnullable global per buffer type. Two names with the same type could
refer to one object, so each type is charged exactly once. -/
private def buffers : List (MlS × Nat) :=
  [(nm "b2_iv", tB64), (nm "b2_sigma", tB80), (nm "b2_v", tB128),
   (nm "beacon_roots_address", tB24), (nm "bls_c", tB7136), (nm "bls_discount", tB2048),
   (nm "bn_expw", tB352), (nm "bn_gamma", tB384), (nm "empty_code_hash", tB32),
   (nm "evm_empty", tB8), (nm "keccak_pad", tB136), (nm "keccak_rc", tB192),
   (nm "keccak_st", tB200), (nm "mpt_hash_scratch", tB40), (nm "mpt_key_scratch", tB16),
   (nm "pre_hdr_buf", tB96), (nm "precompile_addrs", tB360), (nm "rmd_tab", tB160),
   (nm "u256_ws", tB640)]

private def bufferTys := buffers.map Prod.snd

private theorem buffer_objects {Γ : Gam} {p : Ptrs} {s : State σ}
    (hL : Layout guestC p Γ) (hg : Globs guestC Γ s) (ls : List (MlS × Nat))
    (hnd : (ls.map Prod.snd).Nodup)
    (hok : ∀ a ∈ ls, guestC.GT.lookup a.1 = some (.ptr a.2) ∧ (guestC.ty a.2).region = .heap) :
    ∃ xs : List Obj, xs.Pairwise (fun x y => x ≠ y) ∧
      (∀ x ∈ xs, x ∈ Γ ∧ (guestC.ty x.ty).region = .heap ∧ x.ty ∈ ls.map Prod.snd) ∧
      (ls.map (fun a => (guestC.ty a.2).minSz)).sum ≤ (xs.map Obj.size).sum := by
  induction ls with
  | nil => exact ⟨[], .nil, by simp, le_rfl⟩
  | cons a ls ih =>
    rw [List.map_cons, List.nodup_cons] at hnd
    obtain ⟨ht,hr⟩ := hok a (List.mem_cons_self ..)
    obtain ⟨v, -, o, ho, -, hot⟩ := hg a.1 _ ht
    obtain ⟨xs,hp,hm,hs⟩ := ih hnd.2 (fun b hb => hok b (List.mem_cons_of_mem _ hb))
    refine ⟨o :: xs, List.pairwise_cons.mpr ⟨?_,hp⟩, ?_, ?_⟩
    · intro x hx he
      have hx' := (hm x hx).2.2
      rw [← he, hot] at hx'
      exact hnd.1 hx'
    · intro x hx
      rw [List.map_cons]
      rcases List.mem_cons.mp hx with rfl | h
      · exact ⟨ho, by rw [hot]; exact hr, by rw [hot]; exact List.mem_cons_self ..⟩
      · exact ⟨(hm x h).1, (hm x h).2.1, List.mem_cons_of_mem _ (hm x h).2.2⟩
    · have hsz := (hL.1 o ho).2.2.2.1
      rw [hot] at hsz
      simp only [List.map_cons, List.sum_cons]
      exact Nat.add_le_add hsz hs

private theorem room_after_buffers {p : Ptrs} {Γ : Gam} {s : State σ}
    (hord : p.Ordered) (hL : Layout guestC p Γ) (hg : Globs guestC Γ s)
    (xs : List Obj) (hm : ∀ x ∈ xs, x ∈ Γ ∧ (guestC.ty x.ty).region = .heap ∧ x.ty ∉ bufferTys)
    (hp : xs.Pairwise (fun a b => a ≠ b)) :
    (xs.map Obj.size).sum + 12096 ≤ heapSpanBytes := by
  obtain ⟨ys,hq,hn,ht⟩ := buffer_objects hL hg buffers (by decide +kernel) (by decide +kernel)
  have hmin : (buffers.map (fun a => (guestC.ty a.2).minSz)).sum = 12096 := by decide +kernel
  rw [hmin] at ht
  have hpw : (xs ++ ys).Pairwise (fun a b => a ≠ b) := by
    refine List.pairwise_append.mpr ⟨hp, hq, ?_⟩
    intro x hx y hy he
    subst y
    exact (hm x hx).2.2 (hn x hy).2.2
  have hmem : ∀ x ∈ xs ++ ys, x ∈ Γ ∧ (guestC.ty x.ty).region = .heap := by
    intro x hx
    rcases List.mem_append.mp hx with h | h
    · exact ⟨(hm x h).1, (hm x h).2.1⟩
    · exact ⟨(hn x h).1, (hn x h).2.1⟩
  have htot := objs_disj_sum_le hord hL (xs ++ ys) hmem hpw
  rw [List.map_append, List.sum_append] at htot
  omega

private theorem own_not_reserved (w : BitVec 64) : tOwn w ∉ bufferTys := by
  intro h
  have hlt : ∀ t ∈ bufferTys, t < ownBase := by decide
  exact Nat.not_le_of_lt (hlt _ h) (tOwn_ge w)

private theorem cross_ne_20_32 {OW CIN : BitVec 64} (hne_base : OW ≠ CIN) {x y : Obj}
    (hx : (x.base = OW ∧ x.ty = tHTt20) ∨ x.ty = tOwn OW)
    (hy : (y.base = CIN ∧ y.ty = tHTh32) ∨ y.ty = tOwn CIN) : x ≠ y := by
  rintro rfl
  rcases hx with ⟨-, hxt⟩ | hxt <;> rcases hy with ⟨-, hyt⟩ | hyt
  · rw [hxt] at hyt; exact absurd hyt (by decide)
  · have hge := tOwn_ge CIN; have hlt : tHTt20 < ownBase := by decide
    rw [hxt] at hyt; omega
  · have hge := tOwn_ge OW; have hlt : tHTh32 < ownBase := by decide
    rw [hyt] at hxt; omega
  · rw [hxt] at hyt
    exact hne_base (tOwn_inj hyt)

private theorem base_ne_20_32 {p : Ptrs} {Γ : Gam} {O I : Obj}
    (hLay : Layout guestC p Γ) (hO : O ∈ Γ) (hOt : O.ty = tHTt20)
    (hI : I ∈ Γ) (hIt : I.ty = tHTh32) : O.base ≠ I.base := by
  have hne : O ≠ I := by rintro rfl; rw [hOt] at hIt; exact absurd hIt (by decide)
  have hd := (gamOK_of_layout hLay).2 O hO I hI hne
  have hOpos := (hLay.1 O hO).2.2.1
  have hIpos := (hLay.1 I hI).2.2.1
  intro heq
  have hlo : O.lo = I.lo := congrArg BitVec.toNat heq
  unfold Obj.hi Obj.lo at hd hlo; omega

theorem footprint_disj_20_32 {OW CIN : BitVec 64} {X Y : Nat} {Γ : Gam} {s : State σ}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s) (hFP : HasFP OW CIN X Y Γ) :
    128 * X + 144 * Y ≤ H_amgm := by
  obtain ⟨p, -, hord, hLay, -, -, hg, -⟩ := id hG
  obtain ⟨⟨O, hO, hOb, hOt⟩, ⟨I, hI, hIb, hIt⟩, ⟨xsO, hpwO, hmemO, hsumO⟩, ⟨xsI, hpwI, hmemI, hsumI⟩⟩ := hFP
  have hne_base : OW ≠ CIN := by rw [← hOb, ← hIb]; exact base_ne_20_32 hLay hO hOt hI hIt
  have hpw : (xsO ++ xsI).Pairwise (fun a b => a ≠ b) :=
    List.pairwise_append.mpr
      ⟨hpwO.imp (fun h he => h (congrArg Obj.base he)),
       hpwI.imp (fun h he => h (congrArg Obj.base he)),
       fun x hx y hy => cross_ne_20_32 hne_base (hmemO x hx).2 (hmemI y hy).2⟩
  have hmem : ∀ x ∈ xsO ++ xsI, x ∈ Γ ∧ (guestC.ty x.ty).region = .heap ∧ x.ty ∉ bufferTys := by
    intro x hx
    rcases List.mem_append.mp hx with h | h
    · refine ⟨(hmemO x h).1, ?_⟩
      rcases (hmemO x h).2 with ⟨-, ht⟩ | ht
      · rw [ht]; decide
      · rw [ht]; exact ⟨own_region (tOwn_ge OW), own_not_reserved _⟩
    · refine ⟨(hmemI x h).1, ?_⟩
      rcases (hmemI x h).2 with ⟨-, ht⟩ | ht
      · rw [ht]; decide
      · rw [ht]; exact ⟨own_region (tOwn_ge CIN), own_not_reserved _⟩
  have htot := room_after_buffers hord hLay hg (xsO ++ xsI) hmem hpw
  simp only [List.map_append, List.sum_append] at htot
  unfold H_amgm; omega

theorem ownedFootprint_account {Γ : Gam} {s : State σ} {O : Obj}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s) (hO : O ∈ Γ) (hOt : O.ty = tHTh20) :
    OwnedFootprint tHTh20 O.base (88 + 128 * Inv.CNT s.memory O.base) Γ := by
  obtain ⟨-, -, -, -, -, -, -, hw⟩ := id hG
  have hko : hkOf O.ty = .tab := by rw [hOt]; decide
  have hreg : (guestC.ty O.ty).region = .heap := by rw [hOt]; decide
  have htab := ((htabHooks_guestR (σ := σ)).get Γ s O hko (hw O hO)).2.2
  have hkl0 : (Inv.hdr s.memory O.base 0).toNat = 20 := by
    rw [htab.2.2.2, hOt]; decide
  have hs := htab.1.1.2.2.2.2.1
  have hle := htab.1.1.2.2.2.2.2.1
  have hS24 : 24 ≤ (Inv.hdr s.memory O.base 8).toNat := by omega
  have hfp := ownedFootprint_of_G hG hO hko hreg (by omega) hS24
  rw [hOt] at hfp
  simpa [show (40 + 24) * (2 * Inv.CNT s.memory O.base) = 128 * Inv.CNT s.memory O.base by omega] using hfp

/-- W counts 128-byte units. The first loop accounts for W-R units,
and a live journal may occupy the other R. -/
def AccountFP (W : Nat) (Γ : Gam) : Prop :=
  ∃ A ∈ Γ, A.ty = tHTh20 ∧ ∃ R ≤ W, (R = 0 ∨ ∃ j ∈ Γ, j.ty = tJOURNAL ∧ 128 * R ≤ j.size) ∧
    OwnedFootprint tHTh20 A.base (88 + 128 * (W - R)) Γ

theorem accountFP_ext {W : Nat} {Γ Γ' : Gam} (hx : Ext Γ Γ') (h : AccountFP W Γ) :
    AccountFP W Γ' := by
  obtain ⟨A, ha, ht, R, hR, hj, hp⟩ := h
  obtain ⟨B, hb, hbase, hty, -⟩ := hx A ha
  refine ⟨B, hb, hty.trans ht, R, hR, ?_, by rw [hbase]; exact ownedFootprint_ext hx hp⟩
  rcases hj with h | ⟨j,hj,hjt,hjs⟩
  · exact Or.inl h
  · obtain ⟨k,hk,_,hkt,hks⟩ := hx j hj
    exact Or.inr ⟨k,hk,hkt.trans hjt,le_trans hjs hks⟩

/-- Both 20-byte-key tables require 128 bytes per entry.
N is the first loop's account count plus the second loop's outer count. -/
def DualFP (OW : BitVec 64) (N : Nat) (Γ : Gam) : Prop :=
  ∃ W X, N = W + X ∧ AccountFP W Γ ∧ OwnedFootprint tHTt20 OW (88 + 128 * X) Γ

theorem dualFP_ext {OW : BitVec 64} {N : Nat} {Γ Γ' : Gam}
    (hx : Ext Γ Γ') (h : DualFP OW N Γ) : DualFP OW N Γ' := by
  obtain ⟨W,X,rfl,hA,hO⟩ := h
  exact ⟨W, X, rfl, accountFP_ext hx hA, ownedFootprint_ext hx hO⟩

def HasTripleFP (OW CIN : BitVec 64) (X Y : Nat) (Γ : Gam) : Prop :=
  (∃ O ∈ Γ, O.base = OW ∧ O.ty = tHTt20) ∧
  (∃ I ∈ Γ, I.base = CIN ∧ I.ty = tHTh32) ∧
  DualFP OW X Γ ∧
  OwnedFootprint tHTh32 CIN (88 + 144 * Y) Γ

theorem hasTripleFP_ext {OW CIN : BitVec 64} {X Y : Nat} {Γ Γ' : Gam}
    (hx : Ext Γ Γ') (h : HasTripleFP OW CIN X Y Γ) : HasTripleFP OW CIN X Y Γ' := by
  obtain ⟨⟨O, hO, hOb, hOt⟩, ⟨I, hI, hIb, hIt⟩, hFO, hFI⟩ := h
  obtain ⟨O', hO', hO'b, hO't, -⟩ := hx O hO
  obtain ⟨I', hI', hI'b, hI't, -⟩ := hx I hI
  exact ⟨⟨O', hO', hO'b.trans hOb, hO't.trans hOt⟩,
         ⟨I', hI', hI'b.trans hIb, hI't.trans hIt⟩,
         dualFP_ext hx hFO, ownedFootprint_ext hx hFI⟩

private def Packed (Γ : Gam) (th : Nat) (x : Obj) : Prop :=
  x ∈ Γ ∧ ∃ T ∈ Γ, T.ty = th ∧ ((x.base = T.base ∧ x.ty = th) ∨ x.ty = tOwn T.base)

private theorem packed_disj {p : Ptrs} {Γ : Gam} {s t : Nat} {x y : Obj}
    (hL : Layout guestC p Γ) (hs : s < ownBase) (ht : t < ownBase) (hne : s ≠ t)
    (hx : Packed Γ s x) (hy : Packed Γ t y) : x ≠ y := by
  rintro rfl
  obtain ⟨-, A, ha, hta, hu⟩ := hx
  obtain ⟨-, B, hb, htb, hv⟩ := hy
  rcases hu with ⟨-, hu⟩ | hu <;> rcases hv with ⟨-, hv⟩ | hv
  · exact hne (hu.symm.trans hv)
  · have := tOwn_ge B.base; omega
  · have := tOwn_ge A.base; omega
  · have hbase := tOwn_inj (hu.symm.trans hv)
    have hAB : A ≠ B := fun e => hne (hta.symm.trans ((congrArg Obj.ty e).trans htb))
    have hd := (gamOK_of_layout hL).2 A ha B hb hAB
    have hA := (hL.1 A ha).2.2.1
    have hB := (hL.1 B hb).2.2.1
    have hlo : A.lo = B.lo := congrArg BitVec.toNat hbase
    unfold Obj.hi Obj.lo at hd hlo
    omega

private theorem packed_facts {Γ : Gam} {th : Nat} {x : Obj}
    (ht : (guestC.ty th).region = .heap) (hne : th ≠ tLSTAb ∧ th ∉ bufferTys) (hx : Packed Γ th x) :
    x ∈ Γ ∧ (guestC.ty x.ty).region = .heap ∧ x.ty ≠ tLSTAb ∧ x.ty ∉ bufferTys := by
  obtain ⟨hx, T, -, -, ⟨-, h⟩ | h⟩ := hx
  · rw [h]; exact ⟨hx,ht,hne⟩
  · rw [h]
    have ha := tOwn_ge T.base
    have hb : tLSTAb < ownBase := by decide
    exact ⟨hx, own_region ha, by omega, own_not_reserved _⟩

private theorem pack_table {Γ : Gam} {T : Obj} {th B : Nat}
    (hT : T ∈ Γ) (ht : T.ty = th) (hf : OwnedFootprint th T.base B Γ) :
    ∃ xs : List Obj, xs.Pairwise (fun x y => x ≠ y) ∧
      (∀ x ∈ xs, Packed Γ th x) ∧ B ≤ (xs.map Obj.size).sum := by
  obtain ⟨xs,hp,hm,hs⟩ := hf
  exact ⟨xs, hp.imp (fun h e => h (congrArg Obj.base e)),
    fun x h => ⟨(hm x h).1, T, hT, ht, (hm x h).2⟩, hs⟩

private def InDual (Γ : Gam) (x : Obj) : Prop :=
  Packed Γ tHTh20 x ∨ Packed Γ tHTt20 x ∨ Packed Γ tJOURNAL x

private theorem dual_pack {p : Ptrs} {OW : BitVec 64} {N : Nat} {Γ : Gam}
    (hL : Layout guestC p Γ) (hO : FL2 OW Γ) (hF : DualFP OW N Γ) :
    ∃ xs : List Obj, xs.Pairwise (fun x y => x ≠ y) ∧
      (∀ x ∈ xs, InDual Γ x) ∧
      176 + 128 * N ≤ (xs.map Obj.size).sum := by
  obtain ⟨O, ho, hob, hot⟩ := hO
  obtain ⟨W,X,rfl,⟨A,ha,hat,R,hR,hj,hA⟩,hf⟩ := hF
  rw [← hob] at hf
  obtain ⟨xs,hp,hm,hs⟩ := pack_table ha hat hA
  obtain ⟨ys,hq,hn,ht⟩ := pack_table ho hot hf
  have hpw : (xs ++ ys).Pairwise (fun x y => x ≠ y) := by
    refine List.pairwise_append.mpr ⟨hp,hq,?_⟩
    intro x hx y hy
    exact packed_disj hL (by decide) (by decide) (by decide) (hm x hx) (hn y hy)
  have hmem : ∀ x ∈ xs ++ ys, InDual Γ x := by
    intro x hx
    exact (List.mem_append.mp hx).imp (hm x) (fun h => Or.inl (hn x h))
  rcases hj with rfl | ⟨j,hj,hjt,hjs⟩
  · refine ⟨xs ++ ys, hpw, hmem, ?_⟩
    simp only [List.map_append, List.sum_append]; omega
  · have hJ : Packed Γ tJOURNAL j := ⟨hj,j,hj,hjt,Or.inl ⟨rfl,hjt⟩⟩
    refine ⟨j :: (xs ++ ys), List.pairwise_cons.mpr ⟨?_,hpw⟩, ?_, ?_⟩
    · intro x hx
      rcases List.mem_append.mp hx with h | h
      · exact packed_disj hL (by decide) (by decide) (by decide) hJ (hm x h)
      · exact packed_disj hL (by decide) (by decide) (by decide) hJ (hn x h)
    · intro x hx
      rcases List.mem_cons.mp hx with rfl | h
      · exact Or.inr (Or.inr hJ)
      · exact hmem x h
    · simp only [List.map_cons, List.sum_cons, List.map_append, List.sum_append]; omega

private theorem dual_facts {Γ : Gam} {x : Obj}
    (hx : InDual Γ x) :
    x ∈ Γ ∧ (guestC.ty x.ty).region = .heap ∧ x.ty ≠ tLSTAb ∧ x.ty ∉ bufferTys := by
  rcases hx with h | h | h
  · exact packed_facts (by decide) (by decide) h
  · exact packed_facts (by decide) (by decide) h
  · exact packed_facts (by decide) (by decide) h

theorem dual_count {OW : BitVec 64} {N : Nat} {Γ : Gam} {s : State σ}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s) (hO : FL2 OW Γ) (hF : DualFP OW N Γ) :
    N ≤ BuilderHeapCountFast.cap20 := by
  obtain ⟨p, -, hord, hL, -, -, hg, -⟩ := id hG
  obtain ⟨xs,hp,hm,hs⟩ := dual_pack hL hO hF
  have htot := objs_disj_sum_le hord hL xs (fun x h =>
    ⟨(dual_facts (hm x h)).1, (dual_facts (hm x h)).2.1⟩) hp
  unfold heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at htot
  unfold BuilderHeapCountFast.cap20
  omega

private theorem triple_pack {p : Ptrs} {OW CIN : BitVec 64} {X Y : Nat} {Γ : Gam}
    (hL : Layout guestC p Γ) (hF : HasTripleFP OW CIN X Y Γ) :
    ∃ xs : List Obj, xs.Pairwise (fun x y => x ≠ y) ∧
      (∀ x ∈ xs, x ∈ Γ ∧ (guestC.ty x.ty).region = .heap ∧ x.ty ≠ tLSTAb ∧ x.ty ∉ bufferTys) ∧
      264 + 128 * X + 144 * Y ≤ (xs.map Obj.size).sum := by
  obtain ⟨ho,⟨I,hi,hib,hit⟩,hf,hI⟩ := hF
  rw [← hib] at hI
  obtain ⟨xs,hp,hm,hs⟩ := dual_pack hL ho hf
  obtain ⟨ys,hq,hn,ht⟩ := pack_table hi hit hI
  refine ⟨xs ++ ys, List.pairwise_append.mpr ⟨hp,hq,?_⟩, ?_, ?_⟩
  · intro x hx y hy
    rcases hm x hx with h | h | h
    · exact packed_disj hL (by decide) (by decide) (by decide) h (hn y hy)
    · exact packed_disj hL (by decide) (by decide) (by decide) h (hn y hy)
    · exact packed_disj hL (by decide) (by decide) (by decide) h (hn y hy)
  · intro x hx
    rcases List.mem_append.mp hx with h | h
    · exact dual_facts (hm x h)
    · exact packed_facts (by decide) (by decide) (hn x h)
  · simp only [List.map_append, List.sum_append]; omega

theorem triple_disj {OW CIN : BitVec 64} {X Y : Nat} {Γ : Gam} {s : State σ}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s) (hFP : HasTripleFP OW CIN X Y Γ) :
    128 * X + 144 * Y ≤ tripleBudget := by
  obtain ⟨p, -, hord, hL, -, -, hg, -⟩ := id hG
  obtain ⟨xs,hp,hm,hs⟩ := triple_pack hL hFP
  have htot := room_after_buffers hord hL hg xs (fun x h => ⟨(hm x h).1, (hm x h).2.1, (hm x h).2.2.2⟩) hp
  unfold tripleBudget; omega

theorem footprint_disj_20_32_lst {OW CIN : BitVec 64} {X Y : Nat} {Γ : Gam} {L : Obj} {s : State σ}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s) (hFP : HasTripleFP OW CIN X Y Γ)
    (hL : L ∈ Γ) (hLt : L.ty = tLSTc) :
    12096 + 264 + 128 * X + 144 * Y + 40 * (lN s.memory L).toNat ≤ heapSpanBytes := by
  obtain ⟨p, -, hord, hLay, -, -, hg, hW⟩ := id hG
  have hLt' : L.ty ∈ lstTys := by rw [hLt]; decide
  have hlw : lstW Γ s L := lstHooks_guestR.get Γ s L hLt' (hW L hL)
  obtain ⟨-, -, -, hNleC, _, A, hA, -, hAt, hAsz⟩ := hlw
  have hAt' : A.ty = tLSTAb := lstAb_of_larr (L := L) (by rw [hLt]; decide) hAt
  have hE40 : lstE L.ty = 40 := by rw [hLt]; decide
  rw [hE40] at hAsz
  have hA40 : 40 * (lN s.memory L).toNat ≤ A.size := by
    have := Nat.mul_le_mul_left 40 hNleC; omega
  obtain ⟨xs,hp,hm,hs⟩ := triple_pack hLay hFP
  have hpw : (A :: xs).Pairwise (fun x y => x ≠ y) := by
    refine List.pairwise_cons.mpr ⟨?_,hp⟩
    intro y hy he
    exact (hm y hy).2.2.1 ((congrArg Obj.ty he.symm).trans hAt')
  have hmem : ∀ x ∈ A :: xs, x ∈ Γ ∧ (guestC.ty x.ty).region = .heap ∧ x.ty ∉ bufferTys := by
    intro x hx
    rcases List.mem_cons.mp hx with rfl | h
    · exact ⟨hA, by rw [hAt']; decide⟩
    · exact ⟨(hm x h).1, (hm x h).2.1, (hm x h).2.2.2⟩
  have htot := room_after_buffers hord hLay hg (A :: xs) hmem hpw
  simp only [List.map_cons, List.sum_cons] at htot
  omega

theorem lst40_len_le_FP {OW CIN : BitVec 64} {X Y : Nat} {Γ : Gam} {L : Obj} {s : State σ}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s) (hFP : HasTripleFP OW CIN X Y Γ)
    (hL : L ∈ Γ) (hLt : L.ty = tLSTc) :
    (lN s.memory L).toNat ≤ lst40CapXY X Y := by
  have hsum := footprint_disj_20_32_lst hG hFP hL hLt
  unfold lst40CapXY tripleBudget
  omega

/-! ## 3. Parameterized `lst_upsert_idx` (`Nmax`) and `bal_list_remove_idx` (`Nmax`) -/

def Lst40PreN (Nmax : Nat) (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ (Γ : Gam) (L : Obj) (idx : BitVec 64),
    G guestC (guestHooksR (σ := σ)) Γ s ∧ L ∈ Γ ∧ L.ty = tLSTc ∧
    (lN s.memory L).toNat ≤ Nmax ∧
    vs = [.val (.word L.base), .val (.word (BitVec.ofNat 64 40)), .val (.word idx)]

def bUpsert40AmNN (Nmax : Nat) : Nat := (Nmax + 1) * (0 + 1) + (1 + 0 + 0)
def bUpsert40AmAN (Nmax : Nat) : Nat := (Nmax + 1) * (0 + 1) + (1 + bLpFast + 0)

private theorem upsertLoopBody_pure' (s : State σ) :
    let t := (evaluateHOLFiniteState s upsertLoopBody).2
    t.memory = s.memory ∧ t.globals = s.globals ∧ t.memaddrs = s.memaddrs ∧ t.be = s.be := by
  dsimp only; unfold upsertLoopBody
  rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  cases h1 : evaluateHOLFiniteState s (.ite _ (.return _) .skip) with
  | mk r1 t1 =>
    have hp1 : t1.memory = s.memory ∧ t1.globals = s.globals ∧ t1.memaddrs = s.memaddrs ∧ t1.be = s.be := by
      rw [evaluateHOLFiniteState_eq_evaluate_def] at h1; dsimp only at h1
      split at h1
      · split at h1
        · rw [evaluateHOLFiniteState_skip] at h1; cases h1; exact ⟨rfl, rfl, rfl, rfl⟩
        · rw [evaluateHOLFiniteState_eq_evaluate_def] at h1; dsimp only at h1
          split at h1
          · cases h1; exact ⟨rfl, rfl, rfl, rfl⟩
          · split at h1 <;> (cases h1; exact ⟨rfl, rfl, rfl, rfl⟩)
      · cases h1; exact ⟨rfl, rfl, rfl, rfl⟩
    cases r1 with
    | none =>
      dsimp only; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · exact hp1
      · split <;> exact hp1
    | some _ => exact hp1

private theorem upsertWhile_hpMonoB' :
    Stage4.hpMonoB Stage4.hpMonoNames (.while upsertCond upsertLoopBody) = true := by
  unfold upsertCond upsertLoopBody; simp [Stage4.hpMonoB, Stage4.dstOk]

theorem upsert40_amhp_N {Nmax : Nat} (hNmax : Nmax ≤ lst40MaxN) :
    AmortCalleeHp σ guestCtx (nm "lst_upsert_idx") (Lst40PreN Nmax)
      (bUpsert40AmNN Nmax) (bUpsert40AmAN Nmax) := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  have hKeepN : keepsB (nm "n") upsertLoopBody = true := by unfold upsertLoopBody; decide
  have hKeepL : keepsB (nm "l") upsertLoopBody = true := by unfold upsertLoopBody; decide
  have hKeepEsz : keepsB (nm "esz") upsertLoopBody = true := by unfold upsertLoopBody; decide
  have hStepI : stepsB (nm "i") true upsertLoopBody = true := by unfold upsertLoopBody; decide
  have hBody0 : Cost σ guestCtx upsertLoopBody 0 := by
    unfold upsertLoopBody
    exact (cost_seq (cost_ite (cost_return _) cost_skip) (cost_assign _ _ _)).mono (by omega)
  have hSlt : ∀ a b : BitVec 64, a.toNat < 2 ^ 63 → b.toNat < 2 ^ 63 →
      Flapjack.Compiler.Encoders.Asm.wordCmpHOL .less a b = true → a.toNat < b.toNat := by
    intro a b ha hb h
    have h1 : a.toNat < 9223372036854775808 := by omega
    have h2 : b.toNat < 9223372036854775808 := by omega
    simpa [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess, h1, h2] using h
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, hA, hB, -⟩ :=
    Spec.lookupCode_three code_upsert (by decide) (by decide) (by decide) hl
  intro s0 hs0 ⟨hloc, ⟨Γ, L, idx, hG0, hLΓ, hLt, hNle, hvs⟩, _⟩ hg0
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  obtain ⟨p0, hp0, hord0, -⟩ := id hG0
  have hl0 : s0.locals.lookup (nm "l") = some (.val (.word L.base)) := by rw [hloc]; exact hA
  have hesz0 : s0.locals.lookup (nm "esz") = some (.val (.word (BitVec.ofNat 64 40))) := by rw [hloc]; exact hB
  have hNle_max : (lN s0.memory L).toNat ≤ lst40MaxN := le_trans hNle hNmax
  suffices H : AmortHp σ guestCtx (fun s => s = s0) upsertBody (bUpsert40AmNN Nmax) (bUpsert40AmAN Nmax) from
    H s0 hs0 rfl hg0
  unfold upsertBody bUpsert40AmNN bUpsert40AmAN
  refine amhp_dec fun s1 _ hs1 v1 hv1 _ => ?_
  subst s1
  have hv1' : v1 = .val (.word (lN s0.memory L)) := lp_ev_ld (ev_add2 (lp_ev_lv hl0) (ev_cw s0 8)) hv1
  subst hv1'
  refine amhp_dec fun s2 _ hs2 vp _ _ => ?_
  subst s2
  refine amhp_dec fun s3 _ hs3 v3 hv3 _ => ?_
  subst s3
  rw [ev_cw] at hv3; cases hv3
  let InvU : State σ → Prop := fun u =>
    u.memory = s0.memory ∧ u.globals = s0.globals ∧ u.memaddrs = s0.memaddrs ∧ u.be = s0.be ∧
    u.locals.lookup (nm "l") = some (.val (.word L.base)) ∧
    u.locals.lookup (nm "esz") = some (.val (.word (BitVec.ofNat 64 40))) ∧
    u.locals.lookup (nm "n") = some (.val (.word (lN s0.memory L))) ∧
    ∃ iv : BitVec 64, iv.toNat ≤ (lN s0.memory L).toNat ∧ u.locals.lookup (nm "i") = some (.val (.word iv))
  let μU : State σ → Nat := fun u =>
    match u.locals.lookup (nm "i") with
    | some (.val (.word iv)) => (lN s0.memory L).toNat - iv.toNat
    | _ => 0
  have hInit : InvU (setVarHOLFinite (nm "i") (.val (.word (BitVec.ofNat 64 0)))
      (setVarHOLFinite (nm "p") vp (setVarHOLFinite (nm "n") (.val (.word (lN s0.memory L))) s0))) := by
    refine ⟨rfl, rfl, rfl, rfl, ?_, ?_, ?_, 0#64, Nat.zero_le _, lk_set_self _ _ _⟩
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hl0
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hesz0
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
  have hStepInv : ∀ u, InCtx u guestCtx → InvU u ∧ CondTrue u upsertCond →
      Completes u upsertLoopBody → InvU (evaluateHOLFiniteState u upsertLoopBody).2 := by
    intro u _ ⟨⟨hm, hgl, hma, hbe, hl, hesz, hn, iv, hiv, hi⟩, hc⟩ hcomp
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨a, b, ha, hb, hab⟩ := cmp_true hw hw0
    rw [ev_lw hi] at ha; rw [ev_lw hn] at hb; cases ha; cases hb
    have hlt : iv.toNat < (lN s0.memory L).toNat :=
      hSlt iv (lN s0.memory L) (by unfold lst40MaxN heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle_max; omega)
        (by unfold lst40MaxN heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle_max; omega) hab
    have hp := upsertLoopBody_pure' u
    have hex : LoopExit (evaluateHOLFiniteState u upsertLoopBody).1 := by
      rcases hcomp with h | h <;> simp [LoopExit, h]
    have hi' := stepsB_sound (nm "i") true upsertLoopBody hStepI u iv hi hcomp
    have hadd : (iv + 1).toNat = iv.toNat + 1 := by
      have h1 : (1 : BitVec 64).toNat = 1 := rfl
      rw [BitVec.toNat_add, h1]; unfold lst40MaxN heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle_max; omega
    refine ⟨hp.1.trans hm, hp.2.1.trans hgl, hp.2.2.1.trans hma, hp.2.2.2.trans hbe,
      (keepsB_sound (nm "l") upsertLoopBody hKeepL u hex).trans hl,
      (keepsB_sound (nm "esz") upsertLoopBody hKeepEsz u hex).trans hesz,
      (keepsB_sound (nm "n") upsertLoopBody hKeepN u hex).trans hn,
      iv + 1, by omega, by simpa [stepFun] using hi'⟩
  have hWhileCost : Inv.CostP σ guestCtx InvU (.while upsertCond upsertLoopBody) ((Nmax + 1) * (0 + 1)) := by
    refine Inv.costP_while (I := InvU) μU Nmax (fun _ h => h) (fun _ => rfl)
      (Inv.costP_of_cost hBody0) (fun u hu h _ hcomp => hStepInv u hu h hcomp) ?_ ?_
    · intro u _ ⟨_, _, _, _, _, _, _, iv, _, hi⟩ _
      simp only [μU, hi]; omega
    · intro k u _ ⟨⟨_, _, _, _, _, _, hn, iv, hiv, hi⟩, hc, hk⟩ _ hcomp
      obtain ⟨w, hw, hw0⟩ := hc
      obtain ⟨a, b, ha, hb, hab⟩ := cmp_true hw hw0
      rw [ev_lw hi] at ha; rw [ev_lw hn] at hb; cases ha; cases hb
      have hlt : iv.toNat < (lN s0.memory L).toNat :=
        hSlt iv (lN s0.memory L) (by unfold lst40MaxN heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle_max; omega)
          (by unfold lst40MaxN heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle_max; omega) hab
      have hi' := stepsB_sound (nm "i") true upsertLoopBody hStepI u iv hi hcomp
      have hadd : (iv + 1).toNat = iv.toNat + 1 := by
        have h1 : (1 : BitVec 64).toNat = 1 := rfl
        rw [BitVec.toNat_add, h1]; unfold lst40MaxN heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle_max; omega
      simp only [μU, hi] at hk
      simp only [μU, hi', stepFun, if_true, hadd]; omega
  have hWhileAm : AmortHp σ guestCtx InvU (.while upsertCond upsertLoopBody)
      ((Nmax + 1) * (0 + 1)) ((Nmax + 1) * (0 + 1)) :=
    amhp_of_cost hWhileCost fun u hu hI hg _ =>
      (Stage4.hpMono_prog upsertWhile_hpMonoB' u hu
        (Stage4.hpState_of_ptrs ((Frames.ptrsOf_congr hI.2.1).trans hp0) hord0.2.1) hg).2
  have hTailAm : AmortHp σ guestCtx InvU
      (.decCall (nm "e") .one (nm "lst_push") [lv (nm "l"), lv (nm "esz")]
        (.seq (.store (lv (nm "e")) (lv (nm "idx"))) (.return (lv (nm "e")))))
      (1 + 0 + 0) (1 + bLpFast + 0) := by
    refine (amhp_decCall (Bkn := 0 + 0) (Bka := 0 + 0) (lst_push_amhp (σ := σ)) ?_ (funSpec_true _) ?_).mono (by omega) (by omega)
    · intro u _ ⟨hm, hgl, hma, hbe, hl, hesz, _⟩ vs' hvs' cal'
      rw [evs_cons (lp_ev_lv hl) (evs_cons (lp_ev_lv hesz) evs_nil)] at hvs'; cases hvs'
      refine ⟨Γ, L, Struct.G_congr (s := s0) hH hm hgl hma hbe hG0, hLΓ, by rw [hLt]; decide, ?_⟩
      have hE40 : lstE L.ty = 40 := by rw [hLt]; decide
      rw [hE40]
    · intro _ _ _ _ _ _ _ _ _ _
      exact (amhp_seq (R := fun _ => True)
        (amhp_of_cost_pure (Inv.costP_of_cost (cost_store (lv (nm "e")) (lv (nm "idx")))) fun t _ _ _ => by
          rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
          split; swap; · rfl
          split; swap; · rfl
          split <;> rfl)
        (fun _ _ _ _ _ => trivial)
        amhp_return).mono (by omega) (by omega)
  refine (amhp_seq (R := InvU) (hWhileAm.pre (P' := fun t => t = setVarHOLFinite (nm "i") (.val (.word (BitVec.ofNat 64 0)))
      (setVarHOLFinite (nm "p") vp (setVarHOLFinite (nm "n") (.val (.word (lN s0.memory L))) s0))) fun t _ ht => ht ▸ hInit) ?_ hTailAm).mono (by omega) (by omega)
  refine hoare_pre (hoare_while (I := InvU) (fun _ h => h) ?_ (fun _ _ h _ _ => h)) (fun t _ ht => ht ▸ hInit)
  intro u hu ⟨hI, hc⟩ ht
  refine ⟨fun hr => hStepInv u hu ⟨hI, hc⟩ (Or.inl hr),
    fun hr => hStepInv u hu ⟨hI, hc⟩ (Or.inr hr),
    fun hr => by
      exfalso
      have : (evaluateHOLFiniteState u upsertLoopBody).1 ≠ some .break := by
        unfold upsertLoopBody
        rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
        cases h1 : evaluateHOLFiniteState u (.ite _ (.return _) .skip) with
        | mk r1 t1 =>
          have hnb1 : r1 ≠ some .break := by
            rw [evaluateHOLFiniteState_eq_evaluate_def] at h1; dsimp only at h1
            split at h1
            · split at h1
              · rw [evaluateHOLFiniteState_skip] at h1; cases h1; simp
              · rw [evaluateHOLFiniteState_eq_evaluate_def] at h1; dsimp only at h1
                split at h1
                · cases h1; simp
                · split at h1 <;> (cases h1; simp)
            · cases h1; simp
          cases r1 with
          | none =>
            dsimp only; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
            split
            · simp
            · split <;> simp
          | some rv => simpa using hnb1
      exact this hr,
    fun _ hreq h => by rw [hreq] at h; cases h⟩

section
open InitECandidate.Solver.BalR

/-- The storage list carries 40-byte records. Only the exit can copy a record. -/
abbrev bBlrExit40 : Nat := max (max (1 + Copy.Tiny.splitCopy 40 + 0) 0 + (0 + 0)) 0 + 0

private theorem blr_lb_cost40 {E P : BitVec 64} (hE : E.toNat ≤ 40) :
    Inv.CostP σ guestCtx (fun s => BI E P s ∧ CondTrue s (.cmp .less (.var .local (nm "i")) (.var .local (nm "n"))))
      blrLB bBlrExit40 := by
  rw [e_lb]
  refine Inv.costP_seq (R := fun _ => True) (Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip))
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_assign _ _ _))
  rw [e_then]
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_seq (cost_store _ _) (cost_return _)))
  rw [e_copy]
  refine Inv.costP_ite (Inv.costP_callD (Copy.Tiny.memcpy_split (M := 40) (by decide) guestCtx_code) ?_) (Inv.costP_of_cost cost_skip)
  rintro t _ ⟨⟨⟨hE', -⟩, -⟩, -⟩ vs hvs _
  obtain ⟨x1, r1, rfl, -, h1⟩ := evs_cons_inv hvs
  obtain ⟨x2, r2, rfl, -, h2⟩ := evs_cons_inv h1
  obtain ⟨x3, r3, rfl, e3, -⟩ := evs_cons_inv h2
  have : ev t (.var .local (nm "esz")) = some (.val (.word E)) := hE'.1
  rw [this] at e3; cases e3
  exact ⟨E, rfl, hE⟩

end

def bBlr40GN (Nmax : Nat) : Nat := Nmax * (0 + 1) + (bBlrExit40 + 1) + 0

theorem blr40_cost_G_N {Nmax : Nat} (hNmax : Nmax ≤ lst40MaxN) :
    Inv.CalleeCostP σ guestCtx (nm "bal_list_remove_idx") (Lst40PreN Nmax) (bBlr40GN Nmax) := by
  have hKeepEsz : keepsB (nm "esz") BalR.blrLB = true := by unfold BalR.blrLB; decide
  have hKeepN : keepsB (nm "n") BalR.blrLB = true := by unfold BalR.blrLB; decide
  have hKeepP : keepsB (nm "p") BalR.blrLB = true := by unfold BalR.blrLB; decide
  have hStepI : stepsB (nm "i") true BalR.blrLB = true := by unfold BalR.blrLB; decide
  have hSlt : ∀ a b : BitVec 64, a.toNat < 2 ^ 63 → b.toNat < 2 ^ 63 →
      Flapjack.Compiler.Encoders.Asm.wordCmpHOL .less a b = true → a.toNat < b.toNat := by
    intro a b ha hb h
    have h1 : a.toNat < 9223372036854775808 := by omega
    have h2 : b.toNat < 9223372036854775808 := by omega
    simpa [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess, h1, h2] using h
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, hA, hB, -⟩ :=
    Spec.lookupCode_three BalR.code_blr (by decide) (by decide) (by decide) hl
  intro s0 hs0 ⟨hloc, Γ, L, idx, hG0, hLΓ, hLt, hNle, hvs⟩ hg0
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  have hl0 : s0.locals.lookup (nm "l") = some (.val (.word L.base)) := by rw [hloc]; exact hA
  have hesz0 : s0.locals.lookup (nm "esz") = some (.val (.word (BitVec.ofNat 64 40))) := by rw [hloc]; exact hB
  have hNle_max : (lN s0.memory L).toNat ≤ lst40MaxN := le_trans hNle hNmax
  suffices H : Inv.CostP σ guestCtx (fun s => s = s0) BalR.blrBody (bBlr40GN Nmax) from H s0 hs0 rfl hg0
  rw [BalR.e_blr]
  unfold bBlr40GN
  refine Inv.costP_dec fun s1 _ hs1 v1 hv1 _ => ?_
  subst s1
  have hv1' : v1 = .val (.word (lN s0.memory L)) := lp_ev_ld (ev_add2 (lp_ev_lv hl0) (ev_cw s0 8)) hv1
  subst hv1'
  refine Inv.costP_dec fun s2 _ hs2 v2 hv2 _ => ?_
  subst s2
  have hv2' : v2 = .val (.word (lP s0.memory L)) := by
    have hl2 : (setVarHOLFinite (nm "n") (.val (.word (lN s0.memory L))) s0).locals.lookup (nm "l") =
        some (.val (.word L.base)) := (lk_set_ne _ _ (by decide)).trans hl0
    exact lp_ev_ld (ev_add2 (lp_ev_lv hl2) (ev_cw _ 0)) hv2
  subst hv2'
  refine Inv.costP_dec fun s3 _ hs3 v3 hv3 _ => ?_
  subst s3
  rw [ev_cw] at hv3; cases hv3
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
  let InvB : State σ → Prop := fun u =>
    u.locals.lookup (nm "esz") = some (.val (.word (BitVec.ofNat 64 40))) ∧
    u.locals.lookup (nm "p") = some (.val (.word (lP s0.memory L))) ∧
    u.locals.lookup (nm "n") = some (.val (.word (lN s0.memory L))) ∧
    ∃ iv : BitVec 64, iv.toNat ≤ (lN s0.memory L).toNat ∧ u.locals.lookup (nm "i") = some (.val (.word iv))
  let μB : State σ → Nat := fun u =>
    match u.locals.lookup (nm "i") with
    | some (.val (.word iv)) => (lN s0.memory L).toNat - iv.toNat
    | _ => 0
  refine (BalR.costP_while_split (I := InvB) (Bc := 0) (Be := bBlrExit40) μB Nmax
    (fun _ h => h) (fun _ => rfl)
    (fun s hs _ _ hcomp => by simpa using BalR.blr_lb_cont_zero hs hcomp)
    ((blr_lb_cost40 (E := BitVec.ofNat 64 40) (P := lP s0.memory L) (by decide)).pre
      fun u _ ⟨⟨hesz, hp, _, iv, _, hi⟩, hc⟩ => ⟨⟨hesz, hp, iv, hi⟩, hc⟩)
    ?_ ?_ ?_).pre ?_
  · intro u _ ⟨⟨hesz, hp, hn, iv, hiv, hi⟩, hc⟩ _ hcomp
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨a, b, ha, hb, hab⟩ := cmp_true hw hw0
    change ev u (lv (nm "i")) = _ at ha; change ev u (lv (nm "n")) = _ at hb
    rw [ev_lv, hi] at ha; rw [ev_lv, hn] at hb; cases ha; cases hb
    have hlt : iv.toNat < (lN s0.memory L).toNat :=
      hSlt iv (lN s0.memory L) (by unfold lst40MaxN heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle_max; omega)
        (by unfold lst40MaxN heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle_max; omega) hab
    have hex : LoopExit (evaluateHOLFiniteState (decClockHOLFinite u) BalR.blrLB).1 := by
      rcases hcomp with h | h <;> simp [LoopExit, h]
    have hi' := stepsB_sound (nm "i") true BalR.blrLB hStepI (decClockHOLFinite u) iv hi hcomp
    have hadd : (iv + 1).toNat = iv.toNat + 1 := by
      have h1 : (1 : BitVec 64).toNat = 1 := rfl
      rw [BitVec.toNat_add, h1]; unfold lst40MaxN heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle_max; omega
    exact ⟨(keepsB_sound (nm "esz") BalR.blrLB hKeepEsz _ hex).trans hesz,
      (keepsB_sound (nm "p") BalR.blrLB hKeepP _ hex).trans hp,
      (keepsB_sound (nm "n") BalR.blrLB hKeepN _ hex).trans hn,
      iv + 1, by omega, by simpa [stepFun] using hi'⟩
  · intro u _ ⟨_, _, _, iv, _, hi⟩ _
    simp only [μB, hi]; omega
  · intro k u _ ⟨⟨_, _, hn, iv, hiv, hi⟩, hc, hk⟩ _ hcomp
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨a, b, ha, hb, hab⟩ := cmp_true hw hw0
    change ev u (lv (nm "i")) = _ at ha; change ev u (lv (nm "n")) = _ at hb
    rw [ev_lv, hi] at ha; rw [ev_lv, hn] at hb; cases ha; cases hb
    have hlt : iv.toNat < (lN s0.memory L).toNat :=
      hSlt iv (lN s0.memory L) (by unfold lst40MaxN heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle_max; omega)
        (by unfold lst40MaxN heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle_max; omega) hab
    have hi' := stepsB_sound (nm "i") true BalR.blrLB hStepI (decClockHOLFinite u) iv hi hcomp
    have hadd : (iv + 1).toNat = iv.toNat + 1 := by
      have h1 : (1 : BitVec 64).toNat = 1 := rfl
      rw [BitVec.toNat_add, h1]; unfold lst40MaxN heapSpanBytes MemSafe.heapEnd MemSafe.heapBase at hNle_max; omega
    simp only [μB, hi] at hk
    simp only [μB, hi', stepFun, if_true, hadd]; omega
  · rintro t _ rfl
    refine ⟨?_, ?_, ?_, 0#64, Nat.zero_le _, lk_set_self _ _ _⟩
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hesz0
    · rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _

/-! ## 4. Parameterized `add_storage_write` and `remove_storage_write` under `HasTripleFP` -/

def AswPreFP (OW CIN : BitVec 64) (X Y : Nat) (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧ SwPre vs s Γ ∧ HasTripleFP OW CIN X Y Γ

def RswPreFP (OW CIN : BitVec 64) (X Y : Nat) (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧ RsPre vs s Γ ∧ HasTripleFP OW CIN X Y Γ

def bAswAmN_XY (X Y : Nat) : Nat :=
  1 + bEnsAmN + (1 + Htab.bGetFast + (0 + (1 + bUpsert40AmNN (lst40CapXY X Y) + 0)))

def bRswTight_XY (X Y : Nat) : Nat :=
  1 + Htab.bGetFast + (max 0 0 + (1 + Htab.bGetFast + (max 0 0 +
    ((1 + bBlr40GN (lst40CapXY X Y) + 0) + (max (1 + Htab.bDelFast + 0) 0 + 0)))))

private theorem bEnsAmN_le_bEnsT' : bEnsAmN ≤ bEnsT := by decide +kernel

private theorem asw_amhp_XY_Bn_le (X Y : Nat) :
    1 + bEnsAmN + (1 + Htab.bGetFast + (max 0 0 + (1 + bUpsert40AmNN (lst40CapXY X Y) + 0))) ≤
      bAswAmN_XY X Y := by
  unfold bAswAmN_XY; omega

private theorem asw_amhp_XY_Ba_le (X Y : Nat) :
    max (1 + bEnsAmA) (1 + bEnsAmN + max (1 + Htab.bGetFast) (1 + Htab.bGetFast +
      max (max ((1 + 6 + 0) + (1 + Htab.bSetFast + 0)) 0)
        (max 0 0 + max (1 + bUpsert40AmAN (lst40CapXY X Y)) (1 + bUpsert40AmNN (lst40CapXY X Y) + 0)))) ≤
      bAswAmA := by
  have hcap := lst40CapXY_le X Y
  have hba := bEnsAmN_le_bEnsT'
  have h1 : bUpsert40AmAN (lst40CapXY X Y) ≤ bUpsert40G := by
    unfold bUpsert40AmAN bUpsert40G
    generalize bLpFast = k
    generalize lst40CapXY X Y = m at hcap ⊢
    generalize lst40MaxN = n at hcap ⊢
    omega
  have h2 : bUpsert40AmNN (lst40CapXY X Y) ≤ bUpsert40G := by
    unfold bUpsert40AmNN bUpsert40G
    generalize bLpFast = k
    generalize lst40CapXY X Y = m at hcap ⊢
    generalize lst40MaxN = n at hcap ⊢
    omega
  change max (1 + bEnsT) _ ≤ 1 + bEnsT + (1 + Htab.bGetFast + (max ((1 + 6 + 0) + (1 + Htab.bSetFast + 0)) 0 + (1 + bUpsert40G + 0)))
  generalize bEnsT = a at hba ⊢
  generalize bEnsAmN = b at hba ⊢
  generalize Htab.bGetFast = c
  generalize Htab.bSetFast = d
  generalize bUpsert40G = e at h1 h2 ⊢
  generalize bUpsert40AmAN (lst40CapXY X Y) = f at h1 ⊢
  generalize bUpsert40AmNN (lst40CapXY X Y) = g at h2 ⊢
  omega

private theorem bSwNew_le_24_hpU' : (1 + 6 + 0) + (1 + Htab.bSetFast + 0) ≤ 24 * hpU_pure := by
  decide +kernel

private theorem amhp_pay_arith' {c0 c1 p0 p1 B d : Nat}
    (hc : c0 ≤ c1 + B) (hB : B ≤ d * hpU_pure) (hdrop : p1 + hpU_pure * d ≤ p0) :
    c0 + p1 ≤ c1 + p0 + 0 := by
  have hcomm : hpU_pure * d = d * hpU_pure := Nat.mul_comm _ _
  omega

private theorem amhp_abort_arith' {c0 c1 p0 B : Nat} (hc : c0 ≤ c1 + B) :
    c0 ≤ c1 + p0 + B := by omega

private theorem htabSet_hpMonoB' (a b c : ExpHOL 64) :
    Stage4.hpMonoB Stage4.hpMonoNames (callD (nm "htab_set") [a, b, c]) = true := by
  unfold callD Stage4.hpMonoB
  have h1 : fnEntry Guest.Software.guestFn_htab_set ∈ Stage4.hpMonoEntries := by
    unfold Stage4.hpMonoEntries
    iterate 22 apply List.mem_cons_of_mem
    exact List.mem_cons_self ..
  have h2 : nm "htab_set" ∈ Stage4.hpMonoNames := by
    have hm := List.mem_map_of_mem (f := Prod.fst) h1
    have h3 : (fnEntry Guest.Software.guestFn_htab_set).1 = nm "htab_set" := rfl
    rw [h3] at hm; exact hm
  simp [Stage4.dstOk]
  exact Or.inr h2

private theorem lstNewTail_hpMonoB' :
    Stage4.hpMonoB Stage4.hpMonoNames
      (.decCall (nm "p") .one (nm "alloc") [.panop .mul [lv (nm "esz"), lv (nm "cap")]]
        (.seq (.store (.op .add [lv (nm "l"), cw 0]) (lv (nm "p")))
          (.seq (.store (.op .add [lv (nm "l"), cw 8]) (cw 0))
            (.seq (.store (.op .add [lv (nm "l"), cw 16]) (lv (nm "cap")))
              (.return (lv (nm "l"))))))) = true := by
  simp [Stage4.hpMonoB]

private theorem lst_new_alloc24' :
    FunSpec σ guestCtx (nm "lst_new") (fun _ s r t =>
      ∀ p : Ptrs, ptrsOf s = some p → p.Ordered →
        ∀ v, r = .returned v → hpOf s + 24 ≤ hpOf t ∧ hpOf t ≤ MemSafe.heapEnd) := by
  intro vs body callee rs hl s0 hs0 hloc r hr p0 hp0 hord0 v hv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, hAB, -, -, hA, hB⟩ := lookupCode_two code_lst_new (by decide) hl
  have hQ_loc : ∀ (r : Option (PanSemResultExact 64)) (t : State σ) (L : HolFiniteMapExact MlS (ValueHOL 64)),
      (∀ v, r = some (.returned v) → hpOf s0 + 24 ≤ hpOf t ∧ hpOf t ≤ MemSafe.heapEnd) →
      (∀ v, r = some (.returned v) → hpOf s0 + 24 ≤ hpOf { t with locals := L } ∧ hpOf { t with locals := L } ≤ MemSafe.heapEnd) := by
    intro r t L h v' hv'
    have heq : hpOf { t with locals := L } = hpOf t := Stage4.hpOf_congr_glob rfl
    rw [heq]; exact h v' hv'
  have hH : Hoare σ guestCtx (fun u => u = s0) lnBody
      (fun r t => ∀ v, r = some (.returned v) → hpOf s0 + 24 ≤ hpOf t ∧ hpOf t ≤ MemSafe.heapEnd) := by
    unfold lnBody
    refine Mpt.Leaves.hoare_decCallL (allocSpec_alloc guestCtx_code) hQ_loc
      fun u _ hu vs' hvs' cal1 v1 st1 hAl1 _ _ => ?_
    rcases hu.symm with rfl
    rw [evs_cons (ev_cw _ 24) evs_nil] at hvs'; cases hvs'
    have hpe0 : ptrsOf (callEntryStateHOLFinite s0 cal1) = some p0 := (Frames.ptrsOf_congr rfl).trans hp0
    obtain ⟨-, -, p1, hp1, hord1, -, hret1⟩ := hAl1 (by simp [Good]) (BitVec.ofNat 64 24) p0 rfl hpe0 hord0
    obtain ⟨L, rfl, -, ⟨hl1, hl2⟩, hna⟩ := hret1 _ rfl
    have h24 : (BitVec.ofNat 64 24).toNat = 24 := by decide
    rw [h24] at hl2 hna
    have hL_ge : p0.hp ≤ L.toNat := by
      by_contra hlt
      exact hna L.toNat le_rfl (by omega) (Or.inl ⟨hl1, by omega⟩)
    intro u1 hu1 hu1eq htr v' hv'
    subst hu1eq
    set u_l := setVarHOLFinite (nm "l") (.val (.word L)) { st1 with locals := s0.locals }
    set p_l : ProgHOL 64 :=
      .decCall (nm "p") .one (nm "alloc") [.panop .mul [lv (nm "esz"), lv (nm "cap")]]
        (.seq (.store (.op .add [lv (nm "l"), cw 0]) (lv (nm "p")))
          (.seq (.store (.op .add [lv (nm "l"), cw 8]) (cw 0))
            (.seq (.store (.op .add [lv (nm "l"), cw 16]) (lv (nm "cap")))
              (.return (lv (nm "l"))))))
    have hp_u1 : ptrsOf u_l = some p1 := (Frames.ptrsOf_congr rfl).trans hp1
    have hgood1 : Good (evaluateHOLFiniteState u_l p_l).1 := by rw [hv']; simp [Good]
    have hmono := Stage4.hpMono_prog lstNewTail_hpMonoB' u_l hu1 (Stage4.hpState_of_ptrs hp_u1 hord1.2.1) hgood1
    obtain ⟨pfin, hpfin, hpfin_le⟩ := Stage4.hpState_ptrs hmono.1
    have hle2 : p1.hp ≤ pfin.hp := by rw [← hpOf_of hp_u1, ← hpOf_of hpfin]; exact hmono.2
    rw [hpOf_of hp0, hpOf_of hpfin]
    exact ⟨by omega, hpfin_le⟩
  exact hH s0 hs0 rfl (by rw [hr, hv]; simp [Tracked]) v (by rw [hr, hv])

private theorem bal_ensure_gw_ok :
    (Bal.balFns.map Prod.fst).contains (nm "bal_ensure_account") = true := by
  rw [List.contains_iff_mem]
  have h1 : fnEntry Guest.Software.guestFn_bal_ensure_account ∈ Bal.balFns := by
    unfold Bal.balFns
    iterate 89 apply List.mem_cons_of_mem
    exact List.mem_cons_self ..
  have hm := List.mem_map_of_mem (f := Prod.fst) h1
  have h3 : (fnEntry Guest.Software.guestFn_bal_ensure_account).1 = nm "bal_ensure_account" := rfl
  rw [h3] at hm; exact hm

private theorem blr_gw_ok :
    (Bal.balFns.map Prod.fst).contains (nm "bal_list_remove_idx") = true := by
  rw [List.contains_iff_mem]
  have h1 : fnEntry Guest.Software.guestFn_bal_list_remove_idx ∈ Bal.balFns := by
    unfold Bal.balFns
    iterate 101 apply List.mem_cons_of_mem
    exact List.mem_cons_self ..
  have hm := List.mem_map_of_mem (f := Prod.fst) h1
  have h3 : (fnEntry Guest.Software.guestFn_bal_list_remove_idx).1 = nm "bal_list_remove_idx" := rfl
  rw [h3] at hm; exact hm

/-- Pure-heap amortized `add_storage_write` under `HasTripleFP OW CIN X Y`. -/
theorem asw_amhp_XY {OW CIN : BitVec 64} {X Y : Nat} :
    AmortCalleeHp σ guestCtx (nm "add_storage_write") (AswPreFP OW CIN X Y)
      (bAswAmN_XY X Y) bAswAmA := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  have hGetAm : AmortCalleeHp σ guestCtx (nm "htab_get") Htab.FindPre Htab.bGetFast Htab.bGetFast :=
    amhpCallee_of_cost (Htab.htab_get_cost_fast (σ := σ)) (fun _ _ h => h)
      (FunSpec.mono (funSpec_get_j (σ := σ) guestCtx_code) fun _ _ _ _ h _ _ _ => by
        obtain ⟨-, hgl, -⟩ := h
        have hgs : _ = _ := AllocImpl.hfm_ext (funext hgl)
        exact le_of_eq (Stage4.hpOf_congr_glob hgs.symm))
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -⟩ := MemSafe.lookupCode_gen code_asw hl
  intro s0 hs0 ⟨hloc, ⟨Γ0, p0, hG0, hp0, hpre, hFP0⟩, _⟩ hg0
  have hl' := hl
  obtain ⟨-, -, A', B', C', D', rfl, sa, sb, sc, sd, hA, hB, hC, hD⟩ :=
    Bn.lookupCode_four code_add_storage_write (by decide) (by rw [← guestCtx_code]; exact hl')
  obtain ⟨ADDR, SLOT, IDX, A, B, C, D, hvs, ⟨T0, hT0, hT0t, hbal⟩, hkey, hkey2⟩ := hpre
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl, rfl⟩ := hvs
  obtain ⟨q0, hq0, hord0, hL0, -⟩ := id hG0
  rw [hp0] at hq0; cases hq0
  have hla0 : s0.locals.lookup (nm "addr") = some (.val (.word ADDR)) := by rw [hloc]; exact hA
  have hBS : BS s0 Γ0 p0 ADDR [(nm "slot", .val (.word SLOT)), (nm "idx", .val (.word IDX)),
      (nm "new_value", wv [A, B, C, D])] (fun Γ => SrcKey Γ SLOT 32 tHTl32) s0 := by
    refine ⟨hla0, ?_, Γ0, Struct.trk_refl hG0 hp0, rfl, hkey, hkey2⟩
    intro p hp
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hp
    rcases hp with rfl | rfl | rfl
    · rw [hloc]; exact hB
    · rw [hloc]; exact hC
    · rw [hloc]; exact hD
  suffices H : AmortHp σ guestCtx (fun s => s = s0) aswBody (bAswAmN_XY X Y) bAswAmA from H s0 hs0 rfl hg0
  unfold aswBody
  refine AmortHp.mono
    (Bn := 1 + bEnsAmN + (1 + Htab.bGetFast + (max 0 0 + (1 + bUpsert40AmNN (lst40CapXY X Y) + 0))))
    (Ba := max (1 + bEnsAmA) (1 + bEnsAmN + max (1 + Htab.bGetFast) (1 + Htab.bGetFast +
      max (max ((1 + 6 + 0) + (1 + Htab.bSetFast + 0)) 0)
        (max 0 0 + max (1 + bUpsert40AmAN (lst40CapXY X Y)) (1 + bUpsert40AmNN (lst40CapXY X Y) + 0)))))
    ?_ (asw_amhp_XY_Bn_le X Y) (asw_amhp_XY_Ba_le X Y)
  -- 1. ad = bal_ensure_account(addr)
  refine amhp_decCall (ens_amhp (σ := σ)) ?_
    (FunSpec.and (sumRel_fun (sumSpec_bal_ensure_account (σ := σ)))
      (FunSpec.and (Frames.funSpec_dom _) (funSpec_bal_gw hF.hX (g := nm "bal_accounts") (by simp)
        (f := nm "bal_ensure_account") bal_ensure_gw_ok))) ?_
  · intro s _ hs vs1 hvs1 cal1
    rcases hs.symm with rfl
    rw [evs_cons (lp_ev_lv hla0) evs_nil] at hvs1; cases hvs1
    exact ⟨Γ0, p0, Struct.G_congr (s := s0) hH rfl rfl rfl rfl hG0, (Frames.ptrsOf_congr rfl).trans hp0,
      ADDR, rfl, ⟨T0, hT0, hT0t, hbal⟩, hkey⟩
  intro s _ hs vs1 hvs1 cal1 v1 st1 ⟨hRel, ⟨hd, hbe⟩, hgw⟩ hsh
  rcases hs.symm with rfl
  obtain ⟨AD, rfl⟩ := val_of_shape1 hsh
  rw [evs_cons (lp_ev_lv hla0) evs_nil] at hvs1; cases hvs1
  have hz := bs_ea hG0 hp0 hT0 hT0t hbal
    (Xs := [(nm "slot", .val (.word SLOT)), (nm "idx", .val (.word IDX)), (nm "new_value", wv [A, B, C, D])])
    (by
      intro p hp
      simp only [List.mem_cons, List.not_mem_nil, or_false] at hp
      rcases hp with rfl | rfl | rfl
      · exact ⟨(by decide : nm "slot" ≠ nm "ad"), (by decide : nm "slot" ≠ nm "e")⟩
      · exact ⟨(by decide : nm "idx" ≠ nm "ad"), (by decide : nm "idx" ≠ nm "e")⟩
      · exact ⟨(by decide : nm "new_value" ≠ nm "ad"), (by decide : nm "new_value" ≠ nm "e")⟩)
    (KP := fun Γ => SrcKey Γ SLOT 32 tHTl32) (fun _ _ h hk => srcKey_ext h hk) hBS hRel hgw hd hbe
  set u := setVarHOLFinite (nm "ad") (.val (.word AD)) { st1 with locals := s0.locals } with hu
  obtain ⟨hla, hXl, hlad, Γ1, hT1, hb, hkey0, hkeyS, o, ho, hob, hot⟩ := hz
  have hsl : u.locals.lookup (nm "slot") = some (.val (.word SLOT)) := hXl _ (List.mem_cons_self ..)
  have hix : u.locals.lookup (nm "idx") = some (.val (.word IDX)) := hXl _ (List.mem_cons_of_mem _ (List.mem_cons_self ..))
  have hnv : u.locals.lookup (nm "new_value") = some (wv [A, B, C, D]) :=
    hXl _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_cons_self ..)))
  -- 2. t = ad[0]
  refine amhp_dec fun u' _ hu' v hv _ => ?_
  rcases hu' with rfl
  have hv' := lp_ev_ld (ev_add2 (lp_ev_lv hlad) (ev_cw _ 0)) hv
  have hT1' := hT1
  obtain ⟨pT, hpT, hmT, hxT, hnfT, hGT, -⟩ := hT1'
  have hGT' := hGT
  obtain ⟨qT, hqT, hordT, hLayT, hFlT, -⟩ := hGT
  rw [hpT] at hqT; cases hqT
  have hsz : 8 * 0 + 8 ≤ o.size := by
    have := (hLayT.1 o ho).2.2.2.1; rw [hot] at this
    have h40 : (guestC.ty tAD).minSz = 40 := by decide
    omega
  have hfit := hFlT o ho 0 hsz
  rw [hot, show (guestC.ty tAD) = adTy from rfl] at hfit
  have hs0' : adTy.slot 0 = .ptr tHTl32 := by decide
  rw [hs0'] at hfit
  obtain ⟨T1, hT1m, hT1b, hT1t⟩ := hfit
  have hcell : o.cell 0 = AD + BitVec.ofNat 64 0 := by unfold Obj.cell; rw [hob]
  rw [hcell] at hT1b; rw [← hT1b] at hv'; subst hv'
  set u2 := setVarHOLFinite (nm "t") (.val (.word T1.base)) u with hu2
  have hG2 : G guestC (guestHooksR (σ := σ)) Γ1 u2 := Struct.G_congr (s := u) hH rfl rfl rfl rfl hGT'
  have hp2 : ptrsOf u2 = some pT := (Frames.ptrsOf_congr rfl).trans hpT
  have htl2 : u2.locals.lookup (nm "t") = some (.val (.word T1.base)) := lk_set_self _ _ _
  have hsl2 : u2.locals.lookup (nm "slot") = some (.val (.word SLOT)) := (lk_set_ne _ _ (by decide)).trans hsl
  have hix2 : u2.locals.lookup (nm "idx") = some (.val (.word IDX)) := (lk_set_ne _ _ (by decide)).trans hix
  have hnv2 : u2.locals.lookup (nm "new_value") = some (wv [A, B, C, D]) := (lk_set_ne _ _ (by decide)).trans hnv
  have hko : hkOf T1.ty = .tab := by rw [hT1t]; exact hkOf_of_tab (by decide)
  -- 3. m = htab_get(t, slot)
  refine amhp_decCall hGetAm ?_
    (FunSpec.and (funSpec_get_j (σ := σ) guestCtx_code) (funSpec_get_fits (σ := σ) (th := tHTl32) (by decide))) ?_
  · intro s _ hs vs3 hvs3 cal3
    rcases hs.symm with rfl
    rw [evs_cons (lp_ev_lv htl2) (evs_cons (lp_ev_lv hsl2) evs_nil)] at hvs3; cases hvs3
    exact Htab.findPre_of_G (htabHooks_guestR (σ := σ))
      (Struct.G_congr (s := u2) hH rfl rfl rfl rfl hG2) hT1m rfl hko
  intro s _ hs vs3 hvs3 cal3 v3 st3 ⟨⟨hm3, hgl3, hd3, hbe3, _⟩, hFit3⟩ hsh3
  rcases hs.symm with rfl
  rw [evs_cons (lp_ev_lv htl2) (evs_cons (lp_ev_lv hsl2) evs_nil)] at hvs3; cases hvs3
  obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' (k := 2) (by
    have := (shapeEqHOL_eq_true _ _).mp hsh3; exact (shapeEqHOL_eq_true _ _).mpr this)
  match ws, hws with
  | [a2, b2], _ =>
  have hgs3 : st3.globals = u2.globals := AllocImpl.hfm_ext (funext hgl3)
  have hGe2 : G guestC (guestHooksR (σ := σ)) Γ1 (callEntryStateHOLFinite u2 cal3) :=
    Struct.G_congr (s := u2) hH rfl rfl rfl rfl hG2
  set u3 := setVarHOLFinite (nm "m") (wv [a2, b2]) { st3 with locals := u2.locals } with hu3
  have hG3 : G guestC (guestHooksR (σ := σ)) Γ1 u3 := Struct.G_congr (s := u2) hH hm3 hgs3 hd3 hbe3 hG2
  have hp3 : ptrsOf u3 = some pT := (Frames.ptrsOf_congr hgs3).trans hp2
  have hT3 : Struct.Trk guestC (guestHooksR (σ := σ)) Γ0 s0 p0 (balPW Γ0 s0 p0) Γ1 u3 :=
    Struct.trk_congr hH hT1 hm3 hgs3 hd3 hbe3
  have htl3 : u3.locals.lookup (nm "t") = some (.val (.word T1.base)) := (lk_set_ne _ _ (by decide)).trans htl2
  have hsl3 : u3.locals.lookup (nm "slot") = some (.val (.word SLOT)) := (lk_set_ne _ _ (by decide)).trans hsl2
  have hix3 : u3.locals.lookup (nm "idx") = some (.val (.word IDX)) := (lk_set_ne _ _ (by decide)).trans hix2
  have hnv3 : u3.locals.lookup (nm "new_value") = some (wv [A, B, C, D]) := (lk_set_ne _ _ (by decide)).trans hnv2
  -- 4. l = 0
  refine amhp_dec fun u4 _ hu4 v4 hv4 _ => ?_
  rcases hu4 with rfl
  rw [ev_cw] at hv4; cases hv4
  set u4 := setVarHOLFinite (nm "l") (.val (.word (BitVec.ofNat 64 0))) u3 with hu4
  have hG4 : G guestC (guestHooksR (σ := σ)) Γ1 u4 := Struct.G_congr (s := u3) hH rfl rfl rfl rfl hG3
  have hp4 : ptrsOf u4 = some pT := (Frames.ptrsOf_congr rfl).trans hp3
  have htl4 : u4.locals.lookup (nm "t") = some (.val (.word T1.base)) := (lk_set_ne _ _ (by decide)).trans htl3
  have hsl4 : u4.locals.lookup (nm "slot") = some (.val (.word SLOT)) := (lk_set_ne _ _ (by decide)).trans hsl3
  have hix4 : u4.locals.lookup (nm "idx") = some (.val (.word IDX)) := (lk_set_ne _ _ (by decide)).trans hix3
  have hnv4 : u4.locals.lookup (nm "new_value") = some (wv [A, B, C, D]) := (lk_set_ne _ _ (by decide)).trans hnv3
  have hl4 : u4.locals.lookup (nm "l") = some (.val (.word (BitVec.ofNat 64 0))) := lk_set_self _ _ _
  have hm4 : u4.locals.lookup (nm "m") = some (wv [a2, b2]) := (lk_set_ne _ _ (by decide)).trans (lk_set_self _ _ _)
  have hSwM : SwM s0 Γ0 p0 SLOT IDX A B C D T1.base a2 b2 Γ1 u4 := by
    refine ⟨hsl4, hix4, hnv4, htl4, hm4, hl4, Struct.trk_congr hH hT3 rfl rfl rfl rfl, ?_, hkeyS,
      ⟨T1, hT1m, rfl, hT1t⟩, fun ha0 => ?_⟩
    · show st3.globals.lookup (nm "bal_accounts") = _; rw [hgs3]; exact hb
    · have hf := hFit3 Γ1 hGe2 T1.base SLOT rfl ⟨T1, hT1m, rfl, hT1t⟩ _ rfl a2 b2 rfl ha0
      have hvk : valK tHTl32 = .ptr tLSTc := by decide
      rw [hvk] at hf; exact hf
  -- 5. `if m.0 == 0 { l = lst_new(40, 2); htab_set(t, slot, l) } else { l = m.1 }`
  have hIfAm : AmortHp σ guestCtx (fun t => t = u4)
      (.ite (.cmp .equal (.rfield 0 (lv (nm "m"))) (cw 0))
        (.seq (.call (some (some (.local, nm "l"), none)) (nm "lst_new") [cw 40, cw 2])
          (callD (nm "htab_set") [lv (nm "t"), lv (nm "slot"), lv (nm "l")]))
        (.assign .local (nm "l") (.rfield 1 (lv (nm "m")))))
      (max 0 0)
      (max ((1 + 6 + 0) + (1 + Htab.bSetFast + 0)) 0) := by
    refine (amhp_ite (B1n := 0) (B1a := (1 + 6 + 0) + (1 + Htab.bSetFast + 0)) ?_ amhp_assign_local).mono le_rfl le_rfl
    have hNewCost : Inv.CostP σ guestCtx (fun t => t = u4 ∧ CondTrue t (.cmp .equal (.rfield 0 (lv (nm "m"))) (cw 0)))
        (.call (some (some (.local, nm "l"), none)) (nm "lst_new") [cw 40, cw 2]) (1 + 6 + 0) :=
      Inv.costP_call (Bh := 0) (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost cc_lst_new)
        (fun _ _ _ _ _ _ => trivial) (by intro _ _ _ _ h; cases h)
    have hNewHoare : Hoare σ guestCtx (fun t => t = u4 ∧ CondTrue t (.cmp .equal (.rfield 0 (lv (nm "m"))) (cw 0)))
        (.call (some (some (.local, nm "l"), none)) (nm "lst_new") [cw 40, cw 2])
        (fun r t => r = none ∧ HeapFresh u4 pT t ∧ hpOf u4 + 24 ≤ hpOf t ∧
          t.locals.lookup (nm "t") = some (.val (.word T1.base)) ∧
          t.locals.lookup (nm "slot") = some (.val (.word SLOT)) ∧
          ∃ w, t.locals.lookup (nm "l") = some (.val (.word w))) := by
      refine hoare_callA (heapFresh_lst_new.and lst_new_alloc24') fun s _ ⟨hs, _⟩ vs' hvs' cal v' st ⟨hSpec, hAl24⟩ _ hval => ?_
      rcases hs.symm with rfl
      obtain ⟨wl, rfl⟩ := valid_word hl4 hval
      rw [evs_cons (ev_cw _ 40) (evs_cons (ev_cw _ 2) evs_nil)] at hvs'; cases hvs'
      have hpe4 : ptrsOf (callEntryStateHOLFinite u4 cal) = some pT := (Frames.ptrsOf_congr rfl).trans hp4
      have hhf := hSpec _ _ rfl pT hpe4 hordT _ rfl
      have h24 := (hAl24 pT hpe4 hordT _ rfl).1
      have hgl_eq : (setKvarHOLFinite .local (nm "l") (.val (.word wl)) { st with locals := u4.locals }).globals = st.globals := rfl
      have hgl_u4 : (callEntryStateHOLFinite u4 cal).globals = u4.globals := rfl
      rw [Stage4.hpOf_congr_glob hgl_u4] at h24
      exact ⟨rfl, heapFresh_congr (u' := setKvarHOLFinite .local (nm "l") (.val (.word wl)) { st with locals := u4.locals })
          rfl rfl rfl rfl (heapFresh_trans (heapFresh_refl hp4 hordT) hp4 hhf),
        by rw [Stage4.hpOf_congr_glob hgl_eq]; exact h24,
        (lk_set_ne _ _ (by decide)).trans htl4, (lk_set_ne _ _ (by decide)).trans hsl4,
        wl, lk_set_self _ _ _⟩
    have hSetCost : Inv.CostP σ guestCtx
        (fun t => HeapFresh u4 pT t ∧ hpOf u4 + 24 ≤ hpOf t ∧
          t.locals.lookup (nm "t") = some (.val (.word T1.base)) ∧
          t.locals.lookup (nm "slot") = some (.val (.word SLOT)) ∧
          ∃ w, t.locals.lookup (nm "l") = some (.val (.word w)))
        (callD (nm "htab_set") [lv (nm "t"), lv (nm "slot"), lv (nm "l")])
        (1 + Htab.bSetFast + 0) := by
      refine Inv.costP_callD (Htab.htab_set_cost_fast (σ := σ)) ?_
      intro s _ ⟨hhf, _, htl, hsl', wl, hll⟩ vs' hvs' cal
      obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs'
      obtain ⟨a2', r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
      obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
      rw [evs_nil] at hr3; cases hr3
      rw [lp_ev_lv htl] at ha1; rw [lp_ev_lv hsl'] at ha2; rw [lp_ev_lv hll] at ha3
      cases ha1; cases ha2; cases ha3
      have hGs : G guestC (guestHooksR (σ := σ)) Γ1 s := heapFresh_G hG4 hp4 hhf
      exact Htab.newLeafPre_of_G (htabHooks_guestR (σ := σ))
        (Struct.G_congr (s := s) hH rfl rfl rfl rfl hGs) hT1m rfl hko
    have hSeqCost : Inv.CostP σ guestCtx (fun t => t = u4 ∧ CondTrue t (.cmp .equal (.rfield 0 (lv (nm "m"))) (cw 0)))
        (.seq (.call (some (some (.local, nm "l"), none)) (nm "lst_new") [cw 40, cw 2])
          (callD (nm "htab_set") [lv (nm "t"), lv (nm "slot"), lv (nm "l")]))
        ((1 + 6 + 0) + (1 + Htab.bSetFast + 0)) :=
      Inv.costP_seq hNewCost (hoare_post hNewHoare fun _ _ _ _ h _ => h.2) hSetCost
    intro s hs hP hg
    have hc := hSeqCost s hs hP hg
    clear hSeqCost hSetCost hNewCost hGetAm
    refine ⟨fun hN => ?_, fun _ => amhp_abort_arith' hc⟩
    rw [evaluateHOLFiniteState_eq_evaluate_def] at hN hg ⊢; dsimp only at hN hg ⊢
    cases h1 : evaluateHOLFiniteState s (.call (some (some (.local, nm "l"), none)) (nm "lst_new") [cw 40, cw 2]) with
    | mk r1 t1 =>
      rw [h1] at hN hg; dsimp only at hN hg ⊢
      cases r1 with
      | some rv =>
        have hPost := hNewHoare s hs hP (by rw [h1]; rcases hN with h0 | ⟨_, h0⟩ <;> rw [h0] <;> trivial)
        rw [h1] at hPost; cases hPost.1
      | none =>
        have hPost := hNewHoare s hs hP (by rw [h1]; trivial)
        rw [h1] at hPost; dsimp only at hPost
        obtain ⟨_, hhf1, h24, _⟩ := hPost
        obtain ⟨p1, hp1, hord1, -⟩ := hhf1
        have ht1_ctx : InCtx t1 guestCtx := by
          have := inCtx_eval hs (.call (some (some (.local, nm "l"), none)) (nm "lst_new") [cw 40, cw 2])
          rw [h1] at this; exact this
        have hmono := Stage4.hpMono_prog (htabSet_hpMonoB' _ _ _) t1 ht1_ctx (Stage4.hpState_of_ptrs hp1 hord1.2.1) hg
        obtain ⟨pfin, hpfin, hpfin_le⟩ := Stage4.hpState_ptrs hmono.1
        have h24_fin : hpOf s + 24 ≤ hpOf (evaluateHOLFiniteState t1 (callD (nm "htab_set") [lv (nm "t"), lv (nm "slot"), lv (nm "l")])).2 := by
          rw [hP.1]; exact le_trans h24 hmono.2
        have hdrop : hpPotPure (evaluateHOLFiniteState t1 (callD (nm "htab_set") [lv (nm "t"), lv (nm "slot"), lv (nm "l")])).2 + hpU_pure * 24 ≤ hpPotPure s := by
          unfold hpPotPure; rw [← Nat.mul_add]
          exact Nat.mul_le_mul_left _ (by rw [hpOf_of hpfin] at h24_fin ⊢; omega)
        rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq _ _)] at hc
        dsimp only at hc ⊢
        rw [h1] at hc
        dsimp only at hc
        exact amhp_pay_arith' hc bSwNew_le_24_hpU' hdrop
  refine amhp_seq (R := SwC s0 Γ0 p0 IDX A B C D) hIfAm ?_ ?_
  · refine hoare_ite ?_ ?_
    · exact hoare_post (hoare_pre (Bal.sw_new hord0 hL0) (fun s _ ⟨hs, _⟩ => ⟨Γ1, hs ▸ hSwM⟩))
        (fun _ _ _ _ h _ => h.2)
    · refine Spec.hoare_assign fun s _ ⟨hs, hce⟩ v hv _ => ?_
      subst s
      have ha0 : a2 ≠ 0 := by
        obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hce
        rw [ev_rfield_wv (ws := [a2, b2]) (by rw [ev_lv]; exact hm4) (i := 0) (by simp)] at hx; cases hx
        rw [ev_cw] at hy; cases hy
        intro h0; subst h0; simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL] at hxy
      have hv' : v = .val (.word b2) := by
        have := ev_rfield_wv (ws := [a2, b2]) (by rw [ev_lv]; exact hm4) (i := 1) (by simp)
        rw [this] at hv; exact (Option.some.inj hv).symm
      subst hv'
      obtain ⟨L, hL, hLb, hLt⟩ := hSwM.2.2.2.2.2.2.2.2.2.2 ha0
      intro _
      exact ⟨(lk_set_ne _ _ (by decide)).trans hix4, (lk_set_ne _ _ (by decide)).trans hnv4,
        Γ1, b2, lk_set_self _ _ _, Struct.trk_congr hH hSwM.2.2.2.2.2.2.1 rfl rfl rfl rfl,
        hSwM.2.2.2.2.2.2.2.1, L, hL, hLb, hLt⟩
  -- 6. e = lst_upsert_idx(l, 40, idx) — `HasTripleFP` transfers directly via `hT'.2.2.2.1 : Ext Γ0 Γ'`!
  refine (amhp_decCall (Bkn := 0 + 0) (Bka := 0 + 0) (upsert40_amhp_N (σ := σ) (lst40CapXY_le X Y)) ?_ (funSpec_true _) ?_).mono le_rfl le_rfl
  · intro s _ ⟨hix', _, Γ', LB, hll', hT', _, L, hL', hLb', hLt'⟩ vs' hvs' cal'
    rw [evs_cons (lp_ev_lv hll') (evs_cons (ev_cw _ 40) (evs_cons (lp_ev_lv hix') evs_nil))] at hvs'
    cases hvs'
    have hGs : G guestC (guestHooksR (σ := σ)) Γ' (callEntryStateHOLFinite s cal') :=
      Struct.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hT')
    have hFP' : HasTripleFP OW CIN X Y Γ' := hasTripleFP_ext (Struct.trk_ext hT') hFP0
    exact ⟨Γ', L, IDX, hGs, hL', hLt', lst40_len_le_FP hGs hFP' hL' hLt', by rw [hLb']⟩
  · intro _ _ _ _ _ _ _ _ _ _
    exact (amhp_seq (R := fun _ => True)
      (amhp_of_cost_pure (Inv.costP_of_cost (cost_store (.op .add [lv (nm "e"), cw 8]) (lv (nm "new_value")))) fun t _ _ _ => by
        rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
        split; swap; · rfl
        split; swap; · rfl
        split <;> rfl)
      (fun _ _ _ _ _ => trivial)
      amhp_return).mono (by omega) (by omega)

private theorem rsTail_cost_XY {OW CIN : BitVec 64} {X Y : Nat} {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs}
    (hG0 : G guestC (guestHooksR (σ := σ)) Γ0 s0) (hp0 : ptrsOf s0 = some p0)
    (hFP0 : HasTripleFP OW CIN X Y Γ0)
    {a2 b2 TB SLOT IDX : BitVec 64} :
    Inv.CostP σ guestCtx (RsT s0 Γ0 p0 a2 b2 TB SLOT IDX) rsTail
      ((1 + bBlr40GN (lst40CapXY X Y) + 0) + (max (1 + Htab.bDelFast + 0) 0 + 0)) := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  obtain ⟨q0, hq0, hord0, hL0, -⟩ := id hG0
  rw [hp0] at hq0; cases hq0
  unfold rsTail
  refine Inv.costP_seq (R := RsA s0 Γ0 p0 TB SLOT) ?_ ?_ ?_
  · refine Inv.costP_callD (blr40_cost_G_N (σ := σ) (lst40CapXY_le X Y)) ?_
    rintro s _ ⟨hsl, _, _, hli, Γ, hT, _, _, L, hL, hLb, hLt⟩ vs hvs cal
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
    obtain ⟨a2', r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
    rw [evs_nil] at hr3; cases hr3
    rw [ev_rfield_wv (ws := [a2, b2]) (by rw [ev_lv]; exact hsl) (i := 1) (by simp)] at ha1; cases ha1
    rw [ev_cw] at ha2; cases ha2
    rw [Mpt.Leaves.ev_lv' hli] at ha3; cases ha3
    have hGs : G guestC (guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s cal) :=
      Struct.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hT)
    have hFP' : HasTripleFP OW CIN X Y Γ := hasTripleFP_ext (Struct.trk_ext hT) hFP0
    exact ⟨Γ, L, IDX, hGs, hL, hLt, lst40_len_le_FP hGs hFP' hL hLt, by rw [hLb]; rfl⟩
  · refine hoare_post (Q := fun r t => r = none ∧ RsA s0 Γ0 p0 TB SLOT t) ?_ (fun _ _ _ _ h _ => h.2)
    refine hoare_callD (FunSpec.and (sumRel_fun (sumSpec_bal_list_remove_idx (σ := σ) (X := guestCtx)
      (H := guestHooksR) hF lstHooks_guestR)) (FunSpec.and (Frames.funSpec_dom _)
      (funSpec_bal_gw hF.hX (g := nm "bal_accounts") (by simp) (f := nm "bal_list_remove_idx")
        blr_gw_ok))) ?_
    rintro s hs ⟨hsl, hlt, hls, hli, Γ, hT, hb, ⟨T', hT', hT'b, hT't⟩, L, hL, hLb, hLt⟩ vs hvs callee v st
      ⟨hS, ⟨hd, hbe⟩, hgw⟩ hst
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
    obtain ⟨a2', r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
    rw [evs_nil] at hr3; cases hr3
    rw [ev_rfield_wv (ws := [a2, b2]) (by rw [ev_lv]; exact hsl) (i := 1) (by simp)] at ha1; cases ha1
    rw [ev_cw] at ha2; cases ha2
    rw [Mpt.Leaves.ev_lv' hli] at ha3; cases ha3
    have hT0 := hT
    obtain ⟨pT, hpT, hmT, hxT, hnfT, hGT, -⟩ := hT0
    obtain ⟨qT, hqT, hordT, hLayT, -⟩ := hGT
    rw [hpT] at hqT; cases hqT
    obtain ⟨Γ1, pp, pp', hc, -, hT2⟩ := call_cs hH hT hord0 hL0 (sg := luSig) (Pre := LuPre)
      (PW' := fun _ _ Γ a => BalLaPW Γ a) (Q := fun _ _ _ _ _ _ => True)
      (vs := [.val (.word b2), .val (.word (BitVec.ofNat 64 40)), .val (.word IDX)])
      (r := .returned v) (callee := callee) (st := st) hS (by simp [Good]) (by simp [Abortive])
      ⟨pT, hpT, argsOK_any3⟩
      ⟨L, hL, by rw [hLt]; decide, IDX, by rw [← hLb, hLt]; rfl⟩ (fun g _ => by simp [luSig])
      (fun y hy => absurd hy argCells_any3)
      (fun y hpc hpw => pw_of_la hord0 hL0 hT hpc hpw) hd hbe
    obtain ⟨T1, hT1, hT1b, hT1t, -⟩ := hc.2.2.2.1 T' hT'
    exact ⟨rfl, Γ1, Struct.trk_congr hH hT2 rfl rfl rfl rfl, hlt, hls,
      T1, hT1, hT1b.trans hT'b, hT1t.trans hT't⟩
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
  refine Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)
  refine Inv.costP_callD (Htab.htab_del_cost_fast (σ := σ)) ?_
  intro s _ ⟨⟨Γ, hT, htl, hsl, T', hT', hT'b, hT't⟩, _⟩ vs hvs cal
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
  obtain ⟨a2', r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2; cases hr2
  rw [lp_ev_lv htl] at ha1; rw [lp_ev_lv hsl] at ha2; cases ha1; cases ha2
  exact Htab.findPre_of_G (htabHooks_guestR (σ := σ))
    (Struct.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hT)) hT' hT'b
    (by rw [hT't]; exact hkOf_of_tab (by decide))

private theorem rsMid_cost_XY {OW CIN : BitVec 64} {X Y : Nat} {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs}
    (hG0 : G guestC (guestHooksR (σ := σ)) Γ0 s0) (hp0 : ptrsOf s0 = some p0)
    (hFP0 : HasTripleFP OW CIN X Y Γ0)
    {TB SLOT IDX : BitVec 64} :
    Inv.CostP σ guestCtx (RsM s0 Γ0 p0 TB SLOT IDX) rsMid
      (1 + Htab.bGetFast + (max 0 0 + ((1 + bBlr40GN (lst40CapXY X Y) + 0) + (max (1 + Htab.bDelFast + 0) 0 + 0)))) := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  unfold rsMid
  refine Band.costP_decCall (Htab.htab_get_cost_fast (σ := σ)) ?_
    (FunSpec.and (funSpec_get_j (σ := σ) hF.hX) (funSpec_get_fits (σ := σ) (th := tHTl32) (by decide))) ?_
  · intro s _ ⟨htl, hls, hli, Γ, hT, hb, T', hT', hT'b, hT't⟩ vs hvs cal
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    rw [Mpt.Leaves.ev_lv' htl] at ha1; rw [Mpt.Leaves.ev_lv' hls] at ha2; cases ha1; cases ha2
    exact Htab.findPre_of_G (htabHooks_guestR (σ := σ))
      (Struct.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hT)) hT' hT'b
      (by rw [hT't]; exact hkOf_of_tab (by decide))
  intro s _ hs vs hvs callee v st ⟨⟨hm, hgl, hd, hbe, hRet⟩, hFit⟩ _ hsh
  obtain ⟨htl, hls, hli, Γ, hT, hb, T', hT', hT'b, hT't⟩ := hs
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2; cases hr2
  rw [Mpt.Leaves.ev_lv' htl] at ha1; cases ha1
  rw [Mpt.Leaves.ev_lv' hls] at ha2; cases ha2
  obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' (k := 2) (by
    have := (shapeEqHOL_eq_true _ _).mp hsh; exact (shapeEqHOL_eq_true _ _).mpr this)
  match ws, hws with
  | [a2, b2], _ =>
  have hgs : st.globals = s.globals := AllocImpl.hfm_ext (funext hgl)
  have hGe : G guestC (guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s callee) :=
    Struct.G_congr (s := s) hH rfl rfl rfl rfl (Struct.trk_G hT)
  set u3 := setVarHOLFinite (nm "sl") (wv [a2, b2]) { st with locals := s.locals } with hu3
  have hT3 : Struct.Trk guestC (guestHooksR (σ := σ)) Γ0 s0 p0 (balPW Γ0 s0 p0) Γ u3 :=
    Struct.trk_congr hH hT hm hgs hd hbe
  have hsl : u3.locals.lookup (nm "sl") = some (wv [a2, b2]) := lk_set_self _ _ _
  refine Inv.costP_seq (R := fun t => t = u3 ∧ a2 ≠ 0)
    (Inv.costP_of_cost (cost_ite (cost_return _) cost_skip)) ?_ ?_
  · refine Spec.hoare_ite (Spec.hoare_return fun t _ _ v' _ h => by cases h) ?_
    refine Spec.hoare_skip fun t _ ⟨ht, h0⟩ _ => ?_
    subst ht
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false h0
    rw [ev_rfield_wv (ws := [a2, b2]) (by rw [ev_lv]; exact hsl) (i := 0) (by simp)] at hx; cases hx
    rw [ev_cw] at hy; cases hy
    refine ⟨rfl, fun h0' => ?_⟩
    subst h0'; simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL] at hxy
  refine Inv.CostP.pre (rsTail_cost_XY hG0 hp0 hFP0 (a2 := a2) (b2 := b2) (TB := TB) (SLOT := SLOT) (IDX := IDX)) ?_
  rintro t _ ⟨rfl, ha0⟩
  have hfit := hFit Γ hGe TB SLOT rfl ⟨T', hT', hT'b, hT't⟩ _ rfl a2 b2 rfl ha0
  have hvk : valK tHTl32 = .ptr tLSTc := by decide
  rw [hvk] at hfit
  obtain ⟨L, hL, hLb, hLt⟩ := hfit
  refine ⟨hsl, (lk_set_ne _ _ (by decide)).trans htl, (lk_set_ne _ _ (by decide)).trans hls,
    (lk_set_ne _ _ (by decide)).trans hli, Γ, hT3, ?_, ⟨T', hT', hT'b, hT't⟩, L, hL, hLb, hLt⟩
  show st.globals.lookup (nm "bal_accounts") = s0.globals.lookup (nm "bal_accounts")
  rw [hgs]; exact hb

/-- Tight `remove_storage_write` under `HasTripleFP OW CIN X Y`. -/
theorem rsw_cost_XY {OW CIN : BitVec 64} {X Y : Nat} :
    Inv.CalleeCostP σ guestCtx (nm "remove_storage_write") (RswPreFP OW CIN X Y)
      (bRswTight_XY X Y) := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  intro vs body callee rs hl
  have hl' := hl
  rw [guestCtx_code] at hl'
  obtain ⟨rfl, -, A, B, C', rfl, sa, sb, sc, hA, hB, hC⟩ :=
    Spec.lookupCode_three code_remove_storage_write (by decide) (by decide) (by decide) hl'
  intro s0 hs0 ⟨hloc, Γ0, p0, hG0, hp0, ⟨ADDR, SLOT, IDX, hvs, ⟨T0, hT0, hT0t, hbal⟩⟩, hFP0⟩ hg0
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  have hla : s0.locals.lookup (nm "addr") = some (.val (.word ADDR)) := by rw [hloc]; exact hA
  have hls : s0.locals.lookup (nm "slot") = some (.val (.word SLOT)) := by rw [hloc]; exact hB
  have hli : s0.locals.lookup (nm "idx") = some (.val (.word IDX)) := by rw [hloc]; exact hC
  obtain ⟨q0, hq0, hord0, hL0, -⟩ := id hG0
  rw [hp0] at hq0; cases hq0
  have hbal' : s0.globals.lookup (nm "bal_accounts") = some (.val (.word T0.base)) :=
    AllocImpl.lookup_of_gword hbal
  suffices H : Inv.CostP σ guestCtx (fun s => s = s0) rsBody (bRswTight_XY X Y) from H s0 hs0 rfl hg0
  unfold rsBody bRswTight_XY
  refine Band.costP_decCall (Htab.htab_get_cost_fast (σ := σ)) ?_
    (FunSpec.and (funSpec_get_j (σ := σ) hF.hX) (funSpec_get_fits (σ := σ) (th := tHTd20) (by decide))) ?_
  · intro s _ hs vs1 hvs1 cal1
    rcases hs.symm with rfl
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs1
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    unfold gBal at ha1; rw [Spec.ev_gv, hbal'] at ha1; cases ha1
    rw [Mpt.Leaves.ev_lv' hla] at ha2; cases ha2
    exact Htab.findPre_of_G (htabHooks_guestR (σ := σ))
      (Struct.G_congr (s := s0) hH rfl rfl rfl rfl hG0) hT0 rfl (by rw [hT0t]; exact hkOf_of_tab (by decide))
  intro s _ hs vs1 hvs1 callee1 v1 st1 ⟨⟨hm1, hgl1, hd1, hbe1, _⟩, hFit1⟩ _ hsh1
  rcases hs.symm with rfl
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs1
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2; cases hr2
  unfold gBal at ha1; rw [Spec.ev_gv, hbal'] at ha1; cases ha1
  rw [Mpt.Leaves.ev_lv' hla] at ha2; cases ha2
  obtain ⟨ws, hws, rfl⟩ := eq_wv_of_shapeEq' (k := 2) (by
    have := (shapeEqHOL_eq_true _ _).mp hsh1; exact (shapeEqHOL_eq_true _ _).mpr this)
  match ws, hws with
  | [a1', b1'], _ =>
  have hgs1 : st1.globals = s0.globals := AllocImpl.hfm_ext (funext hgl1)
  have hGe0 : G guestC (guestHooksR (σ := σ)) Γ0 (callEntryStateHOLFinite s0 callee1) :=
    Struct.G_congr (s := s0) hH rfl rfl rfl rfl hG0
  set u1 := setVarHOLFinite (nm "m") (wv [a1', b1']) { st1 with locals := s0.locals } with hu1
  have hT1 : Struct.Trk guestC (guestHooksR (σ := σ)) Γ0 s0 p0 (balPW Γ0 s0 p0) Γ0 u1 :=
    Struct.trk_congr hH (Struct.trk_refl hG0 hp0) hm1 hgs1 hd1 hbe1
  have he1 : u1.locals.lookup (nm "m") = some (wv [a1', b1']) := lk_set_self _ _ _
  have hls1 : u1.locals.lookup (nm "slot") = some (.val (.word SLOT)) := (lk_set_ne _ _ (by decide)).trans hls
  have hli1 : u1.locals.lookup (nm "idx") = some (.val (.word IDX)) := (lk_set_ne _ _ (by decide)).trans hli
  refine Inv.costP_seq (R := fun t => t = u1 ∧ a1' ≠ 0)
    (Inv.costP_of_cost (cost_ite (cost_return _) cost_skip)) ?_ ?_
  · refine Spec.hoare_ite (Spec.hoare_return fun t _ _ v' _ h => by cases h) ?_
    refine Spec.hoare_skip fun t _ ⟨ht, h0⟩ _ => ?_
    subst ht
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false h0
    rw [ev_rfield_wv (ws := [a1', b1']) (by rw [ev_lv]; exact he1) (i := 0) (by simp)] at hx; cases hx
    rw [ev_cw] at hy; cases hy
    refine ⟨rfl, fun h0' => ?_⟩
    subst h0'; simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL] at hxy
  refine Inv.costP_dec fun u' _ ⟨hu', ha10⟩ v hv _ => ?_
  rcases hu' with rfl
  have hfit1 := hFit1 Γ0 hGe0 T0.base ADDR rfl ⟨T0, hT0, rfl, hT0t⟩ _ rfl a1' b1' rfl ha10
  have hvk1 : valK tHTd20 = .ptr tAD := by decide
  rw [hvk1] at hfit1
  obtain ⟨o, ho, hob, hot⟩ := hfit1
  have hv' : v = .val (.word (MemSafe.rd u1.memory (b1' + BitVec.ofNat 64 0))) := by
    have hld := ev_rfield_wv (ws := [a1', b1']) (by rw [ev_lv]; exact he1) (i := 1) (by simp)
    exact lp_ev_ld (ev_add2 hld (ev_cw _ 0)) hv
  have hG1 := Struct.trk_G hT1
  obtain ⟨q1, hq1, hord1, hLay1, hFl1, -⟩ := hG1
  have hsz : 8 * 0 + 8 ≤ o.size := by
    have := (hLay1.1 o ho).2.2.2.1; rw [hot] at this
    have h40 : (guestC.ty tAD).minSz = 40 := by decide
    omega
  have hfit2 := hFl1 o ho 0 hsz
  rw [hot, show (guestC.ty tAD) = adTy from rfl] at hfit2
  have hs0' : adTy.slot 0 = .ptr tHTl32 := by decide
  rw [hs0'] at hfit2
  obtain ⟨T1, hT1m, hT1b, hT1t⟩ := hfit2
  have hcell : o.cell 0 = b1' + BitVec.ofNat 64 0 := by unfold Obj.cell; rw [hob]
  rw [hcell] at hT1b; rw [← hT1b] at hv'; subst hv'
  refine Inv.CostP.pre (rsMid_cost_XY hG0 hp0 hFP0 (TB := T1.base) (SLOT := SLOT) (IDX := IDX)) ?_
  rintro t _ rfl
  refine ⟨lk_set_self _ _ _, (lk_set_ne _ _ (by decide)).trans hls1, (lk_set_ne _ _ (by decide)).trans hli1,
    Γ0, Struct.trk_congr hH hT1 rfl rfl rfl rfl, ?_, T1, hT1m, rfl, hT1t⟩
  show st1.globals.lookup (nm "bal_accounts") = s0.globals.lookup (nm "bal_accounts")
  rw [hgs1]

end InitECandidate.Solver.Tight2
