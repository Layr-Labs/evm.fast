import InitECandidate.Solver.Wit.WstAmort
import InitECandidate.Solver.MemSafe.Loc.Final
import InitECandidate.Solver.MemSafe.Dn.Cfg
import InitECandidate.Solver.MemSafe.Bal.Closed
import InitECandidate.Solver.MemSafe.Bal.IdxStor
import InitECandidate.Solver.MemSafe.Bal.PreRead
import InitECandidate.Solver.Band3.WsGetStorage

/-!
# `stCnt` preservation base library (`Band6/KeepStCntBase.lean`)

Proves `KeepStCnt` (that global `"ws"`, `ws + 32` (`tWSR` slot 4), and `ws.storage_tries + 24` (`tHTh32` slot 3)
are unchanged, hence `WstAmort.stCnt t = WstAmort.stCnt s`) for:
- Universal `ModifiesOnly` disjointness lemmas (`keepStCnt_of_mod`, `keepStCnt_step_mod`, `keepStCnt_of_below`,
  `not_in_other_obj`, `not_overlap_other_obj`, `not_tabReg_other`),
- `htab_set` and `htab_del` on any table header `oB.ty ≠ tHTh32`,
- The 12 pure-memory functions in the BAL / WS closure (`pureBalFns`),
- `trie_lookup`, `ws_account_leaf`, `decode_account_from_leaf`, `ws_get_account_optional`, `ws_storage_root_of`,
- `wgsSuf` (the suffix of `ws_get_storage` after `ws_storage_trie`),
- `record_pre_state_read` and `isRecBody` (the suffix of `idx_start_storage`).
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Band6.KeepStCnt
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.Spec.Inv
open InitECandidate.Solver.MemSafe hiding Mem rd InR ModifiesOnly
open InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Hooks
open InitECandidate.Solver.MemSafe.HtabEntries
open InitECandidate.Solver.Wit.WstAmort

variable {σ : Type}

/-! ## 1. `KeepStCnt` and universal disjointness lemmas -/

/-- State transition preserves `ws`, `ws + 32`, and `ws.storage_tries + 24` (hence `stCnt`). -/
def KeepStCnt (s t : State σ) : Prop :=
  t.globals.lookup (nm "ws") = s.globals.lookup (nm "ws") ∧
  ∀ w : BitVec 64, gword s (nm "ws") = some w → nullMax ≤ w.toNat →
    t.memory (w + BitVec.ofNat 64 32) = s.memory (w + BitVec.ofNat 64 32) ∧
    t.memory (MemSafe.rd s.memory (w + BitVec.ofNat 64 32) + BitVec.ofNat 64 24) =
      s.memory (MemSafe.rd s.memory (w + BitVec.ofNat 64 32) + BitVec.ofNat 64 24)

theorem keepStCnt_refl (s : State σ) : KeepStCnt s s :=
  ⟨rfl, fun _ _ _ => ⟨rfl, rfl⟩⟩

theorem keepStCnt_trans {s u t : State σ} (h1 : KeepStCnt s u) (h2 : KeepStCnt u t) : KeepStCnt s t := by
  refine ⟨h2.1.trans h1.1, fun w hw hnn => ?_⟩
  have hwu : gword u (nm "ws") = some w := by unfold gword at hw ⊢; rw [h1.1]; exact hw
  have ⟨hm1a, hm1b⟩ := h1.2 w hw hnn
  have ⟨hm2a, hm2b⟩ := h2.2 w hwu hnn
  refine ⟨hm2a.trans hm1a, ?_⟩
  have hrd : MemSafe.rd u.memory (w + BitVec.ofNat 64 32) = MemSafe.rd s.memory (w + BitVec.ofNat 64 32) := by
    unfold MemSafe.rd; rw [hm1a]
  rw [hrd] at hm2b
  exact hm2b.trans hm1b

theorem keepStCnt_stCnt {s t : State σ} (h : KeepStCnt s t) : stCnt t = stCnt s := by
  unfold stCnt
  rw [h.1]
  cases hg : s.globals.lookup (nm "ws") with
  | none => rfl
  | some v =>
    cases v with
    | val wl =>
      cases wl with
      | word w =>
        dsimp only
        split
        · rfl
        · rename_i hge
          have hw : gword s (nm "ws") = some w := by unfold gword; rw [hg]
          have ⟨ha, hb⟩ := h.2 w hw (Nat.not_lt.mp hge)
          have hrd : MemSafe.rd t.memory (w + BitVec.ofNat 64 32) = MemSafe.rd s.memory (w + BitVec.ofNat 64 32) := by
            unfold MemSafe.rd; rw [ha]
          change (MemSafe.rd t.memory (MemSafe.rd t.memory (w + BitVec.ofNat 64 32) + BitVec.ofNat 64 24)).toNat =
            (MemSafe.rd s.memory (MemSafe.rd s.memory (w + BitVec.ofNat 64 32) + BitVec.ofNat 64 24)).toNat
          rw [hrd]
          exact congrArg (fun x => (match x with | .word v => v).toNat) hb
    | rStruct _ => rfl
    | nStruct _ => rfl

theorem keepStCnt_congr {s s' t t' : State σ}
    (hs1 : s'.memory = s.memory) (hs2 : s'.globals = s.globals)
    (ht1 : t'.memory = t.memory) (ht2 : t'.globals = t.globals)
    (h : KeepStCnt s t) : KeepStCnt s' t' := by
  refine ⟨by rw [ht2, hs2]; exact h.1, fun w hw hnn => ?_⟩
  have hws : gword s (nm "ws") = some w := by unfold gword at hw ⊢; rw [← hs2]; exact hw
  have ⟨ha, hb⟩ := h.2 w hws hnn
  rw [ht1, hs1]
  exact ⟨ha, hb⟩

theorem keepStCnt_of_mem_gw {s t : State σ}
    (hm : t.memory = s.memory) (hg : t.globals.lookup (nm "ws") = s.globals.lookup (nm "ws")) :
    KeepStCnt s t :=
  ⟨hg, fun _ _ _ => ⟨congrFun hm _, congrFun hm _⟩⟩

/-- Global `"ws"` is never assigned by any of the 112 functions in `MemSafe.Bal.balFns`. -/
theorem balFns_gw_ws :
    MemSafe.Bal.balFns.all (fun e => gwFreeB (nm "ws") (MemSafe.Bal.balFns.map Prod.fst) e.2.2.1) = true := by
  decide_cbv

private theorem balFns_gw_etr :
    MemSafe.Bal.balFns.all (fun e => gwFreeB (nm "empty_trie_root") (MemSafe.Bal.balFns.map Prod.fst) e.2.2.1) = true := by
  decide_cbv

private theorem balFns_gw_ech :
    MemSafe.Bal.balFns.all (fun e => gwFreeB (nm "empty_code_hash") (MemSafe.Bal.balFns.map Prod.fst) e.2.2.1) = true := by
  decide_cbv

private theorem balFns_gw_is :
    MemSafe.Bal.balFns.all (fun e => gwFreeB (nm "bal_idx_stor") (MemSafe.Bal.balFns.map Prod.fst) e.2.2.1) = true := by
  decide_cbv

theorem funSpec_bal_gw_ws {f : MlS} (hf : (MemSafe.Bal.balFns.map Prod.fst).contains f = true) :
    FunSpec σ guestCtx f (fun _ s _ t => t.globals.lookup (nm "ws") = s.globals.lookup (nm "ws")) := by
  intro vs body callee rs hl s hs hloc r hr
  exact funSpec_gw (g := nm "ws")
    (by rw [guestCtx_code]; exact closed_of_entries (chk := gwFreeB (nm "ws")) MemSafe.Bal.balFns_valid balFns_gw_ws)
    hf vs body callee rs hl s hs hloc r hr

private theorem funSpec_bal_gw_etr_ech {f : MlS} (hf : (MemSafe.Bal.balFns.map Prod.fst).contains f = true) :
    FunSpec σ guestCtx f (fun _ s _ t =>
      t.globals.lookup (nm "empty_trie_root") = s.globals.lookup (nm "empty_trie_root") ∧
      t.globals.lookup (nm "empty_code_hash") = s.globals.lookup (nm "empty_code_hash")) :=
  (funSpec_gw (g := nm "empty_trie_root")
    (by rw [guestCtx_code]; exact closed_of_entries (chk := gwFreeB (nm "empty_trie_root")) MemSafe.Bal.balFns_valid balFns_gw_etr)
    hf).and
  (funSpec_gw (g := nm "empty_code_hash")
    (by rw [guestCtx_code]; exact closed_of_entries (chk := gwFreeB (nm "empty_code_hash")) MemSafe.Bal.balFns_valid balFns_gw_ech)
    hf)

private theorem funSpec_bal_gw_is {f : MlS} (hf : (MemSafe.Bal.balFns.map Prod.fst).contains f = true) :
    FunSpec σ guestCtx f (fun _ s _ t => t.globals.lookup (nm "bal_idx_stor") = s.globals.lookup (nm "bal_idx_stor")) :=
  funSpec_gw (g := nm "bal_idx_stor")
    (by rw [guestCtx_code]; exact closed_of_entries (chk := gwFreeB (nm "bal_idx_stor")) MemSafe.Bal.balFns_valid balFns_gw_is)
    hf

/-- From `G` and `ws = w ≥ nullMax`, both `w + 32` (in `tWSR`) and `T + 24` (in `tHTh32`) lie in `[heapBase, p.hp)`
and inside objects of `Γ` of type `tWSR` / `tHTh32`. -/
theorem ws_st_cells {Γ : Gam} {s : State σ} {p : Ptrs} {w : BitVec 64}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s) (hp : ptrsOf s = some p)
    (hw : gword s (nm "ws") = some w) (hnn : nullMax ≤ w.toNat) :
    (heapBase ≤ (w + BitVec.ofNat 64 32).toNat ∧ (w + BitVec.ofNat 64 32).toNat < p.hp ∧
      (w + BitVec.ofNat 64 32).toNat % 8 = 0 ∧
      ∃ oW ∈ Γ, oW.base = w ∧ oW.ty = tWSR ∧
        oW.lo ≤ (w + BitVec.ofNat 64 32).toNat ∧ (w + BitVec.ofNat 64 32).toNat < oW.hi) ∧
    (let T := MemSafe.rd s.memory (w + BitVec.ofNat 64 32);
      heapBase ≤ (T + BitVec.ofNat 64 24).toNat ∧ (T + BitVec.ofNat 64 24).toNat < p.hp ∧
      (T + BitVec.ofNat 64 24).toNat % 8 = 0 ∧
      ∃ oT ∈ Γ, oT.base = T ∧ oT.ty = tHTh32 ∧
        oT.lo ≤ (T + BitVec.ofNat 64 24).toNat ∧ (T + BitVec.ofNat 64 24).toNat < oT.hi) := by
  obtain ⟨p', hp', hord, hL, -, -, hGl, -⟩ := id hG
  rw [hp] at hp'; cases hp'
  obtain ⟨w', hw', hfW⟩ := hGl (nm "ws") _ Types.gt_ws
  rw [hw] at hw'; cases hw'
  obtain ⟨oW, hoW, hbW, htyW⟩ : ∃ oW ∈ Γ, oW.base = w ∧ oW.ty = tWSR := by
    rcases hfW with hlt | h
    · omega
    · exact h
  have hWS4 : (guestC.ty tWSR).slot 4 = .ptr tHTh32 := by decide
  have hTfits := MemSafe.Dn.ws_tab_fits Types.gt_ws hWS4 hG hw hnn
  obtain ⟨oT, hoT, hbT, htyT⟩ := hTfits
  constructor
  · have hszW : 40 ≤ oW.size := by
      have := (hL.1 oW hoW).2.2.2.1; rw [htyW] at this; exact le_trans (by decide) this
    have hsl4 : oW.HasSlot 4 := by unfold Obj.HasSlot; omega
    have hcel4 : oW.cell 4 = w + BitVec.ofNat 64 32 := by unfold Obj.cell; rw [hbW]
    obtain ⟨hc48, hc4lo, hc4hi⟩ := HtabEntries.cell_lay hord hL hoW hsl4
    rw [hcel4] at hc48 hc4lo hc4hi
    have hlive := (hL.1 oW hoW).2.2.2.2
    have hreg : (guestC.ty oW.ty).region = .heap := by rw [htyW]; decide
    rw [hreg] at hlive; simp only [Region.Live, Obj.lo, Obj.hi] at hlive hc48 hc4lo hc4hi ⊢
    have hW8 := (hL.1 oW hoW).1; unfold Obj.lo at hW8
    exact ⟨by omega, by omega, by omega, oW, hoW, hbW, htyW, hc4lo, hc4hi⟩
  · dsimp only
    have hszT : 32 ≤ oT.size := by
      have := (hL.1 oT hoT).2.2.2.1; rw [htyT] at this; exact le_trans (by decide) this
    have hsl3 : oT.HasSlot 3 := by unfold Obj.HasSlot; omega
    have hcel3 : oT.cell 3 = MemSafe.rd s.memory (w + BitVec.ofNat 64 32) + BitVec.ofNat 64 24 := by
      unfold Obj.cell; rw [hbT]
    obtain ⟨hc38, hc3lo, hc3hi⟩ := HtabEntries.cell_lay hord hL hoT hsl3
    rw [hcel3] at hc38 hc3lo hc3hi
    have hlive := (hL.1 oT hoT).2.2.2.2
    have hreg : (guestC.ty oT.ty).region = .heap := by rw [htyT]; decide
    rw [hreg] at hlive; simp only [Region.Live, Obj.lo, Obj.hi] at hlive hc38 hc3lo hc3hi ⊢
    have hT8 := (hL.1 oT hoT).1; unfold Obj.lo at hT8
    exact ⟨by omega, by omega, by omega, oT, hoT, hbT, htyT, hc3lo, hc3hi⟩

/-- Universal `KeepStCnt` from `ModifiesOnly R`: just show `R` misses every aligned cell in `[heapBase, p.hp)`
lying in a `tWSR` or `tHTh32` object of `Γ`. -/
theorem keepStCnt_of_mod {Γ : Gam} {s t : State σ} {p : Ptrs} {R : BitVec 64 → Prop}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s) (hp : ptrsOf s = some p)
    (hg : t.globals.lookup (nm "ws") = s.globals.lookup (nm "ws"))
    (hmod : MemSafe.ModifiesOnly R s.memory t.memory)
    (hdisj : ∀ a : BitVec 64, heapBase ≤ a.toNat → a.toNat < p.hp → a.toNat % 8 = 0 →
      (∃ o ∈ Γ, o.lo ≤ a.toNat ∧ a.toNat < o.hi ∧ (o.ty = tWSR ∨ o.ty = tHTh32)) → ¬ R a) :
    KeepStCnt s t := by
  refine ⟨hg, fun w hw hnn => ?_⟩
  obtain ⟨⟨h1, h2, h3, oW, hoW, -, htyW, hloW, hhiW⟩, ⟨h4, h5, h6, oT, hoT, -, htyT, hloT, hhiT⟩⟩ :=
    ws_st_cells hG hp hw hnn
  exact ⟨hmod _ (hdisj _ h1 h2 h3 ⟨oW, hoW, hloW, hhiW, Or.inl htyW⟩),
         hmod _ (hdisj _ h4 h5 h6 ⟨oT, hoT, hloT, hhiT, Or.inr htyT⟩)⟩

/-- Step version of `keepStCnt_of_mod`: if `KeepStCnt s0 u` already holds, and `u → t` preserves
global `ws` and only modifies cells outside the `tWSR`/`tHTh32` objects of `Γ` (at `s0`),
then `KeepStCnt s0 t`! -/
theorem keepStCnt_step_mod {Γ : Gam} {p : Ptrs} {s0 u t : State σ} {R : BitVec 64 → Prop}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s0) (hp : ptrsOf s0 = some p)
    (hk : KeepStCnt s0 u)
    (hgw : t.globals.lookup (nm "ws") = s0.globals.lookup (nm "ws"))
    (hmod : MemSafe.ModifiesOnly R u.memory t.memory)
    (hmiss : ∀ a : BitVec 64, heapBase ≤ a.toNat → a.toNat < p.hp → a.toNat % 8 = 0 →
      (∃ o ∈ Γ, o.lo ≤ a.toNat ∧ a.toNat < o.hi ∧ (o.ty = tWSR ∨ o.ty = tHTh32)) → ¬ R a) :
    KeepStCnt s0 t := by
  refine ⟨hgw, fun w hw hnn => ?_⟩
  obtain ⟨⟨c1, c2, c3, oW, hoW, -, htyW, hloW, hhiW⟩, ⟨d1, d2, d3, oT, hoT, -, htyT, hloT, hhiT⟩⟩ :=
    ws_st_cells hG hp hw hnn
  have ⟨hka, hkb⟩ := hk.2 w hw hnn
  exact ⟨(hmod _ (hmiss _ c1 c2 c3 ⟨oW, hoW, hloW, hhiW, Or.inl htyW⟩)).trans hka,
         (hmod _ (hmiss _ d1 d2 d3 ⟨oT, hoT, hloT, hhiT, Or.inr htyT⟩)).trans hkb⟩

/-- Any transition keeping all cells in `[heapBase, p.hp)` and global `ws` preserves `stCnt`. -/
theorem keepStCnt_of_below {Γ : Gam} {s t : State σ} {p : Ptrs}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s) (hp : ptrsOf s = some p)
    (hg : t.globals.lookup (nm "ws") = s.globals.lookup (nm "ws"))
    (hkeep : ∀ a : BitVec 64, heapBase ≤ a.toNat → a.toNat < p.hp → t.memory a = s.memory a) :
    KeepStCnt s t := by
  refine ⟨hg, fun w hw hnn => ?_⟩
  obtain ⟨⟨h1, h2, -⟩, ⟨h4, h5, -⟩⟩ := ws_st_cells hG hp hw hnn
  exact ⟨hkeep _ h1 h2, hkeep _ h4 h5⟩

/-- No cell of an object `y ∈ Γ` with `y.ty ≠ tWSR ∧ y.ty ≠ tHTh32` can equal a `tWSR`/`tHTh32` cell. -/
theorem not_in_other_obj {Γ : Gam} {p : Ptrs} (hL : Layout guestC p Γ)
    {y : Obj} (hy : y ∈ Γ) (hyW : y.ty ≠ tWSR) (hyT : y.ty ≠ tHTh32)
    {a : BitVec 64} (ho : ∃ o ∈ Γ, o.lo ≤ a.toNat ∧ a.toNat < o.hi ∧ (o.ty = tWSR ∨ o.ty = tHTh32)) :
    ¬ (y.lo ≤ a.toNat ∧ a.toNat < y.hi) := by
  rintro ⟨h1, h2⟩
  obtain ⟨o, ho', h3, h4, hty⟩ := ho
  have heq : y = o := gam_eq (gamOK_of_layout hL) hy ho' h1 h2 h3 h4
  subst heq
  rcases hty with h | h <;> [exact hyW h; exact hyT h]

/-- `Overlap b n a` inside an object `y ∈ Γ` (`y.ty ≠ tWSR, tHTh32`) misses `tWSR`/`tHTh32` cells. -/
theorem not_overlap_other_obj {Γ : Gam} {p : Ptrs} (hL : Layout guestC p Γ)
    {y : Obj} (hy : y ∈ Γ) (hyW : y.ty ≠ tWSR) (hyT : y.ty ≠ tHTh32)
    {b n : Nat} (hb1 : y.lo ≤ b) (hb2 : b + n ≤ y.hi)
    {a : BitVec 64} (ho : ∃ o ∈ Γ, o.lo ≤ a.toNat ∧ a.toNat < o.hi ∧ (o.ty = tWSR ∨ o.ty = tHTh32)) :
    ¬ Overlap b n a := by
  rintro ⟨ha8, ha1, ha2⟩
  have hy8 := (hL.1 y hy).1
  have hsz8 := (hL.1 y hy).2.1
  refine not_in_other_obj hL hy hyW hyT ho ⟨?_, ?_⟩
  · unfold Obj.lo at *; omega
  · unfold Obj.hi Obj.lo at *; omega

/-- Any cell in `TableRegion s.memory oB.base` where `oB ∈ Γ`, `hkOf oB.ty = .tab`, `oB.ty ≠ tHTh32`
cannot equal a `tWSR`/`tHTh32` cell! -/
theorem not_tabReg_other {Γ : Gam} {s : State σ} {p : Ptrs}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s) (hp : ptrsOf s = some p)
    {oB : Obj} (hoB : oB ∈ Γ) (hkB : hkOf oB.ty = .tab) (hneB : oB.ty ≠ tHTh32)
    {a : BitVec 64} (ho : ∃ o ∈ Γ, o.lo ≤ a.toNat ∧ a.toNat < o.hi ∧ (o.ty = tWSR ∨ o.ty = tHTh32)) :
    ¬ TableRegion s.memory oB.base a := by
  intro htr
  obtain ⟨p', hp', -, hL, -, -, -, hW⟩ := id hG
  rw [hp] at hp'; cases hp'
  have htw := (htabHooks_guestR (σ := σ)).get Γ s oB hkB (hW oB hoB)
  obtain ⟨x, hx, howns, -, x1, x2⟩ := tab_obj htw hkB htr
  obtain ⟨o, ho', h3, h4, hty⟩ := ho
  have heq : x = o := gam_eq (gamOK_of_layout hL) hx ho' x1 x2 h3 h4
  subst heq
  rcases howns with hbase | hown | ⟨hhtas, -⟩
  · have heqB : x = oB := by
      have hpos := (hL.1 oB hoB).2.2.1
      have hposX := (hL.1 x hx).2.2.1
      exact gam_eq (gamOK_of_layout hL) hx hoB
        (by exact le_rfl) (by simp only [Obj.hi, Obj.lo]; omega)
        (by simp only [Obj.lo]; rw [hbase]) (by simp only [Obj.hi, Obj.lo]; rw [hbase]; omega)
    subst heqB
    rcases hty with h | h
    · rw [h] at hkB; revert hkB; decide
    · exact hneB h
  · have hge : ownBase ≤ x.ty := by rw [hown]; unfold tOwn; omega
    rcases hty with h | h
    · rw [h] at hge; revert hge; decide
    · rw [h] at hge; revert hge; decide
  · rcases hty with h | h
    · rw [h] at hhtas; revert hhtas; decide
    · rw [h] at hhtas; revert hhtas; decide

/-- Helper: `htab_set(oB.base, key, val)` where `oB.ty ≠ tHTh32` and `KeyOut` holds preserves `stCnt`! -/
theorem htab_set_keep_stCnt_keyOut :
    FunSpec σ guestCtx (nm "htab_set") (fun vs s r t =>
      ∀ Γ p oB key val, vs = [.val (.word oB.base), .val (.word key), .val (.word val)] →
        G guestC (guestHooksR (σ := σ)) Γ s → ptrsOf s = some p →
        oB ∈ Γ → hkOf oB.ty = .tab → oB.ty ≠ tHTh32 →
        MemSafe.HtabEntries.KeyOut s oB.base key (hdr s.memory oB.base 0).toNat p.hp →
        ∀ v, r = .returned v → KeepStCnt s t) := by
  refine FunSpec.mono ((setSpecK (σ := σ) guestCtx_code).and
    (funSpec_bal_gw_ws (by decide_cbv))) fun vs s r t ⟨hset, hgw⟩ => ?_
  intro Γ p oB key val hvs hG hp hoB hkB hneB ⟨hkw, hkout⟩ v hv
  obtain ⟨p', hp', hord, hL, -, -, -, hW⟩ := id hG
  rw [hp] at hp'; cases hp'
  have htw := (htabHooks_guestR (σ := σ)).get Γ s oB hkB (hW oB hoB)
  obtain ⟨H0, F0, S0, hH0, -, -, hp_eq⟩ := AllocImpl.ptrsOf_some hp
  have hph : p.hp = H0.toNat := by rw [hp_eq]
  have hrout := reg_out_free hord hL htw hkB
  have hpost := hset oB.base key val H0 hvs htw.2.2.1 (AllocImpl.lookup_of_gword hH0)
    (by rw [← hph]; exact hord.2.1) (by rw [← hph]; exact hord.2.2.2.2.2.1)
    (fun a ha => by rw [← hph]; exact hrout a ha)
    hkw
    (fun a h1 h2 => by rw [← hph]; exact hkout a h1 h2) v hv
  obtain ⟨-, -, -, H1, -, -, -, -, hmod, -, -⟩ := hpost.1
  refine keepStCnt_of_mod hG hp hgw hmod fun a _ hlt _ ho hrf => ?_
  rcases hrf with htr | ⟨hf1, -⟩
  · exact not_tabReg_other hG hp hoB hkB hneB ho htr
  · omega

/-- Helper: `htab_set(oB.base, key, val)` where `oB.ty ≠ tHTh32` and `BufOK Γ p key.toNat kl` preserves `stCnt`! -/
theorem htab_set_keep_stCnt :
    FunSpec σ guestCtx (nm "htab_set") (fun vs s r t =>
      ∀ Γ p oB key val, vs = [.val (.word oB.base), .val (.word key), .val (.word val)] →
        G guestC (guestHooksR (σ := σ)) Γ s → ptrsOf s = some p →
        oB ∈ Γ → hkOf oB.ty = .tab → oB.ty ≠ tHTh32 →
        BufOK guestC Γ p key.toNat (hdr s.memory oB.base 0).toNat →
        ∀ v, r = .returned v → KeepStCnt s t) := by
  refine FunSpec.mono htab_set_keep_stCnt_keyOut fun vs s r t h => ?_
  intro Γ p oB key val hvs hG hp hoB hkB hneB hbuf v hv
  obtain ⟨p', hp', hord, hL, -, -, -, hW⟩ := id hG
  rw [hp] at hp'; cases hp'
  have htw := (htabHooks_guestR (σ := σ)).get Γ s oB hkB (hW oB hoB)
  exact h Γ p oB key val hvs hG hp hoB hkB hneB (buf_out hord hL htw hkB key.isLt hbuf) v hv

/-- Helper: `htab_del(oB.base, key)` where `oB.ty ≠ tHTh32` preserves `stCnt`! -/
theorem htab_del_keep_stCnt :
    FunSpec σ guestCtx (nm "htab_del") (fun vs s r t =>
      ∀ Γ p oB key, vs = [.val (.word oB.base), .val (.word key)] →
        G guestC (guestHooksR (σ := σ)) Γ s → ptrsOf s = some p →
        oB ∈ Γ → hkOf oB.ty = .tab → oB.ty ≠ tHTh32 →
        ∀ v, r = .returned v → KeepStCnt s t) := by
  refine FunSpec.mono ((delSpecGen (σ := σ) guestCtx_code).and
    (funSpec_bal_gw_ws (by decide_cbv))) fun vs s r t ⟨hdel, hgw⟩ => ?_
  intro Γ p oB key hvs hG hp hoB hkB hneB v hv
  obtain ⟨p', hp', -, -, -, -, -, hW⟩ := id hG
  rw [hp] at hp'; cases hp'
  have htw := (htabHooks_guestR (σ := σ)).get Γ s oB hkB (hW oB hoB)
  obtain ⟨-, -, -, hmod, -, -⟩ := hdel oB.base key hvs htw.2.2.1 v hv
  exact keepStCnt_of_mod hG hp hgw hmod fun a _ _ _ ho htr => not_tabReg_other hG hp hoB hkB hneB ho htr

/-! ## 2. Pure-memory closed set (`pureBalFns`, 12 functions, 0 stores) -/

def pureBalFns : EntryList :=
  [fnEntry Guest.Software.guestFn_heap_mark,
   fnEntry Guest.Software.guestFn_heap_release,
   fnEntry Guest.Software.guestFn_memeq,
   fnEntry Guest.Software.guestFn_bswap64,
   fnEntry Guest.Software.guestFn_u256_eq,
   fnEntry Guest.Software.guestFn_u256_from_be,
   fnEntry Guest.Software.guestFn_htab_find_leaf,
   fnEntry Guest.Software.guestFn_htab_get,
   fnEntry Guest.Software.guestFn_htab_item,
   fnEntry Guest.Software.guestFn_mpt_fail,
   fnEntry Guest.Software.guestFn_trie_walk,
   fnEntry Guest.Software.guestFn_stor_lookup]

def pureBalNames : List MlS := pureBalFns.map Prod.fst

private theorem pureBalFns_valid : ∀ e ∈ pureBalFns, guestCode e.1 = some e.2 := by
  intro e he
  simp only [pureBalFns, List.mem_cons, List.not_mem_nil, or_false] at he
  rcases he with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 8) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 9) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 18) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 23) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 45) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 86) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 131) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 132) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 143) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 246) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 266) (by decide)) ⟨_, rfl⟩
  · exact entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 377) (by decide)) ⟨_, rfl⟩

private theorem pureBalFns_mw :
    pureBalFns.all (fun e => mwFreeB pureBalNames e.2.2.1) = true := by decide_cbv

private theorem pureBalFns_gw_ws :
    pureBalFns.all (fun e => gwFreeB (nm "ws") pureBalNames e.2.2.1) = true := by decide_cbv

theorem pure_mw {f : MlS} (hf : pureBalNames.contains f = true) :
    FunSpec σ guestCtx f (fun _ s _ t => t.memory = s.memory) :=
  funSpec_mw (by rw [guestCtx_code]; exact closed_of_entries (chk := mwFreeB) pureBalFns_valid pureBalFns_mw) hf

theorem pure_keep_stCnt {f : MlS} (hf : pureBalNames.contains f = true) :
    FunSpec σ guestCtx f (fun _ s _ t => KeepStCnt s t) :=
  FunSpec.mono ((pure_mw hf).and
    (funSpec_gw (g := nm "ws")
      (by rw [guestCtx_code]; exact closed_of_entries (chk := gwFreeB (nm "ws")) pureBalFns_valid pureBalFns_gw_ws) hf))
    (fun _ _ _ _ ⟨hm, hg⟩ => keepStCnt_of_mem_gw hm hg)

/-! ## 3. `trie_lookup`, `ws_account_leaf`, `decode_account_from_leaf`, `ws_storage_root_of`, `wgsSuf` -/

/-- `trie_lookup` modifies only `Overlap O 64` (where `mpt_nib_scratch = O`) and keeps `ws` global! -/
theorem tl_mod :
    FunSpec σ guestCtx (nm "trie_lookup") (fun _ s r t =>
      ∀ O : BitVec 64, gword s (nm "mpt_nib_scratch") = some O → O.toNat + 64 ≤ MemSafe.scratchEnd →
        ∀ v, r = .returned v →
          t.globals.lookup (nm "ws") = s.globals.lookup (nm "ws") ∧
          MemSafe.ModifiesOnly (Overlap O.toNat 64) s.memory t.memory) := by
  intro vs body callee rs hl s0 hs0 hloc r hr O hO_gw hOse v hv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, hsa, hsb, hlA, hlB⟩ :=
    Spec.lookupCode_two MemSafe.Loc.code_trie_lookup (by decide) hl
  obtain ⟨A, rfl⟩ := val_of_shapeEq_one hsa
  obtain ⟨B, rfl⟩ := val_of_shapeEq_one hsb
  have hOgl : s0.globals.lookup (nm "mpt_nib_scratch") = some (.val (.word O)) := AllocImpl.lookup_of_gword hO_gw
  have hlk : s0.locals.lookup (nm "key_hash32") = some (.val (.word B)) := by rw [hloc]; exact hlB
  have H : Hoare σ guestCtx (fun u => u = s0) MemSafe.Loc.tlBody
      (fun r' t' => ∀ v', r' = some (.returned v') →
        t'.globals.lookup (nm "ws") = s0.globals.lookup (nm "ws") ∧
        MemSafe.ModifiesOnly (Overlap O.toNat 64) s0.memory t'.memory) := by
    unfold MemSafe.Loc.tlBody
    refine hoare_seq (R := fun r' t' => r' = none ∧ t'.globals = s0.globals ∧
        MemSafe.ModifiesOnly (Overlap O.toNat 64) s0.memory t'.memory)
      ?_ (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_callD (MemSafe.Helpers.foot_key_to_nibbles guestCtx_code) fun u _ hu vs1 hvs1 callee1 w st1 hfoot _ => ?_
      subst hu
      rw [evs_cons (ev_lw hlk) (evs_cons (ev_cw _ 32) (evs_cons (by rw [Spec.ev_gv]; exact hOgl) evs_nil))] at hvs1
      cases hvs1
      have h32 : (BitVec.ofNat 64 32).toNat = 32 := by decide
      have hbp : MemSafe.Helpers.BufPre2 2 1 [.val (.word B), .val (.word (BitVec.ofNat 64 32)), .val (.word O)] :=
        ⟨O, BitVec.ofNat 64 32, rfl, rfl, Or.inr (by omega)⟩
      obtain ⟨hg1, hm1⟩ := hfoot (by simp [Good]) hbp
      refine ⟨rfl, hg1, fun a ha => hm1 a ?_⟩
      rintro ⟨D, N', hD, hN', hov⟩
      simp [argW, MemSafe.wordOf] at hD hN'; subst hD hN'
      rw [show 2 * (BitVec.ofNat 64 32).toNat = 64 by decide] at hov
      exact ha hov
    · refine hoare_pre (P := fun t' => t'.globals = s0.globals ∧
          MemSafe.ModifiesOnly (Overlap O.toNat 64) s0.memory t'.memory)
        ?_ (fun _ _ h => h.2)
      refine hoare_tailCall ((pure_mw (by decide_cbv)).and (funSpec_bal_gw_ws (by decide_cbv)))
        fun u _ ⟨hg1, hm1⟩ _ _ _ _ st2 ⟨hm2, hgw2⟩ _ _ _ =>
        ⟨by change st2.globals.lookup _ = _; rw [hgw2]; change u.globals.lookup _ = _; rw [hg1],
         fun a ha => (congrFun hm2 a).trans (hm1 a ha)⟩
  have hres := H s0 hs0 rfl (by rw [hr, hv]; trivial)
  rw [hr, hv] at hres
  exact hres v rfl

/-- `ws_account_leaf` modifies only `KIn ks kp`, `Overlap O 64`, or cells `≥ p.hp`, and keeps `ws` global! -/
theorem leaf_mod :
    FunSpec σ guestCtx (nm "ws_account_leaf") (fun _ s r t =>
      ∀ (p : Ptrs) (ks kp O : BitVec 64), ptrsOf s = some p → p.Ordered →
        Spec.Mpt.Leaves.KOK s ks kp → gword s (nm "mpt_nib_scratch") = some O →
        O.toNat + 64 ≤ MemSafe.scratchEnd →
        ∀ v, r = .returned v →
          t.globals.lookup (nm "ws") = s.globals.lookup (nm "ws") ∧
          (∃ p', ptrsOf t = some p' ∧ p'.Ordered ∧ p.hp ≤ p'.hp) ∧
          MemSafe.ModifiesOnly (fun a => Spec.Mpt.Leaves.KIn ks kp a ∨ Overlap O.toNat 64 a ∨ p.hp ≤ a.toNat)
            s.memory t.memory) := by
  intro vs body callee rs hl s0 hs0 hloc r hr p ks kp O hp hord hK hO_gw hOse v hv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, rfl, hsA, hlA⟩ := Spec.lookupCode_one MemSafe.Loc.code_ws_account_leaf hl
  obtain ⟨A, rfl⟩ := val_of_shapeEq_one hsA
  have hA0 : s0.locals.lookup (nm "addr") = some (.val (.word A)) := by rw [hloc]; exact hlA
  have hE62 : MemSafe.heapEnd < 2 ^ 62 := by decide
  have H : Hoare σ guestCtx (fun u => u = s0) MemSafe.Loc.leafBody
      (fun r' t' => ∀ v', r' = some (.returned v') →
        t'.globals.lookup (nm "ws") = s0.globals.lookup (nm "ws") ∧
        (∃ p', ptrsOf t' = some p' ∧ p'.Ordered ∧ p.hp ≤ p'.hp) ∧
        MemSafe.ModifiesOnly (fun a => Spec.Mpt.Leaves.KIn ks kp a ∨ Overlap O.toNat 64 a ∨ p.hp ≤ a.toNat)
          s0.memory t'.memory) := by
    unfold MemSafe.Loc.leafBody
    refine hoare_decCallS (MemSafe.markSpec'_heap_mark guestCtx_code) fun u0 _ hu0 vs0 hvs0 callee0 vm st0 hRm _ _ => ?_
    rcases hu0.symm with rfl; rw [evs_nil] at hvs0; cases hvs0
    obtain ⟨hm0, hg0, hmark0⟩ := hRm (by simp [Good]) rfl
    obtain ⟨H0, -, -, hH0, -, -, -⟩ := AllocImpl.ptrsOf_some hp
    have hvm : vm = .val (.word H0) := by
      have h1 := hmark0 vm rfl
      have h2 := AllocImpl.lookup_of_gword hH0
      change s0.globals.lookup gHeap = some vm at h1
      rw [h2] at h1; exact Option.some.inj h1.symm
    subst hvm
    have hp0' : ptrsOf st0 = some p := (Spec.Mpt.ptrsOf_frame hg0).trans hp
    set u1 := setVarHOLFinite (nm "mark") (.val (.word H0)) { st0 with locals := s0.locals }
    have hA1 : u1.locals.lookup (nm "addr") = some (.val (.word A)) := by rw [lk_set_ne _ _ (by decide)]; exact hA0
    have hmk1 : u1.locals.lookup (nm "mark") = some (.val (.word H0)) := lk_set_self _ _ _
    refine hoare_decCallS (MemSafe.allocSpec_alloc guestCtx_code) fun u1' _ hu1' vs1 hvs1 callee1 vh st1 hRa _ _ => ?_
    rcases hu1'.symm with rfl; rw [evs_cons (ev_cw _ 32) evs_nil] at hvs1; cases hvs1
    obtain ⟨hm1, hg1, p1, hp1, hord1, hmono1, hq1⟩ := hRa (by simp [Good]) _ p rfl hp0' hord
    obtain ⟨H, rfl, hH8, ⟨hH1, hH2⟩, hHfree⟩ := hq1 _ rfl
    have h32 : (BitVec.ofNat 64 32).toNat = 32 := by decide
    rw [h32] at hH2 hHfree
    have hpH : p.hp ≤ H.toNat := by
      by_contra hlt; exact hHfree H.toNat le_rfl (by omega) (Or.inl ⟨hH1, by omega⟩)
    set u2 := setVarHOLFinite (nm "h") (.val (.word H)) { st1 with locals := u1.locals }
    have hA2 : u2.locals.lookup (nm "addr") = some (.val (.word A)) := by rw [lk_set_ne _ _ (by decide)]; exact hA1
    have hH2l : u2.locals.lookup (nm "h") = some (.val (.word H)) := lk_set_self _ _ _
    have hmk2 : u2.locals.lookup (nm "mark") = some (.val (.word H0)) := by rw [lk_set_ne _ _ (by decide)]; exact hmk1
    have hg10 : ∀ g, g ≠ gHeap → st1.globals.lookup g = s0.globals.lookup g := fun g hgn => by
      have := hg1 g hgn; change st1.globals.lookup g = st0.globals.lookup g at this; rw [this, hg0]; rfl
    refine hoare_seq (R := fun r' t' => r' = none ∧ t'.locals = u2.locals ∧ ptrsOf t' = some p1 ∧
        (∀ g, g ≠ gHeap → t'.globals.lookup g = s0.globals.lookup g) ∧
        MemSafe.ModifiesOnly (fun a => Spec.Mpt.Leaves.KIn ks kp a ∨ Overlap H.toNat 32 a) s0.memory t'.memory)
      ?_ (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_callD (Spec.Mpt.Leaves.ret_keccak256 guestCtx_code Helpers.alignedDom_guestCtx
        Spec.Mpt.Leaves.domTop_guestCtx) fun u2' _ hu2' vs2 hvs2 callee2 v2 st2 hRk _ => ?_
      rcases hu2'.symm with rfl
      rw [evs_cons (ev_lw hA2) (evs_cons (ev_cw _ 20) (evs_cons (ev_lw hH2l) evs_nil))] at hvs2
      cases hvs2
      have hK2 : Spec.Mpt.Leaves.KOK (u2.callEntryStateHOLFinite callee2) ks kp :=
        ⟨by unfold gword; dsimp only [u2, callEntryStateHOLFinite, setVarHOLFinite]; rw [hg10 Spec.Mpt.gKst (by decide)]; exact hK.1,
         by unfold gword; dsimp only [u2, callEntryStateHOLFinite, setVarHOLFinite]; rw [hg10 Spec.Mpt.gKpad (by decide)]; exact hK.2.1, hK.2.2⟩
      obtain ⟨hg2, hmod2⟩ := hRk _ rfl A (BitVec.ofNat 64 20) H ks kp rfl hK2 (by have := hord1.2.1; omega)
      refine ⟨rfl, rfl, (Spec.Mpt.ptrsOf_frame hg2).trans hp1,
        fun g hgn => by show st2.globals.lookup g = _; rw [hg2]; exact hg10 g hgn,
        fun a ha => by show st2.memory a = s0.memory a; rw [hmod2 a ha, show (u2.callEntryStateHOLFinite callee2).memory = s0.memory from hm1.trans hm0]⟩
    · refine hoare_pre (P := fun t' => t'.locals = u2.locals ∧ ptrsOf t' = some p1 ∧
          (∀ g, g ≠ gHeap → t'.globals.lookup g = s0.globals.lookup g) ∧
          MemSafe.ModifiesOnly (fun a => Spec.Mpt.Leaves.KIn ks kp a ∨ Overlap H.toNat 32 a) s0.memory t'.memory)
        ?_ (fun _ _ h => h.2)
      refine hoare_decCallS (tl_mod.and (MemSafe.Loc.tl_keep guestCtx_code))
        fun u3 _ ⟨hl3, hp3, hg3, hmod3⟩ vs3 hvs3 callee3 v3 st3 ⟨htl, htl_ptrs⟩ _ _ => ?_
      have hO3 : gword (u3.callEntryStateHOLFinite callee3) (nm "mpt_nib_scratch") = some O := by
        unfold gword; dsimp only [callEntryStateHOLFinite]; rw [hg3 (nm "mpt_nib_scratch") (by decide)]; exact hO_gw
      obtain ⟨hgw_tl, hmod_tl⟩ := htl O hO3 hOse v3 rfl
      set u4 := setVarHOLFinite (nm "r") v3 { st3 with locals := u3.locals }
      have hmk4 : u4.locals.lookup (nm "mark") = some (.val (.word H0)) := by rw [lk_set_ne _ _ (by decide), hl3]; exact hmk2
      refine hoare_seq (R := fun r' t' => r' = none ∧
          t'.globals.lookup (nm "ws") = s0.globals.lookup (nm "ws") ∧
          (∃ p', ptrsOf t' = some p' ∧ p'.Ordered ∧ p.hp ≤ p'.hp) ∧
          MemSafe.ModifiesOnly (fun a => Spec.Mpt.Leaves.KIn ks kp a ∨ Overlap O.toNat 64 a ∨ p.hp ≤ a.toNat)
            s0.memory t'.memory)
        ?_ (fun _ _ _ hr' _ h => absurd h.1 hr')
        (hoare_pre (hoare_return fun t' _ h _ _ _ _ => h) (fun _ _ h => h.2))
      refine hoare_callD (MemSafe.releaseSpec_heap_release guestCtx_code)
        fun u4' _ hu4' vs4 hvs4 callee4 v4 st4 hRrel _ => ?_
      rcases hu4'.symm with rfl
      rw [evs_cons (ev_lw hmk4) evs_nil] at hvs4; cases hvs4
      obtain ⟨hm4, hrel4, hg4⟩ := hRrel (by simp [Good]) H0 rfl
      have hp_st3 : ptrsOf st3 = some p1 := htl_ptrs.trans hp3
      have hp4 : ptrsOf st4 = some p := by
        obtain ⟨H0', F0', S0', hH0', hF0', hS0', hp_e⟩ := AllocImpl.ptrsOf_some hp
        obtain ⟨H1', F1', S1', -, hF1', hS1', hp1_e⟩ := AllocImpl.ptrsOf_some hp_st3
        have hF_eq : F1' = F0' := by
          have hf_u3 : gword u3 gFrame = some F0' := by unfold gword; rw [hg3 gFrame (by decide)]; exact hF0'
          have hfp_eq : p1.fp = p.fp := by
            obtain ⟨Hp, Fp, Sp, hHp, hFp, hSp, hpe⟩ := AllocImpl.ptrsOf_some hp3
            rw [hf_u3] at hFp; cases hFp; rw [hpe, hp_e]
          have h1 : F1'.toNat = p1.fp := by rw [hp1_e]
          have h2 : F0'.toNat = p.fp := by rw [hp_e]
          exact BitVec.eq_of_toNat_eq (by omega)
        have hS_eq : S1' = S0' := by
          have hs_u3 : gword u3 gScratch = some S0' := by unfold gword; rw [hg3 gScratch (by decide)]; exact hS0'
          have hsp_eq : p1.sp = p.sp := by
            obtain ⟨Hp, Fp, Sp, hHp, hFp, hSp, hpe⟩ := AllocImpl.ptrsOf_some hp3
            rw [hs_u3] at hSp; cases hSp; rw [hpe, hp_e]
          have h1 : S1'.toNat = p1.sp := by rw [hp1_e]
          have h2 : S0'.toNat = p.sp := by rw [hp_e]
          exact BitVec.eq_of_toNat_eq (by omega)
        have hF4 : gword st4 gFrame = some F0' := by
          unfold gword; rw [hg4 gFrame (by decide)]; dsimp only [u4, callEntryStateHOLFinite, setVarHOLFinite]
          rw [← hF_eq]; exact hF1'
        have hS4 : gword st4 gScratch = some S0' := by
          unfold gword; rw [hg4 gScratch (by decide)]; dsimp only [u4, callEntryStateHOLFinite, setVarHOLFinite]
          rw [← hS_eq]; exact hS1'
        have hH4 : gword st4 gHeap = some H0 := by unfold gword; rw [hrel4]
        have hHH : H0 = H0' := by unfold gword at hH0 hH0'; rw [hH0'] at hH0; exact Option.some.inj hH0.symm
        unfold ptrsOf; rw [hH4, hF4, hS4, hHH, hp_e]
      refine ⟨rfl, ?_, ⟨p, hp4, hord, le_rfl⟩, fun a ha => ?_⟩
      · show st4.globals.lookup (nm "ws") = s0.globals.lookup (nm "ws")
        rw [hg4 (nm "ws") (by decide)]; change st3.globals.lookup (nm "ws") = _
        rw [hgw_tl]; exact hg3 (nm "ws") (by decide)
      · show st4.memory a = s0.memory a
        rw [hm4]; change st3.memory a = s0.memory a
        rw [hmod_tl a (fun h => ha (Or.inr (Or.inl h)))]
        refine hmod3 a ?_
        rintro (hk | ⟨ha8, ha1, -⟩)
        · exact ha (Or.inl hk)
        · exact ha (Or.inr (Or.inr (by omega)))
  have hres := H s0 hs0 rfl (by rw [hr, hv]; trivial)
  rw [hr, hv] at hres
  exact hres v rfl

/-- Helper: `daMid` keeps every cell `a ∈ [heapBase, p0.hp)` when `acct_out = A ≥ p0.hp`, `A + 56 ≤ heapEnd`,
`f1`/`f2`/`f3` are 4-word structs, and `empty_trie_root`/`empty_code_hash` are words in `u.globals`. -/
private theorem daMid_keep_below {M0 : MemSafe.Mem} {p0 : Ptrs} {A : BitVec 64} {G0 : MemSafe.Loc.Locs}
    (hp0A : p0.hp ≤ A.toNat) (hA56 : A.toNat + 56 ≤ MemSafe.heapEnd)
    (hGW0 : MemSafe.Loc.GWg G0) :
    Hoare σ guestCtx
      (fun u => u.locals.lookup (nm "acct_out") = some (.val (.word A)) ∧
        u.globals = G0 ∧
        MemSafe.Loc.W4 (nm "f1") u.locals ∧ MemSafe.Loc.W4 (nm "f2") u.locals ∧
        MemSafe.Loc.W4 (nm "f3") u.locals ∧
        ∀ a : BitVec 64, heapBase ≤ a.toNat → a.toNat < p0.hp → u.memory a = M0 a)
      MemSafe.Integ.daMid
      (fun r' t' => ∀ v', r' = some (.returned v') →
        ∀ a : BitVec 64, heapBase ≤ a.toNat → a.toNat < p0.hp → t'.memory a = M0 a) := by
  have hE62 : MemSafe.heapEnd < 2 ^ 62 := by decide
  have hSE : MemSafe.heapEnd ≤ MemSafe.scratchEnd := by decide
  set K : State σ → Prop := fun u =>
    u.locals.lookup (nm "acct_out") = some (.val (.word A)) ∧
    u.globals = G0 ∧
    MemSafe.Loc.W4 (nm "f1") u.locals ∧ MemSafe.Loc.W4 (nm "f2") u.locals ∧
    MemSafe.Loc.W4 (nm "f3") u.locals ∧
    ∀ a : BitVec 64, heapBase ≤ a.toNat → a.toNat < p0.hp → u.memory a = M0 a
  have hK_set : ∀ {u : State σ} {x : MlS} (hx1 : x ≠ nm "acct_out") (hx2 : x ≠ nm "f1")
      (hx3 : x ≠ nm "f2") (hx4 : x ≠ nm "f3") (v : ValueHOL 64), K u → K (setVarHOLFinite x v u) := by
    intro u x hx1 hx2 hx3 hx4 v ⟨ha, hg, ⟨a1, b1, c1, d1, hf1⟩, ⟨a2, b2, c2, d2, hf2⟩, ⟨a3, b3, c3, d3, hf3⟩, hm⟩
    exact ⟨(lk_set_ne _ _ hx1).trans ha, hg,
      ⟨a1, b1, c1, d1, (lk_set_ne _ _ hx2).trans hf1⟩,
      ⟨a2, b2, c2, d2, (lk_set_ne _ _ hx3).trans hf2⟩,
      ⟨a3, b3, c3, d3, (lk_set_ne _ _ hx4).trans hf3⟩, hm⟩
  have hSt_word : ∀ {u : State σ} {w val : BitVec 64} {mem : MemSafe.Mem},
      p0.hp ≤ w.toNat →
      (∀ a : BitVec 64, heapBase ≤ a.toNat → a.toNat < p0.hp → u.memory a = M0 a) →
      @panMemStoresHOL 64 _ w (flattenHOL (.val (.word val))) u.memaddrs
        (fun y => Classical.propDecidable (u.memaddrs y)) u.memory = some mem →
      ∀ a : BitVec 64, heapBase ≤ a.toNat → a.toNat < p0.hp → mem a = M0 a := by
    intro u w val mem hpw hm hmem a ha1 ha2
    have hfl : flattenHOL (.val (.word val)) = [.word val] := by simp [flattenHOL]
    rw [hfl] at hmem
    obtain ⟨hmod, -⟩ := Helpers.stores_mod hmem
    rw [hmod a]
    · exact hm a ha1 ha2
    · rintro ⟨j, hj, heq⟩
      simp only [List.length_cons, List.length_nil] at hj
      have hj0 : j = 0 := by omega
      subst hj0
      have h0 : w + BitVec.ofNat 64 (8 * 0) = w := by simp
      rw [h0] at heq; subst heq; omega
  have hFld : ∀ (f g : MlS) (o c : Nat), o < 56 →
      (∀ u, K u → MemSafe.Loc.W4 f u.locals) →
      (∃ W : BitVec 64, G0.lookup g = some (.val (.word W))) →
      Hoare σ guestCtx K (MemSafe.Integ.daFld f g o c) (fun r' t' => r' = none ∧ K t') := by
    intro f g o c ho hWf ⟨W, hWg⟩
    unfold MemSafe.Integ.daFld
    refine hoare_ite ?_ ?_
    · refine hoare_store fun u _ ⟨hKu, _⟩ w v mem hw hv hmem => ?_
      rw [ev_add2 (ev_lw hKu.1) (ev_cw _ o)] at hw; cases hw
      rw [Spec.ev_gv, hKu.2.1, hWg] at hv; cases hv
      have hAo : (A + BitVec.ofNat 64 o).toNat = A.toNat + o := by
        rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
      exact ⟨rfl, hKu.1, hKu.2.1, hKu.2.2.1, hKu.2.2.2.1, hKu.2.2.2.2.1,
        hSt_word (by omega) hKu.2.2.2.2.2 hmem⟩
    · refine MemSafe.Loc.hoare_guardK guestCtx_code ?_
      refine hoare_store fun u _ ⟨hKu, _⟩ w v mem hw hv hmem => ?_
      rw [ev_add2 (ev_lw hKu.1) (ev_cw _ o)] at hw; cases hw
      obtain ⟨fa, fb, fc, fd, hfl⟩ := hWf u hKu
      rw [Spec.Mpt.Dec.ev_rfield_w hfl (i := 1) rfl] at hv; cases hv
      have hAo : (A + BitVec.ofNat 64 o).toNat = A.toNat + o := by
        rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
      exact ⟨rfl, hKu.1, hKu.2.1, hKu.2.2.1, hKu.2.2.2.1, hKu.2.2.2.2.1,
        hSt_word (by omega) hKu.2.2.2.2.2 hmem⟩
  unfold MemSafe.Integ.daMid
  refine MemSafe.Loc.hoare_guardK guestCtx_code (MemSafe.Loc.hoare_guardK guestCtx_code ?_)
  refine Spec.Mpt.Leaves.hoare_decL (fun _ _ _ h => h) fun s0 _ hK0 v0 hv0 _ => ?_
  rw [ev_cw] at hv0; cases hv0
  refine hoare_pre (P := fun u => K u ∧ ∃ wn : BitVec 64, u.locals.lookup (nm "nonce") = some (.val (.word wn))) ?_
    (fun t _ ht => by subst ht; exact ⟨hK_set (by decide) (by decide) (by decide) (by decide) _ hK0, _, lk_set_self _ _ _⟩)
  refine Spec.Mpt.Leaves.hoare_decL (fun _ _ _ h => h) fun s1 _ ⟨hK1, wn1, hwn1⟩ v1 hv1 _ => ?_
  rw [ev_cw] at hv1; cases hv1
  refine hoare_pre (P := fun u => K u ∧ ∃ wn : BitVec 64, u.locals.lookup (nm "nonce") = some (.val (.word wn))) ?_
    (fun t _ ht => by subst ht; exact ⟨hK_set (by decide) (by decide) (by decide) (by decide) _ hK1,
      wn1, (lk_set_ne _ _ (by decide)).trans hwn1⟩)
  -- Nonce loop (`daW1` has 0 stores!)
  refine hoare_seq (R := fun r' t' => r' = none ∧ K t' ∧ ∃ wn : BitVec 64, t'.locals.lookup (nm "nonce") = some (.val (.word wn)))
    (MemSafe.Loc.hoare_whileI (fun _ h => h) ?_) (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
  · unfold MemSafe.Integ.daW1
    refine hoare_seq (R := fun r' t' => r' = none ∧ K t' ∧ ∃ wn : BitVec 64, t'.locals.lookup (nm "nonce") = some (.val (.word wn)))
      ?_ (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_assign fun u _ ⟨⟨hKu, _⟩, _⟩ v hv _ => ?_
      obtain ⟨w1, w2, _, _, he⟩ := Spec.Inv.ev_op2_inv hv
      rw [hv] at he
      cases h1 : wordOpHOL .or [w1, w2] with
      | none => rw [h1] at he; cases he
      | some w0 =>
        rw [h1] at he; cases he
        exact ⟨rfl, hK_set (by decide) (by decide) (by decide) (by decide) _ hKu, w0, lk_set_self _ _ _⟩
    · refine hoare_pre (hoare_assign fun u _ ⟨hKu, wn, hwn⟩ v _ _ =>
        ⟨rfl, hK_set (by decide) (by decide) (by decide) (by decide) _ hKu, wn, (lk_set_ne _ _ (by decide)).trans hwn⟩)
        (fun _ _ h => h.2)
  -- Store `nonce` at `acct_out + 0`
  refine hoare_pre (P := fun u => K u ∧ ∃ wn : BitVec 64, u.locals.lookup (nm "nonce") = some (.val (.word wn))) ?_
    (fun _ _ h => h.2)
  refine hoare_seq (R := fun r' t' => r' = none ∧ K t') ?_ (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
  · refine hoare_store fun u _ ⟨hKu, wn, hwn⟩ w v mem hw hv hmem => ?_
    rw [ev_add2 (ev_lw hKu.1) (ev_cw _ 0)] at hw; cases hw
    rw [ev_lw hwn] at hv; cases hv
    have hA0 : (A + BitVec.ofNat 64 0).toNat = A.toNat := by simp
    exact ⟨rfl, hKu.1, hKu.2.1, hKu.2.2.1, hKu.2.2.2.1, hKu.2.2.2.2.1, hSt_word (by omega) hKu.2.2.2.2.2 hmem⟩
  -- Guard `32 < f1.2`, then `daTail`
  refine hoare_pre (P := K) ?_ (fun _ _ h => h.2)
  refine hoare_guard_seq (Spec.funRet_mpt_fail guestCtx_code) ?_
  -- `daTail`: `memzero(acct_out+8, 32); i := 0; while (i < f1.2) daW2; daFld 40; daFld 48; return 0`
  unfold MemSafe.Integ.daTail
  have hf1_le : ∀ u, K u ∧ ev u (.cmp .lower (cw 32) (.rfield 2 (lv (nm "f1")))) = some (.val (.word 0)) →
      ∃ f1a f1b f1c f1d : BitVec 64, u.locals.lookup (nm "f1") = some (wv [f1a, f1b, f1c, f1d]) ∧ f1c.toNat ≤ 32 := by
    intro u ⟨hKu, hcf⟩
    obtain ⟨f1a, f1b, f1c, f1d, hf1⟩ := hKu.2.2.1
    refine ⟨f1a, f1b, f1c, f1d, hf1, ?_⟩
    have hev := Spec.ev_cmp (o := .lower) (ev_cw u 32) (Spec.Mpt.Dec.ev_rfield_w hf1 (i := 2) rfl)
    rw [hev] at hcf
    by_contra hgt
    have h32 : (BitVec.ofNat 64 32).toNat = 32 := by decide
    have hlt : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .lower (BitVec.ofNat 64 32) f1c = true := by
      simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, BitVec.lt_def, h32]; omega
    rw [hlt] at hcf; simp at hcf
  set K1 : State σ → Prop := fun u => K u ∧
    ∃ f1a f1b f1c f1d : BitVec 64, u.locals.lookup (nm "f1") = some (wv [f1a, f1b, f1c, f1d]) ∧ f1c.toNat ≤ 32
  refine hoare_pre (P := K1) ?_ (fun u _ ⟨hKu, hcf⟩ => ⟨hKu, hf1_le u ⟨hKu, hcf⟩⟩)
  -- `memzero(acct_out + 8, 32)`
  refine hoare_seq (R := fun r' t' => r' = none ∧ K1 t') ?_ (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
  · refine hoare_callD (MemSafe.Helpers.foot_memzero guestCtx_code Helpers.alignedDom_guestCtx)
      fun u _ ⟨hKu, hf1⟩ vs hvs callee v st hmz _ => ?_
    rw [evs_cons (ev_add2 (ev_lw hKu.1) (ev_cw _ 8)) (evs_cons (ev_cw _ 32) evs_nil)] at hvs; cases hvs
    have hA8 : (A + BitVec.ofNat 64 8).toNat = A.toNat + 8 := by
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
    have h32 : (BitVec.ofNat 64 32).toNat = 32 := by decide
    obtain ⟨hg1, hm1⟩ := hmz (by simp [Good]) ⟨A + BitVec.ofNat 64 8, BitVec.ofNat 64 32, rfl, rfl, Or.inr (by omega)⟩
    refine ⟨rfl, ⟨hKu.1, hg1.trans hKu.2.1, hKu.2.2.1, hKu.2.2.2.1, hKu.2.2.2.2.1, fun a ha1 ha2 => ?_⟩, hf1⟩
    have := hm1 a (by
      rintro ⟨D, N', hD, hN', ⟨ha8, ho1, ho2⟩⟩
      simp [argW, MemSafe.wordOf] at hD hN'; subst hD hN'; omega)
    exact this.trans (hKu.2.2.2.2.2 a ha1 ha2)
  -- `i := 0`
  refine hoare_pre (P := K1) ?_ (fun _ _ h => h.2)
  refine hoare_seq (R := fun r' t' => r' = none ∧ K1 t' ∧ ∃ wi : BitVec 64, t'.locals.lookup (nm "i") = some (.val (.word wi)))
    (hoare_assign fun u _ ⟨hKu, f1a, f1b, f1c, f1d, hf1, hle⟩ v hv _ => by
      rw [ev_cw] at hv; cases hv
      exact ⟨rfl, ⟨hK_set (by decide) (by decide) (by decide) (by decide) _ hKu,
        f1a, f1b, f1c, f1d, (lk_set_ne _ _ (by decide)).trans hf1, hle⟩, _, lk_set_self _ _ _⟩)
    (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
  -- `while (i < f1.2) daW2`
  refine hoare_pre (P := fun u => K1 u ∧ ∃ wi : BitVec 64, u.locals.lookup (nm "i") = some (.val (.word wi))) ?_
    (fun _ _ h => h.2)
  refine hoare_seq (R := fun r' t' => r' = none ∧ K1 t' ∧ ∃ wi : BitVec 64, t'.locals.lookup (nm "i") = some (.val (.word wi)))
    (MemSafe.Loc.hoare_whileI (fun _ h => h) ?_) (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
  · -- Body `daW2` under `i < f1.2 ≤ 32`:
    unfold MemSafe.Integ.daW2
    have hK_res : ∀ {u : State σ} {x : MlS} {ov : Option (ValueHOL 64)}
        (hx1 : x ≠ nm "acct_out") (hx2 : x ≠ nm "f1") (hx3 : x ≠ nm "f2") (hx4 : x ≠ nm "f3"),
        K u → K { u with locals := u.locals.resVarEq (x, ov) } := by
      intro u x ov hx1 hx2 hx3 hx4 ⟨ha, hg, ⟨a1, b1, c1, d1, hf1⟩, ⟨a2, b2, c2, d2, hf2⟩, ⟨a3, b3, c3, d3, hf3⟩, hm⟩
      exact ⟨(lookup_resVarEq_ne u.locals ov hx1).trans ha, hg,
        ⟨a1, b1, c1, d1, (lookup_resVarEq_ne u.locals ov hx2).trans hf1⟩,
        ⟨a2, b2, c2, d2, (lookup_resVarEq_ne u.locals ov hx3).trans hf2⟩,
        ⟨a3, b3, c3, d3, (lookup_resVarEq_ne u.locals ov hx4).trans hf3⟩, hm⟩
    refine hoare_dec fun u0 _ ⟨⟨⟨hK0', f1a, f1b, f1c, f1d, hf10, hle0⟩, wi0, hwi0⟩, hct⟩ vpos hvpos _ => ?_
    have hi_lt : wi0.toNat < f1c.toNat := by
      have hev := Spec.ev_cmp (o := .lower) (ev_lw hwi0) (Spec.Mpt.Dec.ev_rfield_w hf10 (i := 2) rfl)
      obtain ⟨wct, hwct, hwne⟩ := hct
      change ev u0 _ = _ at hwct
      rw [hev] at hwct; cases hwct
      by_contra hge
      have hcf : Flapjack.Compiler.Encoders.Asm.wordCmpHOL .lower wi0 f1c = false := by
        simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, BitVec.lt_def]; omega
      rw [hcf] at hwne; exact hwne rfl
    have hvpos_eq : vpos = .val (.word (f1c - BitVec.ofNat 64 1 - wi0)) := by
      obtain ⟨x1, x2, hx1, hx2, rfl⟩ := Spec.Inv.ev_sub2_inv hvpos
      obtain ⟨y1, y2, hy1, hy2, hy⟩ := Spec.Inv.ev_sub2_inv hx1
      rw [Spec.Mpt.Dec.ev_rfield_w hf10 (i := 2) rfl] at hy1; cases hy1
      rw [ev_cw] at hy2; cases hy2
      rw [ev_lw hwi0] at hx2; cases hx2
      cases hy; rfl
    subst hvpos_eq
    set pos : BitVec 64 := f1c - BitVec.ofNat 64 1 - wi0
    have hpos_lt : pos.toNat < 32 := by
      have h1 : (f1c - BitVec.ofNat 64 1).toNat = f1c.toNat - 1 := by
        rw [BitVec.toNat_sub]; have h1' : (BitVec.ofNat 64 1).toNat = 1 := by decide
        have := f1c.isLt; omega
      have h2 : pos.toNat = f1c.toNat - 1 - wi0.toNat := by
        show (f1c - BitVec.ofNat 64 1 - wi0).toNat = _
        rw [BitVec.toNat_sub, h1]; have := wi0.isLt; omega
      omega
    refine hoare_dec fun u1 _ hu1 vlp hvlp _ => ?_
    rcases hu1.symm with rfl
    set u1s := setVarHOLFinite (nm "pos") (.val (.word pos)) u0
    have hacc1 : u1s.locals.lookup (nm "acct_out") = some (.val (.word A)) := (lk_set_ne _ _ (by decide)).trans hK0'.1
    have hpos1 : u1s.locals.lookup (nm "pos") = some (.val (.word pos)) := lk_set_self _ _ _
    have hsh_ev : ev u1s (.shift .lsr (lv (nm "pos")) (cw 3)) = some (.val (.word (pos >>> 3))) := by
      have hr := ev_lw hpos1
      simp only [ev, evalHOLExact] at hr ⊢
      rw [hr]; rfl
    have hmul_ev : ev u1s (.panop .mul [.shift .lsr (lv (nm "pos")) (cw 3), cw 8]) =
        some (.val (.word ((pos >>> 3) * BitVec.ofNat 64 8))) := by
      simp only [ev, evalHOLExact, evalListHOLExact] at hsh_ev ⊢
      rw [hsh_ev]; rfl
    have hvlp_eq : vlp = .val (.word (A + BitVec.ofNat 64 8 + (pos >>> 3) * BitVec.ofNat 64 8)) := by
      have h3 : ev u1s (.op .add [lv (nm "acct_out"), cw 8, .panop .mul [.shift .lsr (lv (nm "pos")) (cw 3), cw 8]]) =
          some (.val (.word (A + (BitVec.ofNat 64 8 + ((pos >>> 3) * BitVec.ofNat 64 8 + 0))))) := by
        have h1 := ev_lw hacc1
        simp only [ev, evalHOLExact, evalListHOLExact] at h1 hmul_ev ⊢
        rw [h1, hmul_ev]; rfl
      rw [h3] at hvlp; cases hvlp
      congr 2; bv_omega
    subst hvlp_eq
    set lp : BitVec 64 := A + BitVec.ofNat 64 8 + (pos >>> 3) * BitVec.ofNat 64 8
    have hlp_ge : p0.hp ≤ lp.toNat := by
      have hsh3 : (pos >>> 3).toNat = pos.toNat / 8 :=
        (BitVec.toNat_ushiftRight pos 3).trans (Nat.shiftRight_eq_div_pow pos.toNat 3)
      have hmul : ((pos >>> 3) * BitVec.ofNat 64 8).toNat = (pos.toNat / 8) * 8 := by
        rw [BitVec.toNat_mul, hsh3, show (BitVec.ofNat 64 8).toNat = 8 by decide, Nat.mod_eq_of_lt (by omega)]
      have hA8 : (A + BitVec.ofNat 64 8).toNat = A.toNat + 8 := by
        rw [BitVec.toNat_add, show (BitVec.ofNat 64 8).toNat = 8 by decide, Nat.mod_eq_of_lt (by omega)]
      have hlp_to : lp.toNat = A.toNat + 8 + (pos.toNat / 8) * 8 := by
        show (A + BitVec.ofNat 64 8 + (pos >>> 3) * BitVec.ofNat 64 8).toNat = _
        rw [BitVec.toNat_add, hA8, hmul, Nat.mod_eq_of_lt (by omega)]
      omega
    set u2s := setVarHOLFinite (nm "lp") (.val (.word lp)) u1s
    have hlp2 : u2s.locals.lookup (nm "lp") = some (.val (.word lp)) := lk_set_self _ _ _
    have hK2 : K u2s := hK_set (by decide) (by decide) (by decide) (by decide) _
      (hK_set (by decide) (by decide) (by decide) (by decide) _ hK0')
    have hf12 : u2s.locals.lookup (nm "f1") = some (wv [f1a, f1b, f1c, f1d]) :=
      (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hf10)
    have hwi2 : u2s.locals.lookup (nm "i") = some (.val (.word wi0)) :=
      (lk_set_ne _ _ (by decide)).trans ((lk_set_ne _ _ (by decide)).trans hwi0)
    refine hoare_seq (R := fun r' t' => r' = none ∧ K t' ∧
        t'.locals.lookup (nm "f1") = some (wv [f1a, f1b, f1c, f1d]) ∧
        t'.locals.lookup (nm "i") = some (.val (.word wi0)))
      ?_ (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_store fun u _ hu w v mem hw hv hmem => ?_
      rcases hu.symm with rfl
      rw [ev_lw hlp2] at hw; cases hw
      obtain ⟨w1, w2, _, _, he⟩ := Spec.Inv.ev_op2_inv hv
      rw [hv] at he
      cases h1 : wordOpHOL .or [w1, w2] with
      | none => rw [h1] at he; cases he
      | some w0 =>
        rw [h1] at he; cases he
        exact ⟨rfl, ⟨hK2.1, hK2.2.1, hK2.2.2.1, hK2.2.2.2.1, hK2.2.2.2.2.1,
          hSt_word hlp_ge hK2.2.2.2.2.2 hmem⟩, hf12, hwi2⟩
    · refine hoare_pre (P := fun t' => K t' ∧ t'.locals.lookup (nm "f1") = some (wv [f1a, f1b, f1c, f1d]) ∧
          t'.locals.lookup (nm "i") = some (.val (.word wi0))) ?_ (fun _ _ h => h.2)
      refine hoare_assign fun u _ ⟨hKu, hf1u, hwiu⟩ v hv _ => ?_
      rw [ev_add2 (ev_lw hwiu) (ev_cw _ 1)] at hv; cases hv
      refine ⟨rfl, ⟨hK_res (by decide) (by decide) (by decide) (by decide)
        (hK_res (by decide) (by decide) (by decide) (by decide)
          (hK_set (by decide) (by decide) (by decide) (by decide) _ hKu)),
        f1a, f1b, f1c, f1d,
        (lookup_resVarEq_ne _ (u0.locals.lookup (nm "pos")) (by decide)).trans
          ((lookup_resVarEq_ne _ (u1s.locals.lookup (nm "lp")) (by decide)).trans
            ((lk_set_ne _ _ (by decide)).trans hf1u)), hle0⟩,
        wi0 + BitVec.ofNat 64 1,
        (lookup_resVarEq_ne _ (u0.locals.lookup (nm "pos")) (by decide)).trans
          ((lookup_resVarEq_ne _ (u1s.locals.lookup (nm "lp")) (by decide)).trans (lk_set_self _ _ _))⟩
  -- `daFld 40; daFld 48; return 0`
  refine hoare_pre (P := K) ?_ (fun _ _ h => h.2.1.1)
  refine hoare_seq (R := fun r' t' => r' = none ∧ K t') (hFld (nm "f2") (nm "empty_trie_root") 40 23 (by omega)
    (fun _ h => h.2.2.2.1) hGW0.1) (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
  refine hoare_pre (P := K) ?_ (fun _ _ h => h.2)
  refine hoare_seq (R := fun r' t' => r' = none ∧ K t') (hFld (nm "f3") (nm "empty_code_hash") 48 24 (by omega)
    (fun _ h => h.2.2.2.2.1) hGW0.2) (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
  exact hoare_pre (hoare_return fun t' _ h _ _ _ _ => h.2.2.2.2.2) (fun _ _ h => h.2)

/-- `decode_account_from_leaf(P, N, A)` keeps global `"ws"` and every cell in `[heapBase, p0.hp)` when
`p0.hp ≤ A.toNat`, `A.toNat + 56 ≤ p1.hp`, and `[P, P+N)` is empty or in `[heapBase, p1.hp)`. -/
theorem da_keep_below :
    FunSpec σ guestCtx (nm "decode_account_from_leaf") (fun vs s r t =>
      ∀ (P N A : BitVec 64) (p0 p1 : Ptrs),
        vs = [.val (.word P), .val (.word N), .val (.word A)] →
        ptrsOf s = some p1 → p1.Ordered → p0.hp ≤ p1.hp →
        p0.hp ≤ A.toNat → A.toNat + 56 ≤ p1.hp →
        (N = 0 ∨ (heapBase ≤ P.toNat ∧ P.toNat + N.toNat ≤ p1.hp)) →
        MemSafe.Loc.GWg s.globals →
        ∀ v, r = .returned v →
          t.globals.lookup (nm "ws") = s.globals.lookup (nm "ws") ∧
          ∀ a : BitVec 64, heapBase ≤ a.toNat → a.toNat < p0.hp → t.memory a = s.memory a) := by
  have hgw_ws := funSpec_bal_gw_ws (σ := σ) (f := nm "decode_account_from_leaf") (by decide_cbv)
  have hgw_etr := funSpec_bal_gw_etr_ech (σ := σ) (f := nm "rlp_decode_fully") (by decide_cbv)
  have hgw_rls := funSpec_bal_gw_etr_ech (σ := σ) (f := nm "rlp_list_to_slices") (by decide_cbv)
  have hgw_ri := funSpec_bal_gw_etr_ech (σ := σ) (f := nm "rlp_item") (by decide_cbv)
  intro vs body callee rs hl s0 hs0 hloc r hr P N A p0 p1 hvs hp1 hord1 hp01 hp0A hA56 hyp hGW0 v hv
  refine ⟨hgw_ws vs body callee rs hl s0 hs0 hloc r hr, ?_⟩
  have hl' := hl; rw [guestCtx_code] at hl'
  obtain ⟨rfl, -, A', B', C', rfl, -, -, -, hP', hN', hA'⟩ :=
    Spec.lookupCode_three MemSafe.Integ.code_decode_account_from_leaf (by decide) (by decide) (by decide) hl'
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl⟩ := hvs
  have hP0 : s0.locals.lookup (nm "p") = some (.val (.word P)) := by rw [hloc]; exact hP'
  have hN0 : s0.locals.lookup (nm "n") = some (.val (.word N)) := by rw [hloc]; exact hN'
  have hA0 : s0.locals.lookup (nm "acct_out") = some (.val (.word A)) := by rw [hloc]; exact hA'
  have hE62 : MemSafe.heapEnd < 2 ^ 62 := by decide
  have hPN : P.toNat + N.toNat < 2 ^ 64 := by
    rcases hyp with rfl | ⟨_, h2⟩
    · have := P.isLt; simp; omega
    · have := hord1.2.1; omega
  have H : Hoare σ guestCtx (fun u => u = s0) MemSafe.Integ.daBody
      (fun r' t' => ∀ v', r' = some (.returned v') →
        ∀ a : BitVec 64, heapBase ≤ a.toNat → a.toNat < p0.hp → t'.memory a = s0.memory a) := by
    unfold MemSafe.Integ.daBody
    refine Spec.Mpt.Leaves.hoare_decL (fun _ _ _ h => h) fun u _ hu v1 hv1 _ => ?_
    rcases hu.symm with rfl
    refine Spec.Mpt.Leaves.hoare_decL (fun _ _ _ h => h) fun u1 _ hu1 v2 hv2 _ => ?_
    rcases hu1.symm with rfl
    have hv1e : v1 = wv [0, 0, 0, 0] := by
      simp only [ev, evalHOLExact, evalListHOLExact] at hv1; cases hv1; rfl
    subst hv1e
    set s2 := setVarHOLFinite (nm "e") v2 (setVarHOLFinite (nm "it") (wv [0, 0, 0, 0]) s0)
    have hit2 : s2.locals.lookup (nm "it") = some (wv [0, 0, 0, 0]) := by
      rw [lk_set_ne _ _ (by decide), lk_set_self]
    have hpl2 : s2.locals.lookup (nm "p") = some (.val (.word P)) := by
      rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hP0
    have hnl2 : s2.locals.lookup (nm "n") = some (.val (.word N)) := by
      rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hN0
    have hal2 : s2.locals.lookup (nm "acct_out") = some (.val (.word A)) := by
      rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hA0
    have hp2 : ptrsOf s2 = some p1 := (Spec.Mpt.ptrsOf_frame rfl).trans hp1
    let J1 : State σ → Prop := fun t => Spec.Mpt.Dec.Tk p1 s0.memory t ∧ MemSafe.Loc.GWg t.globals ∧
      t.locals.lookup (nm "acct_out") = some (.val (.word A)) ∧ N ≠ 0 ∧
      ∃ i0 i1 i2 i3 : BitVec 64, t.locals.lookup (nm "it") = some (wv [i0, i1, i2, i3]) ∧
        P.toNat ≤ i1.toNat ∧ i1.toNat + i2.toNat ≤ P.toNat + N.toNat
    refine hoare_seq (R := fun r' t' => r' = none ∧ J1 t') ?_ (fun _ _ _ hr' _ h => absurd h.1 hr')
      (hoare_pre ?_ (fun _ _ h => h.2))
    · unfold MemSafe.Integ.daTry
      refine hoare_callH (((Spec.Mpt.Leaves.freshFoot_rlp_decode_fully' guestCtx_code).and
          (MemSafe.Loc.rdf_nz guestCtx_code)).and hgw_etr) ?_ ?_
      · intro t _ ht vs' hvs' callee' v' st ⟨⟨hR1, hR2⟩, hetr, hech⟩ _
        subst ht
        refine ⟨fun h => absurd h (by simp), fun k x hkx hval => ?_⟩
        simp only [Option.some.injEq, Prod.mk.injEq] at hkx
        obtain ⟨rfl, rfl⟩ := hkx
        refine ⟨rfl, ?_⟩
        rw [evs_cons (ev_lw hpl2) (evs_cons (ev_lw hnl2) evs_nil)] at hvs'
        cases hvs'
        obtain ⟨q', hq', hord', hm', hf, hQ⟩ := hR1 _ rfl p1 hp2 hord1 trivial
        have hN0' := hR2 _ rfl P N rfl
        have hsh := Spec.Mpt.Dec.shape_valid hit2 hval
        simp only [wv, List.map, shapeOfHOLExact] at hsh
        obtain ⟨ws, hwl, rfl⟩ := eq_wv_of_shapeEq' (k := 4) hsh
        match ws, hwl with
        | [i0, i1, i2, i3], _ =>
          obtain ⟨P', L', hvs'', hRi⟩ := hQ
          simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs''
          obtain ⟨rfl, rfl⟩ := hvs''
          have := hRi i0 i1 i2 i3 rfl
          have hGW1 : MemSafe.Loc.GWg st.globals :=
            ⟨by obtain ⟨w1, hw1⟩ := hGW0.1; exact ⟨w1, by change st.globals.lookup _ = _; rw [hetr]; exact hw1⟩,
             by obtain ⟨w2, hw2⟩ := hGW0.2; exact ⟨w2, by change st.globals.lookup _ = _; rw [hech]; exact hw2⟩⟩
          exact ⟨Spec.Mpt.Dec.tk_callee hp2 ⟨le_rfl, le_rfl, le_rfl⟩ (fun _ h => absurd rfl h)
              ((Spec.Mpt.ptrsOf_frame rfl).trans hq') hord' hm' hf, hGW1,
            (lk_set_ne _ _ (by decide)).trans hal2, hN0',
            i0, i1, i2, i3, lk_set_self _ _ _, (this.2 hPN).1, (this.2 hPN).2⟩
      · intro _ _ _ _ _ _ _ _ _ _
        exact MemSafe.Loc.failK guestCtx_code
    · refine hoare_guard_seq (Spec.funRet_mpt_fail guestCtx_code) ?_
      refine Spec.Mpt.Leaves.hoare_decCallL ((Spec.Mpt.Leaves.freshFoot_rlp_list_to_slices guestCtx_code).and hgw_rls)
        (fun _ _ _ h => h) fun t _ ⟨hJ, _⟩ vs' hvs' callee' vsl st ⟨hR, hetr, hech⟩ _ hsh => ?_
      obtain ⟨hTk, hGW1, hal, hN0', i0, i1, i2, i3, hit, hi1, hi2⟩ := hJ
      obtain ⟨x1, r1, rfl, hx1, hr1⟩ := evs_cons_inv hvs'
      obtain ⟨x2, r2, rfl, hx2, hr2⟩ := evs_cons_inv hr1
      rw [evs_nil] at hr2; cases hr2
      rw [Spec.Mpt.Dec.ev_rfield_w hit rfl] at hx2; cases hx2
      rw [Spec.Mpt.Dec.ev_rfield_w hit rfl] at hx1; cases hx1
      obtain ⟨q1, hq1, hordq1, hmq1⟩ := Spec.Mpt.Dec.tk_ptrs hTk
      have hyp2 := hyp.resolve_left hN0'
      obtain ⟨ps, hps, hordps, hmps, hfs, hSl⟩ := hR _ rfl q1 ((Spec.Mpt.ptrsOf_frame rfl).trans hq1) hordq1
        ⟨i1, i2, rfl, by omega, q1, hq1, by have := hmq1.1; omega⟩
      obtain ⟨ws, hwl, rfl⟩ := eq_wv_of_shapeEq' (k := 2) hsh
      match ws, hwl with
      | [Ar, K], _ =>
      obtain ⟨hAr1, hAr2, hslen⟩ := hSl Ar K rfl
      have hslen := hslen i1 i2 rfl
      set t0 := setVarHOLFinite (nm "sl") (wv [Ar, K]) { st with locals := t.locals }
      have hps0 : ptrsOf t0 = some ps := (Spec.Mpt.ptrsOf_frame rfl).trans hps
      have hT0 : Spec.Mpt.Dec.Tk p1 s0.memory t0 := by
        obtain ⟨q1', hq1', -, hm1, hf1⟩ := hTk
        rw [hq1] at hq1'; cases hq1'
        exact Spec.Mpt.Dec.tk_callee hq1 hm1 hf1 hps0 hordps hmps hfs
      have hGW2 : MemSafe.Loc.GWg t0.globals :=
        ⟨by obtain ⟨w1, hw1⟩ := hGW1.1; exact ⟨w1, by change st.globals.lookup _ = _; rw [hetr]; exact hw1⟩,
         by obtain ⟨w2, hw2⟩ := hGW1.2; exact ⟨w2, by change st.globals.lookup _ = _; rw [hech]; exact hw2⟩⟩
      have hsl0 : t0.locals.lookup (nm "sl") = some (wv [Ar, K]) := lk_set_self _ _ _
      refine hoare_guard_seq (Spec.funRet_mpt_fail guestCtx_code) ?_
      refine Spec.Mpt.Leaves.hoare_decL (fun _ _ _ h => h) fun u _ ⟨hu, hc2⟩ va hva _ => ?_
      subst hu
      have hK4 : K = BitVec.ofNat 64 4 :=
        Spec.Mpt.Dec.notEq_else (Spec.Mpt.Dec.ev_rfield_w hsl0 (i := 1) (w := K) rfl) hc2
      have hK4' : K.toNat = 4 := by rw [hK4]; rfl
      rw [Spec.Mpt.Dec.ev_rfield_w hsl0 rfl] at hva; cases hva
      set s1 := setVarHOLFinite (nm "arr") (.val (.word Ar)) t0
      have harr1 : s1.locals.lookup (nm "arr") = some (.val (.word Ar)) := lk_set_self _ _ _
      have hacc1 : s1.locals.lookup (nm "acct_out") = some (.val (.word A)) := by
        rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hal
      have hB1 : MemSafe.Loc.BaseS p1 s0.memory ps st.memory A Ar s1 :=
        ⟨MemSafe.Loc.tk_congr hT0 rfl rfl, ⟨ps, (Spec.Mpt.ptrsOf_frame rfl).trans hps0, hordps,
          ⟨le_rfl, le_rfl, le_rfl⟩, fun a h => absurd rfl h⟩, harr1, hacc1⟩
      have hArB : heapBase ≤ Ar.toNat := by have := hAr1 (by omega); have := hordq1.1; omega
      have hSI : Spec.Mpt.Dec.SIn st.memory Ar 4 i1.toNat (i1.toNat + i2.toNat) := by rw [← hK4']; exact hslen
      have hAr64 : Ar.toNat + 64 ≤ ps.hp := by omega
      have hpsh : ps.hp ≤ MemSafe.heapEnd := hordps.2.1
      have hhi : i1.toNat + i2.toNat < 2 ^ 64 := by omega
      -- Now walk the 4 `rlp_item` calls keeping `BaseS` + `GWg` + `W4` of `f1, f2, f3`!
      have hStep_ri : ∀ (idx : Nat) (fn : MlS) (hfn_arr : fn ≠ nm "arr") (hfn_acc : fn ≠ nm "acct_out")
          (k : ProgHOL 64)
          (L : MemSafe.Loc.Locs → Prop) (hL_set : ∀ (u : State σ) v, L u.locals → L (setVarHOLFinite fn v u).locals)
          (hk : Hoare σ guestCtx (fun u => MemSafe.Loc.BaseS p1 s0.memory ps st.memory A Ar u ∧
              MemSafe.Loc.GWg u.globals ∧ L u.locals ∧ MemSafe.Loc.W4 fn u.locals) k
            (fun r' t' => ∀ v', r' = some (.returned v') →
              ∀ a : BitVec 64, heapBase ≤ a.toNat → a.toNat < p0.hp → t'.memory a = s0.memory a)),
          Hoare σ guestCtx (fun u => MemSafe.Loc.BaseS p1 s0.memory ps st.memory A Ar u ∧
              MemSafe.Loc.GWg u.globals ∧ L u.locals)
            (.decCall fn MemSafe.Integ.dsh4 (nm "rlp_item") [MemSafe.Integ.daLd idx, MemSafe.Integ.daLd8 idx] k)
            (fun r' t' => ∀ v', r' = some (.returned v') →
              ∀ a : BitVec 64, heapBase ≤ a.toNat → a.toNat < p0.hp → t'.memory a = s0.memory a) := by
        intro idx fn hfn_arr hfn_acc k L hL_set hk
        refine Spec.Mpt.Leaves.hoare_decCallL ((Spec.Mpt.Leaves.freshFoot_rlp_item' guestCtx_code).and hgw_ri)
          (fun _ _ _ h => h) fun u _ ⟨hBu, hGWu, hLu⟩ vs' hvs' callee' v' st' ⟨hR', hetr', hech'⟩ _ hsh' => ?_
        obtain ⟨hTk1, hTk2, hArl, hAccl⟩ := hBu
        obtain ⟨q2, hq2, hordq2, hmq2⟩ := Spec.Mpt.Dec.tk_ptrs hTk2
        obtain ⟨q3, hq3, hordq3, hmq3, hf3, -⟩ := hR' _ rfl q2 ((Spec.Mpt.ptrsOf_frame rfl).trans hq2) hordq2 trivial
        obtain ⟨ws', hwl', rfl⟩ := eq_wv_of_shapeEq' (k := 4) hsh'
        match ws', hwl' with
        | [w0, w1, w2, w3], _ =>
        set u' := setVarHOLFinite fn (wv [w0, w1, w2, w3]) { st' with locals := u.locals }
        have hTk1' : Spec.Mpt.Dec.Tk p1 s0.memory u' := by
          obtain ⟨q1', hq1', -, hm1, hf1⟩ := hTk1
          rw [hq2] at hq1'; cases hq1'
          exact Spec.Mpt.Dec.tk_callee hq2 hm1 hf1 ((Spec.Mpt.ptrsOf_frame rfl).trans hq3) hordq3 hmq3 hf3
        have hTk2' : Spec.Mpt.Dec.Tk ps st.memory u' := by
          obtain ⟨q2', hq2', -, hm2, hf2⟩ := hTk2
          rw [hq2] at hq2'; cases hq2'
          exact Spec.Mpt.Dec.tk_callee hq2 hm2 hf2 ((Spec.Mpt.ptrsOf_frame rfl).trans hq3) hordq3 hmq3 hf3
        have hGWu' : MemSafe.Loc.GWg u'.globals :=
          ⟨by obtain ⟨a1, ha1⟩ := hGWu.1; exact ⟨a1, by change st'.globals.lookup _ = _; rw [hetr']; exact ha1⟩,
           by obtain ⟨a2, ha2⟩ := hGWu.2; exact ⟨a2, by change st'.globals.lookup _ = _; rw [hech']; exact ha2⟩⟩
        refine hoare_pre hk fun t' _ ht' => ?_
        subst ht'
        exact ⟨⟨hTk1', hTk2', (lk_set_ne _ _ hfn_arr).trans hArl, (lk_set_ne _ _ hfn_acc).trans hAccl⟩,
          hGWu', hL_set { st' with locals := u.locals } _ hLu, ⟨w0, w1, w2, w3, lk_set_self _ _ _⟩⟩
      unfold MemSafe.Integ.daItems
      refine hoare_pre (P := fun u => MemSafe.Loc.BaseS p1 s0.memory ps st.memory A Ar u ∧ MemSafe.Loc.GWg u.globals ∧ True)
        ?_ (fun u _ hu => by subst hu; exact ⟨hB1, hGW2, trivial⟩)
      refine hStep_ri 0 (nm "f0") (by decide) (by decide) _ (fun _ => True) (fun _ _ _ => trivial) ?_
      refine hoare_pre (P := fun u => MemSafe.Loc.BaseS p1 s0.memory ps st.memory A Ar u ∧ MemSafe.Loc.GWg u.globals ∧ True)
        ?_ (fun _ _ h => ⟨h.1, h.2.1, trivial⟩)
      refine hStep_ri 1 (nm "f1") (by decide) (by decide) _ (fun _ => True) (fun _ _ _ => trivial) ?_
      refine hoare_pre (P := fun u => MemSafe.Loc.BaseS p1 s0.memory ps st.memory A Ar u ∧ MemSafe.Loc.GWg u.globals ∧
          MemSafe.Loc.W4 (nm "f1") u.locals) ?_ (fun _ _ h => ⟨h.1, h.2.1, h.2.2.2⟩)
      refine hStep_ri 2 (nm "f2") (by decide) (by decide) _ (MemSafe.Loc.W4 (nm "f1"))
        (fun u v ⟨a1, b1, c1, d1, hf1⟩ => ⟨a1, b1, c1, d1, (lk_set_ne _ _ (by decide)).trans hf1⟩) ?_
      refine hoare_pre (P := fun u => MemSafe.Loc.BaseS p1 s0.memory ps st.memory A Ar u ∧ MemSafe.Loc.GWg u.globals ∧
          (MemSafe.Loc.W4 (nm "f1") u.locals ∧ MemSafe.Loc.W4 (nm "f2") u.locals)) ?_
        (fun _ _ h => ⟨h.1, h.2.1, h.2.2.1, h.2.2.2⟩)
      refine hStep_ri 3 (nm "f3") (by decide) (by decide) _
        (fun m => MemSafe.Loc.W4 (nm "f1") m ∧ MemSafe.Loc.W4 (nm "f2") m)
        (fun u v ⟨⟨a1, b1, c1, d1, hf1⟩, ⟨a2, b2, c2, d2, hf2⟩⟩ =>
          ⟨⟨a1, b1, c1, d1, (lk_set_ne _ _ (by decide)).trans hf1⟩,
           ⟨a2, b2, c2, d2, (lk_set_ne _ _ (by decide)).trans hf2⟩⟩) ?_
      intro u hu ⟨hBu, hGWu, ⟨hf1u, hf2u⟩, hf3u⟩
      have hA56' : A.toNat + 56 ≤ MemSafe.heapEnd := le_trans hA56 hord1.2.1
      have hm_below : ∀ a : BitVec 64, heapBase ≤ a.toNat → a.toNat < p0.hp → u.memory a = s0.memory a := by
        intro a ha1 ha2
        obtain ⟨-, -, -, -, hf⟩ := hBu.1
        by_contra hne; exact hf a hne (Or.inl ⟨ha1, by omega⟩)
      exact daMid_keep_below (M0 := s0.memory) (p0 := p0) (A := A) (G0 := u.globals) hp0A hA56' hGWu u hu
        ⟨hBu.2.2.2, rfl, hf1u, hf2u, hf3u, hm_below⟩
  have hres := H s0 hs0 rfl (by rw [hr, hv]; trivial)
  rw [hr, hv] at hres
  exact hres v rfl

/-- `ws_get_account_optional` keeps `stCnt`! -/
theorem gao_keep_stCnt :
    FunSpec σ guestCtx (nm "ws_get_account_optional") (fun _ s r t =>
      ∀ Γ p, G guestC (guestHooksR (σ := σ)) Γ s → ptrsOf s = some p →
        ∀ v, r = .returned v → KeepStCnt s t) := by
  have hS := MemSafe.Dn.staged_of_tv (σ := σ) MemSafe.Dn.vty_tVAL MemSafe.Dn.nval_tVAL
  intro vs body callee rs hl s0 hs0 hloc r hr Γ p hG hp v hv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, rfl, hsA, hlA⟩ := Spec.lookupCode_one MemSafe.St2.code_gao hl
  obtain ⟨A, rfl⟩ := val_of_shapeEq_one hsA
  obtain ⟨p', hp', hord, hL, -, -, hGl, -⟩ := id hG
  rw [hp] at hp'; cases hp'
  obtain ⟨ks, hks_gw, oKs, hoKs, hbKs, htyKs⟩ := hGl (nm "keccak_st") _ Types.gt_keccak_st
  obtain ⟨kp, hkp_gw, oKp, hoKp, hbKp, htyKp⟩ := hGl (nm "keccak_pad") _ Types.gt_keccak_pad
  obtain ⟨O, hO_gw, oN, hoN, hbN, htyN⟩ := hGl (nm "mpt_nib_scratch") _ Types.gt_mpt_nib_scratch
  have hE62 : MemSafe.heapEnd < 2 ^ 62 := by decide
  have hSE : MemSafe.heapEnd ≤ MemSafe.scratchEnd := by decide
  have hKssz : 200 ≤ oKs.size := by have := (hL.1 oKs hoKs).2.2.2.1; rw [htyKs] at this; exact le_trans (by decide) this
  have hKpsz : 136 ≤ oKp.size := by have := (hL.1 oKp hoKp).2.2.2.1; rw [htyKp] at this; exact le_trans (by decide) this
  have hOsz : 64 ≤ oN.size := by have := (hL.1 oN hoN).2.2.2.1; rw [htyN] at this; exact le_trans (by decide) this
  have hKslive := (hL.1 oKs hoKs).2.2.2.2
  have hKplive := (hL.1 oKp hoKp).2.2.2.2
  have hOlive := (hL.1 oN hoN).2.2.2.2
  have hKsreg : (guestC.ty oKs.ty).region = .heap := by rw [htyKs]; decide
  have hKpreg : (guestC.ty oKp.ty).region = .heap := by rw [htyKp]; decide
  have hOreg : (guestC.ty oN.ty).region = .heap := by rw [htyN]; decide
  rw [hKsreg] at hKslive; simp only [Region.Live, Obj.lo] at hKslive
  rw [hKpreg] at hKplive; simp only [Region.Live, Obj.lo] at hKplive
  rw [hOreg] at hOlive; simp only [Region.Live, Obj.lo] at hOlive
  have hK0 : Spec.Mpt.Leaves.KOK s0 ks kp :=
    ⟨hks_gw, hkp_gw, by rw [← hbKs]; exact (hL.1 oKs hoKs).1, by rw [← hbKp]; exact (hL.1 oKp hoKp).1,
      by have := hord.2.1; rw [hbKs] at hKslive; omega, by have := hord.2.1; rw [hbKp] at hKplive; omega⟩
  have hOse : O.toNat + 64 ≤ MemSafe.scratchEnd := by have := hord.2.1; rw [hbN] at hOlive; omega
  have hLeaf_etr := funSpec_bal_gw_etr_ech (σ := σ) (f := nm "ws_account_leaf") (by decide_cbv)
  have hGW0 : MemSafe.Loc.GWg s0.globals := by
    obtain ⟨w1, hw1, -⟩ := hGl (nm "empty_trie_root") _ Types.gt_empty_trie_root
    obtain ⟨w2, hw2, -⟩ := hGl (nm "empty_code_hash") _ Types.gt_empty_code_hash
    exact ⟨⟨w1, AllocImpl.lookup_of_gword hw1⟩, ⟨w2, AllocImpl.lookup_of_gword hw2⟩⟩
  have hns0 : ∀ x, s0.memaddrs x → heapBase ≤ x.toNat := fun x hx => by
    rw [hs0.2.1] at hx; exact MemSafe.nullSafe_guestCtx x hx
  have hRS0 : MemSafe.Loc.RootSep s0 p :=
    MemSafe.Loc.rootSep_of_G hS MemSafe.Dn.cfg_hWSz hG hp hns0
  have hNd0 : MemSafe.St2.NdPrem s0 (Band.NdOf Γ) := by
    refine ⟨Band.ndClosed_of_G hG, ?_,
      ⟨p, hp, Band4.trieOK_of_nval hG hS.hV (hS.hNV Γ s0 hG) hp,
       fun n vp vl hn hv => MemSafe.St2.vIn_bd hS.hV hG hp (MemSafe.St2.valOf_vIn hS hG hn hv)⟩,
      MemSafe.St2.nibSep_of_G hG⟩
    intro wp hwp hm
    obtain ⟨v', hv', hf'⟩ := hGl (nm "ws") _ hS.hGT
    rw [hwp] at hv'; cases hv'
    rcases hf' with hnull | ⟨o, ho, hb, ht⟩
    · exfalso
      have h1 := hns0 _ hm
      have h2 : (wp + 24).toNat = wp.toNat + 24 := by
        have := wp.isLt; unfold nullMax at hnull; exact Spec.Inv.add_ofNat_toNat (B := wp) (j := 24) (by omega)
      unfold nullMax at hnull; unfold heapBase at h1; omega
    · have := hS.hWS24 Γ s0 hG o ho ht; rw [hb] at this; exact Band.nullOrNd_of_fits this
  have H : Hoare σ guestCtx (fun u => u = s0) MemSafe.St2.gaoBody
      (fun r' t' => ∀ v', r' = some (.returned v') → KeepStCnt s0 t') := by
    unfold MemSafe.St2.gaoBody
    refine hoare_decCallS ((leaf_mod.and hLeaf_etr).and MemSafe.Loc.leafLoc')
      fun u0 _ hu0 vs0 hvs0 callee0 vlf st1 ⟨⟨hLf, hetr, hech⟩, hLoc⟩ _ hsh1 => ?_
    rcases hu0.symm with rfl
    obtain ⟨hgw1, ⟨p1, hp1, hord1, hpp1⟩, hmod1⟩ := hLf p ks kp O hp hord hK0 hO_gw hOse vlf rfl
    have hRSe : MemSafe.Loc.RootSep (s0.callEntryStateHOLFinite callee0) p := hRS0
    obtain ⟨-, hfound⟩ := hLoc p hp hord hRSe vlf rfl
    have hk1 : KeepStCnt s0 st1 := by
      refine keepStCnt_of_mod hG hp hgw1 hmod1 fun a _ hlt _ ho hR => ?_
      rcases hR with hk | ho64 | hge
      · rcases hk with ⟨k1, k2⟩ | ⟨k1, k2⟩
        · exact not_in_other_obj hL hoKs (by rw [htyKs]; decide) (by rw [htyKs]; decide) ho
            ⟨by simp only [Obj.lo]; rw [hbKs]; exact k1, by simp only [Obj.hi, Obj.lo]; rw [hbKs]; omega⟩
        · exact not_in_other_obj hL hoKp (by rw [htyKp]; decide) (by rw [htyKp]; decide) ho
            ⟨by simp only [Obj.lo]; rw [hbKp]; exact k1, by simp only [Obj.hi, Obj.lo]; rw [hbKp]; omega⟩
      · exact not_overlap_other_obj hL hoN (by rw [htyN]; decide) (by rw [htyN]; decide)
          (by simp only [Obj.lo]; rw [hbN]) (by simp only [Obj.hi]; rw [hbN]; omega) ho ho64
      · omega
    obtain ⟨ws, hwl, rfl⟩ := eq_wv_of_shapeEq' (k := 3) (by
      have := (shapeEqHOL_eq_true _ _).mp hsh1; exact (shapeEqHOL_eq_true _ _).mpr this)
    match ws, hwl with
    | [l0, l1, l2], _ =>
    set u1 := setVarHOLFinite (nm "leaf") (wv [l0, l1, l2]) { st1 with locals := s0.locals }
    have hlf1 : u1.locals.lookup (nm "leaf") = some (wv [l0, l1, l2]) := lk_set_self _ _ _
    refine hoare_seq (R := fun r' t' => (r' = none ∧ t' = u1 ∧ l0 ≠ 0) ∨
        (r' ≠ none ∧ ∀ v', r' = some (.returned v') → KeepStCnt s0 t'))
      (hoare_ite (hoare_return fun t' _ ht' _ _ => Or.inr ⟨by simp, fun _ _ => by rw [ht'.1]; exact keepStCnt_congr rfl rfl rfl rfl hk1⟩)
        (hoare_skip fun t' _ ⟨ht', hcf⟩ => Or.inl ⟨rfl, ht', by
          rw [ht'] at hcf
          have hev := Spec.ev_cmp (o := .equal) (Spec.Mpt.Dec.ev_rfield_w hlf1 (i := 0) rfl) (ev_cw u1 0)
          rw [hev] at hcf
          intro h0; subst h0
          simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL] at hcf⟩))
      (fun _ _ _ hr' _ h => h.elim (fun h1 => absurd h1.1 hr') (fun h2 => h2.2)) ?_
    refine hoare_pre (P := fun t' => t' = u1 ∧ l0 ≠ 0) ?_ (fun _ _ h => h.elim (fun h1 => h1.2) (fun h2 => absurd rfl h2.1))
    refine hoare_decCallS (MemSafe.allocSpec_alloc guestCtx_code) fun u1' _ ⟨hu1', hl0⟩ vs1 hvs1 callee1 va st2 hRa _ _ => ?_
    rcases hu1'.symm with rfl; rw [evs_cons (ev_cw _ 56) evs_nil] at hvs1; cases hvs1
    obtain ⟨hm2, hg2, p2, hp2, hord2, hmono2, hq2⟩ := hRa (by simp [Good]) _ p1 rfl hp1 hord1
    obtain ⟨B, rfl, hB8, ⟨hB1, hB2⟩, hBfree⟩ := hq2 _ rfl
    have h56 : (BitVec.ofNat 64 56).toNat = 56 := by decide
    rw [h56] at hB2 hBfree
    have hp1B : p1.hp ≤ B.toNat := by
      by_contra hlt; exact hBfree B.toNat le_rfl (by omega) (Or.inl ⟨hB1, by omega⟩)
    set u2 := setVarHOLFinite (nm "a") (.val (.word B)) { st2 with locals := u1.locals }
    have hlf2 : u2.locals.lookup (nm "leaf") = some (wv [l0, l1, l2]) := by rw [lk_set_ne _ _ (by decide)]; exact hlf1
    have ha2 : u2.locals.lookup (nm "a") = some (.val (.word B)) := lk_set_self _ _ _
    have hk2 : KeepStCnt s0 st2 :=
      keepStCnt_trans hk1 (keepStCnt_of_mem_gw hm2 (hg2 (nm "ws") (by decide)))
    obtain ⟨n0, hn0, hval0⟩ := hfound l0 l1 l2 rfl hl0 (Band.NdOf Γ) (MemSafe.St2.ndPrem_congr rfl rfl rfl hNd0)
    have hbd0 : l2 = 0 ∨ (heapBase ≤ l1.toNat ∧ l1.toNat + l2.toNat ≤ p2.hp) := by
      rcases MemSafe.St2.vIn_bd hS.hV hG hp (MemSafe.St2.valOf_vIn hS hG hn0 hval0) with h0 | ⟨hb1, hb2⟩
      · exact Or.inl h0
      · exact Or.inr ⟨hb1, by have := hmono2.1; omega⟩
    refine hoare_seq (R := fun r' t' => r' = none ∧ KeepStCnt s0 t')
      ?_ (fun _ _ _ hr' _ h => absurd h.1 hr')
      (hoare_pre (hoare_return fun t' _ h _ _ _ _ => keepStCnt_congr rfl rfl rfl rfl h) (fun _ _ h => h.2))
    refine hoare_callD da_keep_below fun u2' _ hu2' vs2 hvs2 callee2 v3 st3 hda _ => ?_
    rcases hu2'.symm with rfl
    rw [evs_cons (Spec.Mpt.Dec.ev_rfield_w (i := 1) hlf2 rfl)
      (evs_cons (Spec.Mpt.Dec.ev_rfield_w (i := 2) hlf2 rfl) (evs_cons (ev_lw ha2) evs_nil))] at hvs2
    cases hvs2
    have hGW2 : MemSafe.Loc.GWg (u2.callEntryStateHOLFinite callee2).globals :=
      ⟨by obtain ⟨w1, hw1⟩ := hGW0.1
          have h1 := hg2 (nm "empty_trie_root") (by decide)
          change st2.globals.lookup (nm "empty_trie_root") = st1.globals.lookup (nm "empty_trie_root") at h1
          change st1.globals.lookup (nm "empty_trie_root") = s0.globals.lookup (nm "empty_trie_root") at hetr
          exact ⟨w1, by change st2.globals.lookup (nm "empty_trie_root") = _; rw [h1, hetr, hw1]⟩,
       by obtain ⟨w2, hw2⟩ := hGW0.2
          have h2 := hg2 (nm "empty_code_hash") (by decide)
          change st2.globals.lookup (nm "empty_code_hash") = st1.globals.lookup (nm "empty_code_hash") at h2
          change st1.globals.lookup (nm "empty_code_hash") = s0.globals.lookup (nm "empty_code_hash") at hech
          exact ⟨w2, by change st2.globals.lookup (nm "empty_code_hash") = _; rw [h2, hech, hw2]⟩⟩
    have hp02 : p.hp ≤ p2.hp := le_trans hpp1 hmono2.1
    obtain ⟨hgw3, hkeep3⟩ := hda l1 l2 B p p2 rfl hp2 hord2 hp02 (le_trans hpp1 hp1B) hB2 hbd0 hGW2 v3 rfl
    refine ⟨rfl, ?_⟩
    refine ⟨hgw3.trans hk2.1, fun w hw hnn => ?_⟩
    obtain ⟨⟨c1, c2, -⟩, ⟨c4, c5, -⟩⟩ := ws_st_cells hG hp hw hnn
    have ⟨hk2a, hk2b⟩ := hk2.2 w hw hnn
    exact ⟨(hkeep3 _ c1 c2).trans hk2a, (hkeep3 _ c4 c5).trans hk2b⟩
  have hres := H s0 hs0 rfl (by rw [hr, hv]; trivial)
  rw [hr, hv] at hres
  exact hres v rfl

/-- `ws_storage_root_of` keeps `stCnt`! -/
theorem wsr_keep_stCnt :
    FunSpec σ guestCtx (nm "ws_storage_root_of") (fun _ s r t =>
      ∀ Γ p, G guestC (guestHooksR (σ := σ)) Γ s → ptrsOf s = some p →
        ∀ v, r = .returned v → KeepStCnt s t) := by
  intro vs body callee rs hl s0 hs0 hloc r hr Γ p hG hp v hv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, rfl, -, -⟩ := Spec.lookupCode_one MemSafe.St2.code_wsr hl
  have H : Hoare σ guestCtx (fun u => u = s0) MemSafe.St2.wsrBody
      (fun r' t' => ∀ v', r' = some (.returned v') → KeepStCnt s0 t') := by
    unfold MemSafe.St2.wsrBody
    refine hoare_decCallS gao_keep_stCnt fun u0 _ hu0 vs0 hvs0 callee0 va st1 hgao _ _ => ?_
    rcases hu0.symm with rfl
    have hk1 : KeepStCnt s0 st1 := hgao Γ p (Frames.G_congr (s := s0) (Rec.foldOK_guestR (σ := σ)).hH rfl rfl rfl rfl hG) hp va rfl
    refine hoare_seq (R := fun r' t' => (r' = none ∧ KeepStCnt s0 t') ∨ (r' ≠ none ∧ ∀ v', r' = some (.returned v') → KeepStCnt s0 t'))
      (hoare_ite (hoare_return fun t' _ ht' _ _ => Or.inr ⟨by simp, fun _ _ => by rw [ht'.1]; exact keepStCnt_congr rfl rfl rfl rfl hk1⟩)
        (hoare_skip fun t' _ ht' => Or.inl ⟨rfl, by rw [ht'.1]; exact keepStCnt_congr rfl rfl rfl rfl hk1⟩))
      (fun _ _ _ hr' _ h => h.elim (fun h1 => absurd h1.1 hr') (fun h2 => h2.2))
      (hoare_pre (hoare_return fun t' _ h _ _ _ _ => keepStCnt_congr rfl rfl rfl rfl h) (fun _ _ h => h.elim (fun h1 => h1.2) (fun h2 => absurd rfl h2.1)))
  have hres := H s0 hs0 rfl (by rw [hr, hv]; trivial)
  rw [hr, hv] at hres
  exact hres v rfl

/-- `wgsSuf` (the suffix of `ws_get_storage` after `ws_storage_trie`) keeps `stCnt` on every returning execution! -/
theorem wgsSuf_keep_stCnt {Γ : Gam} {p : Ptrs} {s0 : State σ}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s0) (hp : ptrsOf s0 = some p)
    {KEY : BitVec 64} (hkey : s0.locals.lookup (nm "key") = some (.val (.word KEY))) :
    Hoare σ guestCtx (fun u => u = s0) Band3.wgsSuf
      (fun r' t' => ∀ v', r' = some (.returned v') → KeepStCnt s0 t') := by
  obtain ⟨p', hp', hord, hL, -, -, hGl, -⟩ := id hG
  rw [hp] at hp'; cases hp'
  obtain ⟨ks, hks_gw, oKs, hoKs, hbKs, htyKs⟩ := hGl (nm "keccak_st") _ Types.gt_keccak_st
  obtain ⟨kp, hkp_gw, oKp, hoKp, hbKp, htyKp⟩ := hGl (nm "keccak_pad") _ Types.gt_keccak_pad
  obtain ⟨O, hO_gw, oN, hoN, hbN, htyN⟩ := hGl (nm "mpt_nib_scratch") _ Types.gt_mpt_nib_scratch
  have hE62 : MemSafe.heapEnd < 2 ^ 62 := by decide
  have hSE : MemSafe.heapEnd ≤ MemSafe.scratchEnd := by decide
  have hKssz : 200 ≤ oKs.size := by have := (hL.1 oKs hoKs).2.2.2.1; rw [htyKs] at this; exact le_trans (by decide) this
  have hKpsz : 136 ≤ oKp.size := by have := (hL.1 oKp hoKp).2.2.2.1; rw [htyKp] at this; exact le_trans (by decide) this
  have hOsz : 64 ≤ oN.size := by have := (hL.1 oN hoN).2.2.2.1; rw [htyN] at this; exact le_trans (by decide) this
  have hKslive := (hL.1 oKs hoKs).2.2.2.2
  have hKplive := (hL.1 oKp hoKp).2.2.2.2
  have hOlive := (hL.1 oN hoN).2.2.2.2
  have hKsreg : (guestC.ty oKs.ty).region = .heap := by rw [htyKs]; decide
  have hKpreg : (guestC.ty oKp.ty).region = .heap := by rw [htyKp]; decide
  have hOreg : (guestC.ty oN.ty).region = .heap := by rw [htyN]; decide
  rw [hKsreg] at hKslive; simp only [Region.Live, Obj.lo] at hKslive
  rw [hKpreg] at hKplive; simp only [Region.Live, Obj.lo] at hKplive
  rw [hOreg] at hOlive; simp only [Region.Live, Obj.lo] at hOlive
  have hK0 : Spec.Mpt.Leaves.KOK s0 ks kp :=
    ⟨hks_gw, hkp_gw, by rw [← hbKs]; exact (hL.1 oKs hoKs).1, by rw [← hbKp]; exact (hL.1 oKp hoKp).1,
      by have := hord.2.1; rw [hbKs] at hKslive; omega, by have := hord.2.1; rw [hbKp] at hKplive; omega⟩
  have hOse : O.toNat + 64 ≤ MemSafe.scratchEnd := by have := hord.2.1; rw [hbN] at hOlive; omega
  unfold Band3.wgsSuf
  refine hoare_decCallS (MemSafe.markSpec'_heap_mark guestCtx_code) fun u0 _ hu0 vs0 hvs0 callee0 vm st0 hRm _ _ => ?_
  rcases hu0.symm with rfl; rw [evs_nil] at hvs0; cases hvs0
  obtain ⟨hm0, hg0, hmark0⟩ := hRm (by simp [Good]) rfl
  obtain ⟨H0, -, -, hH0, -, -, -⟩ := AllocImpl.ptrsOf_some hp
  have hvm : vm = .val (.word H0) := by
    have h1 := hmark0 vm rfl
    have h2 := AllocImpl.lookup_of_gword hH0
    change s0.globals.lookup gHeap = some vm at h1
    rw [h2] at h1; exact Option.some.inj h1.symm
  subst hvm
  have hp0' : ptrsOf st0 = some p := (Spec.Mpt.ptrsOf_frame hg0).trans hp
  set u1 := setVarHOLFinite (nm "mark") (.val (.word H0)) { st0 with locals := s0.locals }
  have hkey1 : u1.locals.lookup (nm "key") = some (.val (.word KEY)) := by rw [lk_set_ne _ _ (by decide)]; exact hkey
  have hmk1 : u1.locals.lookup (nm "mark") = some (.val (.word H0)) := lk_set_self _ _ _
  refine hoare_decCallS (MemSafe.allocSpec_alloc guestCtx_code) fun u1' _ hu1' vs1 hvs1 callee1 vh st1 hRa _ _ => ?_
  subst hu1'; rw [evs_cons (ev_cw _ 32) evs_nil] at hvs1; cases hvs1
  obtain ⟨hm1, hg1, p1, hp1, hord1, hmono1, hq1⟩ := hRa (by simp [Good]) _ p rfl hp0' hord
  obtain ⟨H, rfl, hH8, ⟨hH1, hH2⟩, hHfree⟩ := hq1 _ rfl
  have h32 : (BitVec.ofNat 64 32).toNat = 32 := by decide
  rw [h32] at hH2 hHfree
  have hpH : p.hp ≤ H.toNat := by
    by_contra hlt; exact hHfree H.toNat le_rfl (by omega) (Or.inl ⟨hH1, by omega⟩)
  set u2 := setVarHOLFinite (nm "h") (.val (.word H)) { st1 with locals := u1.locals }
  have hkey2 : u2.locals.lookup (nm "key") = some (.val (.word KEY)) := by rw [lk_set_ne _ _ (by decide)]; exact hkey1
  have hH2l : u2.locals.lookup (nm "h") = some (.val (.word H)) := lk_set_self _ _ _
  have hmk2 : u2.locals.lookup (nm "mark") = some (.val (.word H0)) := by rw [lk_set_ne _ _ (by decide)]; exact hmk1
  have hg10 : ∀ g, g ≠ gHeap → st1.globals.lookup g = s0.globals.lookup g := fun g hgn => by
    have := hg1 g hgn; change st1.globals.lookup g = st0.globals.lookup g at this; rw [this, hg0]; rfl
  refine hoare_seq (R := fun r' t' => r' = none ∧ t'.locals = u2.locals ∧ ptrsOf t' = some p1 ∧
      (∀ g, g ≠ gHeap → t'.globals.lookup g = s0.globals.lookup g) ∧
      MemSafe.ModifiesOnly (fun a => Spec.Mpt.Leaves.KIn ks kp a ∨ Overlap H.toNat 32 a) s0.memory t'.memory)
    ?_ (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
  · refine hoare_callD (Spec.Mpt.Leaves.ret_keccak256 guestCtx_code Helpers.alignedDom_guestCtx
      Spec.Mpt.Leaves.domTop_guestCtx) fun u2' _ hu2' vs2 hvs2 callee2 v2 st2 hRk _ => ?_
    rcases hu2'.symm with rfl
    rw [evs_cons (ev_lw hkey2) (evs_cons (ev_cw _ 32) (evs_cons (ev_lw hH2l) evs_nil))] at hvs2
    cases hvs2
    have hK2 : Spec.Mpt.Leaves.KOK (u2.callEntryStateHOLFinite callee2) ks kp :=
      ⟨by unfold gword; dsimp only [u2, callEntryStateHOLFinite, setVarHOLFinite]; rw [hg10 Spec.Mpt.gKst (by decide)]; exact hK0.1,
       by unfold gword; dsimp only [u2, callEntryStateHOLFinite, setVarHOLFinite]; rw [hg10 Spec.Mpt.gKpad (by decide)]; exact hK0.2.1, hK0.2.2⟩
    obtain ⟨hg2, hmod2⟩ := hRk _ rfl KEY (BitVec.ofNat 64 32) H ks kp rfl hK2 (by have := hord1.2.1; omega)
    refine ⟨rfl, rfl, (Spec.Mpt.ptrsOf_frame hg2).trans hp1,
      fun g hgn => by show st2.globals.lookup g = _; rw [hg2]; exact hg10 g hgn,
      fun a ha => by show st2.memory a = s0.memory a; rw [hmod2 a ha, show (u2.callEntryStateHOLFinite callee2).memory = s0.memory from hm1.trans hm0]⟩
  · refine hoare_pre (P := fun t' => t'.locals = u2.locals ∧ ptrsOf t' = some p1 ∧
        (∀ g, g ≠ gHeap → t'.globals.lookup g = s0.globals.lookup g) ∧
        MemSafe.ModifiesOnly (fun a => Spec.Mpt.Leaves.KIn ks kp a ∨ Overlap H.toNat 32 a) s0.memory t'.memory)
      ?_ (fun _ _ h => h.2)
    refine hoare_decCallS (tl_mod.and (MemSafe.Loc.tl_keep guestCtx_code))
      fun u3 _ ⟨hl3, hp3, hg3, hmod3⟩ vs3 hvs3 callee3 v3 st3 ⟨htl, htl_ptrs⟩ _ _ => ?_
    have hO3 : gword (u3.callEntryStateHOLFinite callee3) (nm "mpt_nib_scratch") = some O := by
      unfold gword; dsimp only [callEntryStateHOLFinite]; rw [hg3 (nm "mpt_nib_scratch") (by decide)]; exact hO_gw
    obtain ⟨hgw_tl, hmod_tl⟩ := htl O hO3 hOse v3 rfl
    set u4 := setVarHOLFinite (nm "r") v3 { st3 with locals := u3.locals }
    have hmk4 : u4.locals.lookup (nm "mark") = some (.val (.word H0)) := by rw [lk_set_ne _ _ (by decide), hl3]; exact hmk2
    refine hoare_seq (R := fun r' t' => r' = none ∧ KeepStCnt s0 t' ∧ ptrsOf t' = some p)
      ?_ (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
    · refine hoare_callD (MemSafe.releaseSpec_heap_release guestCtx_code)
        fun u4' _ hu4' vs4 hvs4 callee4 v4 st4 hRrel _ => ?_
      rcases hu4'.symm with rfl
      rw [evs_cons (ev_lw hmk4) evs_nil] at hvs4; cases hvs4
      obtain ⟨hm4, hrel4, hg4⟩ := hRrel (by simp [Good]) H0 rfl
      have hp_st3 : ptrsOf st3 = some p1 := htl_ptrs.trans hp3
      have hp4 : ptrsOf st4 = some p := by
        obtain ⟨H0', F0', S0', hH0', hF0', hS0', hp_e⟩ := AllocImpl.ptrsOf_some hp
        obtain ⟨H1', F1', S1', -, hF1', hS1', hp1_e⟩ := AllocImpl.ptrsOf_some hp_st3
        have hF_eq : F1' = F0' := by
          have hf_u3 : gword u3 gFrame = some F0' := by unfold gword; rw [hg3 gFrame (by decide)]; exact hF0'
          have hfp_eq : p1.fp = p.fp := by
            obtain ⟨Hp, Fp, Sp, hHp, hFp, hSp, hpe⟩ := AllocImpl.ptrsOf_some hp3
            rw [hf_u3] at hFp; cases hFp; rw [hpe, hp_e]
          have h1 : F1'.toNat = p1.fp := by rw [hp1_e]
          have h2 : F0'.toNat = p.fp := by rw [hp_e]
          exact BitVec.eq_of_toNat_eq (by omega)
        have hS_eq : S1' = S0' := by
          have hs_u3 : gword u3 gScratch = some S0' := by unfold gword; rw [hg3 gScratch (by decide)]; exact hS0'
          have hsp_eq : p1.sp = p.sp := by
            obtain ⟨Hp, Fp, Sp, hHp, hFp, hSp, hpe⟩ := AllocImpl.ptrsOf_some hp3
            rw [hs_u3] at hSp; cases hSp; rw [hpe, hp_e]
          have h1 : S1'.toNat = p1.sp := by rw [hp1_e]
          have h2 : S0'.toNat = p.sp := by rw [hp_e]
          exact BitVec.eq_of_toNat_eq (by omega)
        have hF4 : gword st4 gFrame = some F0' := by
          unfold gword; rw [hg4 gFrame (by decide)]; dsimp only [u4, callEntryStateHOLFinite, setVarHOLFinite]
          rw [← hF_eq]; exact hF1'
        have hS4 : gword st4 gScratch = some S0' := by
          unfold gword; rw [hg4 gScratch (by decide)]; dsimp only [u4, callEntryStateHOLFinite, setVarHOLFinite]
          rw [← hS_eq]; exact hS1'
        have hH4 : gword st4 gHeap = some H0 := by unfold gword; rw [hrel4]
        have hHH : H0 = H0' := by unfold gword at hH0 hH0'; rw [hH0'] at hH0; exact Option.some.inj hH0.symm
        unfold ptrsOf; rw [hH4, hF4, hS4, hHH, hp_e]
      have hk4 : KeepStCnt s0 st4 := by
        refine keepStCnt_of_mod hG hp ?_ (R := fun a => Spec.Mpt.Leaves.KIn ks kp a ∨ Overlap O.toNat 64 a ∨ p.hp ≤ a.toNat) ?_ ?_
        · show st4.globals.lookup (nm "ws") = s0.globals.lookup (nm "ws")
          rw [hg4 (nm "ws") (by decide)]; change st3.globals.lookup (nm "ws") = _
          rw [hgw_tl]; exact hg3 (nm "ws") (by decide)
        · intro a ha
          show st4.memory a = s0.memory a
          rw [hm4]; change st3.memory a = s0.memory a
          rw [hmod_tl a (fun h => ha (Or.inr (Or.inl h)))]
          refine hmod3 a ?_
          rintro (hk | ⟨ha8, ha1, -⟩)
          · exact ha (Or.inl hk)
          · exact ha (Or.inr (Or.inr (by omega)))
        · intro a _ hlt _ ho hR
          rcases hR with hk | ho64 | hge
          · rcases hk with ⟨k1, k2⟩ | ⟨k1, k2⟩
            · exact not_in_other_obj hL hoKs (by rw [htyKs]; decide) (by rw [htyKs]; decide) ho
                ⟨by simp only [Obj.lo]; rw [hbKs]; exact k1, by simp only [Obj.hi]; rw [hbKs]; omega⟩
            · exact not_in_other_obj hL hoKp (by rw [htyKp]; decide) (by rw [htyKp]; decide) ho
                ⟨by simp only [Obj.lo]; rw [hbKp]; exact k1, by simp only [Obj.hi]; rw [hbKp]; omega⟩
          · exact not_overlap_other_obj hL hoN (by rw [htyN]; decide) (by rw [htyN]; decide)
              (by simp only [Obj.lo]; rw [hbN]) (by simp only [Obj.hi]; rw [hbN]; omega) ho ho64
          · omega
      exact ⟨rfl, keepStCnt_congr rfl rfl rfl rfl hk4, hp4⟩
    · refine hoare_pre (P := fun t' => KeepStCnt s0 t' ∧ ptrsOf t' = some p) ?_ (fun _ _ h => h.2)
      refine hoare_seq (R := fun r' t' => (r' = none ∧ KeepStCnt s0 t' ∧ ptrsOf t' = some p) ∨
          (r' ≠ none ∧ ∀ v', r' = some (.returned v') → KeepStCnt s0 t'))
        (hoare_ite (hoare_return fun t' _ ht' _ _ => Or.inr ⟨by simp, fun _ _ => ht'.1.1⟩)
          (hoare_skip fun t' _ ht' => Or.inl ⟨rfl, ht'.1⟩))
        (fun _ _ _ hr' _ h => h.elim (fun h1 => absurd h1.1 hr') (fun h2 => h2.2)) ?_
      refine hoare_pre (P := fun t' => KeepStCnt s0 t' ∧ ptrsOf t' = some p) ?_
        (fun _ _ h => h.elim (fun h1 => h1.2) (fun h2 => absurd rfl h2.1))
      refine hoare_decCallS ((Spec.Mpt.Leaves.freshFoot_rlp_decode_fully' guestCtx_code).and
        (funSpec_bal_gw_ws (by decide_cbv))) fun u5 _ ⟨hk5, hp5⟩ vs5 hvs5 callee5 v5 st5 ⟨hff, hgw5⟩ _ _ => ?_
      obtain ⟨p5', -, -, -, hmod5, -⟩ := hff v5 rfl p hp5 hord trivial
      have hk6 : KeepStCnt s0 st5 := by
        refine ⟨hgw5.trans hk5.1, fun w hw hnn => ?_⟩
        obtain ⟨⟨c1, c2, -⟩, ⟨c4, c5, -⟩⟩ := ws_st_cells hG hp hw hnn
        have ⟨hk5a, hk5b⟩ := hk5.2 w hw hnn
        have e1 : st5.memory (w + BitVec.ofNat 64 32) = u5.memory (w + BitVec.ofNat 64 32) := by
          by_contra hne; exact hmod5 _ hne (Or.inl ⟨c1, c2⟩)
        have e2 : st5.memory (MemSafe.rd s0.memory (w + BitVec.ofNat 64 32) + BitVec.ofNat 64 24) =
            u5.memory (MemSafe.rd s0.memory (w + BitVec.ofNat 64 32) + BitVec.ofNat 64 24) := by
          by_contra hne; exact hmod5 _ hne (Or.inl ⟨c4, c5⟩)
        exact ⟨e1.trans hk5a, e2.trans hk5b⟩
      refine hoare_seq (R := fun r' t' => (r' = none ∧ KeepStCnt s0 t') ∨
          (r' ≠ none ∧ ∀ v', r' = some (.returned v') → KeepStCnt s0 t'))
        (hoare_ite (hoare_return fun t' _ ht' _ _ => Or.inr ⟨by simp, fun _ _ => by rw [ht'.1]; exact keepStCnt_congr rfl rfl rfl rfl hk6⟩)
          (hoare_skip fun t' _ ht' => Or.inl ⟨rfl, by rw [ht'.1]; exact keepStCnt_congr rfl rfl rfl rfl hk6⟩))
        (fun _ _ _ hr' _ h => h.elim (fun h1 => absurd h1.1 hr') (fun h2 => h2.2)) ?_
      refine hoare_pre (P := fun t' => KeepStCnt s0 t') ?_
        (fun _ _ h => h.elim (fun h1 => h1.2) (fun h2 => absurd rfl h2.1))
      refine hoare_seq (R := fun r' t' => (r' = none ∧ KeepStCnt s0 t') ∨
          (r' ≠ none ∧ ∀ v', r' = some (.returned v') → KeepStCnt s0 t'))
        (hoare_ite (fun u _ _ htr => by
            revert htr; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
            split
            · split <;> (intro _; exact Or.inr ⟨by simp, fun _ h => by cases h⟩)
            · intro _; exact Or.inr ⟨by simp, fun _ h => by cases h⟩)
          (hoare_skip fun t' _ ht' => Or.inl ⟨rfl, ht'.1⟩))
        (fun _ _ _ hr' _ h => h.elim (fun h1 => absurd h1.1 hr') (fun h2 => h2.2)) ?_
      refine hoare_pre (P := fun t' => KeepStCnt s0 t') ?_
        (fun _ _ h => h.elim (fun h1 => h1.2) (fun h2 => absurd rfl h2.1))
      refine hoare_decCallS (pure_keep_stCnt (by decide_cbv)) fun u6 _ hk6' _ _ _ _ st6 hk_u _ _ => ?_
      exact hoare_return fun t' _ ht' _ _ _ _ => by
        rw [ht']; exact keepStCnt_congr rfl rfl rfl rfl (keepStCnt_trans hk6' (keepStCnt_congr rfl rfl rfl rfl hk_u))

/-! ## 4. `record_pre_state_read` and `idx_start_storage`'s `isRecBody` -/

/-- `record_pre_state_read(addr)` writes only to `bs + 72` (`tHTb20 ≠ tHTh32`) and fresh heap → `KeepStCnt`! -/
theorem rpsr_keep_stCnt :
    FunSpec σ guestCtx (nm "record_pre_state_read") (fun vs s r t =>
      ∀ Γ p ADDR, vs = [.val (.word ADDR)] →
        G guestC (guestHooksR (σ := σ)) Γ s → ptrsOf s = some p →
        MemSafe.Bal.BsNN s Γ → MemSafe.Bal.SrcKey Γ ADDR 20 tHTb20 →
        ∀ v, r = .returned v → KeepStCnt s t) := by
  intro vs body callee rs hl s0 hs0 hloc r hr Γ p ADDR hvs hG hp hBs hkey v hv
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, rfl, hsA, hlA⟩ := Spec.lookupCode_one MemSafe.Bal.code_record_pre_state_read hl
  simp only [List.cons.injEq, and_true] at hvs; subst hvs
  have hA0 : s0.locals.lookup (nm "addr") = some (.val (.word ADDR)) := by rw [hloc]; exact hlA
  obtain ⟨oBs, hoBs, htyBs, hwBs⟩ := hBs
  obtain ⟨p', hp', hord, hL, hSl, -, -, hW⟩ := id hG
  rw [hp] at hp'; cases hp'
  have hszBs : 80 ≤ oBs.size := by have := (hL.1 oBs hoBs).2.2.2.1; rw [htyBs] at this; exact le_trans (by decide) this
  have hsl9 : oBs.HasSlot 9 := by unfold Obj.HasSlot; omega
  have hslot9 : (guestC.ty oBs.ty).slot 9 = .ptr tHTb20 := by rw [htyBs]; decide
  have hcel9 : oBs.cell 9 = oBs.base + BitVec.ofNat 64 72 := rfl
  have hfitB : Fits Γ (.ptr tHTb20) (MemSafe.rd s0.memory (oBs.base + BitVec.ofNat 64 72)) := by
    have := hSl oBs hoBs 9 hsl9
    rw [hslot9, hcel9] at this; exact this
  obtain ⟨oB, hoB, hbB, htyB⟩ := hfitB
  have hko20 : MemSafe.HtabEntries.KeyOut s0 oB.base ADDR (hdr s0.memory oB.base 0).toNat p.hp := by
    have htw := (htabHooks_guestR (σ := σ)).get Γ s0 oB (by rw [htyB]; decide) (hW oB hoB)
    have hkl : (hdr s0.memory oB.base 0).toNat = 20 := by
      have := htw.2.2.2.2.2; unfold KLOK at this; rw [this, htyB]; decide
    rw [hkl]; exact MemSafe.Bal.keyOut_of_srcKey hord hL htw (by rw [htyB]; decide) htyB hkey
  have H : Hoare σ guestCtx (fun u => u = s0) MemSafe.Bal.rprBody
      (fun r' t' => ∀ v', r' = some (.returned v') → KeepStCnt s0 t') := by
    unfold MemSafe.Bal.rprBody
    refine hoare_seq (R := fun r' t' => r' = none ∧ KeepStCnt s0 t')
      ?_ (fun _ _ _ hr' _ h => absurd h.1 hr')
      (hoare_pre (hoare_return fun t' _ h _ _ _ _ => keepStCnt_congr rfl rfl rfl rfl h) (fun _ _ h => h.2))
    refine hoare_callD htab_set_keep_stCnt_keyOut fun u _ hu vs1 hvs1 callee1 v1 st1 hset _ => ?_
    rcases hu.symm with rfl
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs1
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
    rw [evs_nil] at hr3; cases hr3
    have hgl : s0.globals.lookup (nm "bs") = some (.val (.word oBs.base)) := AllocImpl.lookup_of_gword hwBs
    have ha1' := MemSafe.HtabEntries.lp_ev_ld (ev_add2 (MemSafe.HtabEntries.ev_gv hgl) (ev_cw _ 72)) ha1
    subst ha1'
    rw [ev_lw hA0] at ha2; cases ha2
    rw [ev_cw] at ha3; cases ha3
    exact ⟨rfl, hset Γ p oB ADDR (BitVec.ofNat 64 1) (by rw [hbB])
      (Frames.G_congr (s := s0) (Rec.foldOK_guestR (σ := σ)).hH rfl rfl rfl rfl hG) hp
      hoB (by rw [htyB]; decide) (by rw [htyB]; decide) hko20 v1 rfl⟩
  have hres := H s0 hs0 rfl (by rw [hr, hv]; trivial)
  rw [hr, hv] at hres
  exact hres v rfl

/-- Helper: `isRecBody` (after `rec := alloc(32)` in `idx_start_storage`) keeps `stCnt`! -/
theorem isRec_keep_stCnt {Γ : Gam} {p0 p1 : Ptrs} {s0 : State σ} {REC KB : BitVec 64}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s0) (hp1 : ptrsOf s0 = some p1)
    (hREC_loc : s0.locals.lookup (nm "rec") = some (.val (.word REC)))
    (hKB_loc : s0.locals.lookup (nm "kb") = some (.val (.word KB)))
    (hV_loc : ∃ a b c d : BitVec 64, s0.locals.lookup (nm "v") = some (wv [a, b, c, d]))
    (hBlk : MemSafe.Bal.Blk p0 REC 32 Γ s0)
    (hKB_obj : ∃ oK ∈ Γ, oK.base = KB ∧ oK.ty = tB64)
    (hIS_obj : ∃ oI ∈ Γ, gword s0 (nm "bal_idx_stor") = some oI.base ∧ oI.ty = tHTh60)
    (hWS_below : ∀ w : BitVec 64, gword s0 (nm "ws") = some w → nullMax ≤ w.toNat →
      (w + BitVec.ofNat 64 32).toNat < p0.hp ∧
      (MemSafe.rd s0.memory (w + BitVec.ofNat 64 32) + BitVec.ofNat 64 24).toNat < p0.hp) :
    Hoare σ guestCtx (fun u => u = s0) MemSafe.Bal.isRecBody
      (fun r' t' => ∀ v', r' = some (.returned v') → KeepStCnt s0 t') := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hH := hF.hH
  obtain ⟨p1', hp1', hord1, hL1, -, -, -, -⟩ := id hG
  rw [hp1] at hp1'; cases hp1'
  obtain ⟨oK, hoK, hbK, htyK⟩ := hKB_obj
  obtain ⟨oI, hoI, hI_gw, htyI⟩ := hIS_obj
  obtain ⟨va, vb, vc, vd, hV⟩ := hV_loc
  have hKsz : 64 ≤ oK.size := by have := (hL1.1 oK hoK).2.2.2.1; rw [htyK] at this; exact le_trans (by decide) this
  have hKlive := (hL1.1 oK hoK).2.2.2.2
  have hKreg : (guestC.ty oK.ty).region = .heap := by rw [htyK]; decide
  rw [hKreg] at hKlive; simp only [Region.Live, Obj.lo] at hKlive
  have hE62 : MemSafe.heapEnd < 2 ^ 62 := by decide
  have hSE : MemSafe.heapEnd ≤ MemSafe.scratchEnd := by decide
  have hKse : KB.toNat + 64 ≤ MemSafe.scratchEnd := by have := hord1.2.1; rw [hbK] at hKlive; omega
  have hgw_st_is := funSpec_bal_gw_is (σ := σ) (f := nm "st_le64") (by decide_cbv)
  have hgw_mc_is := funSpec_bal_gw_is (σ := σ) (f := nm "memcpy") (by decide_cbv)
  set Inv : State σ → Prop := fun u =>
    ∃ Γu pu, G guestC (guestHooksR (σ := σ)) Γu u ∧ ptrsOf u = some pu ∧ Ext Γ Γu ∧
    u.locals = s0.locals ∧ gword u (nm "bal_idx_stor") = some oI.base ∧ KeepStCnt s0 u
  have hBuf_ext : ∀ {Γu : Gam} {pu : Ptrs} {u : State σ},
      G guestC (guestHooksR (σ := σ)) Γu u → ptrsOf u = some pu → Ext Γ Γu →
      ∀ o n : Nat, o + n ≤ 64 → BufOK guestC Γu pu (KB + BitVec.ofNat 64 o).toNat n := by
    intro Γu pu u hGu hpu hext o n hon a ⟨ha8, ha1, ha2⟩
    obtain ⟨pu', hpu', hordu, hLu, -⟩ := id hGu
    rw [hpu] at hpu'; cases hpu'
    obtain ⟨oK', hoK', hbK', htyK', hszK'⟩ := hext oK hoK
    have hKBo : (KB + BitVec.ofNat 64 o).toNat = KB.toNat + o := by
      have := hord1.2.1; rw [hbK] at hKlive
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
    rw [hKBo] at ha1 ha2
    have hKB8 : KB.toNat % 8 = 0 := by have := (hL1.1 oK hoK).1; unfold Obj.lo at this; rw [hbK] at this; exact this
    refine Or.inl ⟨oK', hoK', (a.toNat - KB.toNat) / 8, ?_, ?_, ?_⟩
    · unfold Obj.HasSlot; omega
    · rw [htyK', htyK]
      have hfix : (guestC.ty tB64).fixed = [] := by decide
      have hrest : (guestC.ty tB64).rest = .scalar := by decide
      simp [TyD.slot, hfix, hrest]
    · apply BitVec.eq_of_toNat_eq; unfold Obj.cell; rw [hbK', hbK]
      have := hord1.2.1; rw [hbK] at hKlive
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
      omega
  have hStep_mc : ∀ (o n : Nat) (e : ExpHOL 64), o + n ≤ 64 → n < 2 ^ 64 →
      Hoare σ guestCtx Inv (callD (nm "memcpy") [.op .add [lv (nm "kb"), cw o], e, cw n])
        (fun r' t' => r' = none ∧ Inv t') := by
    intro o n e hon hn
    have hmc_fs : FunSpec σ guestCtx (nm "memcpy") (fun vs s r t => Good (some r) → ¬ Abortive r → ∀ Γ, G guestC (guestHooksR (σ := σ)) Γ s →
        (∃ p, ptrsOf s = some p ∧ ArgsOK guestC Γ p MemSafe.Bal.mcSg.params vs) → ReqOK [] s Γ →
        ∃ Γ' p p', SumCore guestC (guestHooksR (σ := σ)) MemSafe.Bal.mcSg (fun a => ProtCell guestC Γ a ∧ CapPW [] s Γ a) Γ s vs r t Γ' p p' ∧ True) :=
      MemSafe.Bal.mc_cs
    refine hoare_callD ((hmc_fs.and (MemSafe.Helpers.foot_memcpy guestCtx_code Helpers.alignedDom_guestCtx)).and hgw_mc_is)
      fun u _ ⟨Γu, pu, hGu, hpu, hext, hlu, hIu, hku⟩ vs1 hvs1 callee1 v1 st1 ⟨⟨hcs, hfoot⟩, hgi1⟩ _ => ?_
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs1
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
    rw [evs_nil] at hr3; cases hr3
    rw [ev_add2 (ev_lw (hlu ▸ hKB_loc)) (ev_cw _ o)] at ha1; cases ha1
    rw [ev_cw] at ha3; cases ha3
    have hnn : (BitVec.ofNat 64 n).toNat = n := by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt hn]
    have hKBo : (KB + BitVec.ofNat 64 o).toNat = KB.toNat + o := by
      have := hord1.2.1; rw [hbK] at hKlive
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
    have hGce : G guestC (guestHooksR (σ := σ)) Γu (u.callEntryStateHOLFinite callee1) :=
      Frames.G_congr hH rfl rfl rfl rfl hGu
    have hArgs : ArgsOK guestC Γu pu MemSafe.Bal.mcSg.params
        [.val (.word (KB + BitVec.ofNat 64 o)), a2, .val (.word (BitVec.ofNat 64 n))] :=
      MemSafe.HtabEntries.argsOK3 ⟨KB + BitVec.ofNat 64 o, BitVec.ofNat 64 n, rfl, by simp [argW, MemSafe.wordOf],
        by rw [hnn]; simpa using hBuf_ext hGu hpu hext o n hon⟩ trivial trivial
    obtain ⟨Γ', p1a, p2a, hcore, -⟩ := hcs (by simp [Good]) (by simp [Abortive]) Γu hGce ⟨pu, hpu, hArgs⟩ (fun _ h => by cases h)
    obtain ⟨hp1a, hp2a, -, hext', -, hG', -⟩ := hcore
    have hp1e : p1a = pu := by change ptrsOf u = some p1a at hp1a; rw [hpu] at hp1a; exact Option.some.inj hp1a.symm
    subst hp1e
    obtain ⟨hg1, hm1⟩ := hfoot (by simp [Good]) ⟨KB + BitVec.ofNat 64 o, BitVec.ofNat 64 n, rfl, rfl, Or.inr (by omega)⟩
    have hmod_kb : MemSafe.ModifiesOnly (Overlap (KB.toNat + o) n) u.memory st1.memory := fun a ha => hm1 a (by
      rintro ⟨D, N', hD, hN', hov⟩
      simp [argW, MemSafe.wordOf] at hD hN'; subst hD hN'; rw [hKBo, hnn] at hov; exact ha hov)
    have hk_step : KeepStCnt s0 st1 := keepStCnt_step_mod hG hp1 hku
      (by show st1.globals.lookup _ = _; rw [hg1]; exact hku.1) hmod_kb
      (fun a _ _ _ hx hov => not_overlap_other_obj hL1 hoK (by rw [htyK]; decide) (by rw [htyK]; decide)
        (by simp only [Obj.lo]; rw [hbK]; omega) (by simp only [Obj.hi]; rw [hbK]; omega) hx hov)
    refine ⟨rfl, Γ', p2a, Frames.G_congr hH rfl rfl rfl rfl hG', hp2a, Frames.ext_trans hext hext',
      hlu, by unfold gword at hIu ⊢; dsimp only; rw [hgi1]; exact hIu,
      keepStCnt_congr rfl rfl rfl rfl hk_step⟩
  unfold MemSafe.Bal.isRecBody
  -- Step 1: `.store (lv (nm "rec")) (lv (nm "v"))`
  refine hoare_seq (R := fun r' t' => r' = none ∧ Inv t')
    ?_ (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
  · refine hoare_store fun u _ hu w v mem hw hv hmem => ?_
    rcases hu.symm with rfl
    rw [ev_lw hREC_loc] at hw; cases hw
    rw [ev_lv, hV] at hv; cases hv
    have hfl : flattenHOL (wv [va, vb, vc, vd]) = [.word va, .word vb, .word vc, .word vd] := by simp [wv, flattenHOL]
    rw [hfl] at hmem
    obtain ⟨hmod, -⟩ := Helpers.stores_mod hmem
    obtain ⟨q, hq, h8, hlt, hc⟩ := hBlk
    have hb : ∀ a, (∃ j, j < 4 ∧ a = REC + BitVec.ofNat 64 (8 * j)) → ¬ InObj Γ a.toNat ∧ ¬ p0.Allocated a.toNat := by
      rintro a ⟨j, hj, rfl⟩
      have hto : (REC + BitVec.ofNat 64 (8 * j)).toNat = REC.toNat + 8 * j := by
        rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega), Nat.mod_eq_of_lt (by omega)]
      have hca := hc (REC + BitVec.ofNat 64 (8 * j)).toNat (by omega) (by omega)
      exact ⟨hca.1, hca.2.1⟩
    have hGu : G guestC (guestHooksR (σ := σ)) Γ { s0 with memory := mem } :=
      G_frame hH hG rfl (fun _ _ _ => rfl) (fun _ _ => rfl) rfl rfl (fun a ha => hmod a fun ha' => (hb a ha').1 ha)
    have hku : KeepStCnt s0 { s0 with memory := mem } := by
      refine ⟨rfl, fun w hw hnn => ?_⟩
      obtain ⟨c1, c2⟩ := hWS_below w hw hnn
      obtain ⟨⟨d1, -, -, -⟩, ⟨e1, -, -, -⟩⟩ := ws_st_cells hG hp1 hw hnn
      exact ⟨hmod _ fun h => (hb _ h).2 (Or.inl ⟨d1, c1⟩), hmod _ fun h => (hb _ h).2 (Or.inl ⟨e1, c2⟩)⟩
    exact ⟨rfl, Γ, p1, hGu, hp1, Frames.ext_refl _, rfl, hI_gw, hku⟩
  -- Step 2: `iaSt` (`st_le64(kb, bal_index)`)
  refine hoare_pre (P := Inv) ?_ (fun _ _ h => h.2)
  refine hoare_seq (R := fun r' t' => r' = none ∧ Inv t')
    ?_ (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
  · unfold MemSafe.Bal.iaSt
    have hst_fs : FunSpec σ guestCtx (nm "st_le64") (fun vs s r t => Good (some r) → ¬ Abortive r → ∀ Γ, G guestC (guestHooksR (σ := σ)) Γ s →
        (∃ p, ptrsOf s = some p ∧ ArgsOK guestC Γ p MemSafe.Bal.stSg.params vs) → ReqOK [] s Γ →
        ∃ Γ' p p', SumCore guestC (guestHooksR (σ := σ)) MemSafe.Bal.stSg (fun a => ProtCell guestC Γ a ∧ CapPW [] s Γ a) Γ s vs r t Γ' p p' ∧ True) :=
      MemSafe.Bal.st_cs
    refine hoare_callD ((hst_fs.and (MemSafe.Helpers.foot_st_le64 guestCtx_code Helpers.alignedDom_guestCtx)).and hgw_st_is)
      fun u _ ⟨Γu, pu, hGu, hpu, hext, hlu, hIu, hku⟩ vs1 hvs1 callee1 v1 st1 ⟨⟨hcs, hfoot⟩, hgi1⟩ _ => ?_
    obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs1
    obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    rw [ev_lw (hlu ▸ hKB_loc)] at ha1; cases ha1
    have hGce : G guestC (guestHooksR (σ := σ)) Γu (u.callEntryStateHOLFinite callee1) :=
      Frames.G_congr hH rfl rfl rfl rfl hGu
    have hArgs : ArgsOK guestC Γu pu MemSafe.Bal.stSg.params [.val (.word KB), a2] :=
      MemSafe.HtabEntries.argsOK2 ⟨KB, rfl, by simpa using hBuf_ext hGu hpu hext 0 8 (by omega)⟩ trivial
    obtain ⟨Γ', p1a, p2a, hcore, -⟩ := hcs (by simp [Good]) (by simp [Abortive]) Γu hGce ⟨pu, hpu, hArgs⟩ (fun _ h => by cases h)
    obtain ⟨hp1a, hp2a, -, hext', -, hG', -⟩ := hcore
    have hp1e : p1a = pu := by change ptrsOf u = some p1a at hp1a; rw [hpu] at hp1a; exact Option.some.inj hp1a.symm
    subst hp1e
    obtain ⟨hg1, hm1⟩ := hfoot (by simp [Good]) ⟨KB, rfl, by omega⟩
    have hmod_kb : MemSafe.ModifiesOnly (Overlap KB.toNat 8) u.memory st1.memory := fun a ha => hm1 a (by
      rintro ⟨D, hD, hov⟩
      simp [argW, MemSafe.wordOf] at hD; subst hD; exact ha hov)
    have hk_step : KeepStCnt s0 st1 := keepStCnt_step_mod hG hp1 hku
      (by show st1.globals.lookup _ = _; rw [hg1]; exact hku.1) hmod_kb
      (fun a _ _ _ hx hov => not_overlap_other_obj hL1 hoK (by rw [htyK]; decide) (by rw [htyK]; decide)
        (by simp only [Obj.lo]; rw [hbK]) (by simp only [Obj.hi]; rw [hbK]; omega) hx hov)
    refine ⟨rfl, Γ', p2a, Frames.G_congr hH rfl rfl rfl rfl hG', hp2a, Frames.ext_trans hext hext',
      hlu, by unfold gword at hIu ⊢; dsimp only; rw [hgi1]; exact hIu,
      keepStCnt_congr rfl rfl rfl rfl hk_step⟩
  -- Step 3: `iaMc` (`memcpy(kb+8, addr, 20)`)
  refine hoare_pre (P := Inv) ?_ (fun _ _ h => h.2)
  refine hoare_seq (R := fun r' t' => r' = none ∧ Inv t')
    (hStep_mc 8 20 _ (by omega) (by decide)) (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
  -- Step 4: `isMc28` (`memcpy(kb+28, key, 32)`)
  refine hoare_pre (P := Inv) ?_ (fun _ _ h => h.2)
  refine hoare_seq (R := fun r' t' => r' = none ∧ Inv t')
    (hStep_mc 28 32 _ (by omega) (by decide)) (fun _ _ _ hr' _ h => absurd h.1 hr') ?_
  -- Step 5: `htab_set(bal_idx_stor, kb, rec); return v`
  refine hoare_pre (P := Inv) ?_ (fun _ _ h => h.2)
  refine hoare_seq (R := fun r' t' => r' = none ∧ KeepStCnt s0 t')
    ?_ (fun _ _ _ hr' _ h => absurd h.1 hr')
    (hoare_pre (hoare_return fun t' _ h _ _ _ _ => keepStCnt_congr rfl rfl rfl rfl h) (fun _ _ h => h.2))
  refine hoare_callD htab_set_keep_stCnt fun u _ ⟨Γu, pu, hGu, hpu, hext, hlu, hIu, hku⟩ vs1 hvs1 callee1 v1 st1 hset _ => ?_
  obtain ⟨a1, r1, rfl, ha1, hr1⟩ := evs_cons_inv hvs1
  obtain ⟨a2, r2, rfl, ha2, hr2⟩ := evs_cons_inv hr1
  obtain ⟨a3, r3, rfl, ha3, hr3⟩ := evs_cons_inv hr2
  rw [evs_nil] at hr3; cases hr3
  have hgv : ev u (MemSafe.Bal.gvE "bal_idx_stor") = some (.val (.word oI.base)) := by
    unfold MemSafe.Bal.gvE; rw [Spec.ev_gv]; exact AllocImpl.lookup_of_gword hIu
  rw [hgv] at ha1; cases ha1
  rw [ev_lw (hlu ▸ hKB_loc)] at ha2; cases ha2
  rw [ev_lw (hlu ▸ hREC_loc)] at ha3; cases ha3
  obtain ⟨oI', hoI', hbI', htyI', -⟩ := hext oI hoI
  obtain ⟨-, -, -, -, -, -, -, hWu⟩ := id hGu
  have htw := (htabHooks_guestR (σ := σ)).get Γu u oI' (by rw [htyI', htyI]; decide) (hWu oI' hoI')
  have hkl : (hdr u.memory oI'.base 0).toNat = 60 := by
    have := htw.2.2.2.2.2; unfold KLOK at this; rw [this, htyI', htyI]; decide
  have hbuf60 : BufOK guestC Γu pu KB.toNat (hdr u.memory oI'.base 0).toNat := by
    rw [hkl]; simpa using hBuf_ext hGu hpu hext 0 60 (by omega)
  have hk_set := hset Γu pu oI' KB REC (by rw [hbI'])
    (Frames.G_congr hH rfl rfl rfl rfl hGu) hpu hoI'
    (by rw [htyI', htyI]; decide) (by rw [htyI', htyI]; decide) hbuf60 v1 rfl
  exact ⟨rfl, keepStCnt_trans hku (keepStCnt_congr rfl rfl rfl rfl hk_set)⟩

end InitECandidate.Solver.Band6.KeepStCnt

#print axioms InitECandidate.Solver.Band6.KeepStCnt.wsr_keep_stCnt
#print axioms InitECandidate.Solver.Band6.KeepStCnt.wgsSuf_keep_stCnt
#print axioms InitECandidate.Solver.Band6.KeepStCnt.rpsr_keep_stCnt
#print axioms InitECandidate.Solver.Band6.KeepStCnt.isRec_keep_stCnt
