import InitECandidate.Solver.Band.Rules
import InitECandidate.Solver.Tight.Prim
import InitECandidate.Solver.Walk.H23A

/-!
# Conditional cost of `u256_from_be(p, n)` when `n ≤ 32` (`37` ticks vs `34.36B`)

- Fast path (`n == 32 && (p & 7) == 0`): four `bswap64` calls (`0` ticks each) = `4` ticks.
- Slow path (`while i <+ n`): zero-cost loop body, `i` steps by `+1`, `n` is kept, so at most
  `n + 1 ≤ 33` ticks.
- Total: `4 + 33 = 37` ticks (down `928 million×` from `34,359,738,381`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 400000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Bnm.U256FromBeFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe

variable {σ : Type}

def u256Body : ProgHOL 64 := (fnEntry Guest.Software.guestFn_u256_from_be).2.2.1

def u256Fast : ProgHOL 64 :=
  match u256Body with | .seq (.ite _ a _) _ => a | p => p

def u256Cond : ExpHOL 64 :=
  match u256Body with | .seq (.ite c _ _) _ => c | _ => cw 0

def u256LoopBody : ProgHOL 64 :=
  match u256Body with
  | .seq _ (.dec _ _ _ (.dec _ _ _ (.dec _ _ _ (.dec _ _ _ (.dec _ _ _ (.seq (.while _ b) _)))))) => b
  | p => p

def u256Ret : ProgHOL 64 :=
  match u256Body with
  | .seq _ (.dec _ _ _ (.dec _ _ _ (.dec _ _ _ (.dec _ _ _ (.dec _ _ _ (.seq _ r)))))) => r
  | p => p

def u256Params : List (MlS × ShapeHOL) := [(nm "p", .one), (nm "n", .one)]
def u256RetSh : ShapeHOL := .comb [.one, .one, .one, .one]

theorem u256Body_eq :
    u256Body = .seq (.ite u256Cond u256Fast .skip)
      (.dec (nm "l0") .one (cw 0) (.dec (nm "l1") .one (cw 0) (.dec (nm "l2") .one (cw 0)
        (.dec (nm "l3") .one (cw 0) (.dec (nm "i") .one (cw 0)
          (.seq (.while (.cmp .lower (lv (nm "i")) (lv (nm "n"))) u256LoopBody) u256Ret)))))) := by
  conv => lhs; cbv
  conv => rhs; cbv

theorem code_u256_from_be : guestCode (nm "u256_from_be") = some (u256Params, u256Body, u256RetSh) := by
  have h : fnEntry Guest.Software.guestFn_u256_from_be = (nm "u256_from_be", u256Params, u256Body, u256RetSh) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 86) (by decide)) ⟨_, rfl⟩ h

private theorem u256Fast_eq :
    u256Fast =
      .dec (nm "w") .one (.load .one (lv (nm "p")))
        (.decCall (nm "l3") .one (nm "bswap64") [lv (nm "w")]
          (.seq (.assign .local (nm "w") (.load .one (.op .add [lv (nm "p"), cw 8])))
            (.decCall (nm "l2") .one (nm "bswap64") [lv (nm "w")]
              (.seq (.assign .local (nm "w") (.load .one (.op .add [lv (nm "p"), cw 16])))
                (.decCall (nm "l1") .one (nm "bswap64") [lv (nm "w")]
                  (.seq (.assign .local (nm "w") (.load .one (.op .add [lv (nm "p"), cw 24])))
                    (.decCall (nm "l0") .one (nm "bswap64") [lv (nm "w")]
                      (.return (.rstruct [lv (nm "l0"), lv (nm "l1"), lv (nm "l2"), lv (nm "l3")]))))))))) := by
  conv => lhs; cbv
  conv => rhs; cbv

private theorem u256Fast_cost : Cost σ guestCtx u256Fast 4 := by
  have hbs : CalleeCost σ guestCtx (nm "bswap64") 0 :=
    calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (by decide_cbv)
  rw [u256Fast_eq]
  exact (cost_dec (cost_decCall hbs (cost_seq (cost_assign _ _ _)
    (cost_decCall hbs (cost_seq (cost_assign _ _ _)
      (cost_decCall hbs (cost_seq (cost_assign _ _ _)
        (cost_decCall hbs (cost_return _))))))))).mono (by omega)

private theorem u256Fast_noNone :
    Hoare σ guestCtx (fun _ => True) u256Fast (fun r _ => r ≠ none) := by
  rw [u256Fast_eq]
  refine hoare_dec fun _ _ _ _ _ _ => ?_
  refine Mpt.Leaves.hoare_decCallL (funSpec_true _) (fun _ _ _ h => h) fun _ _ _ _ _ _ _ _ _ _ _ => ?_
  refine hoare_seq (R := fun _ _ => True) (fun _ _ _ _ => trivial) (fun _ _ _ hr _ _ => hr) ?_
  refine Mpt.Leaves.hoare_decCallL (funSpec_true _) (fun _ _ _ h => h) fun _ _ _ _ _ _ _ _ _ _ _ => ?_
  refine hoare_seq (R := fun _ _ => True) (fun _ _ _ _ => trivial) (fun _ _ _ hr _ _ => hr) ?_
  refine Mpt.Leaves.hoare_decCallL (funSpec_true _) (fun _ _ _ h => h) fun _ _ _ _ _ _ _ _ _ _ _ => ?_
  refine hoare_seq (R := fun _ _ => True) (fun _ _ _ _ => trivial) (fun _ _ _ hr _ _ => hr) ?_
  refine Mpt.Leaves.hoare_decCallL (funSpec_true _) (fun _ _ _ h => h) fun _ _ _ _ _ _ _ _ _ _ _ => ?_
  exact hoare_return fun _ _ _ _ _ => by simp

private theorem u256Loop_cost : Cost σ guestCtx u256LoopBody 0 :=
  InitECandidate.Solver.Walk.cost_guest_costAH23 (by decide_cbv)

private theorem u256Loop_steps : Steps σ (nm "i") (stepFun true) u256LoopBody :=
  stepsB_sound (nm "i") true u256LoopBody (by decide_cbv)

private theorem u256Loop_keeps_n : Keeps σ (nm "n") u256LoopBody :=
  keepsB_sound (nm "n") u256LoopBody (by decide_cbv)

private theorem u256Ret_cost : Cost σ guestCtx u256Ret 0 := by
  have h : u256Ret = .return (.rstruct [lv (nm "l0"), lv (nm "l1"), lv (nm "l2"), lv (nm "l3")]) := by
    conv => lhs; cbv
    conv => rhs; cbv
  rw [h]; exact cost_return _

def U256Pre32 (vs : List (ValueHOL 64)) (_ : State σ) : Prop :=
  ∃ vP : ValueHOL 64, ∃ N : BitVec 64, vs = [vP, .val (.word N)] ∧ N.toNat ≤ 32

abbrev bU256FromBe32 : Nat := 37

theorem u256_from_be_cost32 :
    Inv.CalleeCostP σ guestCtx (nm "u256_from_be") U256Pre32 bU256FromBe32 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, hA, hB⟩ := lookupCode_two code_u256_from_be (by decide) hl
  intro s0 hs0 ⟨hloc, P, N, hvs, hN32⟩ hg
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl⟩ := hvs
  have hn0 : s0.locals.lookup (nm "n") = some (.val (.word N)) := by rw [hloc]; exact hB
  rw [u256Body_eq] at hg ⊢
  suffices hC : Inv.CostP σ guestCtx (fun s => s.locals.lookup (nm "n") = some (.val (.word N)))
      (.seq (.ite u256Cond u256Fast .skip)
        (.dec (nm "l0") .one (cw 0) (.dec (nm "l1") .one (cw 0) (.dec (nm "l2") .one (cw 0)
          (.dec (nm "l3") .one (cw 0) (.dec (nm "i") .one (cw 0)
            (.seq (.while (.cmp .lower (lv (nm "i")) (lv (nm "n"))) u256LoopBody) u256Ret))))))) 37 from
    hC s0 hs0 hn0 hg
  refine (Inv.costP_seq (R := fun t : State σ => t.locals.lookup (nm "n") = some (.val (.word N))) (Bb := 33)
    (Inv.costP_of_cost ((cost_ite u256Fast_cost cost_skip).mono (by omega : max 4 0 ≤ 4)))
    (hoare_ite (hoare_post (hoare_pre u256Fast_noNone (fun _ _ _ => trivial)) fun r _ _ _ hne hr => absurd hr hne)
      (hoare_skip fun _ _ h _ => h.1)) ?_).mono (by omega)
  refine Inv.costP_dec fun s1 _ hn1 _ _ _ => ?_
  refine Inv.costP_dec fun s2 _ hs2 _ _ _ => ?_; subst hs2
  refine Inv.costP_dec fun s3 _ hs3 _ _ _ => ?_; subst hs3
  refine Inv.costP_dec fun s4 _ hs4 _ _ _ => ?_; subst hs4
  refine Inv.costP_dec fun s5 _ hs5 v hv _ => ?_; subst hs5
  rw [ev_cw] at hv; cases hv
  refine (Inv.costP_seq (R := fun _ => True) (Ba := 33) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost u256Ret_cost)).mono (by omega)
  let I : State σ → Prop := fun s =>
    s.locals.lookup (nm "n") = some (.val (.word N)) ∧
    ∃ J : BitVec 64, s.locals.lookup (nm "i") = some (.val (.word J)) ∧ J.toNat ≤ N.toNat
  let μ : State σ → Nat := fun s =>
    match s.locals.lookup (nm "i") with
    | some (.val (.word J)) => N.toNat - J.toNat
    | _ => 0
  have hsucc : ∀ J : BitVec 64, J.toNat < N.toNat → (J + 1).toNat = J.toNat + 1 := by
    intro J hJ; rw [BitVec.toNat_add, show (1 : BitVec 64).toNat = 1 from rfl, Nat.mod_eq_of_lt (by omega)]
  have hcond : ∀ (s : State σ) (J : BitVec 64), s.locals.lookup (nm "n") = some (.val (.word N)) →
      s.locals.lookup (nm "i") = some (.val (.word J)) →
      CondTrue s (.cmp .lower (lv (nm "i")) (lv (nm "n"))) → J.toNat < N.toNat := by
    intro s J hn hi ⟨w, hw, hw0⟩
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    rw [ev_lv, hi] at hx; cases hx
    rw [ev_lv, hn] at hy; cases hy
    simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, decide_eq_true_eq, BitVec.lt_def] at hxy
    exact hxy
  refine Inv.CostP.pre (Inv.costP_while (I := I) μ 32 (fun _ h => h) (fun _ => rfl)
    (Inv.costP_of_cost u256Loop_cost) ?_ ?_ ?_) ?_
  · intro s _ ⟨⟨hn, J, hi, _⟩, hc⟩ _ hexit
    have hlt := hcond s J hn hi hc
    have hi' := u256Loop_steps s J hi hexit
    simp only [stepFun, if_true] at hi'
    have hn' := u256Loop_keeps_n s (by rcases hexit with h | h <;> simp [LoopExit, h])
    exact ⟨hn'.trans hn, J + 1, hi', by rw [hsucc J hlt]; omega⟩
  · intro s _ ⟨_, J, hi, _⟩ _; simp only [μ, hi]; omega
  · intro k s _ ⟨⟨hn, J, hi, _⟩, hc, hk⟩ _ hexit
    have hlt := hcond s J hn hi hc
    have hi' := u256Loop_steps s J hi hexit
    simp only [stepFun, if_true] at hi'
    subst hk; simp only [μ, hi', hi, hsucc J hlt]; omega
  · rintro t _ rfl
    refine ⟨?_, 0, lk_set_self _ _ _, by simp⟩
    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide),
      lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]
    exact hn1

#print axioms u256_from_be_cost32

theorem cost_decCall_u256_32 {x : MlS} {sh : ShapeHOL} {p : ExpHOL 64} {n : Nat} {k : ProgHOL 64} {Bk : Nat}
    (hn : n ≤ 32) (hk : Cost σ guestCtx k Bk) :
    Cost σ guestCtx (.decCall x sh (nm "u256_from_be") [p, cw n] k) (1 + bU256FromBe32 + Bk) := by
  refine Inv.cost_of_costP_true ?_
  refine Band.costP_decCall u256_from_be_cost32 (fun s _ _ vs hvs _ => ?_) (funSpec_true _)
    (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost hk)
  obtain ⟨v1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs
  obtain ⟨v2, r2, rfl, hv2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2; cases hr2
  rw [ev_cw] at hv2; cases hv2
  exact ⟨v1, BitVec.ofNat 64 n, rfl, by simp [BitVec.toNat_ofNat]; omega⟩

#print axioms cost_decCall_u256_32

end InitECandidate.Solver.Bnm.U256FromBeFast
