import InitECandidate.Solver.Walk.H23A
import InitECandidate.Solver.Divm.IncLoop
import InitECandidate.Solver.Bnm.HitDiv
import InitECandidate.Solver.ModB.Hold
import InitECandidate.Solver.Improvements.AcceptedBitLengthReturn
import InitECandidate.Solver.Spec.Fq12.Loops
import InitECandidate.Solver.Spec.Inv.Memcpy

/-!
# Fast bounds for core primitives (`Improvements/FastPrimitives.lean`)

1. `udivmod_cost_fast`: `udivmod` counts down `i = 64` to `0` (`≤ 65` ticks, down from `2^64 + 2`).
2. `izb_cost_small`: `is_zero_bytes(p, n)` with `n ≤ C` costs `≤ C + 1` ticks.
3. `precompile_index_cost_fast`: `precompile_index` calls `is_zero_bytes(addr, 18)` (`≤ 20` ticks, down from `2^64 + 2`).
4. `digits_len_cost_small`: `digits_len(p, n)` with `n ≤ 256` costs `≤ 256` ticks (down from `2^64 + 1`).
5. `bn_from_be_cost_small`: `bn_from_be(p, nbytes, d)` with `nbytes ≤ 1024` costs `≤ 1282` ticks (down from `2 × 2^64`).
6. `u256_exp_cost_fast` & `op_exp_cost_fast`: `u256_exp` loops `t <+ u256_bit_length(b) ≤ 256` (`≤ 4,888` ticks),
   dropping `op_exp` from `4.24 × 10^20` to `9.66 × 10^9`.
7. `op_log_cost_fast`: `u256_to_be32(t, topics + i * 32)` hits `topics + i * 32` at stride 32,
   dropping `op_log` unconditionally from `7.93 × 10^20` to `7.31 × 10^10`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Improvements.FastPrimitives
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.ModB
open InitECandidate.Solver.Divm
open ModexpLocalRules
open AcceptedCostOverrideRules

variable {σ : Type}

/-! ## Helper: `NonzeroCond` for signed `0 < i` -/

theorem nonzero_less_zero (i : MlS) :
    NonzeroCond σ i (.cmp .less (cw 0) (lv i)) := by
  intro s h
  obtain ⟨w, hw, hne⟩ := h
  obtain ⟨x, y, hx, hy, hv⟩ := ev_cmp_inv hw
  rw [ev_cw] at hx; cases hx
  rw [ev_lv] at hy
  refine ⟨y, hy, ?_⟩
  intro hy0
  subst hy0
  have hfalse : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .less (0#64) (0 : BitVec 64) = false := by decide
  rw [hfalse] at hv
  cases hv
  exact hne rfl

/-! ## 1. `udivmod` (`≤ 65` ticks) -/

def udivBody : ProgHOL 64 := (fnEntry Guest.Software.guestFn_udivmod).2.2.1

def udivLoopBody : ProgHOL 64 :=
  match udivBody with
  | .seq _ (.seq _ (.dec _ _ _ (.dec _ _ _ (.dec _ _ _ (.seq (.while _ b) _))))) => b
  | p => p

def udivLoopGuard : ExpHOL 64 := .cmp .less (cw 0) (lv (nm "i"))

theorem code_udivmod :
    guestCode (nm "udivmod") =
      some ([(nm "a", .one), (nm "b", .one)], udivBody, .comb [.one, .one]) := by
  have h : fnEntry Guest.Software.guestFn_udivmod =
      (nm "udivmod", [(nm "a", .one), (nm "b", .one)], udivBody, .comb [.one, .one]) := by
    unfold udivBody
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 33) (by decide)) ⟨_, rfl⟩ h

theorem udivBody_eq :
    udivBody =
      .seq (.ite (.cmp .equal (lv (nm "b")) (cw 0))
          (.call (some (none, none)) (nm "trap_with") [cw 2]) .skip)
        (.seq (.ite (.cmp .lower (lv (nm "a")) (lv (nm "b")))
            (.return (.rstruct [cw 0, lv (nm "a")])) .skip)
          (.dec (nm "q") .one (cw 0)
            (.dec (nm "r") .one (cw 0)
              (.dec (nm "i") .one (cw 64)
                (.seq (.while udivLoopGuard udivLoopBody)
                  (.return (.rstruct [lv (nm "q"), lv (nm "r")]))))))) := by
  unfold udivBody udivLoopBody udivLoopGuard
  conv => lhs; cbv
  conv => rhs; cbv

private theorem udivLoopBody_cost : Cost σ guestCtx udivLoopBody 0 := by
  unfold udivLoopBody udivBody
  exact Walk.cost_guest_costAH23 (by decide_cbv)

private theorem udivLoopBody_steps : Steps σ (nm "i") (· - 1) udivLoopBody :=
  stepsB_sound (nm "i") false udivLoopBody (by decide_cbv)

abbrev udivmodPFast : Nat := 65

theorem udivmod_cost_fast : CalleeCost σ guestCtx (nm "udivmod") udivmodPFast := by
  intro vs actual callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_udivmod] at hc
  have hact : actual = udivBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact, udivBody_eq]
  have htrap : Cost σ guestCtx (.call (some (none, none)) (nm "trap_with") [cw 2]) 1 := by
    have ht : CalleeCost σ guestCtx (nm "trap_with") 0 := Walk.hFind23_cost (by decide_cbv)
    exact cost_call (Bh := 0) ht (by intro _ _ _ _ h; cases h)
  have hloop : Inv.CostP σ guestCtx (fun s => wordOf s (nm "i") ≤ 64)
      (.while udivLoopGuard udivLoopBody) (64 * (0 + 1)) := by
    refine (Divm.loop_costP (I := fun _ => True) (cap := 64) (B := 0)
      (nonzero_less_zero (nm "i")) udivLoopBody_steps (fun _ _ => trivial)
      (Inv.costP_of_cost udivLoopBody_cost) (fun _ _ _ _ _ => trivial)).pre ?_
    intro s _ h; exact ⟨trivial, h⟩
  have hdec_i : Cost σ guestCtx
      (.dec (nm "i") .one (cw 64)
        (.seq (.while udivLoopGuard udivLoopBody) (.return (.rstruct [lv (nm "q"), lv (nm "r")]))))
      (64 * (0 + 1) + 0) := by
    apply Inv.cost_of_costP_true
    refine Inv.costP_dec fun s _ _ v hv _ => ?_
    rw [ev_cw] at hv; cases hv
    refine Inv.CostP.pre
      (Inv.costP_seq (R := fun _ => True) hloop (fun _ _ _ _ _ => trivial)
        (Inv.costP_of_cost (cost_return _))) ?_
    intro t _ ht
    subst ht
    simp only [wordOf, lk_set_self]
    decide
  refine (cost_seq (cost_ite htrap cost_skip)
    (cost_seq (cost_ite (cost_return _) cost_skip)
      (cost_dec (cost_dec hdec_i)))).mono (by unfold udivmodPFast; omega)

/-! ## 2. `is_zero_bytes` with small `n` and `precompile_index` (`≤ 20` ticks) -/

theorem izb_cost_small (C : Nat) (hC : C < 2 ^ 64) :
    Inv.CalleeCostP σ guestCtx (nm "is_zero_bytes")
      (fun vs _ => smallNat C vs[1]?) (C + 1) := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hall⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen Spec.Fq12.code_is_zero_bytes hl
  have h2 : vs.length = 2 := by rw [← hlen]; rfl
  have hbody : Inv.CostP σ guestCtx (fun s => smallNat C (s.locals.lookup (nm "n")))
      Spec.Fq12.izbBody (C + 1) := by
    unfold Spec.Fq12.izbBody Spec.Fq12.izbLoop
    refine Inv.costP_dec fun s _ hsn v hv _ => ?_
    rw [ev_cw] at hv; cases hv
    let izbB : ProgHOL 64 :=
      .seq (.ite (.cmp .notEqual (.loadByte (.op .add [lv (nm "p"), lv (nm "i")])) (cw 0))
          (.return (cw 0)) .skip)
        (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1]))
    have hloop : Inv.CostP σ guestCtx
        (fun t => smallNat C (t.locals.lookup (nm "n")) ∧
          ∃ w : BitVec 64, t.locals.lookup (nm "i") = some (.val (.word w)) ∧ w.toNat ≤ C)
        (.while (.cmp .lower (lv (nm "i")) (lv (nm "n"))) izbB)
        ((C + 1) * (0 + 1)) := by
      refine Divm.costP_while_inc_lowerV (I := fun t => smallNat C (t.locals.lookup (nm "n")))
        hC (fun _ h => h)
        (Inv.costP_of_cost (cost_seq (cost_ite (cost_return _) cost_skip) (cost_assign _ _ _)))
        ?_ (noContB_sound izbB (by decide_cbv)) (stepsB_sound (nm "i") true izbB (by decide_cbv)) ?_
      · intro t _ ⟨hN, _⟩ _ hr
        have hk := keepsB_sound (σ := σ) (nm "n") izbB (by decide_cbv) t (by simp [LoopExit, hr])
        rw [hk]; exact hN
      · intro t ⟨w, hw, hle⟩ z hz
        rw [hw] at hz; cases hz; exact hle
    refine Inv.CostP.mono (Inv.CostP.pre
      (Inv.costP_seq (R := fun _ => True) hloop (fun _ _ _ _ _ => trivial)
        (Inv.costP_of_cost (cost_return _))) ?_) (by omega)
    intro t _ ht
    subst ht
    refine ⟨?_, 0#64, lk_set_self _ _ _, Nat.zero_le _⟩
    rw [lk_set_ne _ _ (by decide)]; exact hsn
  refine Inv.CostP.pre hbody ?_
  rintro s _ ⟨hloc, h1⟩
  rw [List.getElem?_eq_getElem (by omega)] at h1
  have l1 := (hall 1 (by decide) (by omega)).1
  rw [hloc]; exact l1 ▸ h1

def piBody : ProgHOL 64 := (fnEntry Guest.Software.guestFn_precompile_index).2.2.1

def piRest : ProgHOL 64 :=
  match piBody with
  | .decCall _ _ _ _ r => r
  | p => p

theorem code_precompile_index :
    guestCode (nm "precompile_index") = some ([(nm "addr", .one)], piBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_precompile_index =
      (nm "precompile_index", [(nm "addr", .one)], piBody, .one) := by
    unfold piBody
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 822) (by decide)) ⟨_, rfl⟩ h

theorem piBody_eq :
    piBody = .decCall (nm "z") .one (nm "is_zero_bytes") [lv (nm "addr"), cw 18] piRest := by
  unfold piBody piRest
  conv => lhs; cbv
  conv => rhs; cbv

private theorem piRest_cost : Cost σ guestCtx piRest 0 := by
  unfold piRest piBody
  exact Walk.cost_guest_costAH23 (by decide_cbv)

abbrev precompileIndexPFast : Nat := 20

theorem precompile_index_cost_fast : CalleeCost σ guestCtx (nm "precompile_index") precompileIndexPFast := by
  intro vs actual callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_precompile_index] at hc
  have hact : actual = piBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact, piBody_eq]
  apply Inv.cost_of_costP_true
  refine Inv.CostP.mono (Band.costP_decCall (izb_cost_small 18 (by decide)) ?_ (funSpec_true _)
    (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost piRest_cost)) (by unfold precompileIndexPFast; omega)
  intro s _ _ vs' hvs' _
  obtain ⟨a0, r0, rfl, -, h1⟩ := evs_cons_inv hvs'
  obtain ⟨a1, r1, rfl, e1, -⟩ := evs_cons_inv h1
  rw [ev_cw] at e1; cases e1
  exact ⟨18#64, rfl, by decide⟩

/-! ## 3. `digits_len` (`≤ 256` ticks) and `bn_from_be` (`≤ 1282` ticks) for ModExp -/

def dlBody : ProgHOL 64 := (fnEntry Guest.Software.guestFn_digits_len).2.2.1

def dlLoopBody : ProgHOL 64 :=
  match dlBody with
  | .seq (.while _ b) _ => b
  | p => p

theorem code_digits_len :
    guestCode (nm "digits_len") = some ([(nm "p", .one), (nm "n", .one)], dlBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_digits_len =
      (nm "digits_len", [(nm "p", .one), (nm "n", .one)], dlBody, .one) := by
    unfold dlBody
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 66) (by decide)) ⟨_, rfl⟩ h

theorem dlBody_eq :
    dlBody = .seq (.while (.cmp .lower (cw 0) (lv (nm "n"))) dlLoopBody) (.return (cw 0)) := by
  unfold dlBody dlLoopBody
  conv => lhs; cbv
  conv => rhs; cbv

private theorem dlLoopBody_cost : Cost σ guestCtx dlLoopBody 0 := by
  unfold dlLoopBody dlBody
  exact Walk.cost_guest_costAH23 (by decide_cbv)

private theorem dlLoopBody_steps : Steps σ (nm "n") (· - 1) dlLoopBody :=
  stepsB_sound (nm "n") false dlLoopBody (by decide_cbv)

theorem digits_len_cost_small :
    Inv.CalleeCostP σ guestCtx (nm "digits_len") (fun vs _ => smallNat 256 vs[1]?) 256 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hall⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen code_digits_len hl
  have h2 : vs.length = 2 := by rw [← hlen]; rfl
  rw [dlBody_eq]
  have hloop : Inv.CostP σ guestCtx (fun s => wordOf s (nm "n") ≤ 256)
      (.while (.cmp .lower (cw 0) (lv (nm "n"))) dlLoopBody) (256 * (0 + 1)) := by
    refine (Divm.loop_costP (I := fun _ => True) (cap := 256) (B := 0)
      (nonzero_lower_zero (nm "n")) dlLoopBody_steps (fun _ _ => trivial)
      (Inv.costP_of_cost dlLoopBody_cost) (fun _ _ _ _ _ => trivial)).pre ?_
    intro s _ h; exact ⟨trivial, h⟩
  refine Inv.CostP.mono (Inv.CostP.pre
    (Inv.costP_seq (R := fun _ => True) hloop (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (cost_return _))) ?_) (by omega)
  rintro s _ ⟨hloc, h1⟩
  rw [List.getElem?_eq_getElem (by omega)] at h1
  obtain ⟨w, hw, hle⟩ := h1
  have l1 := (hall 1 (by decide) (by omega)).1
  have hlk : s.locals.lookup (nm "n") = some (.val (.word w)) := by
    rw [hloc]; exact l1.trans hw
  simp only [wordOf, hlk]; exact hle

def bfbBody : ProgHOL 64 := (fnEntry Guest.Software.guestFn_bn_from_be).2.2.1

def bfbLoop1Body : ProgHOL 64 :=
  match bfbBody with
  | .dec _ _ _ (.dec _ _ _ (.seq (.while _ b1) _)) => b1
  | p => p

def bfbLoop2Body : ProgHOL 64 :=
  match bfbBody with
  | .dec _ _ _ (.dec _ _ _ (.seq _ (.seq _ (.seq (.while _ b2) _)))) => b2
  | p => p

theorem code_bn_from_be :
    guestCode (nm "bn_from_be") =
      some ([(nm "p", .one), (nm "nbytes", .one), (nm "d", .one)], bfbBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_bn_from_be =
      (nm "bn_from_be", [(nm "p", .one), (nm "nbytes", .one), (nm "d", .one)], bfbBody, .one) := by
    unfold bfbBody
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 624) (by decide)) ⟨_, rfl⟩ h

theorem bfbBody_eq :
    bfbBody =
      .dec (nm "nd") .one (.shift .lsr (.op .add [lv (nm "nbytes"), cw 3]) (cw 2))
        (.dec (nm "i") .one (cw 0)
          (.seq (.while (.cmp .lower (lv (nm "i")) (lv (nm "nd"))) bfbLoop1Body)
            (.seq (.assign .local (nm "i") (cw 0))
              (.seq (.while (.cmp .lower (lv (nm "i")) (lv (nm "nbytes"))) bfbLoop2Body)
                (.return (lv (nm "nd"))))))) := by
  unfold bfbBody bfbLoop1Body bfbLoop2Body
  conv => lhs; cbv
  conv => rhs; cbv

private theorem bfbLoop1_cost : Cost σ guestCtx bfbLoop1Body 0 := by
  unfold bfbLoop1Body bfbBody; exact Walk.cost_guest_costAH23 (by decide_cbv)

private theorem bfbLoop2_cost : Cost σ guestCtx bfbLoop2Body 0 := by
  unfold bfbLoop2Body bfbBody; exact Walk.cost_guest_costAH23 (by decide_cbv)

theorem bn_from_be_cost_small :
    Inv.CalleeCostP σ guestCtx (nm "bn_from_be") (fun vs _ => smallNat 1024 vs[1]?) 1282 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hall⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen code_bn_from_be hl
  have h3 : vs.length = 3 := by rw [← hlen]; rfl
  rw [bfbBody_eq]
  let I1 : PanSemStateFiniteExact 64 σ → Prop := fun s =>
    smallNat 256 (s.locals.lookup (nm "nd")) ∧ smallNat 1024 (s.locals.lookup (nm "nbytes"))
  let I2 : PanSemStateFiniteExact 64 σ → Prop := fun s =>
    smallNat 1024 (s.locals.lookup (nm "nbytes"))
  have hloop2 : Inv.CostP σ guestCtx
      (fun t => I2 t ∧ ∃ w : BitVec 64, t.locals.lookup (nm "i") = some (.val (.word w)) ∧ w.toNat ≤ 1024)
      (.while (.cmp .lower (lv (nm "i")) (lv (nm "nbytes"))) bfbLoop2Body) ((1024 + 1) * (0 + 1)) := by
    refine Divm.costP_while_inc_lowerV (I := I2) (by decide) (fun _ h => h)
      (Inv.costP_of_cost bfbLoop2_cost) ?_ (noContB_sound bfbLoop2Body (by decide_cbv))
      (stepsB_sound (nm "i") true bfbLoop2Body (by decide_cbv)) ?_
    · intro t _ ⟨hN, _⟩ _ hr
      have hk := keepsB_sound (σ := σ) (nm "nbytes") bfbLoop2Body (by decide_cbv) t (by simp [LoopExit, hr])
      dsimp only [I2]; rw [hk]; exact hN
    · intro t ⟨w, hw, hle⟩ z hz; rw [hw] at hz; cases hz; exact hle
  have hloop1 : Inv.CostP σ guestCtx
      (fun t => I1 t ∧ ∃ w : BitVec 64, t.locals.lookup (nm "i") = some (.val (.word w)) ∧ w.toNat ≤ 256)
      (.while (.cmp .lower (lv (nm "i")) (lv (nm "nd"))) bfbLoop1Body) ((256 + 1) * (0 + 1)) := by
    refine Divm.costP_while_inc_lowerV (I := I1) (by decide) (fun _ h => h)
      (Inv.costP_of_cost bfbLoop1_cost) ?_ (noContB_sound bfbLoop1Body (by decide_cbv))
      (stepsB_sound (nm "i") true bfbLoop1Body (by decide_cbv)) ?_
    · intro t _ ⟨⟨hnd, hnb⟩, _⟩ _ hr
      have hk1 := keepsB_sound (σ := σ) (nm "nd") bfbLoop1Body (by decide_cbv) t (by simp [LoopExit, hr])
      have hk2 := keepsB_sound (σ := σ) (nm "nbytes") bfbLoop1Body (by decide_cbv) t (by simp [LoopExit, hr])
      exact ⟨by rw [hk1]; exact hnd, by rw [hk2]; exact hnb⟩
    · intro t ⟨⟨w, hw, hle⟩, _⟩ z hz; rw [hw] at hz; cases hz; exact hle
  have hkeep1 : Hoare σ guestCtx (fun t => I1 t)
      (.while (.cmp .lower (lv (nm "i")) (lv (nm "nd"))) bfbLoop1Body) (fun r t => r = none → I2 t) := by
    intro t _ hI1 _ hr
    have hk := keepsB_sound (σ := σ) (nm "nbytes")
      (.while (.cmp .lower (lv (nm "i")) (lv (nm "nd"))) bfbLoop1Body) (by decide_cbv) t (by simp [LoopExit, hr])
    dsimp only [I2]; rw [hk]; exact hI1.2
  have htail : Inv.CostP σ guestCtx I2
      (.seq (.assign .local (nm "i") (cw 0))
        (.seq (.while (.cmp .lower (lv (nm "i")) (lv (nm "nbytes"))) bfbLoop2Body) (.return (lv (nm "nd")))))
      (0 + ((1024 + 1) * (0 + 1) + 0)) := by
    refine Inv.costP_seq (R := fun t => I2 t ∧ ∃ w : BitVec 64, t.locals.lookup (nm "i") = some (.val (.word w)) ∧ w.toNat ≤ 1024)
      (Inv.costP_of_cost (cost_assign _ _ _)) ?_
      (Inv.costP_seq (R := fun _ => True) hloop2 (fun _ _ _ _ _ => trivial)
        (Inv.costP_of_cost (cost_return _)))
    exact hoare_assign fun s _ hI2 v hv _ _ => by
      rw [ev_cw] at hv; cases hv
      refine ⟨?_, 0#64, lk_set_self _ _ _, Nat.zero_le _⟩
      dsimp only [I2]; rw [lk_set_ne _ _ (by decide)]; exact hI2
  have hbody : Inv.CostP σ guestCtx I2
      (.dec (nm "nd") .one (.shift .lsr (.op .add [lv (nm "nbytes"), cw 3]) (cw 2))
        (.dec (nm "i") .one (cw 0)
          (.seq (.while (.cmp .lower (lv (nm "i")) (lv (nm "nd"))) bfbLoop1Body)
            (.seq (.assign .local (nm "i") (cw 0))
              (.seq (.while (.cmp .lower (lv (nm "i")) (lv (nm "nbytes"))) bfbLoop2Body)
                (.return (lv (nm "nd")))))))) 1282 := by
    refine Inv.costP_dec fun s _ hI2 vnd hvnd _ => ?_
    obtain ⟨M, hM, hM1⟩ := hI2
    have hnd256 : smallNat 256 (some vnd) := by
      have hv' : ev s (.shift .lsr (.op .add [lv (nm "nbytes"), cw 3]) (cw 2)) = some vnd := hvnd
      rw [ev_shift (ev_add2 (by rw [ev_lv]; exact hM) (ev_cw s 3)) (ev_cw s 2)] at hv'
      simp only [wordShiftHOL] at hv'
      have h2 : ¬ ((2#64).toNat ≠ 0 ∧ 64 ≤ (2#64).toNat) := by decide
      rw [if_neg h2] at hv'
      simp only [Option.map_some, Option.some.injEq] at hv'
      subst hv'
      refine ⟨_, rfl, ?_⟩
      have h3 : (M + 3#64).toNat = M.toNat + 3 := by rw [BitVec.toNat_add]; simp; omega
      rw [BitVec.toNat_ushiftRight, h3, Nat.shiftRight_eq_div_pow]; simp; omega
    refine Inv.costP_dec fun s1 _ hs1 vi hvi _ => ?_
    subst hs1
    rw [ev_cw] at hvi; cases hvi
    refine Inv.CostP.mono (Inv.CostP.pre
      (Inv.costP_seq (R := I2) hloop1 (fun s2 hs2 hp2 htr2 hr2 => hkeep1 s2 hs2 hp2.1 htr2 hr2) htail) ?_) (by omega)
    intro t _ ht
    subst ht
    refine ⟨⟨?_, ?_⟩, 0#64, lk_set_self _ _ _, Nat.zero_le _⟩
    · rw [lk_set_ne _ _ (by decide), lk_set_self]; exact hnd256
    · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact ⟨M, hM, hM1⟩
  refine Inv.CostP.pre hbody ?_
  rintro s _ ⟨hloc, h1⟩
  rw [List.getElem?_eq_getElem (by omega)] at h1
  have l1 := (hall 1 (by decide) (by omega)).1
  dsimp only [I2]; rw [hloc]; exact l1 ▸ h1

/-! ## 4. `u256_exp` (`≤ 4,888` ticks) and `op_exp` (`≤ 9.66 × 10^9` ticks) -/

def u256ExpBody : ProgHOL 64 := (fnEntry Guest.Software.guestFn_u256_exp).2.2.1

def u256ExpLoopBody : ProgHOL 64 :=
  match u256ExpBody with
  | .dec _ _ _ (.dec _ _ _ (.decCall _ _ _ _ (.dec _ _ _ (.seq (.while _ b) _)))) => b
  | p => p

theorem code_u256_exp :
    guestCode (nm "u256_exp") =
      some ([(nm "a", .comb [.one, .one, .one, .one]), (nm "b", .comb [.one, .one, .one, .one])],
        u256ExpBody, .comb [.one, .one, .one, .one]) := by
  have h : fnEntry Guest.Software.guestFn_u256_exp =
      (nm "u256_exp", [(nm "a", .comb [.one, .one, .one, .one]), (nm "b", .comb [.one, .one, .one, .one])],
        u256ExpBody, .comb [.one, .one, .one, .one]) := by
    unfold u256ExpBody
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 80) (by decide)) ⟨_, rfl⟩ h

theorem u256ExpBody_eq :
    u256ExpBody =
      .dec (nm "result") (.comb [.one, .one, .one, .one]) (.rstruct [cw 1, cw 0, cw 0, cw 0])
        (.dec (nm "base") (.comb [.one, .one, .one, .one]) (lv (nm "a"))
          (.decCall (nm "len") .one (nm "u256_bit_length") [lv (nm "b")]
            (.dec (nm "t") .one (cw 0)
              (.seq (.while (.cmp .lower (lv (nm "t")) (lv (nm "len"))) u256ExpLoopBody)
                (.return (lv (nm "result"))))))) := by
  unfold u256ExpBody u256ExpLoopBody
  conv => lhs; cbv
  conv => rhs; cbv

private theorem u256ExpLoopBody_cost : Cost σ guestCtx u256ExpLoopBody 18 := by
  unfold u256ExpLoopBody u256ExpBody
  exact Walk.cost_guest_costAH23 (by decide_cbv)

abbrev u256ExpPFast : Nat := 4888

theorem u256_exp_cost_fast : CalleeCost σ guestCtx (nm "u256_exp") u256ExpPFast := by
  intro vs actual callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_u256_exp] at hc
  have hact : actual = u256ExpBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact, u256ExpBody_eq]
  have hbl : CalleeCost σ guestCtx (nm "u256_bit_length") 4 := Walk.hFind23_cost (by decide_cbv)
  have hloop : Inv.CostP σ guestCtx
      (fun t => smallNat 256 (t.locals.lookup (nm "len")) ∧
        ∃ w : BitVec 64, t.locals.lookup (nm "t") = some (.val (.word w)) ∧ w.toNat ≤ 256)
      (.while (.cmp .lower (lv (nm "t")) (lv (nm "len"))) u256ExpLoopBody)
      ((256 + 1) * (18 + 1)) := by
    refine Divm.costP_while_inc_lowerV (I := fun t => smallNat 256 (t.locals.lookup (nm "len")))
      (by decide) (fun _ h => h)
      (Inv.costP_of_cost u256ExpLoopBody_cost) ?_
      (noContB_sound u256ExpLoopBody (by decide_cbv))
      (stepsB_sound (nm "t") true u256ExpLoopBody (by decide_cbv)) ?_
    · intro t _ ⟨hL, _⟩ _ hr
      have hk := keepsB_sound (σ := σ) (nm "len") u256ExpLoopBody (by decide_cbv) t (by simp [LoopExit, hr])
      rw [hk]; exact hL
    · intro t ⟨w, hw, hle⟩ z hz; rw [hw] at hz; cases hz; exact hle
  have hcont : Inv.CostP σ guestCtx (fun s => smallNat 256 (s.locals.lookup (nm "len")))
      (.dec (nm "t") .one (cw 0)
        (.seq (.while (.cmp .lower (lv (nm "t")) (lv (nm "len"))) u256ExpLoopBody)
          (.return (lv (nm "result"))))) ((256 + 1) * (18 + 1) + 0) := by
    refine Inv.costP_dec fun s _ hL v hv _ => ?_
    rw [ev_cw] at hv; cases hv
    refine Inv.CostP.pre
      (Inv.costP_seq (R := fun _ => True) hloop (fun _ _ _ _ _ => trivial)
        (Inv.costP_of_cost (cost_return _))) ?_
    intro t _ ht; subst ht
    refine ⟨?_, 0#64, lk_set_self _ _ _, Nat.zero_le _⟩
    rw [lk_set_ne _ _ (by decide)]; exact hL
  have hdc : Cost σ guestCtx
      (.decCall (nm "len") .one (nm "u256_bit_length") [lv (nm "b")]
        (.dec (nm "t") .one (cw 0)
          (.seq (.while (.cmp .lower (lv (nm "t")) (lv (nm "len"))) u256ExpLoopBody)
            (.return (lv (nm "result")))))) (1 + 4 + ((256 + 1) * (18 + 1) + 0)) := by
    apply Inv.cost_of_costP_true
    refine Band.costP_decCall
      (Inv.calleeCostP_of_calleeCost hbl : Inv.CalleeCostP σ guestCtx (nm "u256_bit_length") (fun _ _ => True) 4)
      (fun _ _ _ _ _ _ => trivial)
      (AcceptedBitLengthReturn.funSpec_u256_bit_length_le guestCtx_code) ?_
    intro s _ _ vs' _ callee' v st hR _ _
    obtain ⟨N, hN, hN2⟩ := hR v rfl
    refine hcont.pre ?_
    intro t _ ht; subst ht
    rw [lk_set_self]; exact ⟨N, by rw [hN], hN2⟩
  exact Cost.mono (cost_dec (cost_dec hdc)) (by unfold u256ExpPFast; omega)

abbrev opExpPFast : Nat := 9663681333

private def opExpTbl : TblState :=
  overrideCost (overrideCost (overrideCost (overrideCost (overrideCost (overrideCost
    (([], [], []) : TblState)
    (nm "stack_pop") 0)
    (nm "u256_byte_length") 5)
    (nm "charge_gas") 0)
    (nm "u256_exp") u256ExpPFast)
    (nm "stack_push") 9663676433)
    (nm "pc_add") 0

private theorem opExpTbl_sound : StateSound σ guestCtx opExpTbl := by
  unfold opExpTbl
  exact overrideCost_sound (overrideCost_sound (overrideCost_sound (overrideCost_sound
    (overrideCost_sound (overrideCost_sound stateSound_empty
      (Walk.hFind23_cost (by decide_cbv)))
      (Walk.hFind23_cost (by decide_cbv)))
      (Walk.hFind23_cost (by decide_cbv)))
      u256_exp_cost_fast)
      (Walk.hFind23_cost (by decide_cbv)))
      (Walk.hFind23_cost (by decide_cbv))

theorem op_exp_cost_fast : CalleeCost σ guestCtx (nm "op_exp") opExpPFast :=
  CompactCostReplay.callee_cost (B := opExpPFast)
    (p := declPair Guest.Software.guestFn_op_exp) opExpTbl_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 484) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

/-! ## 5. `op_log` (`≤ 7.31 × 10^{10}` ticks unconditionally via stride-32 hit of `u256_to_be32`) -/

private theorem storeByte_hit {s : PanSemStateFiniteExact 64 σ} {a v : ExpHOL 64}
    (htr : Tracked (evaluateHOLFiniteState s (.storeByte a v)).1) :
    ∃ w, ev s a = some (.val (.word w)) ∧ Hit s.memaddrs w := by
  rw [evaluateHOLFiniteState_eq_evaluate_def] at htr
  dsimp only at htr
  split at htr
  · rename_i w ha
    split at htr
    · rename_i wv hv
      split at htr
      · rename_i mem' hms
        obtain ⟨hba, -⟩ := Spec.Inv.storeByte_eq hms
        exact ⟨w, ha, Or.inr hba⟩
      · cases htr
    · cases htr
  · cases htr

private theorem store1_word_hit {s : PanSemStateFiniteExact 64 σ} {a v : ExpHOL 64} {wv : BitVec 64}
    (hv : ev s v = some (.val (.word wv)))
    (htr : Tracked (evaluateHOLFiniteState s (.store a v)).1) :
    ∃ w, ev s a = some (.val (.word w)) ∧ Hit s.memaddrs w := by
  rw [evaluateHOLFiniteState_eq_evaluate_def] at htr
  dsimp only at htr
  split at htr
  · rename_i w ha
    split at htr
    · rename_i vv hvv
      have hveq : vv = .val (.word wv) := Option.some.inj (hvv.symm.trans hv)
      subst hveq
      split at htr
      · rename_i mem' hms
        obtain ⟨hma, -⟩ := Spec.Inv.store_word_dom hms
        exact ⟨w, ha, Or.inl hma⟩
      · cases htr
    · cases htr
  · cases htr

theorem code_st_be32 :
    guestCode (nm "st_be32") =
      some ([(nm "p", .one), (nm "v", .one)], (fnEntry Guest.Software.guestFn_st_be32).2.2.1, .one) := by
  have h : fnEntry Guest.Software.guestFn_st_be32 =
      (nm "st_be32", [(nm "p", .one), (nm "v", .one)], (fnEntry Guest.Software.guestFn_st_be32).2.2.1, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 27) (by decide)) ⟨_, rfl⟩ h

theorem code_st_be64 :
    guestCode (nm "st_be64") =
      some ([(nm "p", .one), (nm "v", .one)], (fnEntry Guest.Software.guestFn_st_be64).2.2.1, .one) := by
  have h : fnEntry Guest.Software.guestFn_st_be64 =
      (nm "st_be64", [(nm "p", .one), (nm "v", .one)], (fnEntry Guest.Software.guestFn_st_be64).2.2.1, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 28) (by decide)) ⟨_, rfl⟩ h

theorem code_u256_to_be32 :
    guestCode (nm "u256_to_be32") =
      some ([(nm "a", .comb [.one, .one, .one, .one]), (nm "out", .one)],
        (fnEntry Guest.Software.guestFn_u256_to_be32).2.2.1, .one) := by
  have h : fnEntry Guest.Software.guestFn_u256_to_be32 =
      (nm "u256_to_be32", [(nm "a", .comb [.one, .one, .one, .one]), (nm "out", .one)],
        (fnEntry Guest.Software.guestFn_u256_to_be32).2.2.1, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 87) (by decide)) ⟨_, rfl⟩ h

private theorem seq_first_tracked {s : PanSemStateFiniteExact 64 σ} {p q : ProgHOL 64}
    (htr : Tracked (evaluateHOLFiniteState s (.seq p q)).1) :
    Tracked (evaluateHOLFiniteState s p).1 := by
  rw [evaluateHOLFiniteState_eq_evaluate_def] at htr
  dsimp only at htr
  cases hp : (evaluateHOLFiniteState s p).1 with
  | none => trivial
  | some r => simp [hp] at htr; exact htr

theorem funSpec_st_be32_hit :
    FunSpec σ guestCtx (nm "st_be32")
      (fun vs _ r _ => ∀ v, r = .returned v → ∀ p varg, vs = [.val (.word p), varg] → Hit guestCtx.memaddrs p) := by
  intro vs body callee rs hl s hs hloc r hr v hret p varg hvs
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hall⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen code_st_be32 hl
  subst hvs hret
  have h2 : ([.val (.word p), varg] : List (ValueHOL 64)).length = 2 := rfl
  have hp : s.locals.lookup (nm "p") = some (.val (.word p)) := by
    have l0 := (hall 0 (by decide) (by omega)).1; rw [hloc]; exact l0
  have hbody_eq : ∃ rest, (fnEntry Guest.Software.guestFn_st_be32).2.2.1 =
      .seq (.storeByte (lv (nm "p")) (.shift .lsr (lv (nm "v")) (cw 24))) rest := by
    refine ⟨match (fnEntry Guest.Software.guestFn_st_be32).2.2.1 with | .seq _ r => r | x => x, ?_⟩
    conv => lhs; cbv
    conv => rhs; cbv
  obtain ⟨rest, hbe⟩ := hbody_eq
  rw [hbe] at hr
  have htr : Tracked (evaluateHOLFiniteState s (.seq (.storeByte (lv (nm "p")) (.shift .lsr (lv (nm "v")) (cw 24))) rest)).1 := by
    rw [hr]; trivial
  obtain ⟨w, hw, hhit⟩ := storeByte_hit (seq_first_tracked htr)
  rw [ev_lv, hp] at hw; cases hw
  rw [← hs.2.1]; exact hhit

theorem funSpec_st_be64_hit :
    FunSpec σ guestCtx (nm "st_be64")
      (fun vs _ r _ => ∀ v, r = .returned v → ∀ p varg, vs = [.val (.word p), varg] → Hit guestCtx.memaddrs p) := by
  intro vs body callee rs hl s hs hloc r hr v hret p varg hvs
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hall⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen code_st_be64 hl
  subst hvs hret
  have h2 : ([.val (.word p), varg] : List (ValueHOL 64)).length = 2 := rfl
  have hp : s.locals.lookup (nm "p") = some (.val (.word p)) := by
    have l0 := (hall 0 (by decide) (by omega)).1; rw [hloc]; exact l0
  have hbody_eq : ∃ rest1 rest2, (fnEntry Guest.Software.guestFn_st_be64).2.2.1 =
      .seq (.ite (.cmp .equal (.op .and [lv (nm "p"), cw 7]) (cw 0))
          (.decCall (nm "w") .one (nm "bswap64") [lv (nm "v")] (.seq (.store (lv (nm "p")) (lv (nm "w"))) rest1))
          .skip)
        (.seq (.call (some (none, none)) (nm "st_be32") [lv (nm "p"), .shift .lsr (lv (nm "v")) (cw 32)]) rest2) := by
    refine ⟨match (fnEntry Guest.Software.guestFn_st_be64).2.2.1 with
            | .seq (.ite _ (.decCall _ _ _ _ (.seq _ r1)) _) _ => r1 | x => x,
            match (fnEntry Guest.Software.guestFn_st_be64).2.2.1 with
            | .seq _ (.seq _ r2) => r2 | x => x, ?_⟩
    conv => lhs; cbv
    conv => rhs; cbv
  obtain ⟨rest1, rest2, hbe⟩ := hbody_eq
  rw [hbe] at hr
  have hhoare : Hoare σ guestCtx (fun t => t.locals.lookup (nm "p") = some (.val (.word p)))
      (.seq (.ite (.cmp .equal (.op .and [lv (nm "p"), cw 7]) (cw 0))
          (.decCall (nm "w") .one (nm "bswap64") [lv (nm "v")] (.seq (.store (lv (nm "p")) (lv (nm "w"))) rest1))
          .skip)
        (.seq (.call (some (none, none)) (nm "st_be32") [lv (nm "p"), .shift .lsr (lv (nm "v")) (cw 32)]) rest2))
      (fun r' _ => ∀ v', r' = some (.returned v') → Hit guestCtx.memaddrs p) := by
    refine hoare_seq (R := fun r' t =>
        (r' = none → t.locals.lookup (nm "p") = some (.val (.word p)) ∨ Hit guestCtx.memaddrs p) ∧
        (∀ v', r' = some (.returned v') → Hit guestCtx.memaddrs p)) ?_ ?_ ?_
    · refine hoare_ite ?_ (hoare_skip fun t _ ⟨hp', _⟩ => ⟨fun _ => Or.inl hp', fun _ h => by cases h⟩)
      refine hoare_decCallS (funSpec_true _) ?_
      intro t _ ⟨hp', _⟩ _ _ _ wv st _ _ hsh
      cases wv with
      | val hl' =>
        cases hl' with
        | word wv' =>
          intro u hu hu_eq htru
          subst hu_eq
          have hpu : (setVarHOLFinite (nm "w") (.val (.word wv')) { st with locals := t.locals }).locals.lookup (nm "p") =
              some (.val (.word p)) := by rw [lk_set_ne _ _ (by decide)]; exact hp'
          have hwu : (setVarHOLFinite (nm "w") (.val (.word wv')) { st with locals := t.locals }).locals.lookup (nm "w") =
              some (.val (.word wv')) := lk_set_self _ _ _
          obtain ⟨w, hw, hhit⟩ := store1_word_hit (wv := wv') (by rw [ev_lv]; exact hwu) (seq_first_tracked htru)
          rw [ev_lv, hpu] at hw; cases hw
          rw [hu.2.1] at hhit
          exact ⟨fun _ => Or.inr hhit, fun _ _ => hhit⟩
      | rStruct _ => simp [shapeOfHOLExact, shapeEqHOL] at hsh
      | nStruct _ => simp [shapeOfHOLExact, shapeEqHOL] at hsh
    · intro r' _ _ _ _ h v' hv'; exact h.2 v' hv'
    · refine hoare_seq (R := fun _ _ => Hit guestCtx.memaddrs p) ?_ (fun _ _ _ _ _ h _ _ => h)
        (fun _ _ h _ _ _ => h)
      intro t ht hdisj htrt
      rcases hdisj.1 rfl with hpt | hhit
      · refine hoare_callD (P := fun t => t.locals.lookup (nm "p") = some (.val (.word p)))
          (Q := fun _ _ => Hit guestCtx.memaddrs p)
          funSpec_st_be32_hit ?_ t ht hpt htrt
        intro s1 _ h1 vs' hvs' _ v' _ hR _
        obtain ⟨a0, r0, rfl, e0, h1'⟩ := evs_cons_inv hvs'
        obtain ⟨a1, r1, rfl, -, h2'⟩ := evs_cons_inv h1'
        rw [evs_nil] at h2'; cases h2'
        rw [ev_lv, h1] at e0; cases e0
        exact hR v' rfl p a1 rfl
      · exact hhit
  exact hhoare s hs hp (by rw [hr]; trivial) v hr

theorem funSpec_u256_to_be32_hit :
    FunSpec σ guestCtx (nm "u256_to_be32")
      (fun vs _ r _ => ∀ v, r = .returned v → ∀ a out, vs = [a, .val (.word out)] → Hit guestCtx.memaddrs out) := by
  intro vs body callee rs hl s hs hloc r hr v hret a out hvs
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, hlen, hall⟩ := InitECandidate.Solver.MemSafe.lookupCode_gen code_u256_to_be32 hl
  subst hvs hret
  have h2 : ([a, .val (.word out)] : List (ValueHOL 64)).length = 2 := rfl
  have hout : s.locals.lookup (nm "out") = some (.val (.word out)) := by
    have l1 := (hall 1 (by decide) (by omega)).1; rw [hloc]; exact l1
  have hbody_eq : ∃ rest1 rest2, (fnEntry Guest.Software.guestFn_u256_to_be32).2.2.1 =
      .seq (.ite (.cmp .equal (.op .and [lv (nm "out"), cw 7]) (cw 0))
          (.decCall (nm "w") .one (nm "bswap64") [.rfield 3 (lv (nm "a"))] (.seq (.store (lv (nm "out")) (lv (nm "w"))) rest1))
          .skip)
        (.seq (.call (some (none, none)) (nm "st_be64") [lv (nm "out"), .rfield 3 (lv (nm "a"))]) rest2) := by
    refine ⟨match (fnEntry Guest.Software.guestFn_u256_to_be32).2.2.1 with
            | .seq (.ite _ (.decCall _ _ _ _ (.seq _ r1)) _) _ => r1 | x => x,
            match (fnEntry Guest.Software.guestFn_u256_to_be32).2.2.1 with
            | .seq _ (.seq _ r2) => r2 | x => x, ?_⟩
    conv => lhs; cbv
    conv => rhs; cbv
  obtain ⟨rest1, rest2, hbe⟩ := hbody_eq
  rw [hbe] at hr
  have hhoare : Hoare σ guestCtx (fun t => t.locals.lookup (nm "out") = some (.val (.word out)))
      (.seq (.ite (.cmp .equal (.op .and [lv (nm "out"), cw 7]) (cw 0))
          (.decCall (nm "w") .one (nm "bswap64") [.rfield 3 (lv (nm "a"))] (.seq (.store (lv (nm "out")) (lv (nm "w"))) rest1))
          .skip)
        (.seq (.call (some (none, none)) (nm "st_be64") [lv (nm "out"), .rfield 3 (lv (nm "a"))]) rest2))
      (fun r' _ => ∀ v', r' = some (.returned v') → Hit guestCtx.memaddrs out) := by
    refine hoare_seq (R := fun r' t =>
        (r' = none → t.locals.lookup (nm "out") = some (.val (.word out)) ∨ Hit guestCtx.memaddrs out) ∧
        (∀ v', r' = some (.returned v') → Hit guestCtx.memaddrs out)) ?_ ?_ ?_
    · refine hoare_ite ?_ (hoare_skip fun t _ ⟨hp', _⟩ => ⟨fun _ => Or.inl hp', fun _ h => by cases h⟩)
      refine hoare_decCallS (funSpec_true _) ?_
      intro t _ ⟨hp', _⟩ _ _ _ wv st _ _ hsh
      cases wv with
      | val hl' =>
        cases hl' with
        | word wv' =>
          intro u hu hu_eq htru
          subst hu_eq
          have hpu : (setVarHOLFinite (nm "w") (.val (.word wv')) { st with locals := t.locals }).locals.lookup (nm "out") =
              some (.val (.word out)) := by rw [lk_set_ne _ _ (by decide)]; exact hp'
          have hwu : (setVarHOLFinite (nm "w") (.val (.word wv')) { st with locals := t.locals }).locals.lookup (nm "w") =
              some (.val (.word wv')) := lk_set_self _ _ _
          obtain ⟨w, hw, hhit⟩ := store1_word_hit (wv := wv') (by rw [ev_lv]; exact hwu) (seq_first_tracked htru)
          rw [ev_lv, hpu] at hw; cases hw
          rw [hu.2.1] at hhit
          exact ⟨fun _ => Or.inr hhit, fun _ _ => hhit⟩
      | rStruct _ => simp [shapeOfHOLExact, shapeEqHOL] at hsh
      | nStruct _ => simp [shapeOfHOLExact, shapeEqHOL] at hsh
    · intro r' _ _ _ _ h v' hv'; exact h.2 v' hv'
    · refine hoare_seq (R := fun _ _ => Hit guestCtx.memaddrs out) ?_ (fun _ _ _ _ _ h _ _ => h)
        (fun _ _ h _ _ _ => h)
      intro t ht hdisj htrt
      rcases hdisj.1 rfl with hpt | hhit
      · refine hoare_callD (P := fun t => t.locals.lookup (nm "out") = some (.val (.word out)))
          (Q := fun _ _ => Hit guestCtx.memaddrs out)
          funSpec_st_be64_hit ?_ t ht hpt htrt
        intro s1 _ h1 vs' hvs' _ v' _ hR _
        obtain ⟨a0, r0, rfl, e0, h1'⟩ := evs_cons_inv hvs'
        obtain ⟨a1, r1, rfl, -, h2'⟩ := evs_cons_inv h1'
        rw [evs_nil] at h2'; cases h2'
        rw [ev_lv, h1] at e0; cases e0
        exact hR v' rfl out a1 rfl
      · exact hhit
  exact hhoare s hs hout (by rw [hr]; trivial) v hr

def opLogBody : ProgHOL 64 := (fnEntry Guest.Software.guestFn_op_log).2.2.1

def opLogLoopBody : ProgHOL 64 :=
  .decCall (nm "t") (.comb [.one, .one, .one, .one]) (nm "stack_pop") []
    (.seq (.call (some (none, none)) (nm "u256_to_be32")
        [lv (nm "t"), .op .add [lv (nm "topics"), .panop .mul [lv (nm "i"), cw 32]]])
      (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1])))

def opLogLoop : ProgHOL 64 :=
  .while (.cmp .less (lv (nm "i")) (lv (nm "ntopics"))) opLogLoopBody

def opLogTail : ProgHOL 64 :=
  match opLogBody with
  | .decCall _ _ _ _ (.decCall _ _ _ _ (.seq _ (.decCall _ _ _ _ (.decCall _ _ _ _
      (.decCall _ _ _ _ (.decCall _ _ _ _ (.seq _ (.seq _ (.decCall _ _ _ _
        (.dec _ _ _ (.seq _ t))))))))))) => t
  | p => p

theorem code_op_log :
    guestCode (nm "op_log") = some ([(nm "ntopics", .one)], opLogBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_op_log =
      (nm "op_log", [(nm "ntopics", .one)], opLogBody, .one) := by
    unfold opLogBody
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 524) (by decide)) ⟨_, rfl⟩ h

private theorem opLogLoopBody_hits : Bnm.HitsAt (σ := σ) (nm "topics") (nm "i") 32 opLogLoopBody := by
  intro t ht hc
  let Goal : Prop :=
    ∃ R I : BitVec 64, t.locals.lookup (nm "topics") = some (.val (.word R)) ∧
      t.locals.lookup (nm "i") = some (.val (.word I)) ∧
      Hit guestCtx.memaddrs (R + I * BitVec.ofNat 64 32)
  have H : Hoare σ guestCtx (fun s => s = t) opLogLoopBody
      (fun r _ => r = none ∨ r = some .continue → Goal) := by
    unfold opLogLoopBody
    refine hoare_decCallS (funSpec_true _) ?_
    intro s _ hst _ _ _ vt st _ _ _
    subst s
    refine hoare_seq (R := fun r _ => r = none ∧ Goal) ?_ ?_ ?_
    · refine hoare_callD funSpec_u256_to_be32_hit ?_
      intro s1 _ hs1 vs' hvs' _ v' _ hR _
      subst hs1
      obtain ⟨a0, r0, rfl, -, h1'⟩ := evs_cons_inv hvs'
      obtain ⟨a1, r1, rfl, e1, h2'⟩ := evs_cons_inv h1'
      rw [evs_nil] at h2'; cases h2'
      obtain ⟨R, M, hR', hM', ha1⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv e1
      subst ha1
      set u := setVarHOLFinite (nm "t") vt { st with locals := t.locals } with hudef
      have hM'' : ev u (.panop .mul [lv (nm "i"), cw 32]) = some (.val (.word M)) := hM'
      simp only [ev, lv, cw, evalHOLExact, evalListHOLExact] at hM''
      rcases hi' : u.locals.lookup (nm "i") with _ | vi
      · rw [hi'] at hM''; simp at hM''
      · rw [hi'] at hM''
        cases vi with
        | val hli =>
          cases hli with
          | word I =>
            simp only [panOpHOL, Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq,
              List.all_cons, List.all_nil, valueIsWord, Bool.and_true, ite_true,
              List.map_cons, List.map_nil, valueWord, Option.map_some] at hM''
            have hM_eq : M = I * BitVec.ofNat 64 32 := by simpa using hM''.symm
            subst hM_eq
            have hRt : t.locals.lookup (nm "topics") = some (.val (.word R)) := by
              have hR1 : u.locals.lookup (nm "topics") = some (.val (.word R)) := hR'
              rw [hudef, lk_set_ne _ _ (by decide)] at hR1; exact hR1
            have hIt : t.locals.lookup (nm "i") = some (.val (.word I)) := by
              have hI1 : u.locals.lookup (nm "i") = some (.val (.word I)) := hi'
              rw [hudef, lk_set_ne _ _ (by decide)] at hI1; exact hI1
            exact ⟨rfl, R, I, hRt, hIt, hR v' rfl a0 (R + I * BitVec.ofNat 64 32) rfl⟩
        | rStruct _ => simp [valueIsWord] at hM''
        | nStruct _ => simp [valueIsWord] at hM''
    · intro r' _ _ hr' _ h _; exact absurd h.1 hr'
    · exact hoare_assign fun _ _ hF _ _ _ _ => hF.2
  have htr : Tracked (evaluateHOLFiniteState t opLogLoopBody).1 := by
    rcases hc with h | h <;> rw [h] <;> trivial
  exact H t ht rfl htr hc

private theorem opLogLoopBody_cost : Cost σ guestCtx opLogLoopBody 22 := by
  unfold opLogLoopBody
  exact Walk.cost_guest_costAH23 (by decide_cbv)

private theorem opLogLoop_cost :
    Cost σ guestCtx opLogLoop (((2 ^ 35 + 8) / 32 + 2) * (22 + 1)) :=
  Bnm.cost_while_hit_div (by decide) (by decide) opLogLoopBody_cost opLogLoopBody_hits
    (by decide_cbv) (by decide_cbv)

private theorem opLogTail_cost : Cost σ guestCtx opLogTail 48318382171 := by
  unfold opLogTail opLogBody
  exact Walk.cost_guest_costAH23 (by decide_cbv)

abbrev opLogPFast : Nat := 73062917950

theorem op_log_cost_fast : CalleeCost σ guestCtx (nm "op_log") opLogPFast := by
  intro vs actual callee rs hl
  obtain ⟨ps, hc⟩ := lookupCode_some hl
  rw [guestCtx_code, code_op_log] at hc
  have hact : actual = opLogBody := (congrArg (fun e => e.2.1) (Option.some.inj hc)).symm
  rw [hact]
  have hbody : opLogBody =
      .decCall (nm "start") (.comb [.one, .one, .one, .one]) (nm "stack_pop") []
        (.decCall (nm "size") (.comb [.one, .one, .one, .one]) (nm "stack_pop") []
          (.seq (.ite (.cmp .lower (.load .one (.op .add [.var .global (nm "ev"), cw 16])) (lv (nm "ntopics")))
              (.raise (nm "EvmErr") (cw 2)) .skip)
            (.decCall (nm "n") .one (nm "sat_word") [lv (nm "size")]
              (.decCall (nm "x") (.comb [.one, .one]) (nm "extend_memory_cost1") [lv (nm "start"), lv (nm "size")]
                (.decCall (nm "dc") (.comb [.one, .one]) (nm "mul64x64") [cw 8, lv (nm "n")]
                  (.decCall (nm "cost") .one (nm "add_sat")
                      [.op .add [cw 375, .panop .mul [cw 375, lv (nm "ntopics")]], .rfield 0 (lv (nm "x"))]
                    (.seq (.ite (.cmp .notEqual (.rfield 1 (lv (nm "dc"))) (cw 0))
                        (.assign .local (nm "cost") (cw 18446744073709551615))
                        (.call (some (some (.local, nm "cost"), none)) (nm "add_sat") [lv (nm "cost"), .rfield 0 (lv (nm "dc"))]))
                      (.seq (.call (some (none, none)) (nm "charge_gas") [lv (nm "cost")])
                        (.decCall (nm "topics") .one (nm "alloc") [.op .add [.panop .mul [lv (nm "ntopics"), cw 32], cw 8]]
                          (.dec (nm "i") .one (cw 0)
                            (.seq opLogLoop opLogTail))))))))))) := by
    unfold opLogBody opLogLoop opLogLoopBody opLogTail
    conv => lhs; cbv
    conv => rhs; cbv
  rw [hbody]
  have hsp : CalleeCost σ guestCtx (nm "stack_pop") 0 := Walk.hFind23_cost (by decide_cbv)
  have hsw : CalleeCost σ guestCtx (nm "sat_word") 0 := Walk.hFind23_cost (by decide_cbv)
  have hemc : CalleeCost σ guestCtx (nm "extend_memory_cost1") 20 := Walk.hFind23_cost (by decide_cbv)
  have hmul : CalleeCost σ guestCtx (nm "mul64x64") 0 := Walk.hFind23_cost (by decide_cbv)
  have has : CalleeCost σ guestCtx (nm "add_sat") 0 := Walk.hFind23_cost (by decide_cbv)
  have hcg : CalleeCost σ guestCtx (nm "charge_gas") 0 := Walk.hFind23_cost (by decide_cbv)
  have hal : CalleeCost σ guestCtx (nm "alloc") 2 := Walk.hFind23_cost (by decide_cbv)
  have hasC : Cost σ guestCtx (.call (some (some (.local, nm "cost"), none)) (nm "add_sat")
      [lv (nm "cost"), .rfield 0 (lv (nm "dc"))]) (1 + 0 + 0) :=
    cost_call (Bh := 0) has (by intro _ _ _ _ h; cases h)
  have hcgC : Cost σ guestCtx (.call (some (none, none)) (nm "charge_gas") [lv (nm "cost")]) (1 + 0 + 0) :=
    cost_call (Bh := 0) hcg (by intro _ _ _ _ h; cases h)
  exact (cost_decCall hsp (cost_decCall hsp
    (cost_seq (cost_ite (cost_raise _ _) cost_skip)
      (cost_decCall hsw (cost_decCall hemc (cost_decCall hmul (cost_decCall has
        (cost_seq (cost_ite (cost_assign _ _ _) hasC)
          (cost_seq hcgC
            (cost_decCall hal (cost_dec (cost_seq opLogLoop_cost opLogTail_cost)))))))))))).mono
    (by unfold opLogPFast; omega)

#print axioms udivmod_cost_fast
#print axioms izb_cost_small
#print axioms precompile_index_cost_fast
#print axioms digits_len_cost_small
#print axioms bn_from_be_cost_small
#print axioms u256_exp_cost_fast
#print axioms op_exp_cost_fast
#print axioms op_log_cost_fast

end InitECandidate.Solver.Improvements.FastPrimitives
