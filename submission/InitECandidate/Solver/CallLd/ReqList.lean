import InitECandidate.Solver.MemSafe.Aw.Rl
import InitECandidate.Solver.MemSafe.Aw.Rq
import InitECandidate.Solver.CallLd.SszLit

/-!
# `htr_request_list`: one request kind per call

The loop body of `htr_request_list` is five conditionals `if kind == j { htr_j(…) }` on the
parameter `kind`, which no statement of the body assigns (a call restores the caller's locals).
At most one of them fires, so one iteration costs the dearest of the five callees, not their sum.
The proof splits on the value `o` of `kind` (`KP o`), prices each conditional under `KP o`
(`ite_hit` / `ite_miss`) and keeps `KP o` across it (`ite_keep`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.CallLd.ReqList
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Helpers InitECandidate.Solver.MemSafe.Aw
open AcceptedCostOverrideRules

variable {σ : Type}

/-- `kind` holds `o`. -/
def KP (o : Option (ValueHOL 64)) (s : PanSemStateFiniteExact 64 σ) : Prop :=
  s.locals.lookup kindN = o

theorem kind_of_cond {s : PanSemStateFiniteExact 64 σ} {o : Option (ValueHOL 64)} {j : Nat}
    (hk : KP o s) (h : ∃ w, ev s (.cmp .equal (lv kindN) (cw j)) = some (.val (.word w)) ∧ w ≠ 0) :
    o = some (.val (.word (BitVec.ofNat 64 j))) := by
  unfold KP at hk
  obtain ⟨w, hw, hw0⟩ := h
  simp only [ev, evalHOLExact] at hw
  split at hw
  · rename_i x y hx hy
    have hx' : s.locals.lookup kindN = some (.val (.word x)) := hx
    have hy' : y = BitVec.ofNat 64 j := by
      have := hy
      simp only [cw, evalHOLExact] at this
      cases this; rfl
    subst hy'
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
    rw [← hk, hx']
    by_contra hne
    apply hw0
    rw [← hw]
    simp only [Flapjack.Compiler.Encoders.Asm.wordCmpHOL]
    have : x ≠ BitVec.ofNat 64 j := fun h => hne (by rw [h])
    simp [this]
  · simp at hw

theorem ite_keep (o : Option (ValueHOL 64)) (j : Nat) (f : MlS) :
    Hoare σ guestCtx (KP o) (rlIte j f) (fun r t => r = none → KP o t) := by
  unfold rlIte
  refine hoare_ite ?_ (hoare_skip fun s _ hp _ => hp.1)
  refine hoare_callD (funSpec_true f) ?_
  intro s _ hp _ _ _ _ _ _ _ _
  exact hp.1

theorem ite_hit (o : Option (ValueHOL 64)) (j : Nat) {f : MlS} {Bf : Nat}
    (hf : CalleeCost σ guestCtx f Bf) :
    Inv.CostP σ guestCtx (KP o) (rlIte j f) (max (1 + Bf + 0) 0) := by
  unfold rlIte
  refine Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)
  exact Inv.costP_callD (Inv.calleeCostP_of_calleeCost hf) (Pre := fun _ _ => True)
    (fun _ _ _ _ _ _ => trivial)

theorem ite_miss {o : Option (ValueHOL 64)} {j : Nat} (f : MlS)
    (hne : o ≠ some (.val (.word (BitVec.ofNat 64 j)))) :
    Inv.CostP σ guestCtx (KP o) (rlIte j f) (max 0 0) := by
  unfold rlIte
  refine Inv.costP_ite ?_ (Inv.costP_of_cost cost_skip)
  intro s _ hp _
  exact absurd (kind_of_cond hp.1 hp.2) hne

theorem chain (o : Option (ValueHOL 64)) {c0 c1 c2 c3 c4 : Nat}
    (h0 : Inv.CostP σ guestCtx (KP o) (rlIte 0 (nm "htr_deposit")) c0)
    (h1 : Inv.CostP σ guestCtx (KP o) (rlIte 1 (nm "htr_wdreq")) c1)
    (h2 : Inv.CostP σ guestCtx (KP o) (rlIte 2 (nm "htr_cons")) c2)
    (h3 : Inv.CostP σ guestCtx (KP o) (rlIte 3 (nm "htr_bdep")) c3)
    (h4 : Inv.CostP σ guestCtx (KP o) (rlIte 4 (nm "htr_bexit")) c4) :
    Inv.CostP σ guestCtx (KP o) rlLoop (c0 + (c1 + (c2 + (c3 + (c4 + 0))))) := by
  unfold rlLoop
  exact Inv.costP_seq h0 (ite_keep o 0 _) (Inv.costP_seq h1 (ite_keep o 1 _)
    (Inv.costP_seq h2 (ite_keep o 2 _) (Inv.costP_seq h3 (ite_keep o 3 _)
      (Inv.costP_seq h4 (ite_keep o 4 _) (Inv.costP_of_cost (cost_assign _ _ _))))))

def bDep : Nat := 8301034834956004623522
def bWdr : Nat := 8301034834543687762994
def bCons : Nat := 11068046445874998412646
def bBdep : Nat := 8301034834681126716503
def bBex : Nat := 8301034834268809855975

theorem tb {f : MlS} {B : Nat} (h : sszLit.1.lookup f = some B) : CalleeCost σ guestCtx f B :=
  calleeCost_of_tbl (sszLit_sound (σ := σ)).1 h

theorem c_dep : CalleeCost σ guestCtx (nm "htr_deposit") bDep := tb (by decide_cbv)
theorem c_wdr : CalleeCost σ guestCtx (nm "htr_wdreq") bWdr := tb (by decide_cbv)
theorem c_cons : CalleeCost σ guestCtx (nm "htr_cons") bCons := tb (by decide_cbv)
theorem c_bdep : CalleeCost σ guestCtx (nm "htr_bdep") bBdep := tb (by decide_cbv)
theorem c_bex : CalleeCost σ guestCtx (nm "htr_bexit") bBex := tb (by decide_cbv)

/-- One iteration: the dearest single request kind. -/
def bIter : Nat := 1 + bCons

theorem w_ne {a b : Nat} (ha : a < 5) (hb : b < 5) (h : a ≠ b) :
    (some (.val (.word (BitVec.ofNat 64 a))) : Option (ValueHOL 64)) ≠
      some (.val (.word (BitVec.ofNat 64 b))) := by
  intro he
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at he
  have := congrArg BitVec.toNat he
  simp only [BitVec.toNat_ofNat] at this
  rw [Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)] at this
  exact h this

theorem loop_costP (o : Option (ValueHOL 64)) : Inv.CostP σ guestCtx (KP o) rlLoop bIter := by
  have hb : bDep ≤ bCons ∧ bWdr ≤ bCons ∧ bBdep ≤ bCons ∧ bBex ≤ bCons := by
    unfold bDep bWdr bCons bBdep bBex; omega
  unfold bIter
  by_cases e0 : o = some (.val (.word (BitVec.ofNat 64 0)))
  · subst e0
    refine (chain _ (ite_hit _ 0 c_dep) (ite_miss _ (w_ne (by omega) (by omega) (by omega)))
      (ite_miss _ (w_ne (by omega) (by omega) (by omega))) (ite_miss _ (w_ne (by omega) (by omega) (by omega)))
      (ite_miss _ (w_ne (by omega) (by omega) (by omega)))).mono ?_
    simp only [Nat.max_zero, Nat.max_self, Nat.add_zero]; omega
  by_cases e1 : o = some (.val (.word (BitVec.ofNat 64 1)))
  · subst e1
    refine (chain _ (ite_miss _ (w_ne (by omega) (by omega) (by omega))) (ite_hit _ 1 c_wdr)
      (ite_miss _ (w_ne (by omega) (by omega) (by omega))) (ite_miss _ (w_ne (by omega) (by omega) (by omega)))
      (ite_miss _ (w_ne (by omega) (by omega) (by omega)))).mono ?_
    simp only [Nat.max_zero, Nat.max_self, Nat.add_zero]; omega
  by_cases e2 : o = some (.val (.word (BitVec.ofNat 64 2)))
  · subst e2
    refine (chain _ (ite_miss _ (w_ne (by omega) (by omega) (by omega)))
      (ite_miss _ (w_ne (by omega) (by omega) (by omega))) (ite_hit _ 2 c_cons)
      (ite_miss _ (w_ne (by omega) (by omega) (by omega)))
      (ite_miss _ (w_ne (by omega) (by omega) (by omega)))).mono ?_
    simp only [Nat.max_zero, Nat.max_self, Nat.add_zero]; omega
  by_cases e3 : o = some (.val (.word (BitVec.ofNat 64 3)))
  · subst e3
    refine (chain _ (ite_miss _ (w_ne (by omega) (by omega) (by omega)))
      (ite_miss _ (w_ne (by omega) (by omega) (by omega)))
      (ite_miss _ (w_ne (by omega) (by omega) (by omega))) (ite_hit _ 3 c_bdep)
      (ite_miss _ (w_ne (by omega) (by omega) (by omega)))).mono ?_
    simp only [Nat.max_zero, Nat.max_self, Nat.add_zero]; omega
  by_cases e4 : o = some (.val (.word (BitVec.ofNat 64 4)))
  · subst e4
    refine (chain _ (ite_miss _ (w_ne (by omega) (by omega) (by omega)))
      (ite_miss _ (w_ne (by omega) (by omega) (by omega)))
      (ite_miss _ (w_ne (by omega) (by omega) (by omega)))
      (ite_miss _ (w_ne (by omega) (by omega) (by omega))) (ite_hit _ 4 c_bex)).mono ?_
    simp only [Nat.max_zero, Nat.max_self, Nat.add_zero]; omega
  exact (chain _ (ite_miss _ e0) (ite_miss _ e1) (ite_miss _ e2) (ite_miss _ e3) (ite_miss _ e4)).mono
    (by simp only [Nat.max_self, Nat.add_zero]; omega)

theorem loop_cost : Cost σ guestCtx rlLoop bIter :=
  Inv.cost_of_costP_true fun s hs _ hg => loop_costP (s.locals.lookup kindN) s hs rfl hg

def efS (f : MlS) : Bool := sszLit.2.1.contains f
def efzS (f : MlS) : Bool := sszLit.2.1.contains f || sszLit.2.2.contains f

theorem loopOk_rl : loopOk efS efzS (.cmp .less (lv iN) (lv nN)) rlLoop = true := by decide_cbv

theorem while_cost :
    Cost σ guestCtx (.while (.cmp .less (lv iN) (lv nN)) rlLoop) ((2 ^ 64 + 1) * (bIter + 1)) := by
  obtain ⟨_, hef, hz⟩ := sszLit_sound (σ := σ)
  have he : ∀ f, efzS f = true → EfArgZero σ guestCtx.code f 1 := by
    intro f hf
    rcases Bool.or_eq_true_iff.mp hf with hf | hf
    · exact efArgZero_of_ef hef hf 1
    · exact hz f hf
  exact loopOk_sound hef he guestCtx_bounded loopOk_rl loop_cost

def rlRest : ProgHOL 64 :=
  match rlBody with
  | .decCall _ _ _ _ (.decCall _ _ _ _ (.dec _ _ _ (.seq _ r))) => r
  | _ => .tick

def bRest : Nat := 184615014692846288518194

theorem rest_cost : Cost σ guestCtx rlRest bRest :=
  CompactCostReplay.program_cost sszLit_sound (by decide_cbv)

theorem eBody : rlBody = .decCall markN .one (nm "heap_mark") []
    (.decCall rootsN .one (nm "alloc") [.op .add [.panop .mul [lv nN, cw 32], cw 32]]
      (.dec iN .one (cw 0) (.seq (.while (.cmp .less (lv iN) (lv nN)) rlLoop) rlRest))) := rfl

def rlPrice : Nat := 1 + 0 + (1 + 2 + ((2 ^ 64 + 1) * (bIter + 1) + bRest))

theorem body_cost : Cost σ guestCtx rlBody rlPrice := by
  rw [eBody]
  exact cost_decCall (tb (by decide_cbv)) (cost_decCall (tb (by decide_cbv))
    (cost_dec (cost_seq while_cost rest_cost)))

theorem rl_cost : CalleeCost σ guestCtx (nm "htr_request_list") rlPrice := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_htr_request_list] at h
  have : actual = rlBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact body_cost

end InitECandidate.Solver.CallLd.ReqList

#print axioms InitECandidate.Solver.CallLd.ReqList.rl_cost
