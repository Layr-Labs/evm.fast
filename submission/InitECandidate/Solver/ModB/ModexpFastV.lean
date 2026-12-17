import InitECandidate.Solver.ModB.Pre
import InitECandidate.Solver.Divm.BnModFastV
import InitECandidate.Solver.Divm.DDV
import InitECandidate.Solver.Spec.Inv.Alloc
import InitECandidate.Solver.MemSafe.Bn.FromBe
import InitECandidate.Solver.MemSafe.Bn2.Mod
import InitECandidate.Solver.MemSafe.Bn2.Mul
import InitECandidate.Solver.MemSafe.Mod.Max
import InitECandidate.Solver.MemSafe.Helpers.GuestCtx

/-!
# Fast `modexp` and `pre_modexp` using `Divm.BnModFastV`

Using `Spec.Inv.funSpec_alloc` on `pre_modexp`'s `mp = alloc(...)` and `modexp`'s
consecutive `md, bd, base, r, prod, q, un, vn` allocations:
1. All `modexp` scratch buffers are ordered monotonically below `heapEnd < scratchEnd`,
   with `md + 8*nmd + 8 ≤ bd` and `un + 8*big + 16 ≤ vn`;
2. `bn_from_be(mp, mlen, md)` fills `md[0..nmd)` with `< 2^32` digits (`bn_from_be_lt32`),
   so `digits_len(md, nmd)` returning `n ≥ 1` ensures `(rd mem (md + (n - 1)*8)).toNat % 2^32 ≠ 0`;
3. Every call to `bn_from_be(bp, blen, bd)`, `bn_mod`, `bn_mul`, `memcpy`, `be_top_bit`
   preserves `rd mem (md + (n - 1)*8)` via existing `FootSpec`s;
4. Every `bn_mod` call satisfies `Divm.BnModFastV.PreBmV`, dropping `bn_mod` from `2.615 × 10^12`
   to `~5.68 × 10^5` ticks (`4.6 million×`) and `pre_modexp` from `4.3224 × 10^16` to `1.8 × 10^12`
   (`24,000×` smaller, `140×` below `pre_p256verify`!).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 2000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.ModB.ModexpFastV
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv (rd Mem upd rd_upd store_word heapEnd hpN funSpec_alloc allocH_nat)
open InitECandidate.Solver.MemSafe (Overlap ModifiesOnly scratchEnd)
open InitECandidate.Solver.MemSafe.Bn (fromBeBody code_bn_from_be fbZeroIter fbOrIter fbValE fbWE
  dN' nbN ndN iN' kN wN pN toNat_addMul8 toNat_inc toNat_subsub toNat_lsr2 ev_lsr2 guard_lt2)
open InitECandidate.Solver.MemSafe.Mod ModexpLocalRules ModexpGuardedCost
open InitECandidate.Solver.ModB (tc callC quarter s256 mulP L0 Lr Lt hold_tail keep_gen mxC t_pos
  dl_v tb_v MxPre)
open InitECandidate.Solver.Divm.BnModFastV (PreBmV bmPriceV bm_callee_V)

variable {σ : Type}

/-! ## 1. `bn_from_be` produces `< 2 ^ 32` limbs -/

private def Digits32 (D : BitVec 64) (bound : Nat) (m : Mem) : Prop :=
  ∀ j, j < bound → (rd m (D + BitVec.ofNat 64 (8 * j))).toNat < 2 ^ 32

private theorem addr_eq_8j {D I : BitVec 64} (h : I.toNat < 2 ^ 60) :
    D + I * BitVec.ofNat 64 8 = D + BitVec.ofNat 64 (8 * I.toNat) := by
  congr 1
  apply BitVec.eq_of_toNat_eq
  rw [BitVec.toNat_mul, BitVec.toNat_ofNat, BitVec.toNat_ofNat]
  rw [Nat.mod_eq_of_lt (by omega : 8 < 2 ^ 64), Nat.mod_eq_of_lt (by omega),
      Nat.mod_eq_of_lt (by omega)]
  ring

private theorem addr_ne_8j {D : BitVec 64} {j k : Nat} (hj : j < 2 ^ 60) (hk : k < 2 ^ 60) (hne : j ≠ k) :
    D + BitVec.ofNat 64 (8 * j) ≠ D + BitVec.ofNat 64 (8 * k) :=
  InitECandidate.Solver.Divm.VTop.add_ne_add (by
    simp only [BitVec.toNat_ofNat]
    rw [Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
    omega)

private theorem ev_fbValE_lt32 {s : PanSemStateFiniteExact 64 σ} {W K : BitVec 64} {v : ValueHOL 64}
    (hw : s.locals.lookup wN = some (.val (.word W)))
    (hk : s.locals.lookup kN = some (.val (.word K)))
    (hcur : (rd s.memory W).toNat < 2 ^ 32)
    (hv : ev s fbValE = some v) :
    ∃ x : BitVec 64, v = .val (.word x) ∧ x.toNat < 2 ^ 32 := by
  unfold fbValE at hv
  obtain ⟨a, b, ha, hb, rfl⟩ := InitECandidate.Solver.Divm.VTop.ev_or2_inv hv
  have ha' := InitECandidate.Solver.Divm.VTop.ev_ld' (ev_lw hw) ha
  simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at ha'
  subst ha'
  obtain ⟨x1, y1, h1, h2, z, hz, hza⟩ := Spec.Inv.ev_shift_inv hb
  obtain ⟨bw, hbw, hblt⟩ := ev_loadByte_word h1
  simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hbw
  subst hbw
  have hsh : ev s (.panop .mul [.op .and [lv kN, cw 3], cw 8]) =
      some (.val (.word ((K &&& BitVec.ofNat 64 3) * BitVec.ofNat 64 8))) :=
    ev_mul2 (InitECandidate.Solver.Divm.ev_and2' (ev_lw hk) (ev_cw s 3)) (ev_cw s 8)
  rw [hsh] at h2; cases h2
  set y1 : BitVec 64 := (K &&& BitVec.ofNat 64 3) * BitVec.ofNat 64 8
  have hka : (K &&& BitVec.ofNat 64 3).toNat < 4 := by
    rw [BitVec.toNat_and, show (BitVec.ofNat 64 3).toNat = 2 ^ 2 - 1 from rfl,
        Nat.and_two_pow_sub_one_eq_mod]
    exact Nat.mod_lt _ (by decide)
  have hy1 : y1.toNat ≤ 24 := by
    change ((K &&& BitVec.ofNat 64 3) * BitVec.ofNat 64 8).toNat ≤ 24
    rw [BitVec.toNat_mul, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by decide : 8 < 2 ^ 64),
        Nat.mod_eq_of_lt (by omega)]
    omega
  change wordShiftHOL .lsl x1 y1.toNat = some z at hz
  simp only [wordShiftHOL, show ¬ (y1.toNat ≠ 0 ∧ 64 ≤ y1.toNat) by omega, if_false, Option.some.injEq] at hz
  simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hza
  rw [hza, ← hz]
  refine ⟨_, rfl, ?_⟩
  have hlt_sh : (x1 <<< y1.toNat).toNat < 2 ^ 32 := by
    rw [BitVec.toNat_shiftLeft, Nat.shiftLeft_eq]
    have hpow : 2 ^ y1.toNat ≤ 2 ^ 24 := Nat.pow_le_pow_right (by decide) hy1
    have hmul : x1.toNat * 2 ^ y1.toNat < 2 ^ 32 := by
      have : x1.toNat * 2 ^ y1.toNat ≤ 255 * 2 ^ 24 := Nat.mul_le_mul (by omega) hpow
      omega
    rw [Nat.mod_eq_of_lt (by omega : x1.toNat * 2 ^ y1.toNat < 2 ^ 64)]
    exact hmul
  rw [BitVec.toNat_or, BitVec.toNat_or]
  have h0 : (0#64 : BitVec 64).toNat = 0 := rfl
  rw [h0, Nat.or_zero]
  exact Nat.or_lt_two_pow hcur hlt_sh

theorem bn_from_be_lt32 :
    FunSpec σ guestCtx (nm "bn_from_be") (fun vs _ r t => ∀ v, r = .returned v →
      ∀ (Av : ValueHOL 64) (N D : BitVec 64), vs = [Av, .val (.word N), .val (.word D)] →
        N.toNat ≤ 1024 →
        ∀ j, j < (N.toNat + 3) / 4 → (rd t.memory (D + BitVec.ofNat 64 (8 * j))).toNat < 2 ^ 32) := by
  refine funSpec_of_hoare (R := fun vs _ _ t =>
      ∀ (Av : ValueHOL 64) (N D : BitVec 64), vs = [Av, .val (.word N), .val (.word D)] →
        N.toNat ≤ 1024 →
        ∀ j, j < (N.toNat + 3) / 4 → (rd t.memory (D + BitVec.ofNat 64 (8 * j))).toNat < 2 ^ 32) ?_
  intro vs body callee rs hl s0 _ hloc
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, Pv, Nv, Dv, rfl, hP', hN', hD', hlp, hln, hld⟩ :=
    Spec.lookupCode_three code_bn_from_be (by decide) (by decide) (by decide) hl
  obtain ⟨N, rfl⟩ := Spec.val_of_shapeEq_one hN'
  obtain ⟨D, rfl⟩ := Spec.val_of_shapeEq_one hD'
  by_cases hN1024 : N.toNat ≤ 1024
  swap
  · intro s _ _ _ _ _ Av' N' D' hvs hle
    simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
    obtain ⟨-, rfl, -⟩ := hvs
    exact absurd hle hN1024
  have hln0 : s0.locals.lookup nbN = some (.val (.word N)) := by rw [hloc]; exact hln
  have hld0 : s0.locals.lookup dN' = some (.val (.word D)) := by rw [hloc]; exact hld
  have hND : ((N + BitVec.ofNat 64 3) >>> (2 : Nat)).toNat = (N.toNat + 3) / 4 := by
    rw [toNat_lsr2, BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : 3 < 2 ^ 64),
        Nat.mod_eq_of_lt (by omega)]
  set ND : BitVec 64 := (N + BitVec.ofNat 64 3) >>> (2 : Nat)
  have hsh : wordShiftHOL .lsr (N + BitVec.ofNat 64 3) (BitVec.ofNat 64 2).toNat = some ND := by
    simp only [wordShiftHOL, show (BitVec.ofNat 64 2).toNat = 2 from rfl,
      show ¬ (2 ≠ 0 ∧ 64 ≤ 2) by decide, if_false]; rfl
  refine hoare_pre (P := fun s => s = s0) ?_ (fun _ _ h => h)
  unfold fromBeBody
  refine hoare_dec fun s1 _ hs1 v1 hv1 _ => ?_
  subst hs1
  rw [ev_shift (ev_add2 (ev_lw hln0) (ev_cw _ 3)) (ev_cw _ 2), hsh] at hv1; cases hv1
  refine hoare_dec fun s2 _ hs2 v2 hv2 _ => ?_
  subst hs2
  rw [ev_cw] at hv2; cases hv2
  -- Loop 1: zero `d[0..nd)`
  let IZ : PanSemStateFiniteExact 64 σ → Prop := fun t =>
    t.locals.lookup dN' = some (.val (.word D)) ∧
    t.locals.lookup nbN = some (.val (.word N)) ∧
    t.locals.lookup ndN = some (.val (.word ND)) ∧
    ∃ I : BitVec 64, t.locals.lookup iN' = some (.val (.word I)) ∧
      I.toNat ≤ ND.toNat ∧ Digits32 D I.toNat t.memory
  refine hoare_seq (R := fun r t => r = none ∧
      t.locals.lookup dN' = some (.val (.word D)) ∧
      t.locals.lookup nbN = some (.val (.word N)) ∧
      Digits32 D ND.toNat t.memory) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_pre (hoare_while (I := IZ) (fun _ h => h) ?_ ?_) ?_
    · unfold fbZeroIter
      refine hoare_seq (R := fun r t => r = none ∧
          t.locals.lookup dN' = some (.val (.word D)) ∧
          t.locals.lookup nbN = some (.val (.word N)) ∧
          t.locals.lookup ndN = some (.val (.word ND)) ∧
          ∃ I : BitVec 64, t.locals.lookup iN' = some (.val (.word I)) ∧
            I.toNat < ND.toNat ∧ Digits32 D (I.toNat + 1) t.memory) ?_
        (fun _ _ _ hr _ h => absurd h.1 hr) ?_
      · refine hoare_store fun t _ ⟨⟨hd, hn, hnd, I, hi, hle, hdig⟩, hc⟩ w v mem ha hv hst => ?_
        have hlt := guard_lt2 hi hnd hc
        rw [ev_add2 (ev_lw hd) (ev_mul2 (ev_lw hi) (ev_cw _ 8))] at ha; cases ha
        rw [ev_cw] at hv; cases hv
        rw [store_word hst]
        refine ⟨rfl, hd, hn, hnd, I, hi, hlt, fun j hj => ?_⟩
        show (rd (upd t.memory _ _) _).toNat < 2 ^ 32
        rw [addr_eq_8j (by omega), rd_upd]
        by_cases hje : j = I.toNat
        · subst hje; rw [if_pos rfl]; decide
        · rw [if_neg (addr_ne_8j (by omega) (by omega) hje)]; exact hdig j (by omega)
      · refine hoare_assign fun t _ ⟨_, hd, hn, hnd, I, hi, hlt, hdig⟩ v hv _ => ?_
        rw [ev_add2 (ev_lw hi) (ev_cw _ 1)] at hv; cases hv
        have hinc : (I + BitVec.ofNat 64 1).toNat = I.toNat + 1 := toNat_inc (by omega)
        have hI' : IZ (setVarHOLFinite iN' (.val (.word (I + 1#64))) t) :=
          ⟨by rw [lk_set_ne _ _ (by decide)]; exact hd,
           by rw [lk_set_ne _ _ (by decide)]; exact hn,
           by rw [lk_set_ne _ _ (by decide)]; exact hnd,
           I + 1#64, lk_set_self _ _ _, by omega, by rw [hinc]; exact hdig⟩
        refine ⟨fun _ => hI', ?_, ?_, ?_⟩ <;> simp
    · intro t _ ⟨hd, hn, hnd, I, hi, hle, hdig⟩ hc
      have hge : ND.toNat ≤ I.toNat := by
        have := Spec.cmp_val_false hc (ev_lw hi) (ev_lw hnd)
        simpa [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, BitVec.lt_def] using this
      have heq : I.toNat = ND.toNat := by omega
      exact ⟨rfl, hd, hn, heq ▸ hdig⟩
    · intro t _ ht; subst ht
      exact ⟨by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hld0,
        by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hln0,
        by rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _,
        0, lk_set_self _ _ _, by simp, fun j hj => by simp at hj⟩
  -- `i = 0`
  let IO : PanSemStateFiniteExact 64 σ → Prop := fun t =>
    t.locals.lookup dN' = some (.val (.word D)) ∧
    t.locals.lookup nbN = some (.val (.word N)) ∧
    Digits32 D ND.toNat t.memory ∧
    ∃ I : BitVec 64, t.locals.lookup iN' = some (.val (.word I)) ∧ I.toNat ≤ N.toNat
  refine hoare_seq (R := fun r t => r = none ∧ IO t) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_assign fun t _ ⟨_, hd, hn, hdig⟩ v hv _ => ?_
    rw [ev_cw] at hv; cases hv
    exact ⟨rfl, by rw [lk_set_ne _ _ (by decide)]; exact hd,
      by rw [lk_set_ne _ _ (by decide)]; exact hn, hdig, 0, lk_set_self _ _ _, by simp⟩
  -- Loop 2: OR bytes into `d[0..nd)`
  refine hoare_seq (R := fun r t => r = none ∧ Digits32 D ND.toNat t.memory) ?_
    (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_pre (hoare_while (I := IO) (fun _ h => h) ?_ (fun _ _ h _ => ⟨rfl, h.2.2.1⟩)) (fun _ _ h => h.2)
    unfold fbOrIter
    refine hoare_dec fun t _ ⟨⟨hd, hn, hdig, I, hi, hle⟩, hc⟩ vk hvk _ => ?_
    have hlt := guard_lt2 hi hn hc
    rw [ev_sub2 (ev_sub2 (ev_lw hn) (ev_cw _ 1)) (ev_lw hi)] at hvk; cases hvk
    set K := N - BitVec.ofNat 64 1 - I
    have hKv : K.toNat = N.toNat - 1 - I.toNat := toNat_subsub (by omega)
    set t1 := setVarHOLFinite kN (.val (.word K)) t
    have hd1 : t1.locals.lookup dN' = some (.val (.word D)) := by rw [lk_set_ne _ _ (by decide)]; exact hd
    have hn1 : t1.locals.lookup nbN = some (.val (.word N)) := by rw [lk_set_ne _ _ (by decide)]; exact hn
    have hi1 : t1.locals.lookup iN' = some (.val (.word I)) := by rw [lk_set_ne _ _ (by decide)]; exact hi
    have hk1 : t1.locals.lookup kN = some (.val (.word K)) := lk_set_self _ _ _
    refine hoare_pre (P := fun u => u = t1) ?_ (fun _ _ h => h)
    refine hoare_dec fun u _ hu vw hvw _ => ?_
    subst hu
    have hew : ev t1 fbWE = some (.val (.word (D + (K >>> (2 : Nat)) * BitVec.ofNat 64 8))) :=
      ev_add2 (ev_lw hd1) (ev_mul2 (ev_lsr2 hk1) (ev_cw _ 8))
    rw [hew] at hvw; cases hvw
    set W := D + (K >>> (2 : Nat)) * BitVec.ofNat 64 8
    set t2 := setVarHOLFinite wN (.val (.word W)) t1
    have hd2 : t2.locals.lookup dN' = some (.val (.word D)) := by rw [lk_set_ne _ _ (by decide)]; exact hd1
    have hn2 : t2.locals.lookup nbN = some (.val (.word N)) := by rw [lk_set_ne _ _ (by decide)]; exact hn1
    have hi2 : t2.locals.lookup iN' = some (.val (.word I)) := by rw [lk_set_ne _ _ (by decide)]; exact hi1
    have hk2 : t2.locals.lookup kN = some (.val (.word K)) := by rw [lk_set_ne _ _ (by decide)]; exact hk1
    have hw2 : t2.locals.lookup wN = some (.val (.word W)) := lk_set_self _ _ _
    have hW_eq : W = D + BitVec.ofNat 64 (8 * (K.toNat / 4)) := by
      have h1 := addr_eq_8j (D := D) (I := K >>> (2 : Nat)) (by rw [toNat_lsr2]; omega)
      rw [toNat_lsr2] at h1; exact h1
    have hcur : (rd t2.memory W).toNat < 2 ^ 32 := by
      show (rd t.memory W).toNat < 2 ^ 32
      rw [hW_eq]; exact hdig (K.toNat / 4) (by omega)
    refine hoare_pre (P := fun u => u = t2) ?_ (fun _ _ h => h)
    refine hoare_seq (R := fun r u => r = none ∧
        u.locals.lookup dN' = some (.val (.word D)) ∧
        u.locals.lookup nbN = some (.val (.word N)) ∧
        u.locals.lookup iN' = some (.val (.word I)) ∧
        Digits32 D ND.toNat u.memory) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    · refine hoare_store fun u _ hu a v mem ha hv hst => ?_
      subst hu
      rw [ev_lw hw2] at ha; cases ha
      obtain ⟨x, rfl, hx32⟩ := ev_fbValE_lt32 hw2 hk2 hcur hv
      rw [store_word hst]
      refine ⟨rfl, hd2, hn2, hi2, fun j hj => ?_⟩
      show (rd (upd t.memory W x) _).toNat < 2 ^ 32
      rw [hW_eq, rd_upd]
      by_cases hje : j = K.toNat / 4
      · subst hje; rw [if_pos rfl]; exact hx32
      · rw [if_neg (addr_ne_8j (by omega) (by omega) hje)]; exact hdig j hj
    · refine hoare_assign fun u _ ⟨_, hdu, hnu, hiu, hdigu⟩ v hv _ => ?_
      rw [ev_add2 (ev_lw hiu) (ev_cw _ 1)] at hv; cases hv
      have hinc : (I + BitVec.ofNat 64 1).toNat = I.toNat + 1 := toNat_inc (by omega)
      have hres : IO { setVarHOLFinite iN' (.val (.word (I + 1#64))) u with
          locals := ((setVarHOLFinite iN' (.val (.word (I + 1#64))) u).locals.resVarEq
            (wN, t1.locals.lookup wN)).resVarEq (kN, t.locals.lookup kN) } :=
        ⟨by rw [lookup_resVarEq_ne _ _ (by decide), lookup_resVarEq_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hdu,
         by rw [lookup_resVarEq_ne _ _ (by decide), lookup_resVarEq_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hnu,
         hdigu, I + 1#64,
         by rw [lookup_resVarEq_ne _ _ (by decide), lookup_resVarEq_ne _ _ (by decide)]; exact lk_set_self _ _ _,
         by omega⟩
      refine ⟨fun _ => hres, ?_, ?_, ?_⟩ <;> simp
  · refine hoare_return fun t _ ⟨_, hdig⟩ _ _ _ _ Av' N' D' hvs _ j hj => ?_
    simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
    obtain ⟨-, rfl, rfl⟩ := hvs
    exact hdig j (by omega)

/-! ## 2. Global `heap_ptr` and memory preservation helpers -/

private def hpEntries : EntryList :=
  [fnEntry Guest.Software.guestFn_heap_mark,
   fnEntry Guest.Software.guestFn_memcpy,
   fnEntry Guest.Software.guestFn_memzero,
   fnEntry Guest.Software.guestFn_max,
   fnEntry Guest.Software.guestFn_bit_length64,
   fnEntry Guest.Software.guestFn_buffer_read,
   fnEntry Guest.Software.guestFn_be_top_bit]

private theorem hpEntries_valid : ∀ e ∈ hpEntries, guestCode e.1 = some e.2 := by
  intro e he
  simp only [hpEntries, List.mem_cons, List.not_mem_nil, or_false] at he
  rcases he with rfl | rfl | rfl | rfl | rfl | rfl | rfl
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 8) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 16) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 17) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 32) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 77) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 462) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 629) (by decide)) ⟨_, rfl⟩

private theorem hpEntries_gw : hpEntries.all (fun e => gwFreeB hpN (hpEntries.map Prod.fst) e.2.2.1) = true := by
  decide_cbv

private theorem gw_hp {f : MlS} (hf : (hpEntries.map Prod.fst).contains f = true) :
    FunSpec σ guestCtx f (fun _ s _ t => t.globals.lookup hpN = s.globals.lookup hpN) :=
  funSpec_gw (by rw [guestCtx_code]; exact closed_of_entries (chk := gwFreeB hpN) hpEntries_valid hpEntries_gw) hf

private def roEntries : EntryList :=
  [fnEntry Guest.Software.guestFn_max,
   fnEntry Guest.Software.guestFn_bit_length64,
   fnEntry Guest.Software.guestFn_be_top_bit]

private theorem roEntries_valid : ∀ e ∈ roEntries, guestCode e.1 = some e.2 := by
  intro e he
  simp only [roEntries, List.mem_cons, List.not_mem_nil, or_false] at he
  rcases he with rfl | rfl | rfl
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 32) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 77) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 629) (by decide)) ⟨_, rfl⟩

private theorem roEntries_mw : roEntries.all (fun e => mwFreeB (roEntries.map Prod.fst) e.2.2.1) = true := by
  decide_cbv

private theorem mw_ro {f : MlS} (hf : (roEntries.map Prod.fst).contains f = true) :
    FunSpec σ guestCtx f (fun _ s _ t => t.memory = s.memory) :=
  funSpec_mw (by rw [guestCtx_code]; exact closed_of_entries (chk := mwFreeB) roEntries_valid roEntries_mw) hf

/-! ## 3. Heap-aligned `modexp` cost with `Divm.BnModFastV` -/

/-- Valid aligned heap pointer below `heapEnd`. -/
def HeapOK (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ HP : BitVec 64, s.globals.lookup hpN = some (.val (.word HP)) ∧ HP.toNat ≤ heapEnd ∧ HP.toNat % 8 = 0

/-- `modexp` precondition: operands ≤ 1024 bytes and `HeapOK`. -/
def MxPreV (vs : List (ValueHOL 64)) (s : PanSemStateFiniteExact 64 σ) : Prop :=
  MxPre vs s ∧ HeapOK s

/-- Record of the fixed local pointers and bounds after `mxAllocs`. -/
private structure MxLayout where
  elen : BitVec 64
  mlen : BitVec 64
  blen : BitVec 64
  nmd : BitVec 64
  md : BitVec 64
  n : BitVec 64
  nbd : BitVec 64
  big : BitVec 64
  bd : BitVec 64
  base : BitVec 64
  r : BitVec 64
  prod : BitVec 64
  q : BitVec 64
  un : BitVec 64
  vn : BitVec 64
  hElen : elen.toNat ≤ 1024
  hMlen : mlen.toNat ≤ 1024
  hBlen : blen.toNat ≤ 1024
  hNmd : nmd.toNat ≤ 256
  hN1 : 1 ≤ n.toNat
  hNnmd : n.toNat ≤ nmd.toNat
  hNbd : nbd.toNat ≤ 256
  hBigNbd : nbd.toNat ≤ big.toNat
  hBig2n : 2 * n.toNat ≤ big.toNat
  hBig512 : big.toNat ≤ 512
  hMdBd : md.toNat + 8 * nmd.toNat + 8 ≤ bd.toNat
  hBdBase : bd.toNat + 8 * big.toNat + 8 ≤ base.toNat
  hBaseR : base.toNat + 8 * n.toNat ≤ r.toNat
  hRProd : r.toNat + 8 * n.toNat ≤ prod.toNat
  hProdQ : prod.toNat + 16 * n.toNat ≤ q.toNat
  hQUn : q.toNat + 8 * big.toNat + 8 ≤ un.toNat
  hUnVn : un.toNat + 8 * big.toNat + 16 ≤ vn.toNat
  hVnEnd : vn.toNat + 8 * n.toNat ≤ heapEnd

private def MxInv (g : MxLayout) (s : PanSemStateFiniteExact 64 σ) : Prop :=
  s.locals.lookup (nm "elen") = some (.val (.word g.elen)) ∧
  s.locals.lookup (nm "mlen") = some (.val (.word g.mlen)) ∧
  s.locals.lookup (nm "blen") = some (.val (.word g.blen)) ∧
  s.locals.lookup (nm "nmd") = some (.val (.word g.nmd)) ∧
  s.locals.lookup (nm "md") = some (.val (.word g.md)) ∧
  s.locals.lookup (nm "n") = some (.val (.word g.n)) ∧
  s.locals.lookup (nm "nbd") = some (.val (.word g.nbd)) ∧
  s.locals.lookup (nm "big") = some (.val (.word g.big)) ∧
  s.locals.lookup (nm "bd") = some (.val (.word g.bd)) ∧
  s.locals.lookup (nm "base") = some (.val (.word g.base)) ∧
  s.locals.lookup (nm "r") = some (.val (.word g.r)) ∧
  s.locals.lookup (nm "prod") = some (.val (.word g.prod)) ∧
  s.locals.lookup (nm "q") = some (.val (.word g.q)) ∧
  s.locals.lookup (nm "un") = some (.val (.word g.un)) ∧
  s.locals.lookup (nm "vn") = some (.val (.word g.vn)) ∧
  (rd s.memory (g.md + (g.n - BitVec.ofNat 64 1) * BitVec.ofNat 64 8)).toNat % 2 ^ 32 ≠ 0

private theorem mdTop_toNat (g : MxLayout) :
    (g.md + (g.n - BitVec.ofNat 64 1) * BitVec.ofNat 64 8).toNat = g.md.toNat + 8 * (g.n.toNat - 1) := by
  have h1 : (g.n - BitVec.ofNat 64 1).toNat = g.n.toNat - 1 := by
    rw [BitVec.toNat_sub_of_le (BitVec.le_def.mpr (by simpa using g.hN1))]; simp
  have h2 : ((g.n - BitVec.ofNat 64 1) * BitVec.ofNat 64 8).toNat = 8 * (g.n.toNat - 1) := by
    rw [BitVec.toNat_mul, h1, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by decide : 8 < 2 ^ 64),
        Nat.mod_eq_of_lt (by have := g.hNnmd; have := g.hNmd; omega)]
    ring
  have hE : heapEnd = 2952790016 := rfl
  rw [BitVec.toNat_add, h2, Nat.mod_eq_of_lt (by
    have := g.hN1; have := g.hNnmd; have := g.hNmd; have := g.hMdBd; have := g.hBdBase
    have := g.hBaseR; have := g.hRProd; have := g.hProdQ; have := g.hQUn; have := g.hUnVn; have := g.hVnEnd
    omega)]

private theorem not_overlap_mdTop (g : MxLayout) {b len : Nat} (hb : g.bd.toNat ≤ b) :
    ¬ Overlap b len (g.md + (g.n - BitVec.ofNat 64 1) * BitVec.ofNat 64 8) := by
  intro ⟨_, h1, _⟩
  rw [mdTop_toNat g] at h1
  have := g.hN1; have := g.hNnmd; have := g.hMdBd
  omega

private theorem rd_eq_of_modifiesOnly {R : BitVec 64 → Prop} {m1 m2 : Mem} {a : BitVec 64}
    (hm : ModifiesOnly R m1 m2) (hR : ¬ R a) : rd m2 a = rd m1 a := by
  have heq : m2 a = m1 a := hm a hR
  unfold rd; rw [heq]

private theorem mxInv_of_mem {g : MxLayout} {s t : PanSemStateFiniteExact 64 σ}
    (hs : MxInv g s) (hloc : t.locals = s.locals)
    (hmem : rd t.memory (g.md + (g.n - BitVec.ofNat 64 1) * BitVec.ofNat 64 8) =
            rd s.memory (g.md + (g.n - BitVec.ofNat 64 1) * BitVec.ofNat 64 8)) :
    MxInv g t := by
  rcases hs with ⟨h1, h2, h3, h4, h5, h6, h7, h8, h9, h10, h11, h12, h13, h14, h15, hnz⟩
  rw [← hloc] at h1 h2 h3 h4 h5 h6 h7 h8 h9 h10 h11 h12 h13 h14 h15
  exact ⟨h1, h2, h3, h4, h5, h6, h7, h8, h9, h10, h11, h12, h13, h14, h15, by rw [hmem]; exact hnz⟩

private theorem mxInv_setT {g : MxLayout} {s : PanSemStateFiniteExact 64 σ} {v : ValueHOL 64}
    (h : MxInv g s) : MxInv g (setVarHOLFinite (nm "t") v s) := by
  rcases h with ⟨h1, h2, h3, h4, h5, h6, h7, h8, h9, h10, h11, h12, h13, h14, h15, hnz⟩
  exact ⟨by rw [lk_set_ne _ _ (by decide)]; exact h1,
    by rw [lk_set_ne _ _ (by decide)]; exact h2,
    by rw [lk_set_ne _ _ (by decide)]; exact h3,
    by rw [lk_set_ne _ _ (by decide)]; exact h4,
    by rw [lk_set_ne _ _ (by decide)]; exact h5,
    by rw [lk_set_ne _ _ (by decide)]; exact h6,
    by rw [lk_set_ne _ _ (by decide)]; exact h7,
    by rw [lk_set_ne _ _ (by decide)]; exact h8,
    by rw [lk_set_ne _ _ (by decide)]; exact h9,
    by rw [lk_set_ne _ _ (by decide)]; exact h10,
    by rw [lk_set_ne _ _ (by decide)]; exact h11,
    by rw [lk_set_ne _ _ (by decide)]; exact h12,
    by rw [lk_set_ne _ _ (by decide)]; exact h13,
    by rw [lk_set_ne _ _ (by decide)]; exact h14,
    by rw [lk_set_ne _ _ (by decide)]; exact h15, hnz⟩

private theorem mxInv_mul {g : MxLayout} {b : String} (hb : b = "r" ∨ b = "base") :
    Inv.CostP σ guestCtx (MxInv g)
      (callD (nm "bn_mul") [lv (nm "r"), lv (nm "n"), lv (nm b), lv (nm "n"), lv (nm "prod")]) (1 + mulP + 0) ∧
    Hoare σ guestCtx (MxInv g)
      (callD (nm "bn_mul") [lv (nm "r"), lv (nm "n"), lv (nm b), lv (nm "n"), lv (nm "prod")])
      (fun r t => r = none → MxInv g t) := by
  have hE : heapEnd = 2952790016 := rfl
  have hS : scratchEnd = 2965299200 := rfl
  constructor
  · refine Inv.costP_callD InitECandidate.Solver.Bnm.mul_callee_256 ?_
    intro s _ h vs hvs _
    obtain ⟨a0, r0, rfl, -, h1⟩ := evs_cons_inv hvs
    obtain ⟨a1, r1, rfl, e1, h2⟩ := evs_cons_inv h1
    obtain ⟨a2, r2, rfl, -, h3⟩ := evs_cons_inv h2
    obtain ⟨a3, r3, rfl, e3, -⟩ := evs_cons_inv h3
    rw [ev_lv, h.2.2.2.2.2.1] at e1 e3; cases e1; cases e3
    exact ⟨g.n, g.n, rfl, rfl, by have := g.hNnmd; have := g.hNmd; omega,
      by have := g.hNnmd; have := g.hNmd; omega⟩
  · refine hoare_callD (MemSafe.Bn2.foot_bn_mul guestCtx_code MemSafe.Helpers.alignedDom_guestCtx) ?_
    intro s _ h vs hvs _ _ st hfoot _ _
    obtain ⟨a0, r0, rfl, -, h1⟩ := evs_cons_inv hvs
    obtain ⟨a1, r1, rfl, e1, h2⟩ := evs_cons_inv h1
    obtain ⟨a2, r2, rfl, -, h3⟩ := evs_cons_inv h2
    obtain ⟨a3, r3, rfl, e3, h4⟩ := evs_cons_inv h3
    obtain ⟨a4, r4, rfl, e4, h5⟩ := evs_cons_inv h4
    rw [evs_nil] at h5; cases h5
    rw [ev_lv, h.2.2.2.2.2.1] at e1 e3; cases e1; cases e3
    rw [ev_lv, h.2.2.2.2.2.2.2.2.2.2.2.1] at e4; cases e4
    have hpre : MemSafe.Bn2.MulPreF [a0, .val (.word g.n), a2, .val (.word g.n), .val (.word g.prod)] := by
      intro O NA NB hO hNA hNB
      simp only [MemSafe.argW, List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hO hNA hNB
      cases hO; cases hNA; cases hNB
      refine ⟨le_refl _, fun _ => ?_⟩
      have := g.hProdQ; have := g.hQUn; have := g.hUnVn; have := g.hVnEnd
      omega
    obtain ⟨-, hmod⟩ := hfoot (by simp [Good]) hpre
    refine mxInv_of_mem h rfl (rd_eq_of_modifiesOnly hmod ?_)
    rintro ⟨O, NA, hO, hNA, hov⟩
    simp only [MemSafe.argW, List.getElem?_cons_succ, List.getElem?_cons_zero] at hO hNA
    cases hO; cases hNA
    exact not_overlap_mdTop g (by have := g.hBdBase; have := g.hBaseR; have := g.hRProd; omega) hov

private theorem mxInv_mod {g : MxLayout} {u : MlS} {m : ExpHOL 64} {r : String}
    (hru : r = "base" ∨ r = "r")
    (hu : ∀ s : PanSemStateFiniteExact 64 σ, MxInv g s → ∃ U : BitVec 64, s.locals.lookup u = some (.val (.word U)))
    (hm : ∀ s : PanSemStateFiniteExact 64 σ, MxInv g s → ∃ M : BitVec 64, ev s m = some (.val (.word M)) ∧ M.toNat ≤ g.big.toNat) :
    Inv.CostP σ guestCtx (MxInv g) (mxMod (lv u) m r) (1 + bmPriceV + 0) ∧
    Hoare σ guestCtx (MxInv g) (mxMod (lv u) m r) (fun r t => r = none → MxInv g t) := by
  have hE : heapEnd = 2952790016 := rfl
  have hS : scratchEnd = 2965299200 := rfl
  unfold mxMod
  constructor
  · refine Inv.costP_callD bm_callee_V ?_
    intro s _ h vs hvs _
    obtain ⟨U, hU⟩ := hu s h
    obtain ⟨M, hM, hMbig⟩ := hm s h
    obtain ⟨a0, r0, rfl, e0, h1⟩ := evs_cons_inv hvs
    obtain ⟨a1, r1, rfl, e1, h2⟩ := evs_cons_inv h1
    obtain ⟨a2, r2, rfl, e2, h3⟩ := evs_cons_inv h2
    obtain ⟨a3, r3, rfl, e3, h4⟩ := evs_cons_inv h3
    obtain ⟨a4, r4, rfl, -, h5⟩ := evs_cons_inv h4
    obtain ⟨a5, r5, rfl, -, h6⟩ := evs_cons_inv h5
    obtain ⟨a6, r6, rfl, e6, h7⟩ := evs_cons_inv h6
    obtain ⟨a7, r7, rfl, e7, h8⟩ := evs_cons_inv h7
    rw [evs_nil] at h8; cases h8
    rw [ev_lv, hU] at e0; cases e0
    rw [hM] at e1; cases e1
    rw [ev_lv, h.2.2.2.2.1] at e2; cases e2
    rw [ev_lv, h.2.2.2.2.2.1] at e3; cases e3
    rw [ev_lv, h.2.2.2.2.2.2.2.2.2.2.2.2.2.1] at e6; cases e6
    rw [ev_lv, h.2.2.2.2.2.2.2.2.2.2.2.2.2.2.1] at e7; cases e7
    exact ⟨U, M, g.md, g.n, g.un, g.vn, rfl, rfl, rfl, rfl, rfl, rfl,
      g.hN1, by have := g.hNnmd; have := g.hNmd; omega, by have := g.hBig512; omega,
      h.2.2.2.2.2.2.2.2.2.2.2.2.2.2.2,
      by have := g.hUnVn; omega, by have := g.hVnEnd; omega⟩
  · refine hoare_callD (MemSafe.Bn2.foot_bn_mod guestCtx_code MemSafe.Helpers.alignedDom_guestCtx) ?_
    intro s _ h vs hvs _ _ st hfoot _ _
    obtain ⟨U, hU⟩ := hu s h
    obtain ⟨M, hM, hMbig⟩ := hm s h
    obtain ⟨a0, r0, rfl, e0, h1⟩ := evs_cons_inv hvs
    obtain ⟨a1, r1, rfl, e1, h2⟩ := evs_cons_inv h1
    obtain ⟨a2, r2, rfl, e2, h3⟩ := evs_cons_inv h2
    obtain ⟨a3, r3, rfl, e3, h4⟩ := evs_cons_inv h3
    obtain ⟨a4, r4, rfl, e4, h5⟩ := evs_cons_inv h4
    obtain ⟨a5, r5, rfl, e5, h6⟩ := evs_cons_inv h5
    obtain ⟨a6, r6, rfl, e6, h7⟩ := evs_cons_inv h6
    obtain ⟨a7, r7, rfl, e7, h8⟩ := evs_cons_inv h7
    rw [evs_nil] at h8; cases h8
    rw [ev_lv, hU] at e0; cases e0
    rw [hM] at e1; cases e1
    rw [ev_lv, h.2.2.2.2.1] at e2; cases e2
    rw [ev_lv, h.2.2.2.2.2.1] at e3; cases e3
    rw [ev_lv, h.2.2.2.2.2.2.2.2.2.2.2.2.1] at e5; cases e5
    rw [ev_lv, h.2.2.2.2.2.2.2.2.2.2.2.2.2.1] at e6; cases e6
    rw [ev_lv, h.2.2.2.2.2.2.2.2.2.2.2.2.2.2.1] at e7; cases e7
    have ⟨R, hRloc, hRge, hRend⟩ : ∃ R : BitVec 64, a4 = .val (.word R) ∧ g.bd.toNat ≤ R.toNat ∧
        R.toNat + 8 * g.n.toNat ≤ heapEnd := by
      rcases hru with rfl | rfl
      · rw [ev_lv, h.2.2.2.2.2.2.2.2.2.1] at e4; cases e4
        exact ⟨g.base, rfl, by have := g.hBdBase; omega,
          by have := g.hBaseR; have := g.hRProd; have := g.hProdQ; have := g.hQUn; have := g.hUnVn; have := g.hVnEnd; omega⟩
      · rw [ev_lv, h.2.2.2.2.2.2.2.2.2.2.1] at e4; cases e4
        exact ⟨g.r, rfl, by have := g.hBdBase; have := g.hBaseR; omega,
          by have := g.hRProd; have := g.hProdQ; have := g.hQUn; have := g.hUnVn; have := g.hVnEnd; omega⟩
    subst hRloc
    have hpre : MemSafe.Bn2.ModPreF [.val (.word U), .val (.word M), .val (.word g.md), .val (.word g.n),
        .val (.word R), .val (.word g.q), .val (.word g.un), .val (.word g.vn)] := by
      intro U' M' V' N' R' Q' UN' VN' h0' h1' h2' h3' h4' h5' h6' h7'
      simp only [MemSafe.argW, List.getElem?_cons_succ, List.getElem?_cons_zero] at h0' h1' h2' h3' h4' h5' h6' h7'
      cases h0'; cases h1'; cases h2'; cases h3'; cases h4'; cases h5'; cases h6'; cases h7'
      refine ⟨g.hN1, by omega, by have := g.hVnEnd; omega,
        by have := g.hUnVn; have := g.hVnEnd; omega,
        Or.inr (by have := g.hQUn; have := g.hUnVn; have := g.hVnEnd; omega)⟩
    obtain ⟨-, hmod⟩ := hfoot (by simp [Good]) hpre
    refine mxInv_of_mem h rfl (rd_eq_of_modifiesOnly hmod ?_)
    rintro ⟨M', N', R', Q', UN', VN', h1', h3', h4', h5', h6', h7', hov⟩
    simp only [MemSafe.argW, List.getElem?_cons_succ, List.getElem?_cons_zero] at h1' h3' h4' h5' h6' h7'
    cases h1'; cases h3'; cases h4'; cases h5'; cases h6'; cases h7'
    rcases hov with hov | hov | hov | hov
    · exact not_overlap_mdTop g hRge hov
    · exact not_overlap_mdTop g (by have := g.hBdBase; have := g.hBaseR; have := g.hRProd; have := g.hProdQ; omega) hov
    · exact not_overlap_mdTop g (by have := g.hBdBase; have := g.hBaseR; have := g.hRProd; have := g.hProdQ; have := g.hQUn; omega) hov
    · exact not_overlap_mdTop g (by have := g.hBdBase; have := g.hBaseR; have := g.hRProd; have := g.hProdQ; have := g.hQUn; have := g.hUnVn; omega) hov

abbrev iterPV : Nat :=
  0 + ((1 + mulP + 0) + ((1 + bmPriceV + 0) + max ((1 + mulP + 0) + (1 + bmPriceV + 0)) 0))

private theorem mxIter_costV (g : MxLayout) :
    Inv.CostP σ guestCtx (MxInv g) mxIter iterPV ∧
    Hoare σ guestCtx (MxInv g) mxIter (fun r t => r = none → MxInv g t) := by
  have hm2n : ∀ s : PanSemStateFiniteExact 64 σ, MxInv g s →
      ∃ M : BitVec 64, ev s mx2n = some (.val (.word M)) ∧ M.toNat ≤ g.big.toNat := by
    intro s h
    refine ⟨BitVec.ofNat 64 2 * g.n, ?_, ?_⟩
    · exact ev_mul2 (ev_cw s 2) (by rw [ev_lv]; exact h.2.2.2.2.2.1)
    · rw [BitVec.toNat_mul, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by decide : 2 < 2 ^ 64),
          Nat.mod_eq_of_lt (by have := g.hNnmd; have := g.hNmd; omega)]
      exact g.hBig2n
  have hprod : ∀ s : PanSemStateFiniteExact 64 σ, MxInv g s →
      ∃ U : BitVec 64, s.locals.lookup (nm "prod") = some (.val (.word U)) :=
    fun _ h => ⟨g.prod, h.2.2.2.2.2.2.2.2.2.2.2.1⟩
  have hM1 := mxInv_mul (σ := σ) (g := g) (b := "r") (Or.inl rfl)
  have hM2 := mxInv_mul (σ := σ) (g := g) (b := "base") (Or.inr rfl)
  have hD := mxInv_mod (σ := σ) (g := g) (u := nm "prod") (m := mx2n) (r := "r") (Or.inr rfl) hprod hm2n
  have hIteH : Hoare σ guestCtx (MxInv g)
      (.ite (.cmp .equal (.op .and [.shift .lsr (.loadByte (.op .sub [.op .sub [.op .add
          [lv (nm "ep"), lv (nm "elen")], cw 1], .shift .lsr (lv (nm "t")) (cw 3)]))
          (.op .and [lv (nm "t"), cw 7]), cw 1]) (cw 1))
        (.seq (callD (nm "bn_mul") [lv (nm "r"), lv (nm "n"), lv (nm "base"), lv (nm "n"), lv (nm "prod")])
          (mxMod (lv (nm "prod")) mx2n "r"))
        .skip)
      (fun r t => r = none → MxInv g t) :=
    hoare_ite
      (hoare_pre (hoare_seq hM2.2 (fun _ _ _ hr _ _ h => absurd h hr) (hoare_pre hD.2 (fun _ _ h => h rfl))) (fun _ _ h => h.1))
      (hoare_skip fun _ _ h _ => h.1)
  have hAssH : Hoare σ guestCtx (MxInv g)
      (.assign .local (nm "t") (.op .sub [lv (nm "t"), cw 1])) (fun r t => r = none → MxInv g t) :=
    hoare_assign fun _ _ h _ _ _ _ => mxInv_setT h
  unfold mxIter iterPV
  constructor
  · exact Inv.costP_seq (Inv.costP_of_cost (cost_assign _ _ _)) hAssH
      (Inv.costP_seq hM1.1 hM1.2
        (Inv.costP_seq hD.1 hD.2
          (Inv.costP_ite (Inv.CostP.pre (Inv.costP_seq hM2.1 hM2.2 hD.1) (fun _ _ h => h.1))
            (Inv.costP_of_cost cost_skip))))
  · exact hoare_seq hAssH (fun _ _ _ hr _ _ h => absurd h hr)
      (hoare_pre (hoare_seq hM1.2 (fun _ _ _ hr _ _ h => absurd h hr)
        (hoare_pre (hoare_seq hD.2 (fun _ _ _ hr _ _ h => absurd h hr)
          (hoare_pre hIteH (fun _ _ h => h rfl))) (fun _ _ h => h rfl))) (fun _ _ h => h rfl))

private theorem mxLoop_costV (g : MxLayout) :
    Inv.CostP σ guestCtx (fun s => MxInv g s ∧ smallIndex (s.locals.lookup (nm "t")))
      mxLoop ((8247 + 1) * (iterPV + 1)) := by
  have hIt := mxIter_costV (σ := σ) g
  have hStep : ∀ s : PanSemStateFiniteExact 64 σ, InCtx s guestCtx →
      (MxInv g s ∧ smallIndex (s.locals.lookup (nm "t"))) → CondTrue s mxC →
      (evaluateHOLFiniteState s mxIter).1 = none ∨ (evaluateHOLFiniteState s mxIter).1 = some .continue →
      (MxInv g (evaluateHOLFiniteState s mxIter).2 ∧
        smallIndex ((evaluateHOLFiniteState s mxIter).2.locals.lookup (nm "t"))) ∧
      wordOf (evaluateHOLFiniteState s mxIter).2 (nm "t") < wordOf s (nm "t") := by
    intro s hs ⟨hI, hT⟩ hc htr
    obtain ⟨w, hw, hw2⟩ := hT
    obtain ⟨cv, hcv, hcv0⟩ := hc
    change ev s mxC = _ at hcv
    rw [ev_cmp (ev_cw s 0) (by rw [ev_lv]; exact hw)] at hcv
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hcv
    have hcmp : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .less (BitVec.ofNat 64 0) w = true := by
      by_contra hf; simp only [Bool.not_eq_true] at hf; rw [hf] at hcv
      exact hcv0 (by rw [← hcv]; rfl)
    have h1 : 1 ≤ w.toNat := by
      by_contra h0
      have : w = 0 := BitVec.eq_of_toNat_eq (by simp; omega)
      subst this; exact absurd hcmp (by decide)
    have h2 : w.toNat ≤ 8247 := by
      rcases hw2 with rfl | hle
      · exact absurd hcmp (by decide)
      · exact hle
    have hst := stepsB_sound (σ := σ) (nm "t") false mxIter (by decide_cbv) s w hw htr
    have hst' : (evaluateHOLFiniteState s mxIter).2.locals.lookup (nm "t") = some (.val (.word (w - 1))) := by
      simpa [stepFun] using hst
    have hw1 : (w - 1).toNat = w.toNat - 1 := by rw [BitVec.toNat_sub]; simp; omega
    have hnoC : (evaluateHOLFiniteState s mxIter).1 = none := by
      rcases htr with h | h
      · exact h
      · exact absurd h (noContB_sound (σ := σ) mxIter (by decide_cbv) s)
    have hI' : MxInv g (evaluateHOLFiniteState s mxIter).2 :=
      hIt.2 s hs hI (by rw [hnoC]; trivial) hnoC
    refine ⟨⟨hI', w - 1, hst', Or.inr (by omega)⟩, ?_⟩
    simp only [wordOf, hst', hw]; omega
  unfold mxLoop
  refine Inv.costP_while (fun s => wordOf s (nm "t")) 8247 (fun _ h => h) (fun _ => rfl)
    (Inv.CostP.pre hIt.1 (fun _ _ h => h.1.1))
    (fun s hs ⟨hI, hc⟩ _ hr => (hStep s hs hI hc hr).1) ?_
    (fun k s hs ⟨hI, hc, hk⟩ _ hr => by rw [← hk]; exact (hStep s hs hI hc hr).2)
  intro s _ ⟨_, w, hw, hw2⟩ ⟨cv, hcv, hcv0⟩
  change ev s mxC = _ at hcv
  rw [ev_cmp (ev_cw s 0) (by rw [ev_lv]; exact hw)] at hcv
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hcv
  have hcmp : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .less (BitVec.ofNat 64 0) w = true := by
    by_contra hf; simp only [Bool.not_eq_true] at hf; rw [hf] at hcv
    exact hcv0 (by rw [← hcv]; rfl)
  rcases hw2 with rfl | hle
  · exact absurd hcmp (by decide)
  · simp only [wordOf, hw]; exact hle

abbrev mxCasePV : Nat :=
  max ((1 + 137438953508 + 0) + max 0 0) ((1 + 137438953508 + 0) + (8247 + 1) * (iterPV + 1))

private theorem mxCase_costV (g : MxLayout) :
    Inv.CostP σ guestCtx (fun s => MxInv g s ∧ smallIndex (s.locals.lookup (nm "t"))) mxCase mxCasePV := by
  have hE : heapEnd = 2952790016 := rfl
  have hS : scratchEnd = 2965299200 := rfl
  unfold mxCase mxCasePV
  refine Inv.costP_ite
    (Inv.costP_of_cost (cost_seq (callC (tc (f := nm "memzero") (B := 137438953508) (by decide_cbv)) _)
      (cost_ite cost_skip (cost_store _ _)))) ?_
  refine Inv.CostP.pre (P := fun s => MxInv g s ∧ smallIndex (s.locals.lookup (nm "t"))) ?_ (fun _ _ h => h.1)
  refine Inv.costP_seq (Inv.costP_of_cost (callC (tc (f := nm "memcpy") (B := 137438953508) (by decide_cbv)) _))
    ?_ (mxLoop_costV g)
  refine hoare_callD (MemSafe.Helpers.foot_memcpy guestCtx_code MemSafe.Helpers.alignedDom_guestCtx) ?_
  intro s _ ⟨hI, hT⟩ vs hvs _ _ st hfoot _ _
  obtain ⟨a0, r0, rfl, e0, h1⟩ := evs_cons_inv hvs
  obtain ⟨a1, r1, rfl, -, h2⟩ := evs_cons_inv h1
  obtain ⟨a2, r2, rfl, e2, h3⟩ := evs_cons_inv h2
  rw [evs_nil] at h3; cases h3
  rw [ev_lv, hI.2.2.2.2.2.2.2.2.2.2.1] at e0; cases e0
  rw [mxN8, ev_mul2 (by rw [ev_lv]; exact hI.2.2.2.2.2.1) (ev_cw s 8)] at e2; cases e2
  have hn8 : (g.n * BitVec.ofNat 64 8).toNat = 8 * g.n.toNat := by
    rw [BitVec.toNat_mul, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by decide : 8 < 2 ^ 64),
        Nat.mod_eq_of_lt (by have := g.hNnmd; have := g.hNmd; omega)]
    ring
  have hpre : MemSafe.Helpers.BufPre 0 2 [.val (.word g.r), a1, .val (.word (g.n * BitVec.ofNat 64 8))] := by
    refine ⟨g.r, g.n * BitVec.ofNat 64 8, rfl, rfl, Or.inr ?_⟩
    rw [hn8]
    have := g.hRProd; have := g.hProdQ; have := g.hQUn; have := g.hUnVn; have := g.hVnEnd
    omega
  obtain ⟨-, hmod⟩ := hfoot (by simp [Good]) hpre
  refine ⟨mxInv_of_mem hI rfl (rd_eq_of_modifiesOnly hmod ?_), hT⟩
  rintro ⟨D', N', hD', hN', hov⟩
  simp only [MemSafe.argW, List.getElem?_cons_succ, List.getElem?_cons_zero] at hD' hN'
  cases hD'; cases hN'
  exact not_overlap_mdTop g (by have := g.hBdBase; have := g.hBaseR; omega) hov

private theorem alloc_step {x : MlS} {e : ExpHOL 64} {k : ProgHOL 64} {Bk : Nat}
    {P : PanSemStateFiniteExact 64 σ → Prop} {HP0 : BitVec 64}
    (he : ∀ s, P s → ∃ N : BitVec 64, ev s e = some (.val (.word N)))
    (hHP : ∀ s, P s → s.globals.lookup hpN = some (.val (.word HP0)) ∧ HP0.toNat ≤ heapEnd ∧ HP0.toNat % 8 = 0)
    (hk : ∀ (s : PanSemStateFiniteExact 64 σ) (N Q0 : BitVec 64) (st : PanSemStateFiniteExact 64 σ),
      P s → ev s e = some (.val (.word N)) →
      HP0.toNat + N.toNat ≤ Q0.toNat → Q0.toNat ≤ heapEnd → Q0.toNat % 8 = 0 →
      st.memory = s.memory → st.globals.lookup hpN = some (.val (.word Q0)) →
      Inv.CostP σ guestCtx (fun t => t = setVarHOLFinite x (.val (.word HP0)) { st with locals := s.locals }) k Bk) :
    Inv.CostP σ guestCtx P (.decCall x .one (nm "alloc") [e] k) (1 + 2 + Bk) := by
  refine Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True)
      (tc (f := nm "alloc") (B := 2) (by decide_cbv)))
    (fun _ _ _ _ _ _ => trivial) (funSpec_alloc guestCtx_code) ?_
  intro s _ hP vs hvs _ v st hR _ _
  obtain ⟨N, hN⟩ := he s hP
  obtain ⟨hHPg, hHPle, hHP8⟩ := hHP s hP
  rw [evs_cons hN evs_nil] at hvs; cases hvs
  obtain ⟨N', P0, Q0, hvs', hhp0, rfl, hhp1, -, hmem, hle1, hQv, hQle⟩ := hR v rfl
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs'
  subst hvs'
  have hP0eq : P0 = HP0 := by
    have := hhp0.symm.trans hHPg
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at this
    exact this
  subst hP0eq
  obtain ⟨-, hleQ, hQ8, -⟩ := allocH_nat hHPle hHP8 hle1 hQv
  exact hk s N Q0 st hP hN hleQ hQle hQ8 hmem hhp1

abbrev mxPriceV : Nat := 500000000000

theorem mxBody_costV (hbit : FunSpec σ guestCtx (nm "be_top_bit") bitReturn) :
    Inv.CostP σ guestCtx (fun s =>
      ∃ EL ML BL : BitVec 64,
        s.locals.lookup (nm "elen") = some (.val (.word EL)) ∧ EL.toNat ≤ 1024 ∧
        s.locals.lookup (nm "mlen") = some (.val (.word ML)) ∧ ML.toNat ≤ 1024 ∧
        s.locals.lookup (nm "blen") = some (.val (.word BL)) ∧ BL.toNat ≤ 1024 ∧
        HeapOK s) mxBody mxPriceV := by
  have hE : heapEnd = 2952790016 := rfl
  have hS : scratchEnd = 2965299200 := rfl
  unfold mxBody mxN mxAllocs mxW mxT
  refine Inv.CostP.mono (B :=
    1 + 0 + (1 + 2 + ((1 + 1282 + 0) + (1 + 256 + (max ((1 + 137438953508 + 0) + ((1 + 0 + 0) + 0)) 0 +
      (1 + 0 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 +
        ((1 + 1282 + 0) + ((1 + bmPriceV + 0) + (1 + 68719476754 +
          (mxCasePV + ((1 + 34359738377 + 0) + ((1 + 0 + 0) + 0))))))))))))))))))) ?_ (by decide)
  -- mark = heap_mark()
  refine Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True)
      (tc (f := nm "heap_mark") (B := 0) (by decide_cbv)))
    (fun _ _ _ _ _ _ => trivial) (gw_hp (by decide_cbv)) ?_
  intro s0 _ ⟨EL, ML, BL, hel0, hEL, hml0, hML, hbl0, hBL, HP0, hHP0, hHP0le, hHP08⟩ _ _ _ vmk st0 hgw0 _ _
  set s1 := setVarHOLFinite (nm "mark") vmk { st0 with locals := s0.locals }
  have hel1 : s1.locals.lookup (nm "elen") = some (.val (.word EL)) := by rw [lk_set_ne _ _ (by decide)]; exact hel0
  have hml1 : s1.locals.lookup (nm "mlen") = some (.val (.word ML)) := by rw [lk_set_ne _ _ (by decide)]; exact hml0
  have hbl1 : s1.locals.lookup (nm "blen") = some (.val (.word BL)) := by rw [lk_set_ne _ _ (by decide)]; exact hbl0
  have hhp1 : HeapOK s1 := ⟨HP0, by show st0.globals.lookup hpN = _; rw [hgw0]; exact hHP0, hHP0le, hHP08⟩
  refine Inv.CostP.pre (P := fun t => t = s1) ?_ (fun _ _ h => h)
  -- nmd = (mlen + 3) >>> 2
  refine Inv.costP_dec fun u1 _ hu1 vnmd hvnmd _ => ?_
  subst hu1
  obtain ⟨NMD, hNMDeq, hNMD256⟩ := quarter hml1 hML hvnmd
  cases hNMDeq
  set s2 := setVarHOLFinite (nm "nmd") (.val (.word NMD)) s1
  have hel2 : s2.locals.lookup (nm "elen") = some (.val (.word EL)) := by rw [lk_set_ne _ _ (by decide)]; exact hel1
  have hml2 : s2.locals.lookup (nm "mlen") = some (.val (.word ML)) := by rw [lk_set_ne _ _ (by decide)]; exact hml1
  have hbl2 : s2.locals.lookup (nm "blen") = some (.val (.word BL)) := by rw [lk_set_ne _ _ (by decide)]; exact hbl1
  have hnmd2 : s2.locals.lookup (nm "nmd") = some (.val (.word NMD)) := lk_set_self _ _ _
  have hNMDv : NMD.toNat = (ML.toNat + 3) / 4 := by
    have hq := ev_shift (o := .lsr) (ev_add2 (by rw [ev_lv]; exact hml1) (ev_cw s1 3)) (ev_cw s1 2)
    rw [hq] at hvnmd
    simp only [wordShiftHOL, show (BitVec.ofNat 64 2).toNat = 2 from rfl,
      show ¬ (2 ≠ 0 ∧ 64 ≤ 2) by decide, if_false, Option.map_some, Option.some.injEq,
      ValueHOL.val.injEq, HolWordLab.word.injEq] at hvnmd
    rw [← hvnmd, toNat_lsr2, BitVec.toNat_add, BitVec.toNat_ofNat,
        Nat.mod_eq_of_lt (by omega : 3 < 2 ^ 64), Nat.mod_eq_of_lt (by omega)]
  refine Inv.CostP.pre (P := fun t => t = s2) ?_ (fun _ _ h => h)
  -- md = alloc(nmd * 8 + 8)
  refine alloc_step (HP0 := HP0) (he := fun t ht => by
      subst ht
      exact ⟨NMD * BitVec.ofNat 64 8 + BitVec.ofNat 64 8,
        ev_add2 (ev_mul2 (by rw [ev_lv]; exact hnmd2) (ev_cw _ 8)) (ev_cw _ 8)⟩)
    (hHP := fun t ht => by subst ht; exact ⟨by show st0.globals.lookup hpN = _; rw [hgw0]; exact hHP0, hHP0le, hHP08⟩) ?_
  intro u2 N_md Q_md st2 hu2 he_md hleQmd hQmdLe hQmd8 _ hhpQmd
  subst hu2
  set MD := HP0
  have hNmdSz : N_md.toNat = 8 * NMD.toNat + 8 := by
    rw [ev_add2 (ev_mul2 (by rw [ev_lv]; exact hnmd2) (ev_cw _ 8)) (ev_cw _ 8)] at he_md; cases he_md
    rw [BitVec.toNat_add, BitVec.toNat_mul, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by decide : 8 < 2 ^ 64),
        Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
    ring
  set s3 := setVarHOLFinite (nm "md") (.val (.word MD)) { st2 with locals := s2.locals }
  have hel3 : s3.locals.lookup (nm "elen") = some (.val (.word EL)) := by rw [lk_set_ne _ _ (by decide)]; exact hel2
  have hml3 : s3.locals.lookup (nm "mlen") = some (.val (.word ML)) := by rw [lk_set_ne _ _ (by decide)]; exact hml2
  have hbl3 : s3.locals.lookup (nm "blen") = some (.val (.word BL)) := by rw [lk_set_ne _ _ (by decide)]; exact hbl2
  have hnmd3 : s3.locals.lookup (nm "nmd") = some (.val (.word NMD)) := by rw [lk_set_ne _ _ (by decide)]; exact hnmd2
  have hmd3 : s3.locals.lookup (nm "md") = some (.val (.word MD)) := lk_set_self _ _ _
  -- bn_from_be(mp, mlen, md)
  refine Inv.costP_seq (R := fun t => t.locals = s3.locals ∧ t.globals.lookup hpN = some (.val (.word Q_md)) ∧
      Digits32 MD NMD.toNat t.memory) ?_ ?_ ?_
  · refine Inv.costP_callD InitECandidate.Solver.Improvements.FastPrimitives.bn_from_be_cost_small ?_
    intro t _ ht vs hvs _
    subst ht
    obtain ⟨a0, r0, rfl, -, h1⟩ := evs_cons_inv hvs
    obtain ⟨a1, r1, rfl, e1, -⟩ := evs_cons_inv h1
    rw [ev_lv, hml3] at e1; cases e1
    exact ⟨ML, rfl, hML⟩
  · refine hoare_callD ((MemSafe.Bn.foot_bn_from_be guestCtx_code MemSafe.Helpers.alignedDom_guestCtx).and bn_from_be_lt32) ?_
    intro t _ ht vs hvs _ _ st3 ⟨hfoot, hlt32⟩ _ _
    subst ht
    obtain ⟨a0, r0, rfl, -, h1⟩ := evs_cons_inv hvs
    obtain ⟨a1, r1, rfl, e1, h2⟩ := evs_cons_inv h1
    obtain ⟨a2, r2, rfl, e2, h3⟩ := evs_cons_inv h2
    rw [evs_nil] at h3; cases h3
    rw [ev_lv, hml3] at e1; cases e1
    rw [ev_lv, hmd3] at e2; cases e2
    have hpre : MemSafe.Bn.FbPre [a0, .val (.word ML), .val (.word MD)] :=
      ⟨MD, ML, rfl, rfl, by omega⟩
    obtain ⟨hgl, -⟩ := hfoot (by simp [Good]) hpre
    exact ⟨rfl, by rw [hgl]; exact hhpQmd, fun j hj => hlt32 _ rfl a0 ML MD rfl hML j (by omega)⟩
  -- n = digits_len(md, nmd)
  refine Band.costP_decCall InitECandidate.Solver.Improvements.FastPrimitives.digits_len_cost_small
    (fun t _ ⟨hloc, _, _⟩ vs hvs _ => by
      obtain ⟨a0, r0, rfl, -, h1⟩ := evs_cons_inv hvs
      obtain ⟨a1, r1, rfl, e1, -⟩ := evs_cons_inv h1
      rw [ev_lv, hloc, hnmd3] at e1; cases e1
      exact ⟨NMD, rfl, hNMD256⟩)
    ((InitECandidate.Solver.MemSafe.Helpers.funSpec_digits_len guestCtx_code).and InitECandidate.Solver.Divm.DDV.dl_nz) ?_
  intro u3 _ ⟨hloc3, hhp3, hdig3⟩ vs hvs _ vn st4 ⟨hdl, hnz⟩ _ _
  have hmd_u : u3.locals.lookup (nm "md") = some (.val (.word MD)) := by rw [hloc3]; exact hmd3
  have hnmd_u : u3.locals.lookup (nm "nmd") = some (.val (.word NMD)) := by rw [hloc3]; exact hnmd3
  obtain ⟨hgl4, hmem4, -⟩ := hdl (by simp [Good])
  obtain ⟨N, rfl, hNnmd⟩ := InitECandidate.Solver.Divm.B16.dl_ret hvs (by rw [ev_lv]; exact hmd_u) (by rw [ev_lv]; exact hnmd_u) hdl
  have hev4 : vs = [.val (.word MD), .val (.word NMD)] := by
    have := evs_cons (by rw [ev_lv]; exact hmd_u) (evs_cons (by rw [ev_lv]; exact hnmd_u) evs_nil)
    rw [this] at hvs; exact (Option.some.inj hvs).symm
  have hnzN : 1 ≤ N.toNat → (rd st4.memory (MD + (N - BitVec.ofNat 64 1) * BitVec.ofNat 64 8)).toNat % 2 ^ 32 ≠ 0 := by
    intro h1
    have hneq := hnz _ rfl MD NMD hev4 N rfl h1
    have hlt := hdig3 (N.toNat - 1) (by omega)
    have hae : MD + (N - BitVec.ofNat 64 1) * BitVec.ofNat 64 8 = MD + BitVec.ofNat 64 (8 * (N.toNat - 1)) := by
      have hsub : (N - BitVec.ofNat 64 1).toNat = N.toNat - 1 := by
        rw [BitVec.toNat_sub_of_le (BitVec.le_def.mpr (by simpa using h1))]; simp
      have := addr_eq_8j (D := MD) (I := N - BitVec.ofNat 64 1) (by omega)
      rw [hsub] at this; exact this
    rw [hmem4, hae]
    change (rd u3.memory (MD + BitVec.ofNat 64 (8 * (N.toNat - 1)))).toNat % 2 ^ 32 ≠ 0
    rw [Nat.mod_eq_of_lt hlt]
    intro hz
    exact hneq (BitVec.eq_of_toNat_eq (by simpa [callEntryStateHOLFinite] using hz))
  set s4 := setVarHOLFinite (nm "n") (.val (.word N)) { st4 with locals := u3.locals }
  have hel4 : s4.locals.lookup (nm "elen") = some (.val (.word EL)) := by rw [lk_set_ne _ _ (by decide), hloc3]; exact hel3
  have hml4 : s4.locals.lookup (nm "mlen") = some (.val (.word ML)) := by rw [lk_set_ne _ _ (by decide), hloc3]; exact hml3
  have hbl4 : s4.locals.lookup (nm "blen") = some (.val (.word BL)) := by rw [lk_set_ne _ _ (by decide), hloc3]; exact hbl3
  have hnmd4 : s4.locals.lookup (nm "nmd") = some (.val (.word NMD)) := by rw [lk_set_ne _ _ (by decide), hloc3]; exact hnmd3
  have hmd4 : s4.locals.lookup (nm "md") = some (.val (.word MD)) := by rw [lk_set_ne _ _ (by decide), hloc3]; exact hmd3
  have hn4 : s4.locals.lookup (nm "n") = some (.val (.word N)) := lk_set_self _ _ _
  have hhp4 : s4.globals.lookup hpN = some (.val (.word Q_md)) := by show st4.globals.lookup hpN = _; rw [hgl4]; exact hhp3
  refine Inv.CostP.pre (P := fun t => t = s4) ?_ (fun _ _ h => h)
  -- if n == 0 { ... return 0 }
  refine Inv.costP_seq (R := fun t => t = s4 ∧ 1 ≤ N.toNat)
    (Inv.costP_of_cost (cost_ite (cost_seq (callC (tc (f := nm "memzero") (B := 137438953508) (by decide_cbv)) _)
      (cost_seq (callC (tc (f := nm "heap_release") (B := 0) (by decide_cbv)) _) (cost_return _))) cost_skip)) ?_ ?_
  · refine hoare_ite ?_ (hoare_skip fun t _ ⟨ht, hc⟩ _ => ?_)
    · refine hoare_seq (R := fun _ _ => True) (fun _ _ _ _ => trivial) (fun _ _ _ hr _ _ h => absurd h hr) ?_
      refine hoare_seq (R := fun _ _ => True) (fun _ _ _ _ => trivial) (fun _ _ _ hr _ _ h => absurd h hr) ?_
      exact hoare_return fun _ _ _ _ _ h => nomatch h
    · subst ht
      have hne0 : N ≠ 0#64 := by
        intro h0; subst h0
        have := Spec.cmp_val_false hc (ev_lw hn4) (ev_cw s4 0)
        simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL] at this
      refine ⟨rfl, ?_⟩
      by_contra hlt
      exact hne0 (BitVec.eq_of_toNat_eq (by simp; omega))
  -- nbd = (blen + 3) >>> 2
  refine Inv.costP_dec fun u4 _ ⟨hu4, hN1⟩ vnbd hvnbd _ => ?_
  subst hu4
  obtain ⟨NBD, hNBDeq, hNBD256⟩ := quarter hbl4 hBL hvnbd
  cases hNBDeq
  set s5 := setVarHOLFinite (nm "nbd") (.val (.word NBD)) s4
  have hel5 : s5.locals.lookup (nm "elen") = some (.val (.word EL)) := by rw [lk_set_ne _ _ (by decide)]; exact hel4
  have hml5 : s5.locals.lookup (nm "mlen") = some (.val (.word ML)) := by rw [lk_set_ne _ _ (by decide)]; exact hml4
  have hbl5 : s5.locals.lookup (nm "blen") = some (.val (.word BL)) := by rw [lk_set_ne _ _ (by decide)]; exact hbl4
  have hnmd5 : s5.locals.lookup (nm "nmd") = some (.val (.word NMD)) := by rw [lk_set_ne _ _ (by decide)]; exact hnmd4
  have hmd5 : s5.locals.lookup (nm "md") = some (.val (.word MD)) := by rw [lk_set_ne _ _ (by decide)]; exact hmd4
  have hn5 : s5.locals.lookup (nm "n") = some (.val (.word N)) := by rw [lk_set_ne _ _ (by decide)]; exact hn4
  have hnbd5 : s5.locals.lookup (nm "nbd") = some (.val (.word NBD)) := lk_set_self _ _ _
  refine Inv.CostP.pre (P := fun t => t = s5) ?_ (fun _ _ h => h)
  -- big = max(nbd, 2 * n)
  refine Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True)
      (tc (f := nm "max") (B := 0) (by decide_cbv)))
    (fun _ _ _ _ _ _ => trivial)
    ((funSpec_max guestCtx_code).and ((gw_hp (by decide_cbv)).and (mw_ro (by decide_cbv)))) ?_
  intro u5 _ hu5 vsM hvsM _ vbig st5 ⟨hmax, hgw5, hmw5⟩ _ _
  subst hu5
  have h2n_val : (BitVec.ofNat 64 2 * N).toNat = 2 * N.toNat := by
    rw [BitVec.toNat_mul, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by decide : 2 < 2 ^ 64),
        Nat.mod_eq_of_lt (by omega)]
  have heM : evs s5 [lv (nm "nbd"), mx2n] = some [.val (.word NBD), .val (.word (BitVec.ofNat 64 2 * N))] :=
    evs_cons (by rw [ev_lv]; exact hnbd5) (evs_cons (ev_mul2 (ev_cw _ 2) (by rw [ev_lv]; exact hn5)) evs_nil)
  rw [heM] at hvsM; cases hvsM
  obtain ⟨BIG, rfl, hBIGv⟩ := hmax (by simp [Good]) _ rfl NBD (BitVec.ofNat 64 2 * N) rfl
  rw [h2n_val] at hBIGv
  have hBigNbd : NBD.toNat ≤ BIG.toNat := by omega
  have hBig2n : 2 * N.toNat ≤ BIG.toNat := by omega
  have hBig512 : BIG.toNat ≤ 512 := by omega
  set s6 := setVarHOLFinite (nm "big") (.val (.word BIG)) { st5 with locals := s5.locals }
  have hel6 : s6.locals.lookup (nm "elen") = some (.val (.word EL)) := by rw [lk_set_ne _ _ (by decide)]; exact hel5
  have hml6 : s6.locals.lookup (nm "mlen") = some (.val (.word ML)) := by rw [lk_set_ne _ _ (by decide)]; exact hml5
  have hbl6 : s6.locals.lookup (nm "blen") = some (.val (.word BL)) := by rw [lk_set_ne _ _ (by decide)]; exact hbl5
  have hnmd6 : s6.locals.lookup (nm "nmd") = some (.val (.word NMD)) := by rw [lk_set_ne _ _ (by decide)]; exact hnmd5
  have hmd6 : s6.locals.lookup (nm "md") = some (.val (.word MD)) := by rw [lk_set_ne _ _ (by decide)]; exact hmd5
  have hn6 : s6.locals.lookup (nm "n") = some (.val (.word N)) := by rw [lk_set_ne _ _ (by decide)]; exact hn5
  have hnbd6 : s6.locals.lookup (nm "nbd") = some (.val (.word NBD)) := by rw [lk_set_ne _ _ (by decide)]; exact hnbd5
  have hbig6 : s6.locals.lookup (nm "big") = some (.val (.word BIG)) := lk_set_self _ _ _
  have hhp6g : s6.globals.lookup hpN = some (.val (.word Q_md)) := by show st5.globals.lookup hpN = _; rw [hgw5]; exact hhp4
  have hmem6 : s6.memory = st4.memory := hmw5
  -- 7 consecutive `alloc` calls: bd, base, r, prod, q, un, vn
  refine Inv.CostP.pre (P := fun t => t = s6) ?_ (fun _ _ h => h)
  -- 1. bd = alloc(big * 8 + 8)
  refine alloc_step (HP0 := Q_md) (he := fun t ht => by
      subst ht; exact ⟨BIG * 8#64 + 8#64, ev_add2 (ev_mul2 (by rw [ev_lv]; exact hbig6) (ev_cw _ 8)) (ev_cw _ 8)⟩)
    (hHP := fun t ht => by subst ht; exact ⟨hhp6g, hQmdLe, hQmd8⟩) ?_
  intro u6 N_bd Q_bd st_bd hu6 he_bd hleQbd hQbdLe hQbd8 hmem_bd hhpQbd
  subst hu6
  have hNbdSz : N_bd.toNat = 8 * BIG.toNat + 8 := by
    unfold mxBig8 at he_bd
    rw [ev_add2 (ev_mul2 (by rw [ev_lv]; exact hbig6) (ev_cw _ 8)) (ev_cw _ 8)] at he_bd; cases he_bd
    rw [BitVec.toNat_add, BitVec.toNat_mul, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by decide : 8 < 2 ^ 64),
        Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]; ring
  set s7 := setVarHOLFinite (nm "bd") (.val (.word Q_md)) { st_bd with locals := s6.locals }
  have hn7 : s7.locals.lookup (nm "n") = some (.val (.word N)) := by rw [lk_set_ne _ _ (by decide)]; exact hn6
  have hbig7 : s7.locals.lookup (nm "big") = some (.val (.word BIG)) := by rw [lk_set_ne _ _ (by decide)]; exact hbig6
  -- 2. base = alloc(n * 8)
  refine alloc_step (HP0 := Q_bd) (he := fun t ht => by
      subst ht; exact ⟨N * 8#64, ev_mul2 (by rw [ev_lv]; exact hn7) (ev_cw _ 8)⟩)
    (hHP := fun t ht => by subst ht; exact ⟨hhpQbd, hQbdLe, hQbd8⟩) ?_
  intro u7 N_base Q_base st_base hu7 he_base hleQbase hQbaseLe hQbase8 hmem_base hhpQbase
  subst hu7
  have hNbaseSz : N_base.toNat = 8 * N.toNat := by
    unfold mxN8 at he_base
    rw [ev_mul2 (by rw [ev_lv]; exact hn7) (ev_cw _ 8)] at he_base; cases he_base
    rw [BitVec.toNat_mul, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by decide : 8 < 2 ^ 64),
        Nat.mod_eq_of_lt (by omega)]; ring
  set s8 := setVarHOLFinite (nm "base") (.val (.word Q_bd)) { st_base with locals := s7.locals }
  have hn8 : s8.locals.lookup (nm "n") = some (.val (.word N)) := by rw [lk_set_ne _ _ (by decide)]; exact hn7
  have hbig8 : s8.locals.lookup (nm "big") = some (.val (.word BIG)) := by rw [lk_set_ne _ _ (by decide)]; exact hbig7
  -- 3. r = alloc(n * 8)
  refine alloc_step (HP0 := Q_base) (he := fun t ht => by
      subst ht; exact ⟨N * 8#64, ev_mul2 (by rw [ev_lv]; exact hn8) (ev_cw _ 8)⟩)
    (hHP := fun t ht => by subst ht; exact ⟨hhpQbase, hQbaseLe, hQbase8⟩) ?_
  intro u8 N_r Q_r st_r hu8 he_r hleQr hQrLe hQr8 hmem_r hhpQr
  subst hu8
  have hNrSz : N_r.toNat = 8 * N.toNat := by
    unfold mxN8 at he_r
    rw [ev_mul2 (by rw [ev_lv]; exact hn8) (ev_cw _ 8)] at he_r; cases he_r
    rw [BitVec.toNat_mul, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by decide : 8 < 2 ^ 64),
        Nat.mod_eq_of_lt (by omega)]; ring
  set s9 := setVarHOLFinite (nm "r") (.val (.word Q_base)) { st_r with locals := s8.locals }
  have hn9 : s9.locals.lookup (nm "n") = some (.val (.word N)) := by rw [lk_set_ne _ _ (by decide)]; exact hn8
  have hbig9 : s9.locals.lookup (nm "big") = some (.val (.word BIG)) := by rw [lk_set_ne _ _ (by decide)]; exact hbig8
  -- 4. prod = alloc(2 * n * 8)
  refine alloc_step (HP0 := Q_r) (he := fun t ht => by
      subst ht; exact ⟨(2#64 * N) * 8#64, ev_mul2 (ev_mul2 (ev_cw _ 2) (by rw [ev_lv]; exact hn9)) (ev_cw _ 8)⟩)
    (hHP := fun t ht => by subst ht; exact ⟨hhpQr, hQrLe, hQr8⟩) ?_
  intro u9 N_prod Q_prod st_prod hu9 he_prod hleQprod hQprodLe hQprod8 hmem_prod hhpQprod
  subst hu9
  have hNprodSz : N_prod.toNat = 16 * N.toNat := by
    unfold mx2n at he_prod
    rw [ev_mul2 (ev_mul2 (ev_cw _ 2) (by rw [ev_lv]; exact hn9)) (ev_cw _ 8)] at he_prod; cases he_prod
    rw [BitVec.toNat_mul, h2n_val, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by decide : 8 < 2 ^ 64),
        Nat.mod_eq_of_lt (by omega)]; ring
  set s10 := setVarHOLFinite (nm "prod") (.val (.word Q_r)) { st_prod with locals := s9.locals }
  have hn10 : s10.locals.lookup (nm "n") = some (.val (.word N)) := by rw [lk_set_ne _ _ (by decide)]; exact hn9
  have hbig10 : s10.locals.lookup (nm "big") = some (.val (.word BIG)) := by rw [lk_set_ne _ _ (by decide)]; exact hbig9
  -- 5. q = alloc(big * 8 + 8)
  refine alloc_step (HP0 := Q_prod) (he := fun t ht => by
      subst ht; exact ⟨BIG * 8#64 + 8#64, ev_add2 (ev_mul2 (by rw [ev_lv]; exact hbig10) (ev_cw _ 8)) (ev_cw _ 8)⟩)
    (hHP := fun t ht => by subst ht; exact ⟨hhpQprod, hQprodLe, hQprod8⟩) ?_
  intro u10 N_q Q_q st_q hu10 he_q hleQq hQqLe hQq8 hmem_q hhpQq
  subst hu10
  have hNqSz : N_q.toNat = 8 * BIG.toNat + 8 := by
    unfold mxBig8 at he_q
    rw [ev_add2 (ev_mul2 (by rw [ev_lv]; exact hbig10) (ev_cw _ 8)) (ev_cw _ 8)] at he_q; cases he_q
    rw [BitVec.toNat_add, BitVec.toNat_mul, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by decide : 8 < 2 ^ 64),
        Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]; ring
  set s11 := setVarHOLFinite (nm "q") (.val (.word Q_prod)) { st_q with locals := s10.locals }
  have hn11 : s11.locals.lookup (nm "n") = some (.val (.word N)) := by rw [lk_set_ne _ _ (by decide)]; exact hn10
  have hbig11 : s11.locals.lookup (nm "big") = some (.val (.word BIG)) := by rw [lk_set_ne _ _ (by decide)]; exact hbig10
  -- 6. un = alloc(big * 8 + 16)
  refine alloc_step (HP0 := Q_q) (he := fun t ht => by
      subst ht; exact ⟨BIG * 8#64 + 16#64, ev_add2 (ev_mul2 (by rw [ev_lv]; exact hbig11) (ev_cw _ 8)) (ev_cw _ 16)⟩)
    (hHP := fun t ht => by subst ht; exact ⟨hhpQq, hQqLe, hQq8⟩) ?_
  intro u11 N_un Q_un st_un hu11 he_un hleQun hQunLe hQun8 hmem_un hhpQun
  subst hu11
  have hNunSz : N_un.toNat = 8 * BIG.toNat + 16 := by
    unfold mxBig8 at he_un
    rw [ev_add2 (ev_mul2 (by rw [ev_lv]; exact hbig11) (ev_cw _ 8)) (ev_cw _ 16)] at he_un; cases he_un
    rw [BitVec.toNat_add, BitVec.toNat_mul, show (8#64 : BitVec 64).toNat = 8 from rfl,
        show (16#64 : BitVec 64).toNat = 16 from rfl,
        Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]; ring
  set s12 := setVarHOLFinite (nm "un") (.val (.word Q_q)) { st_un with locals := s11.locals }
  have hn12 : s12.locals.lookup (nm "n") = some (.val (.word N)) := by rw [lk_set_ne _ _ (by decide)]; exact hn11
  -- 7. vn = alloc(n * 8)
  refine alloc_step (HP0 := Q_un) (he := fun t ht => by
      subst ht; exact ⟨N * 8#64, ev_mul2 (by rw [ev_lv]; exact hn12) (ev_cw _ 8)⟩)
    (hHP := fun t ht => by subst ht; exact ⟨hhpQun, hQunLe, hQun8⟩) ?_
  intro u12 N_vn Q_vn st_vn hu12 he_vn hleQvn hQvnLe _ hmem_vn _
  subst hu12
  have hNvnSz : N_vn.toNat = 8 * N.toNat := by
    unfold mxN8 at he_vn
    rw [ev_mul2 (by rw [ev_lv]; exact hn12) (ev_cw _ 8)] at he_vn; cases he_vn
    rw [BitVec.toNat_mul, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by decide : 8 < 2 ^ 64),
        Nat.mod_eq_of_lt (by omega)]; ring
  set s13 := setVarHOLFinite (nm "vn") (.val (.word Q_un)) { st_vn with locals := s12.locals }
  have hmem13 : s13.memory = st4.memory :=
    hmem_vn.trans (hmem_un.trans (hmem_q.trans (hmem_prod.trans (hmem_r.trans (hmem_base.trans (hmem_bd.trans hmem6))))))
  let g : MxLayout :=
    { elen := EL, mlen := ML, blen := BL, nmd := NMD, md := MD, n := N, nbd := NBD, big := BIG,
      bd := Q_md, base := Q_bd, r := Q_base, prod := Q_r, q := Q_prod, un := Q_q, vn := Q_un,
      hElen := hEL, hMlen := hML, hBlen := hBL, hNmd := hNMD256, hN1 := hN1, hNnmd := hNnmd,
      hNbd := hNBD256, hBigNbd := hBigNbd, hBig2n := hBig2n, hBig512 := hBig512,
      hMdBd := by omega, hBdBase := by omega, hBaseR := by omega, hRProd := by omega,
      hProdQ := by omega, hQUn := by omega, hUnVn := by omega, hVnEnd := by omega }
  have hMx13 : MxInv g s13 := by
    refine ⟨?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩
    · simp only [s13, s12, s11, s10, s9, s8, s7, setVarHOLFinite, FUPDATE, HolFiniteMapExact.lookup_update]
      rw [if_neg (by decide), if_neg (by decide), if_neg (by decide), if_neg (by decide),
          if_neg (by decide), if_neg (by decide), if_neg (by decide)]; exact hel6
    · simp only [s13, s12, s11, s10, s9, s8, s7, setVarHOLFinite, FUPDATE, HolFiniteMapExact.lookup_update]
      rw [if_neg (by decide), if_neg (by decide), if_neg (by decide), if_neg (by decide),
          if_neg (by decide), if_neg (by decide), if_neg (by decide)]; exact hml6
    · simp only [s13, s12, s11, s10, s9, s8, s7, setVarHOLFinite, FUPDATE, HolFiniteMapExact.lookup_update]
      rw [if_neg (by decide), if_neg (by decide), if_neg (by decide), if_neg (by decide),
          if_neg (by decide), if_neg (by decide), if_neg (by decide)]; exact hbl6
    · simp only [s13, s12, s11, s10, s9, s8, s7, setVarHOLFinite, FUPDATE, HolFiniteMapExact.lookup_update]
      rw [if_neg (by decide), if_neg (by decide), if_neg (by decide), if_neg (by decide),
          if_neg (by decide), if_neg (by decide), if_neg (by decide)]; exact hnmd6
    · simp only [s13, s12, s11, s10, s9, s8, s7, setVarHOLFinite, FUPDATE, HolFiniteMapExact.lookup_update]
      rw [if_neg (by decide), if_neg (by decide), if_neg (by decide), if_neg (by decide),
          if_neg (by decide), if_neg (by decide), if_neg (by decide)]; exact hmd6
    · simp only [s13, s12, s11, s10, s9, s8, s7, setVarHOLFinite, FUPDATE, HolFiniteMapExact.lookup_update]
      rw [if_neg (by decide), if_neg (by decide), if_neg (by decide), if_neg (by decide),
          if_neg (by decide), if_neg (by decide), if_neg (by decide)]; exact hn6
    · simp only [s13, s12, s11, s10, s9, s8, s7, setVarHOLFinite, FUPDATE, HolFiniteMapExact.lookup_update]
      rw [if_neg (by decide), if_neg (by decide), if_neg (by decide), if_neg (by decide),
          if_neg (by decide), if_neg (by decide), if_neg (by decide)]; exact hnbd6
    · simp only [s13, s12, s11, s10, s9, s8, s7, setVarHOLFinite, FUPDATE, HolFiniteMapExact.lookup_update]
      rw [if_neg (by decide), if_neg (by decide), if_neg (by decide), if_neg (by decide),
          if_neg (by decide), if_neg (by decide), if_neg (by decide)]; exact hbig6
    · simp only [s13, s12, s11, s10, s9, s8, s7, setVarHOLFinite, FUPDATE, HolFiniteMapExact.lookup_update]
      rw [if_neg (by decide), if_neg (by decide), if_neg (by decide), if_neg (by decide),
          if_neg (by decide), if_neg (by decide)]; simp; rfl
    · simp only [s13, s12, s11, s10, s9, s8, setVarHOLFinite, FUPDATE, HolFiniteMapExact.lookup_update]
      rw [if_neg (by decide), if_neg (by decide), if_neg (by decide), if_neg (by decide),
          if_neg (by decide)]; simp; rfl
    · simp only [s13, s12, s11, s10, s9, setVarHOLFinite, FUPDATE, HolFiniteMapExact.lookup_update]
      rw [if_neg (by decide), if_neg (by decide), if_neg (by decide), if_neg (by decide)]; simp; rfl
    · simp only [s13, s12, s11, s10, setVarHOLFinite, FUPDATE, HolFiniteMapExact.lookup_update]
      rw [if_neg (by decide), if_neg (by decide), if_neg (by decide)]; simp; rfl
    · simp only [s13, s12, s11, setVarHOLFinite, FUPDATE, HolFiniteMapExact.lookup_update]
      rw [if_neg (by decide), if_neg (by decide)]; simp; rfl
    · simp only [s13, s12, setVarHOLFinite, FUPDATE, HolFiniteMapExact.lookup_update]
      rw [if_neg (by decide)]; simp; rfl
    · exact lk_set_self _ _ _
    · rw [hmem13]; exact hnzN hN1
  refine Inv.CostP.pre (P := MxInv g) ?_ (fun t _ ht => by subst ht; exact hMx13)
  -- bn_from_be(bp, blen, bd)
  refine Inv.costP_seq (R := MxInv g) ?_ ?_ ?_
  · refine Inv.costP_callD InitECandidate.Solver.Improvements.FastPrimitives.bn_from_be_cost_small ?_
    intro t _ hI vs hvs _
    obtain ⟨a0, r0, rfl, -, h1⟩ := evs_cons_inv hvs
    obtain ⟨a1, r1, rfl, e1, -⟩ := evs_cons_inv h1
    rw [ev_lv, hI.2.2.1] at e1; cases e1
    exact ⟨g.blen, rfl, g.hBlen⟩
  · refine hoare_callD (MemSafe.Bn.foot_bn_from_be guestCtx_code MemSafe.Helpers.alignedDom_guestCtx) ?_
    intro t _ hI vs hvs _ _ st hfoot _ _
    obtain ⟨a0, r0, rfl, -, h1⟩ := evs_cons_inv hvs
    obtain ⟨a1, r1, rfl, e1, h2⟩ := evs_cons_inv h1
    obtain ⟨a2, r2, rfl, e2, h3⟩ := evs_cons_inv h2
    rw [evs_nil] at h3; cases h3
    rw [ev_lv, hI.2.2.1] at e1; cases e1
    rw [ev_lv, hI.2.2.2.2.2.2.2.2.1] at e2; cases e2
    have hpre : MemSafe.Bn.FbPre [a0, .val (.word g.blen), .val (.word g.bd)] :=
      ⟨g.bd, g.blen, rfl, rfl, by
        have := g.hBlen; have := g.hBdBase; have := g.hBaseR; have := g.hRProd
        have := g.hProdQ; have := g.hQUn; have := g.hUnVn; have := g.hVnEnd; omega⟩
    obtain ⟨-, hmod⟩ := hfoot (by simp [Good]) hpre
    refine mxInv_of_mem hI rfl (rd_eq_of_modifiesOnly hmod ?_)
    rintro ⟨D', N', hD', hN', hov⟩
    simp only [MemSafe.argW, List.getElem?_cons_succ, List.getElem?_cons_zero] at hD' hN'
    cases hD'; cases hN'
    exact not_overlap_mdTop g (le_refl _) hov
  -- bn_mod(bd, nbd, md, n, base, q, un, vn)
  have hMod1 := mxInv_mod (σ := σ) (g := g) (u := nm "bd") (m := lv (nm "nbd")) (r := "base") (Or.inl rfl)
    (fun _ hI => ⟨g.bd, hI.2.2.2.2.2.2.2.2.1⟩)
    (fun _ hI => ⟨g.nbd, by rw [ev_lv]; exact hI.2.2.2.2.2.2.1, g.hBigNbd⟩)
  refine Inv.costP_seq (R := MxInv g) hMod1.1 hMod1.2 ?_
  -- t = be_top_bit(ep, elen)
  refine Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True)
      (tc (f := nm "be_top_bit") (B := 68719476754) (by decide_cbv)))
    (fun _ _ _ _ _ _ => trivial) (hbit.and (mw_ro (by decide_cbv))) ?_
  intro u _ hI vs hvs _ vt st ⟨hbt, hmw⟩ _ _
  obtain ⟨a0, r0, rfl, -, h1⟩ := evs_cons_inv hvs
  obtain ⟨a1, r1, rfl, e1, h2⟩ := evs_cons_inv h1
  rw [evs_nil] at h2; cases h2
  rw [ev_lv, hI.1] at e1; cases e1
  have hT : smallIndex (some vt) := hbt a0 g.elen rfl g.hElen vt rfl
  refine Inv.CostP.pre (P := fun s => MxInv g s ∧ smallIndex (s.locals.lookup (nm "t"))) ?_ ?_
  swap
  · intro s _ hs; subst hs
    exact ⟨mxInv_setT (mxInv_of_mem hI rfl (by show rd st.memory _ = _; rw [hmw]; rfl)),
      by rw [lk_set_self]; exact hT⟩
  exact Inv.costP_seq (R := fun _ => True) (mxCase_costV g) (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_seq (callC (tc (f := nm "bn_to_be") (B := 34359738377) (by decide_cbv)) _)
      (cost_seq (callC (tc (f := nm "heap_release") (B := 0) (by decide_cbv)) _) (cost_return _))))

theorem mx_callee_V (hbit : FunSpec σ guestCtx (nm "be_top_bit") bitReturn) :
    Inv.CalleeCostP σ guestCtx (nm "modexp") MxPreV mxPriceV := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hall⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen code_modexp hl
  refine Inv.CostP.pre (mxBody_costV hbit) ?_
  rintro s _ ⟨hloc, ⟨⟨BL, hBL1, hBL2⟩, ⟨EL, hEL1, hEL2⟩, ⟨ML, hML1, hML2⟩⟩, hHP⟩
  have h7 : vs.length = 7 := by rw [← hlen]; rfl
  have l1 := (hall 1 (by decide) (by omega)).1
  have l3 := (hall 3 (by decide) (by omega)).1
  have l5 := (hall 5 (by decide) (by omega)).1
  rw [List.getElem?_eq_getElem (by omega)] at hBL1 hEL1 hML1
  simp only [Option.some.injEq] at hBL1 hEL1 hML1
  exact ⟨EL, ML, BL, by rw [hloc, ← hEL1]; exact l3, hEL2,
    by rw [hloc, ← hML1]; exact l5, hML2,
    by rw [hloc, ← hBL1]; exact l1, hBL2, hHP⟩

/-! ## 4. Unconditional `pre_modexp` cost (`1.8 × 10^12`, down from `4.3224 × 10^16`) -/

abbrev preModexpBFast : Nat := 2200000000000

private theorem decCallAllocHP {L : LF} {x : MlS} {args : List (ExpHOL 64)} {k : ProgHOL 64} {Bk : Nat}
    (hx : freshIn L x = true)
    (hk : Inv.CostP σ guestCtx (fun s => Hold ((x, isW) :: L) s ∧ HeapOK s) k Bk) :
    Inv.CostP σ guestCtx (Hold L) (.decCall x .one (nm "alloc") args k) (1 + 2 + Bk) := by
  refine Band.costP_decCall (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True)
      (tc (f := nm "alloc") (B := 2) (by decide_cbv)))
    (fun _ _ _ _ _ _ => trivial) (funSpec_alloc guestCtx_code) ?_
  intro s _ hL vs _ _ v st hR _ _
  obtain ⟨N, P0, Q0, -, -, rfl, hhp1, -, -, -, hQv, hQle⟩ := hR v rfl
  refine hk.pre ?_
  intro t _ ht; subst ht
  refine ⟨hold_cons (by rw [lk_set_self]; exact ⟨P0, rfl⟩) (hold_set hx _ hL),
    Q0, hhp1, hQle, by rw [hQv]; omega⟩

private theorem seqHP_br {L : LF} {off : ExpHOL 64} {len dst : String} {k : ProgHOL 64} {Bk : Nat}
    (hk : Inv.CostP σ guestCtx (fun s => Hold L s ∧ HeapOK s) k Bk) :
    Inv.CostP σ guestCtx (fun s => Hold L s ∧ HeapOK s) (.seq (pmBr off len dst) k)
      ((1 + 274877907018 + 0) + Bk) := by
  refine Inv.costP_seq
    (Inv.costP_of_cost (callC (tc (f := nm "buffer_read") (B := 274877907018) (by decide_cbv)) _))
    ?_ hk
  refine hoare_callD (gw_hp (by decide_cbv)) ?_
  intro s _ ⟨hL, HP, hHPg, hHPle, hHP8⟩ _ _ _ _ st hgw _ _
  exact ⟨hL, HP, by show st.globals.lookup hpN = _; rw [hgw]; exact hHPg, hHPle, hHP8⟩

theorem pre_body_fast (hbit : FunSpec σ guestCtx (nm "be_top_bit") bitReturn) :
    Inv.CostP σ guestCtx (Hold []) pmBody preModexpBFast := by
  unfold pmBody pmHdr pmBl pmBlen pmEl pmElen pmMl pmMlen pmExp pmHlen pmHead pmCost pmCharge pmOut pmMk
    pmA1 pmA2 pmA3 pmC preModexpBFast
  exact Inv.CostP.mono
    (decK (by decide_cbv)
    (decK (by decide_cbv)
    (decK (by decide_cbv)
    (decK (by decide_cbv)
    (seqK (callC (tc (f := nm "buffer_read") (B := 274877907018) (by decide_cbv)) _) (by decide_cbv)
    (decCallK (by decide_cbv) (tc (f := nm "u256_from_be") (B := 34359738381) (by decide_cbv))
    (decCallW (by decide_cbv) (tc (f := nm "sat_word") (B := 0) (by decide_cbv))
    (ModB.guardA (x := "blen") (by simp)
    (decCallK (by decide_cbv) (tc (f := nm "u256_from_be") (B := 34359738381) (by decide_cbv))
    (decCallW (by decide_cbv) (tc (f := nm "sat_word") (B := 0) (by decide_cbv))
    (ModB.guardA (x := "elen") (by simp)
    (decCallK (by decide_cbv) (tc (f := nm "u256_from_be") (B := 34359738381) (by decide_cbv))
    (decCallW (by decide_cbv) (tc (f := nm "sat_word") (B := 0) (by decide_cbv))
    (ModB.guardA (x := "mlen") (by simp)
    (decK (by decide_cbv)
    (decCallK (by decide_cbv) (tc (f := nm "min") (B := 0) (by decide_cbv))
    (seqK (callC (tc (f := nm "buffer_read") (B := 274877907018) (by decide_cbv)) _) (by decide_cbv)
    (decCallK (by decide_cbv) (tc (f := nm "u256_from_be") (B := 34359738381) (by decide_cbv))
    (decCallK (by decide_cbv) (tc (f := nm "modexp_gas") (B := 6) (by decide_cbv))
    (seqK (callC (tc (f := nm "charge_gas") (B := 0) (by decide_cbv)) _) (by decide_cbv)
    (seqK (cost_ite (cost_decCall (tc (f := nm "alloc") (B := 2) (by decide_cbv))
        (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_return _)))) cost_skip) (by decide_cbv)
    (decCallK (by decide_cbv) (tc (f := nm "alloc") (B := 2) (by decide_cbv))
    (decCallK (by decide_cbv) (tc (f := nm "heap_mark") (B := 0) (by decide_cbv))
    (decCallK (by decide_cbv) (tc (f := nm "alloc") (B := 2) (by decide_cbv))
    (decCallK (by decide_cbv) (tc (f := nm "alloc") (B := 2) (by decide_cbv))
    (decCallAllocHP (by decide_cbv)
    (seqHP_br (seqHP_br (seqHP_br
    (Inv.costP_seq (R := fun _ => True)
      (Inv.costP_callD (mx_callee_V hbit) fun s _ ⟨hL, hHP⟩ vs hvs callee =>
        ⟨ModB.modexp_pre (by simp) (by simp) (by simp) s (by trivial) hL vs hvs callee, hHP⟩)
      (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (cost_seq (callC (tc (f := nm "heap_release") (B := 0) (by decide_cbv)) _)
        (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_return _)))))))))))))))))))))))))))))))))))
    (by decide)

theorem pre_modexp_cost_fast : CalleeCost σ guestCtx (nm "pre_modexp") preModexpBFast := by
  have hbit : FunSpec σ guestCtx (nm "be_top_bit") bitReturn := by
    intro vs body cl sh hl s hs loc r hr p n args cap v hret
    obtain ⟨w, hw, how⟩ := TopBitFunction.funSpec_bounded (σ := σ) guestCtx_code vs body cl sh hl s hs loc r hr p n
      args cap v hret
    exact ⟨w, congrArg some hw, how⟩
  intro vs body lc rs hl
  obtain ⟨ps, hbody⟩ := lookupCode_some hl
  rw [guestCtx_code, code_pre_modexp] at hbody
  have he : body = pmBody := (congrArg (fun row => row.2.1) (Option.some.inj hbody)).symm
  rw [he]
  exact Inv.cost_of_costP_true ((pre_body_fast hbit).pre (fun _ _ _ => fun p hp => by simp at hp))

#eval ("iterPV", iterPV)
#eval ("mxCasePV", mxCasePV)
#eval ("preModexpBFast", preModexpBFast)
#print axioms pre_modexp_cost_fast

end InitECandidate.Solver.ModB.ModexpFastV

