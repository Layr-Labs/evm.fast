import InitECandidate.Solver.CallLd.ReqList
import InitECandidate.Solver.CallLd.FrameHit
import InitECandidate.Solver.BalR.RemoveK
import InitECandidate.Solver.Band6.Loop
import InitECandidate.Solver.AddrDec.Rule

/-!
# `htr_request_list`'s loop, bounded by the memory domain

When `kind` holds `j < 5`, a completed iteration called `htr_j(…, roots + i·32)`, which returned, so it hit
`roots + i·32` (`FrameHit.frame_spec`); the iteration keeps `roots` and `kind` and steps `i` by one, so
`BalR.costP_while_addrIK` bounds the loop by `⌈(2^35 + 8) / 32⌉ + 1` iterations. Otherwise no conditional fires and an iteration
costs only its counter step (`Band6.costP_while_inc_less`, `2^64 + 1` iterations).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.CallLd.RlHit
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Helpers InitECandidate.Solver.MemSafe.Aw
open InitECandidate.Solver.CallLd.ReqList InitECandidate.Solver.AddrDec InitECandidate.Solver.TxAl
open AcceptedCostOverrideRules

variable {σ : Type}

abbrev Locals := HolFiniteMapExact MlS (ValueHOL 64)

/-- `m` holds words `R`, `I` at `roots`, `i`, and `R + I·32` is hit. -/
def Fm (m : Locals) : Prop :=
  ∃ R I : BitVec 64, m.lookup rootsN = some (.val (.word R)) ∧ m.lookup iN = some (.val (.word I)) ∧
    Hit guestCtx.memaddrs (R + I * BitVec.ofNat 64 32)

def PA (m : Locals) (h : Prop) (t : PanSemStateFiniteExact 64 σ) : Prop := t.locals = m ∧ h

theorem ite_fl (m : Locals) (j : Nat) {f en : MlS} {k : Nat} {ss : List Stp}
    (hc : guestCode f = some ([(en, ShapeHOL.one), (Aw.outN, ShapeHOL.one)], frameBody en k ss, ShapeHOL.one)) (hen : en ≠ Aw.outN)
    (h h' : Prop)
    (hmiss : ∀ t : PanSemStateFiniteExact 64 σ, t.locals = m →
      ev t (.cmp .equal (lv kindN) (cw j)) = some (.val (.word 0)) → h → h')
    (hhit : Fm m → h') :
    Hoare σ guestCtx (PA m h) (rlIte j f) (fun r t => r = none ∧ PA m h' t) := by
  unfold rlIte
  refine hoare_ite ?_ (hoare_skip fun s _ hp => ⟨rfl, hp.1.1, hmiss s hp.1.1 hp.2 hp.1.2⟩)
  refine hoare_callD (FrameHit.frame_spec hc hen) ?_
  intro s _ hs vs hvs _ v _ hR _
  refine ⟨rfl, hs.1.1, hhit ?_⟩
  obtain ⟨v1, vs1, rfl, -, h1⟩ := Spec.evs_cons_inv hvs
  obtain ⟨v2, vs2, rfl, h2, -⟩ := Spec.evs_cons_inv h1
  obtain ⟨x, y, hx, hy, rfl⟩ := Spec.Inv.ev_add2_inv h2
  obtain ⟨a, b, ha, hb, hab⟩ := Spec.Inv.ev_mul2_inv hy
  rw [ev_cw] at hb
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hb hab
  subst hb hab
  have hm := hs.1.1
  refine ⟨x, a, ?_, ?_, hR v rfl _ rfl⟩
  · rw [← hm]; exact hx
  · rw [← hm]; exact ha

theorem cond_ne {t : PanSemStateFiniteExact 64 σ} {o j : Nat} (hj : j < 5) (ho : o < 5)
    (hk : t.locals.lookup kindN = some (.val (.word (BitVec.ofNat 64 o))))
    (h : ev t (.cmp .equal (lv kindN) (cw j)) = some (.val (.word 0))) : o ≠ j := by
  intro he
  subst he
  rw [ev_cmp (ev_lw hk) (ev_cw t o)] at h
  simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL] at h

/-- With `kind = o < 5`, a completed iteration hit `roots + i·32` (in the locals it started from). -/
theorem loop_hit (m : Locals) (o : Nat) (ho : o < 5)
    (hk : m.lookup kindN = some (.val (.word (BitVec.ofNat 64 o)))) :
    Hoare σ guestCtx (fun t => t.locals = m) rlLoop (fun r _ => r = none ∨ r = some .continue → Fm m) := by
  have mi : ∀ j, j < 5 → ∀ t : PanSemStateFiniteExact 64 σ, t.locals = m →
      ev t (.cmp .equal (lv kindN) (cw j)) = some (.val (.word 0)) → (o < j → Fm m) → (o < j + 1 → Fm m) := by
    intro j hj t ht hc h1 h2
    have := cond_ne hj ho (ht ▸ hk) hc
    exact h1 (by omega)
  have hi : ∀ j, Fm m → (o < j + 1 → Fm m) := fun _ h _ => h
  unfold rlLoop
  refine hoare_pre (P := PA m (o < 0 → Fm m)) ?_ (fun t _ ht => ⟨ht, fun h => absurd h (by omega)⟩)
  refine hoare_seq (ite_fl m 0 code_htr_deposit (by decide) _ _ (mi 0 (by omega)) (hi 0))
    (fun _ _ _ hr _ h => absurd h.1 hr) (hoare_pre ?_ fun _ _ h => h.2)
  refine hoare_seq (ite_fl m 1 code_htr_wdreq (by decide) _ _ (mi 1 (by omega)) (hi 1))
    (fun _ _ _ hr _ h => absurd h.1 hr) (hoare_pre ?_ fun _ _ h => h.2)
  refine hoare_seq (ite_fl m 2 code_htr_cons (by decide) _ _ (mi 2 (by omega)) (hi 2))
    (fun _ _ _ hr _ h => absurd h.1 hr) (hoare_pre ?_ fun _ _ h => h.2)
  refine hoare_seq (ite_fl m 3 code_htr_bdep (by decide) _ _ (mi 3 (by omega)) (hi 3))
    (fun _ _ _ hr _ h => absurd h.1 hr) (hoare_pre ?_ fun _ _ h => h.2)
  refine hoare_seq (ite_fl m 4 code_htr_bexit (by decide) _ _ (mi 4 (by omega)) (hi 4))
    (fun _ _ _ hr _ h => absurd h.1 hr) (hoare_pre ?_ fun _ _ h => h.2)
  exact hoare_assign fun s _ hp _ _ _ _ => hp.2 (by omega)

def kw (o : Nat) : Option (ValueHOL 64) := some (.val (.word (BitVec.ofNat 64 o)))

theorem keeps_kind : Keeps σ kindN rlLoop := keepsB_sound kindN rlLoop (by decide)
theorem keeps_roots : Keeps σ rootsN rlLoop := keepsB_sound rootsN rlLoop (by decide)
theorem steps_i : Steps σ iN (stepFun true) rlLoop := stepsB_sound iN true rlLoop (by decide)

def lc : ExpHOL 64 := .cmp .less (lv iN) (lv nN)

def bHit : Nat := ((2 ^ 35 + 8 + (32 - 1)) / 32 + 1) * (bIter + 1)

theorem hit_while (o : Nat) (ho : o < 5) :
    Inv.CostP σ guestCtx (KP (kw o)) (.while lc rlLoop) bHit := by
  obtain ⟨L, hL, ⟨lo, hdom⟩, -, hL35⟩ := guestCtx_bounded
  have hsl : alignSlack 64 = 8 := by decide
  have hLs : L + alignSlack 64 ≤ 2 ^ 64 := by unfold addrStepMax at hL; omega
  refine (BalR.costP_while_addrIK (AddrDec.strideAddr rootsN iN 32) lo (L + alignSlack 64) 32 32
    (by decide) (by unfold addrStepMax at hL; omega) (fun s h => h) ((loop_costP _).pre fun _ _ h => h.1)
    (fun _ => rfl) ?_).mono ?_
  · intro t ht hI _ hcomp
    have hx : LoopExit (evaluateHOLFiniteState t rlLoop).1 := by
      rcases hcomp with h | h <;> simp [LoopExit, h]
    have hh := loop_hit (σ := σ) t.locals o ho hI t ht rfl
      (by rcases hcomp with h | h <;> rw [h] <;> trivial) hcomp
    obtain ⟨R, I, hR, hI', hm⟩ := hh
    have hk' := keeps_kind (σ := σ) t hx
    have hR' := keeps_roots (σ := σ) t hx
    have hi' := steps_i (σ := σ) t I hI' hcomp
    refine ⟨by unfold KP; rw [hk']; exact hI, R + I * BitVec.ofNat 64 32, ?_, hit_offset hdom hLs hm,
      BitVec.ofNat 64 32, by decide, by decide, ?_⟩
    · unfold AddrDec.strideAddr wordLocal; rw [hR, hI']
    · unfold AddrDec.strideAddr wordLocal
      rw [hR', hR, hi']
      simp only [stepFun, if_true]
      congr 1
      rw [BitVec.add_mul]; simp [BitVec.add_assoc]
  · unfold bHit; rw [hsl]; exact Nat.mul_le_mul_right _ (by omega)

theorem miss_while (o : Option (ValueHOL 64)) (hne : ∀ j, j < 5 → o ≠ kw j) :
    Inv.CostP σ guestCtx (KP o) (.while lc rlLoop) ((2 ^ 64 + 1) * (0 + 1)) := by
  refine Band6.costP_while_inc_less (fun s h => h) ?_ ?_ (noContB_sound rlLoop (by decide)) steps_i
  · refine ((chain o (ite_miss _ (hne 0 (by omega))) (ite_miss _ (hne 1 (by omega)))
      (ite_miss _ (hne 2 (by omega))) (ite_miss _ (hne 3 (by omega))) (ite_miss _ (hne 4 (by omega)))).mono
      (by simp only [Nat.max_self, Nat.add_zero, Nat.le_refl])).pre fun _ _ h => h.1
  · intro s _ hp _ hr
    have := keeps_kind (σ := σ) s (by simp [LoopExit, hr])
    unfold KP; rw [this]; exact hp.1

theorem while_cost2 : Cost σ guestCtx (.while lc rlLoop) bHit := by
  have key : ∀ o, Inv.CostP σ guestCtx (KP o) (.while lc rlLoop) bHit := by
    intro o
    have hb : (2 ^ 64 + 1) * (0 + 1) ≤ bHit := by decide +kernel
    by_cases e0 : o = kw 0
    · subst e0; exact hit_while 0 (by omega)
    by_cases e1 : o = kw 1
    · subst e1; exact hit_while 1 (by omega)
    by_cases e2 : o = kw 2
    · subst e2; exact hit_while 2 (by omega)
    by_cases e3 : o = kw 3
    · subst e3; exact hit_while 3 (by omega)
    by_cases e4 : o = kw 4
    · subst e4; exact hit_while 4 (by omega)
    refine (miss_while o fun j hj => ?_).mono hb
    interval_cases j <;> assumption
  exact Inv.cost_of_costP_true fun s hs _ hg => key (s.locals.lookup kindN) s hs rfl hg

def rlPrice2 : Nat := 1 + 0 + (1 + 2 + (bHit + bRest))

theorem body_cost2 : Cost σ guestCtx rlBody rlPrice2 := by
  rw [eBody]
  exact cost_decCall (tb (by decide_cbv)) (cost_decCall (tb (by decide_cbv))
    (cost_dec (cost_seq while_cost2 rest_cost)))

theorem rl_cost2 : CalleeCost σ guestCtx (nm "htr_request_list") rlPrice2 := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_htr_request_list] at h
  have : actual = rlBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact body_cost2

def st3 : TblState := overrideCost sszLit (nm "htr_request_list") rlPrice2

theorem st3_sound : StateSound σ guestCtx st3 := overrideCost_sound sszLit_sound rl_cost2

theorem rq_price2 : CompactCostReplay.price st3 rqBody = some 59421123112941689717870265737051 := by decide_cbv

theorem rq_cost2 : CalleeCost σ guestCtx (nm "htr_requests") 59421123112941689717870265737051 := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_htr_requests] at h
  have : actual = rqBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact CompactCostReplay.program_cost st3_sound rq_price2

end InitECandidate.Solver.CallLd.RlHit

#print axioms InitECandidate.Solver.CallLd.RlHit.rq_cost2
