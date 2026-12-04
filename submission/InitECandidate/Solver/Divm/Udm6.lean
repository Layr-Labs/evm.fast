import InitECandidate.Solver.Divm.BoundedDD6

/-!
# `u256_divmod` with the 812-step `divmnu`

`Divm/BoundedDD5.lean`'s `u256_divmod` replayed with `T6.dd_callee`. The divisor test at the top
of `u256_divmod` (`b.0 | b.1 | b.2 | b.3 == 0 → return 0`) gives a nonzero limb of `b`, which is
kept to the `digits_divmod(u, 8, b)` call; the call's own parameter shape check then makes `b` a
4-limb word struct, which is `T6.PreDD`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Divm.T6
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Divm

variable {σ : Type}

section UDM
open InitECandidate.Solver.MemSafe.Helpers (ddBody code_digits_divmod)
open InitECandidate.Solver.Divm.T5 (udS0 udS1 udS2 udS3 udS4 udS5 udS6 udS7 udS8 udS9 udS10 udS11
  udS1_c udS4_c udS11_c code_udm Wd wd_keep tbF tbF_sound)

/-- A struct value with a nonzero word among its first four fields. -/
def NZ (v : ValueHOL 64) : Prop :=
  ∃ fs, v = .rStruct fs ∧ ∃ j, j < 4 ∧ ∃ w : BitVec 64, fs[j]? = some (.val (.word w)) ∧ w ≠ 0

def BNZ (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ v, s.locals.lookup (nm "b") = some v ∧ NZ v

def PreDD2 (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ (U M : BitVec 64) (v : ValueHOL 64), vs[0]? = some (.val (.word U)) ∧
    vs[1]? = some (.val (.word M)) ∧ vs[2]? = some v ∧ M.toNat ≤ 8 ∧ NZ v

theorem nz_wv {as : List (BitVec 64)} (h : NZ (wv as)) : ∃ j, ∃ hj : j < as.length, as[j] ≠ 0 := by
  obtain ⟨fs, hfs, j, hj4, w, hw, hne⟩ := h
  simp only [wv, ValueHOL.rStruct.injEq] at hfs
  subst hfs
  rw [List.getElem?_map] at hw
  rcases hj : as[j]? with _ | x
  · rw [hj] at hw; simp at hw
  · rw [hj] at hw
    simp only [Option.map_some, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
    obtain ⟨hl, hx⟩ := List.getElem?_eq_some_iff.mp hj
    exact ⟨j, hl, by rw [hx, hw]; exact hne⟩

theorem dd_callee2 : Inv.CalleeCostP σ guestCtx (nm "digits_divmod") PreDD2 ddPrice := by
  intro vs body callee rs hl
  have hl' := hl
  rw [guestCtx_code] at hl'
  obtain ⟨-, -, hlen, hall⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen code_digits_divmod hl'
  refine Inv.CostP.pre (dd_callee vs body callee rs hl) ?_
  rintro s _ ⟨hloc, U, M, v, h0, h1, h2, h8, hnz⟩
  refine ⟨hloc, ?_⟩
  have hl2 : 2 < vs.length := by
    rcases vs with _ | ⟨_, _ | ⟨_, _ | ⟨_, _⟩⟩⟩ <;> simp_all
  have hsh := (hall 2 (by simp) hl2).2
  have hsh' : shapeEqHOL (shK 4) (shapeOfHOLExact vs[2]) = true := hsh
  obtain ⟨as, hl4, has⟩ := eq_wv_of_shapeEq hsh'
  rw [List.getElem?_eq_getElem hl2, has] at h2
  simp only [Option.some.injEq] at h2
  subst h2
  refine ⟨U, M, as, h0, h1, ?_, h8, hl4, nz_wv hnz⟩
  rw [List.getElem?_eq_getElem hl2, has]

theorem all_word_eq' : ∀ vs : List (ValueHOL 64), vs.all valueIsWord = true →
    vs = (vs.map valueWord).map (fun w => (.val (.word w) : ValueHOL 64))
  | [], _ => rfl
  | v :: vs, h => by
      simp only [List.all_cons, Bool.and_eq_true] at h
      obtain ⟨hv, hvs⟩ := h
      cases v with
      | val wl => cases wl with
        | word w =>
          simp only [List.map_cons, valueWord]
          exact congrArg _ (all_word_eq' vs hvs)
      | rStruct _ => simp [valueIsWord] at hv
      | nStruct _ _ => simp [valueIsWord] at hv

theorem ev_op_inv' {s : PanSemStateFiniteExact 64 σ} {o : BinOp} {es : List (ExpHOL 64)}
    {x : BitVec 64} (h : ev s (.op o es) = some (.val (.word x))) :
    ∃ ws : List (BitVec 64), evs s es = some (ws.map fun w => .val (.word w)) ∧
      wordOpHOL o ws = some x := by
  simp only [ev, evs, evalHOLExact] at h ⊢
  split at h
  · rename_i vs hvs
    split at h
    · rename_i hall
      refine ⟨vs.map valueWord, ?_, ?_⟩
      · rw [hvs, ← all_word_eq' vs hall]
      · obtain ⟨w, hw, hwx⟩ := Option.map_eq_some_iff.mp h
        simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hwx
        rw [hw, hwx]
    · simp at h
  · simp at h

theorem ev_rfield_var_inv {s : PanSemStateFiniteExact 64 σ} {x : MlS} {i : Nat} {v : ValueHOL 64}
    (h : ev s (.rfield i (.var .local x)) = some v) :
    ∃ fs, s.locals.lookup x = some (.rStruct fs) ∧ fs[i]? = some v := by
  rcases hx : s.locals.lookup x with _ | u
  · have : ev s (.var .local x) = none := hx
    simp only [ev, evalHOLExact] at h this
    rw [this] at h; simp at h
  · have : ev s (.var .local x) = some u := hx
    cases u with
    | rStruct fs =>
      rw [ev_rfield this] at h
      exact ⟨fs, rfl, h⟩
    | val _ =>
      simp only [ev, evalHOLExact] at h this
      rw [this] at h; simp at h
    | nStruct _ _ =>
      simp only [ev, evalHOLExact] at h this
      rw [this] at h; simp at h

/-- The divisor test failing gives `BNZ`. -/
theorem bnz_of_test {t : PanSemStateFiniteExact 64 σ}
    (h : ev t (.cmp .equal (.op .or [.rfield 0 (.var .local (nm "b")), .rfield 1 (.var .local (nm "b")),
      .rfield 2 (.var .local (nm "b")), .rfield 3 (.var .local (nm "b"))]) (cw 0)) =
        some (.val (.word 0))) : BNZ t := by
  obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false h
  rw [ev_cw] at hy; cases hy
  obtain ⟨ws, hws, hop⟩ := ev_op_inv' hx
  obtain ⟨v0, r0, e0, h0, t0⟩ := evs_cons_inv hws
  obtain ⟨v1, r1, e1, h1, t1⟩ := evs_cons_inv t0
  obtain ⟨v2, r2, e2, h2, t2⟩ := evs_cons_inv t1
  obtain ⟨v3, r3, e3, h3, t3⟩ := evs_cons_inv t2
  subst e1 e2 e3
  rw [evs_nil] at t3
  cases t3
  rcases ws with _ | ⟨a0, _ | ⟨a1, _ | ⟨a2, _ | ⟨a3, _ | ⟨a4, ws⟩⟩⟩⟩⟩ <;>
    simp only [List.map_cons, List.map_nil, List.cons.injEq, reduceCtorEq, and_false, false_and,
      List.cons_ne_nil] at e0
  obtain ⟨rfl, rfl, rfl, rfl, -⟩ := e0
  obtain ⟨f0, hf0, g0⟩ := ev_rfield_var_inv h0
  obtain ⟨f1, hf1, g1⟩ := ev_rfield_var_inv h1
  obtain ⟨f2, hf2, g2⟩ := ev_rfield_var_inv h2
  obtain ⟨f3, hf3, g3⟩ := ev_rfield_var_inv h3
  rw [hf0] at hf1 hf2 hf3
  simp only [Option.some.injEq, ValueHOL.rStruct.injEq] at hf1 hf2 hf3
  subst hf1 hf2 hf3
  have hne := equal_false hxy
  have hx' : x = a0 ||| (a1 ||| (a2 ||| (a3 ||| 0#64))) := by
    simp only [wordOpHOL] at hop
    first
    | (simp only [Option.some.injEq] at hop; exact hop.symm)
    | (injection hop with hop; exact hop.symm)
  refine ⟨_, hf0, f0, rfl, ?_⟩
  by_cases z0 : a0 = 0
  · by_cases z1 : a1 = 0
    · by_cases z2 : a2 = 0
      · by_cases z3 : a3 = 0
        · exact absurd (by rw [hx', z0, z1, z2, z3]; rfl) hne
        · exact ⟨3, by omega, a3, g3, z3⟩
      · exact ⟨2, by omega, a2, g2, z2⟩
    · exact ⟨1, by omega, a1, g1, z1⟩
  · exact ⟨0, by omega, a0, g0, z0⟩

theorem bnz_keep {p : ProgHOL 64} (hk : keepsB (nm "b") p = true) :
    Hoare σ guestCtx BNZ p (fun r t => r = none → BNZ t) := by
  intro s _ hp _ hn
  obtain ⟨v, hv, hnz⟩ := hp
  exact ⟨v, (keepsB_sound (σ := σ) (nm "b") p hk s (Or.inl hn)).trans hv, hnz⟩

theorem bnz_set {y : MlS} {v : ValueHOL 64} {s : PanSemStateFiniteExact 64 σ} (h : y ≠ nm "b")
    (hw : BNZ s) : BNZ (setVarHOLFinite y v s) := by
  obtain ⟨u, hu, hnz⟩ := hw; exact ⟨u, by rw [TxAl.lk_setVar_ne h]; exact hu, hnz⟩

theorem c10P6 : Inv.CostP σ guestCtx (fun t => Wd (nm "u") t ∧ BNZ t) udS10 (1 + ddPrice + 1) := by
  unfold udS10
  refine FourthConditionalCallCost.costP_decCall dd_callee2 ?_ (funSpec_true _) ?_
  · rintro s _ ⟨⟨U, hu⟩, vb, hb, hnz⟩ vs hvs callee
    obtain ⟨a, r1, rfl, ha, h1⟩ := evs_cons_inv hvs
    obtain ⟨b, r2, rfl, hb', h2⟩ := evs_cons_inv h1
    obtain ⟨c, r3, rfl, hc, h3⟩ := evs_cons_inv h2
    rw [evs_nil] at h3; cases h3
    have hu' : ev s (ExpHOL.var .local (nm "u")) = some (.val (.word U)) := hu
    have hbb : ev s (ExpHOL.var .local (nm "b")) = some vb := hb
    rw [hu'] at ha; rw [ev_cw] at hb'; rw [hbb] at hc
    cases ha; cases hb'; cases hc
    exact ⟨U, BitVec.ofNat 64 8, vb, rfl, rfl, rfl, by decide, hnz⟩
  · intro s _ _ vs _ callee v st _ _ _
    exact Inv.CostP.pre (Inv.costP_of_cost (CallLd.costS_sound tbF_sound udS11 _ udS11_c)) (fun _ _ _ => trivial)

theorem c8P6 : Inv.CostP σ guestCtx BNZ udS8 (1 + (1 + ddPrice + 1)) := by
  unfold udS8
  refine Inv.costP_dec fun s _ hb val hval _ => Inv.CostP.pre (P := fun t => Wd (nm "u") t ∧ BNZ t) ?_ ?_
  · unfold udS9
    refine Inv.costP_seq (Inv.costP_of_cost (T5.leafG (p := .call (some (none, none)) (nm "u256_to_digits")
      [ExpHOL.var .local (nm "u"), ExpHOL.var .local (nm "a")]) (by decide_cbv))) ?_ c10P6
    intro t _ h _ hn
    exact ⟨wd_keep (by decide_cbv) hn h.1, (bnz_keep (by decide_cbv)) t ‹_› h.2 ‹_› hn⟩
  · rintro t _ rfl
    obtain ⟨x, y, -, -, rfl⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv hval
    exact ⟨⟨_, lk_set_self _ _ _⟩, bnz_set (by decide) hb⟩

abbrev udmPrice6 : Nat := 0 + (1 + 0 + (0 + (max (1 + Udiv.udPrice + 0) 0 + (1 + (1 + ddPrice + 1)))))

theorem udS1_hoare : Hoare σ guestCtx (fun _ => True) udS1 (fun r t => r = none → BNZ t) := by
  unfold udS1
  refine hoare_ite (hoare_return fun _ _ _ _ _ h => by cases h) (hoare_skip fun s _ h _ => ?_)
  exact bnz_of_test h.2

theorem udm_bodyP : Inv.CostP σ guestCtx (fun _ => True) udS0 udmPrice6 := by
  unfold udS0
  refine Inv.costP_seq (Inv.costP_of_cost (CallLd.costS_sound tbF_sound udS1 _ udS1_c)) udS1_hoare ?_
  unfold udS2
  refine FourthConditionalCallCost.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost (calleeCost_of_tbl (B := 0) (Shards.finalState_sound_guest (σ := σ)).1 (by decide_cbv)))
    (fun _ _ _ _ _ _ => trivial) (funSpec_true _)
    fun s _ hb _ _ _ v st _ _ _ => Inv.CostP.pre (P := BNZ) ?_ ?_
  · unfold udS3
    refine Inv.costP_seq (Inv.costP_of_cost (CallLd.costS_sound tbF_sound udS4 _ udS4_c))
      (bnz_keep (by decide_cbv)) ?_
    unfold udS5
    refine Inv.costP_seq (Inv.costP_of_cost (cost_ite (cost_decCall Udiv.ud_cost (cost_return _)) cost_skip))
      (bnz_keep (by decide_cbv)) c8P6
  · rintro t _ rfl
    obtain ⟨u, hu, hnz⟩ := hb
    exact ⟨u, by rw [TxAl.lk_setVar_ne (by decide)]; exact hu, hnz⟩

theorem udm_cost6 : CalleeCost σ guestCtx (nm "u256_divmod") udmPrice6 := by
  apply Inv.calleeCost_of_costP_true
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_udm] at h
  have : actual = udS0 := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact udm_bodyP

#print axioms udm_cost6

end UDM

end InitECandidate.Solver.Divm.T6
