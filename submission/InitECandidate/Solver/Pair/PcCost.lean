import InitECandidate.Solver.Pair.PcBody
import InitECandidate.Solver.Pair.Rule
import InitECandidate.Solver.CallLd.Walk
import InitECandidate.Solver.Band.DispPrices

/-!
# `bn254_pairing_check`: the pair loop is bounded by the memory domain

The body is walked structurally (`CallLd.costS`) over the checked opcode-replay prices
(`Band.DispPrices.prices`), except for the pair loop `while i <+ n_pairs { var chunk = pairs + 192 i;
e1 = bn254_parse_g1(chunk, g1); … }`, which is bounded by `Pair.cost_while_pl`
(`(2^35 + 9)` iterations) instead of the accepted `2^64 + 1` loop rule.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Pair
open Flapjack Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

def tbC (g : MlS) : Option Nat := Band.DispPrices.prices.lookup g

theorem tbC_sound {σ : Type} : TblSound σ guestCtx tbC := by
  have h := (ThirdCombinedSmallCryptoTable.sound (σ := σ)).1
  rw [Band.DispPrices.state_prices] at h
  exact h

def fstS : ProgHOL 64 → ProgHOL 64 | .seq a _ => a | p => p
def sndS : ProgHOL 64 → ProgHOL 64 | .seq _ b => b | p => p

theorem l50 : CallLd.costS tbC (fstS pcS50) = some 76563532557211154356292889923958958971030 := by decide_cbv
theorem l51 : CallLd.costS tbC (fstS pcS51) = some 3467987885857395716842 := by decide_cbv
theorem l52 : CallLd.costS tbC (fstS pcS52) = some 127946169962272862754793812650537294784217 := by decide_cbv
theorem l53 : CallLd.costS tbC (fstS pcS53) = some 73786976294838206469 := by decide_cbv
theorem l54 : CallLd.costS tbC (sndS pcS54) = some 73786976294838206469 := by decide_cbv
theorem l55 : CallLd.costS tbC pcS55 = some 1 := by decide_cbv
theorem l46 : CallLd.costS tbC pcS46 = some 3467987885857395716842 := by decide_cbv
theorem l45 : CallLd.costS tbC pcS45 = some 6935975771714791433684 := by
  rw [pcS45]; simp only [CallLd.costS, l46]; decide_cbv
theorem l44 : CallLd.costS tbC pcS44 = some 47472142471369319908070531 := by
  rw [pcS44]; simp only [CallLd.costS, l45]; decide_cbv
theorem l43 : CallLd.costS tbC pcS43 = some 47472216258345614746277001 := by
  rw [pcS43]; simp only [CallLd.costS, l44]; decide_cbv
theorem l42 : CallLd.costS tbC pcS42 = some 47483044497116882253076182 := by
  rw [pcS42]; simp only [CallLd.costS, l43]; decide_cbv
theorem l40a : CallLd.costS tbC (sndS pcS40) = some 0 := by decide_cbv
theorem l36 : CallLd.costS tbC pcS36 = some 1 := by decide_cbv
theorem l31 : CallLd.costS tbC pcS31 = some 1 := by decide_cbv
theorem l26 : CallLd.costS tbC pcS26 = some 1 := by decide_cbv
theorem l22 : CallLd.costS tbC pcS22 = some 1 := by decide_cbv
theorem tMul : tbC (nm "ecp_mul") = some 76979664972139560975855402 := by decide_cbv
theorem tInf : tbC (nm "ecp_is_inf") = some 18446744073709551619 := by decide_cbv
theorem tG1 : tbC (nm "bn254_parse_g1") = some 258254417031933722681 := by decide_cbv
theorem tG2 : tbC (nm "bn254_parse_g2") = some 479615345916448342166 := by decide_cbv
theorem lskip : CallLd.costS tbC ProgHOL.skip = some 0 := by decide_cbv

theorem steps19 : SourceCost.stepsB (nm "i") true (plBody pcS21) = true := by decide_cbv
theorem keeps19 : SourceCost.keepsB (nm "pairs") (plBody pcS21) = true := by decide_cbv

section
variable {σ : Type}

theorem seqE {p a q : ProgHOL 64} {B : Nat} (e : p = .seq a q) (h : Cost σ guestCtx (.seq a q) B) :
    Cost σ guestCtx p B := e ▸ h

theorem iteE {p a b : ProgHOL 64} {B : Nat} (e : ∃ c, p = .ite c a b)
    (h : ∀ c, Cost σ guestCtx (.ite c a b) B) : Cost σ guestCtx p B := by
  obtain ⟨c, e⟩ := e; exact e ▸ h c

theorem mulCall {p : ProgHOL 64} (e : ∃ args, fstS p = .call (some (none, none)) (nm "ecp_mul") args) :
    Cost σ guestCtx (fstS p) (1 + 76979664972139560975855402 + 0) := by
  obtain ⟨args, e⟩ := e
  rw [e]
  exact cost_call (tbC_sound _ _ tMul) (fun _ _ _ _ h => by cases h)

theorem cost19 : Cost σ guestCtx pcS19 201443186098135247425058321 := by
  have s := fun {p} {B} (h : CallLd.costS tbC p = some B) => CallLd.costS_sound (σ := σ) tbC_sound p B h
  have h41 := iteE (p := pcS41) ⟨_, rfl⟩ (fun _ => cost_ite (s l42) (s lskip))
  have h40 := seqE (p := pcS40) rfl (cost_seq h41 (s l40a))
  have h39 : Cost σ guestCtx pcS39 _ := cost_decCall (tbC_sound _ _ tInf) h40
  have h38 : Cost σ guestCtx pcS38 _ := cost_decCall (tbC_sound _ _ tInf) h39
  have h35 : Cost σ guestCtx pcS35 _ := cost_seq (s l36) h38
  have h34 : Cost σ guestCtx pcS34 _ := cost_decCall (tbC_sound _ _ tInf) h35
  have h33 := seqE (p := pcS33) rfl (cost_seq (mulCall (p := pcS33) ⟨_, rfl⟩) h34)
  have h30 : Cost σ guestCtx pcS30 _ := cost_seq (s l31) h33
  have h29 : Cost σ guestCtx pcS29 _ := cost_decCall (tbC_sound _ _ tInf) h30
  have h28 := seqE (p := pcS28) rfl (cost_seq (mulCall (p := pcS28) ⟨_, rfl⟩) h29)
  have h25 : Cost σ guestCtx pcS25 _ := cost_seq (s l26) h28
  have h24 : Cost σ guestCtx pcS24 _ := cost_decCall (tbC_sound _ _ tG2) h25
  have h21 : Cost σ guestCtx pcS21 _ := cost_seq (s l22) h24
  have h20 : Cost σ guestCtx pcS20 _ := cost_decCall (tbC_sound _ _ tG1) h21
  have h19 : Cost σ guestCtx pcS19 _ := cost_dec h20
  exact Cost.mono h19 (by omega)

theorem cost18 : Cost σ guestCtx pcS18 ((2 ^ 35 + 9) * (201443186098135247425058321 + 1)) := by
  have hb : Cost σ guestCtx (plBody pcS21) 201443186098135247425058321 := cost19
  exact cost_while_pl hb steps19 keeps19

theorem cost54 : Cost σ guestCtx pcS54 (0 + 73786976294838206469) := by
  have e : pcS54 = .seq (fstS pcS54) (sndS pcS54) := rfl
  have hs : Cost σ guestCtx (fstS pcS54) 0 := by simp only [fstS, pcS54]; exact cost_store _ _
  rw [e]; exact cost_seq hs (CallLd.costS_sound tbC_sound _ _ l54)

theorem seqF {p q : ProgHOL 64} {A B : Nat} (e : p = .seq (fstS p) q)
    (ha : CallLd.costS tbC (fstS p) = some A) (hq : Cost σ guestCtx q B) : Cost σ guestCtx p (A + B) := by
  rw [e]; exact cost_seq (CallLd.costS_sound tbC_sound _ _ ha) hq

abbrev c47 : Nat := max (76563532557211154356292889923958958971030 + (3467987885857395716842 +
  (127946169962272862754793812650537294784217 + (73786976294838206469 + (0 + 73786976294838206469))))) 0 + 1

theorem cost47 : Cost σ guestCtx pcS47 c47 := by
  have h53 := seqF (σ := σ) (p := pcS53) rfl l53 cost54
  have h52 := seqF (p := pcS52) rfl l52 h53
  have h51 := seqF (p := pcS51) rfl l51 h52
  have h50 := seqF (p := pcS50) rfl l50 h51
  have h49 := iteE (σ := σ) (p := pcS49) ⟨_, rfl⟩
    (fun _ => cost_ite h50 (CallLd.costS_sound tbC_sound _ _ lskip))
  exact cost_dec (cost_seq h49 (CallLd.costS_sound tbC_sound _ _ l55))

theorem cost16 : Cost σ guestCtx pcS16
    ((2 ^ 35 + 9) * (201443186098135247425058321 + 1) + c47) :=
  cost_dec (cost_seq cost18 cost47)

theorem leafFe (a : MlS) : CallLd.costS tbC
    (ProgHOL.call (some (none, none)) (nm "fe_set_one") [(cw 12), ExpHOL.var .local a]) =
    some 73786976294838206470 := by
  decide_cbv

theorem leafInit : CallLd.costS tbC (ProgHOL.call (some (none, none)) (nm "bn254_init") []) = some 7 := by
  decide_cbv

theorem alloc2 : tbC (nm "alloc") = some 2 := by decide_cbv
theorem mark0 : tbC (nm "heap_mark") = some 0 := by decide_cbv

abbrev pcInner : Nat :=
  (2 ^ 35 + 9) * (201443186098135247425058321 + 1) + c47

theorem cost13 : Cost σ guestCtx pcS13 (73786976294838206470 + (73786976294838206470 + pcInner)) :=
  cost_seq (CallLd.costS_sound tbC_sound _ _ (leafFe _))
    (cost_seq (CallLd.costS_sound tbC_sound _ _ (leafFe _)) (cost_dec cost16))

theorem cost2 : Cost σ guestCtx pcS2
    (11 * 3 + (73786976294838206470 + (73786976294838206470 + pcInner))) := by
  have a := tbC_sound (σ := σ) _ _ alloc2
  have h : Cost σ guestCtx pcS2 (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (73786976294838206470 + (73786976294838206470 + pcInner))))))))))))) :=
    cost_decCall a (cost_decCall a (cost_decCall a (cost_decCall a (cost_decCall a (cost_decCall a
      (cost_decCall a (cost_decCall a (cost_decCall a (cost_decCall a (cost_decCall a cost13))))))))))
  exact Cost.mono h (by omega)

theorem cost0 : Cost σ guestCtx pcS0
    (7 + (1 + 0 + (11 * 3 + (73786976294838206470 + (73786976294838206470 + pcInner))))) :=
  cost_seq (CallLd.costS_sound tbC_sound _ _ leafInit)
    (cost_decCall (tbC_sound _ _ mark0) cost2)

end

abbrev pcPrice : Nat := 7 + (1 + 0 + (11 * 3 + (73786976294838206470 + (73786976294838206470 + pcInner))))

theorem pc_cost {σ : Type} : CalleeCost σ guestCtx (nm "bn254_pairing_check") pcPrice := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_pcB] at h
  have : actual = pcS0 := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact cost0

#print axioms pc_cost

end InitECandidate.Solver.Pair
