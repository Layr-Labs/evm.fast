import InitECandidate.Solver.Walk.HFind
import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.Walk.HtabSet3
import InitECandidate.Solver.Tight.KeccakFast
import InitECandidate.Solver.Band7.U256MinFast
import InitECandidate.Solver.Band7.EncodeAccountFast
import InitECandidate.Solver.Band3.WsShortFast
import InitECandidate.Solver.MemSafe.Trie.CsrFinal
import InitECandidate.Solver.Band7.Bmi1
import InitECandidate.Solver.Band7.Ms8
import InitECandidate.Solver.InsW.Ms8W

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option linter.unusedVariables false
set_option cbv.warning false

/-!
# Combined memory-safety and cost judgment `CH` (Band7)

`CH P c Q B`: `HoareG σ guestCtx P c Q` (the memory walk's judgment) and `CostP σ guestCtx P c B`. The rules are the
`gp_*` rules of the memory walk with the cost rule of the same statement. `cb c` is the bound the rules produce: a
callee costs `tb f` (`tbX`: prices from the walk-repriced table for the listed callees, else the accepted table); a `while i < c` against a constant `c` costs `(c + 1) * (cb body + 1)` (`gc_while_const`); the conditional callees `mpt_set`, `mpt_root`, `mpt_from_witness` cost their conditional bounds.
-/

namespace InitECandidate.Solver.Band7
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Rec InitECandidate.Solver.MemSafe.WaveHelpers
open InitECandidate.Solver.MemSafe.Dn InitECandidate.Solver.MemSafe.Ins InitECandidate.Solver.MemSafe.Helpers
open InitECandidate.Solver.MemSafe.Hooks InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Trie

variable {σ : Type}

/-- Callee prices taken from `Walk.hFind23` (checked in one shot by `tbH23_ok`). -/
private def tbH23 : List (MlS × Nat) :=
  [(nm "htab_has", 44023414832),
   (nm "htab_get", 44023414832),
   (nm "htab_del", 44023414832),
   (nm "htab_copy", 38654705732),
   (nm "rlp_encode_bytes", 44023414876),
   (nm "memcpy", 9663676429),
   (nm "memzero", 9663676429),
   (nm "encode_account", 18446744240139534710)]

set_option cbv.maxSteps 4000000000 in
private theorem tbH23_ok : tbH23.all (fun p => InitECandidate.Solver.Walk.hFind23 p.1 == some p.2) = true := by decide_cbv

theorem lookup_mem' {f : MlS} {B : Nat} : ∀ {l : List (MlS × Nat)}, l.lookup f = some B → (f, B) ∈ l
  | [], h => by simp at h
  | (a, b) :: t, h => by
    simp only [List.lookup] at h
    split at h
    · rename_i he
      cases h
      have := beq_iff_eq.mp he
      subst this
      exact List.mem_cons_self ..
    · exact List.mem_cons_of_mem _ (lookup_mem' h)

private theorem tbH23_sound {f : MlS} {B : Nat} (h : tbH23.lookup f = some B) : CalleeCost σ guestCtx f B := by
  have hm : (f, B) ∈ tbH23 := lookup_mem' h
  have := List.all_eq_true.mp tbH23_ok _ hm
  exact InitECandidate.Solver.Walk.hFind23_cost (by simpa using this)

private def cgrRows : TblState :=
  ([(nm "htab_has", 44023414832),
    (nm "ws_storage_root_of", InitECandidate.Solver.Band3.WsShortFast.rootPFast)], [], [])

private theorem cgrRows_sound : StateSound σ guestCtx cgrRows :=
  AcceptedCostOverrideRules.overrideCost_sound
    (AcceptedCostOverrideRules.overrideCost_sound stateSound_empty
      InitECandidate.Solver.Band3.WsShortFast.root_cost_fast)
    (tbH23_sound (f := nm "htab_has") (B := 44023414832) (by decide))

abbrev cacheGetRootP : Nat := 1 + 44023414832 + (1 + InitECandidate.Solver.Band3.WsShortFast.rootPFast)

set_option cbv.maxSteps 4000000000 in
theorem cache_get_root_cost : CalleeCost σ guestCtx (nm "cache_get_root") cacheGetRootP :=
  CompactCostReplay.callee_cost (p := declPair Guest.Software.guestFn_cache_get_root) cgrRows_sound
    (declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 842) (by decide)) ⟨_, rfl⟩)
    (by decide_cbv)

private theorem mpt_get_cost : CalleeCost σ guestCtx (nm "mpt_get") 324518553855198145851500668127010 :=
  calleeCost_of_tbl (InitECandidate.Solver.Walk.tblH_sound (σ := σ)) (by decide_cbv)

/-- Fast literal override table for `Band7.tb`. -/
def tbL : List (MlS × Nat) :=
  [(nm "u256_to_be_min", U256MinFast.bU256Min),
   (nm "encode_account", EncodeAccountFast.bEncodeAccountFast),
   (nm "keccak256", InitECandidate.Solver.Tight.KeccakFast.bKeccakFast),
   (nm "htab_set", InitECandidate.Solver.Walk.hsP3),
   (nm "ws_storage_root_of", InitECandidate.Solver.Band3.WsShortFast.rootPFast),
   (nm "ws_get_account_optional", InitECandidate.Solver.Band3.WsShortFast.gaoPFast),
   (nm "cache_get_root", cacheGetRootP),
   (nm "mpt_get", 324518553855198145851500668127010)] ++ tbH23

theorem tbL_sound {f : MlS} {B : Nat} (h : tbL.lookup f = some B) : CalleeCost σ guestCtx f B := by
  unfold tbL at h
  simp only [List.cons_append, List.nil_append, List.lookup] at h
  split at h
  · rename_i he; cases h; rw [beq_iff_eq.mp he]; exact U256MinFast.u256_to_be_min_cost
  split at h
  · rename_i he; cases h; rw [beq_iff_eq.mp he]; exact EncodeAccountFast.encode_account_cost_fast
  split at h
  · rename_i he; cases h; rw [beq_iff_eq.mp he]; exact InitECandidate.Solver.Tight.KeccakFast.keccak256_cost_fast
  split at h
  · rename_i he; cases h; rw [beq_iff_eq.mp he]; exact InitECandidate.Solver.Walk.hs_cost3
  split at h
  · rename_i he; cases h; rw [beq_iff_eq.mp he]; exact InitECandidate.Solver.Band3.WsShortFast.root_cost_fast
  split at h
  · rename_i he; cases h; rw [beq_iff_eq.mp he]; exact InitECandidate.Solver.Band3.WsShortFast.gao_cost_fast
  split at h
  · rename_i he; cases h; rw [beq_iff_eq.mp he]; exact cache_get_root_cost
  split at h
  · rename_i he; cases h; rw [beq_iff_eq.mp he]; exact mpt_get_cost
  exact tbH23_sound h

/-- The table lookup behind `tb`: `tbL`, else the accepted table. -/
def tbX (f : MlS) : Option Nat :=
  match tbL.lookup f with
  | some B => some B
  | none => SourceCost.Shards.finalState.1.lookup f

/-- The cost bound of a callee. -/
def tb (f : MlS) : Nat :=
  if f = nm "mpt_set" then InsW.msPriceW
  else if f = nm "mpt_root" then Band2.mrB
  else if f = nm "mpt_from_witness" then Band2.mfwB
  else (tbX f).getD 0

/-- The bound the cost rules produce for a program. -/
def cb : ProgHOL 64 → Nat
  | .decCall _ _ f _ k => 1 + tb f + cb k
  | .call _ f _ => 1 + tb f + 0
  | .dec _ _ _ k => cb k
  | .seq a b => cb a + cb b
  | .ite _ a b => max (cb a) (cb b)
  | .while (.cmp .less (.var .local _) (.const c)) b => (c.toNat + 1) * (cb b + 1)
  | .while _ b => (2 ^ 64 + 1) * (cb b + 1)
  | _ => 0

/-- A table callee's entry at `tb f`. -/
theorem cc_tb {f : MlS} (h : tbX f = some (tb f)) : CalleeCost σ guestCtx f (tb f) := by
  unfold tbX at h
  split at h
  · rename_i B hB
    cases h
    exact tbL_sound hB
  · exact Wire.calleeCost_guest (Wire.tbLe_of_eq h)

/-- The memory-safety and cost judgment. -/
def CH (σ : Type) (P : State σ → Prop) (c : ProgHOL 64)
    (Q : Option (PanSemResultExact 64) → State σ → Prop) (B : Nat) : Prop :=
  HoareG σ guestCtx P c Q ∧ Inv.CostP σ guestCtx P c B

section rules
variable {a : Act σ} {L L' L2 L3 : LocalsH → Prop} {E E' E2 : Gam → Ptrs → Mem → Prop}
  {Rv : Gam → Ptrs → Mem → ValueHOL 64 → Prop}

theorem ch_pre {P P' : State σ → Prop} {c : ProgHOL 64} {Q : Option (PanSemResultExact 64) → State σ → Prop}
    {B : Nat} (h : CH σ P c Q B) (hP : ∀ s, InCtx s guestCtx → P' s → P s) : CH σ P' c Q B :=
  ⟨hoareG_pre h.1 hP, h.2.pre hP⟩

theorem ch_exL {α : Type} {L : α → LocalsH → Prop} {c : ProgHOL 64}
    {Q : Option (PanSemResultExact 64) → State σ → Prop} {B : Nat}
    (h : ∀ x, CH σ (GI a (L x) E) c Q B) : CH σ (GI a (fun m => ∃ x, L x m) E) c Q B :=
  ⟨hoareG_exL fun x => (h x).1, fun s hs ⟨⟨x, hL⟩, r⟩ => (h x).2 s hs ⟨hL, r⟩⟩

theorem ch_false {P : State σ → Prop} {c : ProgHOL 64} {Q : Option (PanSemResultExact 64) → State σ → Prop}
    {B : Nat} (h : ∀ s, InCtx s guestCtx → P s → False) : CH σ P c Q B :=
  ⟨hoareG_false h, fun s hs hp _ => (h s hs hp).elim⟩

theorem ch_weakL {L L' : LocalsH → Prop} {P : State σ → Prop} {c : ProgHOL 64} {B : Nat}
    (hL : ∀ m, L m → L' m) (h : CH σ P c (GP a L E Rv) B) : CH σ P c (GP a L' E Rv) B :=
  ⟨gp_weakL' hL h.1, h.2⟩

theorem ch_weakE {E E' : Gam → Ptrs → Mem → Prop} {P : State σ → Prop} {c : ProgHOL 64} {B : Nat}
    (hE : ∀ Γ q mm, E Γ q mm → E' Γ q mm) (h : CH σ P c (GP a L E Rv) B) : CH σ P c (GP a L E' Rv) B :=
  ⟨gp_weakE' hE h.1, h.2⟩

theorem gc_seq {P : State σ → Prop} {c k : ProgHOL 64} {Bc Bk : Nat}
    (hc : CH σ P c (GP a L E Rv) Bc) (hk : CH σ (GI a L E) k (GP a L' E' Rv) Bk) :
    CH σ P (.seq c k) (GP a L' E' Rv) (Bc + Bk) :=
  ⟨gp_seq hc.1 hk.1, Inv.costP_seq (R := GI a L E) hc.2
    (fun s hs hp ht hr => by
      have := MemSafe.Frames.hoare_of_hoareG hc.1 s hs hp ht
      rw [hr] at this
      exact this.1 rfl) hk.2⟩

theorem gc_skip {P : State σ → Prop} (hP : ∀ s : State σ, P s → GI a L E s) :
    CH σ P .skip (GP a L E Rv) 0 :=
  ⟨gp_skip hP, Inv.costP_of_cost cost_skip⟩

theorem gc_assign (hH : HooksLawful a.C a.H) {x : MlS} {e : ExpHOL 64}
    (h : ∀ s : State σ, InCtx s guestCtx → L s.locals → ∀ v, ev s e = some v →
      L' (setVarHOLFinite x v s).locals) :
    CH σ (GI a L E) (.assign .local x e) (GP a L' E Rv) 0 :=
  ⟨gp_assign hH h, Inv.costP_of_cost (cost_assign _ _ _)⟩

theorem gc_ite {c : ExpHOL 64} {p q : ProgHOL 64} {Bp Bq : Nat}
    (hp : CH σ (fun s => GI a L E s ∧ ∃ w, ev s c = some (.val (.word w)) ∧ w ≠ 0) p (GP a L' E' Rv) Bp)
    (hq : CH σ (fun s => GI a L E s ∧ ev s c = some (.val (.word 0))) q (GP a L' E' Rv) Bq) :
    CH σ (GI a L E) (.ite c p q) (GP a L' E' Rv) (max Bp Bq) :=
  ⟨gp_ite hp.1 hq.1, Inv.costP_ite hp.2 hq.2⟩

theorem gc_dec (hH : HooksLawful a.C a.H) {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64}
    {body : ProgHOL 64} {L1 : LocalsH → Prop} {B : Nat}
    (h : ∀ s : State σ, InCtx s guestCtx → L s.locals → ∀ v, ev s e = some v →
      L1 (setVarHOLFinite x v s).locals)
    (hk : CH σ (GI a L1 E) body (GP a L2 E' Rv) B)
    (hres : ∀ m0 m : LocalsH, L m0 → L2 m → L3 (m.resVarEq (x, m0.lookup x))) :
    CH σ (GI a L E) (.dec x sh e body) (GP a L3 E' Rv) B :=
  ⟨gp_dec hH h hk.1 hres, cq_dec hH h hk.2⟩

theorem gc_decG (hH : HooksLawful a.C a.H) {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64}
    {body : ProgHOL 64} {L1 : ValueHOL 64 → LocalsH → Prop} {E1 : ValueHOL 64 → Gam → Ptrs → Mem → Prop}
    {B : Nat}
    (h : ∀ (s : State σ) (Γ : Gam) (q : Ptrs), InCtx s guestCtx → L s.locals → Heap a Γ q s →
      E Γ q s.memory → ∀ v, ev s e = some v →
      L1 v (setVarHOLFinite x v s).locals ∧ E1 v Γ q s.memory)
    (hk : ∀ v, CH σ (GI a (L1 v) (E1 v)) body (GP a L2 E' Rv) B)
    (hres : ∀ m0 m : LocalsH, L m0 → L2 m → L3 (m.resVarEq (x, m0.lookup x))) :
    CH σ (GI a L E) (.dec x sh e body) (GP a L3 E' Rv) B := by
  refine ⟨gp_decG hH h (fun v => (hk v).1) hres, ?_⟩
  refine Inv.costP_dec fun s hs ⟨hL, Γ, q, he, hh, hsc, hE⟩ v hv _ => ?_
  obtain ⟨hL1, hE1⟩ := h s Γ q hs hL hh hE v hv
  refine (hk v).2.pre (fun t _ ht => ?_)
  subst ht
  exact ⟨hL1, Γ, q, he, heap_congr (s := s) hH rfl rfl rfl rfl hh, hsc, hE1⟩

end rules

end InitECandidate.Solver.Band7
