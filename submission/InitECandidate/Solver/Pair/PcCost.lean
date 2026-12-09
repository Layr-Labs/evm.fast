import InitECandidate.Solver.Pair.PcBody
import InitECandidate.Solver.Pair.Rule
import InitECandidate.Solver.CallLd.Walk
import InitECandidate.Solver.Band.DispPrices
import InitECandidate.Solver.Fe.EcpMul
import InitECandidate.Solver.KeyF.Fin
import InitECandidate.Solver.Improvements.FourthConditionalCallCost

/-!
# `bn254_pairing_check`: the pair loop is bounded by the memory domain

The body is walked structurally (`CallLd.costS`) over the checked opcode-replay prices
(`Band.DispPrices.prices`); the pair body's Miller-loop branch and the two point parsers are priced over the `costF`
table (`KeyF.costT`, `KeyF.tblF`), except for the pair loop `while i <+ n_pairs { var chunk = pairs + 192 i;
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

theorem mulCall {p : ProgHOL 64} (e : ∃ (k : Nat) (args : List (ExpHOL 64)),
      fstS p = .call (some (none, none)) (nm "ecp_mul") (cw k :: args) ∧ 1 ≤ k ∧ k ≤ 2) :
    Cost σ guestCtx (fstS p) (1 + 2 ^ 40 + 0) := by
  obtain ⟨k, args, e, hk1, hk2⟩ := e
  rw [e]
  apply Inv.cost_of_costP_true
  refine Inv.costP_callD InitECandidate.Solver.Fe.ecp_mul_c ?_
  intro s _ _ vs hvs _
  obtain ⟨a, r, rfl, ha, -⟩ := evs_cons_inv hvs
  rw [ev_cw] at ha
  cases ha
  refine ⟨BitVec.ofNat 64 k, rfl, ?_, ?_⟩ <;> rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)] <;> omega

private theorem infDecCall {rn : MlS} {args : List (ExpHOL 64)} {k : ProgHOL 64} {n Bf Bk : Nat}
    (hn : n < 2 ^ 64)
    (hf : Inv.CalleeCostP σ guestCtx (nm "ecp_is_inf") (KeyF.PreB 0 n) Bf)
    (hk : Cost σ guestCtx k Bk) :
    Cost σ guestCtx (.decCall rn .one (nm "ecp_is_inf") (cw n :: args) k) (1 + Bf + Bk) := by
  apply Inv.cost_of_costP_true
  refine FourthConditionalCallCost.costP_decCall hf ?_ (funSpec_true _) ?_
  · intro s _ _ vs hvs _
    obtain ⟨a, rest, rfl, ha, -⟩ := evs_cons_inv hvs
    rw [ev_cw] at ha
    cases ha
    refine ⟨BitVec.ofNat 64 n, rfl, ?_⟩
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt hn]
  · intro s hs hp vs hvs callee v st hret hctx hshape
    exact Inv.costP_of_cost hk

abbrev pairIterPrice : Nat := 2199368723593

theorem cost19Tight : Cost σ guestCtx pcS19 pairIterPrice := by
  have inf1 := KeyF.tCL_sound (σ := σ) KeyF.c112_ok (nm "ecp_is_inf") 0 1 35 (by decide_cbv)
  have inf2 := KeyF.tCL_sound (σ := σ) KeyF.c113_ok (nm "ecp_is_inf") 0 2 67 (by decide_cbv)
  have s := fun {p} {B} (h : CallLd.costS tbC p = some B) => CallLd.costS_sound (σ := σ) tbC_sound p B h
  have h41 := iteE (p := pcS41) ⟨_, rfl⟩
    (fun _ => cost_ite (KeyF.costT (p := pcS42) (B := 345352472) (by decide_cbv)) (s lskip))
  have h40 := seqE (p := pcS40) rfl (cost_seq h41 (s l40a))
  have h39 : Cost σ guestCtx pcS39 _ := infDecCall (by decide) inf2 h40
  have h38 : Cost σ guestCtx pcS38 _ := infDecCall (by decide) inf1 h39
  have h35 : Cost σ guestCtx pcS35 _ := cost_seq (s l36) h38
  have h34 : Cost σ guestCtx pcS34 _ := infDecCall (by decide) inf2 h35
  have h33 := seqE (p := pcS33) rfl (cost_seq (mulCall (p := pcS33) ⟨_, _, rfl, by decide, by decide⟩) h34)
  have h30 : Cost σ guestCtx pcS30 _ := cost_seq (s l31) h33
  have h29 : Cost σ guestCtx pcS29 _ := infDecCall (by decide) inf1 h30
  have h28 := seqE (p := pcS28) rfl (cost_seq (mulCall (p := pcS28) ⟨_, _, rfl, by decide, by decide⟩) h29)
  have h25 : Cost σ guestCtx pcS25 _ := cost_seq (s l26) h28
  have h24 : Cost σ guestCtx pcS24 _ :=
    cost_decCall (KeyF.tblF (f := nm "bn254_parse_g2") (B := 66080) (by decide_cbv)) h25
  have h21 : Cost σ guestCtx pcS21 _ := cost_seq (s l22) h24
  have h20 : Cost σ guestCtx pcS20 _ :=
    cost_decCall (KeyF.tblF (f := nm "bn254_parse_g1") (B := 49273) (by decide_cbv)) h21
  have h19 : Cost σ guestCtx pcS19 _ := cost_dec h20
  exact Cost.mono h19 (by decide +kernel)

theorem cost19 : Cost σ guestCtx pcS19 73786978494206929865 :=
  Cost.mono cost19Tight (by decide)

theorem cost18 : Cost σ guestCtx pcS18 ((2 ^ 35 + 9) * (73786978494206929865 + 1)) := by
  have hb : Cost σ guestCtx (plBody pcS21) 73786978494206929865 := cost19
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
    ((2 ^ 35 + 9) * (73786978494206929865 + 1) + c47) :=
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
  (2 ^ 35 + 9) * (73786978494206929865 + 1) + c47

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
