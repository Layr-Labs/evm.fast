import InitECandidate.Solver.Pair.GasPc
import InitECandidate.Solver.MemSafe.Rec.Count
import InitECandidate.Solver.MemSafe.Frames.Incorporate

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

/-- The running frame's message has `MSG_DATA_N` below `2^32` (a `bnd` slot). -/
def PG (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ E : BitVec 64, gword s nmEv = some E ∧ (fld s.memory (fld s.memory E 112) 96).toNat < 2 ^ 32

/-- `n / 192` for `n < 2^32`. -/
abbrev qMax : Nat := 22369621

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
  obtain ⟨E, he, hn32⟩ := hP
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
    (MemSafe.Rec.funSpec_udivmod_val guestCtx_code) ?_
  intro t _ ht vs2 hvs2 callee2 vq st2 hval _ _
  subst ht
  have he2 : evs s2 [ExpHOL.var VarKind.local (nm "n"), cw 192] =
      some [ValueHOL.val (HolWordLab.word N), ValueHOL.val (HolWordLab.word (BitVec.ofNat 64 192))] :=
    evs_cons (ev_lw hn2) (evs_cons (ev_cw _ 192) evs_nil)
  rw [he2] at hvs2
  cases hvs2
  obtain ⟨Q, R, rfl, hQR⟩ := hval _ rfl N (BitVec.ofNat 64 192) rfl (by decide) (by decide)
  have h192 : (BitVec.ofNat 64 192).toNat = 192 := by decide
  rw [h192] at hQR
  have hQK : Q.toNat ≤ qMax := by unfold qMax; omega
  generalize hS3 : setVarHOLFinite (nm "qr") (.rStruct [.val (.word Q), .val (.word R)])
    { st2 with locals := s2.locals } = s3
  have hq3 : s3.locals.lookup (nm "qr") = some (.rStruct [.val (.word Q), .val (.word R)]) := by
    rw [← hS3]; exact Spec.lk_set_self _ _ _
  have hcg : CalleeCost σ guestCtx (nm "charge_gas") 0 := tbC_sound _ _ (by decide_cbv)
  unfold ppS3
  refine Inv.costP_seq (R := fun u => u.locals = s3.locals)
    (Inv.costP_callD (Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hcg)
      (fun _ _ _ _ _ _ => trivial)) ?_ ?_
  · refine hoare_callD (funSpec_true _) ?_
    intro u _ hu _ _ _ _ _ _ _ _
    subst hu
    rfl
  unfold ppS4
  refine Inv.costP_seq (R := fun u => u.locals = s3.locals)
    (Inv.costP_of_cost (CallLd.costS_sound tbD_sound _ _ ppS5_c)) ?_ ?_
  · unfold ppS5
    exact hoare_ite hoare_raise (hoare_skip fun u _ ⟨h, _⟩ _ => h)
  unfold ppS6
  refine Band.costP_decCall (GasPc.pc_costK (σ := σ) qMax) ?_ (funSpec_true _)
    (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost ppS7_fastG)
  intro u _ hul vs4 hvs4 callee4
  obtain ⟨a1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs4
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2
  cases hr2
  rw [ev_rfield_wv (ws := [Q, R]) (by show u.locals.lookup _ = _; rw [hul]; exact hq3) (i := 0) (by simp)] at ha2
  simp only [Option.some.injEq, List.getElem_cons_zero] at ha2
  subst ha2
  exact ⟨a1, Q, rfl, hQK⟩

end InitECandidate.Solver.Pair.GasPp
