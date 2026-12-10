import InitECandidate.Solver.KeyF.BlsPre

/-!
# Fast `pre_bls_map_fp_to_g1`, `pre_bls_map_fp2_to_g2`, `pre_bls_g1_add`, `pre_bls_g2_add`

1. `iso_horner_fp` (`while j <+ n - 1`) and `iso_horner_fp2` (`while j <+ n - 1`): `KeyF.costF`
   did not match the `j <+ n - 1` guard, so `iso_map_g1` / `iso_map_g2` fell back to `10^22`.
   We bound `while j <+ n - 1` directly for `1 ≤ n ≤ hi` (`costP_while_lt_sub1`), price
   `iso_map_g1` (literal `n ∈ {12, 11, 16, 16}`) and `iso_map_g2` (literal `n = 4`), then
   replay `map_fp_to_g1`, `bls_map_fp_to_g1_exec`, `pre_bls_map_fp_to_g1`, `map_fp2_to_g2`,
   `bls_map_fp2_to_g2_exec`, `pre_bls_map_fp2_to_g2` over a small explicit table.
2. `pre_bls_g1_add` and `pre_bls_g2_add`: replay `bls_g1_add_exec` (`5,999,307`) and
   `bls_g2_add_exec` (`6,201,621`) over the small explicit table.
-/

set_option autoImplicit false
set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.KeyF.IsoMap
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.KeyF
open AcceptedCostOverrideRules

variable {σ : Type}

/-! ## Compact tables extracted from `KeyF.sF` / `KeyF.cF` for instant `decide_cbv` -/

private def sBase : TblState :=
  ([(nm "heap_mark", 0), (nm "heap_release", 0), (nm "alloc", 2),
    (nm "bls_fp_mul", 73), (nm "bls_fp_add", 2),
    (nm "fp2_copy", 16389), (nm "fp2_mul", 237), (nm "fp2_add", 6), (nm "fp2_sqr", 157),
    (nm "g2_copy", 16389), (nm "swu_g1", 116540), (nm "swu_g2", 597711),
    (nm "bls_fp_decode64", 95),
    (nm "g1_decode", 423), (nm "g1_add", 34708), (nm "g1_encode", 5963740),
    (nm "g2_decode", 17350), (nm "g2_add", 153159), (nm "g2_encode", 6013749)], [], [])

private theorem sBase_sound : StateSound σ guestCtx sBase := by
  unfold sBase
  exact overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
    (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
    (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
    (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
    (overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty
      (tblF (f := nm "g2_encode") (B := 6013749) (by decide_cbv)))
      (tblF (f := nm "g2_add") (B := 153159) (by decide_cbv)))
      (tblF (f := nm "g2_decode") (B := 17350) (by decide_cbv)))
      (tblF (f := nm "g1_encode") (B := 5963740) (by decide_cbv)))
      (tblF (f := nm "g1_add") (B := 34708) (by decide_cbv)))
      (tblF (f := nm "g1_decode") (B := 423) (by decide_cbv)))
      (tblF (f := nm "bls_fp_decode64") (B := 95) (by decide_cbv)))
      (tblF (f := nm "swu_g2") (B := 597711) (by decide_cbv)))
      (tblF (f := nm "swu_g1") (B := 116540) (by decide_cbv)))
      (tblF (f := nm "g2_copy") (B := 16389) (by decide_cbv)))
      (tblF (f := nm "fp2_sqr") (B := 157) (by decide_cbv)))
      (tblF (f := nm "fp2_add") (B := 6) (by decide_cbv)))
      (tblF (f := nm "fp2_mul") (B := 237) (by decide_cbv)))
      (tblF (f := nm "fp2_copy") (B := 16389) (by decide_cbv)))
      (tblF (f := nm "bls_fp_add") (B := 2) (by decide_cbv)))
      (tblF (f := nm "bls_fp_mul") (B := 73) (by decide_cbv)))
      (tblF (f := nm "alloc") (B := 2) (by decide_cbv)))
      (tblF (f := nm "heap_release") (B := 0) (by decide_cbv)))
      (tblF (f := nm "heap_mark") (B := 0) (by decide_cbv))

private def cSmall : Cond :=
  [(nm "g1_mul", 3, 1, 2345099), (nm "g2_mul", 3, 12, 157477848)]

private theorem cSmall_ok : CondOk σ cSmall := by
  intro e he
  simp only [cSmall, List.mem_cons, List.not_mem_nil, or_false] at he
  rcases he with rfl | rfl
  · exact tCL_sound cF_ok (nm "g1_mul") 3 1 2345099 (by decide_cbv)
  · exact tCL_sound cF_ok (nm "g2_mul") 3 12 157477848 (by decide_cbv)

private theorem costS {p : ProgHOL 64} {B : Nat}
    (h : (costF (fun g => sBase.1.lookup g) (tCL cSmall) [] p).map Prod.fst = some B) :
    Cost σ guestCtx p B := by
  obtain ⟨⟨B', L'⟩, hc, rfl⟩ := Option.map_eq_some_iff.mp h
  exact Inv.cost_of_costP_true (Inv.CostP.pre
    (costF_sound (fun g => sBase.1.lookup g) (tCL cSmall) sBase_sound.1 (tCL_sound cSmall_ok) p [] B' L' hc).1
    (fun _ _ _ f hf => by simp at hf))

private theorem tblS {f : MlS} {B : Nat} (h : sBase.1.lookup f = some B) : CalleeCost σ guestCtx f B :=
  calleeCost_of_tbl sBase_sound.1 h

/-- `while j <+ n - 1 { body }` with `1 ≤ n ≤ hi`, `keepsB n body`, `stepsB j true body`:
    at most `hi` iterations (measure `(hi - 1) - wordOf s j`). -/
theorem costP_while_lt_sub1 {j n : MlS} {hi : Nat} {body : ProgHOL 64} {B : Nat}
    (hhi1 : 1 ≤ hi) (hhi : hi < 2 ^ 63)
    (hb : Cost σ guestCtx body B)
    (hsteps : stepsB j true body = true)
    (hkeeps : keepsB n body = true) :
    Inv.CostP σ guestCtx
      (fun s => ∃ N : BitVec 64, s.locals.lookup n = some (.val (.word N)) ∧ 1 ≤ N.toNat ∧ N.toNat ≤ hi)
      (.while (.cmp .lower (.var .local j) (.op .sub [.var .local n, cw 1])) body)
      (hi * (B + 1)) := by
  let I : PanSemStateFiniteExact 64 σ → Prop :=
    fun s => ∃ N : BitVec 64, s.locals.lookup n = some (.val (.word N)) ∧ 1 ≤ N.toNat ∧ N.toNat ≤ hi
  have hkeep : ∀ s, InCtx s guestCtx → I s →
      (evaluateHOLFiniteState s body).1 = none ∨ (evaluateHOLFiniteState s body).1 = some .continue →
      I (evaluateHOLFiniteState s body).2 := by
    intro s _ ⟨N, hN, h1, h2⟩ hexit
    have hN' := keepsB_sound (σ := σ) n body hkeeps s
      (by rcases hexit with h | h <;> simp [LoopExit, h])
    exact ⟨N, by rw [hN']; exact hN, h1, h2⟩
  have hw := Inv.costP_while (σ := σ) (X := guestCtx) (I := I)
    (c := .cmp .lower (.var .local j) (.op .sub [.var .local n, cw 1]))
    (μ := fun s => (hi - 1) - wordOf s j) (hi - 1)
    (fun _ h => h) (fun _ => rfl)
    (Inv.costP_of_cost hb)
    (fun s hs ⟨hI, _⟩ _ hexit => hkeep s hs hI hexit)
    (fun _ _ _ _ => Nat.sub_le _ _)
    (fun k s _ ⟨⟨N, hN, hN1, hN2⟩, hcond, hk⟩ _ hexit => by
      obtain ⟨w, hw, hw0⟩ := hcond
      obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
      have hN' : ev s (.var .local n) = some (.val (.word N)) := hN
      have hsub : ev s (.op .sub [.var .local n, cw 1]) = some (.val (.word (N - 1))) :=
        ev_sub2 hN' (ev_cw _ _)
      rw [hsub] at hy; cases hy
      have hv : s.locals.lookup j = some (.val (.word x)) := hx
      have hafter := stepsB_sound (σ := σ) j true body hsteps s x hv hexit
      simp only [stepFun, if_true] at hafter
      have hlt : x.toNat < (N - 1).toNat := by
        have h' : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .lower x (N - 1) = true := hxy
        simpa [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, BitVec.lt_def] using h'
      have hNm1 : (N - 1).toNat = N.toNat - 1 := by
        rw [BitVec.toNat_sub_of_le (by simp [BitVec.le_def]; omega)]
        simp
      have hxlt : x.toNat < hi - 1 := by omega
      have hx1 : (x + 1).toNat = x.toNat + 1 := by
        rw [BitVec.toNat_add]; simp; omega
      show (hi - 1) - wordOf _ j < k
      rw [← hk]
      unfold wordOf
      rw [hafter, hv]
      simp only [hx1]
      omega)
  refine hw.mono ?_
  have : hi - 1 + 1 = hi := Nat.sub_add_cancel hhi1
  rw [this]

/-- Argument `i` is a word in `[lo, hi]`. -/
def PreRange (i lo hi : Nat) (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ N : BitVec 64, vs[i]? = some (.val (.word N)) ∧ lo ≤ N.toNat ∧ N.toNat ≤ hi

/-! ## `iso_horner_fp` (`n ∈ [1, 16]`) and `iso_map_g1` -/

abbrev ihFpP : Nat := 16 * (151 + 1) + 0

theorem iso_horner_fp_cost :
    Inv.CalleeCostP σ guestCtx (nm "iso_horner_fp") (PreRange 1 1 16) ihFpP := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rs', hc⟩ := declPair_valid (d := Guest.Software.guestFn_iso_horner_fp)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 789) (by decide)) ⟨_, rfl⟩
  obtain ⟨rfl, -, hlen, hall⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen hc hl
  let I : PanSemStateFiniteExact 64 σ → Prop :=
    fun s => ∃ N : BitVec 64, s.locals.lookup (nm "n") = some (.val (.word N)) ∧ 1 ≤ N.toNat ∧ N.toNat ≤ 16
  have hbody : Inv.CostP σ guestCtx I
      (declPair Guest.Software.guestFn_iso_horner_fp).2.2 ihFpP := by
    conv => arg 4; cbv
    refine Inv.costP_dec fun s _ hI v _ _ => ?_
    refine Inv.CostP.pre (P := I) (Inv.costP_dec fun s' _ hI' v' _ _ => ?_) ?_
    · refine Inv.CostP.pre (P := I) (Inv.costP_seq (R := fun _ => True)
        (costP_while_lt_sub1 (by decide) (by decide) (costS (B := 151) (by decide_cbv)) (by decide_cbv) (by decide_cbv))
        (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))) ?_
      rintro t _ rfl
      obtain ⟨N, hN, h1, h2⟩ := hI'
      exact ⟨N, by rw [TxAl.lk_setVar_ne (by decide)]; exact hN, h1, h2⟩
    · rintro t _ rfl
      obtain ⟨N, hN, h1, h2⟩ := hI
      exact ⟨N, by rw [TxAl.lk_setVar_ne (by decide)]; exact hN, h1, h2⟩
  refine Inv.CostP.pre hbody ?_
  rintro s _ ⟨hloc, N, h1, hlo, hhi⟩
  have hl1 : 1 < vs.length := by rcases vs with _ | ⟨_, _ | ⟨_, _⟩⟩ <;> simp_all
  have e1 := (hall 1 (by decide) hl1).1
  rw [List.getElem?_eq_getElem hl1] at h1
  simp only [Option.some.injEq] at h1
  exact ⟨N, by rw [hloc, ← h1]; exact e1, hlo, hhi⟩

private theorem ihFp_decCall {x : MlS} {k Bk : Nat} {a0 a2 a3 : ExpHOL 64} {rest : ProgHOL 64}
    (hk1 : 1 ≤ k) (hk2 : k ≤ 16) (hrest : Cost σ guestCtx rest Bk) :
    Cost σ guestCtx (.decCall x (shK 6) (nm "iso_horner_fp") [a0, cw k, a2, a3] rest)
      (1 + ihFpP + Bk) := by
  apply Inv.cost_of_costP_true
  refine Band.costP_decCall iso_horner_fp_cost ?_ (funSpec_true _)
    (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost hrest)
  intro s _ _ vs hvs _
  obtain ⟨v0, r1, rfl, -, h1⟩ := evs_cons_inv hvs
  obtain ⟨v1, r2, rfl, h2, -⟩ := evs_cons_inv h1
  rw [ev_cw] at h2; cases h2
  exact ⟨BitVec.ofNat 64 k, rfl, by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]; omega,
    by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]; omega⟩

abbrev isoMapG1P : Nat :=
  1 + 0 + (1 + 2 + (0 + (1200 +
    (1 + ihFpP + (1 + ihFpP + (1 + ihFpP + (1 + ihFpP + 445)))))))

theorem iso_map_g1_cost : CalleeCost σ guestCtx (nm "iso_map_g1") isoMapG1P := by
  apply ScalarFour.installedCost (p := declPair Guest.Software.guestFn_iso_map_g1)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 790) (by decide)) ⟨_, rfl⟩)
  conv => arg 3; cbv
  refine cost_decCall (tblS (f := nm "heap_mark") (B := 0) (by decide_cbv))
    (cost_decCall (tblS (f := nm "alloc") (B := 2) (by decide_cbv))
      (cost_dec (cost_dec (cost_dec (cost_dec (cost_seq (cost_store _ _) (cost_dec (cost_seq ?_ ?_))))))))
  · exact costS (B := 1200) (by decide_cbv)
  · exact ihFp_decCall (by decide) (by decide)
      (ihFp_decCall (by decide) (by decide)
        (ihFp_decCall (by decide) (by decide)
          (ihFp_decCall (by decide) (by decide) (costS (B := 445) (by decide_cbv)))))

/-! ## `iso_horner_fp2` (`n ∈ [1, 4]`) and `iso_map_g2` -/

abbrev ihFp2P : Nat :=
  1 + 0 + (1 + 2 + (1 + 2 + ((1 + 16389 + 0) + (4 * (483 + 1) + 16391))))

theorem iso_horner_fp2_cost :
    Inv.CalleeCostP σ guestCtx (nm "iso_horner_fp2") (PreRange 2 1 4) ihFp2P := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rs', hc⟩ := declPair_valid (d := Guest.Software.guestFn_iso_horner_fp2)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 794) (by decide)) ⟨_, rfl⟩
  obtain ⟨rfl, -, hlen, hall⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen hc hl
  let I : PanSemStateFiniteExact 64 σ → Prop :=
    fun s => ∃ N : BitVec 64, s.locals.lookup (nm "n") = some (.val (.word N)) ∧ 1 ≤ N.toNat ∧ N.toNat ≤ 4
  have hbody : Inv.CostP σ guestCtx I (declPair Guest.Software.guestFn_iso_horner_fp2).2.2 ihFp2P := by
    conv => arg 4; cbv
    refine FourthConditionalCallCost.costP_decCall (Pre := fun _ _ => True)
      (Inv.calleeCostP_of_calleeCost (tblS (f := nm "heap_mark") (B := 0) (by decide_cbv)))
      (fun _ _ _ _ _ _ => trivial) (funSpec_true _) fun s _ hI _ _ _ v _ _ _ _ => ?_
    refine Inv.CostP.pre (P := I) (FourthConditionalCallCost.costP_decCall (Pre := fun _ _ => True)
      (Inv.calleeCostP_of_calleeCost (tblS (f := nm "alloc") (B := 2) (by decide_cbv)))
      (fun _ _ _ _ _ _ => trivial) (funSpec_true _) fun s1 _ hI1 _ _ _ v1 _ _ _ _ => ?_) ?_
    · refine Inv.CostP.pre (P := I) (FourthConditionalCallCost.costP_decCall (Pre := fun _ _ => True)
        (Inv.calleeCostP_of_calleeCost (tblS (f := nm "alloc") (B := 2) (by decide_cbv)))
        (fun _ _ _ _ _ _ => trivial) (funSpec_true _) fun s2 _ hI2 _ _ _ v2 _ _ _ _ => ?_) ?_
      · refine Inv.CostP.pre (P := I) (Inv.costP_seq (R := I)
          (Inv.costP_of_cost (cost_call (Bh := 0) (tblS (f := nm "fp2_copy") (B := 16389) (by decide_cbv))
            (fun _ _ _ _ h => by cases h)))
          (fun s3 _ ⟨N, hN, h1, h2⟩ _ hn => by
            have hk := keepsB_sound (σ := σ) (nm "n") _ rfl s3 (Or.inl hn)
            exact ⟨N, by rw [hk]; exact hN, h1, h2⟩)
          (Inv.costP_dec fun s4 _ hI4 v4 _ _ =>
            Inv.CostP.pre (P := I) (Inv.costP_seq (R := fun _ => True)
              (costP_while_lt_sub1 (by decide) (by decide) (costS (B := 483) (by decide_cbv)) (by decide_cbv) (by decide_cbv))
              (fun _ _ _ _ _ => trivial)
              (Inv.costP_of_cost (costS (B := 16391) (by decide_cbv))))
            (by rintro t _ rfl; obtain ⟨N, hN, h1, h2⟩ := hI4
                exact ⟨N, by rw [TxAl.lk_setVar_ne (by decide)]; exact hN, h1, h2⟩))) ?_
        rintro t _ rfl; obtain ⟨N, hN, h1, h2⟩ := hI2
        exact ⟨N, by rw [TxAl.lk_setVar_ne (by decide)]; exact hN, h1, h2⟩
      · rintro t _ rfl; obtain ⟨N, hN, h1, h2⟩ := hI1
        exact ⟨N, by rw [TxAl.lk_setVar_ne (by decide)]; exact hN, h1, h2⟩
    · rintro t _ rfl; obtain ⟨N, hN, h1, h2⟩ := hI
      exact ⟨N, by rw [TxAl.lk_setVar_ne (by decide)]; exact hN, h1, h2⟩
  refine Inv.CostP.pre hbody ?_
  rintro s _ ⟨hloc, N, h2, hlo, hhi⟩
  have hl2 : 2 < vs.length := by rcases vs with _ | ⟨_, _ | ⟨_, _ | ⟨_, _⟩⟩⟩ <;> simp_all
  have e2 := (hall 2 (by decide) hl2).1
  rw [List.getElem?_eq_getElem hl2] at h2
  simp only [Option.some.injEq] at h2
  exact ⟨N, by rw [hloc, ← h2]; exact e2, hlo, hhi⟩

private theorem ihFp2_call {k : Nat} {a0 a1 a3 a4 : ExpHOL 64} (hk1 : 1 ≤ k) (hk2 : k ≤ 4) :
    Cost σ guestCtx (.call (some (none, none)) (nm "iso_horner_fp2") [a0, a1, cw k, a3, a4])
      (1 + ihFp2P + 0) := by
  apply Inv.cost_of_costP_true
  refine Inv.costP_callD iso_horner_fp2_cost ?_
  intro s _ _ vs hvs _
  obtain ⟨v0, r1, rfl, -, h1⟩ := evs_cons_inv hvs
  obtain ⟨v1, r2, rfl, -, h2⟩ := evs_cons_inv h1
  obtain ⟨v2, r3, rfl, h3, -⟩ := evs_cons_inv h2
  rw [ev_cw] at h3; cases h3
  exact ⟨BitVec.ofNat 64 k, rfl, by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]; omega,
    by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]; omega⟩

abbrev isoMapG2P : Nat :=
  1 + 0 + (1 + 2 + (1 + 2 + ((1 + 16389 + 0) + ((1 + 157 + 0) + ((1 + 237 + 0) +
    ((1 + ihFp2P + 0) + ((1 + ihFp2P + 0) + ((1 + ihFp2P + 0) + ((1 + ihFp2P + 0) + 17581)))))))))

theorem iso_map_g2_cost : CalleeCost σ guestCtx (nm "iso_map_g2") isoMapG2P := by
  apply ScalarFour.installedCost (p := declPair Guest.Software.guestFn_iso_map_g2)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 795) (by decide)) ⟨_, rfl⟩)
  conv => arg 3; cbv
  refine cost_decCall (tblS (f := nm "heap_mark") (B := 0) (by decide_cbv))
    (cost_decCall (tblS (f := nm "alloc") (B := 2) (by decide_cbv))
      (cost_decCall (tblS (f := nm "alloc") (B := 2) (by decide_cbv))
        (cost_dec (cost_dec (cost_dec (cost_seq (cost_call (Bh := 0) (tblS (f := nm "fp2_copy") (B := 16389) (by decide_cbv))
          (fun _ _ _ _ h => by cases h))
          (cost_seq (cost_call (Bh := 0) (tblS (f := nm "fp2_sqr") (B := 157) (by decide_cbv))
            (fun _ _ _ _ h => by cases h))
            (cost_seq (cost_call (Bh := 0) (tblS (f := nm "fp2_mul") (B := 237) (by decide_cbv))
              (fun _ _ _ _ h => by cases h))
              (cost_seq (ihFp2_call (by decide) (by decide))
                (cost_seq (ihFp2_call (by decide) (by decide))
                  (cost_seq (ihFp2_call (by decide) (by decide))
                    (cost_seq (ihFp2_call (by decide) (by decide))
                      (costS (B := 17581) (by decide_cbv))))))))))))))

/-! ## Replay `map_fp_to_g1`, `map_fp2_to_g2`, `bls_g1_add_exec`, `bls_g2_add_exec` and precompile wrappers -/

private def sIso : TblState :=
  overrideCost (overrideCost sBase (nm "iso_map_g1") isoMapG1P) (nm "iso_map_g2") isoMapG2P

private theorem sIso_sound : StateSound σ guestCtx sIso :=
  overrideCost_sound (overrideCost_sound sBase_sound iso_map_g1_cost) iso_map_g2_cost

theorem map_fp_to_g1_cost : CalleeCost σ guestCtx (nm "map_fp_to_g1") 2473028 :=
  calleeT (tU := fun g => sIso.1.lookup g) (tC := tCL cSmall) sIso_sound.1 (tCL_sound cSmall_ok)
    (p := declPair Guest.Software.guestFn_map_fp_to_g1)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 791) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

theorem map_fp2_to_g2_cost : CalleeCost σ guestCtx (nm "map_fp2_to_g2") 158248841 :=
  calleeT (tU := fun g => sIso.1.lookup g) (tC := tCL cSmall) sIso_sound.1 (tCL_sound cSmall_ok)
    (p := declPair Guest.Software.guestFn_map_fp2_to_g2)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 796) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

private def sMap : TblState :=
  overrideCost (overrideCost sIso (nm "map_fp_to_g1") 2473028) (nm "map_fp2_to_g2") 158248841

private theorem sMap_sound : StateSound σ guestCtx sMap :=
  overrideCost_sound (overrideCost_sound sIso_sound map_fp_to_g1_cost) map_fp2_to_g2_cost

theorem mapG1Exec_cost : CalleeCost σ guestCtx (nm "bls_map_fp_to_g1_exec") 8436875 :=
  calleeT (tU := fun g => sMap.1.lookup g) (tC := tCL cSmall) sMap_sound.1 (tCL_sound cSmall_ok)
    (p := declPair Guest.Software.guestFn_bls_map_fp_to_g1_exec)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 807) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

theorem mapG2Exec_cost : CalleeCost σ guestCtx (nm "bls_map_fp2_to_g2_exec") 164262793 :=
  calleeT (tU := fun g => sMap.1.lookup g) (tC := tCL cSmall) sMap_sound.1 (tCL_sound cSmall_ok)
    (p := declPair Guest.Software.guestFn_bls_map_fp2_to_g2_exec)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 808) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

theorem g1AddExec_cost : CalleeCost σ guestCtx (nm "bls_g1_add_exec") 5999307 :=
  calleeT (tU := fun g => sBase.1.lookup g) (tC := tCL cSmall) sBase_sound.1 (tCL_sound cSmall_ok)
    (p := declPair Guest.Software.guestFn_bls_g1_add_exec)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 802) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

theorem g2AddExec_cost : CalleeCost σ guestCtx (nm "bls_g2_add_exec") 6201621 :=
  calleeT (tU := fun g => sBase.1.lookup g) (tC := tCL cSmall) sBase_sound.1 (tCL_sound cSmall_ok)
    (p := declPair Guest.Software.guestFn_bls_g2_add_exec)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 804) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

private def stWrap (exec : String) (B : Nat) : TblState :=
  ([(nm "udivmod", 18446744073709551618), (nm "charge_gas", 0), (nm exec, B), (nm "alloc", 2)], [], [])

private theorem stWrap_sound {exec : String} {B : Nat} (h : CalleeCost σ guestCtx (nm exec) B) :
    StateSound σ guestCtx (stWrap exec B) := by
  unfold stWrap
  exact (overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty
    (CompactCostReplay.accepted (f := nm "alloc") (B := 2) (by decide_cbv))) h)
    (CompactCostReplay.accepted (f := nm "charge_gas") (B := 0) (by decide_cbv)))
    (CompactCostReplay.accepted (f := nm "udivmod") (B := 18446744073709551618) (by decide_cbv)))

theorem mapG1Pre_fast : CalleeCost σ guestCtx (nm "pre_bls_map_fp_to_g1") 8436880 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_pre_bls_map_fp_to_g1)
    (stWrap_sound mapG1Exec_cost)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 819) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

theorem mapG2Pre_fast : CalleeCost σ guestCtx (nm "pre_bls_map_fp2_to_g2") 164262798 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_pre_bls_map_fp2_to_g2)
    (stWrap_sound mapG2Exec_cost)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 820) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

theorem g1AddPre_fast : CalleeCost σ guestCtx (nm "pre_bls_g1_add") 5999312 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_pre_bls_g1_add)
    (stWrap_sound g1AddExec_cost)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 814) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

theorem g2AddPre_fast : CalleeCost σ guestCtx (nm "pre_bls_g2_add") 6201626 :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_pre_bls_g2_add)
    (stWrap_sound g2AddExec_cost)
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 816) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

#print axioms mapG1Pre_fast
#print axioms mapG2Pre_fast
#print axioms g1AddPre_fast
#print axioms g2AddPre_fast

end InitECandidate.Solver.KeyF.IsoMap
