import InitECandidate.Solver.Copy.Tail
import InitECandidate.Solver.Walk.HP23H
import InitECandidate.Solver.Improvements.ThirdNamedCostReplay

/-!
# Copy path costs in frame completion and opcode dispatch

After the 32-byte loop exits, its failed guard is a barrier for the aligned
8-byte loop. Even with modular addresses, the fourth guard would be that same
failed guard. The unaligned branch has just one full 8-byte loop. Both
branches leave at most seven iterations for the final byte loop.
-/
set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.M6.CopyPath
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.CopyS InitECandidate.Solver.MemSafe.Helpers
open InitECandidate.Solver.Walk.HChunk
open AcceptedCostOverrideRules

variable {σ : Type}

/-- Price the suffix separately on each branch of a conditional. -/
private theorem branch_seq {P : PanSemStateFiniteExact 64 σ → Prop} {c : ExpHOL 64}
    {a b rest : ProgHOL 64} {A B : Nat}
    (ha : Inv.CostP σ guestCtx P (.seq a rest) A)
    (hb : Inv.CostP σ guestCtx P (.seq b rest) B) :
    Inv.CostP σ guestCtx P (.seq (.ite c a b) rest) (max A B) := by
  intro s hs hp
  have he : evaluateHOLFiniteState s (.ite c a b) = evaluateHOLFiniteState s a ∨
      evaluateHOLFiniteState s (.ite c a b) = evaluateHOLFiniteState s b ∨
      evaluateHOLFiniteState s (.ite c a b) = (some .error, s) := by
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite c a b)]
    dsimp only
    split
    · split
      · exact Or.inr (Or.inl rfl)
      · exact Or.inl rfl
    · exact Or.inr (Or.inr rfl)
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq _ _)]
  dsimp only
  rcases he with h | h | h <;> rw [h]
  · have ha' := ha.mono (Nat.le_max_left A B) s hs hp
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq a rest)] at ha'
    exact ha'
  · have hb' := hb.mono (Nat.le_max_right A B) s hs hp
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq b rest)] at hb'
    exact hb'
  · intro _
    exact Nat.le_add_right _ _

/-- The aligned branch exits with the 8-byte guard false. The following
unaligned 8-byte loop therefore consumes no ticks on that branch. -/
private theorem skip_eight (b : ProgHOL 64) :
    Inv.CostP σ guestCtx (fun t => ev t (geK nN iN 8) = some (.val (.word 0)))
      (.while (geK nN iN 8) b) 0 := by
  intro s _ h _
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.while _ _)]
  dsimp only
  classical
  change s.evalHOLFinite (geK nN iN 8) = some (.val (.word 0)) at h
  rw [h]
  simp

/-- A successful step shifts all future guards down by one. There is no
assumption on the length word or on overflow of the offset. -/
private def room (i n : BitVec 64) : Nat :=
  if n < i + 8#64 then 0 else if n < i + 16#64 then 1 else if n < i + 24#64 then 2 else 3

private def blocked (i n : BitVec 64) : Prop :=
  n < i + 8#64 ∨ n < i + 16#64 ∨ n < i + 24#64 ∨ n < i + 32#64

private theorem shift {i n : BitVec 64} (stop : blocked i n) (go : ¬ n < i + 8#64) :
    blocked (i + 8#64) n ∧ room (i + 8#64) n < room i n := by
  unfold blocked at stop
  unfold blocked room
  simp only [BitVec.add_assoc, show (8#64 + 8#64) = 16#64 by decide,
    show (8#64 + 16#64) = 24#64 by decide, show (8#64 + 24#64) = 32#64 by decide]
  rcases stop with h|h|h|h
  · contradiction
  · simp [h, go]
  · by_cases h16 : n < i + 16#64 <;> simp [h, h16, go]
  · by_cases h16 : n < i + 16#64 <;> by_cases h24 : n < i + 24#64 <;> simp [h, h16, h24, go]

private def left (s : PanSemStateFiniteExact 64 σ) : Nat :=
  match s.locals.lookup iN, s.locals.lookup nN with
  | some (.val (.word i)), some (.val (.word n)) => room i n
  | _, _ => 0

private def nearEnd (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ i n : BitVec 64, s.locals.lookup iN = some (.val (.word i)) ∧
    s.locals.lookup nN = some (.val (.word n)) ∧ blocked i n

private theorem barrier (st : List (SK × Nat × ExpHOL 64)) :
    Hoare σ guestCtx (fun _ => True) (.while (geK nN iN 32) (blk dN iN 32 st))
      (fun r t => r = none → nearEnd t) := by
  have hexit : Hoare σ guestCtx (fun _ => True) (.while (geK nN iN 32) (blk dN iN 32 st))
      (fun r t => r = none → ev t (geK nN iN 32) = some (.val (.word 0))) := by
    refine hoare_while (fun _ _ => trivial) ?_ (fun s _ _ h _ => h)
    intro s _ _ _
    refine ⟨fun _ => trivial, fun _ => trivial, fun h => absurd h (noBrk_blk 32 st s), fun v h hn => ?_⟩
    rw [h] at hn; cases hn
  refine hoare_post hexit (fun r t _ _ h hr => ?_)
  obtain ⟨n, y, hn, hy, hny⟩ := cmp_false (h hr)
  rw [ev_lv] at hn
  obtain ⟨i, b, hi, hb, hib⟩ := Spec.Mpt.Leaves.ev_add2_inv' hy
  rw [ev_lv] at hi
  rw [ev_cw] at hb
  cases hb
  simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hib
  subst hib
  refine ⟨i, n, hi, hn, Or.inr (Or.inr (Or.inr ?_))⟩
  simpa [Flapjack.Compiler.Encoders.Asm.wordCmpHOL] using hny

private theorem eight_ok {i n : BitVec 64} {s : PanSemStateFiniteExact 64 σ}
    (hi : s.locals.lookup iN = some (.val (.word i)))
    (hn : s.locals.lookup nN = some (.val (.word n))) (hg : CondTrue s (geK nN iN 8)) :
    ¬ n < i + 8#64 := by
  obtain ⟨v, hv, hv0⟩ := hg
  obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hv hv0
  rw [ev_lv, hn] at hx; cases hx
  rw [ev_add2 (show ev s (lv iN) = some (.val (.word i)) by rw [ev_lv]; exact hi) (ev_cw s 8)] at hy
  cases hy
  simpa [Flapjack.Compiler.Encoders.Asm.wordCmpHOL] using hxy

private theorem aligned_eight (st : List (SK × Nat × ExpHOL 64)) :
    Inv.CostP σ guestCtx nearEnd (.while (geK nN iN 8) (blk dN iN 8 st)) (3 * (0 + 1)) := by
  have step : ∀ s : PanSemStateFiniteExact 64 σ, nearEnd s → CondTrue s (geK nN iN 8) →
      ((evaluateHOLFiniteState s (blk dN iN 8 st)).1 = none ∨
        (evaluateHOLFiniteState s (blk dN iN 8 st)).1 = some .continue) →
      nearEnd (evaluateHOLFiniteState s (blk dN iN 8 st)).2 ∧
        left (evaluateHOLFiniteState s (blk dN iN 8 st)).2 < left s := by
    intro s ⟨i, n, hi, hn, hs⟩ hg hr
    have hstep := blk_steps (σ := σ) 8 st s i hi hr
    have hkeep := keeps_blk_n (σ := σ) 8 st s (by rcases hr with h|h <;> simp [LoopExit, h])
    have h := shift hs (eight_ok hi hn hg)
    refine ⟨⟨i + 8#64, n, hstep, hkeep.trans hn, h.1⟩, ?_⟩
    simp only [left, hi, hn, hstep, hkeep]; exact h.2
  refine AcceptedExactWhileCost.costP_while_exact left 3 (fun s h => h) (fun s => rfl)
    (Inv.costP_of_cost (block_zero st)) ?_ ?_ ?_ ?_
  · intro s _ ⟨h, hg⟩ _ hr
    exact (step s h hg hr).1
  · intro s _ ⟨i, n, hi, hn, _⟩ _
    simp only [left, hi, hn, room]
    split_ifs <;> decide
  · intro s _ ⟨i, n, hi, hn, _⟩ hg
    have hgo := eight_ok hi hn hg
    simp only [left, hi, hn, room, if_neg hgo]
    split_ifs <;> decide
  · intro k s _ ⟨h, hg, hk⟩ _ hr
    rw [← hk]; exact (step s h hg hr).2

def copyPathPrice : Nat := sK 8 + 7

theorem memcpy_paths : CalleeCost σ guestCtx (nm "memcpy") copyPathPrice := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, MemSafe.Helpers.code_memcpy] at hc
  have body : actual = memcpyBody := (congrArg (fun entry => entry.2.1) (Option.some.inj hc)).symm
  rw [body]
  unfold memcpyBody memSkel
  refine cost_dec (Inv.cost_of_costP_true (Inv.CostP.mono
    (branch_seq (A := sK 32 + 3 + (0 + (7 + 0))) (B := 0 + (sK 8 + (7 + 0))) ?_ ?_) (by decide)))
  · refine Inv.costP_seq (R := fun t => ev t (geK nN iN 8) = some (.val (.word 0)))
      (Ba := sK 32 + 3) (Bb := 0 + (7 + 0))
      (Inv.costP_seq (R := nearEnd) (Ba := sK 32) (Bb := 3)
        (Inv.costP_of_cost (loop_costG (by decide) (by decide) (fun t _ h => first_read h) (by decide)))
        (barrier _) (aligned_eight _)) ?_
      (Inv.costP_seq (R := CopyS.TI) (skip_eight _)
        (hoare_conseq (l3_exit _) (fun _ _ _ => trivial)
          (fun _ _ _ _ h hr => ti_of_exit (h hr)))
        (Inv.costP_seq (R := fun _ => True) ((tail_cost _).mono (by decide))
          (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))))
    exact hoare_seq (R := fun _ _ => True) (fun _ _ _ _ => trivial)
      (fun _ _ _ hn _ _ h => absurd h hn) (l3_exit _)
  · exact Inv.costP_of_cost (cost_seq cost_skip
      (tail2_cost _ _ (fun t _ h => first_read h) (by decide)))

private def calls := ["buffer_read", "copy_from_buffer", "op_calldatacopy", "op_codecopy", "op_mcopy"]
def table := replay (ThirdNamedCostReplay.entries calls) (overrideCost hd23H (nm "memcpy") copyPathPrice)

theorem table_sound : StateSound σ guestCtx table :=
  replay_sound guestCtx_code guestCtx_bounded _ (ThirdNamedCostReplay.entries_installed calls) _ (overrideCost_sound hd23H_sound memcpy_paths)

/-- Reprice only the three expensive copy opcodes. -/
def priced := overrideCost (overrideCost (overrideCost hd23H
  (nm "op_mcopy") 27917287536) (nm "op_codecopy") 33285996635)
  (nm "op_calldatacopy") 33285996635

private def copyEntries : List (MlS × Nat) :=
  [(nm "op_mcopy", 27917287536), (nm "op_codecopy", 33285996635),
    (nm "op_calldatacopy", 33285996635)]

private theorem entries : copyEntries.all (fun z => table.1.lookup z.1 == some z.2) = true := by
  decide_cbv

private theorem copyCost {f : MlS} {b : Nat} (h : (f, b) ∈ copyEntries) :
    CalleeCost σ guestCtx f b :=
  calleeCost_of_tbl (table_sound (σ := σ)).1 (beq_iff_eq.mp (List.all_eq_true.mp entries (f,b) h))

theorem priced_sound : StateSound σ guestCtx priced :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound hd23H_sound
    (copyCost (by decide))) (copyCost (by decide))) (copyCost (by decide))

end InitECandidate.Solver.M6.CopyPath
