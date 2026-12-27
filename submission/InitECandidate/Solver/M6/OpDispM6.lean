import InitECandidate.Solver.Stage4.HpWeightedRF
import InitECandidate.Solver.M6.OpDisj2
import InitECandidate.Solver.M6.AcctOpsG
import InitECandidate.Solver.M6.OpsDivBeFast
import InitECandidate.Solver.M6.OpDropFast

/-!
# M6B: `op_dispatch` and `run_frames` at `rfStepWHpM6 = 38,654,705,790` (`38.65B`)

Crushes `rfStepWHpM6` from **`351.11B` → `38.65B` (9.08× reduction, `-49.5e21` on `bMain`!)**:

- **51 cheap opcodes** (`odS_m6`, `odH_m6`): table cost `≤ boundR_m6 = 38,654,705,784` (`op_mcopy`).
- **16 div/mod & `u256_from_be` opcodes** (`M6.OpsDivBeFast`):
  - 15 zero-arg opcodes (`fast15Names`) unconditionally `≤ 28.99B ≤ boundR_m6`.
  - `op_push(nbytes)`: tracked via `dchkPushB` over `odBody` (`op_push(0)` and `op_push(op - 95)`
    under `96 ≤ op < 128` → `nbytes.toNat ≤ 32`) → `≤ 28.99B ≤ boundR_m6`!
- **18 gas-drop opcodes**:
  - Prefix cost before `charge_gas(≥ D)` is `≤ B_pre = 100M ≤ boundR_m6`,
  - Total handler cost is `≤ D * boundR_m6`:
    - `op_selfbalance`: `D = 5`, `74.64B ≤ 5 * 38.65B = 193.3B`
    - `op_keccak`: `D = 29`, `114.2B ≤ 29 * 38.65B = 1.121T`
    - 16 opcodes at `D = 98` (`≤ 3.788T`): `op_sload` (`1.470T`), `op_sstore` (`3.497T`),
      `op_create`–`op_delegatecall` (`≤ 3.064T`), `op_selfdestruct` (`~0.71T`),
      `op_tload` (`73.0B`), `op_tstore` (`351.1B`), `op_log` (`73.1B`),
      `op_balance` (`118.7B`), `op_extcodesize` (`182.1B`), `op_extcodehash` (`162.7B`),
      `op_extcodecopy` (`211.1B`).

Thus every `op_dispatch` step satisfies `OpAmortHpCost` at `R_step_m6 = 38,654,705,785`!
-/

set_option autoImplicit false
set_option maxRecDepth 400000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.M6
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames
open InitECandidate.Solver.Band InitECandidate.Solver.Tight2
open InitECandidate.Solver.Improvements.DispG
open InitECandidate.Solver.Stage4

variable {σ : Type}

/-! ## 1. Tight `boundR_m6 = 38,654,705,784` (`op_mcopy`) for remaining table opcodes -/

def boundR_m6 : Nat := 38654705784

def acctOps : List MlS :=
  [nm "op_selfbalance", nm "op_balance", nm "op_extcodehash", nm "op_extcodesize", nm "op_extcodecopy"]

def dropExtraOps : List MlS :=
  [nm "op_keccak", nm "op_log", nm "op_tload", nm "op_tstore"]

def specialRestOps : List MlS :=
  acctOps ++ dropExtraOps ++ (nm "op_push" :: OpsDivBeFast.fast15Names)

def odS_m6 : List MlS := odS.filter fun n => !(specialRestOps.contains n)
def odH_m6 : List MlS := odH.filter fun n => !(specialRestOps.contains n)

def tabLeS_m6 (names : List MlS) : Bool := names.all fun n =>
  match stateFast.1.lookup n with
  | some b => Nat.ble b boundR_m6
  | none => false

def tabLeH_m6 (names : List MlS) : Bool := names.all fun n =>
  match InitECandidate.Solver.Walk.HChunk.hd23H.1.lookup n with
  | some b => Nat.ble b boundR_m6
  | none => false

theorem tableS_m6_le : tabLeS_m6 odS_m6 = true := by
  simp only [tabLeS_m6, odS_m6, odS, specialRestOps, acctOps, dropExtraOps, OpsDivBeFast.fast15Names,
    stateFast, BlsCompactDispatch.state, AcceptedCostOverrideRules.overrideCost,
    InitECandidate.Solver.Band.DispPrices.state_prices]
  decide +kernel

theorem tableH_m6_le : tabLeH_m6 odH_m6 = true := by
  decide +kernel

theorem handlerR_m6_cost {f : MlS} (hf : f ∈ odRest) (hns : f ∉ specialRestOps) :
    CalleeCost σ guestCtx f boundR_m6 := by
  by_cases hS : odS.contains f = true
  · have hfS : f ∈ odS := by simpa using hS
    have hfSm6 : f ∈ odS_m6 := List.mem_filter.mpr ⟨hfS, by simpa using hns⟩
    have hall := tableS_m6_le
    unfold tabLeS_m6 at hall
    have h := List.all_eq_true.mp hall f hfSm6
    revert h
    split
    · rename_i price lookup
      intro hle
      exact (calleeCost_of_tbl (stateFast_sound (σ := σ)).1 lookup).mono'
        (Nat.le_of_ble_eq_true hle)
    · intro impossible; cases impossible
  · have hfH : f ∈ odH := List.mem_filter.mpr ⟨hf, by simpa using hS⟩
    have hfHm6 : f ∈ odH_m6 := List.mem_filter.mpr ⟨hfH, by simpa using hns⟩
    have hall := tableH_m6_le
    unfold tabLeH_m6 at hall
    have h := List.all_eq_true.mp hall f hfHm6
    revert h
    split
    · rename_i price lookup
      intro hle
      exact (calleeCost_of_tbl (InitECandidate.Solver.Walk.HChunk.hd23H_sound (σ := σ)).1 lookup).mono'
        (Nat.le_of_ble_eq_true hle)
    · intro impossible; cases impossible

private theorem keccak_cost_le29 : CalleeCost σ guestCtx (nm "op_keccak") (29 * boundR_m6) := by
  have h : (match stateFast.1.lookup (nm "op_keccak") with
    | some b => Nat.ble b (29 * boundR_m6) | none => false) = true := by
    simp only [stateFast, BlsCompactDispatch.state, AcceptedCostOverrideRules.overrideCost,
      InitECandidate.Solver.Band.DispPrices.state_prices]
    decide +kernel
  revert h
  split
  · rename_i price lookup
    intro hle
    exact (calleeCost_of_tbl (stateFast_sound (σ := σ)).1 lookup).mono' (Nat.le_of_ble_eq_true hle)
  · intro h; cases h

private theorem log_cost_le98 : CalleeCost σ guestCtx (nm "op_log") (98 * boundR_m6) := by
  have h : (match stateFast.1.lookup (nm "op_log") with
    | some b => Nat.ble b (98 * boundR_m6) | none => false) = true := by
    simp only [stateFast, BlsCompactDispatch.state, AcceptedCostOverrideRules.overrideCost,
      InitECandidate.Solver.Band.DispPrices.state_prices]
    decide +kernel
  revert h
  split
  · rename_i price lookup
    intro hle
    exact (calleeCost_of_tbl (stateFast_sound (σ := σ)).1 lookup).mono' (Nat.le_of_ble_eq_true hle)
  · intro h; cases h

private theorem tload_cost_le98 : CalleeCost σ guestCtx (nm "op_tload") (98 * boundR_m6) := by
  have h : (match InitECandidate.Solver.Walk.HChunk.hd23H.1.lookup (nm "op_tload") with
    | some b => Nat.ble b (98 * boundR_m6) | none => false) = true := by decide +kernel
  revert h
  split
  · rename_i price lookup
    intro hle
    exact (calleeCost_of_tbl (InitECandidate.Solver.Walk.HChunk.hd23H_sound (σ := σ)).1 lookup).mono'
      (Nat.le_of_ble_eq_true hle)
  · intro h; cases h

private theorem tstore_cost_le98 : CalleeCost σ guestCtx (nm "op_tstore") (98 * boundR_m6) := by
  have h : (match InitECandidate.Solver.Walk.HChunk.hd23H.1.lookup (nm "op_tstore") with
    | some b => Nat.ble b (98 * boundR_m6) | none => false) = true := by decide +kernel
  revert h
  split
  · rename_i price lookup
    intro hle
    exact (calleeCost_of_tbl (InitECandidate.Solver.Walk.HChunk.hd23H_sound (σ := σ)).1 lookup).mono'
      (Nat.le_of_ble_eq_true hle)
  · intro h; cases h

private theorem selfbal_code : ∃ rs, guestCode (nm "op_selfbalance") =
    some ([], (declPair Guest.Software.guestFn_op_selfbalance).2.2, rs) := by
  obtain ⟨rs, hc⟩ := declPair_valid (d := Guest.Software.guestFn_op_selfbalance)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 549) (by decide +kernel)) ⟨_, rfl⟩
  exact ⟨rs, hc⟩

private theorem bal_code : ∃ rs, guestCode (nm "op_balance") =
    some ([], (declPair Guest.Software.guestFn_op_balance).2.2, rs) := by
  obtain ⟨rs, hc⟩ := declPair_valid (d := Guest.Software.guestFn_op_balance)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 532) (by decide +kernel)) ⟨_, rfl⟩
  exact ⟨rs, hc⟩

private theorem ech_code : ∃ rs, guestCode (nm "op_extcodehash") =
    some ([], (declPair Guest.Software.guestFn_op_extcodehash).2.2, rs) := by
  obtain ⟨rs, hc⟩ := declPair_valid (d := Guest.Software.guestFn_op_extcodehash)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 548) (by decide +kernel)) ⟨_, rfl⟩
  exact ⟨rs, hc⟩

private theorem ecs_code : ∃ rs, guestCode (nm "op_extcodesize") =
    some ([], (declPair Guest.Software.guestFn_op_extcodesize).2.2, rs) := by
  obtain ⟨rs, hc⟩ := declPair_valid (d := Guest.Software.guestFn_op_extcodesize)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 544) (by decide +kernel)) ⟨_, rfl⟩
  exact ⟨rs, hc⟩

private theorem ece_code : ∃ rs, guestCode (nm "op_extcodecopy") =
    some ([], (declPair Guest.Software.guestFn_op_extcodecopy).2.2, rs) := by
  obtain ⟨rs, hc⟩ := declPair_valid (d := Guest.Software.guestFn_op_extcodecopy)
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 545) (by decide +kernel)) ⟨_, rfl⟩
  exact ⟨rs, hc⟩

/-! ## 2. Arithmetic bounds: `R_step_m6 = 38,654,705,785` -/

def R_step_m6 : Nat := boundR_m6 + 1

def Bab_step_m6 : Nat := bOpG + 3

private theorem bOpBeCap_le : OpsDivBeFast.bOpBeCap ≤ boundR_m6 := by decide +kernel
private theorem bPre_le : B_pre ≤ boundR_m6 := by decide +kernel

private theorem bSelfbalG_le_5 : AcctOpsG.bSelfbalG ≤ 5 * boundR_m6 := by decide +kernel
private theorem bBalG_le_98 : AcctOpsG.bBalG ≤ 98 * boundR_m6 := by decide +kernel
private theorem bEchG_le_98 : AcctOpsG.bEchG ≤ 98 * boundR_m6 := by decide +kernel
private theorem bEcsG_le_98 : AcctOpsG.bEcsG ≤ 98 * boundR_m6 := by decide +kernel
private theorem bEceG_le_98 : AcctOpsG.bEceG ≤ 98 * boundR_m6 := by decide +kernel

private theorem oslBnFast_le_98 : oslBnFast ≤ 98 * boundR_m6 := by decide +kernel
private theorem ossBnFast_le_98 : ossBnFast ≤ 98 * boundR_m6 := by decide +kernel
private theorem bCreateG_le_98 : MemSafe.DearG.bCreateG ≤ 98 * boundR_m6 := by decide +kernel
private theorem bCreate2G_le_98 : MemSafe.DearG.bCreate2G ≤ 98 * boundR_m6 := by decide +kernel
private theorem bCallG_le_98 : MemSafe.DearG.bCallG ≤ 98 * boundR_m6 := by decide +kernel
private theorem bCallcodeG_le_98 : MemSafe.DearG.bCallcodeG ≤ 98 * boundR_m6 := by decide +kernel
private theorem bStaticG_le_98 : MemSafe.DearG.bStaticG ≤ 98 * boundR_m6 := by decide +kernel
private theorem bDelegateG_le_98 : MemSafe.DearG.bDelegateG ≤ 98 * boundR_m6 := by decide +kernel
private theorem bSdG_le_98 : MemSafe.Stor3.bSdG ≤ 98 * boundR_m6 := by decide +kernel

private theorem boundR_m6_le_bOpG : boundR_m6 ≤ bOpG := by decide +kernel
private theorem boundR_m6_98_le_bOpG : 98 * boundR_m6 ≤ bOpG := by decide +kernel
private theorem bCreateG_le_bOpG : MemSafe.DearG.bCreateG ≤ bOpG := by decide +kernel
private theorem bCreate2G_le_bOpG : MemSafe.DearG.bCreate2G ≤ bOpG := by decide +kernel
private theorem bCallG_le_bOpG : MemSafe.DearG.bCallG ≤ bOpG := by decide +kernel
private theorem bCallcodeG_le_bOpG : MemSafe.DearG.bCallcodeG ≤ bOpG := by decide +kernel
private theorem bStaticG_le_bOpG : MemSafe.DearG.bStaticG ≤ bOpG := by decide +kernel
private theorem bDelegateG_le_bOpG : MemSafe.DearG.bDelegateG ≤ bOpG := by decide +kernel
private theorem bSdG_le_bOpG : MemSafe.Stor3.bSdG ≤ bOpG := by decide +kernel
private theorem oslBFast_le_bOpG' : Band3.oslBFast ≤ bOpG := by decide +kernel
private theorem ossBFast_le_bOpG' : Band3.ossBFast ≤ bOpG := by decide +kernel

/-! ## 3. `OpBounds`-tracking `dchkPushB` & `damhpE_m6` (parametric `D` + `op_push(≤ 32)`) -/

/-- Bounds on the local `op` variable of `op_dispatch`. -/
private def OpBounds (lo hi : Nat) (s : State σ) : Prop :=
  ∀ w : BitVec 64, s.locals.lookup (nm "op") = some (.val (.word w)) → lo ≤ w.toNat ∧ w.toNat < hi

/-- Is `args` a valid `op_push` argument list guaranteeing `nbytes ≤ 32` under `OpBounds lo hi`? -/
private def pushArgsOkB (lo hi : Nat) (args : List (ExpHOL 64)) : Bool :=
  match args with
  | [.const w] => Nat.ble w.toNat 32
  | [.op .sub [.var .local x, .const w]] =>
      (x == nm "op") && (w == 95#64) && Nat.ble 96 lo && Nat.ble hi 128
  | _ => false

private theorem pushArgsOk_sound {lo hi : Nat} {args : List (ExpHOL 64)} {s : State σ}
    {vs : List (ValueHOL 64)} (hok : pushArgsOkB lo hi args = true)
    (hob : OpBounds lo hi s) (hvs : evs s args = some vs) :
    OpsDivBeFast.PushPre32 vs (callEntryStateHOLFinite s s.locals) := by
  unfold pushArgsOkB at hok
  split at hok
  · rename_i w
    obtain ⟨v1, r1, rfl, h1, hr1⟩ := evs_cons_inv hvs
    rw [evs_nil] at hr1; cases hr1
    have hw : ev s (.const w) = some (.val (.word w)) := rfl
    rw [hw] at h1; cases h1
    exact ⟨w, rfl, Nat.le_of_ble_eq_true hok⟩
  · rename_i x w
    simp only [Bool.and_eq_true, beq_iff_eq] at hok
    obtain ⟨⟨⟨rfl, rfl⟩, hlo⟩, hhi⟩ := hok
    have hlo' : 96 ≤ lo := Nat.le_of_ble_eq_true hlo
    have hhi' : hi ≤ 128 := Nat.le_of_ble_eq_true hhi
    obtain ⟨v1, r1, rfl, h1, hr1⟩ := evs_cons_inv hvs
    rw [evs_nil] at hr1; cases hr1
    obtain ⟨y, z, hy, hz, hv1⟩ := Frames.ev_op_sub_inv h1
    subst hv1
    have hw : ev s (.const 95#64) = some (.val (.word 95#64)) := rfl
    rw [hw] at hz; cases hz
    have hlk : s.locals.lookup (nm "op") = some (.val (.word y)) := hy
    obtain ⟨hyl, hyh⟩ := hob y hlk
    refine ⟨y - 95#64, rfl, ?_⟩
    have h95 : (95#64 : BitVec 64) ≤ y := by rw [BitVec.le_def]; change 95 ≤ y.toNat; omega
    rw [BitVec.toNat_sub_of_le h95]; change y.toNat - 95 ≤ 32; omega
  · cases hok

/-- Extract `k` if `c = (op <+ k)`. -/
private def opLowerConst : ExpHOL 64 → Option Nat
  | .cmp .lower (.var .local x) (.const w) => if x == nm "op" then some w.toNat else none
  | _ => none

private def isCallRet (p q : ProgHOL 64) : Option (MlS × List (ExpHOL 64) × ExpHOL 64) :=
  match p, q with
  | .call (some (none, none)) f args, .return e => some (f, args, e)
  | _, _ => none

private theorem isCallRet_eq {p q : ProgHOL 64} {f : MlS} {args : List (ExpHOL 64)} {e : ExpHOL 64}
    (h : isCallRet p q = some (f, args, e)) :
    p = .call (some (none, none)) f args ∧ q = .return e := by
  unfold isCallRet at h
  split at h
  · simp only [Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨rfl, rfl, rfl⟩ := h
    exact ⟨rfl, rfl⟩
  · cases h

private def isRaise (p : ProgHOL 64) : Option (MlS × ExpHOL 64) :=
  match p with
  | .raise x e => some (x, e)
  | _ => none

private theorem isRaise_eq {p : ProgHOL 64} {x : MlS} {e : ExpHOL 64}
    (h : isRaise p = some (x, e)) : p = .raise x e := by
  unfold isRaise at h
  split at h
  · simp only [Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨rfl, rfl⟩ := h
    rfl
  · cases h

/-- Syntactic checker over `odBody` returning `some (canFallThrough, lo', hi')` and verifying that
every `op_push(args)` call satisfies `pushArgsOkB lo hi args = true`. -/
private def dchkPushB (hs : List MlS) : Nat → Nat → ProgHOL 64 → Option (Bool × Nat × Nat)
  | lo, hi, .skip => some (true, lo, hi)
  | lo, hi, .raise _ _ => some (false, lo, hi)
  | lo, hi, .seq p q =>
      match isCallRet p q with
      | some (f, args, _) =>
          if hs.contains f && (f != nm "op_push" || pushArgsOkB lo hi args)
          then some (false, lo, hi) else none
      | none =>
          match isRaise p with
          | some _ => some (false, lo, hi)
          | none =>
              match dchkPushB hs lo hi p with
              | none => none
              | some (false, lo1, hi1) => some (false, lo1, hi1)
              | some (true, lo1, hi1) => dchkPushB hs lo1 hi1 q
  | lo, hi, .ite c p q =>
      let (loT, hiT, loF, hiF) :=
        match opLowerConst c with
        | some k => (lo, min hi k, max lo k, hi)
        | none => (lo, hi, lo, hi)
      match dchkPushB hs loT hiT p, dchkPushB hs loF hiF q with
      | some (false, _, _), some (false, _, _) => some (false, lo, hi)
      | some (false, _, _), some (true, l2, h2) => some (true, l2, h2)
      | some (true, l1, h1), some (false, _, _) => some (true, l1, h1)
      | some (true, l1, h1), some (true, l2, h2) => some (true, min l1 l2, max h1 h2)
      | _, _ => none
  | _, _, _ => none

private theorem od_dchkPush : ∃ res, dchkPushB odNames 0 (2 ^ 64) odBody = some res :=
  ⟨(false, 165, 2 ^ 64), by decide_cbv⟩

/-- Postcondition carried up `odBody`: on `IsNormOrEvm`, EITHER cheap (`≤ R`), OR
`∃ D ≥ 1`, `CheapOrDropD D R` + (`≤ D * R` amortized or plain). -/
private def DispPostM6 (R : Nat) (s : State σ) (ro : Option (PanSemResultExact 64)) (t : State σ) : Prop :=
  s.clock ≤ t.clock + R ∨
  ∃ D : Nat, 1 ≤ D ∧ CheapOrDropD D R s ro t ∧
    (s.clock + hpPotPure t ≤ t.clock + hpPotPure s + D * R ∨ s.clock ≤ t.clock + D * R)

private theorem eval_raise_spec_m6 (s : State σ) (x : MlS) (e : ExpHOL 64) :
    let res := evaluateHOLFiniteState s (.raise x e)
    Good res.1 → res.1 ≠ none ∧ res.2.clock = s.clock ∧ res.2.globals = s.globals := by
  dsimp only
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.raise x e)]
  dsimp only
  split
  · split
    · intro _; exact ⟨by simp, rfl, rfl⟩
    · intro hg; exact absurd rfl hg.2
  · intro hg; exact absurd rfl hg.2

private theorem opLower_split {c : ExpHOL 64} {k lo hi : Nat} {s : State σ} {w : BitVec 64}
    (hc : opLowerConst c = some k) (hob : OpBounds lo hi s)
    (hev : ev s c = some (.val (.word w))) :
    (w ≠ 0 → OpBounds lo (min hi k) s) ∧ (w = 0 → OpBounds (max lo k) hi s) := by
  cases c with
  | cmp cmpOp e1 e2 =>
    cases cmpOp <;> try simp [opLowerConst] at hc
    cases e1 with
    | var vk x =>
      cases vk <;> try simp at hc
      cases e2 with
      | const kw =>
        dsimp only [opLowerConst] at hc
        split at hc
        · rename_i hx; subst hx; simp only [Option.some.injEq] at hc; subst hc
          constructor
          · intro hne opw hop
            obtain ⟨x0, y0, hx0, hy0, hxy⟩ := cmp_true hev hne
            have h1 : s.locals.lookup (nm "op") = some (.val (.word x0)) := hx0
            rw [hop] at h1; cases h1
            have h2 : ev s (.const kw) = some (.val (.word kw)) := rfl
            rw [h2] at hy0; cases hy0
            have hlt : opw.toNat < kw.toNat := by
              simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, decide_eq_true_eq] at hxy
              exact BitVec.lt_def.mp hxy
            obtain ⟨hl, hh⟩ := hob opw hop
            exact ⟨hl, Nat.lt_min.mpr ⟨hh, hlt⟩⟩
          · intro hz opw hop
            subst hz
            obtain ⟨x0, y0, hx0, hy0, hxy⟩ := cmp_false hev
            have h1 : s.locals.lookup (nm "op") = some (.val (.word x0)) := hx0
            rw [hop] at h1; cases h1
            have h2 : ev s (.const kw) = some (.val (.word kw)) := rfl
            rw [h2] at hy0; cases hy0
            have hge : kw.toNat ≤ opw.toNat := Struct.cmp_lower_false hxy
            obtain ⟨hl, hh⟩ := hob opw hop
            exact ⟨Nat.max_le.mpr ⟨hl, hge⟩, hh⟩
        · cases hc
      | _ => simp at hc
    | _ => simp at hc
  | _ => simp [opLowerConst] at hc

private theorem damhpE_m6 {hs : List MlS} {P : State σ → Prop} {Pf : List (ValueHOL 64) → State σ → Prop}
    {R Bab : Nat}
    (hf : ∀ f ∈ hs, ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) →
      (f = nm "op_push" → ∃ N : BitVec 64, vs = [.val (.word N)] ∧ N.toNat ≤ 32) →
      ∀ s, InCtx s guestCtx → s.locals = callee → Pf vs s →
        (evaluateHOLFiniteState s body).1 ≠ none → Good (evaluateHOLFiniteState s body).1 →
        let res := evaluateHOLFiniteState s body
        (IsNormOrEvm res.1 → DispPostM6 (R - 1) s res.1 res.2) ∧
        (s.clock ≤ res.2.clock + hpPotPure s + (Bab - 1)))
    (hP : ∀ s, P s → ∀ vs callee, Pf vs (callEntryStateHOLFinite s callee))
    (hR : 1 ≤ R) (hBab : 1 ≤ Bab) :
    ∀ p : ProgHOL 64, ∀ lo hi cf lo' hi', dchkPushB hs lo hi p = some (cf, lo', hi') →
      ∀ s, InCtx s guestCtx → P s → OpBounds lo hi s → Good (evaluateHOLFiniteState s p).1 →
        let res := evaluateHOLFiniteState s p
        (res.1 = none → cf = true ∧ res.2 = s ∧ OpBounds lo' hi' s) ∧
        (IsNormOrEvm res.1 → DispPostM6 R s res.1 res.2) ∧
        (s.clock ≤ res.2.clock + hpPotPure s + Bab)
  | .skip, lo, hi, cf, lo', hi', h, s, _, _, hob, _ => by
      simp only [dchkPushB, Option.some.injEq, Prod.mk.injEq] at h
      obtain ⟨rfl, rfl, rfl⟩ := h
      dsimp only; rw [evaluateHOLFiniteState_skip]; dsimp only
      exact ⟨fun _ => ⟨rfl, rfl, hob⟩, fun _ => Or.inl (by omega), by omega⟩
  | .raise x e, lo, hi, cf, lo', hi', h, s, _, _, _, hg => by
      simp only [dchkPushB, Option.some.injEq, Prod.mk.injEq] at h
      obtain ⟨rfl, rfl, rfl⟩ := h
      have hsp := eval_raise_spec_m6 s x e hg
      exact ⟨fun h0 => absurd h0 hsp.1, fun _ => Or.inl (by omega), by omega⟩
  | .seq p q, lo, hi, cf, lo', hi', h, s, hsCtx, hPs, hob, hg => by
      unfold dchkPushB at h
      cases hcr : isCallRet p q with
      | some cr =>
        rcases cr with ⟨f, args, e⟩
        rw [hcr] at h; dsimp only at h
        obtain ⟨rfl, rfl⟩ := isCallRet_eq hcr
        split at h
        · rename_i hok
          simp only [Option.some.injEq, Prod.mk.injEq] at h
          obtain ⟨rfl, rfl, rfl⟩ := h
          simp only [Bool.and_eq_true, Bool.or_eq_true, bne_iff_ne] at hok
          have hfmem : f ∈ hs := List.contains_iff_mem.mp hok.1
          revert hg
          rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq (.call _ f args) (.return e))]
          dsimp only
          cases hcall : evaluateHOLFiniteState s (.call (some (none, none)) f args) with
          | mk rc stc =>
            dsimp only
            have hcall_eq := hcall
            rw [evaluateHOLFiniteState_eq_evaluate_def s (.call _ f args)] at hcall_eq
            dsimp only at hcall_eq
            split at hcall_eq
            · cases hcall_eq; intro hg'; exact absurd rfl hg'.2
            · rename_i vs hvs
              rw [hsCtx.1] at hcall_eq
              split at hcall_eq
              · cases hcall_eq; intro hg'; exact absurd rfl hg'.2
              · rename_i body callee rs hlook
                split at hcall_eq
                · cases hcall_eq; intro hg'; exact absurd rfl hg'.1
                · rename_i hclk0
                  have hpush : f = nm "op_push" → ∃ N : BitVec 64, vs = [.val (.word N)] ∧ N.toNat ≤ 32 := fun hfp => by
                    rcases hok.2 with hne | hpok
                    · exact absurd hfp hne
                    · obtain ⟨N, hvsN, hNle⟩ := pushArgsOk_sound hpok hob hvs
                      exact ⟨N, hvsN, hNle⟩
                  have heCtx : InCtx (callEntryStateHOLFinite s callee) guestCtx := hsCtx
                  have hceClk : (callEntryStateHOLFinite s callee).clock + 1 = s.clock := by
                    simp [callEntryStateHOLFinite]; omega
                  have hcePot : hpPotPure (callEntryStateHOLFinite s callee) = hpPotPure s := rfl
                  have hcePhi : Phi (callEntryStateHOLFinite s callee) = Phi s := rfl
                  cases hres : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
                  | mk r st =>
                    rw [hres] at hcall_eq; try dsimp only at hcall_eq
                    cases r with
                    | none => cases hcall_eq; intro hg'; exact absurd rfl hg'.2
                    | some rv =>
                      cases rv with
                      | returned v =>
                        dsimp only at hcall_eq
                        split at hcall_eq
                        · cases hcall_eq; dsimp only; intro hg'
                          set st' : State σ := { st with locals := s.locals }
                          have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body).1 := by
                            rw [hres]; simp [Good]
                          have hfb := hf f hfmem vs body callee rs hlook hpush _ heCtx rfl (hP s hPs vs callee) (by rw [hres]; simp) hGoodB
                          rw [hres] at hfb; dsimp only at hfb
                          rw [hcePot] at hfb
                          have hret := hfb.1 trivial
                          have hret_eval : ∀ r2 t2, evaluateHOLFiniteState st' (.return e) = (r2, t2) →
                              Good r2 → (∃ w, r2 = some (.returned w)) ∧ t2.clock = st.clock ∧
                              hpPotPure t2 = hpPotPure st ∧ Phi t2 = Phi st := by
                            intro r2 t2 h2 hg2
                            rw [evaluateHOLFiniteState_eq_evaluate_def st' (.return e)] at h2
                            dsimp only at h2
                            split at h2
                            · cases h2; exact absurd rfl hg2.2
                            · split at h2
                              · cases h2; exact ⟨⟨_, rfl⟩, rfl, rfl, rfl⟩
                              · cases h2; exact absurd rfl hg2.2
                          cases h2 : evaluateHOLFiniteState st' (.return e) with
                          | mk r2 t2 =>
                            rw [h2] at hg'; dsimp only at hg' ⊢
                            obtain ⟨⟨w2, rfl⟩, ht2clk, ht2pot, ht2phi⟩ := hret_eval r2 t2 h2 hg'
                            refine ⟨(fun h0 => by cases h0), fun _ => ?_, by omega⟩
                            rcases hret with hcheap | ⟨D, hD1, hcd, hDR⟩
                            · exact Or.inl (by omega)
                            · refine Or.inr ⟨D, hD1, ⟨fun _ _ => ?_, (fun _ h => by cases h)⟩, ?_⟩
                              · rcases hcd.1 v rfl with h1 | h1
                                · exact Or.inl (by omega)
                                · exact Or.inr (by rw [ht2phi, ← hcePhi]; exact h1)
                              · have hmul : D * (R - 1) + 1 ≤ D * R := by
                                  have h1 : D * (R - 1) + D = D * R := by
                                    rw [← Nat.mul_succ]; congr 1; omega
                                  omega
                                rcases hDR with h1 | h1
                                · exact Or.inl (by rw [ht2clk, ht2pot]; omega)
                                · exact Or.inr (by rw [ht2clk]; omega)
                        · cases hcall_eq; intro hg'; exact absurd rfl hg'.2
                      | exception eid v =>
                        dsimp only at hcall_eq; cases hcall_eq; dsimp only; intro hg'
                        have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body).1 := by
                          rw [hres]; exact hg'
                        have hfb := hf f hfmem vs body callee rs hlook hpush _ heCtx rfl (hP s hPs vs callee) (by rw [hres]; simp) hGoodB
                        rw [hres] at hfb; dsimp only at hfb
                        rw [hcePot] at hfb
                        have hstClk : st.emptyLocalsHOLFinite.clock = st.clock := rfl
                        have hstPot : hpPotPure st.emptyLocalsHOLFinite = hpPotPure st := rfl
                        have hstPhi : Phi st.emptyLocalsHOLFinite = Phi st := rfl
                        have hstAct : act st.emptyLocalsHOLFinite = act st := rfl
                        refine ⟨(fun h => by cases h), fun hNE => ?_, ?_⟩
                        · rcases hfb.1 hNE with hcheap | ⟨D, hD1, hcd, hDR⟩
                          · exact Or.inl (by rw [hstClk]; omega)
                          · refine Or.inr ⟨D, hD1, ⟨(fun _ h => by cases h), fun w hw => ?_⟩, ?_⟩
                            · cases hw
                              rcases hcd.2 v rfl with h1 | h1
                              · exact Or.inl (by rw [hstClk]; omega)
                              · exact Or.inr (by rw [hstPhi, hstAct, ← hcePhi]; exact h1)
                            · have hmul : D * (R - 1) + 1 ≤ D * R := by
                                have h1 : D * (R - 1) + D = D * R := by
                                  rw [← Nat.mul_succ]; congr 1; omega
                                omega
                              rcases hDR with h1 | h1
                              · exact Or.inl (by rw [hstClk, hstPot]; omega)
                              · exact Or.inr (by rw [hstClk]; omega)
                        · change s.clock ≤ st.emptyLocalsHOLFinite.clock + hpPotPure s + Bab
                          rw [hstClk]; omega
                      | finalFfi _ =>
                        dsimp only at hcall_eq; cases hcall_eq; dsimp only; intro hg'
                        have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body).1 := by
                          rw [hres]; exact hg'
                        have hfb := hf f hfmem vs body callee rs hlook hpush _ heCtx rfl (hP s hPs vs callee) (by rw [hres]; simp) hGoodB
                        rw [hres] at hfb; dsimp only at hfb
                        rw [hcePot] at hfb
                        have hstClk : st.emptyLocalsHOLFinite.clock = st.clock := rfl
                        refine ⟨(fun h => by cases h), (fun hNE => by simp [IsNormOrEvm] at hNE), ?_⟩
                        change s.clock ≤ st.emptyLocalsHOLFinite.clock + hpPotPure s + Bab
                        rw [hstClk]; omega
                      | timeOut => dsimp only at hcall_eq; cases hcall_eq; intro hg'; exact absurd rfl hg'.1
                      | error | «break» | «continue» => dsimp only at hcall_eq; cases hcall_eq; intro hg'; exact absurd rfl hg'.2
        · cases h
      | none =>
        rw [hcr] at h; dsimp only at h
        cases hra : isRaise p with
        | some xe =>
          rcases xe with ⟨x, e⟩
          rw [hra] at h; dsimp only at h
          obtain rfl := isRaise_eq hra
          simp only [Option.some.injEq, Prod.mk.injEq] at h
          obtain ⟨rfl, rfl, rfl⟩ := h
          revert hg
          rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq (.raise x e) q)]
          dsimp only
          cases h1 : evaluateHOLFiniteState s (.raise x e) with
          | mk r1 t1 =>
            dsimp only
            cases r1 with
            | none =>
              intro _
              have hspec := eval_raise_spec_m6 s x e (by rw [h1]; simp [Good])
              rw [h1] at hspec; exact absurd rfl hspec.1
            | some rv =>
              intro hg'
              dsimp only
              have hspec := eval_raise_spec_m6 s x e (by rw [h1]; exact hg')
              rw [h1] at hspec; dsimp only at hspec
              exact ⟨(fun h => by cases h), fun _ => Or.inl (by omega), by omega⟩
        | none =>
          rw [hra] at h; dsimp only at h
          cases hp : dchkPushB hs lo hi p with
          | none => rw [hp] at h; cases h
          | some res1 =>
            rcases res1 with ⟨cf1, lo1, hi1⟩
            rw [hp] at h
            cases cf1 with
            | false =>
              simp only [Option.some.injEq, Prod.mk.injEq] at h
              obtain ⟨rfl, rfl, rfl⟩ := h
              revert hg
              rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq p q)]
              dsimp only
              cases h1 : evaluateHOLFiniteState s p with
              | mk r1 t1 =>
                dsimp only
                cases r1 with
                | none =>
                  intro _
                  have hp1 := damhpE_m6 hf hP hR hBab p lo hi false lo1 hi1 hp s hsCtx hPs hob (by rw [h1]; simp [Good])
                  rw [h1] at hp1; dsimp only at hp1
                  exact absurd (hp1.1 rfl).1 (by decide)
                | some rv =>
                  intro hg'
                  have hp1 := damhpE_m6 hf hP hR hBab p lo hi false lo1 hi1 hp s hsCtx hPs hob (by rw [h1]; exact hg')
                  rw [h1] at hp1; dsimp only at hp1
                  exact ⟨(fun h => by cases h), hp1.2.1, hp1.2.2⟩
            | true =>
              revert hg
              rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq p q)]
              dsimp only
              cases h1 : evaluateHOLFiniteState s p with
              | mk r1 t1 =>
                dsimp only
                cases r1 with
                | none =>
                  intro hg'
                  have hp1 := damhpE_m6 hf hP hR hBab p lo hi true lo1 hi1 hp s hsCtx hPs hob (by rw [h1]; simp [Good])
                  rw [h1] at hp1; dsimp only at hp1
                  obtain ⟨-, ht1, hob1⟩ := hp1.1 rfl
                  subst ht1
                  exact damhpE_m6 hf hP hR hBab q lo1 hi1 cf lo' hi' h t1 hsCtx hPs hob1 hg'
                | some rv =>
                  intro hg'
                  have hp1 := damhpE_m6 hf hP hR hBab p lo hi true lo1 hi1 hp s hsCtx hPs hob (by rw [h1]; exact hg')
                  rw [h1] at hp1; dsimp only at hp1
                  exact ⟨(fun h => by cases h), hp1.2.1, hp1.2.2⟩
  | .ite c p q, lo, hi, cf, lo', hi', h, s, hsCtx, hPs, hob, hg => by
      unfold dchkPushB at h
      set bnds := match opLowerConst c with
        | some k => (lo, min hi k, max lo k, hi)
        | none => (lo, hi, lo, hi) with hbnds
      dsimp only at h
      cases hp : dchkPushB hs bnds.1 bnds.2.1 p with
      | none => rw [hp] at h; cases h
      | some res1 =>
        rcases res1 with ⟨cf1, l1, h1⟩
        cases hq : dchkPushB hs bnds.2.2.1 bnds.2.2.2 q with
        | none => rw [hp, hq] at h; cases cf1 <;> cases h
        | some res2 =>
          rcases res2 with ⟨cf2, l2, h2⟩
          rw [hp, hq] at h
          have hT_ob : ∀ w : BitVec 64, ev s c = some (.val (.word w)) → w ≠ 0 →
              OpBounds bnds.1 bnds.2.1 s := fun w hw hne => by
            rw [hbnds]
            cases hoc : opLowerConst c with
            | none => exact hob
            | some k => exact (opLower_split hoc hob hw).1 hne
          have hF_ob : ∀ w : BitVec 64, ev s c = some (.val (.word w)) → w = 0 →
              OpBounds bnds.2.2.1 bnds.2.2.2 s := fun w hw hz => by
            rw [hbnds]
            cases hoc : opLowerConst c with
            | none => exact hob
            | some k => exact (opLower_split hoc hob hw).2 hz
          revert hg
          rw [evaluateHOLFiniteState_eq_evaluate_def s (.ite c p q)]
          dsimp only
          split
          · rename_i w hw
            split
            · rename_i hz
              intro hg'
              have hq' := damhpE_m6 hf hP hR hBab q bnds.2.2.1 bnds.2.2.2 cf2 l2 h2 hq s hsCtx hPs (hF_ob w hw hz) hg'
              refine ⟨fun h0 => ?_, hq'.2.1, hq'.2.2⟩
              obtain ⟨rfl, hs2, hob2⟩ := hq'.1 h0
              cases cf1 with
              | false =>
                simp only [Option.some.injEq, Prod.mk.injEq] at h
                obtain ⟨rfl, rfl, rfl⟩ := h
                exact ⟨rfl, hs2, hob2⟩
              | true =>
                simp only [Option.some.injEq, Prod.mk.injEq] at h
                obtain ⟨rfl, rfl, rfl⟩ := h
                exact ⟨rfl, hs2, fun opw hop => by obtain ⟨a, b⟩ := hob2 opw hop; exact ⟨Nat.min_le_right _ _ |>.trans a, Nat.lt_of_lt_of_le b (Nat.le_max_right _ _)⟩⟩
            · rename_i hne
              intro hg'
              have hp' := damhpE_m6 hf hP hR hBab p bnds.1 bnds.2.1 cf1 l1 h1 hp s hsCtx hPs (hT_ob w hw hne) hg'
              refine ⟨fun h0 => ?_, hp'.2.1, hp'.2.2⟩
              obtain ⟨rfl, hs1, hob1⟩ := hp'.1 h0
              cases cf2 with
              | false =>
                simp only [Option.some.injEq, Prod.mk.injEq] at h
                obtain ⟨rfl, rfl, rfl⟩ := h
                exact ⟨rfl, hs1, hob1⟩
              | true =>
                simp only [Option.some.injEq, Prod.mk.injEq] at h
                obtain ⟨rfl, rfl, rfl⟩ := h
                exact ⟨rfl, hs1, fun opw hop => by obtain ⟨a, b⟩ := hob1 opw hop; exact ⟨Nat.min_le_left _ _ |>.trans a, Nat.lt_of_lt_of_le b (Nat.le_max_left _ _)⟩⟩
          · intro hg'; exact absurd rfl hg'.2
  | .dec _ _ _ _, _, _, _, _, _, h, _, _, _, _, _ | .assign _ _ _, _, _, _, _, _, h, _, _, _, _, _
  | .primitive _ _ _, _, _, _, _, _, h, _, _, _, _, _ | .store _ _, _, _, _, _, _, h, _, _, _, _, _
  | .store32 _ _, _, _, _, _, _, h, _, _, _, _, _ | .storeByte _ _, _, _, _, _, _, h, _, _, _, _, _
  | .while _ _, _, _, _, _, _, h, _, _, _, _, _ | .call _ _ _, _, _, _, _, _, h, _, _, _, _, _
  | .decCall _ _ _ _ _, _, _, _, _, _, h, _, _, _, _, _ | .extCall _ _ _ _ _, _, _, _, _, _, h, _, _, _, _, _
  | .return _, _, _, _, _, _, h, _, _, _, _, _ | .break, _, _, _, _, _, h, _, _, _, _, _
  | .continue, _, _, _, _, _, h, _, _, _, _, _ | .tick, _, _, _, _, _, h, _, _, _, _, _
  | .annot _ _, _, _, _, _, _, h, _, _, _, _, _ | .shMemLoad _ _ _ _, _, _, _, _, _, h, _, _, _, _, _
  | .shMemStore _ _ _, _, _, _, _, _, h, _, _, _, _, _ => by simp [dchkPushB] at h

/-! ## 4. `op_dispatch_amhpE_m6` (`R_step_m6 = 38,654,705,785`) & `run_frames_amhp_m6` -/

/-- **`op_dispatch` pure-heap amortized weighted cost** at `R_step_m6 = 38,654,705,785`! -/
theorem op_dispatch_amhpE_m6 {M : Nat} (hM : M ≤ 30000002) :
    OpAmortHpPreOpX σ M R_step_m6 Bab_step_m6 := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  have staged := MemSafe.Dn.staged_of_tv (σ := σ) MemSafe.Dn.vty_tVAL MemSafe.Dn.nval_tVAL
  have hGSO := MemSafe.St2.gsoSumm_of_wgs (MemSafe.Dn.csumm_wgs_Fin staged MemSafe.Dn.cfg_hWSz MemSafe.Dn.cfg_hWS4)
  have hGS := MemSafe.Stor3.csumm_gs_of_wgs (MemSafe.Dn.csumm_wgs_Fin staged MemSafe.Dn.cfg_hWSz MemSafe.Dn.cfg_hWS4)
  have hslA := osl_amhpE (σ := σ) (M := M) MemSafe.Dn.cfg_hGT
  have hssA := oss_amhpE (σ := σ) (M := M) MemSafe.Dn.cfg_hGT
  have hslD := op_sload_disj (σ := σ) (M := M) hGS
  have hssD := op_sstore_disj (σ := σ) (M := M) hGSO hGS MemSafe.Stor4.setStorageSumm
  have hDispS := op_dispatch_jSpecB (fhypsB_of_stage (σ := σ)) M (by omega)
  let Pf : List (ValueHOL 64) → State σ → Prop := fun _ s =>
    ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
      PreOpX guestC tEV tCK GP GR M [] s Γ
  have hHandlers : ∀ f ∈ odNames, ∀ vs body callee rs,
      lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) →
      (f = nm "op_push" → ∃ N : BitVec 64, vs = [.val (.word N)] ∧ N.toNat ≤ 32) →
      ∀ s, InCtx s guestCtx → s.locals = callee → Pf vs s →
        (evaluateHOLFiniteState s body).1 ≠ none → Good (evaluateHOLFiniteState s body).1 →
        let res := evaluateHOLFiniteState s body
        (IsNormOrEvm res.1 → DispPostM6 (R_step_m6 - 1) s res.1 res.2) ∧
        (s.clock ≤ res.2.clock + hpPotPure s + (Bab_step_m6 - 1)) := by
    intro f hf vs body callee rs hlook hpush s hs hloc ⟨Γ, p, hG, hp, hpre⟩ hne0 hg
    have hR1 : R_step_m6 - 1 = boundR_m6 := rfl
    simp only [odNames, List.mem_cons] at hf
    rcases hf with rfl | rfl | hf
    · -- `op_sload` (`1.470T ≤ 98 * 38.65B = 3.788T`)
      obtain ⟨rs', hc⟩ := sload_code
      have hl' := hlook; rw [guestCtx_code] at hl'
      obtain ⟨-, -, rfl⟩ := lookupCode_zero hc hl'
      have ha := hslA [] body callee rs hlook s hs
        ⟨hloc, ⟨Γ, p, hG, hp, argsOK_any (by simp [sg0]) rfl, hpre⟩, hne0⟩ hg
      have hd := cdD_mono (B' := R_step_m6 - 1) (by rw [hR1]; exact bPre_le)
        (cdD_of_cd98 (cheapOrDrop98_of_cheapOrDrop (hslD [] body callee rs hlook s hs hloc ⟨Γ, hG, hpre⟩ hg)))
      refine ⟨fun hNE => Or.inr ⟨98, by decide, hd, Or.inl ?_⟩, ?_⟩
      · have := ha.1 hNE; have := oslBnFast_le_98; rw [hR1]; omega
      · by_cases hNE : IsNormOrEvm (evaluateHOLFiniteState s body).1
        · have := ha.1 hNE; have := oslBnFast_le_oslBFast; have := oslBFast_le_bOpG'; unfold Bab_step_m6; omega
        · have := ha.2 hNE; have := oslBFast_le_bOpG'; unfold Bab_step_m6; omega
    · -- `op_sstore` (`3.497T ≤ 98 * 38.65B = 3.788T`)
      obtain ⟨rs', hc⟩ := sstore_code
      have hl' := hlook; rw [guestCtx_code] at hl'
      obtain ⟨-, -, rfl⟩ := lookupCode_zero hc hl'
      have ha := hssA [] body callee rs hlook s hs
        ⟨hloc, ⟨Γ, p, hG, hp, argsOK_any (by simp [sg0]) rfl, hpre⟩, hne0⟩ hg
      have hd := cdD_mono (B' := R_step_m6 - 1) (by rw [hR1]; exact bPre_le)
        (cdD_of_cd98 (cheapOrDrop98_of_cheapOrDrop (hssD [] body callee rs hlook s hs hloc ⟨Γ, hG, hpre⟩ hg)))
      refine ⟨fun hNE => Or.inr ⟨98, by decide, hd, Or.inl ?_⟩, ?_⟩
      · have := ha.1 hNE; have := ossBnFast_le_98; rw [hR1]; omega
      · by_cases hNE : IsNormOrEvm (evaluateHOLFiniteState s body).1
        · have := ha.1 hNE; have := ossBnFast_le_ossBFast; have := ossBFast_le_bOpG'; unfold Bab_step_m6; omega
        · have := ha.2 hNE; have := ossBFast_le_bOpG'; unfold Bab_step_m6; omega
    · rcases mem_split hf with h | h
      · by_cases hS : f ∈ specialRestOps
        · simp only [specialRestOps, List.mem_append] at hS
          rcases hS with (hA | hD) | hP
          · -- 5 account opcodes: `AcctOpsG` + `OpDropFast`
            simp only [acctOps, List.mem_cons, List.not_mem_nil, or_false] at hA
            rcases hA with rfl | rfl | rfl | rfl | rfl
            · obtain ⟨rs', hc⟩ := selfbal_code
              have hl' := hlook; rw [guestCtx_code] at hl'
              obtain ⟨-, -, rfl⟩ := lookupCode_zero hc hl'
              have hc1 := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (AcctOpsG.selfbalance_g (M := M))
                [] body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
              have hd := cdD_mono (B' := R_step_m6 - 1) (by rw [hR1]; exact bPre_le)
                (op_selfbalance_disj [] body callee rs hlook s hs hloc ⟨Γ, hG, hpre⟩ hg)
              have := bSelfbalG_le_5; have := boundR_m6_98_le_bOpG
              exact ⟨fun _ => Or.inr ⟨5, by decide, hd, Or.inr (by rw [hR1]; omega)⟩, by unfold Bab_step_m6; omega⟩
            · obtain ⟨rs', hc⟩ := bal_code
              have hl' := hlook; rw [guestCtx_code] at hl'
              obtain ⟨-, -, rfl⟩ := lookupCode_zero hc hl'
              have hc1 := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (AcctOpsG.balance_g (M := M))
                [] body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
              have hd := cdD_mono (B' := R_step_m6 - 1) (by rw [hR1]; exact bPre_le)
                (op_balance_disj [] body callee rs hlook s hs hloc ⟨Γ, hG, hpre⟩ hg)
              have := bBalG_le_98; have := boundR_m6_98_le_bOpG
              exact ⟨fun _ => Or.inr ⟨98, by decide, hd, Or.inr (by rw [hR1]; omega)⟩, by unfold Bab_step_m6; omega⟩
            · obtain ⟨rs', hc⟩ := ech_code
              have hl' := hlook; rw [guestCtx_code] at hl'
              obtain ⟨-, -, rfl⟩ := lookupCode_zero hc hl'
              have hc1 := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (AcctOpsG.extcodehash_g (M := M))
                [] body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
              have hd := cdD_mono (B' := R_step_m6 - 1) (by rw [hR1]; exact bPre_le)
                (op_extcodehash_disj [] body callee rs hlook s hs hloc ⟨Γ, hG, hpre⟩ hg)
              have := bEchG_le_98; have := boundR_m6_98_le_bOpG
              exact ⟨fun _ => Or.inr ⟨98, by decide, hd, Or.inr (by rw [hR1]; omega)⟩, by unfold Bab_step_m6; omega⟩
            · obtain ⟨rs', hc⟩ := ecs_code
              have hl' := hlook; rw [guestCtx_code] at hl'
              obtain ⟨-, -, rfl⟩ := lookupCode_zero hc hl'
              have hc1 := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (AcctOpsG.extcodesize_g (M := M))
                [] body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
              have hd := cdD_mono (B' := R_step_m6 - 1) (by rw [hR1]; exact bPre_le)
                (op_extcodesize_disj [] body callee rs hlook s hs hloc ⟨Γ, hG, hpre⟩ hg)
              have := bEcsG_le_98; have := boundR_m6_98_le_bOpG
              exact ⟨fun _ => Or.inr ⟨98, by decide, hd, Or.inr (by rw [hR1]; omega)⟩, by unfold Bab_step_m6; omega⟩
            · obtain ⟨rs', hc⟩ := ece_code
              have hl' := hlook; rw [guestCtx_code] at hl'
              obtain ⟨-, -, rfl⟩ := lookupCode_zero hc hl'
              have hc1 := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (AcctOpsG.extcodecopy_g hM)
                [] body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
              have hd := cdD_mono (B' := R_step_m6 - 1) (by rw [hR1]; exact bPre_le)
                (op_extcodecopy_disj hM [] body callee rs hlook s hs hloc ⟨Γ, hG, hpre⟩ hg)
              have := bEceG_le_98; have := boundR_m6_98_le_bOpG
              exact ⟨fun _ => Or.inr ⟨98, by decide, hd, Or.inr (by rw [hR1]; omega)⟩, by unfold Bab_step_m6; omega⟩
          · -- 4 extra gas-drop opcodes: `op_keccak` (`D = 29`), `op_log`, `op_tload`, `op_tstore` (`D = 98`)
            simp only [dropExtraOps, List.mem_cons, List.not_mem_nil, or_false] at hD
            rcases hD with rfl | rfl | rfl | rfl
            · obtain ⟨rs', hc⟩ : ∃ rs, guestCode (nm "op_keccak") =
                  some ([], (declPair Guest.Software.guestFn_op_keccak).2.2, rs) := by
                obtain ⟨rs, hc⟩ := declPair_valid (d := Guest.Software.guestFn_op_keccak)
                  (List.getElem_mem (l := Guest.Software.guestAst) (n := 501) (by decide +kernel)) ⟨_, rfl⟩
                exact ⟨rs, hc⟩
              have hl' := hlook; rw [guestCtx_code] at hl'
              obtain ⟨-, -, rfl⟩ := lookupCode_zero hc hl'
              have hc1 := (keccak_cost_le29 [] body callee rs hlook s hs hg).1
              have hd := cdD_mono (B' := R_step_m6 - 1) (by rw [hR1]; exact bPre_le)
                (op_keccak_disj hM [] body callee rs hlook s hs hloc ⟨Γ, hG, hpre⟩ hg)
              have := boundR_m6_98_le_bOpG
              exact ⟨fun _ => Or.inr ⟨29, by decide, hd, Or.inr (by rw [hR1]; omega)⟩, by unfold Bab_step_m6; omega⟩
            · have hc1 := (log_cost_le98 vs body callee rs hlook s hs hg).1
              have hd := cdD_mono (B' := R_step_m6 - 1) (by rw [hR1]; exact bPre_le)
                (op_log_disj hM vs body callee rs hlook s hs hloc ⟨Γ, hG, hpre⟩ hg)
              have := boundR_m6_98_le_bOpG
              exact ⟨fun _ => Or.inr ⟨98, by decide, hd, Or.inr (by rw [hR1]; omega)⟩, by unfold Bab_step_m6; omega⟩
            · obtain ⟨rs', hc⟩ : ∃ rs, guestCode (nm "op_tload") =
                  some ([], (declPair Guest.Software.guestFn_op_tload).2.2, rs) := by
                obtain ⟨rs, hc⟩ := declPair_valid (d := Guest.Software.guestFn_op_tload)
                  (List.getElem_mem (l := Guest.Software.guestAst) (n := 529) (by decide +kernel)) ⟨_, rfl⟩
                exact ⟨rs, hc⟩
              have hl' := hlook; rw [guestCtx_code] at hl'
              obtain ⟨-, -, rfl⟩ := lookupCode_zero hc hl'
              have hc1 := (tload_cost_le98 [] body callee rs hlook s hs hg).1
              have hd := cdD_mono (B' := R_step_m6 - 1) (by rw [hR1]; exact bPre_le)
                (op_tload_disj [] body callee rs hlook s hs hloc ⟨Γ, hG, hpre⟩ hg)
              have := boundR_m6_98_le_bOpG
              exact ⟨fun _ => Or.inr ⟨98, by decide, hd, Or.inr (by rw [hR1]; omega)⟩, by unfold Bab_step_m6; omega⟩
            · obtain ⟨rs', hc⟩ : ∃ rs, guestCode (nm "op_tstore") =
                  some ([], (declPair Guest.Software.guestFn_op_tstore).2.2, rs) := by
                obtain ⟨rs, hc⟩ := declPair_valid (d := Guest.Software.guestFn_op_tstore)
                  (List.getElem_mem (l := Guest.Software.guestAst) (n := 530) (by decide +kernel)) ⟨_, rfl⟩
                exact ⟨rs, hc⟩
              have hl' := hlook; rw [guestCtx_code] at hl'
              obtain ⟨-, -, rfl⟩ := lookupCode_zero hc hl'
              have hc1 := (tstore_cost_le98 [] body callee rs hlook s hs hg).1
              have hd := cdD_mono (B' := R_step_m6 - 1) (by rw [hR1]; exact bPre_le)
                (op_tstore_disj [] body callee rs hlook s hs hloc ⟨Γ, hG, hpre⟩ hg)
              have := boundR_m6_98_le_bOpG
              exact ⟨fun _ => Or.inr ⟨98, by decide, hd, Or.inr (by rw [hR1]; omega)⟩, by unfold Bab_step_m6; omega⟩
          · -- 16 `OpsDivBeFast` opcodes (`op_push` + `fast15Names`, all `≤ 28.99B ≤ boundR_m6`)
            rcases List.mem_cons.mp hP with rfl | hf15
            · obtain ⟨N, hvsN, hNle⟩ := hpush rfl
              have hc1 := OpsDivBeFast.op_push_cost_32 vs body callee rs hlook s hs ⟨hloc, N, hvsN, hNle⟩ hg
              have := bOpBeCap_le; have := boundR_m6_le_bOpG
              exact ⟨fun _ => Or.inl (by rw [hR1]; omega), by unfold Bab_step_m6; omega⟩
            · have hc1 := (OpsDivBeFast.fast15_cost hf15 vs body callee rs hlook s hs hg).1
              have := bOpBeCap_le; have := boundR_m6_le_bOpG
              exact ⟨fun _ => Or.inl (by rw [hR1]; omega), by unfold Bab_step_m6; omega⟩
        · -- 51 cheap opcodes (`≤ boundR_m6 = 38.65B`)
          have hR := (handlerR_m6_cost h hS vs body callee rs hlook s hs hg).1
          have := boundR_m6_le_bOpG
          exact ⟨fun _ => Or.inl (by rw [hR1]; exact hR), by unfold Bab_step_m6; omega⟩
      · -- 7 dear opcodes: `CheapOrDrop98 B_pre` + `DearG`/`SdCost ≤ 98 * boundR_m6`!
        simp only [dear, List.mem_cons, List.not_mem_nil, or_false] at h
        rcases h with rfl | rfl | rfl | rfl | rfl | rfl | rfl
        · obtain ⟨rs', hc⟩ := create_code
          have hc1 := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (MemSafe.DearG.create_g hM)
            vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
          have hd := cdD_mono (B' := R_step_m6 - 1) (by rw [hR1]; exact bPre_le)
            (cdD_of_cd98 (op_create_disj vs body callee rs hlook s hs hloc ⟨Γ, hG, hpre⟩ hM hg))
          have := bCreateG_le_98; have := bCreateG_le_bOpG
          exact ⟨fun _ => Or.inr ⟨98, by decide, hd, Or.inr (by rw [hR1]; omega)⟩, by unfold Bab_step_m6; omega⟩
        · obtain ⟨rs', hc⟩ := create2_code
          have hc1 := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (MemSafe.DearG.create2_g hM)
            vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
          have hd := cdD_mono (B' := R_step_m6 - 1) (by rw [hR1]; exact bPre_le)
            (cdD_of_cd98 (op_create2_disj vs body callee rs hlook s hs hloc ⟨Γ, hG, hpre⟩ hM hg))
          have := bCreate2G_le_98; have := bCreate2G_le_bOpG
          exact ⟨fun _ => Or.inr ⟨98, by decide, hd, Or.inr (by rw [hR1]; omega)⟩, by unfold Bab_step_m6; omega⟩
        · obtain ⟨rs', hc⟩ := call_code
          have hc1 := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (MemSafe.DearG.call_g hM)
            vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
          have hd := cdD_mono (B' := R_step_m6 - 1) (by rw [hR1]; exact bPre_le)
            (cdD_of_cd98 (op_call_disj vs body callee rs hlook s hs hloc ⟨Γ, hG, hpre⟩ hM hg))
          have := bCallG_le_98; have := bCallG_le_bOpG
          exact ⟨fun _ => Or.inr ⟨98, by decide, hd, Or.inr (by rw [hR1]; omega)⟩, by unfold Bab_step_m6; omega⟩
        · obtain ⟨rs', hc⟩ := callcode_code
          have hc1 := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (MemSafe.DearG.callcode_g hM)
            vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
          have hd := cdD_mono (B' := R_step_m6 - 1) (by rw [hR1]; exact bPre_le)
            (cdD_of_cd98 (op_callcode_disj vs body callee rs hlook s hs hloc ⟨Γ, hG, hpre⟩ hM hg))
          have := bCallcodeG_le_98; have := bCallcodeG_le_bOpG
          exact ⟨fun _ => Or.inr ⟨98, by decide, hd, Or.inr (by rw [hR1]; omega)⟩, by unfold Bab_step_m6; omega⟩
        · obtain ⟨rs', hc⟩ := static_code
          have hc1 := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (MemSafe.DearG.static_g hM)
            vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
          have hd := cdD_mono (B' := R_step_m6 - 1) (by rw [hR1]; exact bPre_le)
            (cdD_of_cd98 (op_staticcall_disj vs body callee rs hlook s hs hloc ⟨Γ, hG, hpre⟩ hM hg))
          have := bStaticG_le_98; have := bStaticG_le_bOpG
          exact ⟨fun _ => Or.inr ⟨98, by decide, hd, Or.inr (by rw [hR1]; omega)⟩, by unfold Bab_step_m6; omega⟩
        · obtain ⟨rs', hc⟩ := delegate_code
          have hc1 := condCost_nil (by rw [guestCtx_code]; exact hc) rfl (MemSafe.DearG.delegate_g hM)
            vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
          have hd := cdD_mono (B' := R_step_m6 - 1) (by rw [hR1]; exact bPre_le)
            (cdD_of_cd98 (op_delegatecall_disj vs body callee rs hlook s hs hloc ⟨Γ, hG, hpre⟩ hM hg))
          have := bDelegateG_le_98; have := bDelegateG_le_bOpG
          exact ⟨fun _ => Or.inr ⟨98, by decide, hd, Or.inr (by rw [hR1]; omega)⟩, by unfold Bab_step_m6; omega⟩
        · obtain ⟨rs', hc⟩ := sd_code
          have hc1 := condCost_nil (by rw [guestCtx_code]; exact hc) rfl
            (MemSafe.Stor3.op_selfdestruct_condCost (by omega))
            vs body callee rs hlook s hs ⟨hloc, Γ, p, hG, hp, hpre⟩ hg
          have hd := cdD_mono (B' := R_step_m6 - 1) (by rw [hR1]; exact bPre_le)
            (cdD_of_cd98 (op_selfdestruct_disj vs body callee rs hlook s hs hloc ⟨Γ, hG, hpre⟩ hg))
          have := bSdG_le_98; have := bSdG_le_bOpG
          exact ⟨fun _ => Or.inr ⟨98, by decide, hd, Or.inr (by rw [hR1]; omega)⟩, by unfold Bab_step_m6; omega⟩
  -- Apply `damhpE_m6` on `odBody` and combine with `op_dispatch_jSpecB`!
  intro vs body callee rs hl s hs hloc hlen ⟨⟨Γ, hG, hch⟩, hJ⟩ hΦM hrdy hg
  have hl' := hl; rw [guestCtx_code] at hl'
  obtain ⟨rs', hc⟩ := od_code
  obtain rfl := lookupCode_body hc hl'
  obtain ⟨p, hp, -⟩ := id hG
  have hpre : PreOpX guestC tEV tCK GP GR M [] s Γ := ⟨⟨hch, hΦM, hrdy⟩, hJ⟩
  obtain ⟨⟨cf, lo', hi'⟩, hdchk⟩ := od_dchkPush
  have hdw := damhpE_m6 (P := fun u => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ u ∧
      ptrsOf u = some p ∧ PreOpX guestC tEV tCK GP GR M [] u Γ)
    hHandlers
    (fun u ⟨Γ', p', hG', hp', hpre'⟩ vs' cal' =>
      ⟨Γ', p', (Frames.G_locFree hH u _ _).mpr hG', by rw [ptrsOf_congr rfl]; exact hp',
        preOpX_entry cal' hpre'⟩)
    (by unfold R_step_m6; omega) (by unfold Bab_step_m6; omega)
    odBody 0 (2 ^ 64) cf lo' hi' hdchk s hs ⟨Γ, p, hG, hp, hpre⟩
    (fun w _ => ⟨Nat.zero_le _, w.isLt⟩) hg
  refine ⟨fun v hv => ?_, fun v hv => ?_, fun _ _ _ _ => hdw.2.2⟩
  · obtain ⟨Γ', hG', ⟨hq1, -⟩, -, -, hk1, -⟩ := hDispS vs odBody callee rs hl s hs hloc (.returned v) hv
      (by simp [Good]) (not_abortive_ret v) Γ hG ⟨hlen, ⟨hch, hΦM, hrdy⟩, hJ⟩
    have hlt : Phi (evaluateHOLFiniteState s odBody).2 < Phi s := (hq1 v rfl).2
    have hpot : hpPotPure (evaluateHOLFiniteState s odBody).2 ≤ hpPotPure s := by
      obtain ⟨p0', hp0', hord0', -⟩ := id hG
      obtain ⟨p1', hp1', -⟩ := id hG'
      exact hpPotPure_anti (by rw [HpAm.hpOf_of hp0', HpAm.hpOf_of hp1']; exact (hk1 v rfl p0' p1' hp0' hp1' hord0').1)
    have hRmul1 : R_step_m6 ≤ R_step_m6 * (Phi s - Phi (evaluateHOLFiniteState s odBody).2) :=
      Nat.le_mul_of_pos_right R_step_m6 (by omega)
    rcases hdw.2.1 (by rw [hv]; trivial) with hcheap | ⟨D, _, hcd, hDR⟩
    · omega
    · rcases hcd.1 v hv with hcheap' | hdrop
      · omega
      · have hRmulD : D * R_step_m6 ≤ R_step_m6 * (Phi s - Phi (evaluateHOLFiniteState s odBody).2) := by
          have := Nat.mul_le_mul_left R_step_m6 (show D ≤ Phi s - Phi (evaluateHOLFiniteState s odBody).2 by omega)
          rw [Nat.mul_comm] at this; exact this
        rcases hDR with h1 | h1 <;> omega
  · obtain ⟨Γ', hG', ⟨-, hq2⟩, -, -, -, hk2, -⟩ := hDispS vs odBody callee rs hl s hs hloc (.exception nmEvmErr v) hv
      (by simp [Good]) (not_abortive_evm v) Γ hG ⟨hlen, ⟨hch, hΦM, hrdy⟩, hJ⟩
    have hle : Phi (evaluateHOLFiniteState s odBody).2 + 1 ≤ Phi s + act (evaluateHOLFiniteState s odBody).2 :=
      (hq2 v rfl).2
    have hpot : hpPotPure (evaluateHOLFiniteState s odBody).2 ≤ hpPotPure s := by
      obtain ⟨p0', hp0', hord0', -⟩ := id hG
      obtain ⟨p1', hp1', -⟩ := id hG'
      exact hpPotPure_anti (by rw [HpAm.hpOf_of hp0', HpAm.hpOf_of hp1']; exact (hk2 v rfl p0' p1' hp0' hp1' hord0').1)
    have hRmul1 : R_step_m6 ≤ R_step_m6 * (Phi s + act (evaluateHOLFiniteState s odBody).2 - Phi (evaluateHOLFiniteState s odBody).2) :=
      Nat.le_mul_of_pos_right R_step_m6 (by omega)
    rcases hdw.2.1 (by rw [hv]; rfl) with hcheap | ⟨D, _, hcd, hDR⟩
    · omega
    · rcases hcd.2 v hv with hcheap' | hdrop
      · omega
      · have hRmulD : D * R_step_m6 ≤ R_step_m6 * (Phi s + act (evaluateHOLFiniteState s odBody).2 - Phi (evaluateHOLFiniteState s odBody).2) := by
          have := Nat.mul_le_mul_left R_step_m6 (show D ≤ Phi s + act (evaluateHOLFiniteState s odBody).2 - Phi (evaluateHOLFiniteState s odBody).2 by omega)
          rw [Nat.mul_comm] at this; exact this
        rcases hDR with h1 | h1 <;> omega

/-! ## 5. Instantiated `run_frames_amhp_m6` at `rfStepWHpM6 = 38,654,705,790`! -/

def rfStepWHpM6 : Nat :=
  rfStepW R_step_m6 2 (max (1 + Wire.srBGuest + 0) 0 + 0) (finBnd Wire.finBsGuest)

def bRFHpM6N (M : Nat) : Nat := (M + 1) * rfStepWHpM6

def bRFHpM6A (M : Nat) : Nat := (M + 1) * rfStepWHpM6 + (Bab_step_m6 + 2)

/-- **`run_frames` M6B pure-heap amortized gas-weighted bound** (`38.65B` per gas!). -/
theorem run_frames_amhp_m6 {M : Nat} (hM : M ≤ 30000002) :
    AmortCalleeHp σ guestCtx (nm "run_frames")
      (fun vs s => ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p (sg0 []).params vs ∧ PreInvX guestC tEV tCK GP GR M vs s Γ)
      (bRFHpM6N M) (bRFHpM6A M) := by
  have hF := fhypsB_of_stage (σ := σ)
  have hB := bundle_ofX_R (op_dispatch_jSpecB hF M (by omega)) (dispatch_costG hM)
    (fin_jSpec_guestR M) (fin_condCost_guestR M)
  have hRF := rfHyps_of_bundleX hB
  have hHM := rfHpMono_of_bundleX hB
  have hMain := run_frames_amhp_weighted_gen hRF hHM (op_dispatch_amhpE_m6 hM) (by unfold Bab_step_m6; omega)
  intro vs body callee rs hl
  refine (hMain vs body callee rs hl).pre fun s _ ⟨hloc, ⟨Γ, p, hG, _, _, ⟨hch, hΦ⟩, hJ⟩, hne⟩ =>
    ⟨hloc, ⟨⟨⟨Γ, hG, hch⟩, hJ⟩, hΦ⟩, hne⟩

#eval ("R_step_m6", R_step_m6)
#eval ("rfStepWHpM6", rfStepWHpM6)
#eval ("bRFHpM6N (2^24+2)", bRFHpM6N (2 ^ 24 + 2))
#eval ("bRFHpM6A (2^24+2)", bRFHpM6A (2 ^ 24 + 2))
#eval ("bRFHpM6N 30000002", bRFHpM6N 30000002)

end InitECandidate.Solver.M6

#print axioms InitECandidate.Solver.M6.op_dispatch_amhpE_m6
#print axioms InitECandidate.Solver.M6.run_frames_amhp_m6
