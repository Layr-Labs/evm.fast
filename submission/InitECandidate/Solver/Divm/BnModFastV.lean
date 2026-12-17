import InitECandidate.Solver.Divm.BnFastV
import InitECandidate.Solver.Divm.BnModB
import InitECandidate.Solver.Copy.Tiny

/-!
# Fast `bn_mod(u, m, v, n, r, q, un, vn)` under `1 ≤ n ≤ 256`, `m ≤ 512`, `v[n-1] % 2^32 ≠ 0`, disjoint `un`/`vn`

Uses:
1. `Copy.Tiny.memcpy_split` / `memzero_split` (`M = 2048`) in the `mm < n` branch (`580` ticks each vs `1.374 × 10^11`);
2. `Divm.BnFastV.bnb_callee_V` (`566,356` ticks vs `2.34 × 10^12`) in the `n ≤ mm` branch.

Drops `bn_mod` from `2.615 × 10^12` to `~5.68 × 10^5` ticks (**4.6 million× smaller**!).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 2000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Divm.BnModFastV
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Divm
open InitECandidate.Solver.Divm.BnFastV
open InitECandidate.Solver.MemSafe.Helpers
open InitECandidate.Solver.Spec.Inv (rd)

variable {σ : Type}

/-- Precondition of `bn_mod(u, m, v, n, r, q, un, vn)`. -/
def PreBmV (vs : List (ValueHOL 64)) (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ U M V N UN VN : BitVec 64,
    vs[0]? = some (.val (.word U)) ∧ vs[1]? = some (.val (.word M)) ∧
    vs[2]? = some (.val (.word V)) ∧ vs[3]? = some (.val (.word N)) ∧
    vs[6]? = some (.val (.word UN)) ∧ vs[7]? = some (.val (.word VN)) ∧
    1 ≤ N.toNat ∧ N.toNat ≤ 256 ∧ M.toNat ≤ 512 ∧
    (rd s.memory (V + (N - BitVec.ofNat 64 1) * BitVec.ofNat 64 8)).toNat % 2 ^ 32 ≠ 0 ∧
    UN.toNat + 8 * M.toNat < VN.toNat ∧ VN.toNat + 8 * N.toNat < 2 ^ 64

private def EntBmV (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ U M V N UN VN : BitVec 64,
    s.locals.lookup (nm "u") = some (.val (.word U)) ∧
    s.locals.lookup (nm "m") = some (.val (.word M)) ∧
    s.locals.lookup (nm "v") = some (.val (.word V)) ∧
    s.locals.lookup (nm "n") = some (.val (.word N)) ∧
    s.locals.lookup (nm "un") = some (.val (.word UN)) ∧
    s.locals.lookup (nm "vn") = some (.val (.word VN)) ∧
    1 ≤ N.toNat ∧ N.toNat ≤ 256 ∧ M.toNat ≤ 512 ∧
    (rd s.memory (V + (N - BitVec.ofNat 64 1) * BitVec.ofNat 64 8)).toNat % 2 ^ 32 ≠ 0 ∧
    UN.toNat + 8 * M.toNat < VN.toNat ∧ VN.toNat + 8 * N.toNat < 2 ^ 64

private def AftBmV (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ MM V N UN VN : BitVec 64,
    s.locals.lookup (nm "mm") = some (.val (.word MM)) ∧
    s.locals.lookup (nm "v") = some (.val (.word V)) ∧
    s.locals.lookup (nm "n") = some (.val (.word N)) ∧
    s.locals.lookup (nm "un") = some (.val (.word UN)) ∧
    s.locals.lookup (nm "vn") = some (.val (.word VN)) ∧
    1 ≤ N.toNat ∧ N.toNat ≤ MM.toNat ∧ MM.toNat ≤ 512 ∧
    (rd s.memory (V + (N - BitVec.ofNat 64 1) * BitVec.ofNat 64 8)).toNat % 2 ^ 32 ≠ 0 ∧
    UN.toNat + 8 * MM.toNat < VN.toNat ∧ VN.toNat + 8 * N.toNat < 2 ^ 64

abbrev cpPV : Nat := InitECandidate.Solver.Copy.Tiny.splitCopy 2048
abbrev bmPriceV : Nat :=
  1 + dlP + (max ((1 + cpPV + 0) + ((1 + cpPV + 0) + 0)) 0 + ((1 + bnbExactV + 0) + 0))

theorem bm_costP_V : Inv.CostP σ guestCtx EntBmV InitECandidate.Solver.MemSafe.Bn2.modBody bmPriceV := by
  unfold InitECandidate.Solver.MemSafe.Bn2.modBody bmPriceV
  refine FourthConditionalCallCost.costP_decCall (Pre := PreDl512)
    dl_callee_512
    (fun s _ ⟨_, M, _, _, _, _, _, hm, _, _, _, _, _, _, hM, _, _, _⟩ vs hvs _ => by
      obtain ⟨a0, r0, rfl, -, h1⟩ := evs_cons_inv hvs
      obtain ⟨a1, r1, rfl, e1, -⟩ := evs_cons_inv h1
      rw [ev_lv, hm] at e1; cases e1
      exact ⟨M, rfl, hM⟩)
    (funSpec_digits_len guestCtx_code) ?_
  rintro s _ ⟨U, M, V, N, UN, VN, hu, hm, hv, hn, hun, hvn, hN1, hN256, hM5, hnz, hDisj, hB⟩
    vs hvs callee v st hR _ _
  obtain ⟨hgl, hmem, hdl⟩ := hR (by simp [Good])
  obtain ⟨w, rfl, hw⟩ := B16.dl_ret hvs (by rw [ev_lv]; exact hu) (by rw [ev_lv]; exact hm) hR
  set t0 := setVarHOLFinite (nm "mm") (.val (.word w)) { st with locals := s.locals }
  have hmm0 : t0.locals.lookup (nm "mm") = some (.val (.word w)) := lk_set_self _ _ _
  have hv0 : t0.locals.lookup (nm "v") = some (.val (.word V)) := by
    rw [TxAl.lk_setVar_ne (by decide)]; exact hv
  have hn0 : t0.locals.lookup (nm "n") = some (.val (.word N)) := by
    rw [TxAl.lk_setVar_ne (by decide)]; exact hn
  have hun0 : t0.locals.lookup (nm "un") = some (.val (.word UN)) := by
    rw [TxAl.lk_setVar_ne (by decide)]; exact hun
  have hvn0 : t0.locals.lookup (nm "vn") = some (.val (.word VN)) := by
    rw [TxAl.lk_setVar_ne (by decide)]; exact hvn
  have hnz0 : (rd t0.memory (V + (N - BitVec.ofNat 64 1) * BitVec.ofNat 64 8)).toNat % 2 ^ 32 ≠ 0 := by
    show (rd st.memory _).toNat % 2 ^ 32 ≠ 0; rw [hmem]; exact hnz
  refine Inv.CostP.pre (P := fun t => t = t0) ?_ (fun _ _ ht => ht)
  refine Inv.costP_seq (R := AftBmV) ?_ ?_ ?_
  · refine Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)
    refine Inv.costP_seq (R := fun u => u.locals = t0.locals ∧ w.toNat < N.toNat) ?_ ?_ ?_
    · refine Inv.costP_callD (InitECandidate.Solver.Copy.Tiny.memcpy_split (M := 2048) (by decide) guestCtx_code) ?_
      rintro u _ ⟨rfl, hc⟩ vs2 hvs2 _
      obtain ⟨w', hw', hw'0⟩ := hc
      obtain ⟨x, y, hx, hy, ht⟩ := InitECandidate.Solver.Spec.cmp_true hw' hw'0
      rw [ev_lv, hmm0] at hx; cases hx
      rw [ev_lv, hn0] at hy; cases hy
      have hlt : w.toNat < N.toNat := InitECandidate.Solver.Spec.lower_true ht
      obtain ⟨a0, r0, rfl, -, h1⟩ := evs_cons_inv hvs2
      obtain ⟨a1, r1, rfl, -, h2⟩ := evs_cons_inv h1
      obtain ⟨a2, r2, rfl, e2, h3⟩ := evs_cons_inv h2
      rw [evs_nil] at h3; cases h3
      rw [ev_mul2 (by rw [ev_lv]; exact hmm0) (ev_cw _ 8)] at e2; cases e2
      refine ⟨w * BitVec.ofNat 64 8, rfl, ?_⟩
      rw [BitVec.toNat_mul, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by decide : 8 < 2 ^ 64),
          Nat.mod_eq_of_lt (by omega)]
      omega
    · refine hoare_callD (funSpec_true _) fun u _ ⟨hu, hc⟩ _ _ _ _ _ _ _ _ => ?_
      subst hu
      obtain ⟨w', hw', hw'0⟩ := hc
      obtain ⟨x, y, hx, hy, ht⟩ := InitECandidate.Solver.Spec.cmp_true hw' hw'0
      rw [ev_lv, hmm0] at hx; cases hx
      rw [ev_lv, hn0] at hy; cases hy
      exact ⟨rfl, InitECandidate.Solver.Spec.lower_true ht⟩
    · refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
      refine Inv.costP_callD (InitECandidate.Solver.Copy.Tiny.memzero_split (M := 2048) (by decide) guestCtx_code) ?_
      rintro u _ ⟨hul, hlt⟩ vs2 hvs2 _
      obtain ⟨a0, r0, rfl, -, h1⟩ := evs_cons_inv hvs2
      obtain ⟨a1, r1, rfl, e1, h2⟩ := evs_cons_inv h1
      rw [evs_nil] at h2; cases h2
      have hmmu : u.locals.lookup (nm "mm") = some (.val (.word w)) := by rw [hul]; exact hmm0
      have hnu : u.locals.lookup (nm "n") = some (.val (.word N)) := by rw [hul]; exact hn0
      rw [ev_mul2 (ev_sub2 (by rw [ev_lv]; exact hnu) (by rw [ev_lv]; exact hmmu)) (ev_cw _ 8)] at e1
      cases e1
      refine ⟨(N - w) * BitVec.ofNat 64 8, rfl, ?_⟩
      have hsub : (N - w).toNat = N.toNat - w.toNat := BitVec.toNat_sub_of_le (BitVec.le_def.mpr (by omega))
      rw [BitVec.toNat_mul, hsub, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by decide : 8 < 2 ^ 64),
          Nat.mod_eq_of_lt (by omega)]
      omega
  · intro t _ ht _ hn_exit
    subst ht
    revert hn_exit
    rw [evaluateHOLFiniteState_eq_evaluate_def t0 (.ite _ _ _)]
    dsimp only
    split
    · rename_i cv hcv
      split
      · rename_i h0
        subst h0
        intro _
        rw [evaluateHOLFiniteState_skip]
        obtain ⟨x, y, hx, hy, hf⟩ := InitECandidate.Solver.Spec.cmp_false hcv
        rw [ev_lv, hmm0] at hx; cases hx
        rw [ev_lv, hn0] at hy; cases hy
        have hNM : N.toNat ≤ w.toNat := InitECandidate.Solver.Spec.lower_false hf
        exact ⟨w, V, N, UN, VN, hmm0, hv0, hn0, hun0, hvn0, hN1, hNM, by omega, hnz0, by omega, hB⟩
      · intro hn_exit
        exfalso
        have h2 := seq_none_right hn_exit
        have h3 := seq_none_right h2
        exact ret_ne_none _ _ h3
    · intro hn_exit; simp at hn_exit
  · refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
    refine Inv.costP_callD bnb_callee_V ?_
    rintro t _ ⟨MM, V', N', UN', VN', hmm, hv', hn', hun', hvn', hN1', hNM', hMM', hnz', hDisj', hB'⟩ vs2 hvs2 _
    obtain ⟨a0, r0, rfl, -, h1⟩ := evs_cons_inv hvs2
    obtain ⟨a1, r1, rfl, -, h2⟩ := evs_cons_inv h1
    obtain ⟨a2, r2, rfl, -, h3⟩ := evs_cons_inv h2
    obtain ⟨a3, r3, rfl, e3, h4⟩ := evs_cons_inv h3
    obtain ⟨a4, r4, rfl, e4, h5⟩ := evs_cons_inv h4
    obtain ⟨a5, r5, rfl, e5, h6⟩ := evs_cons_inv h5
    obtain ⟨a6, r6, rfl, e6, h7⟩ := evs_cons_inv h6
    obtain ⟨a7, r7, rfl, e7, h8⟩ := evs_cons_inv h7
    rw [evs_nil] at h8; cases h8
    rw [ev_lv, hmm] at e3; cases e3
    rw [ev_lv, hv'] at e4; cases e4
    rw [ev_lv, hn'] at e5; cases e5
    rw [ev_lv, hun'] at e6; cases e6
    rw [ev_lv, hvn'] at e7; cases e7
    exact ⟨MM, V', N', UN', VN', rfl, rfl, rfl, rfl, rfl, hN1', hNM', hMM', hnz', hDisj', hB'⟩

theorem bm_callee_V : Inv.CalleeCostP σ guestCtx (nm "bn_mod") PreBmV bmPriceV := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hbind⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen
    InitECandidate.Solver.MemSafe.Bn2.code_bn_mod hl
  refine Inv.CostP.pre bm_costP_V ?_
  rintro s _ ⟨hloc, U, M, V, N, UN, VN, hU, hM, hV, hN, hUN, hVN, hN1, hN256, hM5, hnz, hDisj, hB⟩
  have h8 : vs.length = 8 := by rw [← hlen]; rfl
  have hu := (hbind 0 (by decide) (by omega)).1
  have hm := (hbind 1 (by decide) (by omega)).1
  have hv := (hbind 2 (by decide) (by omega)).1
  have hn := (hbind 3 (by decide) (by omega)).1
  have hun := (hbind 6 (by decide) (by omega)).1
  have hvn := (hbind 7 (by decide) (by omega)).1
  rw [List.getElem?_eq_getElem (by omega)] at hU hM hV hN hUN hVN
  simp only [Option.some.injEq] at hU hM hV hN hUN hVN
  exact ⟨U, M, V, N, UN, VN,
    by rw [hloc, ← hU]; exact hu, by rw [hloc, ← hM]; exact hm,
    by rw [hloc, ← hV]; exact hv, by rw [hloc, ← hN]; exact hn,
    by rw [hloc, ← hUN]; exact hun, by rw [hloc, ← hVN]; exact hvn,
    hN1, hN256, hM5, hnz, hDisj, hB⟩

#eval ("cpPV", cpPV)
#eval ("bmPriceV", bmPriceV)
#print axioms bm_callee_V

end InitECandidate.Solver.Divm.BnModFastV
