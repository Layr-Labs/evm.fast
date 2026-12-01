import InitECandidate.Solver.Divm.IncLoop
import InitECandidate.Solver.Walk.HFind6
import InitECandidate.Solver.Spec.Mpt.Leaves.SliceFns

/-!
# `rlp_read_length(p, n)` with `n ≤ 8`

`while i <+ n { v = (v << 8) | ld8(p + i); i = i + 1 }` from `i = 0`: when the caller passes `n ≤ 8` the loop runs
at most `9` times (`costP_while_inc_lowerV`) instead of the memory-domain bound `2^35 + 9`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Rlp
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

def rrlBody : ProgHOL 64 :=
  ProgHOL.seq (ProgHOL.ite (ExpHOL.op .and [ExpHOL.cmp .notEqual ((cw 0)) (ExpHOL.cmp .lower ((cw 1)) (ExpHOL.var .local (nm "n"))), ExpHOL.cmp .notEqual ((cw 0)) (ExpHOL.cmp .equal (ExpHOL.loadByte (ExpHOL.var .local (nm "p"))) ((cw 0)))]) (ProgHOL.call (some (none, none)) (nm "rlp_fail") [(cw 2)]) (ProgHOL.skip)) (ProgHOL.dec (nm "v") .one ((cw 0)) (ProgHOL.dec (nm "i") .one ((cw 0)) (ProgHOL.seq (ProgHOL.while (ExpHOL.cmp .lower (ExpHOL.var .local (nm "i")) (ExpHOL.var .local (nm "n"))) (ProgHOL.seq (ProgHOL.assign .local (nm "v") (ExpHOL.op .or [ExpHOL.shift .lsl (ExpHOL.var .local (nm "v")) ((cw 8)), ExpHOL.loadByte (ExpHOL.op .add [ExpHOL.var .local (nm "p"), ExpHOL.var .local (nm "i")])])) (ProgHOL.assign .local (nm "i") (ExpHOL.op .add [ExpHOL.var .local (nm "i"), (cw 1)])))) (ProgHOL.return (ExpHOL.var .local (nm "v"))))))

theorem eRrl : InitECandidate.Solver.Spec.Mpt.Leaves.rrlBody = rrlBody := rfl

def rrlHead : ProgHOL 64 := match rrlBody with | .seq h _ => h | p => p
def rrlLB : ProgHOL 64 := match rrlBody with | .seq _ (.dec _ _ _ (.dec _ _ _ (.seq (.while _ b) _))) => b | p => p
def rrlC : ExpHOL 64 := .cmp .lower (.var .local (nm "i")) (.var .local (nm "n"))

theorem eBody : rrlBody = .seq rrlHead (.dec (nm "v") .one (cw 0) (.dec (nm "i") .one (cw 0)
    (.seq (.while rrlC rrlLB) (.return (.var .local (nm "v")))))) := rfl

def NLe8 (s : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ N : BitVec 64, s.locals.lookup (nm "n") = some (.val (.word N)) ∧ N.toNat ≤ 8

theorem nle8_set {x : MlS} {v : ValueHOL 64} {s : PanSemStateFiniteExact 64 σ} (h : x ≠ nm "n") (hn : NLe8 s) :
    NLe8 (setVarHOLFinite x v s) := by
  obtain ⟨N, hN, hl⟩ := hn; exact ⟨N, by rw [TxAl.lk_setVar_ne h]; exact hN, hl⟩

abbrev headP : Nat := 1
abbrev lbP : Nat := 0
abbrev rrlP : Nat := headP + ((8 + 1) * (lbP + 1) + 0)

theorem rrl_body : Inv.CostP σ guestCtx NLe8 rrlBody rrlP := by
  rw [eBody]
  refine Inv.costP_seq (R := NLe8) (Inv.costP_of_cost (InitECandidate.Solver.Walk.W6.cost_guest_costAH (p := rrlHead) (by decide_cbv)))
    (fun s _ h _ hn => ?_) ?_
  · obtain ⟨N, hN, hl⟩ := h
    exact ⟨N, (keepsB_sound (σ := σ) (nm "n") rrlHead (by decide_cbv) s (Or.inl hn)).trans hN, hl⟩
  refine Inv.costP_dec fun s _ h v _ _ => Inv.CostP.pre (P := NLe8) ?_ (fun t _ ht => ht ▸ nle8_set (by decide) h)
  refine Inv.costP_dec fun s _ h v hv _ => Inv.CostP.pre (P := fun t => NLe8 t ∧ ∃ w : BitVec 64,
      t.locals.lookup (nm "i") = some (.val (.word w)) ∧ w.toNat ≤ 8) ?_ (fun t _ ht => ?_)
  · refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _))
    refine InitECandidate.Solver.Divm.costP_while_inc_lowerV (I := NLe8) (C := 8) (by decide) (fun s h => h)
      (Inv.costP_of_cost (InitECandidate.Solver.Walk.W6.cost_guest_costAH (p := rrlLB) (by decide_cbv))) ?_
      (noContB_sound _ (by decide_cbv)) (stepsB_sound _ true _ (by decide_cbv)) ?_
    · intro s _ ⟨h, _⟩ _ hn
      obtain ⟨N, hN, hl⟩ := h
      exact ⟨N, (keepsB_sound (σ := σ) (nm "n") rrlLB (by decide_cbv) s (Or.inl hn)).trans hN, hl⟩
    · intro s ⟨N, hN, hl⟩ z hz
      rw [hN] at hz
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hz
      subst hz; exact hl
  · subst ht
    rw [ev_cw] at hv; cases hv
    exact ⟨nle8_set (by decide) h, BitVec.ofNat 64 0, lk_set_self _ _ _, by decide⟩

def RrlPre (vs : List (ValueHOL 64)) (_ : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ N : BitVec 64, vs[1]? = some (.val (.word N)) ∧ N.toNat ≤ 8

theorem rrl_callee : Inv.CalleeCostP σ guestCtx (nm "rlp_read_length") RrlPre rrlP := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, -, hlb⟩ := lookupCode_two InitECandidate.Solver.Spec.Mpt.Leaves.code_rlp_read_length (by decide) hl
  rw [eRrl]
  refine Inv.CostP.pre rrl_body ?_
  rintro s _ ⟨hloc, N, hN, hle⟩
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hN
  subst hN
  exact ⟨N, by rw [hloc]; exact hlb, hle⟩

end InitECandidate.Solver.Rlp
