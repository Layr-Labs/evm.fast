import InitECandidate.Solver.Rlp.LcFast
import InitECandidate.Solver.Tight2.RlpLcTight
import InitECandidate.Solver.Rlp.Slices
import InitECandidate.Solver.Copy.Tiny
import InitECandidate.Solver.Band3.DecAcct
import InitECandidate.Solver.MemSafe.Loc.DecMain
import InitECandidate.Solver.Improvements.FourthConditionalCallCost

/-!
# Heap-span-bounded RLP decoding (`Rlp/DecFastG.lean`)

When the input byte slice lies inside `[heapBase, q.hp)` (so `len ≤ Hspan = 251,658,240`):
- `ri_callee_hspan`: `rlp_item(p, len)` ≤ `bRiFast ≈ 5.79B` (down from `25.84T`, **`4,464×`** drop!)
- `rdf_callee_hspan`: `rlp_decode_fully(p, len)` ≤ `bRdfFast ≈ 5.79B` (down from `25.84T`, **`4,464×`** drop!)
- `ls_callee_hspan`: `rlp_list_to_slices(p, len)` ≤ `bLsFast ≈ 9.06B` (down from `13.71T`, **`1,513×`** drop!)
- `decAcct_callee_hspan`: `decode_account_from_leaf(p, n, acct_out)` ≤ `bDecAcctFast ≈ 38.0B`
  (down from `142.9T`, **`3,760×`** drop!)
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Rlp.DecFastG
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Rlp InitECandidate.Solver.Rlp.LcFast
open InitECandidate.Solver.Spec.Mpt.Leaves
open InitECandidate.Solver.Spec.Mpt.Dec
open InitECandidate.Solver.MemSafe (ptrsOf Ptrs heapBase heapEnd rd)
open InitECandidate.Solver.MemSafe.Loc (rdf_nz ev_ldArr rd_tk)

variable {σ : Type}

/-! ## 1. `rlp_item` under `len ≤ Hspan` (`bRiFast ≈ 5.79B`) -/

private theorem cRlpFail0 : CalleeCost σ guestCtx (nm "rlp_fail") 0 :=
  InitECandidate.Solver.MemSafe.Wire.calleeCost_guest rfl

private theorem cost_failIf (c : ExpHOL 64) (m : Nat) :
    Cost σ guestCtx (failIf c m) 1 := by
  unfold failIf
  exact (cost_ite (cost_call (Bh := 0) cRlpFail0 (by intro _ _ _ _ h; cases h)) cost_skip).mono (by omega)

private theorem funRet_rlp_fail : FunRet σ guestCtx (nm "rlp_fail") (fun _ _ => False) :=
  funRet_never_of fun vs body callee rs hl => by
    rw [guestCtx_code] at hl
    obtain ⟨rfl, -, -⟩ := lookupCode_one code_rlp_fail hl
    exact hoare_seq (R := fun _ _ => False) hoare_raise (fun _ _ _ _ _ h => h.elim) (fun _ _ h => h.elim)

private theorem cost_riShort : Cost σ guestCtx riShort 2 := by
  unfold riShort
  exact (cost_dec (cost_seq (cost_failIf _ _) (cost_seq (cost_ite (cost_failIf _ _) cost_skip) (cost_return _)))).mono (by omega)

abbrev bRiShortList : Nat := 1 + ((1 + Tight2.bLcTight + 0) + 0)

private theorem cost_riShortList :
    Inv.CostP σ guestCtx
      (fun s => ∃ B : BitVec 64, s.locals.lookup (nm "b") = some (.val (.word B)) ∧
        192 ≤ B.toNat ∧ B.toNat ≤ 247)
      riShortList bRiShortList := by
  unfold riShortList bRiShortList
  refine Inv.costP_dec fun s _ ⟨B, hB, h1, h2⟩ v hv _ => ?_
  rw [ev_sub2 (ev_lw hB) (ev_cw _ 192)] at hv; cases hv
  set N := B - BitVec.ofNat 64 192
  have hN : N.toNat ≤ Hspan := by
    have hH : Hspan = 251658240 := by decide
    have hsub : N.toNat = B.toNat - 192 := by
      dsimp only [N]; rw [BitVec.toNat_sub]; simp only [BitVec.toNat_ofNat]; omega
    omega
  refine Inv.costP_seq (R := fun t => t.locals.lookup (nm "n") = some (.val (.word N)))
    (Inv.costP_of_cost (cost_failIf _ _)) ?_ ?_
  · refine hoare_pre (P := fun t => t.locals.lookup (nm "n") = some (.val (.word N)))
      (hoare_post (hoare_guard funRet_rlp_fail) fun _ _ _ _ ⟨_, h, _⟩ _ => h)
      (fun t _ ht => by subst ht; exact lk_set_self _ _ _)
  · refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (cost_return _))
    refine Inv.costP_callD Tight2.lc_callee_hspan_tight ?_
    intro t _ hn vs hvs _
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    obtain ⟨P, rfl⟩ : ∃ P, a1 = .val (.word P) := by
      obtain ⟨_, _, _, _, rfl⟩ := Inv.ev_add2_inv ha1; exact ⟨_, rfl⟩
    rw [ev_lw hn] at ha2; cases ha2
    exact ⟨P, N, rfl, hN⟩

abbrev bRiLongStr : Nat := 1 + (1 + rrlP + (1 + (1 + 0)))
abbrev bRiLongList : Nat := 1 + (1 + rrlP + (1 + (1 + ((1 + Tight2.bLcTight + 0) + 0))))

private theorem cost_riLongStr :
    Inv.CostP σ guestCtx
      (fun s => ∃ LL : BitVec 64, s.locals.lookup (nm "ll") = some (.val (.word LL)) ∧ LL.toNat ≤ 8)
      (riLongTail riLongStrRet) bRiLongStr := by
  unfold riLongTail riLongStrRet bRiLongStr
  refine Inv.costP_seq (R := fun t => ∃ LL : BitVec 64, t.locals.lookup (nm "ll") = some (.val (.word LL)) ∧ LL.toNat ≤ 8)
    (Inv.costP_of_cost (cost_failIf _ _))
    (hoare_post (hoare_guard funRet_rlp_fail) fun _ _ _ _ ⟨_, h, _⟩ _ => h) ?_
  refine Band.costP_decCall rrl_callee ?_ (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ _ => ?_
  · intro t _ ⟨LL, hLL, h8⟩ vs hvs _
    obtain ⟨a1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    rw [ev_lw hLL] at ha2; cases ha2
    exact ⟨LL, rfl, h8⟩
  · exact Inv.costP_of_cost (cost_seq (cost_failIf _ _) (cost_seq (cost_failIf _ _) (cost_return _)))

private theorem cost_riLongList :
    Inv.CostP σ guestCtx
      (fun s => ∃ L LL : BitVec 64,
        s.locals.lookup (nm "len") = some (.val (.word L)) ∧
        s.locals.lookup (nm "ll") = some (.val (.word LL)) ∧
        1 ≤ L.toNat ∧ L.toNat ≤ Hspan ∧ LL.toNat ≤ 8)
      (riLongTail riLongListRet) bRiLongList := by
  unfold riLongTail riLongListRet bRiLongList
  have hH : Hspan = 251658240 := by decide
  refine Inv.costP_seq (R := fun t => ∃ L LL : BitVec 64,
      t.locals.lookup (nm "len") = some (.val (.word L)) ∧
      t.locals.lookup (nm "ll") = some (.val (.word LL)) ∧
      1 + LL.toNat ≤ L.toNat ∧ L.toNat ≤ Hspan ∧ LL.toNat ≤ 8)
    (Inv.costP_of_cost (cost_failIf _ _)) ?_ ?_
  · refine hoare_post (hoare_guard funRet_rlp_fail) fun _ t _ _ ⟨_, ⟨L, LL, hL, hLL, hL1, hLH, h8⟩, hc⟩ _ => ?_
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
    rw [ev_sub2 (ev_lw hL) (ev_cw _ 1)] at hx; cases hx
    rw [ev_lw hLL] at hy; cases hy
    have hge : LL.toNat ≤ (L - BitVec.ofNat 64 1).toNat := by
      simp only [wordCmpHOL, decide_eq_false_iff_not, BitVec.lt_def] at hxy; omega
    have hsub : (L - BitVec.ofNat 64 1).toNat = L.toNat - 1 := by
      rw [BitVec.toNat_sub]; simp only [BitVec.toNat_ofNat]; omega
    exact ⟨L, LL, hL, hLL, by omega, hLH, h8⟩
  refine Band.costP_decCall rrl_callee ?_ (funSpec_true _) ?_
  · intro t _ ⟨L, LL, hL, hLL, _, _, h8⟩ vs hvs _
    obtain ⟨a1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    rw [ev_lw hLL] at ha2; cases ha2
    exact ⟨LL, rfl, h8⟩
  intro s _ ⟨L, LL, hL, hLL, h1LL, hLH, h8⟩ _ _ _ v st _ _ hsh
  obtain ⟨N, rfl⟩ := val_of_shapeEq_one' hsh
  refine Inv.CostP.pre (P := fun t =>
      t.locals.lookup (nm "len") = some (.val (.word L)) ∧
      t.locals.lookup (nm "ll") = some (.val (.word LL)) ∧
      t.locals.lookup (nm "n") = some (.val (.word N))) ?_
    (fun t _ ht => by
      subst ht
      exact ⟨by rw [lk_set_ne _ _ (by decide)]; exact hL,
        by rw [lk_set_ne _ _ (by decide)]; exact hLL, lk_set_self _ _ _⟩)
  refine Inv.costP_seq (R := fun t =>
      t.locals.lookup (nm "len") = some (.val (.word L)) ∧
      t.locals.lookup (nm "ll") = some (.val (.word LL)) ∧
      t.locals.lookup (nm "n") = some (.val (.word N)))
    (Inv.costP_of_cost (cost_failIf _ _))
    (hoare_post (hoare_guard funRet_rlp_fail) fun _ _ _ _ ⟨_, h, _⟩ _ => h) ?_
  refine Inv.costP_seq (R := fun t => t.locals.lookup (nm "n") = some (.val (.word N)) ∧ N.toNat ≤ Hspan)
    (Inv.costP_of_cost (cost_failIf _ _)) ?_ ?_
  · refine hoare_post (hoare_guard funRet_rlp_fail) fun _ t _ _ ⟨_, ⟨hLt, hLLt, hNt⟩, hc⟩ _ => ?_
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
    rw [ev_sub2 (ev_sub2 (ev_lw hLt) (ev_cw _ 1)) (ev_lw hLLt)] at hx; cases hx
    rw [ev_lw hNt] at hy; cases hy
    have hge : N.toNat ≤ (L - BitVec.ofNat 64 1 - LL).toNat := by
      simp only [wordCmpHOL, decide_eq_false_iff_not, BitVec.lt_def] at hxy; omega
    have hs1 : (L - BitVec.ofNat 64 1).toNat = L.toNat - 1 := by
      rw [BitVec.toNat_sub]; simp only [BitVec.toNat_ofNat]; omega
    have hs2 : (L - BitVec.ofNat 64 1 - LL).toNat = L.toNat - 1 - LL.toNat := by
      rw [BitVec.toNat_sub]; omega
    exact ⟨hNt, by omega⟩
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_return _))
  refine Inv.costP_callD Tight2.lc_callee_hspan_tight ?_
  intro t _ ⟨hNt, hNH⟩ vs hvs _
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2; cases hr2
  obtain ⟨_, _, _, _, _, _, rfl⟩ := ev_add3_inv' ha1
  rw [ev_lw hNt] at ha2; cases ha2
  exact ⟨_, N, rfl, hNH⟩

abbrev bRiFast : Nat := 1 + max 0 (max 2 (max bRiLongStr (max bRiShortList bRiLongList)))

theorem ri_callee_hspan : Inv.CalleeCostP σ guestCtx (nm "rlp_item") LenHspan bRiFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, -, hB⟩ := lookupCode_two code_rlp_item (by decide) hl
  refine Inv.CostP.pre (P := fun s => ∃ L : BitVec 64, s.locals.lookup (nm "len") = some (.val (.word L)) ∧
      L.toNat ≤ Hspan) ?_ ?_
  swap
  · rintro s _ ⟨hloc, P, L, hvs, hL⟩
    simp only [List.cons.injEq, and_true] at hvs
    obtain ⟨rfl, rfl⟩ := hvs
    exact ⟨L, by rw [hloc]; exact hB, hL⟩
  unfold riBody bRiFast
  refine Inv.costP_seq (R := fun s => ∃ L : BitVec 64, s.locals.lookup (nm "len") = some (.val (.word L)) ∧
      1 ≤ L.toNat ∧ L.toNat ≤ Hspan)
    (Inv.costP_of_cost (cost_failIf _ _)) ?_ ?_
  · refine hoare_post (hoare_guard funRet_rlp_fail) fun _ t _ _ ⟨_, ⟨L, hL, hLH⟩, hc⟩ _ => ?_
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
    rw [ev_lw hL] at hx; rw [ev_cw] at hy; cases hx; cases hy
    have hne : L ≠ 0 := by simp [wordCmpHOL] at hxy; exact hxy
    have hpos : 1 ≤ L.toNat := by
      by_contra h0; exact hne (BitVec.eq_of_toNat_eq (by simp; omega))
    exact ⟨L, hL, hpos, hLH⟩
  refine Inv.costP_dec fun s _ ⟨L, hL, hL1, hLH⟩ v hv _ => ?_
  obtain ⟨B, rfl, hB256⟩ : ∃ B : BitVec 64, v = .val (.word B) ∧ B.toNat < 256 := by
    simp only [ev, evalHOLExact] at hv
    split at hv
    · simp only [Option.map_eq_some_iff] at hv
      obtain ⟨b, -, rfl⟩ := hv
      have hb : b.toNat < 256 := UInt8.toNat_lt b
      exact ⟨BitVec.ofNat 64 b.toNat, rfl, by
        rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]; exact hb⟩
    · simp at hv
  refine Inv.CostP.pre (P := fun t =>
      t.locals.lookup (nm "len") = some (.val (.word L)) ∧
      t.locals.lookup (nm "b") = some (.val (.word B)) ∧ B.toNat < 256) ?_
    (fun t _ ht => by
      subst ht
      exact ⟨by rw [lk_set_ne _ _ (by decide)]; exact hL, lk_set_self _ _ _, hB256⟩)
  -- Branch 1: `b <+ 128`
  refine Rlp.HdrFast.ite_step_max (by decide) (Inv.costP_of_cost (cost_return _)) (R := fun t =>
      t.locals.lookup (nm "len") = some (.val (.word L)) ∧
      t.locals.lookup (nm "b") = some (.val (.word B)) ∧ 128 ≤ B.toNat ∧ B.toNat < 256) ?_ ?_
  · intro t ⟨hLt, hBt, hBlt⟩ hc
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
    rw [ev_lw hBt] at hx; rw [ev_cw] at hy; cases hx; cases hy
    simp only [wordCmpHOL, decide_eq_false_iff_not, BitVec.lt_def, BitVec.toNat_ofNat] at hxy
    exact ⟨hLt, hBt, by omega, hBlt⟩
  -- Branch 2: `b ≤ 183`
  refine Rlp.HdrFast.ite_step_max (by decide) (Inv.costP_of_cost cost_riShort) (R := fun t =>
      t.locals.lookup (nm "len") = some (.val (.word L)) ∧
      t.locals.lookup (nm "b") = some (.val (.word B)) ∧ 184 ≤ B.toNat ∧ B.toNat < 256) ?_ ?_
  · intro t ⟨hLt, hBt, _, hBlt⟩ hc
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
    rw [ev_cw] at hx; rw [ev_lw hBt] at hy; cases hx; cases hy
    simp only [wordCmpHOL, BitVec.lt_def, BitVec.toNat_ofNat] at hxy
    simp at hxy
    exact ⟨hLt, hBt, by omega, hBlt⟩
  -- Branch 3: `b ≤ 191` (`ll = b - 183 ≤ 8`)
  refine Rlp.HdrFast.ite_step_max (by decide) ?_ (R := fun t =>
      t.locals.lookup (nm "len") = some (.val (.word L)) ∧
      t.locals.lookup (nm "b") = some (.val (.word B)) ∧ 192 ≤ B.toNat ∧ B.toNat < 256) ?_ ?_
  · refine Inv.costP_dec fun t _ ⟨⟨_, hBt, h184, _⟩, w, hw, hw0⟩ v hv _ => ?_
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    rw [ev_cw] at hx; rw [ev_lw hBt] at hy; cases hx; cases hy
    simp only [wordCmpHOL, BitVec.lt_def, BitVec.toNat_ofNat] at hxy
    simp at hxy
    rw [ev_sub2 (ev_lw hBt) (ev_cw _ 183)] at hv; cases hv
    refine Inv.CostP.pre cost_riLongStr fun u _ hu => ?_
    subst hu
    refine ⟨B - BitVec.ofNat 64 183, lk_set_self _ _ _, ?_⟩
    rw [BitVec.toNat_sub]; simp only [BitVec.toNat_ofNat]; omega
  · intro t ⟨hLt, hBt, _, hBlt⟩ hc
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
    rw [ev_cw] at hx; rw [ev_lw hBt] at hy; cases hx; cases hy
    simp only [wordCmpHOL, BitVec.lt_def, BitVec.toNat_ofNat] at hxy
    simp at hxy
    exact ⟨hLt, hBt, by omega, hBlt⟩
  -- Branch 4: `b ≤ 247` (`riShortList`) vs `b ≥ 248` (`riLongList`)
  refine Rlp.HdrFast.ite_step_max (by decide) ?_ (R := fun t =>
      t.locals.lookup (nm "len") = some (.val (.word L)) ∧
      t.locals.lookup (nm "b") = some (.val (.word B)) ∧ 248 ≤ B.toNat ∧ B.toNat < 256) ?_ ?_
  · refine Inv.CostP.pre cost_riShortList fun t _ ⟨⟨_, hBt, h192, _⟩, w, hw, hw0⟩ => ?_
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    rw [ev_cw] at hx; rw [ev_lw hBt] at hy; cases hx; cases hy
    simp only [wordCmpHOL, BitVec.lt_def, BitVec.toNat_ofNat] at hxy
    simp at hxy
    exact ⟨B, hBt, h192, by omega⟩
  · intro t ⟨hLt, hBt, _, hBlt⟩ hc
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
    rw [ev_cw] at hx; rw [ev_lw hBt] at hy; cases hx; cases hy
    simp only [wordCmpHOL, BitVec.lt_def, BitVec.toNat_ofNat] at hxy
    simp at hxy
    exact ⟨hLt, hBt, by omega, hBlt⟩
  -- Branch 5: `b ≥ 248`, `ll = b - 247 ≤ 8`
  refine Inv.costP_dec fun t _ ⟨hLt, hBt, h248, hBlt⟩ v hv _ => ?_
  rw [ev_sub2 (ev_lw hBt) (ev_cw _ 247)] at hv; cases hv
  refine Inv.CostP.pre cost_riLongList fun u _ hu => ?_
  subst hu
  refine ⟨L, B - BitVec.ofNat 64 247, by rw [lk_set_ne _ _ (by decide)]; exact hLt,
    lk_set_self _ _ _, hL1, hLH, ?_⟩
  rw [BitVec.toNat_sub]; simp only [BitVec.toNat_ofNat]; omega

/-! ## 2. `rlp_decode_fully` under `len ≤ Hspan` (`bRdfFast ≈ 5.79B`) -/

abbrev bRdfFast : Nat := 1 + bRiFast + (1 + 0)

theorem rdf_callee_hspan : Inv.CalleeCostP σ guestCtx (nm "rlp_decode_fully") LenHspan bRdfFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two code_rlp_decode_fully (by decide) hl
  unfold rdfBody bRdfFast
  refine Inv.CostP.pre (P := fun s => ∃ P L : BitVec 64,
      s.locals.lookup (nm "p") = some (.val (.word P)) ∧
      s.locals.lookup (nm "len") = some (.val (.word L)) ∧ L.toNat ≤ Hspan) ?_ ?_
  swap
  · rintro s _ ⟨hloc, P, L, hvs, hL⟩
    simp only [List.cons.injEq, and_true] at hvs
    obtain ⟨rfl, rfl⟩ := hvs
    exact ⟨P, L, by rw [hloc]; exact hA, by rw [hloc]; exact hB, hL⟩
  refine Band.costP_decCall ri_callee_hspan ?_ (funSpec_true _) fun _ _ _ _ _ _ _ _ _ _ _ =>
    Inv.costP_of_cost (cost_seq (cost_failIf _ _) (cost_return _))
  intro s _ ⟨P, L, hP, hL, hLH⟩ vs' hvs' _
  rw [evs_cons (ev_lw hP) (evs_cons (ev_lw hL) evs_nil)] at hvs'; cases hvs'
  exact ⟨P, L, rfl, hLH⟩

/-! ## 3. `rlp_list_to_slices` under `SlPreFast` (`bLsFast ≈ 9.06B`) -/

def SlPreFast (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ P N : BitVec 64, vs = [.val (.word P), .val (.word N)] ∧
    ∃ p : Ptrs, ptrsOf s = some p ∧ p.Ordered ∧ heapBase ≤ P.toNat ∧ P.toNat + N.toNat ≤ p.hp

abbrev lsLBFast : Nat := 1 + Rlp.HdrFast.ituPFast + 0
abbrev bLsFast : Nat := 1 + Tight2.bLcTight + (1 + 2 + ((Hspan + 1) * (lsLBFast + 1) + 0))

private theorem lsLB_cost_fast : Cost σ guestCtx lsLB lsLBFast := by
  rw [e_lb, e_k]
  unfold Bnm.stBody lsLBFast
  exact (cost_decCall Rlp.HdrFast.itu_callee_fast
    (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
      (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))))).mono (by omega)

theorem ls_callee_hspan : Inv.CalleeCostP σ guestCtx (nm "rlp_list_to_slices") SlPreFast bLsFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two code_ls (by decide) hl
  intro s0 hs0 ⟨hloc, P, N, hvs, p, hp, hord, hP, hPN⟩ hg
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  have hhp : p.hp ≤ heapEnd := hord.2.1
  have hNH : N.toNat ≤ Hspan := by unfold Hspan; omega
  have hp0 : s0.locals.lookup (nm "p") = some (.val (.word P)) := by rw [hloc]; exact hA
  have hl0 : s0.locals.lookup (nm "len") = some (.val (.word N)) := by rw [hloc]; exact hB
  suffices hC : Inv.CostP σ guestCtx (fun t => t = s0) lsBody bLsFast from hC s0 hs0 rfl hg
  rw [e_ls]
  unfold bLsFast
  refine Band.costP_decCall Tight2.lc_callee_hspan_tight ?_ (funSpec_rlp_list_count_parsed guestCtx_code) ?_
  · rintro t _ rfl vs' hvs' _
    change evs t [lv (nm "p"), lv (nm "len")] = some vs' at hvs'
    rw [evs_cons (ev_lw hp0) (evs_cons (ev_lw hl0) evs_nil)] at hvs'; cases hvs'
    exact ⟨P, N, rfl, hNH⟩
  intro s _ hs_eq vs' hvs' cal v st hR _ _
  rcases hs_eq.symm with rfl
  change evs s0 [lv (nm "p"), lv (nm "len")] = some vs' at hvs'
  rw [evs_cons (ev_lw hp0) (evs_cons (ev_lw hl0) evs_nil)] at hvs'; cases hvs'
  obtain ⟨C, rfl, hpar⟩ := hR v rfl p ((Spec.Mpt.ptrsOf_frame rfl).trans hp) hord P N rfl hP hPN
  have hCH : C.toNat ≤ Hspan := le_trans (parsed_le hpar) hNH
  have hAlloc : CalleeCost σ guestCtx (nm "alloc") 2 :=
    calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (f := nm "alloc") (B := 2) rfl
  refine Band.costP_decCallT hAlloc ?_
  intro u _ hu va st2
  subst hu
  refine Inv.costP_dec fun u1 _ hu1 vi hvi _ => ?_
  subst hu1; rw [ev_cw] at hvi; cases hvi
  refine Inv.costP_dec fun u2 _ hu2 vo hvo _ => ?_
  subst hu2; rw [ev_cw] at hvo; cases hvo
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
  have hKeepC : keepsB (nm "count") lsLB = true := by decide_cbv
  have hStepI : stepsB (nm "i") true lsLB = true := by decide_cbv
  let I : PanSemStateFiniteExact 64 σ → Prop := fun t =>
    t.locals.lookup (nm "count") = some (.val (.word C)) ∧
    ∃ iv : BitVec 64, t.locals.lookup (nm "i") = some (.val (.word iv)) ∧ iv.toNat ≤ C.toNat
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun t => C.toNat - (wl t (nm "i")).toNat
  refine Inv.CostP.pre (Inv.costP_while (I := I) μ Hspan (fun _ h => h) (fun _ => rfl)
    (Inv.costP_of_cost lsLB_cost_fast) ?_ ?_ ?_) ?_
  · intro t _ ⟨⟨hcC, iv, hi, hiv⟩, hcond⟩ _ hcomp
    obtain ⟨w, hw, hw0⟩ := hcond
    obtain ⟨a, b, ha, hb', hab⟩ := cmp_true hw hw0
    change ev t (lv (nm "i")) = _ at ha; change ev t (lv (nm "count")) = _ at hb'
    rw [ev_lw hi] at ha; cases ha
    rw [ev_lw hcC] at hb'; cases hb'
    have hlt : iv.toNat < C.toNat := by
      simp only [wordCmpHOL, decide_eq_true_eq, BitVec.lt_def] at hab; exact hab
    have hc' := keepsB_sound (σ := σ) (nm "count") lsLB hKeepC t (by rcases hcomp with h | h <;> simp [LoopExit, h])
    have hi' := stepsB_sound (σ := σ) (nm "i") true lsLB hStepI t iv hi hcomp
    simp only [stepFun, if_true] at hi'
    have hinc : (iv + BitVec.ofNat 64 1).toNat = iv.toNat + 1 := by
      rw [BitVec.toNat_add, BitVec.toNat_ofNat]; have := C.isLt; omega
    exact ⟨hc'.trans hcC, iv + BitVec.ofNat 64 1, hi', by omega⟩
  · intro t _ ⟨_, _, _, _⟩ _; unfold μ; omega
  · intro k t _ ⟨⟨hcC, iv, hi, hiv⟩, hcond, hk⟩ _ hcomp
    obtain ⟨w, hw, hw0⟩ := hcond
    obtain ⟨a, b, ha, hb', hab⟩ := cmp_true hw hw0
    change ev t (lv (nm "i")) = _ at ha; change ev t (lv (nm "count")) = _ at hb'
    rw [ev_lw hi] at ha; cases ha
    rw [ev_lw hcC] at hb'; cases hb'
    have hlt : iv.toNat < C.toNat := by
      simp only [wordCmpHOL, decide_eq_true_eq, BitVec.lt_def] at hab; exact hab
    have hi' := stepsB_sound (σ := σ) (nm "i") true lsLB hStepI t iv hi hcomp
    simp only [stepFun, if_true] at hi'
    have hinc : (iv + 1).toNat = iv.toNat + 1 := by
      rw [BitVec.toNat_add]; simp; have := C.isLt; omega
    unfold μ at hk ⊢; rw [wl_of hi] at hk; rw [wl_of hi', hinc]; omega
  · rintro w _ rfl
    refine ⟨by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _,
      BitVec.ofNat 64 0, by rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _, Nat.zero_le _⟩

/-! ## 4. `decode_account_from_leaf` under `DaPreFast` (`bDecAcctFast ≈ 38.0B`) -/

def DaPreFast (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  ∃ P N A : BitVec 64, vs = [.val (.word P), .val (.word N), .val (.word A)] ∧
    ∃ q : Ptrs, ptrsOf s = some q ∧ q.Ordered ∧
      (N = 0 ∨ (heapBase ≤ P.toNat ∧ P.toNat + N.toNat ≤ q.hp))

abbrev bMz32 : Nat := Copy.Tiny.tinyCopy 32

abbrev bDecAcctFast : Nat :=
  (1 + bRdfFast + 1) + (1 + (1 + bLsFast + (1 + (1 + bRiFast + (1 + bRiFast + (1 + bRiFast + (1 + bRiFast +
    (1 + (1 + ((8 + 1) * (0 + 1) + (0 + (1 + ((1 + bMz32 + 0) + (0 + ((32 + 1) * (0 + 1) + 2)))))))))))))))

private theorem costP_call_ret_handler {P : State σ → Prop} {rx hid hv : MlS} {hp : ProgHOL 64}
    {f : MlS} {args : List (ExpHOL 64)}
    {Pre : List (ValueHOL 64) → State σ → Prop} {Bf Bh : Nat}
    (hf : Inv.CalleeCostP σ guestCtx f Pre Bf)
    (hpre : ∀ s, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs →
      ∀ callee, Pre vs (callEntryStateHOLFinite s callee))
    (hh : Cost σ guestCtx hp Bh) :
    Inv.CostP σ guestCtx P (.call (some (some (.local, rx), some (hid, hv, hp))) f args) (1 + Bf + Bh) := by
  intro s hs hpP
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.call (some (some (.local, rx), some (hid, hv, hp))) f args)]
  dsimp only
  split
  · intro _; dsimp only; omega
  · rename_i values hvals
    rw [hs.1]
    split
    · intro _; dsimp only; omega
    · rename_i body callee rs hlook
      split
      · intro h; exact absurd rfl h.1
      · rename_i hclock
        have hb : ∀ r st, evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body = (r, st) →
            Good r → s.clock ≤ st.clock + 1 + Bf ∧ InCtx st guestCtx := by
          intro r st heq hr
          have h1 := hf values body callee rs hlook (callEntryStateHOLFinite s callee)
            hs ⟨rfl, hpre s hs hpP values hvals callee⟩ (by rw [heq]; exact hr)
          have h2 := inCtx_eval (X := guestCtx) (s := callEntryStateHOLFinite s callee) hs body
          rw [heq] at h1 h2
          simp only [callEntryStateHOLFinite] at h1
          exact ⟨by omega, h2⟩
        cases hres : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
        | mk r st =>
          cases r with
          | none => intro hg; exact absurd rfl hg.2
          | some res =>
            cases res with
            | returned v =>
              intro _
              obtain ⟨h1, _⟩ := hb _ _ hres (by simp [Good])
              dsimp only
              split <;> simp [setKvarHOLFinite, setVarHOLFinite] <;> (try split <;> simp) <;> omega
            | exception eid v =>
              obtain ⟨h1, hctx⟩ := hb _ _ hres (by simp [Good])
              dsimp only
              split
              · split
                · split
                  · intro hg
                    have h2 := (hh (setVarHOLFinite hv v { st with locals := s.locals })
                      ⟨hctx.1, hctx.2⟩ hg).1
                    simp only [setVarHOLFinite] at h2 ⊢
                    omega
                  · intro hg; exact absurd rfl hg.2
                · intro _; simp [emptyLocalsHOLFinite]; omega
              · intro _; simp [emptyLocalsHOLFinite]; omega
            | finalFfi _ =>
              intro _
              obtain ⟨h1, _⟩ := hb _ _ hres (by simp [Good])
              simp [emptyLocalsHOLFinite]; omega
            | timeOut => intro hg; exact absurd rfl hg.1
            | «break» | «continue» | error => intro hg; exact absurd rfl hg.2

private theorem loop_rfield_cost' {f : MlS} {cap : Nat} {body : ProgHOL 64}
    (hcap : cap < 2 ^ 64) (hb : Cost σ guestCtx body 0)
    (hkeep : keepsB f body = true) (hstep : stepsB (nm "i") true body = true)
    {vs : List (ValueHOL 64)} {N : BitVec 64} (hN : vs[2]? = some (.val (.word N))) (hNle : N.toNat ≤ cap) :
    Inv.CostP σ guestCtx
      (fun s => s.locals.lookup f = some (.rStruct vs) ∧
        s.locals.lookup (nm "i") = some (.val (.word (BitVec.ofNat 64 0))))
      (.while (.cmp .lower (lv (nm "i")) (.rfield 2 (lv f))) body)
      ((cap + 1) * (0 + 1)) := by
  let I : PanSemStateFiniteExact 64 σ → Prop := fun s =>
    s.locals.lookup f = some (.rStruct vs) ∧
    ∃ iv : BitVec 64, s.locals.lookup (nm "i") = some (.val (.word iv)) ∧ iv.toNat ≤ N.toNat
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun s => N.toNat - (wl s (nm "i")).toNat
  refine Inv.CostP.pre (Inv.costP_while (I := I) μ cap (fun _ h => h) (fun _ => rfl)
    (Inv.costP_of_cost hb) ?_ ?_ ?_) ?_
  · intro s _ ⟨⟨hf, iv, hi, hiv⟩, hc⟩ _ hcomp
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨a, b, ha, hb', hab⟩ := cmp_true hw hw0
    rw [ev_lw hi] at ha; cases ha
    rw [ev_rfield (by rw [ev_lv]; exact hf), hN] at hb'; cases hb'
    have hlt : iv.toNat < N.toNat := by
      simp only [wordCmpHOL, decide_eq_true_eq, BitVec.lt_def] at hab; exact hab
    have hf' := keepsB_sound (σ := σ) f body hkeep s (by rcases hcomp with h | h <;> simp [LoopExit, h])
    have hi' := stepsB_sound (σ := σ) (nm "i") true body hstep s iv hi hcomp
    simp only [stepFun, if_true] at hi'
    have hinc : (iv + BitVec.ofNat 64 1).toNat = iv.toNat + 1 := by
      rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega
    exact ⟨hf'.trans hf, iv + BitVec.ofNat 64 1, hi', by omega⟩
  · intro s _ ⟨_, _, _, _⟩ _; unfold μ; omega
  · intro k s _ ⟨⟨hf, iv, hi, hiv⟩, hc, hk⟩ _ hcomp
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨a, b, ha, hb', hab⟩ := cmp_true hw hw0
    rw [ev_lw hi] at ha; cases ha
    rw [ev_rfield (by rw [ev_lv]; exact hf), hN] at hb'; cases hb'
    have hlt : iv.toNat < N.toNat := by
      simp only [wordCmpHOL, decide_eq_true_eq, BitVec.lt_def] at hab; exact hab
    have hi' := stepsB_sound (σ := σ) (nm "i") true body hstep s iv hi hcomp
    simp only [stepFun, if_true] at hi'
    have hinc : (iv + 1).toNat = iv.toNat + 1 := by rw [BitVec.toNat_add]; simp; omega
    unfold μ at hk ⊢; rw [wl_of hi] at hk; rw [wl_of hi', hinc]; omega
  · rintro s _ ⟨hf, hi⟩
    exact ⟨hf, BitVec.ofNat 64 0, hi, Nat.zero_le _⟩

/-- One `var fk = rlp_item(arr[k].ptr, arr[k].len); K` step carrying `Tk` + `SIn` for `arr`. -/
private theorem dec_item_step {ps : Ptrs} {Ms : MemSafe.Mem} {Ar : BitVec 64} {lo hi : Nat}
    (k : Nat) (hk : k < 4) (fk : MlS) (hfk : fk ≠ nm "arr")
    (hSI : SIn Ms Ar 4 lo hi) (hAr1 : heapBase ≤ Ar.toNat) (hAr2 : Ar.toNat + 64 ≤ ps.hp)
    (hpsh : ps.hp ≤ heapEnd) (hhiH : hi - lo ≤ Hspan)
    {P0 : State σ → Prop} {K : ProgHOL 64} {Bk : Nat}
    (hP0 : ∀ s, P0 s → Tk ps Ms s ∧ s.locals.lookup (nm "arr") = some (.val (.word Ar)))
    (hK : ∀ s, P0 s → ∀ v st, Tk ps Ms st → shapeEqHOL (shapeOfHOLExact v) (ShapeHOL.comb [.one, .one, .one, .one]) = true →
      Inv.CostP σ guestCtx (fun t => t = setVarHOLFinite fk v { st with locals := s.locals }) K Bk) :
    Inv.CostP σ guestCtx P0
      (.decCall fk (.comb [.one, .one, .one, .one]) (nm "rlp_item")
        [.load .one (.op .add [lv (nm "arr"), .panop .mul [cw k, cw 16]]),
         .load .one (.op .add [lv (nm "arr"), .panop .mul [cw k, cw 16], cw 8])] K)
      (1 + bRiFast + Bk) := by
  have hE : heapEnd < 2 ^ 62 := by decide
  refine Band.costP_decCall ri_callee_hspan ?_ (freshFoot_rlp_item' guestCtx_code) ?_
  · intro s _ hp0 vs hvs _
    obtain ⟨hTs, harr⟩ := hP0 s hp0
    obtain ⟨x1, r1, rfl, hx1, hr1⟩ := evs_cons_inv hvs
    obtain ⟨x2, r2, rfl, hx2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    have e1 := ev_ldArr harr k (by omega) _ hx1
    have e2 := ev_ldArr8 harr k (by omega) _ hx2
    subst e1; subst e2
    have c2 : rd s.memory (Ar + BitVec.ofNat 64 (16 * k + 8)) =
        rd Ms (Ar + BitVec.ofNat 64 (16 * k + 8)) :=
      rd_tk hTs (by rw [MemSafe.Loc.toNat_off (by omega)]; omega)
        (by rw [MemSafe.Loc.toNat_off (by omega)]; omega)
    obtain ⟨hlo1, hhi1⟩ := hSI k hk
    exact ⟨_, _, rfl, by rw [c2]; omega⟩
  · intro s _ hp0 _ _ _ v st hR _ hsh
    obtain ⟨hTs, -⟩ := hP0 s hp0
    obtain ⟨q1, hq1, hord1, hmq1, hfq1⟩ := hTs
    obtain ⟨q', hq', hord', hm', hf', -⟩ :=
      hR _ rfl q1 ((Spec.Mpt.ptrsOf_frame rfl).trans hq1) hord1 trivial
    have hTs' : Tk ps Ms st := tk_callee hq1 hmq1 hfq1 hq' hord' hm' hf'
    exact hK s hp0 v st hTs' hsh

theorem decAcct_callee_hspan :
    Inv.CalleeCostP σ guestCtx (nm "decode_account_from_leaf") DaPreFast bDecAcctFast := by
  have cMptFail : CalleeCost σ guestCtx (nm "mpt_fail") 0 :=
    CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_mpt_fail)
      stateSound_empty
      (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 246) (by decide)) ⟨_, rfl⟩)
      (by decide_cbv)
  have hG : ∀ c k, Cost σ guestCtx (.ite c (callD (nm "mpt_fail") [cw k]) .skip) 1 := fun c k =>
    (cost_ite (cost_call (Bh := 0) cMptFail (by intro _ _ _ _ h; cases h)) cost_skip).mono (by omega)
  have hTail : Cost σ guestCtx Band3.daTail 2 := by
    unfold Band3.daTail
    exact (cost_seq (cost_ite (cost_store _ _) (cost_seq (hG _ _) (cost_store _ _)))
      (cost_seq (cost_ite (cost_store _ _) (cost_seq (hG _ _) (cost_store _ _))) (cost_return _))).mono (by omega)
  have cMz32 : Inv.CalleeCostP σ guestCtx (nm "memzero") (Copy.Tiny.ZeroPreM 32) bMz32 :=
    Copy.Tiny.memzero_tiny (by decide) guestCtx_code
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A0, B0, C0, rfl, -, -, -, hA0, hB0, -⟩ :=
    lookupCode_three Band3.code_da (by decide) (by decide) (by decide) hl
  intro s0 hs0 ⟨hloc, P, N, A, hvs, q, hq, hord, hPN⟩ hg
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  have hhp : q.hp ≤ heapEnd := hord.2.1
  have hE : heapEnd < 2 ^ 62 := by decide
  have hNH : N.toNat ≤ Hspan := by
    rcases hPN with rfl | ⟨h1, h2⟩
    · simp
    · unfold Hspan; omega
  have hp0 : s0.locals.lookup (nm "p") = some (.val (.word P)) := by rw [hloc]; exact hA0
  have hn0 : s0.locals.lookup (nm "n") = some (.val (.word N)) := by rw [hloc]; exact hB0
  suffices hC : Inv.CostP σ guestCtx (fun t => t = s0) Band3.daBody bDecAcctFast from hC s0 hs0 rfl hg
  unfold Band3.daBody bDecAcctFast
  refine Inv.costP_dec fun s1 _ hs1 vit hvit _ => ?_
  rcases hs1.symm with rfl
  obtain ⟨vs_it, rfl, hvs_it⟩ := ev_rstruct_inv hvit
  refine Inv.costP_dec fun s2 _ hs2 ve hve _ => ?_
  rcases hs2.symm with rfl
  rw [ev_cw] at hve; cases hve
  set u0 := setVarHOLFinite (nm "e") (.val (.word (BitVec.ofNat 64 0)))
    (setVarHOLFinite (nm "it") (.rStruct vs_it) s0) with hu0
  have hit0 : u0.locals.lookup (nm "it") = some (.rStruct vs_it) := by
    rw [hu0, lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
  have hsh_it : shapeOfHOLExact (.rStruct vs_it) = .comb [.one, .one, .one, .one] := by
    simp only [evs, evalListHOLExact] at hvs_it
    simp only [ev_cw] at hvs_it
    cases hvs_it; simp [shapeOf_rStruct, shapeOf_val]
  have hp_u0 : u0.locals.lookup (nm "p") = some (.val (.word P)) := by
    rw [hu0, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hp0
  have hn_u0 : u0.locals.lookup (nm "n") = some (.val (.word N)) := by
    rw [hu0, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hn0
  have hq_u0 : ptrsOf u0 = some q := (Spec.Mpt.ptrsOf_frame rfl).trans hq
  -- Step 1: `rlp_decode_fully(p, n)`
  let J1 : State σ → Prop := fun t => ∃ q1 : Ptrs, ptrsOf t = some q1 ∧ q1.Ordered ∧ q.Mono q1 ∧
    N ≠ 0 ∧ ∃ i0 i1 i2 i3 : BitVec 64, t.locals.lookup (nm "it") = some (wv [i0, i1, i2, i3]) ∧
      P.toNat ≤ i1.toNat ∧ i1.toNat + i2.toNat ≤ P.toNat + N.toNat
  refine Inv.costP_seq (R := J1) ?_ ?_ ?_
  · refine costP_call_ret_handler rdf_callee_hspan ?_
      ((cost_call (Bh := 0) cMptFail (by intro _ _ _ _ h'; cases h')).mono (by omega))
    rintro t _ rfl vs' hvs' _
    rw [evs_cons (ev_lw hp_u0) (evs_cons (ev_lw hn_u0) evs_nil)] at hvs'; cases hvs'
    exact ⟨P, N, rfl, hNH⟩
  · refine hoare_callH ((freshFoot_rlp_decode_fully' guestCtx_code).and (rdf_nz guestCtx_code)) ?_ ?_
    · rintro t _ rfl vs' hvs' cal' v' st ⟨hR1, hR2⟩ _
      refine ⟨fun h => absurd h (by simp), fun k x hkx hval => ?_⟩
      simp only [Option.some.injEq, Prod.mk.injEq] at hkx; obtain ⟨rfl, rfl⟩ := hkx
      rw [evs_cons (ev_lw hp_u0) (evs_cons (ev_lw hn_u0) evs_nil)] at hvs'; cases hvs'
      obtain ⟨q1, hq1, hord1, hm1, hf1, hQ⟩ := hR1 _ rfl q hq_u0 hord trivial
      have hN0 := hR2 _ rfl P N rfl
      have hPN' := hPN.resolve_left hN0
      have hsh := shape_valid hit0 hval
      rw [hsh_it] at hsh
      obtain ⟨ws, hwl, rfl⟩ := eq_wv_of_shapeEq' (k := 4) hsh
      match ws, hwl with
      | [i0, i1, i2, i3], _ =>
        obtain ⟨P', L', hvs'', hRi⟩ := hQ
        simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs''
        obtain ⟨rfl, rfl⟩ := hvs''
        have := hRi i0 i1 i2 i3 rfl
        have hPNlt : P.toNat + N.toNat < 2 ^ 64 := by omega
        exact fun _ => ⟨q1, (Spec.Mpt.ptrsOf_frame rfl).trans hq1, hord1, hm1, hN0,
          i0, i1, i2, i3, lk_set_self _ _ _, (this.2 hPNlt).1, (this.2 hPNlt).2⟩
    · intro t _ _ _ _ _ _ _ _ _
      exact MemSafe.Loc.failK guestCtx_code
  -- Tag guard
  refine Inv.costP_seq (R := J1) (Inv.costP_of_cost (hG _ _))
    (hoare_post (hoare_guard (funRet_mpt_fail guestCtx_code)) fun _ _ _ _ ⟨_, h, _⟩ _ => h) ?_
  -- Step 2: `sl = rlp_list_to_slices(it.1, it.2)`
  refine Band.costP_decCall ls_callee_hspan ?_ (freshFoot_rlp_list_to_slices guestCtx_code) ?_
  · intro t _ ⟨q1, hq1, hord1, hmq1, hN0, i0, i1, i2, i3, hit, hi1, hi2⟩ vs' hvs' _
    obtain ⟨x1, r1, rfl, hx1, hr1⟩ := evs_cons_inv hvs'
    obtain ⟨x2, r2, rfl, hx2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    rw [ev_rfield_w hit rfl] at hx1; cases hx1
    rw [ev_rfield_w hit rfl] at hx2; cases hx2
    have hPN' := hPN.resolve_left hN0
    exact ⟨i1, i2, rfl, q1, (Spec.Mpt.ptrsOf_frame rfl).trans hq1, hord1, by omega, by have := hmq1.1; omega⟩
  intro t _ ⟨q1, hq1, hord1, hmq1, hN0, i0, i1, i2, i3, hit, hi1, hi2⟩ vs' hvs' cal' vsl st hR _ hsh_sl
  obtain ⟨x1, r1, rfl, hx1, hr1⟩ := evs_cons_inv hvs'
  obtain ⟨x2, r2, rfl, hx2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2; cases hr2
  rw [ev_rfield_w hit rfl] at hx1; cases hx1
  rw [ev_rfield_w hit rfl] at hx2; cases hx2
  have hPN' := hPN.resolve_left hN0
  obtain ⟨ps, hps, hordps, hmps, hfs, hSl⟩ := hR _ rfl q1 ((Spec.Mpt.ptrsOf_frame rfl).trans hq1) hord1
    ⟨i1, i2, rfl, by omega, q1, (Spec.Mpt.ptrsOf_frame rfl).trans hq1, by have := hmq1.1; omega⟩
  obtain ⟨ws_sl, hwl_sl, rfl⟩ := eq_wv_of_shapeEq' (k := 2) hsh_sl
  match ws_sl, hwl_sl with
  | [Ar, K], _ =>
  obtain ⟨hAr1, hAr2, hslen⟩ := hSl Ar K rfl
  have hSI := hslen i1 i2 rfl
  set u1 := setVarHOLFinite (nm "sl") (wv [Ar, K]) { st with locals := t.locals } with hu1
  have hsl1 : u1.locals.lookup (nm "sl") = some (wv [Ar, K]) := lk_set_self _ _ _
  have hTk1 : Tk ps st.memory u1 := ⟨ps, (Spec.Mpt.ptrsOf_frame rfl).trans hps, hordps, ⟨le_rfl, le_rfl, le_rfl⟩,
    fun _ h => absurd rfl h⟩
  -- Count == 4 guard
  refine Inv.costP_seq (R := fun u => Tk ps st.memory u ∧ u.locals.lookup (nm "sl") = some (wv [Ar, K]) ∧ K.toNat = 4)
    (Inv.costP_of_cost (hG _ _)) ?_ ?_
  · refine hoare_pre (P := fun u => Tk ps st.memory u ∧ u.locals.lookup (nm "sl") = some (wv [Ar, K])) ?_
      (fun u _ hu => by subst hu; exact ⟨hTk1, hsl1⟩)
    refine hoare_post (hoare_guard (funRet_mpt_fail guestCtx_code)) fun _ u _ _ ⟨_, ⟨hTku, hslu⟩, hc⟩ _ => ?_
    have hK4 : K = BitVec.ofNat 64 4 := notEq_else (ev_rfield_w hslu (i := 1) (w := K) rfl) hc
    exact ⟨hTku, hslu, by rw [hK4]; rfl⟩
  -- `var arr = sl.0`
  refine Inv.costP_dec fun u _ ⟨hTku, hslu, hK4⟩ va hva _ => ?_
  rw [ev_rfield_w hslu rfl] at hva; cases hva
  have hSI4 : SIn st.memory Ar 4 i1.toNat (i1.toNat + i2.toNat) := by rwa [hK4] at hSI
  have hAr_lo : heapBase ≤ Ar.toNat := by
    have := hord1.1; have := hAr1 (by omega); omega
  have hAr_hi : Ar.toNat + 64 ≤ ps.hp := by rw [hK4] at hAr2; omega
  have hpsh : ps.hp ≤ heapEnd := hordps.2.1
  have hhiH : i1.toNat + i2.toNat - i1.toNat ≤ Hspan := by omega
  -- 4 × `rlp_item`
  refine dec_item_step 0 (by decide) (nm "f0") (by decide) hSI4 hAr_lo hAr_hi hpsh hhiH
    (fun w hw => by subst hw; exact ⟨hTku, lk_set_self _ _ _⟩)
    fun w0 hw0 v0 st0 hTs0 hsh0 => ?_
  rcases hw0.symm with rfl
  obtain ⟨ws0, hws0, rfl⟩ := eq_wv_of_shapeEq' (k := 4) hsh0
  match ws0, hws0 with
  | [a0, b0, c0, d0], _ =>
  refine dec_item_step 1 (by decide) (nm "f1") (by decide) hSI4 hAr_lo hAr_hi hpsh hhiH
    (fun w hw => by subst hw; exact ⟨hTs0, by rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _⟩)
    fun w1 hw1 v1 st1 hTs1 hsh1 => ?_
  rcases hw1.symm with rfl
  obtain ⟨ws1, hws1, rfl⟩ := eq_wv_of_shapeEq' (k := 4) hsh1
  match ws1, hws1 with
  | [a1, b1, c1, d1], _ =>
  refine dec_item_step 2 (by decide) (nm "f2") (by decide) hSI4 hAr_lo hAr_hi hpsh hhiH
    (fun w hw => by subst hw; exact ⟨hTs1, by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _⟩)
    fun w2 hw2 v2 st2 hTs2 _ => ?_
  rcases hw2.symm with rfl
  refine dec_item_step 3 (by decide) (nm "f3") (by decide) hSI4 hAr_lo hAr_hi hpsh hhiH
    (fun w hw => by subst hw; exact ⟨hTs2, by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _⟩)
    fun w3 hw3 v3 st3 _ _ => ?_
  rcases hw3.symm with rfl
  let sf := setVarHOLFinite (nm "f3") v3 { st3 with locals := (setVarHOLFinite (nm "f2") v2
    { st2 with locals := (setVarHOLFinite (nm "f1") (wv [a1, b1, c1, d1])
      { st1 with locals := (setVarHOLFinite (nm "f0") (wv [a0, b0, c0, d0])
        { st0 with locals := (setVarHOLFinite (nm "arr") (.val (.word Ar)) u).locals }).locals }).locals }).locals }
  have hf0 : sf.locals.lookup (nm "f0") = some (wv [a0, b0, c0, d0]) := by
    simp only [sf]; rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]
    exact lk_set_self _ _ _
  have hf1 : sf.locals.lookup (nm "f1") = some (wv [a1, b1, c1, d1]) := by
    simp only [sf]; rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
  let HasF : PanSemStateFiniteExact 64 σ → Prop := fun x =>
    x.locals.lookup (nm "f0") = some (wv [a0, b0, c0, d0]) ∧
    x.locals.lookup (nm "f1") = some (wv [a1, b1, c1, d1])
  refine Inv.CostP.pre (P := HasF) ?_ (fun x _ hx => by subst hx; exact ⟨hf0, hf1⟩)
  unfold Band3.daAfterF
  refine Inv.costP_seq (R := HasF) (Inv.costP_of_cost (hG _ _))
    (hoare_post (hoare_guard (funRet_mpt_fail guestCtx_code)) fun _ _ _ _ ⟨_, h, _⟩ _ => h) ?_
  refine Inv.costP_seq (R := fun x => HasF x ∧ c0.toNat ≤ 8) (Inv.costP_of_cost (hG _ _)) ?_ ?_
  · refine hoare_post (hoare_guard (funRet_mpt_fail guestCtx_code)) fun _ x _ _ ⟨_, hF, hc0⟩ _ => ?_
    obtain ⟨x1, y1, hx1, hy1, hxy1⟩ := cmp_false hc0
    rw [ev_cw] at hx1; cases hx1
    rw [ev_rfield (by rw [ev_lv]; exact hF.1)] at hy1
    simp only [List.map, List.getElem?_cons_succ, List.getElem?_cons_zero] at hy1; cases hy1
    have hle : c0.toNat ≤ (BitVec.ofNat 64 8).toNat := by
      simp only [wordCmpHOL, decide_eq_false_iff_not, BitVec.lt_def] at hxy1; omega
    exact ⟨hF, by simpa using hle⟩
  refine Inv.costP_dec fun x _ ⟨hF, hc0⟩ _ _ _ => ?_
  refine Inv.costP_dec fun x1 _ hx1 vi hvi _ => ?_
  subst hx1; rw [ev_cw] at hvi; cases hvi
  have hB1 : Cost σ guestCtx Band3.daLoop1Body 0 := by
    unfold Band3.daLoop1Body; exact (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)).mono (by omega)
  have hKeepF1_L1 : keepsB (nm "f1") (.while Band3.daLoop1Cond Band3.daLoop1Body) = true := by decide_cbv
  refine Inv.costP_seq (R := fun x => x.locals.lookup (nm "f1") = some (wv [a1, b1, c1, d1])) ?_ ?_ ?_
  · refine Inv.CostP.pre (loop_rfield_cost' (f := nm "f0") (cap := 8) (by decide) hB1 (by decide_cbv) (by decide_cbv)
      (vs := [.val (.word a0), .val (.word b0), .val (.word c0), .val (.word d0)]) (N := c0) rfl hc0) ?_
    rintro x _ rfl
    exact ⟨by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hF.1, lk_set_self _ _ _⟩
  · intro x _ hx _ hn
    subst hx
    rw [keepsB_sound (σ := σ) (nm "f1") _ hKeepF1_L1 _ (Or.inl hn)]
    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hF.2
  refine Inv.costP_seq (R := fun x => x.locals.lookup (nm "f1") = some (wv [a1, b1, c1, d1]))
    (Inv.costP_of_cost (cost_store _ _))
    (hoare_store fun _ _ h _ _ _ _ _ _ _ => h) ?_
  refine Inv.costP_seq (R := fun x => x.locals.lookup (nm "f1") = some (wv [a1, b1, c1, d1]) ∧ c1.toNat ≤ 32)
    (Inv.costP_of_cost (hG _ _)) ?_ ?_
  · refine hoare_post (hoare_guard (funRet_mpt_fail guestCtx_code)) fun _ x _ _ ⟨_, hf1u, hc1⟩ _ => ?_
    obtain ⟨x1, y1, hx1, hy1, hxy1⟩ := cmp_false hc1
    rw [ev_cw] at hx1; cases hx1
    rw [ev_rfield (by rw [ev_lv]; exact hf1u)] at hy1
    simp only [List.map, List.getElem?_cons_succ, List.getElem?_cons_zero] at hy1; cases hy1
    have hle : c1.toNat ≤ (BitVec.ofNat 64 32).toNat := by
      simp only [wordCmpHOL, decide_eq_false_iff_not, BitVec.lt_def] at hxy1; omega
    exact ⟨hf1u, by simpa using hle⟩
  refine Inv.costP_seq (R := fun x => x.locals.lookup (nm "f1") = some (wv [a1, b1, c1, d1]) ∧ c1.toNat ≤ 32)
    ?_ (hoare_callD (funSpec_true _) fun _ _ h _ _ _ _ _ _ _ _ => h) ?_
  · refine Inv.costP_callD cMz32 fun x _ _ vs' hvs' _ => ?_
    obtain ⟨_, r1, rfl, -, hr1⟩ := evs_cons_inv hvs'
    obtain ⟨_, r2, rfl, h2, -⟩ := evs_cons_inv hr1
    rw [ev_cw] at h2; cases h2
    exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩
  refine Inv.costP_seq (R := fun x => x.locals.lookup (nm "f1") = some (wv [a1, b1, c1, d1]) ∧
      x.locals.lookup (nm "i") = some (.val (.word (BitVec.ofNat 64 0))) ∧ c1.toNat ≤ 32)
    (Inv.costP_of_cost (cost_assign _ _ _)) ?_ ?_
  · refine hoare_assign fun _ _ ⟨hf1u, hc1⟩ v hv _ _ => ?_
    rw [ev_cw] at hv; cases hv
    exact ⟨by rw [lk_set_ne _ _ (by decide)]; exact hf1u, lk_set_self _ _ _, hc1⟩
  have hB2 : Cost σ guestCtx Band3.daLoop2Body 0 := by
    unfold Band3.daLoop2Body
    exact (cost_dec (cost_dec (cost_seq (cost_store _ _) (cost_assign _ _ _)))).mono (by omega)
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost hTail)
  intro x hx ⟨hf1u, hiu, hc1⟩
  exact loop_rfield_cost' (f := nm "f1") (cap := 32) (by decide) hB2 (by decide_cbv) (by decide_cbv)
    (vs := [.val (.word a1), .val (.word b1), .val (.word c1), .val (.word d1)]) (N := c1) rfl hc1 x hx ⟨hf1u, hiu⟩

#eval ("bRiFast", bRiFast)
#eval ("bRdfFast", bRdfFast)
#eval ("bLsFast", bLsFast)
#eval ("bDecAcctFast", bDecAcctFast)

end InitECandidate.Solver.Rlp.DecFastG

#print axioms InitECandidate.Solver.Rlp.DecFastG.ri_callee_hspan
#print axioms InitECandidate.Solver.Rlp.DecFastG.rdf_callee_hspan
#print axioms InitECandidate.Solver.Rlp.DecFastG.ls_callee_hspan
#print axioms InitECandidate.Solver.Rlp.DecFastG.decAcct_callee_hspan
