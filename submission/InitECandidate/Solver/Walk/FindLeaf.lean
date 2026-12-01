import InitECandidate.Solver.Walk.WalkS
import InitECandidate.Solver.Tight.Analyzer
import InitECandidate.Solver.HtFd.Defs
import InitECandidate.Solver.Spec.Mpt.Leaves.Common

/-!
# `htab_find_leaf`: the node walk bounded by the memory domain

A completed iteration of `while n != 0 { var b = ld(nodes + n·32 + 24); … n = ld(nodes + n·32 + 8 | 16) }` loaded
the mapped address `nodes + n·32 + 24`, so `cost_while_walkS` bounds the walk by `walkK + 1 ≈ 2^40` iterations
(the analyzer charged `2^64 + 1`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Walk
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

def flBody : ProgHOL 64 :=
  ProgHOL.dec (nm "keybits") .one (ExpHOL.panop .mul [ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "t"), (cw 0)]), (cw 8)]) (ProgHOL.dec (nm "nodes") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "t"), (cw 40)])) (ProgHOL.dec (nm "n") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "t"), (cw 56)])) (ProgHOL.seq (ProgHOL.while (ExpHOL.cmp .notEqual (ExpHOL.var .local (nm "n")) ((cw 0))) (ProgHOL.dec (nm "b") .one (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "nodes"), ExpHOL.panop .mul [ExpHOL.var .local (nm "n"), (cw 32)], (cw 24)])) (ProgHOL.seq (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.var .local (nm "b")) (ExpHOL.var .local (nm "keybits"))) (ProgHOL.break) (ProgHOL.skip)) (ProgHOL.ite (ExpHOL.cmp .equal (ExpHOL.op .and [ExpHOL.shift .lsr (ExpHOL.loadByte (ExpHOL.op .add [ExpHOL.var .local (nm "key"), ExpHOL.shift .lsr (ExpHOL.var .local (nm "b")) ((cw 3))])) (ExpHOL.op .sub [(cw 7), ExpHOL.op .and [ExpHOL.var .local (nm "b"), (cw 7)]]), (cw 1)]) ((cw 0))) (ProgHOL.assign .local (nm "n") (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "nodes"), ExpHOL.panop .mul [ExpHOL.var .local (nm "n"), (cw 32)], (cw 8)]))) (ProgHOL.assign .local (nm "n") (ExpHOL.load .one (ExpHOL.op .add [ExpHOL.var .local (nm "nodes"), ExpHOL.panop .mul [ExpHOL.var .local (nm "n"), (cw 32)], (cw 16)]))))))) (ProgHOL.return (ExpHOL.var .local (nm "n")))))) 

def lp : ProgHOL 64 → ProgHOL 64 | .dec _ _ _ (.dec _ _ _ (.dec _ _ _ (.seq (.while _ b) _))) => b | p => p
def flLoopB : ProgHOL 64 := lp flBody
def flCond : ExpHOL 64 := .cmp .notEqual (.var .local (nm "n")) (cw 0)
def flRest : ProgHOL 64 := match flLoopB with | .dec _ _ _ r => r | p => p
def flAddr : ExpHOL 64 := .op .add [.var .local (nm "nodes"), .panop .mul [.var .local (nm "n"), cw 32], cw 24]

theorem eLoopB : flLoopB = .dec (nm "b") .one (.load .one flAddr) flRest := rfl

theorem load_hitE {s : PanSemStateFiniteExact 64 σ} {e : ExpHOL 64} {v : ValueHOL 64}
    (h : ev s (.load .one e) = some v) : ∃ w, ev s e = some (.val (.word w)) ∧ s.memaddrs w := by
  simp only [ev, evalHOLExact] at h
  split at h
  · split at h
    · rename_i w hw
      refine ⟨w, hw, ?_⟩
      rw [memLoadHOLExact] at h
      split at h
      · rename_i hd
        simpa using hd
      · simp at h
    · simp at h
  · simp at h

theorem fl_hit (t : PanSemStateFiniteExact 64 σ) (_ : InCtx t guestCtx)
    (hc : (evaluateHOLFiniteState t flLoopB).1 = none) :
    ∃ Nn V : BitVec 64, t.locals.lookup (nm "nodes") = some (.val (.word Nn)) ∧
      t.locals.lookup (nm "n") = some (.val (.word V)) ∧ t.memaddrs (Nn + V * 32 + 24) := by
  rw [eLoopB] at hc
  obtain ⟨v, hv, -⟩ := InitECandidate.Solver.HtFd.dec_completes (Or.inl hc)
  obtain ⟨w, hw, hm⟩ := load_hitE hv
  obtain ⟨x, y, z, hx, hy, hz, hxyz⟩ := InitECandidate.Solver.Spec.Mpt.Leaves.ev_add3_inv' hw
  obtain ⟨p, q, hp, hq, hpq⟩ := InitECandidate.Solver.Spec.Inv.ev_mul2_inv hy
  rw [ev_cw] at hq hz
  cases hq; cases hz
  simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hxyz hpq
  refine ⟨x, p, hx, hp, ?_⟩
  rw [hxyz, hpq] at hm
  rw [BitVec.add_assoc]
  exact hm

theorem loop_cost : Cost σ guestCtx (.while flCond flLoopB) ((walkK + 1) * (0 + 1)) := by
  have hok : loopOkWalk flCond flLoopB = true := by decide_cbv
  unfold loopOkWalk at hok
  split at hok
  · rename_i n hn
    have hnn : n = nm "n" := by
      have : walkVar flCond = some (nm "n") := rfl
      rw [this] at hn; exact (Option.some.inj hn).symm
    subst hnn
    simp only [Bool.and_eq_true] at hok
    obtain ⟨⟨⟨⟨hokn, hcr⟩, hni⟩, has⟩, hnc⟩ := hok
    exact cost_while_walkS (InitECandidate.Solver.Tight.cost_guest_costAP (B := 0) (by decide_cbv))
      (niB_sound _ _ hni) (assignsB_sound _ _ has) (noContB_sound _ hnc) hokn hcr (walkVar_word hn)
      (nm "nodes") (by decide) 24 fl_hit
  · cases hok

end InitECandidate.Solver.Walk

#print axioms InitECandidate.Solver.Walk.loop_cost
