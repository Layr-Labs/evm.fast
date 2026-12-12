import InitECandidate.Solver.MemSafe.Frames.FinJ

/-!
# `finish_child`: the bundle entry `finCost`

**`fin_condCost`**: `CondCost … "finish_child" (sg0 []) (PreFinJ M) (finBnd b)`, from the callee
costs `FinCosts` (all-states table entries, and a conditional entry for `rollback_child_access`
under `G` with the child's EV object as argument: `htab_truncate` needs well-formed tables).

The walk: the 11 local loads (`DL`), then `finA` (all-states cost; `finA_hoare` gives `PA` after
it), the switch (exact states, `finB_switch` gives `G` and the child's EV object: `PRb`), `finB`
(the rollback calls under `PRb`, the rest all-states) and `finR` (all-states).
-/

set_option linter.unusedTactic false
set_option linter.unreachableTactic false

namespace InitECandidate.Solver.MemSafe.Frames
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type} {X : Ctx 64}

/-- The callee bounds of `finish_child`. -/
structure FinBs where
  sr : Nat
  rf : Nat
  fh : Nat
  cf : Nat
  rb : Nat
  ie : Nat
  cr : Nat
  sd : Nat
  sp : Nat
  ios : Nat
  au : Nat
  mn : Nat
  mc : Nat
  scr : Nat
  fmr : Nat
  pc : Nat

/-- The callee costs of `finish_child`: table entries, and the conditional entry of
`rollback_child_access`. -/
structure FinCosts (σ : Type) (X : Ctx 64) (C : Cfg) (H : Hooks σ) (tEV : Nat)
    (Ic : Gam → Mem → Nat → BitVec 64 → BitVec 64 → Prop) (gwcf gw : List MlS) (b : FinBs) :
    Prop where
  sr : CondCost σ X C H (nm "state_restore") (sgA 1 [Hooks.gJn]) (fun _ s _ => JrNZ s) b.sr
  rf : CalleeCost σ X (nm "refill_frame_state_gas") b.rf
  fh : CalleeCost σ X (nm "frame_halt") b.fh
  /-- Under `G`, at `FinHyps.cf`'s precondition (`set_code` priced under `G`). -/
  cf : CondCost σ X C H (nm "create_finish") (sgA 2 gwcf) (CfPre C tEV) b.cf
  rb : CondCost σ X C H (nm "rollback_child_access") (sgRb tEV) (fun _ _ _ => True) b.rb
  ie : CalleeCost σ X (nm "incorporate_child_on_error") b.ie
  cr : CalleeCost σ X (nm "credit_state_gas_refund") b.cr
  sd : CalleeCost σ X (nm "set_retdata") b.sd
  sp : CalleeCost σ X (nm "stack_push") b.sp
  /-- Under `G`, at `FinHyps.ic`'s precondition (the child's deletion table is a live table). -/
  ios : CondCost σ X C H (nm "incorporate_child_on_success") (sgA 1 gw) (IcPreG tEV Ic) b.ios
  au : CalleeCost σ X (nm "address_to_u256") b.au
  mn : CalleeCost σ X (nm "min") b.mn
  mc : CalleeCost σ X (nm "memcpy") b.mc
  scr : CalleeCost σ X (nm "scratch_release") b.scr
  fmr : CalleeCost σ X (nm "frame_mem_release") b.fmr
  pc : CalleeCost σ X (nm "pc_add") b.pc

def bH (b : FinBs) : Nat := 3 + b.sr + b.rf + b.fh
def bA (b : FinBs) : Nat := max (1 + b.cf + bH b) (1 + b.sr)
def bErr (b : FinBs) : Nat := 5 + b.rb + b.ie + b.cr + b.sd + b.sp
def bOk2 (b : FinBs) : Nat := 4 + b.ios + b.sd + b.au + b.sp
def bOk1 (b : FinBs) : Nat := 3 + b.ios + b.sd + b.sp
def bCopy (b : FinBs) : Nat := 2 + b.mn + b.mc
def bB (b : FinBs) : Nat := max (max (bErr b) (bOk2 b)) (max (bErr b) (bOk1 b) + bCopy b)
def bR (b : FinBs) : Nat := 3 + b.scr + b.fmr + b.pc

/-- **The bound of `finish_child`.** -/
def finBnd (b : FinBs) : Nat := bA b + bB b + bR b

theorem good_of_tracked {r : Option (PanSemResultExact 64)} (h : Tracked r) : Good r := by
  rcases r with _ | r
  · exact good_none
  · cases r <;> simp_all [Tracked, Good]

theorem hoare_of_hoareG {P : State σ → Prop} {p : ProgHOL 64}
    {Q : Option (PanSemResultExact 64) → State σ → Prop} (h : HoareG σ X P p Q) :
    Hoare σ X P p Q :=
  fun s hs hp ht => h s hs hp (good_of_tracked ht)

/-- At the rollback calls: the child's local and EV object, and `G`. -/
def PRb (C : Cfg) (H : Hooks σ) (tEV : Nat) (e : BitVec 64) (s : State σ) : Prop :=
  s.locals.lookup (nm "child") = some (.val (.word e)) ∧
    ∃ Γ, G C H Γ s ∧ ∃ o ∈ Γ, o.base = e ∧ o.ty = tEV

/-- At the success branches: `PRb` and `incorporate_child_on_success`'s precondition. -/
def PRbI (C : Cfg) (H : Hooks σ) (tEV : Nat) (Ic : Gam → Mem → Nat → BitVec 64 → BitVec 64 → Prop)
    (e : BitVec 64) (s : State σ) : Prop :=
  PRb C H tEV e s ∧ ∃ Γ p, G C H Γ s ∧ ptrsOf s = some p ∧ IcPreG tEV Ic [.val (.word e)] s Γ

theorem prb_setVar {C : Cfg} {H : Hooks σ} (hH : HooksLawful C H) {tEV : Nat} {e : BitVec 64}
    {s : State σ} (h : PRb C H tEV e s) {n : MlS} (hn : n ≠ nm "child") (v : ValueHOL 64) :
    PRb C H tEV e (setVarHOLFinite n v s) := by
  obtain ⟨hc, Γ, hG, ho⟩ := h
  exact ⟨by rw [lk_set_ne _ _ hn]; exact hc, Γ, (G_locFree hH s _ s.clock).mpr hG, ho⟩

theorem prbI_setVar {C : Cfg} {H : Hooks σ} (hH : HooksLawful C H) {tEV : Nat}
    {Ic : Gam → Mem → Nat → BitVec 64 → BitVec 64 → Prop} {e : BitVec 64}
    {s : State σ} (h : PRbI C H tEV Ic e s) {n : MlS} (hn : n ≠ nm "child") (v : ValueHOL 64) :
    PRbI C H tEV Ic e (setVarHOLFinite n v s) := by
  obtain ⟨h1, Γ, p, hG, hp, hpre⟩ := h
  exact ⟨prb_setVar hH h1 hn v, Γ, p, (G_locFree hH s _ s.clock).mpr hG,
    (ptrsOf_congr rfl).trans hp, hpre⟩

/-- One local load, for the cost walk. -/
theorem dl_costDec {s0 : State σ} {lw : List (MlS × BitVec 64)} {n : MlS} {e : ExpHOL 64}
    {w : BitVec 64} {k : ProgHOL 64} {B : Nat}
    (hn : n ∉ lw.map Prod.fst)
    (hv : ∀ u, DL s0 lw u → ∀ v, ev u e = some v → v = .val (.word w))
    (hk : Inv.CostP σ X (DL s0 ((n, w) :: lw)) k B) :
    Inv.CostP σ X (DL s0 lw) (.dec n .one e k) B := by
  refine Inv.costP_dec fun s _ hs v hev _ => Inv.CostP.pre hk fun t _ ht => ?_
  obtain rfl := hv s hs v hev
  subst ht
  obtain ⟨⟨l, rfl⟩, hlw⟩ := hs
  refine ⟨⟨_, rfl⟩, fun xw hxw => ?_⟩
  rcases List.mem_cons.mp hxw with rfl | hxw
  · exact lk_set_self _ _ _
  · rw [lk_set_ne _ _ (fun h => hn (by rw [h]; exact List.mem_map_of_mem hxw))]; exact hlw xw hxw

/-- Call with exception handler whose cost uses a postcondition `Q` established by `FunSpec` on `.exception hid v`. -/
private theorem costP_call_handlerP {P Q : State σ → Prop} {hid hv : MlS} {hp : ProgHOL 64}
    {f : MlS} {args : List (ExpHOL 64)}
    {Pre : List (ValueHOL 64) → State σ → Prop}
    {R : List (ValueHOL 64) → State σ → PanSemResultExact 64 → State σ → Prop} {Bf Bh : Nat}
    (hf : Inv.CalleeCostP σ X f Pre Bf) (hspec : FunSpec σ X f R)
    (hpre : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs →
      ∀ callee, Pre vs (callEntryStateHOLFinite s callee))
    (hex : ∀ s, InCtx s X → P s → ∀ vs, evs s args = some vs →
      ∀ callee v st, R vs (callEntryStateHOLFinite s callee) (.exception hid v) st →
        Q (setVarHOLFinite hv v { st with locals := s.locals }))
    (hh : Inv.CostP σ X Q hp Bh) :
    Inv.CostP σ X P (.call (some (none, some (hid, hv, hp))) f args) (1 + Bf + Bh) := by
  intro s hs hpP
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.call (some (none, some (hid, hv, hp))) f args)]
  dsimp only
  split
  · intro _; dsimp only; omega
  · rename_i values hvals
    rw [hs.1]
    split
    · intro _; dsimp only; omega
    · rename_i body callee rs hlook
      split
      · intro h; exact absurd rfl h.1
      · rename_i hclock
        have hb : ∀ r st, evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body = (r, st) →
            Good r → s.clock ≤ st.clock + 1 + Bf ∧ InCtx st X := by
          intro r st heq hr
          have h1 := hf values body callee rs hlook (callEntryStateHOLFinite s callee)
            hs ⟨rfl, hpre s hs hpP values hvals callee⟩ (by rw [heq]; exact hr)
          have h2 := inCtx_eval (X := X) (s := callEntryStateHOLFinite s callee) hs body
          rw [heq] at h1 h2
          simp only [callEntryStateHOLFinite] at h1
          exact ⟨by omega, h2⟩
        cases hres : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
        | mk r st =>
          cases r with
          | none =>
            intro _
            obtain ⟨h1, _⟩ := hb _ _ hres (by simp [Good])
            dsimp only; omega
          | some res =>
            cases res with
            | returned v =>
              intro _
              obtain ⟨h1, _⟩ := hb _ _ hres (by simp [Good])
              dsimp only; split <;> (dsimp only; omega)
            | exception eid v =>
              by_cases heid : eid = hid
              · subst heid
                intro hg
                obtain ⟨h1, h2⟩ := hb _ _ hres (by simp [Good])
                have hR : R values (callEntryStateHOLFinite s callee) (.exception eid v) st := by
                  have h := hspec values body callee rs hlook (callEntryStateHOLFinite s callee) hs rfl
                    (.exception eid v) (by rw [hres])
                  rwa [show (evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body).2 = st from
                    congrArg Prod.snd hres] at h
                have hQ := hex s hs hpP values hvals callee v st hR
                have hctx : InCtx (setVarHOLFinite hv v { st with locals := s.locals }) X := h2
                dsimp only at hg ⊢
                simp only [↓reduceIte] at hg ⊢
                revert hg
                split
                · split
                  · intro hg
                    have hhc := hh (setVarHOLFinite hv v { st with locals := s.locals }) hctx hQ hg
                    simp only [setVarHOLFinite] at hhc ⊢
                    omega
                  · intro _; dsimp only; omega
                · intro _; dsimp only; omega
              · intro hg
                obtain ⟨h1, _⟩ := hb _ _ hres (by simp [Good])
                dsimp only
                simp only [heid, ↓reduceIte, emptyLocalsHOLFinite]
                omega
            | _ =>
              intro hg
              obtain ⟨h1, _⟩ := hb _ _ hres (by simp_all [Good])
              dsimp only; (try simp only [emptyLocalsHOLFinite])
              omega

section costs
variable {C : Cfg} {H : Hooks σ} {tEV : Nat} {Ic : Gam → Mem → Nat → BitVec 64 → BitVec 64 → Prop}
  {gwcf gw : List MlS} {b : FinBs} (K : FinCosts σ X C H tEV Ic gwcf gw b)

include K

theorem noH {f : MlS} {args : List (ExpHOL 64)} {B : Nat} (hf : CalleeCost σ X f B) :
    Cost σ X (callD f args) (1 + B + 0) :=
  cost_call hf (fun _ _ _ _ h => by cases h)

/-- `state_restore(csnap)` under `G ∧ JrNZ`. -/
theorem srCall_costP (hH : HooksLawful C H) :
    Inv.CostP σ X (fun s => ∃ Γ, G C H Γ s ∧ JrNZ s)
      (callD (nm "state_restore") [lv (nm "csnap")]) (1 + b.sr + 0) := by
  refine Inv.costP_callD K.sr fun s _ ⟨Γ, hG, hJ⟩ vs hvs callee => ?_
  obtain ⟨v, vs', rfl, -, hvs'⟩ := evs_cons_inv hvs
  rw [evs_nil] at hvs'; cases hvs'
  have hG0 := hG
  obtain ⟨p, hp, -⟩ := hG0
  exact ⟨Γ, p, (G_locFree hH s _ _).mpr hG, (ptrsOf_congr rfl).trans hp,
    argsOK_any (sgA_any 1 [Hooks.gJn]) (by simp [sgA]), jrNZ_congr rfl hJ⟩

theorem finH_costP (hH : HooksLawful C H) :
    Inv.CostP σ X (fun s => ∃ Γ, G C H Γ s ∧ JrNZ s) finH (bH b) :=
  Inv.CostP.mono (Inv.costP_seq (R := fun _ => True) (srCall_costP K hH) (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_seq (noH K K.rf) (cost_seq (noH K K.fh)
      (cost_seq (cost_store _ _) (cost_store _ _)))))) (by simp only [bH]; omega)

theorem finErrR_cost : Cost σ X (.seq (callD (nm "incorporate_child_on_error") [lv (nm "child")])
    (.seq (.ite (.cmp .notEqual (lv (nm "new_account_charged")) (cw 0))
      (callD (nm "credit_state_gas_refund") [cw 183600]) .skip)
    (.seq (callD (nm "set_retdata") [lLoad "child" 120, lLoad "child" 128])
      (callD (nm "stack_push") [.rstruct [cw 0, cw 0, cw 0, cw 0]]))))
    (4 + b.ie + b.cr + b.sd + b.sp) :=
  Cost.mono (cost_seq (noH K K.ie) (cost_seq (cost_ite (noH K K.cr) cost_skip)
    (cost_seq (noH K K.sd) (noH K K.sp)))) (by omega)

/-- `incorporate_child_on_success(child)` under `PRbI`. -/
theorem iosCall_costP (hH : HooksLawful C H) {e : BitVec 64} :
    Inv.CostP σ X (PRbI C H tEV Ic e) (callD (nm "incorporate_child_on_success") [lv (nm "child")])
      (1 + b.ios + 0) := by
  refine Inv.costP_callD K.ios fun s _ hs vs hvs callee => ?_
  obtain ⟨⟨hc, -⟩, Γ, p, hG, hp, hpre⟩ := hs
  obtain ⟨v, vs', rfl, hv, hvs'⟩ := evs_cons_inv hvs
  rw [evs_nil] at hvs'
  cases hvs'
  rw [ev_lv, hc] at hv
  cases hv
  exact ⟨Γ, p, (G_locFree hH s _ _).mpr hG, (ptrsOf_congr rfl).trans hp,
    argsOK_any (sgA_any 1 gw) (by simp [sgA]), hpre⟩

theorem finOk2_costP (hH : HooksLawful C H) {e : BitVec 64} :
    Inv.CostP σ X (PRbI C H tEV Ic e) finOk2 (bOk2 b) :=
  Inv.CostP.mono (Inv.costP_seq (R := fun _ => True) (iosCall_costP K hH)
    (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_seq (noH K K.sd) (cost_decCall K.au (noH K K.sp)))))
    (by simp only [bOk2]; omega)

theorem finOk1_costP (hH : HooksLawful C H) {e : BitVec 64} :
    Inv.CostP σ X (PRbI C H tEV Ic e) finOk1 (bOk1 b) :=
  Inv.CostP.mono (Inv.costP_seq (R := fun _ => True) (iosCall_costP K hH)
    (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (cost_seq (noH K K.sd) (noH K K.sp))))
    (by simp only [bOk1]; omega)

theorem finCopy_cost : Cost σ X finCopy (bCopy b) :=
  Cost.mono (cost_decCall K.mn (cost_ite (noH K K.mc) cost_skip)) (by simp only [bCopy]; omega)

theorem finR_cost : Cost σ X finR (bR b) :=
  Cost.mono (cost_seq (noH K K.scr) (cost_seq (noH K K.fmr) (cost_seq (noH K K.pc)
    (cost_return _)))) (by simp only [bR]; omega)

/-- The failed child's branch: the rollback under `PRb`. -/
theorem finErr_costP (hH : HooksLawful C H) {e : BitVec 64} :
    Inv.CostP σ X (PRb C H tEV e) finErr (bErr b) := by
  have hrb : Inv.CostP σ X (PRb C H tEV e) (callD (nm "rollback_child_access") [lv (nm "child")])
      (1 + b.rb + 0) := by
    refine Inv.costP_callD K.rb fun s _ hs vs hvs callee => ?_
    obtain ⟨hc, Γ, hG, o, ho, hob, hot⟩ := hs
    obtain ⟨v, vs', rfl, hv, hvs'⟩ := evs_cons_inv hvs
    rw [evs_nil] at hvs'
    cases hvs'
    rw [ev_lv, hc] at hv
    cases hv
    have hG0 := hG
    obtain ⟨p, hp, -⟩ := hG0
    refine ⟨Γ, p, (G_locFree hH s _ _).mpr hG, (ptrsOf_congr rfl).trans hp,
      ⟨rfl, fun i pt v' hpt hv' => ?_⟩, trivial⟩
    rcases i with _ | i
    · simp only [sgRb, List.getElem?_cons_zero, Option.some.injEq] at hpt hv'
      subst hpt hv'
      exact ⟨e, rfl, o, ho, hob, hot⟩
    · simp [sgRb] at hpt
  unfold finErr
  exact Inv.CostP.mono (Inv.costP_seq (R := fun _ => True) hrb (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (finErrR_cost K))) (by simp only [bErr]; omega)

/-- **The parent's part** under `PRbI`. -/
theorem finB_costP (hH : HooksLawful C H) {e : BitVec 64} :
    Inv.CostP σ X (PRbI C H tEV Ic e) finB (bB b) := by
  have hE := finErr_costP K hH (e := e)
  have h2 : Inv.CostP σ X (PRbI C H tEV Ic e)
      (.ite (.cmp .notEqual (lLoad "child" 160) (cw 0)) finErr finOk2) (max (bErr b) (bOk2 b)) :=
    Inv.CostP.mono (Inv.costP_ite (Inv.CostP.pre hE fun t _ h => h.1.1)
      (Inv.CostP.pre (finOk2_costP K hH (e := e)) fun t _ h => h.1)) (by omega)
  have h1 : Inv.CostP σ X (PRbI C H tEV Ic e)
      (.seq (.ite (.cmp .notEqual (lLoad "child" 160) (cw 0)) finErr finOk1) finCopy)
      (max (bErr b) (bOk1 b) + bCopy b) :=
    Inv.CostP.mono (Inv.costP_seq (R := fun _ => True) (Inv.costP_ite (Inv.CostP.pre hE fun t _ h => h.1.1)
      (Inv.CostP.pre (finOk1_costP K hH (e := e)) fun t _ h => h.1)) (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (finCopy_cost K))) (by omega)
  unfold finB
  refine Inv.CostP.mono (Inv.costP_ite (Inv.costP_dec fun s _ hs v _ _ =>
    Inv.CostP.pre h2 fun t _ ht => ?_) (Inv.CostP.pre h1 fun t _ h => h.1)) (by simp only [bB]; omega)
  subst ht
  exact prbI_setVar hH hs.1 (by decide) v

end costs

section walk
variable {C : Cfg} {H : Hooks σ} {tEV tCK : Nat} {P : Gam → Mem → Ptrs → Frame → Prop}
  {R : Gam → Mem → Frame → Frame → Prop} {Ic : Gam → Mem → Nat → BitVec 64 → BitVec 64 → Prop} {W : FinGw}
  (Hy : FinHyps σ X C H tEV tCK P R Ic W)
  {b : FinBs} (K : FinCosts σ X C H tEV Ic W.cf W.ic b)

include Hy K

/-- **The kind-2 prefix** under `PA`: `create_finish` at its precondition (`CfOK` of the child's
`CK_MSG` from the child / parent extension, `FinHyps.cfX`). -/
theorem finA_costP {s0 : State σ} {e c e' c' : BitVec 64} {rest : List Frame} {L0 : Locs}
    (hLm : L0.lookup (nm "msg") = some (.val (.word (fld s0.memory c 40)))) :
    Inv.CostP σ X (PA C H tEV tCK P R s0 e c ((e', c') :: rest) L0) finA (bA b) := by
  have hF := fin_hF Hy
  have hH := hF.hooks
  have hcall : Inv.CostP σ X (PA C H tEV tCK P R s0 e c ((e', c') :: rest) L0)
      (.call (some (none, some (nmEvmErr, nm "err", finH))) (nm "create_finish")
        [lv (nm "msg"), lv (nm "child")]) (1 + b.cf + bH b) := by
    refine costP_call_handlerP K.cf (sumSpecO_rel Hy.cf) ?_ ?_ (finH_costP K hH)
    · intro s _ hpa vs hvs callee
      have hev0 : gword s nmEv = some e := pa_ev hpa
      obtain ⟨hfl, hJ, Γa, hG, hch, hΦ, hck, hx⟩ := hpa
      have hG0 := hG
      obtain ⟨p, hp, -⟩ := hG0
      obtain ⟨oe, hoe, hoeb, hoet⟩ := (hch.objs (e, c) (by simp)).1
      have hoeb' : oe.base = e := hoeb
      refine ⟨Γa, p, (G_locFree hH s _ _).mpr hG, (ptrsOf_congr rfl).trans hp,
        (argsA Hy (evs_two hvs)).1, ⟨⟨oe, hoe, hoet, by rw [hoeb']; exact hev0⟩, jrNZ_congr rfl hJ, ?_⟩⟩
      intro msg hmsg q hq
      obtain ⟨v1, vs1, rfl, hv1, -⟩ := evs_cons_inv hvs
      rw [ev_lv, hfl _ (by simp [finNames]), hLm] at hv1
      simp only [List.head?_cons, Option.some.injEq] at hmsg
      rw [← Option.some.inj hv1] at hmsg
      simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hmsg
      subst hmsg
      have hq' : ptrsOf s = some q := (ptrsOf_congr rfl).symm.trans hq
      have h40 : fld s.memory c 40 = fld s0.memory c 40 := hck 5 (by omega)
      have h1 : CfOK C Γa s.memory q (fld s.memory c 40) :=
        Hy.cfX Γa s.memory q (e, c) (e', c') (hx.1 q hq' (e, c) (by simp))
          (hx.2 (e, c) (e', c') ⟨[], rest, rfl⟩)
      rw [h40] at h1
      exact h1
    · intro s _ hpa vs hvs callee v st hR
      have hev0 : gword s nmEv = some e := pa_ev hpa
      obtain ⟨hfl, hJ, Γa, hG, hch, hΦ, hck, hx⟩ := hpa
      have hGe : G C H Γa (callEntryStateHOLFinite s callee) := (G_locFree hH s _ _).mpr hG
      have hG0 := hG
      obtain ⟨p, hp, -⟩ := hG0
      obtain ⟨oe, hoe, hoeb, hoet⟩ := (hch.objs (e, c) (by simp)).1
      have hoeb' : oe.base = e := hoeb
      have hcf : ∀ msg, vs.head? = some (.val (.word msg)) → ∀ q,
          ptrsOf (callEntryStateHOLFinite s callee) = some q →
          CfOK C Γa (callEntryStateHOLFinite s callee).memory q msg := by
        intro msg hmsg q hq
        obtain ⟨v1, vs1, rfl, hv1, -⟩ := evs_cons_inv hvs
        rw [ev_lv, hfl _ (by simp [finNames]), hLm] at hv1
        simp only [List.head?_cons, Option.some.injEq] at hmsg
        rw [← Option.some.inj hv1] at hmsg
        simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hmsg
        subst hmsg
        have hq' : ptrsOf s = some q := (ptrsOf_congr rfl).symm.trans hq
        have h40 : fld s.memory c 40 = fld s0.memory c 40 := hck 5 (by omega)
        have h1 : CfOK C Γa s.memory q (fld s.memory c 40) :=
          Hy.cfX Γa s.memory q (e, c) (e', c') (hx.1 q hq' (e, c) (by simp))
            (hx.2 (e, c) (e', c') ⟨[], rest, rfl⟩)
        rw [h40] at h1
        exact h1
      obtain ⟨Γ', p1, p2, hc, hfq, hgas⟩ := hR (by simp [Good]) (not_abortive_evm v) Γa hGe
        ⟨p, (ptrsOf_congr rfl).trans hp, (argsA Hy (evs_two hvs)).1⟩
        ⟨⟨oe, hoe, hoet, by rw [hoeb']; exact hev0⟩, jrNZ_congr rfl hJ, hcf⟩
      have hfp : p2.fp = p1.fp := hfq p1 p2 hc.1 hc.2.1
      have hpa' := pa_sumW Hy (fun k hk => hk) Hy.gwcfE Hy.jcf
        ⟨hfl, hJ, Γa, hG, hch, hΦ, hck, hx⟩ hG hch hΦ hck hx hc
        (fun a hpa h => h.elim (fun h => h.2) (fun h => absurd (inObj_of_prot hGe hpa) h))
        (argsA Hy (p := p) (evs_two hvs)).2 hfp (hgas e hev0) _ hfl
      obtain ⟨_, hJ', Γ', hG', -⟩ := hpa'
      exact ⟨Γ', (G_locFree hH _ _ _).mpr hG', jrNZ_locals hJ' _⟩
  unfold finA
  have hin : Inv.CostP σ X (PA C H tEV tCK P R s0 e c ((e', c') :: rest) L0)
      (.ite (.cmp .equal (lLoad "child" 160) (cw 0))
        (.dec (nm "err") .one (cw 0)
          (.call (some (none, some (nmEvmErr, nm "err", finH))) (nm "create_finish")
            [lv (nm "msg"), lv (nm "child")]))
        (callD (nm "state_restore") [lv (nm "csnap")])) (max (1 + b.cf + bH b) (1 + b.sr + 0)) :=
    Inv.costP_ite (Inv.costP_dec fun s' _ hs' v' _ _ => Inv.CostP.pre hcall (by
      intro t _ ht
      subst ht
      exact pa_locals hH hs'.1 _ fun y hy => lk_set_ne _ _ fun h => absurd (h ▸ hy) (by decide)))
      (Inv.CostP.pre (srCall_costP K hH) fun t _ h => by
        obtain ⟨_, hJ, Γa, hG, -⟩ := h.1; exact ⟨Γa, hG, hJ⟩)
  refine Inv.CostP.mono (Inv.costP_ite (Inv.costP_dec fun s _ hs v _ _ => ?_)
    (Inv.costP_of_cost cost_skip)) (show max (max (1 + b.cf + bH b) (1 + b.sr + 0)) 0 ≤ bA b by
      simp only [bA]; omega)
  refine Inv.CostP.pre hin (fun t _ ht => ?_)
  subst ht
  exact pa_locals hH hs.1 _ fun y hy => lk_set_ne _ _ fun h => absurd (h ▸ hy) (by decide)

/-- **The tail of `finish_child`**: its cost from `PA`. -/
theorem finTail_costP {s0 : State σ} {e c e' c' : BitVec 64} {rest : List Frame} {L0 : Locs}
    (hLc : L0.lookup (nm "child") = some (.val (.word e)))
    (hLp : L0.lookup (nm "parent") = some (.val (.word (fld s0.memory c 0))))
    (hLr : L0.lookup (nm "rec") = some (.val (.word c)))
    (hLmsg : L0.lookup (nm "msg") = some (.val (.word (fld s0.memory c 40)))) :
    Inv.CostP σ X (PA C H tEV tCK P R s0 e c ((e', c') :: rest) L0) finTail (finBnd b) := by
  have hF := fin_hF Hy
  have hH := hF.hooks
  have hD := Hy.drv
  have hA : Hoare σ X (PA C H tEV tCK P R s0 e c ((e', c') :: rest) L0) finA
      (fun r t => r = none → PA C H tEV tCK P R s0 e c ((e', c') :: rest) L0 t) :=
    hoare_of_hoareG (hoareG_conseq (finA_hoare Hy hLmsg) (fun _ _ h => h)
      (fun r t _ _ h hr => h.elim (fun h => h.2) (fun h => absurd hr h.1)))
  unfold finTail
  refine Inv.CostP.mono (Inv.costP_seq (finA_costP Hy K hLmsg) hA ?_)
    (show bA b + (bB b + bR b) ≤ finBnd b by simp only [finBnd]; omega)
  intro u hu hpa
  obtain ⟨hfl, hJ, Γa, hG, hch, -, hck, hx⟩ := hpa
  have hck0 := hck 0 (by omega)
  simp only [show (8 * 0 : Nat) = 0 from rfl] at hck0
  have hic : fld u.memory c 0 = e' ∧ fld u.memory c 8 = c' := by
    obtain ⟨e1, c1, rest1, hfs1, -, -, hic⟩ := hch.chain
    simp only [List.cons.injEq, Prod.mk.injEq] at hfs1
    obtain ⟨⟨rfl, rfl⟩, rfl⟩ := hfs1
    cases hic with
    | step _ hp _ =>
        simp only [List.head?_cons, Option.some.injEq, Prod.mk.injEq] at hp
        exact ⟨hp.1.symm, hp.2.symm⟩
  have hpv : ev u (lv (nm "parent")) = some (.val (.word e')) := by
    rw [ev_lv, hfl _ (by simp [finNames]), hLp, ← hck0, hic.1]
  let u1 := setGlobalHOLFinite nmEv (.val (.word e')) u
  have hrv : ∀ v, ev u1 (lLoad "rec" 8) = some v → v = .val (.word c') := by
    intro v hv
    have hl : u1.locals.lookup (nm "rec") = some (.val (.word c)) := by
      show u.locals.lookup _ = _; rw [hfl _ (by simp [finNames]), hLr]
    rw [ev_lLoad_eq hl hv]
    show ValueHOL.val (.word (fld u.memory c 8)) = _
    rw [hic.2]
  let u2 := setGlobalHOLFinite nmCC (.val (.word c')) u1
  have hge : u2.globals.lookup nmEv = some (.val (.word e')) := by
    show ((u.globals.update (nmEv, _)).update (nmCC, _)).lookup nmEv = _
    rw [lookup_update_ne _ _ (by decide), lookup_update_self]
  have hgc : u2.globals.lookup nmCC = some (.val (.word c')) := by
    show ((u.globals.update (nmEv, _)).update (nmCC, _)).lookup nmCC = _
    rw [lookup_update_self]
  have hgo : ∀ g, g ≠ nmEv → g ≠ nmCC → u2.globals.lookup g = u.globals.lookup g := by
    intro g h1 h2
    show ((u.globals.update (nmEv, _)).update (nmCC, _)).lookup g = _
    rw [lookup_update_ne _ _ (Ne.symm h2), lookup_update_ne _ _ (Ne.symm h1)]
  obtain ⟨hB, -⟩ := finB_switch hD hG hch (t := u2) rfl rfl rfl hge hgc hgo hJ hx
  have hprb0 : PRb C H tEV e u2 := by
    refine ⟨?_, Γa, hB.G, (hB.objs (e, c) (by simp)).1⟩
    show u.locals.lookup _ = _
    rw [hfl _ (by simp [finNames]), hLc]
  have hprb : PRbI C H tEV Ic e u2 := by
    refine ⟨hprb0, ?_⟩
    obtain ⟨o, ho, hob, hot⟩ := (hB.objs (e', c') (by simp)).1
    have hnd := hB.nodupE
    simp only [List.map_cons, List.nodup_cons, List.mem_cons, not_or] at hnd
    obtain ⟨p, hp, -⟩ := hB.G
    have hIc := Hy.icX Γa u2.memory p (e, c) (e', c') (hB.x.1 p hp (e', c') (by simp))
      (hB.x.1 p hp (e, c) (by simp)) (hB.x.2 (e, c) (e', c') ⟨[], rest, rfl⟩)
    have hob' : o.base = e' := hob
    refine ⟨Γa, p, hB.G, hp, o, e, ⟨ho, hot, by rw [hob]; exact hB.ev⟩, rfl,
      (hB.objs (e, c) (by simp)).1, by rw [hob]; exact hnd.1.1, fun p' hp' => ?_⟩
    have hpp : p' = p := Option.some.inj (hp'.symm.trans hp)
    rw [hpp, hob']
    exact hIc
  -- the exact states of the switch
  suffices H0 : Inv.CostP σ X (fun w => w = u) (.seq (.assign .global nmEv (lv (nm "parent")))
      (.seq (.assign .global nmCC (lLoad "rec" 8)) (.seq finB finR))) (bB b + bR b) from H0 u hu rfl
  have h1 : Hoare σ X (fun w => w = u) (.assign .global nmEv (lv (nm "parent")))
      (fun r w => r = none → w = u1) := by
    refine hoare_of_hoareG (hoareG_assignK fun w _ hw v hv _ => ?_)
    subst hw
    rw [hpv] at hv; cases hv
    exact fun _ => rfl
  have h2 : Hoare σ X (fun w => w = u1) (.assign .global nmCC (lLoad "rec" 8))
      (fun r w => r = none → w = u2) := by
    refine hoare_of_hoareG (hoareG_assignK fun w _ hw v hv _ => ?_)
    subst hw
    rw [hrv v hv]
    exact fun _ => rfl
  refine Inv.CostP.mono (Inv.costP_seq (Inv.costP_of_cost (cost_assign _ _ _)) h1
    (Inv.costP_seq (Inv.costP_of_cost (cost_assign _ _ _)) h2
      (Inv.costP_seq (R := fun _ => True) (Inv.CostP.pre (finB_costP K hH (e := e)) fun w _ hw => hw ▸ hprb)
        (fun _ _ _ _ _ => trivial) (Inv.costP_of_cost (finR_cost K))))) (by omega)

/-- **`finish_child`'s bundle entry `finCost`.** -/
theorem fin_condCost (M : Nat) :
    CondCost σ X C H (nm "finish_child") (sg0 []) (PreFinX C tEV tCK P R M) (finBnd b) := by
  have hF := fin_hF Hy
  have hH := hF.hooks
  intro vs body callee rs hl
  rw [Hy.code] at hl
  obtain ⟨rfl, -, rfl⟩ := lookupCode_zero code_fin hl
  rintro s0 hs0 ⟨_, Γ, p, hG, -, -, ⟨⟨fs, hch, hx⟩, -, hk⟩, hJ0⟩ hg
  obtain ⟨e, c, rest0, rfl, hev, hcc, hic⟩ := hch.chain
  obtain ⟨c1, hc1, hk1⟩ := hk
  rw [hcc, Option.some.injEq] at hc1
  subst hc1
  obtain ⟨e', c', rest, rfl⟩ : ∃ e' c' rest, rest0 = (e', c') :: rest := by
    cases hic with
    | base h0 => exact absurd h0.1 hk1
    | step _ hp _ =>
        cases rest0 with
        | nil => simp at hp
        | cons f rest => exact ⟨f.1, f.2, rest, rfl⟩
  have hgv : ∀ (lw : List (MlS × BitVec 64)) (g : MlS) (w : BitVec 64), gword s0 g = some w →
      ∀ u, DL s0 lw u → ∀ v, ev u (gv g) = some v → v = .val (.word w) := by
    intro lw g w hw u ⟨⟨l, hu⟩, _⟩ v hv
    subst hu
    have : s0.globals.lookup g = some v := hv
    rw [gword_some hw] at this
    exact (Option.some.inj this).symm
  have H0 : Inv.CostP σ X (DL s0 []) finBody (finBnd b) := by
    refine dl_costDec (by simp only [List.map_nil]; decide) (hgv _ _ _ hcc) ?_
    refine dl_costDec (by simp only [List.map_cons, List.map_nil]; decide) (hgv _ _ _ hev) ?_
    refine dl_costDec (by simp only [List.map_cons, List.map_nil]; decide) (dl_lload rfl 0) ?_
    refine dl_costDec (by simp only [List.map_cons, List.map_nil]; decide) (dl_lload rfl 16) ?_
    refine dl_costDec (by simp only [List.map_cons, List.map_nil]; decide) (dl_lload rfl 40) ?_
    refine dl_costDec (by simp only [List.map_cons, List.map_nil]; decide) (dl_lload rfl 64) ?_
    refine dl_costDec (by simp only [List.map_cons, List.map_nil]; decide) (dl_lload rfl 48) ?_
    refine dl_costDec (by simp only [List.map_cons, List.map_nil]; decide) (dl_lload rfl 56) ?_
    refine dl_costDec (by simp only [List.map_cons, List.map_nil]; decide) (dl_lload rfl 72) ?_
    refine dl_costDec (by simp only [List.map_cons, List.map_nil]; decide) (dl_lload rfl 80) ?_
    refine dl_costDec (by simp only [List.map_cons, List.map_nil]; decide) (dl_lload rfl 88) ?_
    rintro u hu ⟨⟨l, rfl⟩, hlw⟩ hg'
    have hlk : ∀ x w, (x, w) ∈ [(nm "contract_address", fld s0.memory c 88),
        (nm "out_size", fld s0.memory c 80), (nm "out_start", fld s0.memory c 72),
        (nm "child_mem_mark", fld s0.memory c 56), (nm "child_mark", fld s0.memory c 48),
        (nm "new_account_charged", fld s0.memory c 64), (nm "msg", fld s0.memory c 40),
        (nm "kind", fld s0.memory c 16), (nm "parent", fld s0.memory c 0), (nm "child", e),
        (nm "rec", c)] → l.lookup x = some (.val (.word w)) := fun x w h => hlw (x, w) h
    have hpa : PA C H tEV tCK P R s0 e c ((e', c') :: rest) l { s0 with locals := l } :=
      ⟨fun x _ => rfl, jrNZ_locals hJ0 l, Γ, (G_locFree hH s0 l s0.clock).mpr hG,
        chainL_congr (s := s0) (s' := { s0 with locals := l }) rfl rfl hch,
        by have : Phi { s0 with locals := l } = Phi s0 := phi_locFree s0 _ _
           rw [this], fun j _ => rfl,
        chainE_congr (s := s0) (s' := { s0 with locals := l }) rfl rfl hx⟩
    exact finTail_costP Hy K (hlk _ _ (by simp)) (hlk _ _ (by simp)) (hlk _ _ (by simp))
      (hlk _ _ (by simp)) _ hu hpa hg'
  exact H0 s0 hs0 ⟨⟨s0.locals, rfl⟩, fun _ h => by simp at h⟩ hg

end walk

end InitECandidate.Solver.MemSafe.Frames
