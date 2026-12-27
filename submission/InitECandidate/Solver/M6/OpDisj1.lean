import InitECandidate.Solver.Stage4.OpStorGas
import InitECandidate.Solver.MemSafe.Ops7.Create
import InitECandidate.Solver.MemSafe.Ops7.Create2
import InitECandidate.Solver.MemSafe.Stor3.SdCost
import InitECandidate.Solver.MemSafe.Frames.GasSum
import InitECandidate.Solver.MemSafe.Cca.All
import InitECandidate.Solver.Walk.HFind23

/-!
# M6: Ghost-`Φ` subtraction and `CheapOrDrop98` for `op_create`, `op_create2`, `op_selfdestruct`

1. **`ghostSub`**: given a `G` + `ChainL` state `u0` with `a ≤ fld u0.memory e 64` (e.g. `a = 97#64`),
   constructs a ghost state `u0' = { u0 with memory := upd u0.memory (e + 64) (fld u0.memory e 64 - a) }`
   satisfying `ChainOf u0' fs`, `act u0' = act u0`, `Phi u0' + a.toNat = Phi u0`, and
   `∀ t, BKeep guestC Γ0 u0 t → BKeep guestC Γ0 u0' t`.
2. **`CheapOrDrop98`**: combinators (`cd98_seq`, `cd98_dec`, `cd98_decCall`, `cd98_of_ops7_qcall`)
   matching `Stage4.OpAmortHpCost`.
3. **`op_create_disj`**, **`op_create2_disj`**, and **`op_selfdestruct_disj`** at `B_pre = 300B < 351.1B`!
-/

set_option autoImplicit false
set_option maxRecDepth 400000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.M6
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames
open InitECandidate.Solver.Stage4

variable {σ : Type}

/-! ## 1. `CheapOrDrop98` combinators -/

/-- Either a normal/`EvmErr` exit stays within cheap prefix budget `B`, OR `Φ` drops by `≥ 98`
(modulo `+ act t` on `EvmErr`, matching `Stage4.OpAmortHpCost`). -/
def CheapOrDrop98 (B : Nat) (s0 : State σ) (ro : Option (PanSemResultExact 64)) (t : State σ) : Prop :=
  (∀ v, ro = some (.returned v) → s0.clock ≤ t.clock + B ∨ Phi t + 98 ≤ Phi s0) ∧
  (∀ v, ro = some (.exception nmEvmErr v) → s0.clock ≤ t.clock + B ∨ Phi t + 98 ≤ Phi s0 + act t)

theorem cheapOrDrop98_of_cheapOrDrop {B : Nat} {s0 t : State σ} {ro : Option (PanSemResultExact 64)}
    (h : CheapOrDrop B s0 ro t) : CheapOrDrop98 B s0 ro t := by
  refine ⟨fun v hv => ?_, fun v hv => ?_⟩
  · rcases h (.returned v) hv (not_abortive_ret v) with hc | hd
    · exact Or.inl hc
    · exact Or.inr (by omega)
  · rcases h (.exception nmEvmErr v) hv (not_abortive_evm v) with hc | hd
    · exact Or.inl hc
    · exact Or.inr (by omega)

theorem cd98_dec {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {k : ProgHOL 64}
    {s0 u0 : State σ} {B : Nat}
    (hk : ∀ v, ev u0 e = some v → shapeEqHOL sh (shapeOfHOLExact v) = true →
      Good (evaluateHOLFiniteState (setVarHOLFinite x v u0) k).1 →
      CheapOrDrop98 B s0 (evaluateHOLFiniteState (setVarHOLFinite x v u0) k).1
        (evaluateHOLFiniteState (setVarHOLFinite x v u0) k).2) :
    Good (evaluateHOLFiniteState u0 (.dec x sh e k)).1 →
      CheapOrDrop98 B s0 (evaluateHOLFiniteState u0 (.dec x sh e k)).1
        (evaluateHOLFiniteState u0 (.dec x sh e k)).2 := by
  intro hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def u0 (.dec x sh e k)]
  dsimp only
  split
  · intro hg'; exact absurd rfl hg'.2
  · rename_i v hv
    split
    · rename_i hsh
      intro hg'
      have h1 := hk v hv hsh hg'
      cases hres : evaluateHOLFiniteState (setVarHOLFinite x v u0) k with
      | mk r st =>
        rw [hres] at h1; dsimp only at h1 ⊢
        have hph : Phi { st with locals := st.locals.resVarEq (x, u0.locals.lookup x) } = Phi st := phi_locFree st _ _
        have hac : act { st with locals := st.locals.resVarEq (x, u0.locals.lookup x) } = act st := act_locFree st _ _
        exact ⟨fun w hw => by rw [hph]; exact h1.1 w hw,
          fun w hw => by rw [hph, hac]; exact h1.2 w hw⟩
    · intro hg'; exact absurd rfl hg'.2

theorem cd98_seq {a b : ProgHOL 64} {s0 u0 : State σ} {c_used Ba B : Nat}
    {R : State σ → Prop}
    (ha_c : Inv.CostP σ guestCtx (fun u => u = u0) a Ba)
    (ha_h : HoareG σ guestCtx (fun u => u = u0) a (fun ro t => ro = none → R t))
    (hclk : s0.clock ≤ u0.clock + c_used) (hle : c_used + Ba ≤ B)
    (hb : ∀ u, InCtx u guestCtx → R u → s0.clock ≤ u.clock + (c_used + Ba) →
      Good (evaluateHOLFiniteState u b).1 →
      CheapOrDrop98 B s0 (evaluateHOLFiniteState u b).1 (evaluateHOLFiniteState u b).2) :
    InCtx u0 guestCtx → Good (evaluateHOLFiniteState u0 (.seq a b)).1 →
      CheapOrDrop98 B s0 (evaluateHOLFiniteState u0 (.seq a b)).1
        (evaluateHOLFiniteState u0 (.seq a b)).2 := by
  intro hu0 hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def u0 (.seq a b)]
  dsimp only
  cases h1 : evaluateHOLFiniteState u0 a with
  | mk r1 t1 =>
    dsimp only
    cases r1 with
    | none =>
      intro hg'
      have hg1 : Good (evaluateHOLFiniteState u0 a).1 := by rw [h1]; simp [Good]
      have hc1 := ha_c u0 hu0 rfl hg1
      rw [h1] at hc1; dsimp only at hc1
      have hR1 := ha_h u0 hu0 rfl hg1
      rw [h1] at hR1; dsimp only at hR1
      have ht1 : InCtx t1 guestCtx := by have := inCtx_eval hu0 a; rw [h1] at this; exact this
      exact hb t1 ht1 (hR1 rfl) (by omega) hg'
    | some rv =>
      intro hg'
      have hg1 : Good (evaluateHOLFiniteState u0 a).1 := by rw [h1]; exact hg'
      have hc1 := ha_c u0 hu0 rfl hg1
      rw [h1] at hc1; dsimp only at hc1
      exact ⟨fun _ _ => Or.inl (by change s0.clock ≤ t1.clock + B; omega),
        fun _ _ => Or.inl (by change s0.clock ≤ t1.clock + B; omega)⟩

theorem cd98_decCall {x : MlS} {sh : ShapeHOL} {f : MlS} {args : List (ExpHOL 64)}
    {k : ProgHOL 64} {s0 u0 : State σ} {c_used Bf B : Nat}
    {R : ValueHOL 64 → State σ → Prop}
    (hf_c : CalleeCost σ guestCtx f Bf)
    (hf_h : ∀ vs body callee rs v st,
      lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) →
      evs u0 args = some vs → u0.clock ≠ 0 →
      evaluateHOLFiniteState (callEntryStateHOLFinite u0 callee) body = (some (.returned v), st) →
      shapeEqHOL (shapeOfHOLExact v) sh = true → shapeEqHOL (shapeOfHOLExact v) rs = true →
      R v (setVarHOLFinite x v { st with locals := u0.locals }))
    (hclk : s0.clock ≤ u0.clock + c_used) (hle : c_used + (1 + Bf) ≤ B)
    (hk : ∀ v u, InCtx u guestCtx → R v u → s0.clock ≤ u.clock + (c_used + (1 + Bf)) →
      Good (evaluateHOLFiniteState u k).1 →
      CheapOrDrop98 B s0 (evaluateHOLFiniteState u k).1 (evaluateHOLFiniteState u k).2) :
    InCtx u0 guestCtx → Good (evaluateHOLFiniteState u0 (.decCall x sh f args k)).1 →
      CheapOrDrop98 B s0 (evaluateHOLFiniteState u0 (.decCall x sh f args k)).1
        (evaluateHOLFiniteState u0 (.decCall x sh f args k)).2 := by
  intro hu0 hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def u0 (.decCall x sh f args k)]
  dsimp only
  split
  · intro hg'; exact absurd rfl hg'.2
  · rename_i vs hvs
    rw [hu0.1]
    split
    · intro hg'; exact absurd rfl hg'.2
    · rename_i body callee rs hlook
      split
      · intro hg'; exact absurd rfl hg'.1
      · rename_i hclk0
        have heCtx : InCtx (callEntryStateHOLFinite u0 callee) guestCtx := hu0
        have hceClk : (callEntryStateHOLFinite u0 callee).clock + 1 = u0.clock := by
          simp [callEntryStateHOLFinite]; omega
        cases hres : evaluateHOLFiniteState (callEntryStateHOLFinite u0 callee) body with
        | mk r st =>
          try dsimp only
          cases r with
          | none => intro hg'; exact absurd rfl hg'.2
          | some rv =>
            cases rv with
            | returned v =>
              dsimp only
              split
              · rename_i hsh
                intro hg'
                have ⟨hsh1, hsh2⟩ := (Bool.and_eq_true _ _).mp hsh
                have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite u0 callee) body).1 := by
                  rw [hres]; simp [Good]
                have hcB := (hf_c vs body callee rs hlook (callEntryStateHOLFinite u0 callee) heCtx hGoodB).1
                rw [hres] at hcB; dsimp only at hcB
                set u1 := setVarHOLFinite x v { st with locals := u0.locals }
                have hu1Ctx : InCtx u1 guestCtx := by
                  have := inCtx_eval heCtx body; rw [hres] at this; exact this
                have hR := hf_h vs body callee rs v st hlook hvs hclk0 hres hsh1 hsh2
                have h1 := hk v u1 hu1Ctx hR (by change s0.clock ≤ st.clock + _; omega) hg'
                cases hresk : evaluateHOLFiniteState u1 k with
                | mk rk stk =>
                  rw [hresk] at h1; dsimp only at h1 ⊢
                  have hph : Phi { stk with locals := stk.locals.resVarEq (x, u0.locals.lookup x) } = Phi stk := phi_locFree stk _ _
                  have hac : act { stk with locals := stk.locals.resVarEq (x, u0.locals.lookup x) } = act stk := act_locFree stk _ _
                  exact ⟨fun w hw => by rw [hph]; exact h1.1 w hw,
                    fun w hw => by rw [hph, hac]; exact h1.2 w hw⟩
              · intro hg'; exact absurd rfl hg'.2
            | exception eid v =>
              dsimp only
              intro hg'
              have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite u0 callee) body).1 := by
                rw [hres]; exact hg'
              have hcB := (hf_c vs body callee rs hlook (callEntryStateHOLFinite u0 callee) heCtx hGoodB).1
              rw [hres] at hcB; dsimp only at hcB
              exact ⟨(fun _ h => by cases h), (fun _ _ => Or.inl (by change s0.clock ≤ st.clock + B; omega))⟩
            | finalFfi _ =>
              dsimp only; intro _; exact ⟨(fun _ h => by cases h), (fun _ h => by cases h)⟩
            | timeOut => dsimp only; intro hg'; exact absurd rfl hg'.1
            | error | «break» | «continue» => dsimp only; intro hg'; exact absurd rfl hg'.2

theorem cd98_decCallP {x : MlS} {sh : ShapeHOL} {f : MlS} {args : List (ExpHOL 64)}
    {k : ProgHOL 64} {s0 u0 : State σ} {c_used Bf B : Nat}
    {PreC : List (ValueHOL 64) → State σ → Prop}
    {R : ValueHOL 64 → State σ → Prop}
    (hf_c : Inv.CalleeCostP σ guestCtx f PreC Bf)
    (hpreC : ∀ vs callee, evs u0 args = some vs → PreC vs (callEntryStateHOLFinite u0 callee))
    (hf_h : ∀ vs body callee rs v st,
      lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs) →
      evs u0 args = some vs → u0.clock ≠ 0 →
      evaluateHOLFiniteState (callEntryStateHOLFinite u0 callee) body = (some (.returned v), st) →
      shapeEqHOL (shapeOfHOLExact v) sh = true → shapeEqHOL (shapeOfHOLExact v) rs = true →
      R v (setVarHOLFinite x v { st with locals := u0.locals }))
    (hclk : s0.clock ≤ u0.clock + c_used) (hle : c_used + (1 + Bf) ≤ B)
    (hk : ∀ v u, InCtx u guestCtx → R v u → s0.clock ≤ u.clock + (c_used + (1 + Bf)) →
      Good (evaluateHOLFiniteState u k).1 →
      CheapOrDrop98 B s0 (evaluateHOLFiniteState u k).1 (evaluateHOLFiniteState u k).2) :
    InCtx u0 guestCtx → Good (evaluateHOLFiniteState u0 (.decCall x sh f args k)).1 →
      CheapOrDrop98 B s0 (evaluateHOLFiniteState u0 (.decCall x sh f args k)).1
        (evaluateHOLFiniteState u0 (.decCall x sh f args k)).2 := by
  intro hu0 hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def u0 (.decCall x sh f args k)]
  dsimp only
  split
  · intro hg'; exact absurd rfl hg'.2
  · rename_i vs hvs
    rw [hu0.1]
    split
    · intro hg'; exact absurd rfl hg'.2
    · rename_i body callee rs hlook
      split
      · intro hg'; exact absurd rfl hg'.1
      · rename_i hclk0
        have heCtx : InCtx (callEntryStateHOLFinite u0 callee) guestCtx := hu0
        have hceClk : (callEntryStateHOLFinite u0 callee).clock + 1 = u0.clock := by
          simp [callEntryStateHOLFinite]; omega
        have hpc : PreC vs (callEntryStateHOLFinite u0 callee) := hpreC vs callee hvs
        cases hres : evaluateHOLFiniteState (callEntryStateHOLFinite u0 callee) body with
        | mk r st =>
          try dsimp only
          cases r with
          | none => intro hg'; exact absurd rfl hg'.2
          | some rv =>
            cases rv with
            | returned v =>
              dsimp only
              split
              · rename_i hsh
                intro hg'
                have ⟨hsh1, hsh2⟩ := (Bool.and_eq_true _ _).mp hsh
                have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite u0 callee) body).1 := by
                  rw [hres]; simp [Good]
                have hcB := hf_c vs body callee rs hlook (callEntryStateHOLFinite u0 callee) heCtx ⟨rfl, hpc⟩ hGoodB
                rw [hres] at hcB; dsimp only at hcB
                set u1 := setVarHOLFinite x v { st with locals := u0.locals }
                have hu1Ctx : InCtx u1 guestCtx := by
                  have := inCtx_eval heCtx body; rw [hres] at this; exact this
                have hR := hf_h vs body callee rs v st hlook hvs hclk0 hres hsh1 hsh2
                have h1 := hk v u1 hu1Ctx hR (by change s0.clock ≤ st.clock + _; omega) hg'
                cases hresk : evaluateHOLFiniteState u1 k with
                | mk rk stk =>
                  rw [hresk] at h1; dsimp only at h1 ⊢
                  have hph : Phi { stk with locals := stk.locals.resVarEq (x, u0.locals.lookup x) } = Phi stk := phi_locFree stk _ _
                  have hac : act { stk with locals := stk.locals.resVarEq (x, u0.locals.lookup x) } = act stk := act_locFree stk _ _
                  exact ⟨fun w hw => by rw [hph]; exact h1.1 w hw,
                    fun w hw => by rw [hph, hac]; exact h1.2 w hw⟩
              · intro hg'; exact absurd rfl hg'.2
            | exception eid v =>
              dsimp only
              intro hg'
              have hGoodB : Good (evaluateHOLFiniteState (callEntryStateHOLFinite u0 callee) body).1 := by
                rw [hres]; exact hg'
              have hcB := hf_c vs body callee rs hlook (callEntryStateHOLFinite u0 callee) heCtx ⟨rfl, hpc⟩ hGoodB
              rw [hres] at hcB; dsimp only at hcB
              exact ⟨(fun _ h => by cases h), (fun _ _ => Or.inl (by change s0.clock ≤ st.clock + B; omega))⟩
            | finalFfi _ =>
              dsimp only; intro _; exact ⟨(fun _ h => by cases h), (fun _ h => by cases h)⟩
            | timeOut => dsimp only; intro hg'; exact absurd rfl hg'.1
            | error | «break» | «continue» => dsimp only; intro hg'; exact absurd rfl hg'.2

theorem any1_reqOK_gk {gw : List MlS} {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs}
    {fs : List Frame} {d : Nat} {u : State σ}
    (hu : GK (Hooks.guestHooksR (σ := σ)) gw Γ0 s0 p0 fs d u)
    {vs : List (ValueHOL 64)} {args : List (ExpHOL 64)} (hlen : args.length = 1)
    (hvs : evs u args = some vs) (cal : Locs) :
    ∃ Γ p, G guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite u cal) ∧
      ptrsOf (callEntryStateHOLFinite u cal) = some p ∧
      ArgsOK guestC Γ p M6.GetAcctG.any1Sig.params vs ∧
      ReqOK [] (callEntryStateHOLFinite u cal) Γ := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  obtain ⟨⟨-, Γ1, p1, hrun, -, -⟩, -, -⟩ := hu
  exact ⟨Γ1, p1, (G_locFree hH u _ _).mpr hrun.2.2.2.2.2.1, (ptrsOf_congr rfl).trans hrun.2.1,
    argsOK_any (by simp [M6.GetAcctG.any1Sig]) (by rw [evs_len hvs, hlen]; rfl),
    fun _ hc => by cases hc⟩

/-! ## 2. Ghost-`Φ` subtraction (`ghostSub`) & `act` preservation -/

/-- Subtract `a` from `EV_GAS_LEFT` (`e + 64`) in `u0` as a ghost state `u0'`, preserving
`ChainOf u0' fs`, `act u0' = act u0`, `BKeep`, and dropping `Phi` by exactly `a.toNat`. -/
theorem ghostSub {Γ0 : Gam} {u0 : State σ} {fs : List Frame} {e c : BitVec 64} {rest : List Frame}
    (hG0 : G guestC (Hooks.guestHooksR (σ := σ)) Γ0 u0)
    (hch0 : ChainL guestC tEV tCK Γ0 u0 fs) (hfs : fs = (e, c) :: rest)
    {a : BitVec 64} (hle : a ≤ fld u0.memory e 64) :
    let u0' : State σ := { u0 with memory := Frames.upd u0.memory (e + BitVec.ofNat 64 64) (fld u0.memory e 64 - a) }
    ChainOf u0' fs ∧ act u0' = act u0 ∧ Phi u0' + a.toNat = Phi u0 ∧
    (∀ t : State σ, BKeep guestC Γ0 u0 t → BKeep guestC Γ0 u0' t) := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  obtain ⟨p, e', c', rest', oe, oc, hps, hord, hL, hfs', he', hc', hoe, hoeb, hoet,
    hoc, hocb, hoct, hse, hsc, hne⟩ := top_objs hF hG0 hch0
  rw [hfs] at hfs'; cases hfs'
  subst hoeb hocb
  set u0' : State σ :=
    { u0 with memory := Frames.upd u0.memory (oe.base + BitVec.ofNat 64 64) (fld u0.memory oe.base 64 - a) }
  have hmod : MemSafe.ModifiesOnly (TopCells oe.base oc.base) u0.memory u0'.memory :=
    Frames.modifiesOnly_upd (Frames.modifiesOnly_refl _ _) (Or.inl ⟨8, by simp [evDriverSlots], rfl⟩) _
  obtain ⟨p', hrun, hch', hrest⟩ := top_write (gw := []) hF hG0 hch0 hfs hmod rfl rfl rfl
  have hx : oc.base + BitVec.ofNat 64 32 ≠ oe.base + BitVec.ofNat 64 64 :=
    cell_ne hord hL hoc hoe (by omega) (by omega) (Or.inl hne.symm)
  have h64 : fld u0'.memory oe.base 64 = fld u0.memory oe.base 64 - a := by
    show MemSafe.rd (Frames.upd u0.memory (oe.base + 64#64) (fld u0.memory oe.base 64 - a)) (oe.base + 64#64) = _
    rw [Frames.rd_upd, if_pos rfl]
  have h192 : fld u0'.memory oe.base 192 = fld u0.memory oe.base 192 := by
    show MemSafe.rd (Frames.upd u0.memory (oe.base + 64#64) _) (oe.base + 192#64) = _
    rw [Frames.rd_upd, if_neg (by simp)]; rfl
  have h104 : fld u0'.memory oe.base 104 = fld u0.memory oe.base 104 := by
    show MemSafe.rd (Frames.upd u0.memory (oe.base + 64#64) _) (oe.base + 104#64) = _
    rw [Frames.rd_upd, if_neg (by simp)]; rfl
  have h32 : fld u0'.memory oc.base 32 = fld u0.memory oc.base 32 := by
    show MemSafe.rd (Frames.upd u0.memory (oe.base + 64#64) _) (oc.base + 32#64) = _
    rw [Frames.rd_upd, if_neg hx]; rfl
  have hbk0 : BKeep guestC Γ0 u0 u0' := bkeep_of_topCells hF hord hL hoe hoet hoc hoct hse hsc hmod
  refine ⟨hch'.chain, act_keep he' hc' rfl h32 h104, ?_, ?_⟩
  · rw [phi_eq hch'.chain, phi_eq hch0.chain, hfs, wsum_cons, wsum_cons, hrest, wt_eq, wt_eq,
      h64, h192, h104, h32, BitVec.toNat_sub_of_le hle]
    have hle' := hle; rw [BitVec.le_def] at hle'; omega
  · intro t ⟨h1, h2, h3⟩
    exact ⟨fun o ho ht k hk hp => (h1 o ho ht k hk hp).trans (hbk0.1 o ho ht k hk hp).symm,
      fun o ho ht k h24 hk hp => (h2 o ho ht k h24 hk hp).trans (hbk0.2.1 o ho ht k h24 hk hp).symm,
      fun o ho ht k hk hp => (h3 o ho ht k hk hp).trans (hbk0.2.2 o ho ht k hk hp).symm⟩

/-- Lift `Ops7.KCall Γ0 u0 p0 fs Bs d st` to ghost state `u0'` with `d' = d - 97`. -/
theorem ops7_kcall_ghostSub {Γ0 : Gam} {u0 st : State σ} {p0 : Ptrs} {fs : List Frame}
    {e c : BitVec 64} {rest : List Frame} {Bs : List (BitVec 64)} {d : Nat}
    (hG0 : G guestC (Hooks.guestHooksR (σ := σ)) Γ0 u0)
    (hch0 : ChainL guestC tEV tCK Γ0 u0 fs) (hfs : fs = (e, c) :: rest)
    (hle : BitVec.ofNat 64 97 ≤ fld u0.memory e 64)
    (hK : Ops7.KCall Γ0 u0 p0 fs Bs d st) (hd : 98 ≤ d) :
    let u0' : State σ := { u0 with memory := Frames.upd u0.memory (e + 64#64) (fld u0.memory e 64 - 97#64) }
    ChainOf u0' fs ∧ act u0' = act u0 ∧ Phi u0' + 97 = Phi u0 ∧
    Ops7.KCall Γ0 u0' p0 fs Bs (d - 97) st := by
  obtain ⟨hch', hact', hphi', hbk'⟩ := ghostSub hG0 hch0 hfs hle
  have h97 : (97#64 : BitVec 64).toNat = 97 := rfl
  rw [h97] at hphi'
  obtain ⟨hJ, ⟨Γ1, p1, hrun, hch1, hE1, hB1⟩, hΦ, hact⟩ := hK
  refine ⟨hch', hact', hphi', hJ, ⟨Γ1, p1, ?_, hch1, hE1, hB1⟩, ?_, ?_⟩
  · exact ⟨hrun.1, hrun.2.1, hrun.2.2.1, hrun.2.2.2.1, hrun.2.2.2.2.1, hrun.2.2.2.2.2.1,
      hrun.2.2.2.2.2.2.1, hbk' st hrun.2.2.2.2.2.2.2⟩
  · change Phi st + (d - 97) ≤ Phi { u0 with memory := Frames.upd u0.memory (e + 64#64) (fld u0.memory e 64 - 97#64) }
    omega
  · rcases hact with h | h
    · exact Or.inl (h.trans hact'.symm)
    · refine Or.inr ?_
      change Phi st < Phi { u0 with memory := Frames.upd u0.memory (e + 64#64) (fld u0.memory e 64 - 97#64) }
      omega

/-- Convert `Ops7.QCall Γ0 u0'` (where `Phi u0' + 97 = Phi u0 ≤ Phi s0`) to `CheapOrDrop98`. -/
theorem cd98_of_ops7_qcall {Γ0 : Gam} {s0 u0' t : State σ} {ro : Option (PanSemResultExact 64)}
    {B : Nat} (hPhi : Phi u0' + 97 ≤ Phi s0) (hq : Ops7.QCall Γ0 u0' ro t) :
    CheapOrDrop98 B s0 ro t := by
  refine ⟨fun v hv => Or.inr ?_, fun v hv => Or.inr ?_⟩
  · obtain ⟨_, _, hstep, -⟩ := hq (.returned v) hv (not_abortive_ret v)
    have hlt := (hstep.1 v rfl).2; omega
  · obtain ⟨_, _, hstep, -⟩ := hq (.exception nmEvmErr v) hv (not_abortive_evm v)
    have hle := (hstep.2 v rfl).2; omega

/-- Any `SumCore` call that does not write `nmEv`/`nmCC` and has no capability on `tEV` slot 13
or `tCK` slot 4 keeps `act` unchanged. -/
theorem act_of_gk_ev104 {u0 st : State σ} {fs : List Frame} {e c : BitVec 64} {rest : List Frame}
    (hfs : fs = (e, c) :: rest)
    (he0 : gword u0 nmEv = some e) (hc0 : gword u0 nmCC = some c)
    (he1 : gword st nmEv = some e) (hc1 : gword st nmCC = some c)
    (h32 : fld st.memory c 32 = fld u0.memory c 32)
    (h104 : fld st.memory e 104 = fld u0.memory e 104) :
    act st = act u0 := by
  rw [act_eq he1 hc1, act_eq he0 hc0, h32, h104]

/-! ## 3. Shared prefix costs & `crCostSeg` disjunction for `op_create` & `op_create2` -/

theorem cost_rns : CalleeCost σ guestCtx (nm "require_not_static") 0 :=
  Walk.hFind23_cost (by decide_cbv)
theorem cost_pop : CalleeCost σ guestCtx (nm "stack_pop") 0 :=
  Walk.hFind23_cost (by decide_cbv)
theorem cost_sw : CalleeCost σ guestCtx (nm "sat_word") 0 :=
  Walk.hFind23_cost (by decide_cbv)
theorem cost_emc1 : CalleeCost σ guestCtx (nm "extend_memory_cost1") 20 :=
  Walk.hFind23_cost (by decide_cbv)
theorem cost_emc2 : CalleeCost σ guestCtx (nm "extend_memory_cost2") 42 :=
  Walk.hFind23_cost (by decide_cbv)
theorem cost_wo : CalleeCost σ guestCtx (nm "words_of") 2 :=
  Walk.hFind23_cost (by decide_cbv)
theorem cost_as : CalleeCost σ guestCtx (nm "add_sat") 0 :=
  Walk.hFind23_cost (by decide_cbv)
theorem cost_cg : CalleeCost σ guestCtx (nm "charge_gas") 0 :=
  Walk.hFind23_cost (by decide_cbv)
theorem cost_tam : CalleeCost σ guestCtx (nm "to_address_masked") 9 :=
  Walk.hFind23_cost (by decide_cbv)
theorem cost_u256z : CalleeCost σ guestCtx (nm "u256_is_zero") 0 :=
  Walk.hFind23_cost (by decide_cbv)
theorem cost_iwa : CalleeCost σ guestCtx (nm "is_warm_address") 44023414833 :=
  Walk.hFind23_cost (by decide_cbv)

/-- Rebase `Ops7.KCall Γ0 s0 p0 fs [] 0 u` to `Ops7.KCall Γu u pu fs [] 0 u`. -/
theorem ops7_kcall_rebase {Γ0 : Gam} {s0 u : State σ} {p0 : Ptrs} {fs : List Frame}
    (hu : Ops7.KCall Γ0 s0 p0 fs [] 0 u) :
    ∃ Γu pu, G guestC (Hooks.guestHooksR (σ := σ)) Γu u ∧ ptrsOf u = some pu ∧
      ChainL guestC tEV tCK Γu u fs ∧ Phi u ≤ Phi s0 ∧
      Ops7.KCall Γu u pu fs [] 0 u := by
  obtain ⟨hJ, ⟨Γu, pu, hrun, hch, hE, _⟩, hΦ, _⟩ := hu
  have hGu := hrun.2.2.2.2.2.1
  have hpu := hrun.2.1
  exact ⟨Γu, pu, hGu, hpu, hch, by omega,
    hJ, ⟨Γu, pu, runT_refl hGu hpu, hch, hE, fun _ hb => by cases hb⟩, by omega, Or.inl rfl⟩

/-- `stack_pop` preserves `Ops7.KCall`, `act`, and establishes `SP < CAP`. -/
private theorem ops7_pop_step {Γ0 : Gam} {s0 u0 : State σ} {p0 : Ptrs} {fs : List Frame}
    {e c : BitVec 64} {rest : List Frame} [Fact (ChainOf s0 fs)]
    (hfs : fs = (e, c) :: rest) (hau0 : act u0 = 1)
    (hu : Ops7.KCall Γ0 s0 p0 fs [] 0 u0)
    {vs : List (ValueHOL 64)} {body : ProgHOL 64} {callee : Locs} {rs : ShapeHOL}
    {v : ValueHOL 64} {st : State σ}
    (huCtx : InCtx u0 guestCtx)
    (hl : lookupCodeHOLFinite guestCtx.code.lookup (nm "stack_pop") vs = some (body, callee, rs))
    (hvs : evs u0 [] = some vs)
    (hres : evaluateHOLFiniteState (callEntryStateHOLFinite u0 callee) body = (some (.returned v), st))
    (hsh1 : shapeEqHOL (shapeOfHOLExact v) (shK 4) = true) :
    ∃ ws : List (BitVec 64), ws.length = 4 ∧ v = wv ws ∧
      Ops7.KCall Γ0 s0 p0 fs [] 0 { st with locals := u0.locals } ∧
      (fld st.memory e 16).toNat < (fld st.memory e 232).toNat ∧
      act st = 1 := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  obtain ⟨R, hRf, hstep⟩ := callSem_gE (σ := σ) (Γ0 := Γ0) (s0 := s0) (p0 := p0) hfs false false
    (nm "stack_pop") [] pop_cl
  have hgk := Ops7.kcall_gk hu
  have he : u0.globals.lookup Struct.gEv = some (.val (.word e)) :=
    AllocImpl.lookup_of_gword (gk_gword hfs hgk)
  have hR := hRf vs body callee rs hl (callEntryStateHOLFinite u0 callee) huCtx rfl (.returned v) (by rw [hres])
  have hP := Ops7.popSpecC (σ := σ) vs body callee rs hl (callEntryStateHOLFinite u0 callee) huCtx rfl (.returned v) (by rw [hres])
  rw [hres] at hR hP; dsimp only at hR hP
  have hk1 := hstep u0 hgk vs hvs callee (.returned v) st hR (by simp [Good]) (not_abortive_ret v)
  obtain ⟨hgl, hcase⟩ := hP (by simp [Good]) ⟨e, 0, 0⟩ he
  rcases hcase with ⟨hr, -⟩ | ⟨v', hr, hsp, hm⟩
  · cases hr
  have hSP := Ops7.gk_stk hfs hgk
  obtain ⟨ws, hwl, hv⟩ := eq_wv_of_shapeEq' hsh1
  have hlt16 : (fld st.memory e 16).toNat < (fld st.memory e 232).toNat := by
    have h16 : fld st.memory e 16 = fld u0.memory e 16 - 1 := by
      rw [hm]; exact fld_upd_eq (q := e) (k := 16) _
    have h232 : fld st.memory e 232 = fld u0.memory e 232 := by
      rw [hm]; exact fld_upd_ne (q := e) (k := 16) (k' := 232) _ (off_ne e (by decide) (by decide) (by decide))
    have hsp' : fld u0.memory e 16 ≠ 0 := hsp
    have hne : (fld u0.memory e 16).toNat ≠ 0 := fun h =>
      hsp' (BitVec.eq_of_toNat_eq (by rw [h]; rfl))
    have h1 : (1 : BitVec 64) ≤ fld u0.memory e 16 := by
      rw [BitVec.le_def, show (1 : BitVec 64).toNat = 1 from rfl]; omega
    rw [h16, h232, BitVec.toNat_sub_of_le h1, show (1 : BitVec 64).toNat = 1 from rfl]; omega
  have hact : act st = 1 := by
    obtain ⟨⟨_, Γ1, p1, hrun1, hch1, _⟩, -⟩ := hgk
    obtain ⟨_, _, _, _, oe, oc, _, hord, hL, hfs', he', hc', hoe, hoeb, hoet,
      hoc, hocb, hoct, hse, hsc, hne⟩ := top_objs hF hrun1.2.2.2.2.2.1 hch1
    rw [hfs] at hfs'; cases hfs'; subst hoeb hocb
    have h104 : fld st.memory oe.base 104 = fld u0.memory oe.base 104 := by
      rw [hm]; exact fld_upd_ne (q := oe.base) (k := 16) (k' := 104) _ (off_ne oe.base (by decide) (by decide) (by decide))
    have h32 : fld st.memory oc.base 32 = fld u0.memory oc.base 32 := by
      have hne32 : oc.base + BitVec.ofNat 64 32 ≠ oe.base + BitVec.ofNat 64 16 :=
        cell_ne hord hL hoc hoe (by omega) (by omega) (Or.inl hne.symm)
      rw [hm]
      unfold fld MemSafe.rd Struct.upd
      split_ifs with h <;> first | rfl | exact absurd h hne32 | exact absurd h.symm hne32
    exact (act_keep he' hc' hgl h32 h104).trans hau0
  exact ⟨ws, hwl, hv, Ops7.kcall_congr (Ops7.kcall_of_gk hk1) rfl rfl rfl rfl, hlt16, hact⟩

private theorem lk_ne {xs : List (MlS × ValueHOL 64)} {x n : MlS} {v w : ValueHOL 64} (h : x ≠ n)
    (hxs : xs.lookup n = some w) : ((x, v) :: xs).lookup n = some w := by
  simp only [List.lookup, beq_iff_eq, show (n == x) = false from beq_false_of_ne h.symm]; exact hxs

/-- `crCostSeg` prefix (`≤ 26` ticks before `charge_gas(cost)` with `12000 ≤ cost`), handing off
to `K` on ghost-subtracted `u0'` (`Phi u0' + 97 ≤ Phi s0`)! -/
private theorem crCostSeg_disj {Γ0 : Gam} {s0 u0 : State σ} {p0 : Ptrs} {fs : List Frame}
    {e c : BitVec 64} {rest : List Frame} [Fact (ChainOf s0 fs)]
    (hfs : fs = (e, c) :: rest) (hPh : Phi s0 < 2 ^ 64) (hau0 : act u0 = 1)
    {ce : ExpHOL 64} {c0f : BitVec 64 → BitVec 64}
    (hce : ∀ (t : State σ) (W : BitVec 64), t.locals.lookup (nm "w") = some (.val (.word W)) →
      ev t ce = some (.val (.word (c0f W))))
    (hc0 : ∀ W : BitVec 64, W.toNat < 2 ^ 59 → 12000 ≤ (c0f W).toNat)
    {K : ProgHOL 64} {c_used : Nat}
    (hu : Ops7.KCall Γ0 s0 p0 fs [] 0 u0) {xs : List (MlS × ValueHOL 64)}
    (hxs : Ops7.LocsAre u0.locals xs) {a0 a1 a2 a3 b0 b1 b2 b3 : BitVec 64}
    (hst : xs.lookup (nm "mstart") = some (wv [a0, a1, a2, a3]))
    (hsz : xs.lookup (nm "msize") = some (wv [b0, b1, b2, b3]))
    (hsp : (fld u0.memory e 16).toNat < (fld u0.memory e 232).toNat)
    (hclk : s0.clock ≤ u0.clock + c_used) (hleC : c_used + 30 ≤ B_pre)
    (hk : ∀ (Γu : Gam) (u0' st : State σ) (pu : Ptrs) (X1 X2 W cv : BitVec 64)
      (_ : Fact (ChainOf u0' fs)),
      act u0' = 1 → Phi u0' + 97 ≤ Phi s0 →
      Ops7.KCall Γu u0' pu fs [] (cv.toNat - 97) st →
      Ops7.LocsAre st.locals ((nm "cost", .val (.word cv)) :: (nm "w", .val (.word W)) ::
        (nm "x", wv [X1, X2]) :: (nm "n", .val (.word (Struct.satWordF b0 b1 b2 b3))) :: xs) →
      12000 ≤ cv.toNat → (fld st.memory e 16).toNat < (fld st.memory e 232).toNat →
      X2.toNat % 32 = 0 → (fld st.memory e 32).toNat + X2.toNat ≤ 2 ^ 40 →
      HoareG σ guestCtx (fun t => t = st) K (Ops7.QCall Γu u0')) :
    InCtx u0 guestCtx → Good (evaluateHOLFiniteState u0 (Ops7.crCostSeg ce K)).1 →
      CheapOrDrop98 B_pre s0 (evaluateHOLFiniteState u0 (Ops7.crCostSeg ce K)).1
        (evaluateHOLFiniteState u0 (Ops7.crCostSeg ce K)).2 := by
  intro hu0 hg0
  unfold Ops7.crCostSeg at hg0 ⊢
  -- 1. `n = sat_word(msize)`
  refine cd98_decCall (c_used := c_used) cost_sw
    (R := fun v t => v = .val (.word (Struct.satWordF b0 b1 b2 b3)) ∧
      Ops7.KCall Γ0 s0 p0 fs [] 0 t ∧
      Ops7.LocsAre t.locals ((nm "n", v) :: xs) ∧ t.memory = u0.memory ∧ t.globals = u0.globals)
    (fun vs b cal rs v st hl hvs _ hres _ _ => ?_)
    hclk (by omega) ?_ hu0 hg0
  · have hP := Struct.pure_sat_word (σ := σ) guestCtx_code vs b cal rs hl
      (callEntryStateHOLFinite u0 cal) hu0 rfl (.returned v)
      (by rw [hres]) (by simp [Good])
    have hdm := memaddrs_preserved (callEntryStateHOLFinite u0 cal) b
    have hbe := Spec.Inv.be_preserved (callEntryStateHOLFinite u0 cal) b
    rw [hres] at hP hdm hbe; dsimp only at hP hdm hbe
    obtain ⟨hm, hg, v1, hv1, hspec⟩ := hP; cases hv1
    rw [evs_cons (Ops7.la_ev hxs hsz) evs_nil] at hvs; cases hvs
    have hv := hspec b0 b1 b2 b3 rfl
    refine ⟨hv, Ops7.kcall_congr hu hm hg hdm hbe,
      Ops7.la_set (s := { st with locals := u0.locals }) hxs _ _, hm, hg⟩
  intro vn t1 ht1 ⟨hv1, hK1, hxs1, hm_t1, hg_t1⟩ hclk1 hg1; subst hv1
  obtain ⟨hc32, hcb⟩ := gk_memlen hfs (Ops7.kcall_gk hK1)
  -- 2. `x = extend_memory_cost1(mstart, msize)`
  refine cd98_decCall (c_used := c_used + (1 + 0)) cost_emc1
    (R := fun v t => ∃ X1 X2, v = wv [X1, X2] ∧
      Struct.emc1F a0 a1 a2 a3 b0 b1 b2 b3 (MemSafe.rd t1.memory (e + 32#64)) = (X1, X2) ∧
      Ops7.KCall Γ0 s0 p0 fs [] 0 t ∧
      Ops7.LocsAre t.locals ((nm "x", wv [X1, X2]) :: (nm "n", .val (.word (Struct.satWordF b0 b1 b2 b3))) :: xs) ∧
      t.memory = u0.memory ∧ t.globals = u0.globals)
    (fun vs b cal rs v st hl hvs _ hres _ _ => ?_)
    hclk1 (by omega) ?_ ht1 hg1
  · have hP := Struct.pure_extend_memory_cost1 (σ := σ) guestCtx_code vs b cal rs hl
      (callEntryStateHOLFinite t1 cal) ht1 rfl (.returned v)
      (by rw [hres]) (by simp [Good])
    have hdm := memaddrs_preserved (callEntryStateHOLFinite t1 cal) b
    have hbe := Spec.Inv.be_preserved (callEntryStateHOLFinite t1 cal) b
    rw [hres] at hP hdm hbe; dsimp only at hP hdm hbe
    obtain ⟨hm, hg, v1, hv1, hspec⟩ := hP; cases hv1
    have hs1 : ev t1 (lv (nm "mstart")) = some (wv [a0, a1, a2, a3]) :=
      Ops7.la_ev hxs1 (lk_ne (by decide) hst)
    have hz1 : ev t1 (lv (nm "msize")) = some (wv [b0, b1, b2, b3]) :=
      Ops7.la_ev hxs1 (lk_ne (by decide) hsz)
    rw [evs_cons hs1 (evs_cons hz1 evs_nil)] at hvs; cases hvs
    have hE : (callEntryStateHOLFinite t1 cal).globals.lookup Struct.gEv = some (.val (.word e)) :=
      AllocImpl.lookup_of_gword (gk_gword hfs (Ops7.kcall_gk (Ops7.kcall_congr hK1 rfl rfl rfl rfl)))
    have hv := hspec a0 a1 a2 a3 b0 b1 b2 b3 e rfl hE
    obtain ⟨X1, X2, hCX⟩ : ∃ X1 X2, Struct.emc1F a0 a1 a2 a3 b0 b1 b2 b3
        (MemSafe.rd t1.memory (e + 32#64)) = (X1, X2) := ⟨_, _, rfl⟩
    change v = (let p := Struct.emc1F a0 a1 a2 a3 b0 b1 b2 b3 (MemSafe.rd t1.memory (e + 32#64)); wv [p.1, p.2]) at hv
    rw [hCX] at hv; dsimp only at hv
    exact ⟨X1, X2, hv, hCX, Ops7.kcall_congr hK1 hm hg hdm hbe,
      hv ▸ Ops7.la_set (s := { st with locals := t1.locals }) hxs1 _ _, hm.trans hm_t1, hg.trans hg_t1⟩
  intro vx t2 ht2 ⟨X1, X2, hvx, hCX, hK2, hxs2, hm_t2, hg_t2⟩ hclk2 hg2; subst hvx
  -- 3. `w = words_of(n)`
  set W := Struct.wordsOfF (Struct.satWordF b0 b1 b2 b3) with hWdef
  refine cd98_decCall (c_used := c_used + (1 + 0) + (1 + 20)) cost_wo
    (R := fun v t => v = .val (.word W) ∧ Ops7.KCall Γ0 s0 p0 fs [] 0 t ∧
      Ops7.LocsAre t.locals ((nm "w", .val (.word W)) :: (nm "x", wv [X1, X2]) ::
        (nm "n", .val (.word (Struct.satWordF b0 b1 b2 b3))) :: xs) ∧
      t.memory = u0.memory ∧ t.globals = u0.globals)
    (fun vs b cal rs v st hl hvs _ hres _ _ => ?_)
    hclk2 (by omega) ?_ ht2 hg2
  · have hP := Struct.pure_words_of (σ := σ) guestCtx_code vs b cal rs hl
      (callEntryStateHOLFinite t2 cal) ht2 rfl (.returned v)
      (by rw [hres]) (by simp [Good])
    have hdm := memaddrs_preserved (callEntryStateHOLFinite t2 cal) b
    have hbe := Spec.Inv.be_preserved (callEntryStateHOLFinite t2 cal) b
    rw [hres] at hP hdm hbe; dsimp only at hP hdm hbe
    obtain ⟨hm, hg, v1, hv1, hspec⟩ := hP; cases hv1
    have hn2 : ev t2 (lv (nm "n")) = some (.val (.word (Struct.satWordF b0 b1 b2 b3))) :=
      Ops7.la_ev hxs2 (lk_ne (by decide) rfl)
    rw [evs_cons hn2 evs_nil] at hvs; cases hvs
    have hv := hspec _ rfl
    exact ⟨hv, Ops7.kcall_congr hK2 hm hg hdm hbe,
      hv ▸ Ops7.la_set (s := { st with locals := t2.locals }) hxs2 _ _, hm.trans hm_t2, hg.trans hg_t2⟩
  intro vw t3 ht3 ⟨hvw, hK3, hxs3, hm_t3, hg_t3⟩ hclk3 hg3; subst hvw
  -- 4. `cost = add_sat(ce, x.0)`
  set cv := Struct.addSatF (c0f W) X1 with hcvdef
  refine cd98_decCall (c_used := c_used + (1 + 0) + (1 + 20) + (1 + 2)) cost_as
    (R := fun v t => v = .val (.word cv) ∧ Ops7.KCall Γ0 s0 p0 fs [] 0 t ∧
      Ops7.LocsAre t.locals ((nm "cost", .val (.word cv)) :: (nm "w", .val (.word W)) ::
        (nm "x", wv [X1, X2]) :: (nm "n", .val (.word (Struct.satWordF b0 b1 b2 b3))) :: xs) ∧
      t.memory = u0.memory ∧ t.globals = u0.globals)
    (fun vs b cal rs v st hl hvs _ hres _ _ => ?_)
    hclk3 (by omega) ?_ ht3 hg3
  · have hP := Struct.pure_add_sat (σ := σ) guestCtx_code vs b cal rs hl
      (callEntryStateHOLFinite t3 cal) ht3 rfl (.returned v)
      (by rw [hres]) (by simp [Good])
    have hdm := memaddrs_preserved (callEntryStateHOLFinite t3 cal) b
    have hbe := Spec.Inv.be_preserved (callEntryStateHOLFinite t3 cal) b
    rw [hres] at hP hdm hbe; dsimp only at hP hdm hbe
    obtain ⟨hm, hg, v1, hv1, hspec⟩ := hP; cases hv1
    have hwl : t3.locals.lookup (nm "w") = some (.val (.word W)) := hxs3 _ _ rfl
    have hxl : t3.locals.lookup (nm "x") = some (wv [X1, X2]) := hxs3 _ _ (lk_ne (by decide) rfl)
    have hx0 : ev t3 (Struct.rf 0 "x") = some (.val (.word X1)) := Struct.ev_wv_word hxl (i := 0) (by simp)
    rw [evs_cons (hce t3 W hwl) (evs_cons hx0 evs_nil)] at hvs; cases hvs
    have hv := hspec _ _ rfl
    exact ⟨hv, Ops7.kcall_congr hK3 hm hg hdm hbe,
      hv ▸ Ops7.la_set (s := { st with locals := t3.locals }) hxs3 _ _, hm.trans hm_t3, hg.trans hg_t3⟩
  intro vcv t4 ht4 ⟨hvcv, hK4, hxs4, hm_t4, hg_t4⟩ hclk4 hg4; subst hvcv
  have hact4 : act t4 = 1 := (act_congr hm_t4 hg_t4).trans hau0
  -- 5. `charge_gas(cost); K` — rebase `t4` and ghost-subtract `97`!
  obtain ⟨Γu, pu, hGu, hpu, hchu, hΦu, hKu⟩ := ops7_kcall_rebase hK4
  haveI : Fact (ChainOf t4 fs) := ⟨hchu.chain⟩
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have hcost : ev t4 (lv (nm "cost")) = some (.val (.word cv)) := Ops7.la_ev hxs4 rfl
  have hChgSpec : HoareG σ guestCtx (fun t => t = t4) (callD (nm "charge_gas") [lv (nm "cost")])
      (fun ro st5 => ro = none →
        Ops7.KCall Γu t4 pu fs [] cv.toNat st5 ∧ st5.locals = t4.locals ∧
        cv.toNat + 1 < 2 ^ 64 ∧ cv ≤ fld t4.memory e 64 ∧ st5.memory = chargeMem t4.memory e cv) := by
    refine hoareG_callD
      (FunSpec.and (FunSpec.and (sumSpecA_relX (sumSpecA_of_sumSpec (charge_evSpec guestCtx_code hF)))
        charge_fp) (charge_sumSpec guestCtx_code hF)) ?_ ?_
    · intro s _ hs vs hvs cal v st ⟨⟨hR, hfk⟩, hΦR⟩ _
      subst hs
      rw [evs_cons hcost evs_nil] at hvs; cases hvs
      have hg' : Good (some (.returned v)) := by simp [Good]
      obtain ⟨hb, hΦ1, hact1, hret⟩ := gk_charge hF hfs (Ops7.kcall_gk hKu) (evs_cons hcost evs_nil) hR
        (hfk hg' (not_abortive_ret v)) hΦR hg' (not_abortive_ret v)
      obtain ⟨a, hva, hΦa⟩ := hret v rfl
      simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hva; subst hva
      obtain ⟨oe, hoe, hoeb, hoet⟩ := ev_obj hchu (by rw [hfs]; exact List.mem_cons_self ..)
      have hEvRun : EvRun tEV Γu (callEntryStateHOLFinite s cal) oe :=
        ⟨hoe, hoet, by show gword s nmEv = some oe.base; rw [hoeb]; exact gk_gword hfs (Ops7.kcall_gk hKu)⟩
      obtain ⟨Γ', p1, p2, _, _, _, _, e', a', he', hvs', hcase⟩ := hR hg' (not_abortive_ret v) Γu
        ((G_locFree hF.hooks s _ _).mpr hGu) ⟨pu, (ptrsOf_congr rfl).trans hpu,
          argsOK_any (by decide) rfl⟩ ⟨oe, hEvRun⟩
      simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs'; subst hvs'
      have he_eq : e' = e := Option.some.inj ((show gword s nmEv = some e' from he').symm.trans (gk_gword hfs (Ops7.kcall_gk hKu)))
      subst he_eq
      rcases hcase with ⟨hbad, -⟩ | ⟨_, hle_cv, hmem_cv⟩
      · cases hbad
      · intro _
        have hK5 : Ops7.KCall Γu s pu fs [] cv.toNat { st with locals := s.locals } :=
          Ops7.kcall_congr (Ops7.kcall_of_gk ⟨hb, by omega, Or.inl hact1⟩) rfl rfl rfl rfl
        have hcvlt : cv.toNat + 1 < 2 ^ 64 := by
          have : Phi st + cv.toNat = Phi s := hΦa
          have hpos : 1 ≤ Phi st := by
            obtain ⟨_, _, _, _, hch5, _⟩ := hb
            rw [phi_eq hch5.chain, hfs]
            have hlen := length_le_wsum st.memory fs
            rw [hfs] at hlen; simp only [List.length_cons] at hlen; omega
          omega
        exact ⟨hK5, rfl, hcvlt, hle_cv, hmem_cv⟩
    · intro _ _ _ _ _ _ _ _ _ _ _; exact fun h => by cases h
  refine cd98_seq (c_used := c_used + (1 + 0) + (1 + 20) + (1 + 2) + (1 + 0)) (Ba := 1 + 0 + 0)
    (Inv.costP_of_cost (cost_call cost_cg (fun _ _ _ _ h => by cases h)))
    hChgSpec hclk4 (by omega) ?_ ht4 hg4
  intro st5 hst5 ⟨hK5, hloc5, hcvlt, hle_cv, hmem5⟩ _ hg5
  have hWlt : W.toNat < 2 ^ 59 := Ops7.cr_wordsOf_lt _
  have hc0W := hc0 W hWlt
  have hcvge : 12000 ≤ cv.toNat := by
    have : (c0f W).toNat ≤ cv.toNat := by rw [hcvdef]; exact Struct.addSatF_ge _ _
    omega
  have hX1 : X1 ≠ Struct.wMax := by
    intro h; have h1 : cv = Struct.wMax := by rw [hcvdef, h]; exact Struct.addSatF_max _
    rw [h1, Struct.wMax_toNat] at hcvlt; omega
  have hem : (Struct.emc1F a0 a1 a2 a3 b0 b1 b2 b3 (MemSafe.rd t1.memory (e + 32#64))).1 ≠ Struct.wMax := by
    rw [hCX]; exact hX1
  obtain ⟨h32, hlt, -⟩ := Struct.emc1_ok (cur := MemSafe.rd t1.memory (e + 32#64)) hc32 hcb hem
  rw [hCX] at h32 hlt; dsimp only at h32 hlt
  have hmem32 : fld st5.memory e 32 = fld u0.memory e 32 := by
    rw [hmem5, fld_charge32, hm_t4]
  have hsp5 : (fld st5.memory e 16).toNat < (fld st5.memory e 232).toNat := by
    rw [hmem5, Ops7.cr_fld_charge16, Ops7.cr_fld_charge232, hm_t4]; exact hsp
  have h40 : (fld st5.memory e 32).toNat + X2.toNat ≤ 2 ^ 40 := by
    rw [hmem32]; rw [hm_t1] at hlt
    change (fld u0.memory e 32).toNat + X2.toNat < 2 ^ 37 at hlt
    have h37 : (2 : Nat) ^ 37 ≤ 2 ^ 40 := by decide
    omega
  have hle97 : (97#64 : BitVec 64) ≤ fld t4.memory e 64 := by
    have h1 : (97#64 : BitVec 64) ≤ cv := by rw [BitVec.le_def]; change 97 ≤ cv.toNat; omega
    exact BitVec.le_trans h1 hle_cv
  obtain ⟨hch', hact', hphi', hK5'⟩ := ops7_kcall_ghostSub hGu hchu hfs hle97 hK5 (by omega)
  have hQ := hk Γu _ st5 pu X1 X2 W cv ⟨hch'⟩ (hact'.trans hact4) (by omega) hK5'
    (by rw [hloc5]; exact hxs4) hcvge hsp5 h32 h40 st5 hst5 rfl hg5
  exact cd98_of_ops7_qcall (by omega) hQ

/-! ## 4. `op_create_disj` & `op_create2_disj` -/

/-- `require_not_static()` preserves `Ops7.KCall` and `act = 1`. -/
private theorem rns_step {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame}
    {e c : BitVec 64} {rest : List Frame} [Fact (ChainOf s0 fs)]
    (hfs : fs = (e, c) :: rest) (ha0 : act s0 = 1)
    (hk0 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 s0) :
    HoareG σ guestCtx (fun t => t = s0) (callD (nm "require_not_static") [])
      (fun ro t => ro = none → Ops7.KCall Γ0 s0 p0 fs [] 0 t ∧ act t = 1) := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  have hS := tabJL_guestR (σ := σ) _ _ _ lg_rns_mem
  refine hoareG_callD (FunSpec.and (sumSpecA_relX hS) lg_rns_fp) ?_ ?_
  · intro s _ hs vs hvs cal v st ⟨hR, hfk⟩ _
    subst hs
    have hg : Good (some (.returned v)) := by simp [Good]
    have hok := lg_rns_ok
    have hk1 := gk_plainA hF hfs (by simp [lgE2]) hok hk0 hvs
      (fun _ _ _ _ _ => argsOK_any (by simp [lgRnsSg]) (by rw [evs_len hvs]; rfl))
      hR (hfk hg (not_abortive_ret v)) hg (not_abortive_ret v)
    obtain ⟨⟨_, Γ1, p1, hrun1, hch1, _⟩, -⟩ := hk0
    have hG1 := hrun1.2.2.2.2.2.1
    obtain ⟨_, _, _, _, oe, oc, _, hord, hL, hfs', he', hc', hoe, hoeb, hoet,
      hoc, hocb, hoct, hse, hsc, _⟩ := top_objs hF hG1 hch1
    rw [hfs] at hfs'; cases hfs'; subst hoeb hocb
    obtain ⟨Γ2, p2, p2', hcore, -⟩ := hR hg (not_abortive_ret v) Γ1
      ((G_locFree hF.hooks s _ _).mpr hG1)
      ⟨p1, (ptrsOf_congr rfl).trans hrun1.2.1, argsOK_any (by simp [lgRnsSg]) (by rw [evs_len hvs]; rfl)⟩
      (fun c hc => by simp at hc)
    have hmod := hcore.2.2.2.2.2.2.1
    have hgl := hcore.2.2.2.2.2.2.2.1
    have hna : ∀ a, ¬ ArgCells lgRnsSg.params vs a := fun a => argCells_any (by simp [lgRnsSg])
    have he1 : gword st nmEv = some oe.base := by
      unfold gword at he' ⊢; rw [hgl nmEv (by decide) (by simp [lgRnsSg])]; exact he'
    have hc1 : gword st nmCC = some oc.base := by
      unfold gword at hc' ⊢; rw [hgl nmCC (by decide) (by simp [lgRnsSg])]; exact hc'
    have h104 : fld st.memory oe.base 104 = fld s.memory oe.base 104 := by
      have hcell : oe.base + BitVec.ofNat 64 104 = oe.cell 13 := rfl
      have hprot : ProtCell guestC Γ1 (oe.cell 13) :=
        ⟨oe, hoe, 13, by unfold Obj.HasSlot; omega, by rw [hoet]; decide, rfl⟩
      have heq := Struct.sumCore_prot ((G_locFree hF.hooks s _ _).mpr hG1) hcore
        (fun a ha => (hna a ha).elim) hprot (by simp [CapPW])
      show MemSafe.rd st.memory (oe.base + 104#64) = MemSafe.rd s.memory (oe.base + 104#64)
      rw [hcell]; unfold MemSafe.rd; rw [heq]
    have h32 : fld st.memory oc.base 32 = fld s.memory oc.base 32 := by
      have hcell : oc.base + BitVec.ofNat 64 32 = oc.cell 4 := rfl
      have hprot : ProtCell guestC Γ1 (oc.cell 4) :=
        ⟨oc, hoc, 4, by unfold Obj.HasSlot; omega, by rw [hoct]; decide, rfl⟩
      have heq := Struct.sumCore_prot ((G_locFree hF.hooks s _ _).mpr hG1) hcore
        (fun a ha => (hna a ha).elim) hprot (by simp [CapPW])
      show MemSafe.rd st.memory (oc.base + 32#64) = MemSafe.rd s.memory (oc.base + 32#64)
      rw [hcell]; unfold MemSafe.rd; rw [heq]
    exact fun _ => ⟨Ops7.kcall_congr (Ops7.kcall_of_gk hk1) rfl rfl rfl rfl,
      (act_of_gk_ev104 hfs he' hc' he1 hc1 h32 h104).trans ha0⟩
  · intro _ _ _ _ _ _ _ _ _ _ _; exact fun h => by cases h

/-- **`op_create` gas-drop disjunction** (`B_pre = 300B < 351.1B` or `Phi` drops by `≥ 98`). -/
theorem op_create_disj {M : Nat} :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "op_create") vs = some (body, callee, rs) →
      ∀ s0, InCtx s0 guestCtx → s0.locals = callee →
        (∃ Γ, G guestC (Hooks.guestHooksR (σ := σ)) Γ s0 ∧ PreOpX guestC tEV tCK GP GR M vs s0 Γ) →
        M ≤ 30000002 →
        Good (evaluateHOLFiniteState s0 body).1 →
        CheapOrDrop98 B_pre s0 (evaluateHOLFiniteState s0 body).1 (evaluateHOLFiniteState s0 body).2 := by
  intro vs body callee rs hlook s0 hs0 hloc ⟨Γ0, hG0, ⟨⟨fs, hch0, hE0⟩, hΦM, hrdy0⟩, hJ0⟩ hM hg0
  obtain ⟨_, hcode⟩ : PairValid (declPair Guest.Software.guestFn_op_create) :=
    declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 599) (by decide)) ⟨_, rfl⟩
  rw [guestCtx_code] at hlook
  obtain ⟨ps', hps, -⟩ := lookupCode_k hlook
  rw [show nm "op_create" = (declPair Guest.Software.guestFn_op_create).1 from rfl, hcode] at hps
  simp only [Option.some.injEq, Prod.mk.injEq] at hps
  obtain ⟨-, rfl, -⟩ := hps
  rw [Ops7.crBody_eq] at hg0 ⊢
  obtain ⟨e, c, rest, hfs, -, -, -⟩ := hch0.chain
  obtain ⟨p0, hp0, -⟩ := id hG0
  haveI : Fact (ChainOf s0 fs) := ⟨hch0.chain⟩
  have ha0 : act s0 = 1 := by unfold act; rw [if_pos hrdy0]
  have hk0 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 s0 :=
    ⟨⟨hJ0, Γ0, p0, runT_refl hG0 hp0, hch0, hE0⟩, by omega, Or.inl rfl⟩
  have hPh : Phi s0 < 2 ^ 64 := by omega
  unfold Ops7.crBody at hg0 ⊢
  refine cd98_seq (c_used := 0) (Ba := 1 + 0 + 0)
    (Inv.costP_of_cost (cost_call cost_rns (fun _ _ _ _ h => by cases h)))
    (rns_step hfs ha0 hk0) (by omega) (by decide +kernel) ?_ hs0 hg0
  intro u1 hu1 ⟨hK1, hau1⟩ hclk1 hg1
  refine cd98_decCall (c_used := 0 + (1 + 0 + 0)) cost_pop
    (R := fun v t => ∃ ws1 : List (BitVec 64), ws1.length = 4 ∧ v = wv ws1 ∧
      Ops7.KCall Γ0 s0 p0 fs [] 0 t ∧ Ops7.LocsAre t.locals [(nm "endowment", wv ws1)] ∧ act t = 1)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 hsh1 _ => by
      obtain ⟨ws1, hl, rfl, hK, _, hact⟩ := ops7_pop_step hfs hau1 hK1 hu1 hl1 hvs1 hres1 hsh1
      exact ⟨ws1, hl, rfl, Ops7.kcall_loc hK _,
        Ops7.la_set (s := { st1 with locals := u1.locals }) (Ops7.la_nil _) _ _, hact⟩)
    hclk1 (by decide +kernel) ?_ hu1 hg1
  intro v1 u2 hu2 ⟨ws1, hws1, hv1, hK2, hxs1, hau2⟩ hclk2 hg2; subst hv1
  refine cd98_decCall (c_used := 0 + (1 + 0 + 0) + (1 + 0)) cost_pop
    (R := fun v t => ∃ a0 a1 a2 a3, v = wv [a0, a1, a2, a3] ∧
      Ops7.KCall Γ0 s0 p0 fs [] 0 t ∧
      Ops7.LocsAre t.locals ((nm "mstart", wv [a0, a1, a2, a3]) :: [(nm "endowment", wv ws1)]) ∧ act t = 1)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 hsh1 _ => by
      obtain ⟨ws2, hl, hv1, hK, _, hact⟩ := ops7_pop_step hfs hau2 hK2 hu2 hl1 hvs1 hres1 hsh1
      obtain ⟨a0, a1, a2, a3, hws2⟩ := Struct.wv4 hl
      subst hws2; subst hv1
      exact ⟨a0, a1, a2, a3, rfl, Ops7.kcall_loc hK _,
        Ops7.la_set (s := { st1 with locals := u2.locals }) hxs1 _ _, hact⟩)
    hclk2 (by decide +kernel) ?_ hu2 hg2
  intro v2 u3 hu3 ⟨a0, a1, a2, a3, hv2, hK3, hxs2, hau3⟩ hclk3 hg3; subst hv2
  refine cd98_decCall (c_used := 0 + (1 + 0 + 0) + (1 + 0) + (1 + 0)) cost_pop
    (R := fun v t => ∃ b0 b1 b2 b3, v = wv [b0, b1, b2, b3] ∧
      Ops7.KCall Γ0 s0 p0 fs [] 0 t ∧
      Ops7.LocsAre t.locals ((nm "msize", wv [b0, b1, b2, b3]) :: (nm "mstart", wv [a0, a1, a2, a3]) :: [(nm "endowment", wv ws1)]) ∧
      (fld t.memory e 16).toNat < (fld t.memory e 232).toNat ∧ act t = 1)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 hsh1 _ => by
      obtain ⟨ws3, hl, hv1, hK, hsp, hact⟩ := ops7_pop_step hfs hau3 hK3 hu3 hl1 hvs1 hres1 hsh1
      obtain ⟨b0, b1, b2, b3, hws3⟩ := Struct.wv4 hl
      subst hws3; subst hv1
      exact ⟨b0, b1, b2, b3, rfl, Ops7.kcall_loc hK _,
        Ops7.la_set (s := { st1 with locals := u3.locals }) hxs2 _ _, hsp, hact⟩)
    hclk3 (by decide +kernel) ?_ hu3 hg3
  intro v3 u4 hu4 ⟨b0, b1, b2, b3, hv3, hK4, hxs3, hsp4, hau4⟩ hclk4 hg4; subst hv3
  refine crCostSeg_disj hfs hPh hau4 (ce := Ops7.crCost0)
    (c0f := fun W => BitVec.ofNat 64 12000 + BitVec.ofNat 64 2 * W)
    (fun t W hW => ev_add2 (ev_cw _ 12000) (ev_mul2 (ev_cw _ 2) (by rw [ev_lv]; exact hW)))
    (fun W hW => Ops7.cr_c0 W hW)
    hK4 hxs3 (lk_ne (by decide) rfl) rfl hsp4 hclk4 (by decide +kernel) ?_ hu4 hg4
  intro Γu u0' st pu X1 X2 W cv hFact ha' _ hKst hxs hcv hsp h32 hb
  exact Ops7.cr_em Ops7.preHyps_proved Cca.ccaHyp_proved hfs ha' hKst hxs
    (nn := Struct.satWordF b0 b1 b2 b3) (en := wv ws1)
    (lk_ne (by decide) (lk_ne (by decide) (lk_ne (by decide) (lk_ne (by decide) (lk_ne (by decide) rfl)))))
    (lk_ne (by decide) (lk_ne (by decide) (lk_ne (by decide) (lk_ne (by decide) (lk_ne (by decide) (lk_ne (by decide) rfl))))))
    (lk_ne (by decide) (lk_ne (by decide) (lk_ne (by decide) rfl)))
    (lk_ne (by decide) (lk_ne (by decide) rfl))
    hsp (by omega) h32 hb

/-- **`op_create2` gas-drop disjunction** (`B_pre = 300B < 351.1B` or `Phi` drops by `≥ 98`). -/
theorem op_create2_disj {M : Nat} :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "op_create2") vs = some (body, callee, rs) →
      ∀ s0, InCtx s0 guestCtx → s0.locals = callee →
        (∃ Γ, G guestC (Hooks.guestHooksR (σ := σ)) Γ s0 ∧ PreOpX guestC tEV tCK GP GR M vs s0 Γ) →
        M ≤ 30000002 →
        Good (evaluateHOLFiniteState s0 body).1 →
        CheapOrDrop98 B_pre s0 (evaluateHOLFiniteState s0 body).1 (evaluateHOLFiniteState s0 body).2 := by
  intro vs body callee rs hlook s0 hs0 hloc ⟨Γ0, hG0, ⟨⟨fs, hch0, hE0⟩, hΦM, hrdy0⟩, hJ0⟩ hM hg0
  obtain ⟨_, hcode⟩ : PairValid (declPair Guest.Software.guestFn_op_create2) :=
    declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 600) (by decide)) ⟨_, rfl⟩
  rw [guestCtx_code] at hlook
  obtain ⟨ps', hps, -⟩ := lookupCode_k hlook
  rw [show nm "op_create2" = (declPair Guest.Software.guestFn_op_create2).1 from rfl, hcode] at hps
  simp only [Option.some.injEq, Prod.mk.injEq] at hps
  obtain ⟨-, rfl, -⟩ := hps
  rw [Ops7.cr2Body_eq] at hg0 ⊢
  obtain ⟨e, c, rest, hfs, -, -, -⟩ := hch0.chain
  obtain ⟨p0, hp0, -⟩ := id hG0
  haveI : Fact (ChainOf s0 fs) := ⟨hch0.chain⟩
  have ha0 : act s0 = 1 := by unfold act; rw [if_pos hrdy0]
  have hk0 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 s0 :=
    ⟨⟨hJ0, Γ0, p0, runT_refl hG0 hp0, hch0, hE0⟩, by omega, Or.inl rfl⟩
  have hPh : Phi s0 < 2 ^ 64 := by omega
  unfold Ops7.cr2Body at hg0 ⊢
  refine cd98_seq (c_used := 0) (Ba := 1 + 0 + 0)
    (Inv.costP_of_cost (cost_call cost_rns (fun _ _ _ _ h => by cases h)))
    (rns_step hfs ha0 hk0) (by omega) (by decide +kernel) ?_ hs0 hg0
  intro u1 hu1 ⟨hK1, hau1⟩ hclk1 hg1
  refine cd98_decCall (c_used := 0 + (1 + 0 + 0)) cost_pop
    (R := fun v t => ∃ ws1 : List (BitVec 64), ws1.length = 4 ∧ v = wv ws1 ∧
      Ops7.KCall Γ0 s0 p0 fs [] 0 t ∧ Ops7.LocsAre t.locals [(nm "endowment", wv ws1)] ∧ act t = 1)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 hsh1 _ => by
      obtain ⟨ws1, hl, rfl, hK, _, hact⟩ := ops7_pop_step hfs hau1 hK1 hu1 hl1 hvs1 hres1 hsh1
      exact ⟨ws1, hl, rfl, Ops7.kcall_loc hK _,
        Ops7.la_set (s := { st1 with locals := u1.locals }) (Ops7.la_nil _) _ _, hact⟩)
    hclk1 (by decide +kernel) ?_ hu1 hg1
  intro v1 u2 hu2 ⟨ws1, hws1, hv1, hK2, hxs1, hau2⟩ hclk2 hg2; subst hv1
  refine cd98_decCall (c_used := 0 + (1 + 0 + 0) + (1 + 0)) cost_pop
    (R := fun v t => ∃ a0 a1 a2 a3, v = wv [a0, a1, a2, a3] ∧
      Ops7.KCall Γ0 s0 p0 fs [] 0 t ∧
      Ops7.LocsAre t.locals ((nm "mstart", wv [a0, a1, a2, a3]) :: [(nm "endowment", wv ws1)]) ∧ act t = 1)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 hsh1 _ => by
      obtain ⟨ws2, hl, hv1, hK, _, hact⟩ := ops7_pop_step hfs hau2 hK2 hu2 hl1 hvs1 hres1 hsh1
      obtain ⟨a0, a1, a2, a3, hws2⟩ := Struct.wv4 hl
      subst hws2; subst hv1
      exact ⟨a0, a1, a2, a3, rfl, Ops7.kcall_loc hK _,
        Ops7.la_set (s := { st1 with locals := u2.locals }) hxs1 _ _, hact⟩)
    hclk2 (by decide +kernel) ?_ hu2 hg2
  intro v2 u3 hu3 ⟨a0, a1, a2, a3, hv2, hK3, hxs2, hau3⟩ hclk3 hg3; subst hv2
  refine cd98_decCall (c_used := 0 + (1 + 0 + 0) + (1 + 0) + (1 + 0)) cost_pop
    (R := fun v t => ∃ b0 b1 b2 b3, v = wv [b0, b1, b2, b3] ∧
      Ops7.KCall Γ0 s0 p0 fs [] 0 t ∧
      Ops7.LocsAre t.locals ((nm "msize", wv [b0, b1, b2, b3]) :: (nm "mstart", wv [a0, a1, a2, a3]) :: [(nm "endowment", wv ws1)]) ∧ act t = 1)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 hsh1 _ => by
      obtain ⟨ws3, hl, hv1, hK, _, hact⟩ := ops7_pop_step hfs hau3 hK3 hu3 hl1 hvs1 hres1 hsh1
      obtain ⟨b0, b1, b2, b3, hws3⟩ := Struct.wv4 hl
      subst hws3; subst hv1
      exact ⟨b0, b1, b2, b3, rfl, Ops7.kcall_loc hK _,
        Ops7.la_set (s := { st1 with locals := u3.locals }) hxs2 _ _, hact⟩)
    hclk3 (by decide +kernel) ?_ hu3 hg3
  intro v3 u4 hu4 ⟨b0, b1, b2, b3, hv3, hK4, hxs3, hau4⟩ hclk4 hg4; subst hv3
  refine cd98_decCall (c_used := 0 + (1 + 0 + 0) + (1 + 0) + (1 + 0) + (1 + 0)) cost_pop
    (R := fun v t => ∃ ws4 : List (BitVec 64), ws4.length = 4 ∧ v = wv ws4 ∧
      Ops7.KCall Γ0 s0 p0 fs [] 0 t ∧
      Ops7.LocsAre t.locals ((nm "saltv", wv ws4) :: (nm "msize", wv [b0, b1, b2, b3]) ::
        (nm "mstart", wv [a0, a1, a2, a3]) :: [(nm "endowment", wv ws1)]) ∧
      (fld t.memory e 16).toNat < (fld t.memory e 232).toNat ∧ act t = 1)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 _ hres1 hsh1 _ => by
      obtain ⟨ws4, hl, hv1, hK, hsp, hact⟩ := ops7_pop_step hfs hau4 hK4 hu4 hl1 hvs1 hres1 hsh1
      subst hv1
      exact ⟨ws4, hl, rfl, Ops7.kcall_loc hK _,
        Ops7.la_set (s := { st1 with locals := u4.locals }) hxs3 _ _, hsp, hact⟩)
    hclk4 (by decide +kernel) ?_ hu4 hg4
  intro v4 u5 hu5 ⟨ws4, _, hv4, hK5, hxs4, hsp5, hau5⟩ hclk5 hg5; subst hv4
  refine crCostSeg_disj hfs hPh hau5 (ce := Ops7.cr2Cost0)
    (c0f := fun W => BitVec.ofNat 64 12000 + (BitVec.ofNat 64 6 * W + BitVec.ofNat 64 2 * W))
    (fun t W hW => ?_)
    (fun W hW => ?_)
    hK5 hxs4
    (lk_ne (by decide) (lk_ne (by decide) rfl))
    (lk_ne (by decide) rfl)
    hsp5 hclk5 (by decide +kernel) ?_ hu5 hg5
  · exact ev_add3 (ev_cw _ 12000) (ev_mul2 (ev_cw _ 6) (by rw [ev_lv]; exact hW))
      (ev_mul2 (ev_cw _ 2) (by rw [ev_lv]; exact hW))
  · rw [BitVec.toNat_add, BitVec.toNat_add, BitVec.toNat_mul, BitVec.toNat_mul, BitVec.toNat_ofNat,
      BitVec.toNat_ofNat, BitVec.toNat_ofNat]
    have h1 : 12000 % 2 ^ 64 = 12000 := by norm_num
    have h2 : 2 % 2 ^ 64 = 2 := by norm_num
    have h6 : 6 % 2 ^ 64 = 6 := by norm_num
    rw [h1, h2, h6, Nat.mod_eq_of_lt (a := 2 * W.toNat) (by omega),
      Nat.mod_eq_of_lt (a := 6 * W.toNat) (by omega),
      Nat.mod_eq_of_lt (a := 6 * W.toNat + 2 * W.toNat) (by omega), Nat.mod_eq_of_lt (by omega)]
    omega
  · intro Γu u0' st pu X1 X2 W cv hFact ha' _ hKst hxs hcv hsp h32 hb
    exact Ops7.cr2_salt Ops7.preHyps_proved hfs ha' hKst hxs
      (nn := Struct.satWordF b0 b1 b2 b3) (en := wv ws1) (sv := wv ws4)
      (lk_ne (by decide) (lk_ne (by decide) (lk_ne (by decide)
        (lk_ne (by decide) (lk_ne (by decide) (lk_ne (by decide) rfl))))))
      (lk_ne (by decide) (lk_ne (by decide) (lk_ne (by decide)
        (lk_ne (by decide) (lk_ne (by decide) (lk_ne (by decide) (lk_ne (by decide) rfl)))))))
      (lk_ne (by decide) (lk_ne (by decide) (lk_ne (by decide) rfl)))
      (lk_ne (by decide) (lk_ne (by decide) rfl))
      (lk_ne (by decide) (lk_ne (by decide) (lk_ne (by decide) (lk_ne (by decide) rfl))))
      hsp (by omega) h32 hb

/-! ## 5. `op_selfdestruct_disj` (`B_pre = 300B < 351.1B` or `Phi` drops by `≥ 5000 ≥ 98`) -/

private theorem eval_callD_ret {f : MlS} {args : List (ExpHOL 64)} {u st : State σ}
    {vs : List (ValueHOL 64)} {body : ProgHOL 64} {callee : Locs} {rs : ShapeHOL} {v : ValueHOL 64}
    (hu : InCtx u guestCtx)
    (hl : lookupCodeHOLFinite guestCtx.code.lookup f vs = some (body, callee, rs))
    (hvs : evs u args = some vs) (hclk : u.clock ≠ 0)
    (hres : evaluateHOLFiniteState (callEntryStateHOLFinite u callee) body = (some (.returned v), st))
    (hsh : shapeEqHOL (shapeOfHOLExact v) rs = true) :
    evaluateHOLFiniteState u (callD f args) = (none, { st with locals := u.locals }) := by
  unfold callD
  unfold evs at hvs
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  simp [hvs, hu.1, hl, hclk, hres, hsh]

private theorem hl_iteGas5000 {K : Nat → State σ → Prop} (hK : KOK K) {u0 : State σ}
    (hu : K 0 u0) (hg : u0.locals.lookup (nm "gas_cost") = some (.val (.word 5000))) :
    HoareG σ guestCtx (fun t => t = u0)
      (.ite (.cmp .equal (lv (nm "warm")) (cw 0))
        (.assign .local (nm "gas_cost") (.op .add [lv (nm "gas_cost"), cw 3000])) .skip)
      (fun ro t => ro = none ∧ K 0 t ∧
        (∃ g, t.locals.lookup (nm "gas_cost") = some (.val (.word g)) ∧ 5000 ≤ g.toNat) ∧
        ∀ x, x ≠ nm "gas_cost" → t.locals.lookup x = u0.locals.lookup x) := by
  refine hoareG_ite ?_ ?_
  · refine hoareG_assign fun s _ ⟨hs, _⟩ v hv _ => ?_
    subst hs
    rw [ev_add2 (by rw [ev_lv]; exact hg) (ev_cw s 3000)] at hv
    cases hv
    refine ⟨rfl, kok_loc hK hu _, ⟨_, lk_set_self _ _ _, by decide⟩, fun x hx => ?_⟩
    rw [lk_set_ne _ _ (Ne.symm hx)]
  · refine hoareG_skip fun s _ ⟨hs, _⟩ => ?_
    subst hs
    exact ⟨rfl, hu, ⟨_, hg, by decide⟩, fun _ _ => rfl⟩

/-- **`op_selfdestruct` gas-drop disjunction** (`B_pre = 300B < 351.1B` or `Phi` drops by `≥ 5000 ≥ 98`). -/
theorem op_selfdestruct_disj {M : Nat} :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "op_selfdestruct") vs = some (body, callee, rs) →
      ∀ s0, InCtx s0 guestCtx → s0.locals = callee →
        (∃ Γ, G guestC (Hooks.guestHooksR (σ := σ)) Γ s0 ∧ PreOpX guestC tEV tCK GP GR M vs s0 Γ) →
        Good (evaluateHOLFiniteState s0 body).1 →
        CheapOrDrop98 B_pre s0 (evaluateHOLFiniteState s0 body).1 (evaluateHOLFiniteState s0 body).2 := by
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  intro vs body callee rs hlook s0 hs0 hloc ⟨Γ0, hG0, ⟨⟨fs, hch0, hE0⟩, _, hrdy0⟩, hJ0⟩ hg0
  obtain ⟨_, hcode⟩ : PairValid (declPair Guest.Software.guestFn_op_selfdestruct) :=
    declPair_valid (List.getElem_mem (n := 570) (by decide)) ⟨_, rfl⟩
  rw [guestCtx_code] at hlook
  obtain ⟨ps', hps, -⟩ := lookupCode_k hlook
  rw [show nm "op_selfdestruct" = (declPair Guest.Software.guestFn_op_selfdestruct).1 from rfl, hcode] at hps
  simp only [Option.some.injEq, Prod.mk.injEq] at hps
  obtain ⟨-, rfl, -⟩ := hps
  rw [Stor3.sdBody_eq] at hg0 ⊢
  obtain ⟨e, c, rest, hfs, -, -, -⟩ := hch0.chain
  obtain ⟨p0, hp0, -⟩ := id hG0
  have hk0 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 s0 :=
    ⟨⟨hJ0, Γ0, p0, runT_refl hG0 hp0, hch0, hE0⟩, by omega, Or.inl rfl⟩
  have hK := kOK_gk (σ := σ) (H := Hooks.guestHooksR) hF.hooks (gw := [Hooks.gJn])
    (Γ0 := Γ0) (s0 := s0) (p0 := p0) (fs := fs)
  have hC := Stor3.callSem_s3E (σ := σ) (Γ0 := Γ0) (s0 := s0) (p0 := p0) hfs
  unfold Stor3.sdBody at hg0 ⊢
  -- 1. `require_not_static()`
  refine cd98_seq (c_used := 0) (Ba := 1 + 0 + 0)
    (Inv.costP_of_cost (cost_call cost_rns (fun _ _ _ _ h => by cases h)))
    (hoareG_conseq (hl_call hK hC Stor3.s3_rns hk0) (fun _ _ h => h) (fun _ _ _ _ h hr => h.1.1 hr))
    (by omega) (by decide +kernel) ?_ hs0 hg0
  intro u1 hu1 hku1 hclk1 hg1
  -- 2. `bv = stack_pop()`
  refine cd98_decCall (c_used := 0 + (1 + 0 + 0)) cost_pop
    (R := fun _ u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u)
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 hclki hres1 _ hsh2 => by
      have hH := hl_call hK hC Stor3.s3_pop hku1 u1 hu1 rfl
        (by rw [eval_callD_ret hu1 hl1 hvs1 hclki hres1 hsh2]; simp [Good])
      rw [eval_callD_ret hu1 hl1 hvs1 hclki hres1 hsh2] at hH
      exact kok_loc hK (hH.1.1 rfl) _)
    hclk1 (by decide +kernel) ?_ hu1 hg1
  intro bv u2 hu2 hku2 hclk2 hg2
  -- 3. `beneficiary = to_address_masked(bv)`
  refine cd98_decCall (c_used := 0 + (1 + 0 + 0) + (1 + 0)) cost_tam
    (R := fun v u => v = .val (.word (e + 240#64)) ∧
      GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u ∧
      u.locals.lookup (nm "beneficiary") = some (.val (.word (e + 240#64))))
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 hclki hres1 _ hsh2 => by
      have hH := hl_call hK hC Stor3.s3_tam hku2 u2 hu2 rfl
        (by rw [eval_callD_ret hu2 hl1 hvs1 hclki hres1 hsh2]; simp [Good])
      rw [eval_callD_ret hu2 hl1 hvs1 hclki hres1 hsh2] at hH
      have hRv := tam_spec (σ := σ) vs1 b1 cal1 rs1 hl1 (callEntryStateHOLFinite u2 cal1) hu2 rfl (.returned v1) (by rw [hres1])
      obtain ⟨G, hG', rfl⟩ := hRv (by simp [Good]) v1 rfl
      have hGe : gword u2 nmEv = some e := gk_gword hfs hku2
      have hGG : e = G := (Option.some.inj (hG'.symm.trans hGe)).symm
      subst hGG
      exact ⟨rfl, kok_loc hK (hH.1.1 rfl) _, lk_set_self _ _ _⟩)
    hclk2 (by decide +kernel) ?_ hu2 hg2
  intro vben u3 hu3 ⟨hvben, hku3, lB3⟩ hclk3 hg3
  -- 4. `warm = is_warm_address(beneficiary)` (`506` ticks via `M6.WarmDelegG`)
  refine cd98_decCallP (c_used := 0 + (1 + 0 + 0) + (1 + 0) + (1 + 9))
    M6.WarmDelegG.is_warm_address_cost_G
    (fun vs1 cal1 hvs1 => any1_reqOK_gk hku3 rfl hvs1 cal1)
    (R := fun _ u => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u ∧
      u.locals.lookup (nm "beneficiary") = some (.val (.word (e + 240#64))))
    (fun vs1 b1 cal1 rs1 v1 st1 hl1 hvs1 hclki hres1 _ hsh2 => by
      have hH := hl_call hK hC Stor3.s3_iwa hku3 u3 hu3 rfl
        (by rw [eval_callD_ret hu3 hl1 hvs1 hclki hres1 hsh2]; simp [Good])
      rw [eval_callD_ret hu3 hl1 hvs1 hclki hres1 hsh2] at hH
      exact ⟨kok_loc hK (hH.1.1 rfl) _, by rw [lk_set_ne _ _ (by decide), hH.2 rfl]; exact lB3⟩)
    hclk3 (by decide +kernel) ?_ hu3 hg3
  intro warmv u4 hu4 ⟨hku4, lB4⟩ hclk4 hg4
  -- 5. `var gas_cost = 5000`
  refine cd98_dec (fun g5 hg5 _ hg5' => ?_) hg4
  rw [ev_cw, Option.some.injEq] at hg5; subst hg5
  set u5 := setVarHOLFinite (nm "gas_cost") (.val (.word 5000#64)) u4
  have hku5 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 u5 := kok_loc hK hku4 _
  -- 6. `if warm == 0 { gas_cost = gas_cost + 3000 }` (`0` ticks, gives `5000 ≤ gas_cost`)
  refine cd98_seq (c_used := 0 + (1 + 0 + 0) + (1 + 0) + (1 + 9) + (1 + M6.WarmDelegG.bIwaG)) (Ba := max 0 0)
    (R := fun t => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 t ∧
      (∃ g, t.locals.lookup (nm "gas_cost") = some (.val (.word g)) ∧ 5000 ≤ g.toNat) ∧
      t.locals.lookup (nm "beneficiary") = some (.val (.word (e + 240#64))))
    (Inv.costP_of_cost (cost_ite (cost_assign _ _ _) cost_skip))
    (hoareG_conseq (hl_iteGas5000 hK hku5 (lk_set_self _ _ _)) (fun _ _ h => h)
      (fun _ _ _ _ h _ => ⟨h.2.1, h.2.2.1, by rw [h.2.2.2 _ (by decide), lk_set_ne _ _ (by decide)]; exact lB4⟩))
    hclk4 (by decide +kernel) ?_ (hu4 : InCtx u5 guestCtx) hg5'
  intro u6 hu6 ⟨hku6, ⟨gc, hgc, hgc5⟩, lB6⟩ hclk6 hg6
  -- 7. `charge_gas(gas_cost)` (`0` ticks, establishes `GK ... 5000 u7`)
  refine cd98_seq (c_used := 0 + (1 + 0 + 0) + (1 + 0) + (1 + 9) + (1 + M6.WarmDelegG.bIwaG) + max 0 0) (Ba := 1 + 0 + 0)
    (R := fun t => GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 5000 t ∧
      t.locals.lookup (nm "beneficiary") = some (.val (.word (e + 240#64))))
    (Inv.costP_of_cost (cost_call cost_cg (fun _ _ _ _ h => by cases h)))
    (hoareG_conseq (hl_chargeDynD hF charge_fp hfs (D := 5000) hku6
      (fun a ha => by rw [ev_lv, hgc] at ha; cases ha; exact hgc5)) (fun _ _ h => h)
      (fun _ _ _ _ h hr => ⟨(h.1 hr).1, by rw [(h.1 hr).2]; exact lB6⟩))
    hclk6 (by decide +kernel) ?_ hu6 hg6
  intro u7 hu7 ⟨hku7, lB7⟩ _ hg7
  -- 8. Suffix after `charge_gas(≥ 5000)`: rebase to `GK ... 0 u7`, run `Sd`'s suffix `HoareG`!
  obtain ⟨Γ7, p7, hku7', _, hback7⟩ := gk_rebase_D hku7
  have hK7 := kOK_gk (σ := σ) (H := Hooks.guestHooksR) hF.hooks (gw := [Hooks.gJn])
    (Γ0 := Γ7) (s0 := u7) (p0 := p7) (fs := fs)
  have hC7 := Stor3.callSem_s3E (σ := σ) (Γ0 := Γ7) (s0 := u7) (p0 := p7) hfs
  -- Mirror `SdCost.lean:314-438` using pure `HoareG` (`hl_*` from `Frames`/`Stor3`)!
  suffices hSuf : HoareG σ guestCtx (fun t => t = u7) _
      (GQ (Stor3.K2 (GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ7 u7 p7 fs)) false) by
    have hQ := hSuf u7 hu7 rfl hg7
    refine ⟨fun v hv => Or.inr ?_, fun v hv => Or.inr ?_⟩
    · have hphi := (hback7 _ _ (hQ.2 (.returned v) hv (not_abortive_ret v))).2.1; omega
    · have hphi := (hback7 _ _ (hQ.2 (.exception nmEvmErr v) hv (not_abortive_evm v))).2.1; omega
  refine hl_seq_last (b1 := false) (hl_ite'
      (Stor3.hl_K2 hK7 (hl_callA (b := false) Stor3.wa_mem Stor3.wa_fp hfs Stor3.waE_ok (fun g h => h) hku7'
        (fun vs hvs Γ1 p1 hrun hch _ => Stor3.ao_buf1 lB7 hvs (addr_bufOK hfs hrun hch))))
      (hl_skip (Stor3.K2_mk hku7'))) ?_
  intro u8 hu8 hlu8
  refine hl_dec (Stor3.kOK_K2 hK7) ?_
  intro v9 hv9 _
  obtain ⟨Γd, pd, T, rfl, hk0', hGd, hBuf, hback, -⟩ := Stor3.gk_rebase_tgt hF.hooks hfs (Stor3.K2_of hu8) hv9
  refine hoareG_conseq (P := fun s => s = setVarHOLFinite (nm "originator") (.val (.word T)) u8)
    (Q := GQ (Stor3.K2 (GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γd u8 pd fs)) false) ?_
    (fun _ _ h => h) (fun r t _ _ hq => ⟨fun hr => hK7.mono _ _ _ (hback _ _ (hq.1 hr)) (by omega),
      fun r' hr' hna => hK7.mono _ _ _ (hback _ _ (hq.2 r' hr' hna)) (by omega)⟩)
  have hK' := kOK_gk (σ := σ) (H := Hooks.guestHooksR) hF.hooks (gw := [Hooks.gJn]) (Γ0 := Γd)
    (s0 := u8) (p0 := pd) (fs := fs)
  have hK2 := Stor3.kOK_K2 hK'
  have hC' := Stor3.callSem_s3E (σ := σ) (Γ0 := Γd) (s0 := u8) (p0 := pd) hfs
  have hC2 := Stor3.callSem_K2 hK' hC'
  have LK9 : Stor3.LkBO e T (setVarHOLFinite (nm "originator") (.val (.word T)) u8).locals :=
    ⟨by rw [lk_set_ne _ _ (by decide), hlu8]; exact lB7, lk_set_self _ _ _⟩
  have hu9 : Stor3.K2 (GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γd u8 pd fs) (bd false)
      (setVarHOLFinite (nm "originator") (.val (.word T)) u8) := Stor3.K2_mk (kok_loc hK' hk0' _)
  refine Stor3.hl_decCallS2 (E := Stor3.iaE) (args := [lv (nm "beneficiary")])
    (tabJL_guestR _ _ _ Stor3.ia_mem) Stor3.ia_fp' hfs Stor3.iaE_ok (fun g h => h) hu9
    (fun vs hvs Γ1 p1 hrun hch _ => Stor3.ao_buf1 LK9.1 hvs (addr_bufOK hfs hrun hch)) ?_
  intro t4 ht4 hloc4 alive _
  have LK4 := Stor3.lkBO_set (n := nm "alive") (by decide) (by decide) alive t4 (Stor3.lkBO_loc hloc4 LK9)
  refine Stor3.hl_decCallS2 (E := opsBE) (args := [lv (nm "originator")])
    (tabJL_guestR _ _ _ ga_mem) ga_fp hfs opsBE_ga (fun g h => h)
    (kok_loc hK2 ht4 _)
    (fun vs hvs Γ1 p1 hrun hch _ => Stor3.ao_buf1 LK4.2 hvs (bufOK_runT hGd hrun hBuf)) ?_
  intro t5 ht5 hloc5 oa _
  have LK5 := Stor3.lkBO_set (n := nm "oa") (by decide) (by decide) oa t5 (Stor3.lkBO_loc hloc5 LK4)
  refine hl_decCall hK2 hC2 Stor3.s3_obz (kok_loc hK2 ht5 _) ?_
  intro t6 ht6 hloc6 obz _
  have LK6 := Stor3.lkBO_set (n := nm "obz") (by decide) (by decide) obz t6 (Stor3.lkBO_loc hloc6 LK5)
  refine hl_dec hK2 ?_; intro sg0 _ _
  refine hl_dec hK2 ?_; intro aw0 _ _
  have LKb := Stor3.lkBO_set (n := nm "aw") (by decide) (by decide) aw0
    (setVarHOLFinite (nm "state_gas") sg0 (setVarHOLFinite (nm "obz") obz t6))
    (Stor3.lkBO_set (n := nm "state_gas") (by decide) (by decide) sg0 (setVarHOLFinite (nm "obz") obz t6) LK6)
  refine hoareG_seq (R := fun ro t => ro = none ∧
      Stor3.K2 (GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γd u8 pd fs) (bd false) t ∧
      ∀ x, x ≠ nm "state_gas" → x ≠ nm "aw" → t.locals.lookup x =
        (setVarHOLFinite (nm "aw") aw0 (setVarHOLFinite (nm "state_gas") sg0
          (setVarHOLFinite (nm "obz") obz t6))).locals.lookup x)
    (Stor3.hl_iteSa hK2 (kok_loc hK2 ht6 _) _) (fun r t _ hr _ h => absurd h.1 hr)
    (hoareG_pt fun u hu => ?_)
  obtain ⟨hKu, hothers⟩ := hu.2
  have LKu : Stor3.LkBO e T u.locals :=
    ⟨by rw [hothers _ (by decide) (by decide)]; exact LKb.1,
     by rw [hothers _ (by decide) (by decide)]; exact LKb.2⟩
  refine hl_seq_last (b1 := false) (hl_call hK2 hC2 Stor3.s3_chgaw hKu) ?_
  intro u10 hu10 hlu10
  have LK10 := Stor3.lkBO_loc hlu10 LKu
  refine hl_seq_last (b1 := false) (Stor3.hl_K2 hK' (Stor3.hl_csg hfs (Stor3.K2_of hu10))) ?_
  intro u11 hu11 hlu11
  have LK11 := Stor3.lkBO_loc hlu11 LK10
  refine hoareG_seq (R := fun ro t =>
      (ro = none → Stor3.K2 (GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γd u8 pd fs) (bd false) t ∧
        ∃ v, ev t (lv (nm "oa")) = some v ∧ ∀ y, y ≠ nm "oa" → t.locals.lookup y = u11.locals.lookup y) ∧
      ∀ r, ro = some r → ¬ Abortive r →
        Stor3.K2 (GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γd u8 pd fs) (rbd r) t)
    (Stor3.hl_callAsgS2 (E := opsBE) (args := [lv (nm "originator")])
      (tabJL_guestR _ _ _ ga_mem) ga_fp hfs opsBE_ga (fun g h => h) hu11
      (fun vs hvs Γ1 p1 hrun hch _ => Stor3.ao_buf1 LK11.2 hvs (bufOK_runT hGd hrun hBuf)))
    (fun r t _ hr _ h => ⟨fun h0 => absurd h0 hr, h.2⟩) (hoareG_pt fun u hu => ?_)
  obtain ⟨hKu12, _, _, hy⟩ := hu.1 rfl
  have LK12 : Stor3.LkBO e T u.locals :=
    ⟨by rw [hy _ (by decide)]; exact LK11.1, by rw [hy _ (by decide)]; exact LK11.2⟩
  refine hl_dec hK2 ?_; intro vb _ _
  have LKb2 := Stor3.lkBO_set (n := nm "bal") (by decide) (by decide) vb u LK12
  have hub : Stor3.K2 (GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γd u8 pd fs) (bd false)
      (setVarHOLFinite (nm "bal") vb u) := kok_loc hK2 hKu12 _
  refine hl_seq_last (b1 := false) (Stor3.hl_K2 hK' (Stor3.hl_callS
    (args := [lv (nm "originator"), lv (nm "beneficiary"), lv (nm "bal")])
    (tabJL_guestR _ _ _ Stor3.me_mem) Stor3.me_fp hfs Stor3.meE_ok (fun g h => h)
    (Stor3.K2_of hub)
    (fun vs hvs Γ1 p1 hrun hch _ => Stor3.ao_mv LKb2.2 LKb2.1 hvs (bufOK_runT hGd hrun hBuf)
      (addr_bufOK hfs hrun hch)))) ?_
  intro u13 hu13 hlu13
  have LK13 := Stor3.lkBO_loc hlu13 LKb2
  refine hl_decCall hK2 hC2 Stor3.s3_memeq hu13 ?_
  intro t14 ht14 hloc14 same _
  have LK14 := Stor3.lkBO_set (n := nm "same") (by decide) (by decide) same t14 (Stor3.lkBO_loc hloc14 LK13)
  have hu14 := kok_loc hK2 ht14 (setVarHOLFinite (nm "same") same t14).locals
  refine hl_seq_last (b1 := false) (hl_ite'
    (Stor3.hl_K2 hK' (Stor3.etlStep Γd u8 pd fs e c rest hfs _ _ _ _ (Stor3.K2_of hu14)))
    (hl_skip hu14)) ?_
  intro u15 hu15 hlu15
  have LK15 := Stor3.lkBO_loc hlu15 LK14
  refine hl_decCall hK2 hC2 Stor3.s3_has hu15 ?_
  intro t16 ht16 hloc16 created _
  have LK16 := Stor3.lkBO_set (n := nm "created") (by decide) (by decide) created t16 (Stor3.lkBO_loc hloc16 LK15)
  have hu16 := kok_loc hK2 ht16 (setVarHOLFinite (nm "created") created t16).locals
  unfold Stor3.sdTail
  refine hl_seq_last (b1 := false) (hl_ite'
    (Stor3.hl_K2 hK' (Stor3.hl_callS (E := Stor3.hsE)
      (args := [.load .one (.op .add [.var .global (nm "ev"), cw 136]), lv (nm "originator"), cw 1])
      (tabJL_guestR _ _ _ Stor3.hs_mem) Stor3.hs_fp hfs Stor3.hsE_ok (fun g h => h)
      (Stor3.K2_of hu16)
      (fun vs hvs Γ1 p1 hrun hch hE1 => Stor3.ao_delset hfs hrun.2.1 hE1
        (gk_gword hfs (Stor3.K2_of hu16)) LK16.2 (bufOK_runT hGd hrun hBuf) hvs)))
    (hl_skip hu16)) ?_
  intro u17 hu17 _
  refine hoareG_seq (R := fun ro t => ro = none ∧
      Stor3.K2 (GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γd u8 pd fs) (bd true) t) ?_
    (fun r t _ hr _ h => absurd h.1 hr)
    (hoareG_pt fun u hu => hoareG_conseq (hl_return hK2 (e := cw 0) (u0 := u)
      (Stor3.K2_mk (b := false) (Stor3.K2_of hu.2)) u.locals)
      (fun _ _ h => h) (fun _ _ _ _ h => h.1))
  refine hoareG_stG fun s _ hs G' v hG' hv => ?_
  subst hs
  rw [gk_gword hfs (Stor3.K2_of hu17), Option.some.injEq] at hG'; subst hG'
  rw [ev_cw] at hv; cases hv
  exact ⟨0, rfl, fun _ => ⟨rfl, Stor3.K2_mk (Stor3.gk_runstore hF hfs (Stor3.K2_of hu17))⟩⟩

end InitECandidate.Solver.M6

#print axioms InitECandidate.Solver.M6.op_create_disj
#print axioms InitECandidate.Solver.M6.op_create2_disj
#print axioms InitECandidate.Solver.M6.op_selfdestruct_disj
