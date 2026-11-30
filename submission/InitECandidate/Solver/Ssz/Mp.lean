import InitECandidate.Solver.Ssz.Mk
import InitECandidate.Solver.Improvements.MerkleShiftBound
import InitECandidate.Solver.Tight.Analyzer

/-!
# `merkleize_progressive`: the level loop bounded by the memory domain

`while off <+ n { …; merkleize(p + 32 off, cnt, size, roots + 32 k); …; k = k + 1 }`: a completed iteration's
`merkleize` call returned, so it hit `roots + 32 k` (`Ssz.mk_spec`), with `roots` kept and `k` stepped by one;
`Bnm.cost_while_hit` bounds the loop by `2^35 + 9` iterations instead of `2^64 + 1`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Ssz
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

private def v (s : String) : ExpHOL 64 := lv (nm s)
private def cl (f : String) (args : List (ExpHOL 64)) : ProgHOL 64 := .call (some (none, none)) (nm f) args

def mpRestIt : ProgHOL 64 :=
  .seq (.assign .local (nm "off") (.op .add [v "off", v "size"]))
    (.seq (.assign .local (nm "size") (.shift .lsl (v "size") (cw 2)))
      (.assign .local (nm "k") (.op .add [v "k", cw 1])))

def mpCall : ProgHOL 64 :=
  cl "merkleize" [.op .add [v "p", .panop .mul [v "off", cw 32]], v "cnt", v "size",
    .op .add [v "roots", .panop .mul [v "k", cw 32]]]

def mpIt : ProgHOL 64 :=
  .dec (nm "cnt") .one (.op .sub [v "n", v "off"])
    (.seq (.ite (.cmp .lower (v "size") (v "cnt")) (.assign .local (nm "cnt") (v "size")) .skip)
      (.seq mpCall mpRestIt))

def mpLoop2 : ProgHOL 64 :=
  .while (.cmp .notEqual (v "k") (cw 0))
    (.seq (.assign .local (nm "k") (.op .sub [v "k", cw 1]))
      (cl "sha256_pair" [.op .add [v "roots", .panop .mul [v "k", cw 32]], v "acc", v "acc"]))

def mpTail : ProgHOL 64 :=
  .seq (cl "memzero" [v "acc", cw 32])
    (.seq mpLoop2 (.seq (cl "memcpy" [v "out", v "acc", cw 32]) (.seq (cl "heap_release" [v "mark"]) (.return (cw 0)))))

def mpBody : ProgHOL 64 :=
  .decCall (nm "mark") .one (nm "heap_mark") []
    (.decCall (nm "roots") .one (nm "alloc") [.panop .mul [cw 24, cw 32]]
      (.decCall (nm "acc") .one (nm "alloc") [cw 32]
        (.dec (nm "k") .one (cw 0) (.dec (nm "off") .one (cw 0) (.dec (nm "size") .one (cw 1)
          (.seq (.while (.cmp .lower (v "off") (v "n")) mpIt) mpTail))))))

theorem code_mp : guestCode (nm "merkleize_progressive") =
    some ([(nm "p", .one), (nm "n", .one), (nm "out", .one)], mpBody, .one) := by
  have hm : Guest.Software.guestFn_merkleize_progressive ∈ Guest.Software.guestAst :=
    List.getElem_mem (l := Guest.Software.guestAst) (n := 188) (by decide +kernel)
  apply code_of_entry hm ⟨_, rfl⟩
  conv => lhs; cbv
  conv => rhs; cbv

variable {σ : Type}

theorem hoare_constF {P : PanSemStateFiniteExact 64 σ → Prop} {p : ProgHOL 64} {F : Prop} (h : ∀ s, P s → F) :
    Hoare σ guestCtx P p (fun _ _ => F) := fun s _ hs _ => h s hs

theorem mp_hits : Bnm.HitsAt (σ := σ) (nm "roots") (nm "k") 32 mpIt := by
  intro t ht hc
  let F : Prop := ∃ R K : BitVec 64, t.locals.lookup (nm "roots") = some (.val (.word R)) ∧
    t.locals.lookup (nm "k") = some (.val (.word K)) ∧ Hit guestCtx.memaddrs (R + K * BitVec.ofNat 64 32)
  let J : PanSemStateFiniteExact 64 σ → Prop := fun s => s.locals.lookup (nm "roots") = t.locals.lookup (nm "roots") ∧
    s.locals.lookup (nm "k") = t.locals.lookup (nm "k")
  have H : Hoare σ guestCtx (fun s => s = t) mpIt (fun r _ => r = none ∨ r = some .continue → F) := by
    unfold mpIt
    refine hoare_dec fun s1 _ hs1 w1 _ _ => ?_
    subst hs1
    refine hoare_seq (R := fun r s => (r = none → J s) ∧ r ≠ some .continue) ?_
      (fun r _ _ hr _ h h' => by rcases h' with h' | h'; exact absurd h' hr; exact absurd h' h.2) ?_
    · refine hoare_ite ?_ ?_
      · refine hoare_assign fun s _ ⟨hs, _⟩ w _ _ => ⟨fun _ => ?_, fun h => (by cases h)⟩
        subst hs
        exact ⟨by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)],
          by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]⟩
      · refine hoare_skip fun s _ ⟨hs, _⟩ => ⟨fun _ => ?_, fun h => (by cases h)⟩
        subst hs
        exact ⟨by rw [lk_set_ne _ _ (by decide)], by rw [lk_set_ne _ _ (by decide)]⟩
    refine hoare_seq (R := fun r _ => r = none ∧ F) ?_ (fun _ _ _ hr _ h => absurd h.1 hr)
      (hoare_post (hoare_constF (P := fun _ => none = none ∧ F) (F := F) fun _ h => h.2) (fun _ _ _ _ h _ => h))
    refine hoare_pre (P := J) ?_ (fun _ _ h => h.1 rfl)
    refine hoare_callD mk_spec fun s _ hJ vs hvs _ w _ hRet _ => ⟨rfl, ?_⟩
    obtain ⟨x1, vs1, rfl, -, h1⟩ := Spec.evs_cons_inv hvs
    obtain ⟨x2, vs2, rfl, -, h2⟩ := Spec.evs_cons_inv h1
    obtain ⟨x3, vs3, rfl, -, h3⟩ := Spec.evs_cons_inv h2
    obtain ⟨x4, vs4, rfl, h4, h5⟩ := Spec.evs_cons_inv h3
    obtain ⟨R, Y, hR, hY, hx4⟩ := InitECandidate.Solver.Spec.Inv.ev_add2_inv h4
    obtain ⟨K, C, hK, hC, hY'⟩ := InitECandidate.Solver.Spec.Inv.ev_mul2_inv hY
    unfold v at hR hK
    rw [ev_lv] at hR hK
    rw [ev_cw] at hC
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hC hY'
    subst hC hY' hx4
    refine ⟨R, K, by rw [← hJ.1]; exact hR, by rw [← hJ.2]; exact hK, ?_⟩
    exact hRet w rfl _ rfl
  have htr : Tracked (evaluateHOLFiniteState t mpIt).1 := by rcases hc with h | h <;> rw [h] <;> trivial
  exact H t ht rfl htr hc

abbrev mpItB : Nat := 0 + (1 + MerkleShiftBound.price + 0 + 0)

theorem mpIt_cost : Cost σ guestCtx mpIt mpItB := by
  have h1 : Cost σ guestCtx (.ite (.cmp .lower (v "size") (v "cnt")) (.assign .local (nm "cnt") (v "size")) .skip) 0 :=
    InitECandidate.Solver.Tight.cost_guest_costAT (by decide_cbv)
  have h2 : Cost σ guestCtx mpRestIt 0 := InitECandidate.Solver.Tight.cost_guest_costAT (by decide_cbv)
  have h3 : Cost σ guestCtx mpCall (1 + MerkleShiftBound.price + 0) :=
    cost_call (Bh := 0) MerkleShiftBound.callee_cost (by intro _ _ _ _ h; cases h)
  exact cost_dec (cost_seq h1 (cost_seq h3 h2))

abbrev mpPrice : Nat := 1 + 0 + (1 + 2 + (1 + 2 + ((2 ^ 35 + 9) * (mpItB + 1) + 36893488422297010253)))

theorem mp_body_cost : Cost σ guestCtx mpBody mpPrice := by
  unfold mpBody
  refine cost_decCall (InitECandidate.Solver.Tight.tblT_sound _ _ (by decide_cbv))
    (cost_decCall (InitECandidate.Solver.Tight.tblT_sound _ _ (by decide_cbv))
    (cost_decCall (InitECandidate.Solver.Tight.tblT_sound _ _ (by decide_cbv))
    (cost_dec (cost_dec (cost_dec (cost_seq
      (Bnm.cost_while_hit (by decide) (by decide) mpIt_cost mp_hits (by decide) (by decide))
      (InitECandidate.Solver.Tight.cost_guest_costAT (p := mpTail) (by decide_cbv))))))))

theorem mp_cost : CalleeCost σ guestCtx (nm "merkleize_progressive") mpPrice := by
  intro vs actual callee rs lookup
  obtain ⟨ps, hc⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_mp] at hc
  have : actual = mpBody := (congrArg (fun entry => entry.2.1) (Option.some.inj hc)).symm
  rw [this]
  exact mp_body_cost

#print axioms mp_cost
#eval mpPrice

end InitECandidate.Solver.Ssz
