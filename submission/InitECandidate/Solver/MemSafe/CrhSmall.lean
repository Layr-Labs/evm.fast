import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.Improvements.FastCryptoPre
import InitECandidate.Solver.Improvements.BoundedInitializedLoop
import InitECandidate.Solver.Spec.Inv.Memcpy
import InitECandidate.Solver.Band.Rules

/-!
# Conditional cost of `compute_requests_hash(arr, n, out)` for `n ≤ 5`

Bounds the `while i < n` loop by `5` iterations instead of `2^64`, using `FastCryptoPre.sha256_cost_fast`
(`20,401,094,715`), dropping the bound from `4.08 × 10^39` (in `Sp`) and `1.36 × 10^39` (in `Eb`)
to `122,406,568,306` (`1.22 × 10^11`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.CrhSmall
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

private def sha256P : Nat := InitECandidate.Solver.Improvements.FastCryptoPre.sha256PFast

private def crhLoopBody : ProgHOL 64 :=
  .seq
    (.call (some (none, none)) (nm "sha256")
      [.load .one (.op .add [lv (nm "arr"), .panop .mul [lv (nm "i"), cw 16]]),
       .load .one (.op .add [lv (nm "arr"), .panop .mul [lv (nm "i"), cw 16], cw 8]),
       .op .add [lv (nm "cat"), .panop .mul [lv (nm "i"), cw 32]]])
    (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1]))

private def crhLoop : ProgHOL 64 :=
  .while (.cmp .less (lv (nm "i")) (lv (nm "n"))) crhLoopBody

private def crhTail : ProgHOL 64 :=
  .seq
    (.call (some (none, none)) (nm "sha256")
      [lv (nm "cat"), .panop .mul [lv (nm "n"), cw 32], lv (nm "out")])
    (.seq
      (.call (some (none, none)) (nm "heap_release") [lv (nm "mark")])
      (.return (cw 0)))

private def crhBody : ProgHOL 64 :=
  .decCall (nm "mark") .one (nm "heap_mark") []
    (.decCall (nm "cat") .one (nm "alloc")
      [.op .add [.panop .mul [lv (nm "n"), cw 32], cw 8]]
      (.dec (nm "i") .one (cw 0) (.seq crhLoop crhTail)))

theorem code_crh : guestCode (nm "compute_requests_hash") =
    some ([(nm "arr", .one), (nm "n", .one), (nm "out", .one)], crhBody, .one) := by
  have hm : Guest.Software.guestFn_compute_requests_hash ∈ Guest.Software.guestAst :=
    List.getElem_mem (l := Guest.Software.guestAst) (n := 840) (by decide +kernel)
  apply code_of_entry hm ⟨_, rfl⟩
  conv => lhs; cbv
  conv => rhs; cbv

def crhSmallB : Nat :=
  1 + 0 + (1 + 2 + (5 * (((1 + sha256P + 0) + 0) + 1) + ((1 + sha256P + 0) + ((1 + 0 + 0) + 0))))

theorem crhSmallB_eq : crhSmallB = 122406568306 := rfl

def CrhSmallPre {σ : Type} (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ A N O : BitVec 64, vs = [.val (.word A), .val (.word N), .val (.word O)] ∧ N.toNat ≤ 5

private theorem sha256_call_cost {σ : Type} {args : List (ExpHOL 64)} :
    Cost σ guestCtx (.call (some (none, none)) (nm "sha256") args) (1 + sha256P + 0) :=
  cost_call InitECandidate.Solver.Improvements.FastCryptoPre.sha256_cost_fast
    (by intro _ _ _ _ h; cases h)

private theorem heap_release_call_cost {σ : Type} {args : List (ExpHOL 64)} :
    Cost σ guestCtx (.call (some (none, none)) (nm "heap_release") args) (1 + 0 + 0) :=
  cost_call (Walk.hFind23_cost (f := nm "heap_release") (B := 0) (by decide_cbv))
    (by intro _ _ _ _ h; cases h)

private theorem decCall_preserves_n {σ : Type} {x f : MlS} {sh : ShapeHOL} {args : List (ExpHOL 64)}
    {k : ProgHOL 64} {Bf Bk : Nat} {N : BitVec 64}
    (hne : x ≠ nm "n") (hf : CalleeCost σ guestCtx f Bf)
    (hk : Inv.CostP σ guestCtx (fun s => s.locals.lookup (nm "n") = some (.val (.word N))) k Bk) :
    Inv.CostP σ guestCtx (fun s => s.locals.lookup (nm "n") = some (.val (.word N)))
      (.decCall x sh f args k) (1 + Bf + Bk) := by
  refine Band.costP_decCall (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hf)
    (fun _ _ _ _ _ _ => trivial) (funSpec_true f) (fun s _ hn _ _ _ v st _ _ _ => ?_)
  exact hk.pre fun t _ ht => by
    subst t
    change (setVarHOLFinite x v { st with locals := s.locals }).locals.lookup (nm "n") = _
    rw [lk_set_ne _ _ hne]
    exact hn

theorem callee_cost {σ : Type} :
    Inv.CalleeCostP σ guestCtx (nm "compute_requests_hash") CrhSmallPre crhSmallB := by
  intro vs body callee rs hl s hctx ⟨hloc, A, N, O, hvs, hN⟩ hgood
  subst hvs
  rw [guestCtx_code] at hl
  obtain ⟨rfl, _, A', N', O', hEq, _, _, _, _, hNloc, _⟩ :=
    Inv.lookupCode_three_full code_crh (by decide) (by decide) (by decide) hl
  cases hEq
  have hn0 : s.locals.lookup (nm "n") = some (.val (.word N)) := by
    rw [hloc]
    exact hNloc
  unfold crhBody crhSmallB
  have hhm : CalleeCost σ guestCtx (nm "heap_mark") 0 :=
    Walk.hFind23_cost (f := nm "heap_mark") (B := 0) (by decide_cbv)
  have hal : CalleeCost σ guestCtx (nm "alloc") 2 :=
    Walk.hFind23_cost (f := nm "alloc") (B := 2) (by decide_cbv)
  refine (decCall_preserves_n (by decide) hhm (decCall_preserves_n (by decide) hal ?_)) s hctx hn0 hgood
  refine Inv.costP_dec fun t _ hn v hv _ => ?_
  rw [ev_cw] at hv
  cases hv
  have hbody : Cost σ guestCtx crhLoopBody ((1 + sha256P + 0) + 0) :=
    cost_seq sha256_call_cost (cost_assign _ _ _)
  have htail : Cost σ guestCtx crhTail ((1 + sha256P + 0) + ((1 + 0 + 0) + 0)) :=
    cost_seq sha256_call_cost (cost_seq heap_release_call_cost (cost_return _))
  have hloop : Inv.CostP σ guestCtx
      (fun u => True ∧ AcceptedInitializedLoopCost.Nonneg (nm "i") u ∧ BoundedInitializedLoop.LocalCap (nm "n") 5 u)
      crhLoop (5 * (((1 + sha256P + 0) + 0) + 1)) :=
    BoundedInitializedLoop.costP_while_local_cap (I := fun _ => True) (i := nm "i") (cap := nm "n") (C := 5)
      (fun _ _ => trivial) (Inv.costP_of_cost hbody) (fun _ _ _ _ _ => trivial)
      (noContB_sound _ (by decide_cbv)) (stepsB_sound (nm "i") true _ (by decide_cbv))
      (keepsB_sound (nm "n") _ (by decide_cbv))
  refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost htail)
  refine hloop.pre fun u _ hu => ?_
  subst u
  refine ⟨trivial, ⟨0#64, lk_set_self _ _ _, by decide⟩, ⟨N, ?_, hN⟩⟩
  rw [lk_set_ne _ _ (by decide)]
  exact hn

#print axioms callee_cost

end InitECandidate.Solver.MemSafe.CrhSmall
