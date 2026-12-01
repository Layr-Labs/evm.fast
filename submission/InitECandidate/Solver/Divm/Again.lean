import InitECandidate.Solver.Divm.D64Spec

/-!
# Knuth D's `qhat` correction loop runs at most `2^32 + 2` times

Before the loop, `qhat` is either `4294967295` or the quotient of `div64by32` (`< 2^32`, `d64_spec`). The loop
`while again == 1 { again = 0; if rhat <+ 2^32 { if (rhat << 32 | ujn2) <+ qhat · vsec { qhat = qhat - 1;
rhat = rhat + vtop; again = 1 } } }` repeats only after the comparison `x <+ qhat · vsec`, which forces
`qhat ≠ 0`; so `qhat` decreases without wrapping and the measure `qhat + 2` (while `again = 1`) bounds the loop by
`2^32 + 2` iterations, instead of the `2^64 + 1` charged so far. `bdm_costP3` is `bdm_costP2` with this bound.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Divm
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open DB

variable {σ : Type}

theorem d64_ret : FunRet σ guestCtx (nm "div64by32") (fun _ v =>
    ∃ q rest, v = .rStruct (.val (.word q) :: rest) ∧ q.toNat < 2 ^ 32) := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some hl
  rw [code_d64] at h
  have hb : body = d64Body := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  subst hb
  exact hoare_pre body_hoare (fun _ _ _ => trivial)

def QH (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ Q : BitVec 64, s.locals.lookup (nm "qhat") = some (.val (.word Q)) ∧ Q.toNat < 2 ^ 32
def JQ (s : PanSemStateFiniteExact 64 σ) : Prop := Small2 s ∧ QH s

theorem qh_set {x : MlS} {v : ValueHOL 64} {s : PanSemStateFiniteExact 64 σ} (h : x ≠ nm "qhat") (hq : QH s) :
    QH (setVarHOLFinite x v s) := by
  obtain ⟨Q, hQ, hl⟩ := hq; exact ⟨Q, by rw [TxAl.lk_setVar_ne h]; exact hQ, hl⟩

theorem jq_set {x : MlS} {v : ValueHOL 64} {s : PanSemStateFiniteExact 64 σ} (h1 : x ≠ nm "m") (h2 : x ≠ nm "n")
    (h3 : x ≠ nm "qhat") (hq : JQ s) : JQ (setVarHOLFinite x v s) :=
  ⟨small2_set h1 h2 hq.1, qh_set h3 hq.2⟩

/-! ## The `qhat` computation -/

def iteC : ExpHOL 64 := match ITE with | .ite c _ _ => c | _ => cw 0
def iteRh : ExpHOL 64 := match ITE with | .ite _ (.seq _ (.assign _ _ e)) _ => e | _ => cw 0
def iteArgs : List (ExpHOL 64) := match ITE with | .ite _ _ (.decCall _ _ _ a _) => a | _ => []

theorem eITE : ITE = .ite iteC (.seq (.assign .local (nm "qhat") (cw 4294967295)) (.assign .local (nm "rhat") iteRh))
    (.decCall (nm "qr") (.comb [.one, .one]) (nm "div64by32") iteArgs
      (.seq (.assign .local (nm "qhat") (.rfield 0 (.var .local (nm "qr"))))
        (.assign .local (nm "rhat") (.rfield 1 (.var .local (nm "qr")))))) := rfl

theorem ite_hoare : Hoare σ guestCtx Small2 ITE (fun r t => r = none ∧ JQ t) := by
  rw [eITE]
  refine hoare_ite ?_ ?_
  · refine hoare_seq (R := fun r t => r = none ∧ JQ t) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    · refine hoare_assign fun s _ ⟨h, _⟩ v hv _ => ⟨rfl, small2_set (by decide) (by decide) h, ?_⟩
      rw [ev_cw] at hv; cases hv
      exact ⟨_, lk_set_self _ _ _, by decide⟩
    · exact hoare_assign fun s _ ⟨_, h⟩ v _ _ => ⟨rfl, jq_set (by decide) (by decide) (by decide) h⟩
  · refine hoare_decCall d64_ret fun s _ ⟨h, _⟩ vs _ v ⟨q, rest, hv, hq⟩ _ => ?_
    subst hv
    have hJr : ∀ t : PanSemStateFiniteExact 64 σ, JQ t →
        JQ { t with locals := t.locals.resVarEq (nm "qr", s.locals.lookup (nm "qr")) } := by
      rintro t ⟨⟨M, N, e1, e2, e3, e4⟩, Q, hQ, hl⟩
      refine ⟨⟨M, N, ?_, ?_, e3, e4⟩, Q, ?_, hl⟩
      · show (t.locals.resVarEq _).lookup _ = _
        rw [lookup_resVarEq_ne _ _ (by decide)]; exact e1
      · show (t.locals.resVarEq _).lookup _ = _
        rw [lookup_resVarEq_ne _ _ (by decide)]; exact e2
      · show (t.locals.resVarEq _).lookup _ = _
        rw [lookup_resVarEq_ne _ _ (by decide)]; exact hQ
    refine hoare_seq (R := fun r t => r = none ∧ JQ t) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    · refine hoare_assign fun t _ ht v' hv' _ => ⟨rfl, ?_, ?_⟩
      · have : Small2 t := by
          obtain ⟨M, N, e1, e2, e3, e4⟩ := h
          refine ⟨M, N, ?_, ?_, e3, e4⟩
          · rw [ht, lookup_update_ne _ _ (by decide)]; exact e1
          · rw [ht, lookup_update_ne _ _ (by decide)]; exact e2
        exact small2_set (by decide) (by decide) this
      · have hqr : ev t (.var .local (nm "qr")) = some (.rStruct (.val (.word q) :: rest)) := by
          show t.locals.lookup (nm "qr") = _
          rw [ht]; exact lookup_update_self _ _ _
        rw [ev_rfield hqr] at hv'
        simp only [List.getElem?_cons_zero, Option.some.injEq] at hv'
        subst hv'
        exact ⟨q, lk_set_self _ _ _, hq⟩
    · exact hoare_assign fun s' _ ⟨_, h'⟩ v _ _ => ⟨rfl, hJr _ (jq_set (by decide) (by decide) (by decide) h')⟩

/-! ## The correction loop -/

def agB : ProgHOL 64 := match AG with | .while _ b => b | p => p
def agC : ExpHOL 64 := .cmp .equal (.var .local (nm "again")) (cw 1)
def agC1 : ExpHOL 64 := match agB with | .seq _ (.ite c _ _) => c | _ => cw 0
def agC2 : ExpHOL 64 := match agB with | .seq _ (.ite _ (.ite c _ _) _) => c | _ => cw 0
def agRh : ExpHOL 64 := match agB with | .seq _ (.ite _ (.ite _ (.seq _ (.seq (.assign _ _ e) _)) _) _) => e | _ => cw 0
def agX : ExpHOL 64 := match agC2 with | .cmp _ x _ => x | _ => cw 0

theorem eAG : AG = .while agC agB := rfl
theorem eagC2 : agC2 = .cmp .lower agX (.panop .mul [.var .local (nm "qhat"), .var .local (nm "vsec")]) := rfl
theorem eagB : agB = .seq (.assign .local (nm "again") (cw 0)) (.ite agC1 (.ite agC2
    (.seq (.assign .local (nm "qhat") (.op .sub [.var .local (nm "qhat"), cw 1]))
      (.seq (.assign .local (nm "rhat") agRh) (.assign .local (nm "again") (cw 1)))) .skip) .skip) := rfl

def aw (s : PanSemStateFiniteExact 64 σ) : Nat :=
  match s.locals.lookup (nm "again") with
  | some (.val (.word A)) => A.toNat
  | _ => 0
def qv (s : PanSemStateFiniteExact 64 σ) : Nat :=
  match s.locals.lookup (nm "qhat") with
  | some (.val (.word Q)) => Q.toNat
  | _ => 0
def agμ (s : PanSemStateFiniteExact 64 σ) : Nat := if aw s = 1 then qv s + 2 else 0

theorem aw_of {s : PanSemStateFiniteExact 64 σ} {A : BitVec 64}
    (h : s.locals.lookup (nm "again") = some (.val (.word A))) : aw s = A.toNat := by
  unfold aw; rw [h]
theorem qv_of {s : PanSemStateFiniteExact 64 σ} {Q : BitVec 64}
    (h : s.locals.lookup (nm "qhat") = some (.val (.word Q))) : qv s = Q.toNat := by
  unfold qv; rw [h]

theorem agμ_zero {s : PanSemStateFiniteExact 64 σ} (h : s.locals.lookup (nm "again") = some (.val (.word 0))) :
    agμ s = 0 := by
  unfold agμ; rw [aw_of h]; simp

theorem agμ_of {s : PanSemStateFiniteExact 64 σ} {A Q : BitVec 64}
    (ha : s.locals.lookup (nm "again") = some (.val (.word A))) (hA : A.toNat = 1)
    (hq : s.locals.lookup (nm "qhat") = some (.val (.word Q))) : agμ s = Q.toNat + 2 := by
  unfold agμ; rw [aw_of ha, hA, qv_of hq]; simp

/-- One iteration: the invariant `JQ` is kept and the measure drops. -/
theorem ag_step (s0 : PanSemStateFiniteExact 64 σ) (hJ : JQ s0) (hc : CondTrue s0 agC) :
    Hoare σ guestCtx (fun t => t = s0) agB (fun r t => r = none ∧ JQ t ∧ agμ t < agμ s0) := by
  obtain ⟨v, hv, hv1⟩ := cond_var_const hc
  have hv1' : v = 1 := by
    simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, beq_iff_eq] at hv1
    simpa using hv1
  subst hv1'
  obtain ⟨Q, hQ, hQl⟩ := hJ.2
  have hμ0 : agμ s0 = Q.toNat + 2 := agμ_of hv rfl hQ
  rw [eagB, hμ0]
  refine hoare_seq (R := fun r t => r = none ∧ JQ t ∧ t.locals.lookup (nm "again") = some (.val (.word 0)) ∧
      t.locals.lookup (nm "qhat") = some (.val (.word Q))) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_assign fun s _ hs v hv' _ => ?_
    subst hs
    rw [ev_cw] at hv'; cases hv'
    exact ⟨rfl, jq_set (by decide) (by decide) (by decide) hJ, lk_set_self _ _ _,
      by rw [TxAl.lk_setVar_ne (by decide)]; exact hQ⟩
  refine hoare_ite ?_ (hoare_skip fun s _ ⟨⟨_, hj, ha, _⟩, _⟩ => ⟨rfl, hj, by rw [agμ_zero ha]; omega⟩)
  refine hoare_ite ?_ (hoare_skip fun s _ ⟨⟨⟨_, hj, ha, _⟩, _⟩, _⟩ => ⟨rfl, hj, by rw [agμ_zero ha]; omega⟩)
  -- the decrement branch: `qhat · vsec` exceeded a word, so `qhat ≠ 0`
  refine hoare_seq (R := fun r t => r = none ∧ JQ t ∧ 1 ≤ Q.toNat ∧
      t.locals.lookup (nm "qhat") = some (.val (.word (Q - 1)))) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_assign fun s _ ⟨⟨⟨_, hj, _, hq⟩, _⟩, w, hw, hne⟩ v hv' _ => ?_
    rw [eagC2] at hw
    obtain ⟨x, y, -, hy, hxy⟩ := ev_cmp_inv hw
    obtain ⟨a, b, ha, hb, hab⟩ := InitECandidate.Solver.Spec.Inv.ev_mul2_inv hy
    have hqe : ev s (.var .local (nm "qhat")) = some (.val (.word Q)) := hq
    rw [hqe] at ha; cases ha
    have hQ1 : 1 ≤ Q.toNat := by
      rcases Nat.eq_zero_or_pos Q.toNat with h0 | h0
      · exfalso
        have hQ0 : Q = 0 := BitVec.eq_of_toNat_eq (by simpa using h0)
        subst hQ0
        simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hab
        simp at hab
        subst hab
        exact hne (by simpa [Flapjack.Compiler.Encoders.Asm.wordCmpHOL] using hxy)
      · exact h0
    rw [ev_sub2 hqe (ev_cw s 1)] at hv'
    cases hv'
    obtain ⟨hs2, hqh⟩ := hj
    refine ⟨rfl, ⟨small2_set (by decide) (by decide) hs2, Q - BitVec.ofNat 64 1, lk_set_self _ _ _, ?_⟩, hQ1,
      lk_set_self _ _ _⟩
    rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simpa using hQ1)]
    simp only [BitVec.toNat_ofNat]
    omega
  refine hoare_seq (R := fun r t => r = none ∧ JQ t ∧ 1 ≤ Q.toNat ∧
      t.locals.lookup (nm "qhat") = some (.val (.word (Q - 1)))) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · exact hoare_assign fun s _ ⟨_, hj, h1, hq⟩ v _ _ => ⟨rfl, jq_set (by decide) (by decide) (by decide) hj, h1,
      by rw [TxAl.lk_setVar_ne (by decide)]; exact hq⟩
  · refine hoare_assign fun s _ ⟨_, hj, h1, hq⟩ v hv' _ => ?_
    rw [ev_cw] at hv'; cases hv'
    refine ⟨rfl, jq_set (by decide) (by decide) (by decide) hj, ?_⟩
    rw [agμ_of (lk_set_self _ _ _) rfl (by rw [TxAl.lk_setVar_ne (by decide)]; exact hq)]
    rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; simpa using h1)]
    have e1 : (1 : BitVec 64).toNat = 1 := rfl
    omega

theorem ag_cost : Inv.CostP σ guestCtx JQ AG ((2 ^ 32 + 1 + 1) * (0 + 1)) := by
  rw [eAG]
  refine Inv.costP_while agμ (2 ^ 32 + 1) (fun s h => h) (fun s => rfl)
    (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAT (B := 0) (by decide_cbv))) ?_ ?_ ?_
  · intro s hs ⟨hJ, hc⟩ ht hr
    obtain ⟨hn, hj, -⟩ := ag_step s hJ hc s hs rfl ht
    exact hj
  · intro s _ ⟨_, Q, hQ, hl⟩ hc
    obtain ⟨v, hv, hv1⟩ := cond_var_const hc
    have : v = 1 := by
      simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, beq_iff_eq] at hv1
      simpa using hv1
    subst this
    rw [agμ_of hv rfl hQ]
    omega
  · intro k s hs ⟨hJ, hc, hk⟩ ht hr
    obtain ⟨-, -, hlt⟩ := ag_step s hJ hc s hs rfl ht
    omega

#print axioms InitECandidate.Solver.Divm.ag_cost

/-! ## `dBody` and `divmnu` with the bounded correction loop -/

abbrev P0B3 : Nat := 33 + ((2 ^ 32 + 1 + 1) * (0 + 1) +
    (0 + ((8 + 1) * (0 + 1) + max (0 + (0 + (0 + ((8 + 1) * (0 + 1) + 0)))) 0)))

theorem hP0_3 : Inv.CostP σ guestCtx Small2 P0 P0B3 := by
  rw [eP0]
  refine Inv.costP_seq (R := JQ) (Inv.costP_of_cost (CompactCostReplay.program_cost d64Tbl_sound (by decide_cbv)))
    (fun s hs h ht hn => (ite_hoare s hs h ht).2) ?_
  refine Inv.costP_dec fun s _ h v _ _ => Inv.CostP.pre (P := JQ) ?_ (fun t _ ht => ht ▸ jq_set (by decide) (by decide) (by decide) h)
  refine Inv.costP_seq (R := Small2) ag_cost ?_ (dec_keep2 (by decide) (by decide) hR1)
  intro s _ h _ hn
  have hn' : LoopExit (evaluateHOLFiniteState s AG).1 := by simp [LoopExit, hn]
  have h1 := keepsB_sound (σ := σ) (nm "m") AG (by decide_cbv) s hn'
  have h2 := keepsB_sound (σ := σ) (nm "n") AG (by decide_cbv) s hn'
  obtain ⟨⟨M, N, e1, e2, e3, e4⟩, -⟩ := h
  exact ⟨M, N, by rw [h1]; exact e1, by rw [h2]; exact e2, e3, e4⟩

abbrev dBodyP3 : Nat := 0 + P0B3

theorem dBody_costP3 : Inv.CostP σ guestCtx Small2 dBody dBodyP3 := by
  unfold dBody
  refine seq_keep2 (cost_assign _ _ _) (by decide_cbv) (by decide_cbv) ?_
  refine dec_keep2 (by decide) (by decide) ?_
  unfold dRest
  refine dec_keep2 (by decide) (by decide) (dec_keep2 (by decide) (by decide)
    (dec_keep2 (by decide) (by decide) (dec_keep2 (by decide) (by decide) ?_)))
  exact hP0_3

abbrev bdmExact3 : Nat := (max (0 + ((8 * (aPrice2 + 1)) + 0)) 0 + (1 + 0 + (0 + ((2 ^ 35 + 9) * (0 + 1) + (0 + (0 + (0 + ((2 ^ 35 + 9) * (0 + 1) + (0 + (0 + ((9 * (dBodyP3 + 1)) + dmc9B)))))))))))

theorem bdm_costP3 : Inv.CostP σ guestCtx Small2 dmBody bdmExact3 := by
  unfold dmBody
  refine dec_keep2 (by decide) (by decide) (dec_keep2 (by decide) (by decide) ?_)
  refine Inv.costP_seq (R := Small2) chunk0_costP ?_ ?_
  · intro s _ h _ hn
    have h1 := keepsB_sound (σ := σ) (nm "m") dmc0 (by decide_cbv) s (Or.inl hn)
    have h2 := keepsB_sound (σ := σ) (nm "n") dmc0 (by decide_cbv) s (Or.inl hn)
    obtain ⟨M, N, e1, e2, e3, e4⟩ := h
    exact ⟨M, N, h1.trans e1, h2.trans e2, e3, e4⟩
  refine dec_keep2 (by decide) (by decide) (dec_keep2 (by decide) (by decide) ?_)
  refine decCall_keep2 (by decide) (by decide)
    (calleeCost_of_tbl (B := 0) (Shards.finalState_sound_guest (σ := σ)).1 (by rfl)) ?_
  refine seq_keep2 (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc1) (B := 0) (by decide_cbv)) (by decide_cbv) (by decide_cbv) ?_
  refine seq_keep2 dmc2_cost (by decide_cbv) (by decide_cbv) ?_
  refine seq_keep2 (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc3) (B := 0) (by decide_cbv)) (by decide_cbv) (by decide_cbv) ?_
  refine seq_keep2 (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc4) (B := 0) (by decide_cbv)) (by decide_cbv) (by decide_cbv) ?_
  refine seq_keep2 (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc5) (B := 0) (by decide_cbv)) (by decide_cbv) (by decide_cbv) ?_
  refine seq_keep2 dmc6_cost (by decide_cbv) (by decide_cbv) ?_
  refine seq_keep2 (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc7) (B := 0) (by decide_cbv)) (by decide_cbv) (by decide_cbv) ?_
  refine dec_keep2 (by decide) (by decide) (dec_keep2 (by decide) (by decide) ?_)
  refine Inv.costP_seq (Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP (p := dmc8) (B := 0) (by decide_cbv)))
    (assign_small2 (c := 9) e_mn) ?_
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost dmc9_cost)
  exact loop_costP (I := Small2) (cap := 9) (nonzero_lower_zero _)
    (stepsB_sound _ false dBody steps_j) (fun _ h => h) (Inv.CostP.pre dBody_costP3 (fun _ _ h => h.1)) (by
      intro s _ ⟨h, _⟩ _ hn
      have hn' : LoopExit (evaluateHOLFiniteState s dBody).1 := by
        rcases hn with h | h <;> simp [LoopExit, h]
      have h1 := keepsB_sound (σ := σ) (nm "m") dBody (by decide_cbv) s hn'
      have h2 := keepsB_sound (σ := σ) (nm "n") dBody (by decide_cbv) s hn'
      obtain ⟨M, N, e1, e2, e3, e4⟩ := h
      exact ⟨M, N, by rw [h1]; exact e1, by rw [h2]; exact e2, e3, e4⟩)


end InitECandidate.Solver.Divm

#print axioms InitECandidate.Solver.Divm.bdm_costP3
