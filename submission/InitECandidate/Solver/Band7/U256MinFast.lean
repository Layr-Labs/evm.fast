import InitECandidate.Solver.MemSafe.WaveHelpers.U256Min
import InitECandidate.Solver.Band.Rules
import InitECandidate.Solver.Tight.Prim

/-!
# Tight unconditional bound for `u256_to_be_min`

`u256_to_be_min(a, out)` calls `len = u256_byte_length(a)` (returning `len ≤ 32` by
`WaveHelpers.funSpec_u256_byte_length_le`) and then loops `i = 0 .. len - 1`, calling `u256_limb`
(cost `0`). Its total cost is at most `1 + 5 + (32 + 1) * (1 + 1) = 72` (down from
`36,893,488,147,419,103,240`, a `5.12 × 10^{17}×` reduction).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Band7.U256MinFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.WaveHelpers

variable {σ : Type}

abbrev bU256Min : Nat := 1 + 5 + ((32 + 1) * ((1 + 0 + 0) + 1) + 0)

private def IMin (Ln : BitVec 64) (s : State σ) : Prop :=
  s.locals.lookup (nm "len") = some (.val (.word Ln)) ∧
    ∃ I : BitVec 64, s.locals.lookup (nm "i") = some (.val (.word I)) ∧ I.toNat ≤ Ln.toNat

private def muMin (Ln : BitVec 64) (s : State σ) : Nat :=
  match s.locals.lookup (nm "i") with
  | some (.val (.word I)) => Ln.toNat - I.toNat
  | _ => 0

private theorem umCond_lt {Ln I : BitVec 64} {s : State σ}
    (hlen : s.locals.lookup (nm "len") = some (.val (.word Ln)))
    (hi : s.locals.lookup (nm "i") = some (.val (.word I)))
    (hc : CondTrue s umCond) : I.toNat < Ln.toNat := by
  obtain ⟨v, hv, hv0⟩ := hc
  obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hv hv0
  rw [ev_lv, hi] at hx; cases hx
  rw [ev_lv, hlen] at hy; cases hy
  simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, decide_eq_true_eq, BitVec.lt_def] at hxy
  exact hxy

private theorem umLoop_cost : Cost σ guestCtx umLoop (1 + 0 + 0) := by
  unfold umLoop
  have hlimb : CalleeCost σ guestCtx (nm "u256_limb") 0 :=
    calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by decide_cbv)
  exact cost_dec (cost_decCall hlimb (cost_seq (cost_storeByte _ _) (cost_assign _ _ _)))

private theorem umLoop_steps : Steps σ (nm "i") (stepFun true) umLoop :=
  stepsB_sound (nm "i") true umLoop (by decide_cbv)

private theorem umLoop_keeps_len : Keeps σ (nm "len") umLoop :=
  keepsB_sound (nm "len") umLoop (by decide_cbv)

private theorem umLoop_while_cost {Ln : BitVec 64} (hLn : Ln.toNat ≤ 32) :
    Inv.CostP σ guestCtx (IMin Ln) (.while umCond umLoop) ((32 + 1) * ((1 + 0 + 0) + 1)) := by
  have hsucc : ∀ I : BitVec 64, I.toNat < Ln.toNat → (I + 1).toNat = I.toNat + 1 := by
    intro I hI
    rw [BitVec.toNat_add, show (1 : BitVec 64).toNat = 1 from rfl, Nat.mod_eq_of_lt (by omega)]
  refine Inv.costP_while (muMin Ln) 32 (fun _ h => h) (fun _ => rfl) (Inv.costP_of_cost umLoop_cost) ?_ ?_ ?_
  · intro s _ ⟨⟨hlen, I, hi, hle⟩, hc⟩ _ hexit
    have hlt := umCond_lt hlen hi hc
    have hi' := umLoop_steps s I hi hexit
    simp only [stepFun, if_true] at hi'
    have hlen' := umLoop_keeps_len s (by rcases hexit with h | h <;> simp [LoopExit, h])
    exact ⟨hlen'.trans hlen, I + 1, hi', by rw [hsucc I hlt]; omega⟩
  · intro s _ ⟨_, I, hi, _⟩ _
    simp only [muMin, hi]
    omega
  · intro k s _ ⟨⟨hlen, I, hi, _⟩, hc, hk⟩ _ hexit
    have hlt := umCond_lt hlen hi hc
    have hi' := umLoop_steps s I hi hexit
    simp only [stepFun, if_true] at hi'
    subst hk
    simp only [muMin, hi', hi, hsucc I hlt]
    omega

theorem u256_to_be_min_cost : CalleeCost σ guestCtx (nm "u256_to_be_min") bU256Min := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_u256_to_be_min] at hc
  have hb : actual = umBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hb]
  apply Inv.cost_of_costP_true
  unfold umBody bU256Min
  have hbl : CalleeCost σ guestCtx (nm "u256_byte_length") 5 :=
    calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by decide_cbv)
  refine Band.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hbl)
    (fun _ _ _ _ _ _ => trivial) (funSpec_u256_byte_length_le guestCtx_code) ?_
  intro s _ _ _ _ _ v st hret _ _
  obtain ⟨Ln, rfl, hLn⟩ := hret v rfl
  refine Inv.costP_dec fun s1 _ hs1 w hw _ => ?_
  subst hs1
  rw [ev_cw] at hw; cases hw
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
  refine (umLoop_while_cost hLn).pre ?_
  rintro t _ rfl
  exact ⟨by rw [lk_set_ne _ _ (by decide), lk_set_self], BitVec.ofNat 64 0, lk_set_self _ _ _, by simp⟩

#eval ("bU256Min", bU256Min)
#print axioms u256_to_be_min_cost

end InitECandidate.Solver.Band7.U256MinFast
