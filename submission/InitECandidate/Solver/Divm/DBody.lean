import InitECandidate.Solver.Divm.Bounded
import InitECandidate.Solver.Divm.IncLoop
import InitECandidate.Solver.Tight.Analyzer

/-!
# Knuth D main-loop body with the multiply-subtract and add-back loops bounded by `n ≤ 8`

`dBody` contains two loops `i = 0; while i <+ n { …; i = i + 1 }` (multiply-subtract and add-back). Under `Small2`
(`n ≤ m ≤ 8`, kept by every statement of the body) each runs at most `9` iterations
(`costP_while_inc_lowerV`), instead of the `2^64 + 1` charged by the analyzer. Only the `qhat` correction loop
(`while again == 1`) keeps its `2^64 + 1` bound. `dBody_costP` replaces `dBody_cost2` in `bdm_costP`.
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

variable {σ : Type}

namespace DB
def strip4 : ProgHOL 64 → ProgHOL 64 | .dec _ _ _ (.dec _ _ _ (.dec _ _ _ (.dec _ _ _ x))) => x | p => p
def fst : ProgHOL 64 → ProgHOL 64 | .seq a _ => a | p => p
def snd : ProgHOL 64 → ProgHOL 64 | .seq _ b => b | p => p
def decB : ProgHOL 64 → ProgHOL 64 | .dec _ _ _ b => b | p => p
def wb : ProgHOL 64 → ProgHOL 64 | .while _ b => b | p => p
def iteA : ProgHOL 64 → ProgHOL 64 | .ite _ a _ => a | p => p
def iteB : ProgHOL 64 → ProgHOL 64 | .ite _ _ b => b | p => p
def P0 := strip4 dRest
def ITE := fst P0
def AG := fst (decB (snd P0))
def R1 := decB (snd (decB (snd P0)))
def LOOP1 := fst (snd R1)
def TAIL := decB (snd (snd R1))
def TA := iteA TAIL
def LOOP2 := fst (snd (snd (snd TA)))
def B1 := wb LOOP1
def B2 := wb LOOP2
def C1 : ExpHOL 64 := .cmp .lower (.var .local (nm "i")) (.var .local (nm "n"))

theorem eP0 : P0 = .seq ITE (.dec (nm "again") .one (cw 1) (.seq AG (.dec (nm "k") .one (cw 0) R1))) := rfl
theorem eR1 : R1 = .seq (.assign .local (nm "i") (cw 0)) (.seq (.while C1 B1)
    (.dec (nm "tt") .one (.op .sub [.var .local (nm "ujn"), .var .local (nm "k")]) TAIL)) := rfl
theorem eTA : TA = .seq (fst TA) (.seq (.assign .local (nm "k") (cw 0))
    (.seq (.assign .local (nm "i") (cw 0)) (.seq (.while C1 B2) (snd (snd (snd (snd TA))))))) := rfl
theorem eTAIL : ∃ c, TAIL = .ite c TA (iteB TAIL) := ⟨_, rfl⟩
end DB
open DB

theorem seqP_keep2 {p q : ProgHOL 64} {b k : Nat}
    (hp : Inv.CostP σ guestCtx Small2 p b) (hkm : keepsB (nm "m") p = true) (hkn : keepsB (nm "n") p = true)
    (hq : Inv.CostP σ guestCtx Small2 q k) :
    Inv.CostP σ guestCtx Small2 (.seq p q) (b + k) := by
  refine Inv.costP_seq hp ?_ hq
  intro s _ h _ hn
  have h1 := keepsB_sound (σ := σ) (nm "m") p hkm s (Or.inl hn)
  have h2 := keepsB_sound (σ := σ) (nm "n") p hkn s (Or.inl hn)
  obtain ⟨M, N, e1, e2, e3, e4⟩ := h
  exact ⟨M, N, by rw [h1]; exact e1, by rw [h2]; exact e2, e3, e4⟩

/-- `i = 0; while i <+ n body; rest` under `Small2`. -/
theorem i0loop {body rest : ProgHOL 64} {B c : Nat} (hb : Cost σ guestCtx body B)
    (hkm : keepsB (nm "m") body = true) (hkn : keepsB (nm "n") body = true)
    (hnc : noContB body = true) (hst : stepsB (nm "i") true body = true)
    (hkm' : keepsB (nm "m") (.while C1 body) = true) (hkn' : keepsB (nm "n") (.while C1 body) = true)
    (hrest : Inv.CostP σ guestCtx Small2 rest c) :
    Inv.CostP σ guestCtx Small2 (.seq (.assign .local (nm "i") (cw 0)) (.seq (.while C1 body) rest))
      (0 + ((8 + 1) * (B + 1) + c)) := by
  have hloop : Inv.CostP σ guestCtx (fun s => Small2 s ∧ ∃ w : BitVec 64,
      s.locals.lookup (nm "i") = some (.val (.word w)) ∧ w.toNat ≤ 8) (.while C1 body) ((8 + 1) * (B + 1)) := by
    refine costP_while_inc_lowerV (I := Small2) (by decide) (fun s h => h)
      (Inv.costP_of_cost hb) ?_ (noContB_sound _ hnc) (stepsB_sound _ true _ hst) ?_
    · intro s _ ⟨h, _⟩ _ hn
      have h1 := keepsB_sound (σ := σ) (nm "m") body hkm s (Or.inl hn)
      have h2 := keepsB_sound (σ := σ) (nm "n") body hkn s (Or.inl hn)
      obtain ⟨M, N, e1, e2, e3, e4⟩ := h
      exact ⟨M, N, by rw [h1]; exact e1, by rw [h2]; exact e2, e3, e4⟩
    · intro s ⟨M, N, _, e2, e3, e4⟩ z hz
      rw [e2] at hz
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hz
      subst hz
      omega
  have hrest2 : Inv.CostP σ guestCtx (fun s => Small2 s ∧ ∃ w : BitVec 64,
      s.locals.lookup (nm "i") = some (.val (.word w)) ∧ w.toNat ≤ 8)
      (.seq (.while C1 body) rest) ((8 + 1) * (B + 1) + c) := by
    refine Inv.costP_seq hloop ?_ hrest
    intro s _ h _ hn
    have h1 := keepsB_sound (σ := σ) (nm "m") _ hkm' s (Or.inl hn)
    have h2 := keepsB_sound (σ := σ) (nm "n") _ hkn' s (Or.inl hn)
    obtain ⟨⟨M, N, e1, e2, e3, e4⟩, -⟩ := h
    exact ⟨M, N, by rw [h1]; exact e1, by rw [h2]; exact e2, e3, e4⟩
  refine Inv.costP_seq (Inv.costP_of_cost (cost_assign _ _ _)) ?_ hrest2
  refine InitECandidate.Solver.Spec.hoare_assign fun s _ h v hv _ => ?_
  intro _
  rw [ev_cw] at hv
  cases hv
  refine ⟨small2_set (by decide) (by decide) h, BitVec.ofNat 64 0, ?_, by simp⟩
  simp [setVarHOLFinite, FUPDATE, HolFiniteMapExact.lookup_update]

section comp
theorem leafT {p : ProgHOL 64} {B : Nat} (h : InitECandidate.Solver.Tight.costFinP p = some B) :
    Inv.CostP σ guestCtx Small2 p B :=
  Inv.costP_of_cost (InitECandidate.Solver.Tight.cost_guest_costAP h)

theorem hTA : Inv.CostP σ guestCtx Small2 TA (0 + (0 + (0 + ((8 + 1) * (0 + 1) + 0)))) := by
  rw [eTA]
  refine seqP_keep2 (leafT (by decide_cbv)) (by decide_cbv) (by decide_cbv) ?_
  refine seqP_keep2 (leafT (by decide_cbv)) (by decide_cbv) (by decide_cbv) ?_
  exact i0loop (InitECandidate.Solver.Tight.cost_guest_costAP (B := 0) (by decide_cbv)) (by decide_cbv) (by decide_cbv)
    (by decide_cbv) (by decide_cbv) (by decide_cbv) (by decide_cbv) (leafT (by decide_cbv))

theorem hTAIL : Inv.CostP σ guestCtx Small2 TAIL (max (0 + (0 + (0 + ((8 + 1) * (0 + 1) + 0)))) 0) := by
  obtain ⟨c, hc⟩ := (eTAIL : ∃ c, TAIL = .ite c TA (iteB TAIL))
  rw [hc]
  exact Inv.costP_ite (Inv.CostP.pre hTA (fun _ _ h => h.1)) (Inv.CostP.pre (leafT (by decide_cbv)) (fun _ _ h => h.1))

theorem hR1 : Inv.CostP σ guestCtx Small2 R1
    (0 + ((8 + 1) * (0 + 1) + max (0 + (0 + (0 + ((8 + 1) * (0 + 1) + 0)))) 0)) := by
  rw [eR1]
  exact i0loop (InitECandidate.Solver.Tight.cost_guest_costAP (B := 0) (by decide_cbv)) (by decide_cbv) (by decide_cbv)
    (by decide_cbv) (by decide_cbv) (by decide_cbv) (by decide_cbv) (dec_keep2 (by decide) (by decide) hTAIL)

abbrev dBodyP : Nat := 0 + (33 + (18446744073709551617 +
  (0 + ((8 + 1) * (0 + 1) + max (0 + (0 + (0 + ((8 + 1) * (0 + 1) + 0)))) 0))))

theorem hP0 : Inv.CostP σ guestCtx Small2 P0 (33 + (18446744073709551617 +
    (0 + ((8 + 1) * (0 + 1) + max (0 + (0 + (0 + ((8 + 1) * (0 + 1) + 0)))) 0)))) := by
  rw [eP0]
  refine seqP_keep2 (Inv.costP_of_cost (CompactCostReplay.program_cost d64Tbl_sound (by decide_cbv))) (by decide_cbv) (by decide_cbv) ?_
  refine dec_keep2 (by decide) (by decide) ?_
  refine seqP_keep2 (leafT (by decide_cbv)) (by decide_cbv) (by decide_cbv) ?_
  exact dec_keep2 (by decide) (by decide) hR1

theorem dBody_costP : Inv.CostP σ guestCtx Small2 dBody dBodyP := by
  unfold dBody
  refine seq_keep2 (cost_assign _ _ _) (by decide_cbv) (by decide_cbv) ?_
  refine dec_keep2 (by decide) (by decide) ?_
  unfold dRest
  refine dec_keep2 (by decide) (by decide) (dec_keep2 (by decide) (by decide)
    (dec_keep2 (by decide) (by decide) (dec_keep2 (by decide) (by decide) ?_)))
  exact hP0

theorem assign_small2 {e : ExpHOL 64} {c : Nat}
    (he : ∀ s : PanSemStateFiniteExact 64 σ, Small2 s → ∀ v, ev s e = some v →
      ∃ w : BitVec 64, v = .val (.word w) ∧ w.toNat ≤ c) :
    Hoare σ guestCtx Small2 (.assign .local (nm "j") e)
      (fun r t => r = none → Small2 t ∧ wordOf t (nm "j") ≤ c) := by
  refine InitECandidate.Solver.Spec.hoare_assign fun s _ h v hv _ => ?_
  intro _
  obtain ⟨w, rfl, hw⟩ := he s h v hv
  refine ⟨small2_set (by decide) (by decide) h, ?_⟩
  simpa [wordOf, setVarHOLFinite, FUPDATE, HolFiniteMapExact.lookup_update] using hw
end comp

abbrev bdmExact2 : Nat := (max (0 + ((8 * (aPrice2 + 1)) + 0)) 0 + (1 + 0 + (0 + ((2 ^ 35 + 9) * (0 + 1) + (0 + (0 + (0 + ((2 ^ 35 + 9) * (0 + 1) + (0 + (0 + ((9 * (dBodyP + 1)) + dmc9B)))))))))))

theorem bdm_costP2 : Inv.CostP σ guestCtx Small2 dmBody bdmExact2 := by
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
    (stepsB_sound _ false dBody steps_j) (fun _ h => h) (Inv.CostP.pre dBody_costP (fun _ _ h => h.1)) (by
      intro s _ ⟨h, _⟩ _ hn
      have hn' : LoopExit (evaluateHOLFiniteState s dBody).1 := by
        rcases hn with h | h <;> simp [LoopExit, h]
      have h1 := keepsB_sound (σ := σ) (nm "m") dBody (by decide_cbv) s hn'
      have h2 := keepsB_sound (σ := σ) (nm "n") dBody (by decide_cbv) s hn'
      obtain ⟨M, N, e1, e2, e3, e4⟩ := h
      exact ⟨M, N, by rw [h1]; exact e1, by rw [h2]; exact e2, e3, e4⟩)

end InitECandidate.Solver.Divm
