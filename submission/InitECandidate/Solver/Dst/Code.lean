import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.Improvements.CompactCostReplay
import InitECandidate.Solver.Vbal.Cost
import InitECandidate.Solver.Improvements.AcceptedExactWhileCost

/-!
# `destroy_storage`: code and the unconditional price of its loop body

```
fun 1 destroy_storage(1 addr) {
  var outer = lds 1 (ts + TS_STOR_WRITES);
  var {1,1} m = htab_get(outer, addr);
  if m.0 == 0 { return 0; }
  var inner = m.1;
  var cap = lds 1 (inner + HT_COUNT);
  var i = 0;
  while i < cap {
    var {1,1,1} s = htab_item(inner, i);
    if s.0 != 0 { var 1 k = sk_make(addr, s.1); htab_set(lds 1 (ts + TS_STOR_READS), k, 1); }
    i = i + 1;
  }
  jdel(outer, addr);
  return 0;
}
```
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Dst
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open Flapjack.Compiler.Encoders.Asm

def dsLoopBody : ProgHOL 64 :=
  .decCall (nm "s") (.comb [.one, .one, .one]) (nm "htab_item") [lv (nm "inner"), lv (nm "i")]
    (.seq (.ite (.cmp .notEqual (.rfield 0 (lv (nm "s"))) (cw 0))
        (.decCall (nm "k") .one (nm "sk_make") [lv (nm "addr"), .rfield 1 (lv (nm "s"))]
          (.call (some (none, none)) (nm "htab_set")
            [.load .one (.op .add [.var .global (nm "ts"), cw 24]), lv (nm "k"), cw 1]))
        .skip)
      (.assign .local (nm "i") (.op .add [lv (nm "i"), cw 1])))

def dsWhile : ProgHOL 64 := .while (.cmp .less (lv (nm "i")) (lv (nm "cap"))) dsLoopBody

def dsTail : ProgHOL 64 :=
  .seq (.call (some (none, none)) (nm "jdel") [lv (nm "outer"), lv (nm "addr")]) (.return (cw 0))

def dsAfterCap : ProgHOL 64 := .dec (nm "i") .one (cw 0) (.seq dsWhile dsTail)

def dsCap : ProgHOL 64 :=
  .dec (nm "cap") .one (.load .one (.op .add [lv (nm "inner"), cw 24])) dsAfterCap

def dsInner : ProgHOL 64 := .dec (nm "inner") .one (.rfield 1 (lv (nm "m"))) dsCap

def dsChk : ProgHOL 64 := .ite (.cmp .equal (.rfield 0 (lv (nm "m"))) (cw 0)) (.return (cw 0)) .skip

def dsM : ProgHOL 64 :=
  .decCall (nm "m") (.comb [.one, .one]) (nm "htab_get") [lv (nm "outer"), lv (nm "addr")] (.seq dsChk dsInner)

def dsBody : ProgHOL 64 :=
  .dec (nm "outer") .one (.load .one (.op .add [.var .global (nm "ts"), cw 32])) dsM

def dsParams : List (MlS × ShapeHOL) := [(nm "addr", .one)]

theorem code_ds : guestCode (nm "destroy_storage") = some (dsParams, dsBody, .one) := by
  have h : fnEntry Guest.Software.guestFn_destroy_storage = (nm "destroy_storage", dsParams, dsBody, .one) := by
    conv => lhs; cbv
    conv => rhs; cbv
  exact code_of_entry
    (List.getElem_mem (l := Guest.Software.guestAst) (n := 389) (by decide)) ⟨_, rfl⟩ h

open AcceptedCostOverrideRules in
def costs : TblState :=
  ([(nm "htab_set", 180388626654), (nm "sk_make", 19327352860), (nm "htab_item", 0)], [], [])

open AcceptedCostOverrideRules in
theorem costs_sound {σ : Type} : StateSound σ guestCtx costs :=
  overrideCost_sound (overrideCost_sound (overrideCost_sound stateSound_empty
    (CompactCostReplay.accepted (f := nm "htab_item") (B := 0) (by decide_cbv)))
    (InitECandidate.Solver.Walk.hFind23_cost (f := nm "sk_make") (B := 19327352860) (by decide_cbv)))
    (InitECandidate.Solver.Walk.hFind23_cost (f := nm "htab_set") (B := 180388626654) (by decide_cbv))

def bBody : Nat := 199715979517

theorem body_cost {σ : Type} : Cost σ guestCtx dsLoopBody bBody :=
  CompactCostReplay.program_cost costs_sound (by decide_cbv)

variable {σ : Type}

theorem keeps_cap : Keeps σ (nm "cap") dsLoopBody := keepsB_sound _ _ (by decide)
theorem steps_i : Steps σ (nm "i") (stepFun true) dsLoopBody := stepsB_sound _ true _ (by decide)

theorem guard_lt {t : PanSemStateFiniteExact 64 σ} {x w : BitVec 64}
    (hx : t.locals.lookup (nm "i") = some (.val (.word x)))
    (hw : t.locals.lookup (nm "cap") = some (.val (.word w)))
    (hw63 : w.toNat < 2 ^ 63) (hxw : x.toNat ≤ w.toNat)
    (hc : CondTrue t (.cmp .less (lv (nm "i")) (lv (nm "cap")))) : x.toNat < w.toNat := by
  obtain ⟨u, hu, hne⟩ := hc
  change ev t (.cmp .less (.var .local (nm "i")) (.var .local (nm "cap"))) = some (.val (.word u)) at hu
  obtain ⟨a, b, ha, hb, hab⟩ := ev_cmp_inv hu
  change t.locals.lookup (nm "i") = _ at ha
  change t.locals.lookup (nm "cap") = _ at hb
  rw [hx] at ha; rw [hw] at hb
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at ha hb hab
  subst ha hb
  have hcmp : wordCmpHOL .less x w = true := by
    cases h : wordCmpHOL .less x w with
    | true => rfl
    | false => rw [h] at hab; exact absurd (by simpa using hab) hne
  change holAsmSignedLess x w = true at hcmp
  unfold holAsmSignedLess at hcmp
  have hx63 : x.toNat < 2 ^ 63 := by omega
  simp only [show (64 : Nat) - 1 = 63 from rfl, hx63, hw63, if_true] at hcmp
  exact of_decide_eq_true hcmp

/-- The loop invariant: `cap = w ≤ C` and `i = x ≤ w`. -/
def LI (C : Nat) (t : PanSemStateFiniteExact 64 σ) : Prop :=
  ∃ w x : BitVec 64, t.locals.lookup (nm "cap") = some (.val (.word w)) ∧
    t.locals.lookup (nm "i") = some (.val (.word x)) ∧ w.toNat ≤ C ∧ x.toNat ≤ w.toNat

def mu (t : PanSemStateFiniteExact 64 σ) : Nat :=
  match t.locals.lookup (nm "cap"), t.locals.lookup (nm "i") with
  | some (.val (.word w)), some (.val (.word x)) => w.toNat - x.toNat
  | _, _ => 0

theorem mu_eq {t : PanSemStateFiniteExact 64 σ} {w x : BitVec 64}
    (hw : t.locals.lookup (nm "cap") = some (.val (.word w)))
    (hx : t.locals.lookup (nm "i") = some (.val (.word x))) : mu t = w.toNat - x.toNat := by
  unfold mu; rw [hw, hx]

theorem body_step {C : Nat} (hC : C < 2 ^ 63) (s : PanSemStateFiniteExact 64 σ)
    (hI : LI C s) (hc : CondTrue s (.cmp .less (lv (nm "i")) (lv (nm "cap"))))
    (hr : (evaluateHOLFiniteState s dsLoopBody).1 = none ∨
      (evaluateHOLFiniteState s dsLoopBody).1 = some .continue) :
    LI C (evaluateHOLFiniteState s dsLoopBody).2 ∧
      mu (evaluateHOLFiniteState s dsLoopBody).2 < mu s := by
  obtain ⟨w, x, hw, hx, hwC, hxw⟩ := hI
  have hlt := guard_lt hx hw (by omega) hxw hc
  have hk := keeps_cap (σ := σ) s (by rcases hr with h | h <;> simp [LoopExit, h])
  have hs := steps_i (σ := σ) s x hx hr
  rw [hw] at hk
  have hsucc : (x + 1).toNat = x.toNat + 1 := by
    rw [BitVec.toNat_add]
    have : (1 : BitVec 64).toNat = 1 := rfl
    rw [this, Nat.mod_eq_of_lt (by omega)]
  change _ = some (ValueHOL.val (HolWordLab.word (x + 1))) at hs
  refine ⟨⟨w, x + 1, hk, hs, hwC, by omega⟩, ?_⟩
  rw [mu_eq hk hs, mu_eq hw hx]; omega

theorem while_costP {C : Nat} (hC : C < 2 ^ 63) :
    Inv.CostP σ guestCtx (LI C) dsWhile (C * (bBody + 1)) := by
  unfold dsWhile
  refine AcceptedExactWhileCost.costP_while_exact (I := LI C) mu C (fun s h => h) (fun _ => rfl)
    (Inv.costP_of_cost body_cost) ?_ ?_ ?_ ?_
  · intro s _ ⟨hI, hc⟩ _ hr
    exact (body_step hC s hI hc hr).1
  · intro s _ ⟨w, x, hw, hx, hwC, hxw⟩ _
    rw [mu_eq hw hx]; omega
  · intro s _ ⟨w, x, hw, hx, hwC, hxw⟩ hc
    have := guard_lt hx hw (by omega) hxw hc
    rw [mu_eq hw hx]; omega
  · intro k s _ ⟨hI, hc, hk⟩ _ hr
    have := (body_step hC s hI hc hr).2
    omega

end InitECandidate.Solver.Dst

#print axioms InitECandidate.Solver.Dst.code_ds
#print axioms InitECandidate.Solver.Dst.body_cost
#print axioms InitECandidate.Solver.Dst.while_costP
