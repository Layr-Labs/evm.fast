import InitECandidate.Solver.Pair.GasPc
import InitECandidate.Solver.MemSafe.Rec.Count
import InitECandidate.Solver.MemSafe.Frames.Incorporate
import InitECandidate.Solver.MemSafe.Frames.GasCode
import InitECandidate.Solver.MemSafe.Alloc

/-!
# `pre_alt_bn128_pairing_check` under a gas bound

`pre_alt_bn128_pairing_check` charges `34000 * (n / 192) + 45000` gas (`charge_gas`) before it calls
`bn254_pairing_check(data, n / 192)`. A returning `charge_gas(a)` had `a ≤ EV_GAS_LEFT`
(`cg_spec`). With `MSG_DATA_N < 2^32` (a `bnd` slot) the product does not wrap, so on any run that
reaches the pairing loop, `n / 192 ≤ M / 34000` when the running frame's gas left is at most `M`
(`PG M`). The pairing is then priced by `GasPc.pc_costK (M / 34000)`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Pair.GasPp
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Frames
open InitECandidate.Solver.Pair
open InitECandidate.Solver.MemSafe (gword hoareG_raise)
open AcceptedCostOverrideRules

variable {σ : Type}

/-! ## The precompile -/

/-- Gas cap covering both standard transactions (`2^24 + 2`) and system calls (`30,000,002`). -/
abbrev MCap : Nat := 30000002

/-- The running frame's message has `MSG_DATA_N < 2^32` (a `bnd` slot) and `EV_GAS_LEFT ≤ MCap`. -/
def PG (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ E : BitVec 64, gword s nmEv = some E ∧
    (fld s.memory (fld s.memory E 112) 96).toNat < 2 ^ 32 ∧
    (fld s.memory E 64).toNat ≤ MCap

/-- `n / 192` bounded by `MCap / 34000 = 882` after `charge_gas(34000 * q + 45000)` returns. -/
abbrev qMax : Nat := MCap / 34000

private theorem pure_eval_mg {p : ProgHOL 64}
    (hmw : mwFreeB [] p = true) (hgw : gwFreeB nmEv [] p = true) :
    ∀ s : PanSemStateFiniteExact 64 σ, InCtx s guestCtx →
      (evaluateHOLFiniteState s p).2.memory = s.memory ∧
      (evaluateHOLFiniteState s p).2.globals.lookup nmEv = s.globals.lookup nmEv := by
  intro s hs
  have h1 : MwClosed [] guestCtx.code.lookup := fun _ h => by simp at h
  have h2 : GwClosed nmEv [] guestCtx.code.lookup := fun _ h => by simp at h
  exact ⟨mw_preserved h1 p s hmw (by rw [hs.1]), gw_preserved h2 p s hgw (by rw [hs.1])⟩

private def udmTail : ProgHOL 64 :=
  .seq (.ite (.cmp .lower (lv (nm "a")) (lv (nm "b")))
      (.return (.rstruct [cw 0, lv (nm "a")])) .skip)
    (.dec (nm "q") .one (cw 0) (.dec (nm "r") .one (cw 0) (.dec (nm "i") .one (cw 64)
      (.seq (.while MemSafe.Rec.udmCond MemSafe.Rec.udmLoop)
        (.return (.rstruct [lv (nm "q"), lv (nm "r")]))))))

private theorem udmTail_mw : mwFreeB [] udmTail = true := by decide_cbv
private theorem udmTail_gw : gwFreeB nmEv [] udmTail = true := by decide_cbv

/-- `udivmod` returns without modifying memory or `ev`. -/
theorem udivmod_mg :
    FunSpec σ guestCtx (nm "udivmod") (fun _ s r t => ∀ v, r = .returned v →
      t.memory = s.memory ∧ t.globals.lookup nmEv = s.globals.lookup nmEv) := by
  intro vs body callee rs hl s hs _ r hr v hret
  subst hret
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, -, rfl, -, -, -, -⟩ := lookupCode_two MemSafe.Rec.code_udivmod (by decide) hl
  have hseq : ∀ a b : ProgHOL 64, ∀ s0 : PanSemStateFiniteExact 64 σ,
      (evaluateHOLFiniteState s0 (.seq a b)).1 = some (.returned v) →
      ((evaluateHOLFiniteState s0 a).1 = some (.returned v) ∧
        (evaluateHOLFiniteState s0 (.seq a b)).2 = (evaluateHOLFiniteState s0 a).2) ∨
      ((evaluateHOLFiniteState s0 a).1 = none ∧
        (evaluateHOLFiniteState (evaluateHOLFiniteState s0 a).2 b).1 = some (.returned v) ∧
        (evaluateHOLFiniteState s0 (.seq a b)).2 = (evaluateHOLFiniteState (evaluateHOLFiniteState s0 a).2 b).2) := by
    intro a b s0 h
    rw [evaluateHOLFiniteState_eq_evaluate_def s0 (.seq a b)] at h ⊢
    dsimp only at h ⊢
    cases ha : evaluateHOLFiniteState s0 a with
    | mk r1 t1 =>
      rw [ha] at h
      cases r1 with
      | none => exact Or.inr ⟨rfl, h, rfl⟩
      | some rv => exact Or.inl ⟨h, rfl⟩
  have htail := pure_eval_mg (σ := σ) udmTail_mw udmTail_gw
  have hite : ∀ s0 : PanSemStateFiniteExact 64 σ, InCtx s0 guestCtx →
      ((evaluateHOLFiniteState s0 (.ite (.cmp .equal (lv (nm "b")) (cw 0)) (callD (nm "trap_with") [cw 2]) .skip)).1 = none ∨
       (evaluateHOLFiniteState s0 (.ite (.cmp .equal (lv (nm "b")) (cw 0)) (callD (nm "trap_with") [cw 2]) .skip)).1 = some (.returned v)) →
      (evaluateHOLFiniteState s0 (.ite (.cmp .equal (lv (nm "b")) (cw 0)) (callD (nm "trap_with") [cw 2]) .skip)).1 = none ∧
      (evaluateHOLFiniteState s0 (.ite (.cmp .equal (lv (nm "b")) (cw 0)) (callD (nm "trap_with") [cw 2]) .skip)).2 = s0 := by
    intro s0 hs0 hok
    revert hok
    rw [evaluateHOLFiniteState_eq_evaluate_def s0 (.ite _ _ _)]
    dsimp only
    split
    · rename_i w hw
      split
      · intro _; rw [evaluateHOLFiniteState_skip]; exact ⟨rfl, rfl⟩
      · intro hok; exfalso
        have habn := MemSafe.funSpec_trap_with_abn (σ := σ) (X := guestCtx) guestCtx_code
        have hcall : (evaluateHOLFiniteState s0 (callD (nm "trap_with") [cw 2])).1 ≠ none ∧
            ∀ v', (evaluateHOLFiniteState s0 (callD (nm "trap_with") [cw 2])).1 ≠ some (.returned v') := by
          unfold callD
          rw [evaluateHOLFiniteState_eq_evaluate_def s0 (.call _ _ _)]
          dsimp only
          split
          · exact ⟨by simp, fun _ h => by cases h⟩
          · rename_i vs' hvs'
            rw [hs0.1]
            split
            · exact ⟨by simp, fun _ h => by cases h⟩
            · rename_i b' c' r' hl'
              split
              · exact ⟨by simp, fun _ h => by cases h⟩
              · cases hc : evaluateHOLFiniteState (callEntryStateHOLFinite s0 c') b' with
                | mk rc tc =>
                  cases rc with
                  | none => exact ⟨by simp, fun _ h => by cases h⟩
                  | some r'' =>
                    have hab := habn vs' b' c' r' hl' (callEntryStateHOLFinite s0 c') hs0 rfl r'' (by rw [hc])
                    cases r'' with
                    | returned v0 => exact absurd (hab (by simp [Good])) (by simp [MemSafe.Abn])
                    | _ => dsimp only; exact ⟨by simp, fun _ h => by cases h⟩
        rcases hok with h | h
        · exact hcall.1 h
        · exact hcall.2 v h
    · intro hok; rcases hok with h | h <;> cases h
  change (evaluateHOLFiniteState s (.seq (.ite (.cmp .equal (lv (nm "b")) (cw 0)) (callD (nm "trap_with") [cw 2]) .skip) udmTail)).1 = some (.returned v) at hr
  change (evaluateHOLFiniteState s (.seq (.ite (.cmp .equal (lv (nm "b")) (cw 0)) (callD (nm "trap_with") [cw 2]) .skip) udmTail)).2.memory = s.memory ∧
    (evaluateHOLFiniteState s (.seq (.ite (.cmp .equal (lv (nm "b")) (cw 0)) (callD (nm "trap_with") [cw 2]) .skip) udmTail)).2.globals.lookup nmEv = s.globals.lookup nmEv
  rcases hseq _ _ s hr with ⟨h1, h2⟩ | ⟨h1, h2, h3⟩
  · exfalso
    have := (hite s hs (Or.inr h1)).1
    rw [h1] at this; cases this
  · obtain ⟨-, hs1⟩ := hite s hs (Or.inl h1)
    rw [h3, hs1]
    exact htail s hs

private def stSmallMem : TblState :=
  ([(nm "memzero", 9663676429), (nm "memeq", 9663676429), (nm "alloc", 2)], [], [])

private theorem stSmallMem_sound : StateSound σ guestCtx stSmallMem := by
  unfold stSmallMem
  exact overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty
    (tbC_sound _ _ alloc2))
    (InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)))
    (InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv))

private theorem ppS7_fastG : Cost σ guestCtx ppS7 9663676433 :=
  CompactCostReplay.program_cost stSmallMem_sound (by decide_cbv)

abbrev ppPriceK (K : Nat) : Nat :=
  1 + InitECandidate.Solver.Improvements.FastPrimitives.udivmodPFast +
    ((1 + 0 + 0) + (0 + (1 + GasPc.pcPriceK K + 9663676433)))

/-- **`pre_alt_bn128_pairing_check` with `MSG_DATA_N < 2^32`.** -/
theorem pp_costG :
    Inv.CalleeCostP σ guestCtx (nm "pre_alt_bn128_pairing_check") (fun _ s => PG s) (ppPriceK qMax) := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -⟩ := MemSafe.Struct.lookupCode_zero code_pp hl
  refine Inv.CostP.pre (P := fun s => PG s) ?_ (fun s _ h => h.2)
  unfold ppBody ppS0
  refine Inv.costP_dec fun s _ hP vm hvm _ => ?_
  obtain ⟨E, he, hn32, hgasM⟩ := hP
  obtain ⟨rfl, -⟩ := ev_gLoad_eq (g := "ev") he hvm
  unfold ppS1
  refine Inv.costP_dec fun s1 _ hs1 vn hvn _ => ?_
  subst hs1
  set s1 : PanSemStateFiniteExact 64 σ :=
    setVarHOLFinite (nm "msg") (ValueHOL.val (HolWordLab.word (fld s.memory E 112))) s with hs1d
  have hmsg : s1.locals.lookup (nm "msg") =
      some (ValueHOL.val (HolWordLab.word (fld s.memory E 112))) := Spec.lk_set_self _ _ _
  have hv' := ev_lLoad_eq (x := "msg") (k := 96) hmsg hvn
  subst hv'
  set N : BitVec 64 := fld s1.memory (fld s.memory E 112) 96 with hNd
  replace hn32 : N.toNat < 2 ^ 32 := hn32
  set s2 : PanSemStateFiniteExact 64 σ :=
    setVarHOLFinite (nm "n") (ValueHOL.val (HolWordLab.word N)) s1 with hs2d
  have hn2 : s2.locals.lookup (nm "n") = some (ValueHOL.val (HolWordLab.word N)) :=
    Spec.lk_set_self _ _ _
  unfold ppS2
  refine Band.costP_decCall
    (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True)
      InitECandidate.Solver.Improvements.FastPrimitives.udivmod_cost_fast)
    (fun _ _ _ _ _ _ => trivial)
    ((MemSafe.Rec.funSpec_udivmod_val guestCtx_code).and udivmod_mg) ?_
  intro t _ ht vs2 hvs2 callee2 vq st2 ⟨hval, hmg⟩ _ _
  subst ht
  have he2 : evs s2 [ExpHOL.var VarKind.local (nm "n"), cw 192] =
      some [ValueHOL.val (HolWordLab.word N), ValueHOL.val (HolWordLab.word (BitVec.ofNat 64 192))] :=
    evs_cons (ev_lw hn2) (evs_cons (ev_cw _ 192) evs_nil)
  rw [he2] at hvs2
  cases hvs2
  obtain ⟨Q, R, rfl, hQR⟩ := hval _ rfl N (BitVec.ofNat 64 192) rfl (by decide) (by decide)
  obtain ⟨hmw, hgw⟩ := hmg _ rfl
  have h192 : (BitVec.ofNat 64 192).toNat = 192 := by decide
  rw [h192] at hQR
  have hQ32 : Q.toNat ≤ 22369621 := by omega
  generalize hS3 : setVarHOLFinite (nm "qr") (.rStruct [.val (.word Q), .val (.word R)])
    { st2 with locals := s2.locals } = s3
  have hq3 : s3.locals.lookup (nm "qr") = some (.rStruct [.val (.word Q), .val (.word R)]) := by
    rw [← hS3]; exact Spec.lk_set_self _ _ _
  have he3 : gword s3 nmEv = some E := by
    rw [← hS3]; unfold gword at he ⊢
    change (match st2.globals.lookup nmEv with | some (.val (.word w)) => some w | _ => none) = some E
    rw [hgw]; exact he
  have hgas3 : (fld s3.memory E 64).toNat ≤ MCap := by
    rw [← hS3]; show (fld st2.memory E 64).toNat ≤ MCap; rw [hmw]; exact hgasM
  have hcg : CalleeCost σ guestCtx (nm "charge_gas") 0 := tbC_sound _ _ (by decide_cbv)
  unfold ppS3
  refine Inv.costP_seq (R := fun u => u.locals = s3.locals ∧ Q.toNat ≤ qMax)
    (Inv.costP_callD (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hcg)
      (fun _ _ _ _ _ _ => trivial)) ?_ ?_
  · refine hoare_callD (charge_spec guestCtx_code) ?_
    intro u _ hu vs3 hvs3 callee3 v3 st3 hcgS _ _
    subst hu
    obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hvs3
    rw [evs_nil] at hr3; cases hr3
    have hqr0 : ev u (.rfield 0 (ExpHOL.var VarKind.local (nm "qr"))) = some (.val (.word Q)) := by
      rw [ev_rfield_wv (ws := [Q, R]) (by show u.locals.lookup _ = _; exact hq3) (i := 0) (by simp)]; rfl
    rw [ev_add2 (ev_mul2 (ev_cw u 34000) hqr0) (ev_cw u 45000)] at ha3
    cases ha3
    obtain ⟨e3, a3', hvsEq, he3', -, hres⟩ := hcgS (by simp [Good])
    simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvsEq
    subst hvsEq
    have heEq : e3 = E := Option.some.inj (he3'.symm.trans he3)
    subst heEq
    rcases hres with ⟨hbad, -⟩ | ⟨-, hle, -⟩
    · cases hbad
    · have haVal : (BitVec.ofNat 64 34000 * Q + BitVec.ofNat 64 45000).toNat = 34000 * Q.toNat + 45000 := by
        rw [BitVec.toNat_add, BitVec.toNat_mul, BitVec.toNat_ofNat, BitVec.toNat_ofNat]
        rw [Nat.mod_eq_of_lt (by decide : 34000 < 2 ^ 64), Nat.mod_eq_of_lt (by decide : 45000 < 2 ^ 64)]
        rw [Nat.mod_eq_of_lt (by omega : 34000 * Q.toNat < 2 ^ 64),
            Nat.mod_eq_of_lt (by omega : 34000 * Q.toNat + 45000 < 2 ^ 64)]
      have hle' : (BitVec.ofNat 64 34000 * Q + BitVec.ofNat 64 45000).toNat ≤ (fld u.memory e3 64).toNat :=
        BitVec.le_def.mp hle
      rw [haVal] at hle'
      exact ⟨rfl, by unfold qMax MCap at *; omega⟩
  unfold ppS4
  refine Inv.costP_seq (R := fun u => u.locals = s3.locals ∧ Q.toNat ≤ qMax)
    (Inv.costP_of_cost (CallLd.costS_sound tbD_sound _ _ ppS5_c)) ?_ ?_
  · unfold ppS5
    exact hoare_ite hoare_raise (hoare_skip fun u _ ⟨h, _⟩ _ => h)
  unfold ppS6
  refine Band.costP_decCall (GasPc.pc_costK (σ := σ) qMax) ?_ (funSpec_true _)
    (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost ppS7_fastG)
  intro u _ ⟨hul, hQK⟩ vs4 hvs4 callee4
  obtain ⟨a1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs4
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2
  cases hr2
  rw [ev_rfield_wv (ws := [Q, R]) (by show u.locals.lookup _ = _; rw [hul]; exact hq3) (i := 0) (by simp)] at ha2
  simp only [Option.some.injEq, List.getElem_cons_zero] at ha2
  subst ha2
  exact ⟨a1, Q, rfl, hQK⟩

end InitECandidate.Solver.Pair.GasPp
