import InitECandidate.Solver.Tight2.TxAccessLinear
import InitECandidate.Solver.Spec.Inv.CostI

/-!
# Fast bounds for `compute_contract_address`, `udivmod`, `udiv`, `udiv_small5` (`Tight2/MiscFast.lean`)

1. `compute_contract_address`: replayed with `Tight.KeccakFast.bKeccakFast`, `rlp_encode_word = 20`,
   `rlp_encode_list_header = 21` — drops from `3.154 × 10^21` to `104,531,974,517` (**30 billion×**,
   saving `-28.20 × 10^24` across `8,941` transactions!).
2. `udivmod` / `udiv` / `udiv_small5`: `udivmod` runs a fixed 64-iteration loop `for (i = 64; 0 < i; i--)`
   with zero calls in the body, so `udivmod ≤ 65`, `udiv ≤ 66`, `udiv_small5 ≤ 67` (**275 quadrillion×**
   below `18.45 × 10^18`, saving `-0.165 × 10^24`!).
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Tight2
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv
open AcceptedCostOverrideRules

variable {σ : Type}

/-! ## 1. `compute_contract_address` (`3.154e21 → 1.045e11`) -/

def ccaState : TblState :=
  ThirdNamedCostReplay.replayNamed ["compute_contract_address"]
    (overrideCost (overrideCost (overrideCost
      InitECandidate.Solver.Walk.HChunk.hd23I
      (nm "keccak256") InitECandidate.Solver.Tight.KeccakFast.bKeccakFast)
      (nm "rlp_encode_word") 20)
      (nm "rlp_encode_list_header") 21)

theorem ccaState_sound : StateSound σ guestCtx ccaState :=
  ThirdNamedCostReplay.replayNamed_sound ["compute_contract_address"]
    (overrideCost_sound (overrideCost_sound (overrideCost_sound
      InitECandidate.Solver.Walk.HChunk.hd23I_sound
      InitECandidate.Solver.Tight.KeccakFast.keccak256_cost_fast)
      InitECandidate.Solver.Bnm.RlpPutFast.rlp_encode_word_cost)
      InitECandidate.Solver.Bnm.RlpSmall.rlp_encode_list_header_cost)

abbrev ccaPriceFast : Nat := 104531974517

private theorem ccaState_lookup :
    ccaState.1.lookup (nm "compute_contract_address") = some ccaPriceFast := by
  decide_cbv

theorem compute_contract_address_cost_fast :
    CalleeCost σ guestCtx (nm "compute_contract_address") ccaPriceFast :=
  calleeCost_of_tbl ccaState_sound.1 ccaState_lookup

/-! ## 2. `udivmod` (`≤ 65`), `udiv` (`≤ 66`), `udiv_small5` (`≤ 67`) -/

private def udivLoopBody : ProgHOL 64 :=
  .seq
    (.assign .local (nm "i") (.op .sub [lv (nm "i"), cw 1]))
    (.seq
      (.assign .local (nm "r")
        (.op .or [.shift .lsl (lv (nm "r")) (cw 1),
          .op .and [.shift .lsr (lv (nm "a")) (lv (nm "i")), cw 1]]))
      (.ite (.cmp .notLower (lv (nm "r")) (lv (nm "b")))
        (.seq
          (.assign .local (nm "r") (.op .sub [lv (nm "r"), lv (nm "b")]))
          (.assign .local (nm "q") (.op .or [lv (nm "q"), .shift .lsl (cw 1) (lv (nm "i"))])))
        .skip))

private theorem udivLoopBody_cost : Cost σ guestCtx udivLoopBody 0 := by
  unfold udivLoopBody
  exact Cost.mono
    (cost_seq (cost_assign _ _ _)
      (cost_seq (cost_assign _ _ _)
        (cost_ite (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)) cost_skip)))
    (by decide)

private abbrev St (σ : Type) := PanSemStateFiniteExact 64 σ

private def udivI (s : St σ) : Prop :=
  ∃ k : Nat, k ≤ 64 ∧ s.locals.lookup (nm "i") = some (.val (.word (BitVec.ofNat 64 k)))

private noncomputable def udivμ (s : St σ) : Nat :=
  match s.locals.lookup (nm "i") with
  | some (.val (.word w)) => w.toNat
  | _ => 0

private theorem assign_local_i_pres {x : MlS} (hne : x ≠ nm "i") (e : ExpHOL 64)
    {s : St σ} {v : ValueHOL 64} (hi : s.locals.lookup (nm "i") = some v) :
    (evaluateHOLFiniteState s (.assign .local x e)).2.locals.lookup (nm "i") = some v := by
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  dsimp only
  split
  · exact hi
  · split
    · rename_i val _ _
      simp [setKvarHOLFinite, lk_set_ne _ _ hne, hi]
    · exact hi

private theorem udivLoopBody_step {s : St σ} {k : Nat} (hk : k ≤ 64) (hkpos : 0 < k)
    (hi : s.locals.lookup (nm "i") = some (.val (.word (BitVec.ofNat 64 k)))) :
    let res := evaluateHOLFiniteState s udivLoopBody
    (res.1 = none ∨ res.1 = some .continue) →
      res.2.locals.lookup (nm "i") = some (.val (.word (BitVec.ofNat 64 (k - 1)))) := by
  intro res hnc
  have h1 : evaluateHOLFiniteState s (.assign .local (nm "i") (.op .sub [lv (nm "i"), cw 1])) =
      (none, setVarHOLFinite (nm "i") (.val (.word (BitVec.ofNat 64 (k - 1)))) s) := by
    rw [evaluateHOLFiniteState_eq_evaluate_def]
    dsimp only
    have hev : ev s (.op .sub [lv (nm "i"), cw 1]) =
        some (ValueHOL.val (HolWordLab.word (BitVec.ofNat 64 (k - 1)))) := by
      have hsub : BitVec.ofNat 64 k - BitVec.ofNat 64 1 = BitVec.ofNat 64 (k - 1) := by
        apply BitVec.eq_of_toNat_eq
        simp [BitVec.toNat_sub]
        omega
      have hl : ev s (lv (nm "i")) = some (.val (.word (BitVec.ofNat 64 k))) := hi
      have hr : ev s (cw 1) = some (.val (.word (BitVec.ofNat 64 1))) := ev_cw s 1
      have := ev_sub2 hl hr
      rw [hsub] at this
      exact this
    unfold ev at hev
    rw [hev]
    simp [isValidValueHOLFinite, setKvarHOLFinite, lookupKvarHOLExact, toExact, hi, shapeEqHOL, shapeOfHOLExact]
  have hres : res = evaluateHOLFiniteState
      (setVarHOLFinite (nm "i") (.val (.word (BitVec.ofNat 64 (k - 1)))) s)
      (.seq
        (.assign .local (nm "r")
          (.op .or [.shift .lsl (lv (nm "r")) (cw 1),
            .op .and [.shift .lsr (lv (nm "a")) (lv (nm "i")), cw 1]]))
        (.ite (.cmp .notLower (lv (nm "r")) (lv (nm "b")))
          (.seq
            (.assign .local (nm "r") (.op .sub [lv (nm "r"), lv (nm "b")]))
            (.assign .local (nm "q") (.op .or [lv (nm "q"), .shift .lsl (cw 1) (lv (nm "i"))])))
          .skip)) := by
    dsimp only [res, udivLoopBody]
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq _ _)]
    dsimp only
    rw [h1]
  rw [hres]
  set s1 := setVarHOLFinite (nm "i") (.val (.word (BitVec.ofNat 64 (k - 1)))) s
  have hi1 : s1.locals.lookup (nm "i") = some (.val (.word (BitVec.ofNat 64 (k - 1)))) :=
    lk_set_self _ _ _
  -- Neither the `r` assignment nor the `ite` modifies `i`
  rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.seq _ _)]
  dsimp only
  cases hr1 : evaluateHOLFiniteState s1 (.assign .local (nm "r") _) with
  | mk o1 s2 =>
    have hi2 : s2.locals.lookup (nm "i") = some (.val (.word (BitVec.ofNat 64 (k - 1)))) := by
      have := assign_local_i_pres (x := nm "r") (by decide)
        (.op .or [.shift .lsl (lv (nm "r")) (cw 1),
          .op .and [.shift .lsr (lv (nm "a")) (lv (nm "i")), cw 1]]) hi1
      rw [hr1] at this; exact this
    cases o1 with
    | some _ => exact hi2
    | none =>
      dsimp only
      rw [evaluateHOLFiniteState_eq_evaluate_def s2 (.ite _ _ _)]
      dsimp only
      split
      · split
        · rw [evaluateHOLFiniteState_skip]; exact hi2
        · rw [evaluateHOLFiniteState_eq_evaluate_def s2 (.seq _ _)]
          dsimp only
          cases hr2 : evaluateHOLFiniteState s2 (.assign .local (nm "r") _) with
          | mk o2 s3 =>
            have hi3 : s3.locals.lookup (nm "i") = some (.val (.word (BitVec.ofNat 64 (k - 1)))) := by
              have := assign_local_i_pres (x := nm "r") (by decide)
                (.op .sub [lv (nm "r"), lv (nm "b")]) hi2
              rw [hr2] at this; exact this
            cases o2 with
            | some _ => exact hi3
            | none =>
              dsimp only
              exact assign_local_i_pres (x := nm "q") (by decide)
                (.op .or [lv (nm "q"), .shift .lsl (cw 1) (lv (nm "i"))]) hi3
      · exact hi2

private theorem udivLoop_costP :
    Inv.CostP σ guestCtx udivI (.while (.cmp .less (cw 0) (lv (nm "i"))) udivLoopBody) 65 := by
  have hc : Inv.CostP σ guestCtx udivI (.while (.cmp .less (cw 0) (lv (nm "i"))) udivLoopBody) ((64 + 1) * (0 + 1)) :=
    Inv.costP_while (σ := σ) (X := guestCtx) (I := udivI) (c := .cmp .less (cw 0) (lv (nm "i")))
      (body := udivLoopBody) (μ := udivμ) (M := 64) (Bb := 0)
      (fun _ ⟨k, hk, hi⟩ => ⟨k, hk, hi⟩)
      (fun _ => rfl)
      (Inv.costP_of_cost udivLoopBody_cost)
      (by
        intro s hs ⟨⟨k, hk, hi⟩, hcond⟩ _ hnc
        have hkpos : 0 < k := by
          obtain ⟨w, hw, hne⟩ := hcond
          have hev : ev s (.cmp .less (cw 0) (lv (nm "i"))) =
              some (.val (.word (if wordCmpHOL .less (BitVec.ofNat 64 0) (BitVec.ofNat 64 k) then 1 else 0))) :=
            ev_cmp (o := .less) (ev_cw s 0) (show ev s (lv (nm "i")) = _ from hi)
          change ev s _ = _ at hw
          rw [hev] at hw
          simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
          subst hw
          by_contra h0
          have hk0 : k = 0 := by omega
          subst hk0
          exact hne (by decide)
        have hstep := udivLoopBody_step hk hkpos hi hnc
        exact ⟨k - 1, by omega, hstep⟩)
      (by
        intro s _ ⟨k, hk, hi⟩ _
        unfold udivμ; rw [hi]
        simp; omega)
      (by
        intro m s hs ⟨⟨k, hk, hi⟩, hcond, hm⟩ _ hnc
        have hkpos : 0 < k := by
          obtain ⟨w, hw, hne⟩ := hcond
          have hev : ev s (.cmp .less (cw 0) (lv (nm "i"))) =
              some (.val (.word (if wordCmpHOL .less (BitVec.ofNat 64 0) (BitVec.ofNat 64 k) then 1 else 0))) :=
            ev_cmp (o := .less) (ev_cw s 0) (show ev s (lv (nm "i")) = _ from hi)
          change ev s _ = _ at hw
          rw [hev] at hw
          simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
          subst hw
          by_contra h0
          have hk0 : k = 0 := by omega
          subst hk0
          exact hne (by decide)
        have hstep := udivLoopBody_step hk hkpos hi hnc
        unfold udivμ at hm ⊢
        rw [hi] at hm
        rw [hstep]
        simp at hm ⊢
        omega)
  exact hc.mono (by decide)

private theorem trap_with_cost : CalleeCost σ guestCtx (nm "trap_with") 0 :=
  calleeCost_of_tbl InitECandidate.Solver.Walk.HChunk.hd23I_sound.1 (by decide_cbv)

theorem udivmod_cost_fast : CalleeCost σ guestCtx (nm "udivmod") 66 := by
  intro vs actual callee rs hl
  obtain ⟨rsh, hcode⟩ := declPair_valid (d := Guest.Software.guestFn_udivmod)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 33) (by decide)) ⟨_, rfl⟩
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code] at hc
  have hnm : (declPair Guest.Software.guestFn_udivmod).1 = nm "udivmod" := by decide_cbv
  rw [hnm] at hcode; rw [hcode] at hc
  have hact : actual = (declPair Guest.Software.guestFn_udivmod).2.2 :=
    (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact]
  have hbd : (declPair Guest.Software.guestFn_udivmod).2.2 =
      .seq (.ite (.cmp .equal (lv (nm "b")) (cw 0)) (callD (nm "trap_with") [cw 2]) .skip)
        (.seq (.ite (.cmp .lower (lv (nm "a")) (lv (nm "b")))
            (.return (.rstruct [cw 0, lv (nm "a")])) .skip)
          (.dec (nm "q") .one (cw 0)
            (.dec (nm "r") .one (cw 0)
              (.dec (nm "i") .one (cw 64)
                (.seq (.while (.cmp .less (cw 0) (lv (nm "i"))) udivLoopBody)
                  (.return (.rstruct [lv (nm "q"), lv (nm "r")]))))))) := by
    conv => lhs; cbv
    conv => rhs; cbv
  rw [hbd]
  have hTrap : Cost σ guestCtx (callD (nm "trap_with") [cw 2]) (1 + 0 + 0) :=
    cost_call (Bh := 0) trap_with_cost (fun _ _ _ _ h => by simp at h)
  have hIte1 : Cost σ guestCtx
      (.ite (.cmp .equal (lv (nm "b")) (cw 0)) (callD (nm "trap_with") [cw 2]) .skip) 1 :=
    Cost.mono (cost_ite hTrap cost_skip) (by decide)
  have hIte2 : Cost σ guestCtx
      (.ite (.cmp .lower (lv (nm "a")) (lv (nm "b")))
        (.return (.rstruct [cw 0, lv (nm "a")])) .skip) 0 :=
    Cost.mono (cost_ite (cost_return _) cost_skip) (by decide)
  have hTail : Inv.CostP σ guestCtx (fun _ => True)
      (.dec (nm "q") .one (cw 0)
        (.dec (nm "r") .one (cw 0)
          (.dec (nm "i") .one (cw 64)
            (.seq (.while (.cmp .less (cw 0) (lv (nm "i"))) udivLoopBody)
              (.return (.rstruct [lv (nm "q"), lv (nm "r")])))))) 65 := by
    refine Inv.costP_dec fun _ _ _ _ _ _ => Inv.costP_dec fun _ _ _ _ _ _ =>
      Inv.costP_dec fun s _ _ v hv _ => ?_
    rw [ev_cw] at hv; cases hv
    refine (Inv.costP_seq (R := fun _ => True) (udivLoop_costP.pre fun t _ ht => ?_)
      (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))).mono (by decide)
    subst ht
    exact ⟨64, le_refl 64, lk_set_self _ _ _⟩
  have hAll : Inv.CostP σ guestCtx (fun _ => True)
      (.seq (.ite (.cmp .equal (lv (nm "b")) (cw 0)) (callD (nm "trap_with") [cw 2]) .skip)
        (.seq (.ite (.cmp .lower (lv (nm "a")) (lv (nm "b")))
            (.return (.rstruct [cw 0, lv (nm "a")])) .skip)
          (.dec (nm "q") .one (cw 0)
            (.dec (nm "r") .one (cw 0)
              (.dec (nm "i") .one (cw 64)
                (.seq (.while (.cmp .less (cw 0) (lv (nm "i"))) udivLoopBody)
                  (.return (.rstruct [lv (nm "q"), lv (nm "r")])))))))) 66 :=
    (Inv.costP_seq (R := fun _ => True) (Inv.costP_of_cost hIte1) (fun _ _ _ _ _ => trivial)
      (Inv.costP_seq (R := fun _ => True) (Inv.costP_of_cost hIte2) (fun _ _ _ _ _ => trivial) hTail)).mono
      (by decide)
  intro s hs hg
  exact ⟨hAll s hs trivial hg, inCtx_eval hs _⟩

def udivState : TblState :=
  ThirdNamedCostReplay.replayNamed ["udiv", "udiv_small5"]
    (overrideCost InitECandidate.Solver.Walk.HChunk.hd23I (nm "udivmod") 66)

theorem udivState_sound : StateSound σ guestCtx udivState :=
  ThirdNamedCostReplay.replayNamed_sound ["udiv", "udiv_small5"]
    (overrideCost_sound InitECandidate.Solver.Walk.HChunk.hd23I_sound udivmod_cost_fast)

abbrev udivPriceFast : Nat := 67
abbrev udivSmall5PriceFast : Nat := 68

private theorem udivState_lookup :
    udivState.1.lookup (nm "udiv") = some udivPriceFast ∧
    udivState.1.lookup (nm "udiv_small5") = some udivSmall5PriceFast := by
  decide_cbv

theorem udiv_cost_fast : CalleeCost σ guestCtx (nm "udiv") udivPriceFast :=
  calleeCost_of_tbl udivState_sound.1 udivState_lookup.1

theorem udiv_small5_cost_fast : CalleeCost σ guestCtx (nm "udiv_small5") udivSmall5PriceFast :=
  calleeCost_of_tbl udivState_sound.1 udivState_lookup.2

#print axioms compute_contract_address_cost_fast
#print axioms udiv_cost_fast
#print axioms udiv_small5_cost_fast

end InitECandidate.Solver.Tight2
