import InitECandidate.Solver.Vbal.Outer
import InitECandidate.Solver.Walk.H23A

/-!
# Stride-8 divided bounds for `validate_block_access_list_gas_limit`

Both the inner storage-read loop (`Vbal.Inner`) and the outer account loop (`Vbal.Outer`) advance their
mapped memory-domain pointer `B + J * 8` by 8 bytes per iteration, so dividing the offset measure by 8
cuts each loop's iteration count from `2 ^ 35 + 9` to `(2 ^ 35 + 8 + 7) / 8 + 1 = 2 ^ 32 + 2`, reducing
`validate_block_access_list_gas_limit` by `64×` (`1.460 × 10^{33}` → `2.282 × 10^{31}`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Vbal.Fast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Vbal

variable {σ : Type}

abbrev stride8Cap : Nat := (2 ^ 35 + 8 + 7) / 8

private theorem div8_drop {o : Nat} (ho : o < 2 ^ 35 + 8) :
    ((2 ^ 35 + 8) - (o + 8) + 7) / 8 < ((2 ^ 35 + 8) - o + 7) / 8 := by
  by_cases hle : o + 8 ≤ 2 ^ 35 + 8
  · have h1 : ((2 ^ 35 + 8) - (o + 8) + 7 + 8) / 8 = ((2 ^ 35 + 8) - (o + 8) + 7) / 8 + 1 :=
      Nat.add_div_right _ (by decide)
    have h2 : (2 ^ 35 + 8) - (o + 8) + 7 + 8 = (2 ^ 35 + 8) - o + 7 := by omega
    rw [← h2, h1]; omega
  · have h1 : ((2 ^ 35 + 8) - (o + 8) + 7) / 8 = 0 := by
      have h0 : (2 ^ 35 + 8) - (o + 8) = 0 := by omega
      rw [h0]
    have h2 : 1 ≤ ((2 ^ 35 + 8) - o + 7) / 8 := by
      rw [Nat.le_div_iff_mul_le (by decide)]; omega
    omega

abbrev ibPriceFast : Nat := 44023414834

private theorem ib_cost_fast : Cost σ guestCtx ibBody ibPriceFast :=
  InitECandidate.Solver.Walk.cost_guest_costAH23 (by decide_cbv)

theorem loop_costP_fast (M0 : BitVec 64 → HolWordLab 64) (SR : BitVec 64) (v : ValueHOL 64) :
    AcceptedLoopRules.CostP σ guestCtx (LI M0 SR v)
      (.while (.cmp .less (.var .local (nm "j")) (.var .local (nm "rcap"))) ibBody)
      ((stride8Cap + 1) * (ibPriceFast + 1)) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun t =>
    match M0 (SR + BitVec.ofNat 64 48) with
    | .word B => ((2 ^ 35 + 8) - ((B + jw t * BitVec.ofNat 64 8) - lo).toNat + 7) / 8
  have step : ∀ t : PanSemStateFiniteExact 64 σ, InCtx t guestCtx → LI M0 SR v t →
      CondTrue t (.cmp .less (.var .local (nm "j")) (.var .local (nm "rcap"))) →
      ((evaluateHOLFiniteState t ibBody).1 = none ∨
        (evaluateHOLFiniteState t ibBody).1 = some .continue) →
      ∃ J : BitVec 64, t.locals.lookup (nm "j") = some (.val (.word J)) ∧
        (evaluateHOLFiniteState t ibBody).2.locals.lookup (nm "j") = some (.val (.word (J + 1))) ∧
        (J + 1).toNat = J.toNat + 1 ∧ (J + 1).toNat < 2 ^ 63 ∧
        (evaluateHOLFiniteState t ibBody).2.memory = M0 := by
    intro t ht hI hc exit
    obtain ⟨RC, J, hRC, hJ, hlt, h63⟩ := guard_facts hI hc
    have hmem := mw_preserved ht_mwClosed ibBody t ib_mw (by rw [ht.1]; exact guestCtx_code)
    have hJ' := stepsB_sound (σ := σ) (nm "j") true ibBody ib_steps t J hJ exit
    simp only [stepFun, if_true] at hJ'
    have inc : (J + 1).toNat = J.toNat + 1 := by
      apply BitVec.toNat_add_of_lt
      have one : (1 : BitVec 64).toNat = 1 := by decide
      omega
    exact ⟨J, hJ, hJ', inc, by omega, by rw [hmem]; exact hI.1⟩
  refine AcceptedLoopRules.costP_while μ stride8Cap ?_ (fun _ => rfl)
    (AcceptedLoopRules.costP_of_cost ib_cost_fast) ?_ ?_ ?_
  · rintro t ⟨h1, h2, h3, h4, J, h5, h6⟩
    exact ⟨h1, h2, h3, h4, J, h5, h6⟩
  · rintro t ht ⟨hI, hc⟩ tracked exit
    obtain ⟨J, hJ, hJ', -, h63, hmem⟩ := step t ht hI hc exit
    obtain ⟨-, hsr, hrc, hv, -⟩ := hI
    have ex : LoopExit (evaluateHOLFiniteState t ibBody).1 := by
      rcases exit with h | h <;> simp [LoopExit, h]
    have hsr' := keepsB_sound (σ := σ) (nm "sr") ibBody ib_keeps_sr t ex
    have hrc' := keepsB_sound (σ := σ) (nm "rcap") ibBody ib_keeps_rcap t ex
    exact ⟨hmem, by rw [hsr']; exact hsr, by rw [hrc']; exact hrc, hv, J + 1, hJ', h63⟩
  · intro t _ _ _
    show μ t ≤ stride8Cap
    dsimp only [μ, stride8Cap]
    cases M0 (SR + BitVec.ofNat 64 48)
    exact Nat.div_le_div_right (by omega)
  · rintro k t ht ⟨hI, hc, hk⟩ tracked exit
    obtain ⟨J, hJ, hJ', inc, h63, hmem⟩ := step t ht hI hc exit
    obtain ⟨B, hB, hmB⟩ := ib_hit (M0 := M0) (SR := SR) (v := v) (J := J) t ht ⟨hI, hc, hJ⟩ tracked
    have hoff := hit_offset hdom hLs (Or.inl hmB)
    have e : (B + (J + 1) * BitVec.ofNat 64 8 - lo) = (B + J * BitVec.ofNat 64 8 - lo) + BitVec.ofNat 64 8 := by
      simp only [BitVec.add_mul, BitVec.one_mul, BitVec.sub_eq_add_neg]
      ac_rfl
    have e2 : ((B + J * BitVec.ofNat 64 8 - lo) + BitVec.ofNat 64 8).toNat =
        (B + J * BitVec.ofNat 64 8 - lo).toNat + 8 := by
      have h8 : (BitVec.ofNat 64 8).toNat = 8 := by decide
      rw [BitVec.toNat_add, h8, Nat.mod_eq_of_lt (by rw [hsl] at hoff; omega)]
    show μ (evaluateHOLFiniteState t ibBody).2 < k
    rw [← hk]
    simp only [μ, hB, jw, hJ, hJ']
    rw [e, e2]
    rw [hsl] at hoff
    exact div8_drop (by omega)

theorem inner_cost_fast : Cost σ guestCtx innerS ((stride8Cap + 1) * (ibPriceFast + 1)) := by
  apply AcceptedLoopRules.cost_of_costP_true
  rw [innerS_shape]
  refine AcceptedLoopRules.costP_dec fun s _ _ v hv _ => ?_
  refine AcceptedLoopRules.costP_dec fun s1 _ hs1 v1 hv1 _ => ?_
  subst hs1
  obtain ⟨w, hw, -, hvw⟩ := ev_load_one hv
  obtain ⟨SRv, c, hsr, hc, hsum⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv hw
  change s.locals.lookup (nm "sr") = _ at hsr
  rw [ev_cw] at hc; cases hc
  simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hsum
  subst hsum
  rw [ev_cw] at hv1; cases hv1
  refine (loop_costP_fast s.memory SRv v).pre fun t _ ht => ?_
  subst ht
  refine ⟨rfl, ?_, ?_, hvw, BitVec.ofNat 64 0, ?_, by decide⟩
  · simp only [setVarHOLFinite, FUPDATE]
    rw [lookup_update_ne _ _ (by decide), lookup_update_ne _ _ (by decide)]
    exact hsr
  · simp only [setVarHOLFinite, FUPDATE]
    rw [lookup_update_ne _ _ (by decide)]
    exact lookup_update_self _ _ _
  · simp only [setVarHOLFinite, FUPDATE]
    exact lookup_update_self _ _ _

abbrev obPriceFast : Nat := 1 + 0 + (max (0 + (0 + (0 + ((stride8Cap + 1) * (ibPriceFast + 1))))) 0 + 0)

theorem ob_cost_fast : Cost σ guestCtx obBody obPriceFast := by
  unfold obBody
  exact cost_decCall item_cost (cost_seq (cost_ite (cost_dec (cost_dec (cost_dec
    (cost_seq (cost_assign _ _ _) inner_cost_fast)))) cost_skip) (cost_assign _ _ _))

theorem outer_costP_fast (M0 : BitVec 64 → HolWordLab 64) (BA : BitVec 64) (v : ValueHOL 64) :
    AcceptedLoopRules.CostP σ guestCtx (LO M0 BA v) outerW ((stride8Cap + 1) * (obPriceFast + 1)) := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  have hsl : alignSlack 64 = 8 := by decide
  let μ : PanSemStateFiniteExact 64 σ → Nat := fun t =>
    match M0 (BA + BitVec.ofNat 64 48) with
    | .word B => ((2 ^ 35 + 8) - ((B + iw t * BitVec.ofNat 64 8) - lo).toNat + 7) / 8
  have step : ∀ t : PanSemStateFiniteExact 64 σ, InCtx t guestCtx → LO M0 BA v t →
      CondTrue t (.cmp .less (.var .local (nm "i")) (.var .local (nm "cap"))) →
      ((evaluateHOLFiniteState t obBody).1 = none ∨
        (evaluateHOLFiniteState t obBody).1 = some .continue) →
      ∃ J : BitVec 64, t.locals.lookup (nm "i") = some (.val (.word J)) ∧
        (evaluateHOLFiniteState t obBody).2.locals.lookup (nm "i") = some (.val (.word (J + 1))) ∧
        (J + 1).toNat = J.toNat + 1 ∧ (J + 1).toNat < 2 ^ 63 ∧
        (evaluateHOLFiniteState t obBody).2.memory = M0 ∧
        (evaluateHOLFiniteState t obBody).2.globals.lookup baN = t.globals.lookup baN := by
    intro t ht hI hc exit
    obtain ⟨RC, J, hRC, hJ, hlt, h63⟩ := guard_factsO hI hc
    have hmem := mw_preserved ht_mwClosed obBody t ob_mw (by rw [ht.1]; exact guestCtx_code)
    have hglb := gw_preserved ht_gwClosed_ba obBody t ob_gw (by rw [ht.1]; exact guestCtx_code)
    have hJ' := stepsB_sound (σ := σ) (nm "i") true obBody ob_stepsB t J hJ exit
    simp only [stepFun, if_true] at hJ'
    have inc : (J + 1).toNat = J.toNat + 1 := by
      apply BitVec.toNat_add_of_lt
      have one : (1 : BitVec 64).toNat = 1 := by decide
      omega
    exact ⟨J, hJ, hJ', inc, by omega, by rw [hmem]; exact hI.1, hglb⟩
  refine AcceptedLoopRules.costP_while μ stride8Cap ?_ (fun _ => rfl)
    (AcceptedLoopRules.costP_of_cost ob_cost_fast) ?_ ?_ ?_
  · rintro t ⟨h1, h2, h3, h4, J, h5, h6⟩
    exact ⟨h1, h2, h3, h4, J, h5, h6⟩
  · rintro t ht ⟨hI, hc⟩ tracked exit
    obtain ⟨J, hJ, hJ', -, h63, hmem, hglb⟩ := step t ht hI hc exit
    obtain ⟨-, hba, hrc, hv, -⟩ := hI
    have ex : LoopExit (evaluateHOLFiniteState t obBody).1 := by
      rcases exit with h | h <;> simp [LoopExit, h]
    have hrc' := keepsB_sound (σ := σ) (nm "cap") obBody ob_keeps_cap t ex
    exact ⟨hmem, by rw [hglb]; exact hba, by rw [hrc']; exact hrc, hv, J + 1, hJ', h63⟩
  · intro t _ _ _
    show μ t ≤ stride8Cap
    dsimp only [μ, stride8Cap]
    cases M0 (BA + BitVec.ofNat 64 48)
    exact Nat.div_le_div_right (by omega)
  · rintro k t ht ⟨hI, hc, hk⟩ tracked exit
    obtain ⟨J, hJ, hJ', inc, h63, hmem, -⟩ := step t ht hI hc exit
    obtain ⟨B, hB, hmB⟩ := ob_hit (M0 := M0) (BA := BA) (v := v) (J := J) t ht ⟨hI, hc, hJ⟩ tracked
    have hoff := hit_offset hdom hLs (Or.inl hmB)
    have e : (B + (J + 1) * BitVec.ofNat 64 8 - lo) = (B + J * BitVec.ofNat 64 8 - lo) + BitVec.ofNat 64 8 := by
      simp only [BitVec.add_mul, BitVec.sub_eq_add_neg]
      ac_rfl
    have e2 : ((B + J * BitVec.ofNat 64 8 - lo) + BitVec.ofNat 64 8).toNat =
        (B + J * BitVec.ofNat 64 8 - lo).toNat + 8 := by
      have h8 : (BitVec.ofNat 64 8).toNat = 8 := by decide
      rw [BitVec.toNat_add, h8, Nat.mod_eq_of_lt (by rw [hsl] at hoff; omega)]
    show μ (evaluateHOLFiniteState t obBody).2 < k
    rw [← hk]
    simp only [μ, hB, iw, hJ, hJ']
    rw [e, e2]
    rw [hsl] at hoff
    exact div8_drop (by omega)

abbrev vbPriceFast : Nat := (stride8Cap + 1) * (obPriceFast + 1) + 18446744073709551620

theorem vb_body_fast : Cost σ guestCtx vbBody vbPriceFast := by
  apply AcceptedLoopRules.cost_of_costP_true
  unfold vbBody
  refine AcceptedLoopRules.costP_dec fun s _ _ v0 hv0 _ => ?_
  refine AcceptedLoopRules.costP_dec fun s1 _ hs1 v hv _ => ?_
  subst hs1
  refine AcceptedLoopRules.costP_dec fun s2 _ hs2 v2 hv2 _ => ?_
  subst hs2
  obtain ⟨w, hw, -, hvw⟩ := ev_load_one hv
  obtain ⟨BAv, c, hba, hc, hsum⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv hw
  change (setVarHOLFinite (nm "items") v0 s).globals.lookup baN = _ at hba
  rw [ev_cw] at hc; cases hc
  simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hsum
  subst hsum
  rw [ev_cw] at hv2; cases hv2
  refine AcceptedLoopRules.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (AcceptedLoopRules.costP_of_cost tail_cost)
  refine (outer_costP_fast (setVarHOLFinite (nm "items") v0 s).memory BAv v).pre fun t _ ht => ?_
  subst ht
  refine ⟨rfl, hba, ?_, hvw, BitVec.ofNat 64 0, ?_, by decide⟩
  · simp only [setVarHOLFinite, FUPDATE]
    rw [lookup_update_ne _ _ (by decide)]
    exact lookup_update_self _ _ _
  · simp only [setVarHOLFinite, FUPDATE]
    exact lookup_update_self _ _ _

theorem vb_cost_fast : CalleeCost σ guestCtx (nm "validate_block_access_list_gas_limit") vbPriceFast := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_vb] at h
  have : actual = vbBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact vb_body_fast

#eval ("vbPriceFast", vbPriceFast)
#print axioms vb_cost_fast

end InitECandidate.Solver.Vbal.Fast
