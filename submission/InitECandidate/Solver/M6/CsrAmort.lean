import InitECandidate.Solver.Stage4.WstAmort
import InitECandidate.Solver.M6.FillAmort
import InitECandidate.Solver.MemSafe.CsrCost.StageI

/-!
# M6: Pure-heap amortized `compute_state_root` (`CsrCost`: `2.067e24 → 0.00131e24`, 1,575× drop!)

Replaces the two huge per-account trie bounds inside `csr_s_1` (`mpt_from_witness`: `3.31e17`,
`mpt_root`: `7.18e17`) with their pure-heap amortized counterparts:
- **`mfw_amhp`**: `mpt_from_witness` at `1 + Stage4.dwtmBnFast + 4 ≈ 60.2B` normal amortized ticks
  (via `Stage4.dwtm_amhp` + `mpt_new` cost 3).
- **`mr8_amhp`**: `mpt_root` at `M6.FillAmort.bMrAmN ≈ 20.33M` normal amortized ticks
  (via `M6.FillAmort.mpt_root_amhp`).

Reuses `FourthCsrCaller.cstage_pass_typed` (`while pass < 2`, `~6.57e14`) and
`FourthCsrState.cstage_state_bounded` (`~2.00e19`) as black boxes, then converts back to
`Inv.CostP` via `Tight2.amhp_to_costP_tight` right after the `while i < cap` loop!
-/

set_option autoImplicit false
set_option maxRecDepth 400000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.M6.CsrAmort
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe hiding rd InR ModifiesOnly
open InitECandidate.Solver.MemSafe.WaveHelpers
open InitECandidate.Solver.MemSafe.Dn InitECandidate.Solver.MemSafe.Ins InitECandidate.Solver.MemSafe.Helpers
open InitECandidate.Solver.MemSafe.Hooks InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Trie InitECandidate.Solver.Band7
open InitECandidate.Solver.Tight2
open InitECandidate.Solver.HpAm (hpOf hpOf_of)
open InitECandidate.Solver.Stage4

variable {σ : Type}

/-! ## 1. `HpMono` checker for `csr_j_1` and `mpt_new` -/

def csrHpMonoEntries : EntryList := [
  fnEntry Guest.Software.guestFn_trap_with,
  fnEntry Guest.Software.guestFn_scratch_alloc,
  fnEntry Guest.Software.guestFn_scratch_mark,
  fnEntry Guest.Software.guestFn_scratch_release,
  fnEntry Guest.Software.guestFn_memcpy,
  fnEntry Guest.Software.guestFn_memzero,
  fnEntry Guest.Software.guestFn_memeq,
  fnEntry Guest.Software.guestFn_min,
  fnEntry Guest.Software.guestFn_u256_is_zero,
  fnEntry Guest.Software.guestFn_u256_limb,
  fnEntry Guest.Software.guestFn_bit_length64,
  fnEntry Guest.Software.guestFn_u256_bit_length,
  fnEntry Guest.Software.guestFn_u256_byte_length,
  fnEntry Guest.Software.guestFn_u256_to_be_min,
  fnEntry Guest.Software.guestFn_keccak_f1600,
  fnEntry Guest.Software.guestFn_keccak_absorb_block,
  fnEntry Guest.Software.guestFn_keccak256,
  fnEntry Guest.Software.guestFn_rlp_be_len,
  fnEntry Guest.Software.guestFn_rlp_put_be,
  fnEntry Guest.Software.guestFn_rlp_write_header,
  fnEntry Guest.Software.guestFn_rlp_encode_bytes,
  fnEntry Guest.Software.guestFn_htab_first_diff,
  fnEntry Guest.Software.guestFn_htab_find_leaf,
  fnEntry Guest.Software.guestFn_htab_has,
  fnEntry Guest.Software.guestFn_htab_new_node,
  fnEntry Guest.Software.guestFn_htab_new_leaf,
  fnEntry Guest.Software.guestFn_htab_new_internal,
  fnEntry Guest.Software.guestFn_htab_grow,
  fnEntry Guest.Software.guestFn_htab_set,
  fnEntry Guest.Software.guestFn_htab_item,
  fnEntry Guest.Software.guestFn_mpt_fail,
  fnEntry Guest.Software.guestFn_key_to_nibbles,
  fnEntry Guest.Software.guestFn_common_prefix_length,
  fnEntry Guest.Software.guestFn_nibbles_concat,
  fnEntry Guest.Software.guestFn_node_new_leaf,
  fnEntry Guest.Software.guestFn_node_new_ext,
  fnEntry Guest.Software.guestFn_node_new_branch,
  fnEntry Guest.Software.guestFn_node_invalidate,
  fnEntry Guest.Software.guestFn_mpt_new,
  fnEntry Guest.Software.guestFn_mpt_nibble_key,
  fnEntry Guest.Software.guestFn__create_branch_from_two_leaves,
  fnEntry Guest.Software.guestFn__insert_into_leaf,
  fnEntry Guest.Software.guestFn__split_extension,
  fnEntry Guest.Software.guestFn__mpt_insert_node,
  fnEntry Guest.Software.guestFn__collapse_branch,
  fnEntry Guest.Software.guestFn__delete_ext_finish,
  fnEntry Guest.Software.guestFn__mpt_delete_node_body,
  fnEntry Guest.Software.guestFn__mpt_delete_node,
  fnEntry Guest.Software.guestFn_mpt_set
]

def csrHpMonoNames : List MlS := csrHpMonoEntries.map Prod.fst

private theorem csrHpMonoEntries_valid : ∀ e ∈ csrHpMonoEntries, guestCode e.1 = some e.2 := by
  intro e he
  simp only [csrHpMonoEntries, List.mem_cons, List.not_mem_nil, or_false] at he
  rcases he with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 3) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 13) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 14) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 15) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 16) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 17) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 18) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 31) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 42) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 43) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 77) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 78) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 79) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 88) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 101) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 102) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 103) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 118) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 119) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 120) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 122) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 130) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 131) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 133) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 134) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 135) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 136) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 137) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 138) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 143) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 246) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 248) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 251) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 252) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 256) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 257) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 258) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 259) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 268) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 270) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 272) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 273) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 274) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 275) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 276) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 277) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 278) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 279) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 280) (by decide)) ⟨_, rfl⟩

private theorem csrHpMonoClosed : HpMonoClosed csrHpMonoNames guestCode :=
  hpMonoClosed_of_entries csrHpMonoEntries_valid (by decide_cbv)

private theorem csrHpMono_prog {p : ProgHOL 64} (hp : hpMonoB csrHpMonoNames p = true) :
    ∀ (s : State σ), InCtx s guestCtx → HpState s → Good (evaluateHOLFiniteState s p).1 →
      HpState (evaluateHOLFiniteState s p).2 ∧ hpOf s ≤ hpOf (evaluateHOLFiniteState s p).2 := by
  intro s hs hH hg
  have hC : HpMonoClosed csrHpMonoNames guestCtx.code.lookup := by
    rw [guestCtx_code]; exact csrHpMonoClosed
  exact hpMono_sound hC s.clock p s le_rfl hs hH hp hg

private theorem hpState_of_gi {a : Act σ} {L : LocalsH → Prop} {E : Gam → Ptrs → Mem → Prop}
    {s : State σ} (h : GI a L E s) : HpState s := by
  obtain ⟨_, Γ, q, _, hh, _, _⟩ := h
  exact Stage4.hpState_of_ptrs hh.2.1 (MemSafe.heap_ord hh).2.1

private theorem amhp_callee_of_csrHpMono {f : MlS} {B : Nat}
    (hf : csrHpMonoNames.contains f = true) (hne1 : f ≠ nm "alloc") (hne2 : f ≠ nm "ws_account_leaf")
    (hc : CalleeCost σ guestCtx f B) :
    AmortCalleeHp σ guestCtx f (fun _ s => HpState s) B B := by
  intro vs body callee rs hl
  refine amhp_of_cost ((Inv.calleeCostP_of_calleeCost (Pre := fun _ _ => True) hc vs body callee rs hl).pre fun _ _ h => ⟨h.1, trivial⟩) ?_
  intro s hs ⟨_, hH, _⟩ hg _
  have hC : HpMonoClosed csrHpMonoNames guestCtx.code.lookup := by
    rw [guestCtx_code]; exact csrHpMonoClosed
  obtain ⟨ps, hps⟩ := lookupCode_some hl
  have hbody := hC f hf hne1 hne2 ps body rs hps
  exact (hpMono_sound hC s.clock body s le_rfl hs hH hbody hg).2

/-- Any `SumSpecA` callee with plain `CalleeCost B` lifts to `AmortCalleeHp B B` under its `SumSpecA` pre! -/
private theorem amhp_callee_of_sumSpecA {f : MlS} {sg' : Sig} {cs : List Cap}
    {Pre : List (ValueHOL 64) → State σ → Gam → Prop}
    {PW : List (ValueHOL 64) → State σ → Gam → BitVec 64 → Prop}
    {Q : List (ValueHOL 64) → State σ → Gam → PanSemResultExact 64 → State σ → Gam → Prop}
    (hf : SumSpecA σ guestCtx guestC (guestHooksR (σ := σ)) f sg' Pre PW Q)
    {B : Nat} (hc : CalleeCost σ guestCtx f B) :
    AmortCalleeHp σ guestCtx f
      (fun vs s => ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧
        ArgsOK guestC Γ p sg'.params vs ∧ Pre vs s Γ) B B := by
  intro vs body callee rs hl s hs ⟨hloc, ⟨Γ, p, hG, hp, hargs, hpre⟩, hne⟩ hg
  have h1 := (hc vs body callee rs hl s hs hg).1
  refine ⟨fun hN => ?_, fun _ => by omega⟩
  rcases hN with hnone | ⟨v, hv⟩
  · exact absurd hnone hne
  · obtain ⟨Γ', q1, q2, hcore, -⟩ := hf vs body callee rs hl s hs hloc (.returned v) hv
      (by simp [Good]) (by simp [Abortive]) Γ hG ⟨p, hp, hargs⟩ hpre
    have hqp : q1 = p := Option.some.inj (hcore.1.symm.trans hp)
    subst hqp
    have hmo : hpOf s ≤ hpOf (evaluateHOLFiniteState s body).2 := by
      rw [hpOf_of hp, hpOf_of hcore.2.1]; exact hcore.2.2.1.1
    have hpot := hpPotPure_anti hmo
    omega

/-! ## 2. Amortized `mpt_from_witness` (`mfw_amhp`) and `mpt_root` (`mr8_amhp`) -/

private theorem amhp_tailCall_pure {f : MlS} {args : List (ExpHOL 64)}
    {Pre : List (ValueHOL 64) → State σ → Prop} {P : State σ → Prop} {Bn Ba : Nat}
    (hf : AmortCalleeHp σ guestCtx f Pre Bn Ba)
    (hpre : ∀ s, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs →
      ∀ callee, Pre vs (callEntryStateHOLFinite s callee)) :
    AmortHp σ guestCtx P (.call none f args) (1 + Bn) (1 + Ba) := by
  intro s hs hP hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.call none f args)]
  dsimp only
  split
  · intro hg; exact absurd rfl hg.2
  · rename_i vs hvs
    rw [hs.1]
    split
    · intro hg; exact absurd rfl hg.2
    · rename_i body callee rs hl
      split
      · intro hg; exact absurd rfl hg.1
      · rename_i hclk0
        have heCtx : InCtx (callEntryStateHOLFinite s callee) guestCtx := hs
        have hceClk : (callEntryStateHOLFinite s callee).clock + 1 = s.clock := by
          simp [callEntryStateHOLFinite]; omega
        have hcePot : hpPotPure (callEntryStateHOLFinite s callee) = hpPotPure s := rfl
        cases hres : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
        | mk r st =>
          cases r with
          | none => intro hg; exact absurd rfl hg.2
          | some rv =>
            cases rv with
            | returned v =>
              dsimp only
              split
              · intro _
                have hfb := hf vs body callee rs hl _ heCtx ⟨rfl, hpre s hs hP vs hvs callee, by rw [hres]; simp⟩
                  (by rw [hres]; simp [Good])
                rw [hres] at hfb; dsimp only at hfb
                have h1 := hfb.1 (Or.inr ⟨v, rfl⟩)
                have hstClk : st.emptyLocalsHOLFinite.clock = st.clock := rfl
                have hstPot : hpPotPure st.emptyLocalsHOLFinite = hpPotPure st := rfl
                exact ⟨fun _ => by rw [hstClk, hstPot]; rw [hcePot] at h1; omega,
                  fun h => absurd (Or.inr ⟨v, rfl⟩) h⟩
              · intro hg; exact absurd rfl hg.2
            | exception eid v =>
              intro hg
              have hfb := hf vs body callee rs hl _ heCtx ⟨rfl, hpre s hs hP vs hvs callee, by rw [hres]; simp⟩
                (by rw [hres]; exact hg)
              rw [hres] at hfb; dsimp only at hfb
              have h2 := hfb.2 (by simp [Wit.WstAmort.IsNorm])
              have hstClk : st.emptyLocalsHOLFinite.clock = st.clock := rfl
              exact ⟨fun h => by simp [Wit.WstAmort.IsNorm] at h,
                fun _ => by rw [hstClk]; rw [hcePot] at h2; omega⟩
            | finalFfi _ =>
              intro hg
              have hfb := hf vs body callee rs hl _ heCtx ⟨rfl, hpre s hs hP vs hvs callee, by rw [hres]; simp⟩
                (by rw [hres]; exact hg)
              rw [hres] at hfb; dsimp only at hfb
              have h2 := hfb.2 (by simp [Wit.WstAmort.IsNorm])
              have hstClk : st.emptyLocalsHOLFinite.clock = st.clock := rfl
              exact ⟨fun h => by simp [Wit.WstAmort.IsNorm] at h,
                fun _ => by rw [hstClk]; rw [hcePot] at h2; omega⟩
            | timeOut => intro hg; exact absurd rfl hg.1
            | error | «break» | «continue» => intro hg; exact absurd rfl hg.2

def bMfwAmN : Nat := 1 + Stage4.dwtmBnFast + (1 + 3)
def bMfwAmA : Nat := max (1 + Wit.DecFast.dwtmBFast) bMfwAmN

theorem mfw_amhp :
    AmortCalleeHp σ guestCtx (nm "mpt_from_witness") Band2.MfwPre bMfwAmN bMfwAmA := by
  have hMptNew : CalleeCost σ guestCtx (nm "mpt_new") 3 :=
    Wire.calleeCost_guest (f := nm "mpt_new") (B := 3) rfl
  have hMptNewAm : AmortCalleeHp σ guestCtx (nm "mpt_new") (fun _ s => HpState s) 3 3 :=
    amhp_callee_of_csrHpMono (by decide_cbv) (by decide) (by decide) hMptNew
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, hbind⟩ := MemSafe.lookupCode_gen Band2.code_mfw hl
  unfold Band2.mfwBody bMfwAmN bMfwAmA
  refine amhp_decCall Stage4.dwtm_amhp ?_ (Stage4.funSpec_hpMono (f := nm "decode_witness_to_mpt") (by decide_cbv)) ?_
  · rintro s _ ⟨hloc, ⟨a, b, c, rfl, hdw⟩, _⟩ vs' hvs' callee'
    have hA := (hbind 0 (by decide) (by simp)).1
    have hB := (hbind 1 (by decide) (by simp)).1
    rw [evs_cons (by rw [ev_lv]; exact hloc ▸ hA) (evs_cons (by rw [ev_lv]; exact hloc ▸ hB) evs_nil)] at hvs'
    cases hvs'
    exact Band2.dwPre_congr rfl rfl hdw
  · intro s _ ⟨hloc, ⟨a, b, c, _, hdw⟩, _⟩ vs' hvs' callee' v st hHpMono _
    have hHp0 : HpState (callEntryStateHOLFinite s callee') := by
      obtain ⟨_, _, _, p, hp, hord, -⟩ := hdw
      exact Stage4.hpState_of_ptrs ((Frames.ptrsOf_congr rfl).trans hp) hord.2.1
    have hHpSt : HpState st := (hHpMono (by simp [Good]) hHp0).1
    refine amhp_tailCall_pure hMptNewAm fun u _ hu _ _ _ => ?_
    subst hu
    exact Stage4.hpState_congr_glob rfl hHpSt

private theorem node_hash_null_amhp :
    AmortCalleeHp σ guestCtx (nm "node_hash") (fun vs _ => ∃ nd : BitVec 64, vs = [.val (.word nd)] ∧ nd.toNat < nullMax) 0 0 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, hbind⟩ := MemSafe.lookupCode_gen Band2.code_nh hl
  unfold Band2.nhBody
  refine Tight2.amhp_dec fun s hs ⟨hloc, ⟨nd, hvs, hsm⟩, _⟩ v hv _ => ?_
  subst hvs
  have hA := (hbind 0 (by decide) (by simp)).1
  have hn0 : s.locals.lookup (nm "node") = some (.val (.word nd)) := by rw [hloc]; exact hA
  have := Band7.ld_small hs hn0 hv (k := 24) (by decide)
  omega

theorem mr8_amhp :
    AmortCalleeHp σ guestCtx (nm "mpt_root") Band7.PreMr FillAmort.bMrAmN FillAmort.bMrAmA := by
  rintro vs body callee rs hl s hs ⟨hloc, ⟨Γ, p, hG, hp, hargs, m, out, rfl, hroot⟩, hne⟩ hg
  obtain ⟨p0, hp0, hord, -⟩ := id hG
  rw [hp] at hp0; cases hp0
  by_cases h0 : MemSafe.rd s.memory m = 0
  · exact FillAmort.mpt_root_amhp [.val (.word m), .val (.word out)] body callee rs hl s hs
      ⟨hloc, ⟨m, .val (.word out), rfl, p, hp, hord, Band.NdOf Γ,
        Band4.trieOK_of_nval hG vty_tVAL (nval_tVAL Γ s hG) hp, Or.inl h0⟩, hne⟩ hg
  · rcases fits_nodeU_cases hroot with hNd | hsm
    · exact FillAmort.mpt_root_amhp [.val (.word m), .val (.word out)] body callee rs hl s hs
        ⟨hloc, ⟨m, .val (.word out), rfl, p, hp, hord, Band.NdOf Γ,
          Band4.trieOK_of_nval hG vty_tVAL (nval_tVAL Γ s hG) hp, Or.inr hNd⟩, hne⟩ hg
    · have hl' := hl
      rw [guestCtx_code] at hl'
      obtain ⟨rfl, -, -, hbind⟩ := MemSafe.lookupCode_gen Band2.code_mr hl'
      have hnull : AmortHp σ guestCtx (fun t => t = s) Band2.mrBody FillAmort.bMrAmN FillAmort.bMrAmA := by
        unfold Band2.mrBody
        refine Tight2.amhp_dec fun u _ hu v hv _ => ?_
        rcases hu.symm with rfl
        have hm : s.locals.lookup (nm "m") = some (.val (.word m)) := by
          rw [hloc]; exact (hbind 0 (by decide) (by simp)).1
        have hvv := Band2.ev_lds_lv (x := nm "m") (k := 0) hm hv
        subst hvv
        have hr : (setVarHOLFinite (nm "root") (.val (.word (MemSafe.rd s.memory (m + BitVec.ofNat 64 0)))) s).locals.lookup (nm "root") =
            some (.val (.word (MemSafe.rd s.memory (m + BitVec.ofNat 64 0)))) := lk_set_self _ _ _
        have hMc0 : AmortHp σ guestCtx (fun t => t = setVarHOLFinite (nm "root") (.val (.word (MemSafe.rd s.memory (m + BitVec.ofNat 64 0)))) s)
            (.ite (.cmp .equal (lv (nm "root")) (cw 0)) Band2.mrCopy .skip) 0 0 := by
          refine (Tight2.amhp_ite (B1n := 0) (B1a := 0) ?_ Tight2.amhp_skip).mono (by decide) (by decide)
          intro t _ ⟨ht, hc⟩ _
          subst ht
          obtain ⟨x', y', hx', hy', hxy⟩ := Spec.cmp_true hc.choose_spec.1 hc.choose_spec.2
          rw [ev_lv, hr] at hx'; cases hx'; rw [ev_cw] at hy'; cases hy'
          have hrz : MemSafe.rd s.memory (m + BitVec.ofNat 64 0) = 0 := by
            have := Spec.equal_true hxy; simpa using this
          exact absurd (by simpa using hrz) h0
        refine (Tight2.amhp_seq (B1n := 0) (B1a := 0) (B2n := 1 + 0 + 0) (B2a := max (1 + 0) (1 + 0 + 0))
          (R := fun t => t = setVarHOLFinite (nm "root") (.val (.word (MemSafe.rd s.memory (m + BitVec.ofNat 64 0)))) s)
          hMc0
          (hoare_ite (fun t _ ⟨ht, hc⟩ _ => by
            subst ht
            obtain ⟨x', y', hx', hy', hxy⟩ := Spec.cmp_true hc.choose_spec.1 hc.choose_spec.2
            rw [ev_lv, hr] at hx'; cases hx'; rw [ev_cw] at hy'; cases hy'
            have hrz : MemSafe.rd s.memory (m + BitVec.ofNat 64 0) = 0 := by
              have := Spec.equal_true hxy; simpa using this
            exact absurd (by simpa using hrz) h0)
            (hoare_skip fun t _ ht _ => ht.1)) ?_).mono
          (by show 0 + (1 + 0 + 0) ≤ (1 + FillAmort.bMc32Am) + (1 + FillAmort.bNhAmN + (1 + FillAmort.bMc32Am)); exact Nat.le_add_right_of_le (Nat.le_add_right 1 _))
          (by show max 0 (0 + max (1 + 0) (1 + 0 + 0)) ≤ (1 + FillAmort.bMc32Am) + max (1 + FillAmort.bNhAmA) (1 + FillAmort.bNhAmN + (1 + FillAmort.bMc32Am)); exact Nat.le_add_right_of_le (Nat.le_add_right 1 _))
        refine Tight2.amhp_decCall
          (R := fun vs _ r _ => (∃ nd : BitVec 64, vs = [.val (.word nd)] ∧ nd.toNat < nullMax) → Good (some r) → False)
          node_hash_null_amhp (fun t _ ht vs' hvs' _ => by
            subst ht
            rw [evs_cons (by rw [ev_lv]; exact hr) evs_nil] at hvs'; cases hvs'
            exact ⟨_, rfl, by simpa using hsm⟩)
          (fun _ b cal _ hl2 u hu hloc2 r hres => by
            rw [guestCtx_code] at hl2
            obtain ⟨rfl, -, -, hbind2⟩ := MemSafe.lookupCode_gen Band2.code_nh hl2
            intro hpre hg2
            rw [← hres] at hg2
            obtain ⟨nd, hvs2, hsm2⟩ := hpre
            subst hvs2
            unfold Band2.nhBody at hg2
            rw [evaluateHOLFiniteState_eq_evaluate_def] at hg2; dsimp only at hg2
            split at hg2
            · exact hg2.2 rfl
            · rename_i v2 hv2
              have hn0 : u.locals.lookup (nm "node") = some (.val (.word nd)) := by
                rw [hloc2]; exact (hbind2 0 (by decide) (by simp)).1
              have := Band7.ld_small hu hn0 hv2 (k := 24) (by decide)
              omega)
          (fun t _ ht vs' hvs' cal' _ _ hR _ => by
            subst ht
            rw [evs_cons (by rw [ev_lv]; exact hr) evs_nil] at hvs'; cases hvs'
            exact (hR ⟨_, rfl, by simpa using hsm⟩ (by simp [Good])).elim)
      exact hnull s hs rfl hg

/-! ## 3. `AH` judgment (`HoareG` + `AmortHp`) & combinators mirroring `Band7.CH` -/

def AH (σ : Type) (P : State σ → Prop) (c : ProgHOL 64)
    (Q : Option (PanSemResultExact 64) → State σ → Prop) (Bn Ba : Nat) : Prop :=
  HoareG σ guestCtx P c Q ∧ AmortHp σ guestCtx P c Bn Ba

section ah_rules
variable {a : Act σ} {L L' L2 L3 : LocalsH → Prop} {E E' E2 : Gam → Ptrs → Mem → Prop}
  {Rv : Gam → Ptrs → Mem → ValueHOL 64 → Prop}

private theorem ah_pre {P P' : State σ → Prop} {c : ProgHOL 64} {Q : Option (PanSemResultExact 64) → State σ → Prop}
    {Bn Ba : Nat} (h : AH σ P c Q Bn Ba) (hP : ∀ s, InCtx s guestCtx → P' s → P s) : AH σ P' c Q Bn Ba :=
  ⟨hoareG_pre h.1 hP, h.2.pre hP⟩

private theorem ah_mono {P : State σ → Prop} {c : ProgHOL 64} {Q : Option (PanSemResultExact 64) → State σ → Prop}
    {Bn Ba Bn' Ba' : Nat} (h : AH σ P c Q Bn Ba) (hn : Bn ≤ Bn') (ha : Ba ≤ Ba') : AH σ P c Q Bn' Ba' :=
  ⟨h.1, h.2.mono hn ha⟩

private theorem ah_exL {α : Type} {L : α → LocalsH → Prop} {c : ProgHOL 64}
    {Q : Option (PanSemResultExact 64) → State σ → Prop} {Bn Ba : Nat}
    (h : ∀ x, AH σ (GI a (L x) E) c Q Bn Ba) : AH σ (GI a (fun m => ∃ x, L x m) E) c Q Bn Ba :=
  ⟨hoareG_exL fun x => (h x).1, fun s hs ⟨⟨x, hL⟩, r⟩ => (h x).2 s hs ⟨hL, r⟩⟩

private theorem ah_false {P : State σ → Prop} {c : ProgHOL 64} {Q : Option (PanSemResultExact 64) → State σ → Prop}
    {Bn Ba : Nat} (h : ∀ s, InCtx s guestCtx → P s → False) : AH σ P c Q Bn Ba :=
  ⟨hoareG_false h, fun s hs hp _ => (h s hs hp).elim⟩

private theorem ah_weakL {L L' : LocalsH → Prop} {P : State σ → Prop} {c : ProgHOL 64} {Bn Ba : Nat}
    (hL : ∀ m, L m → L' m) (h : AH σ P c (GP a L E Rv) Bn Ba) : AH σ P c (GP a L' E Rv) Bn Ba :=
  ⟨gp_weakL' hL h.1, h.2⟩

private theorem ah_weakE {E E' : Gam → Ptrs → Mem → Prop} {P : State σ → Prop} {c : ProgHOL 64} {Bn Ba : Nat}
    (hE : ∀ Γ q mm, E Γ q mm → E' Γ q mm) (h : AH σ P c (GP a L E Rv) Bn Ba) : AH σ P c (GP a L E' Rv) Bn Ba :=
  ⟨gp_weakE' hE h.1, h.2⟩

private theorem ah_seq {P : State σ → Prop} {c k : ProgHOL 64} {Bcn Bca Bkn Bka : Nat}
    (hc : AH σ P c (GP a L E Rv) Bcn Bca) (hk : AH σ (GI a L E) k (GP a L' E' Rv) Bkn Bka) :
    AH σ P (.seq c k) (GP a L' E' Rv) (Bcn + Bkn) (max Bca (Bcn + Bka)) :=
  ⟨gp_seq hc.1 hk.1, amhp_seq (R := GI a L E) hc.2
    (fun s hs hp ht hr => by
      have := MemSafe.Frames.hoare_of_hoareG hc.1 s hs hp ht
      rw [hr] at this
      exact this.1 rfl) hk.2⟩

private theorem ah_skip {P : State σ → Prop} (hP : ∀ s : State σ, P s → GI a L E s) :
    AH σ P .skip (GP a L E Rv) 0 0 :=
  ⟨gp_skip hP, amhp_skip⟩

private theorem ah_assign (hH : HooksLawful a.C a.H) {x : MlS} {e : ExpHOL 64}
    (h : ∀ s : State σ, InCtx s guestCtx → L s.locals → ∀ v, ev s e = some v →
      L' (setVarHOLFinite x v s).locals) :
    AH σ (GI a L E) (.assign .local x e) (GP a L' E Rv) 0 0 :=
  ⟨gp_assign hH h, amhp_assign_local⟩

private theorem ah_ite {c : ExpHOL 64} {p q : ProgHOL 64} {Bpn Bpa Bqn Bqa : Nat}
    (hp : AH σ (fun s => GI a L E s ∧ ∃ w, ev s c = some (.val (.word w)) ∧ w ≠ 0) p (GP a L' E' Rv) Bpn Bpa)
    (hq : AH σ (fun s => GI a L E s ∧ ev s c = some (.val (.word 0))) q (GP a L' E' Rv) Bqn Bqa) :
    AH σ (GI a L E) (.ite c p q) (GP a L' E' Rv) (max Bpn Bqn) (max Bpa Bqa) :=
  ⟨gp_ite hp.1 hq.1, amhp_ite hp.2 hq.2⟩

private theorem ah_dec (hH : HooksLawful a.C a.H) {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64}
    {body : ProgHOL 64} {L1 : LocalsH → Prop} {Bn Ba : Nat}
    (h : ∀ s : State σ, InCtx s guestCtx → L s.locals → ∀ v, ev s e = some v →
      L1 (setVarHOLFinite x v s).locals)
    (hk : AH σ (GI a L1 E) body (GP a L2 E' Rv) Bn Ba)
    (hres : ∀ m0 m : LocalsH, L m0 → L2 m → L3 (m.resVarEq (x, m0.lookup x))) :
    AH σ (GI a L E) (.dec x sh e body) (GP a L3 E' Rv) Bn Ba := by
  refine ⟨gp_dec hH h hk.1 hres, ?_⟩
  refine amhp_dec fun s hs ⟨hL, Γ, q, he, hh, hsc, hE⟩ v hv _ => ?_
  refine hk.2.pre fun t _ ht => ?_
  subst ht
  exact ⟨h s hs hL v hv, Γ, q, he, heap_congr (s := s) hH rfl rfl rfl rfl hh, hsc, hE⟩

private theorem ah_decCallX (ha : ActOK a guestCtx) {rn : MlS} {sh : ShapeHOL} {f : MlS} {args : List (ExpHOL 64)}
    {sg' : Sig} {cs : List Cap} (hcs : capSub cs a.caps = true)
    {Pre : List (ValueHOL 64) → State σ → Gam → Prop}
    {Q : List (ValueHOL 64) → State σ → Gam → PanSemResultExact 64 → State σ → Gam → Prop}
    (hf : SumSpecA σ guestCtx a.Cb a.H f sg' Pre (fun _ s Γ x => CapPW cs s Γ x) Q)
    {Lc : List (ValueHOL 64) → State σ → PanSemResultExact 64 → State σ → Prop}
    (hLc : FunSpec σ guestCtx f Lc)
    (hgw : ∀ g ∈ sg'.gw, g ∈ a.sg.gw) (hgr : sg'.grows = true → a.sg.grows = true)
    {L1 : ValueHOL 64 → LocalsH → Prop} {E1 : ValueHOL 64 → Gam → Ptrs → Mem → Prop}
    {k : ProgHOL 64} {PreC : List (ValueHOL 64) → State σ → Prop} {Bfn Bfa Bkn Bka : Nat}
    (hcost : AmortCalleeHp σ guestCtx f PreC Bfn Bfa)
    (hpreC : ∀ (s : State σ) (Γ : Gam) (q : Ptrs), InCtx s guestCtx → L s.locals → Heap a Γ q s →
      E Γ q s.memory → ∀ vs, evs s args = some vs → ∀ callee, PreC vs (callEntryStateHOLFinite s callee))
    (hargs : ∀ (s : State σ) (Γ : Gam) (q : Ptrs), InCtx s guestCtx → L s.locals → Heap a Γ q s →
      E Γ q s.memory → ∀ vs, evs s args = some vs →
      ArgsOK a.Cb Γ q sg'.params vs ∧ (∀ x, ArgCells sg'.params vs x → a.Foot x) ∧
        ∀ callee, Pre vs (callEntryStateHOLFinite s callee) Γ)
    (hpost : ∀ (s st : State σ) (vs : List (ValueHOL 64))
      (callee : HolFiniteMapExact MlS (ValueHOL 64)) (r : PanSemResultExact 64) (Γ Γ' : Gam)
      (q q' : Ptrs), InCtx s guestCtx → L s.locals → evs s args = some vs → Ext a.Γ0 Γ →
      E Γ q s.memory → Lc vs (callEntryStateHOLFinite s callee) r st →
      Q vs (callEntryStateHOLFinite s callee) Γ r st Γ' → Heap a Γ q s → Ext Γ Γ' →
      Heap a Γ' q' st → q.Mono q' → NewFresh Γ Γ' q q' → (sg'.grows = false → NewFresh Γ Γ' q q) →
      Mod a sg' cs vs Γ q s st → (∀ v, r = .returned v → RetOK Γ' q q' vs sg'.ret v) →
      ScrOld Γ Γ' ∧ ∀ v, r = .returned v → shapeEqHOL (shapeOfHOLExact v) sh = true →
        E1 v Γ' q' st.memory)
    (hL1 : ∀ (s st : State σ) (v : ValueHOL 64), L s.locals →
      shapeEqHOL (shapeOfHOLExact v) sh = true →
      L1 v (setVarHOLFinite rn v { st with locals := s.locals }).locals)
    (hk : ∀ v, AH σ (GI a (L1 v) (E1 v)) k (GP a L2 E2 Rv) Bkn Bka)
    (hres : ∀ m0 m : LocalsH, L m0 → L2 m → L3 (m.resVarEq (rn, m0.lookup rn))) :
    AH σ (GI a L E) (.decCall rn sh f args k) (GP a L3 E2 Rv)
      (1 + Bfn + Bkn) (max (1 + Bfa) (1 + Bfn + Bka)) := by
  refine ⟨gp_decCallX ha hcs hf hLc hgw hgr hargs hpost hL1 (fun v => (hk v).1) hres, ?_⟩
  refine amhp_decCall hcost (fun s hs ⟨hL, Γ, q, he, hh, hsc, hE⟩ vs hvs callee =>
    hpreC s Γ q hs hL hh hE vs hvs callee) (hf.and hLc) ?_
  intro s hs ⟨hL, Γ, q, he, hh, hsc, hE⟩ vs hvs callee v st ⟨hR, hLc'⟩ hsh
  obtain ⟨hA, hfo, hpre⟩ := hargs s Γ q hs hL hh hE vs hvs
  obtain ⟨Γ', q', hext, hh', hmo, hnf, hnfp, hmd, hret, hQ⟩ := heap_callGX (r := .returned v)
    (Pre := Pre) (Q := Q) ha hh hcs hR (by simp [Good]) (by simp [Abortive]) hA hfo (hpre callee) hgw hgr
  obtain ⟨hsc', hE1⟩ := hpost s st vs callee _ Γ Γ' q q' hs hL hvs he hE hLc' hQ hh hext hh' hmo hnf hnfp hmd hret
  refine (hk v).2.pre (fun t _ ht => ?_)
  subst ht
  exact ⟨hL1 s st v hL hsh, Γ', q', ext_trans he hext,
    heap_congr (s := st) ha.hH rfl rfl rfl rfl hh', scrOld_trans hsc hsc', hE1 v rfl hsh⟩

private theorem ah_callX (ha : ActOK a guestCtx) {f : MlS} {args : List (ExpHOL 64)}
    {sg' : Sig} {cs : List Cap} (hcs : capSub cs a.caps = true)
    {Pre : List (ValueHOL 64) → State σ → Gam → Prop}
    {Q : List (ValueHOL 64) → State σ → Gam → PanSemResultExact 64 → State σ → Gam → Prop}
    (hf : SumSpecA σ guestCtx a.Cb a.H f sg' Pre (fun _ s Γ x => CapPW cs s Γ x) Q)
    {Lc : List (ValueHOL 64) → State σ → PanSemResultExact 64 → State σ → Prop}
    (hLc : FunSpec σ guestCtx f Lc)
    (hgw : ∀ g ∈ sg'.gw, g ∈ a.sg.gw) (hgr : sg'.grows = true → a.sg.grows = true)
    {PreC : List (ValueHOL 64) → State σ → Prop} {Bfn Bfa : Nat}
    (hcost : AmortCalleeHp σ guestCtx f PreC Bfn Bfa)
    (hpreC : ∀ (s : State σ) (Γ : Gam) (q : Ptrs), InCtx s guestCtx → L s.locals → Heap a Γ q s →
      E Γ q s.memory → ∀ vs, evs s args = some vs → ∀ callee, PreC vs (callEntryStateHOLFinite s callee))
    (hargs : ∀ (s : State σ) (Γ : Gam) (q : Ptrs), InCtx s guestCtx → L s.locals → Heap a Γ q s →
      E Γ q s.memory → ∀ vs, evs s args = some vs →
      ArgsOK a.Cb Γ q sg'.params vs ∧ (∀ x, ArgCells sg'.params vs x → a.Foot x) ∧
        ∀ callee, Pre vs (callEntryStateHOLFinite s callee) Γ)
    (hpost : ∀ (s st : State σ) (vs : List (ValueHOL 64))
      (callee : HolFiniteMapExact MlS (ValueHOL 64)) (r : PanSemResultExact 64) (Γ Γ' : Gam)
      (q q' : Ptrs), InCtx s guestCtx → L s.locals → evs s args = some vs → Ext a.Γ0 Γ →
      E Γ q s.memory → Lc vs (callEntryStateHOLFinite s callee) r st →
      Q vs (callEntryStateHOLFinite s callee) Γ r st Γ' → Heap a Γ q s → Ext Γ Γ' →
      Heap a Γ' q' st → q.Mono q' → NewFresh Γ Γ' q q' → (sg'.grows = false → NewFresh Γ Γ' q q) →
      Mod a sg' cs vs Γ q s st → (∀ v, r = .returned v → RetOK Γ' q q' vs sg'.ret v) →
      ScrOld Γ Γ' ∧ ((∃ v, r = .returned v) → E' Γ' q' st.memory)) :
    AH σ (GI a L E) (.call (some (none, none)) f args) (GP a L E' Rv) (1 + Bfn) (1 + Bfa) := by
  refine ⟨gp_callX ha hcs hf hLc hgw hgr hargs hpost, ?_⟩
  exact amhp_callD hcost (fun s hs ⟨hL, Γ, q, he, hh, hsc, hE⟩ vs hvs callee =>
    hpreC s Γ q hs hL hh hE vs hvs callee)

/-- `ah_decCallT`: `SumSpecA` + plain `CalleeCost` (automatically `HpMono` via `SumSpecA`!). -/
private theorem ah_decCallT (ha : ActOK a guestCtx) (haC : a.C = Types.guestC)
    (hCb : a.Cb = Types.guestC) (haH : a.H = Hooks.guestHooksR (σ := σ))
    {rn : MlS} {sh : ShapeHOL} {f : MlS} {args : List (ExpHOL 64)}
    {sg' : Sig} {cs : List Cap} (hcs : capSub cs a.caps = true)
    {Pre : List (ValueHOL 64) → State σ → Gam → Prop}
    {Q : List (ValueHOL 64) → State σ → Gam → PanSemResultExact 64 → State σ → Gam → Prop}
    (hf : SumSpecA σ guestCtx a.Cb a.H f sg' Pre (fun _ s Γ x => CapPW cs s Γ x) Q)
    {Lc : List (ValueHOL 64) → State σ → PanSemResultExact 64 → State σ → Prop}
    (hLc : FunSpec σ guestCtx f Lc)
    (hgw : ∀ g ∈ sg'.gw, g ∈ a.sg.gw) (hgr : sg'.grows = true → a.sg.grows = true)
    {L1 : ValueHOL 64 → LocalsH → Prop} {E1 : ValueHOL 64 → Gam → Ptrs → Mem → Prop}
    {k : ProgHOL 64} {Bf Bkn Bka : Nat}
    (hargs : ∀ (s : State σ) (Γ : Gam) (q : Ptrs), InCtx s guestCtx → L s.locals → Heap a Γ q s →
      E Γ q s.memory → ∀ vs, evs s args = some vs →
      ArgsOK a.Cb Γ q sg'.params vs ∧ (∀ x, ArgCells sg'.params vs x → a.Foot x) ∧
        ∀ callee, Pre vs (callEntryStateHOLFinite s callee) Γ)
    (hpost : ∀ (s st : State σ) (vs : List (ValueHOL 64))
      (callee : HolFiniteMapExact MlS (ValueHOL 64)) (r : PanSemResultExact 64) (Γ Γ' : Gam)
      (q q' : Ptrs), InCtx s guestCtx → L s.locals → evs s args = some vs → Ext a.Γ0 Γ →
      E Γ q s.memory → Lc vs (callEntryStateHOLFinite s callee) r st →
      Q vs (callEntryStateHOLFinite s callee) Γ r st Γ' → Heap a Γ q s → Ext Γ Γ' →
      Heap a Γ' q' st → q.Mono q' → NewFresh Γ Γ' q q' → (sg'.grows = false → NewFresh Γ Γ' q q) →
      Mod a sg' cs vs Γ q s st → (∀ v, r = .returned v → RetOK Γ' q q' vs sg'.ret v) →
      ScrOld Γ Γ' ∧ ∀ v, r = .returned v → shapeEqHOL (shapeOfHOLExact v) sh = true →
        E1 v Γ' q' st.memory)
    (hL1 : ∀ (s st : State σ) (v : ValueHOL 64), L s.locals →
      shapeEqHOL (shapeOfHOLExact v) sh = true →
      L1 v (setVarHOLFinite rn v { st with locals := s.locals }).locals)
    (hk : ∀ v, AH σ (GI a (L1 v) (E1 v)) k (GP a L2 E2 Rv) Bkn Bka)
    (hres : ∀ m0 m : LocalsH, L m0 → L2 m → L3 (m.resVarEq (rn, m0.lookup rn)))
    (hcost : CalleeCost σ guestCtx f Bf := by exact cc_tb (by rfl)) :
    AH σ (GI a L E) (.decCall rn sh f args k) (GP a L3 E2 Rv)
      (1 + Bf + Bkn) (max (1 + Bf) (1 + Bf + Bka)) := by
  have hf' : SumSpecA σ guestCtx guestC (guestHooksR (σ := σ)) f sg' Pre (fun _ s Γ x => CapPW cs s Γ x) Q := by
    rwa [← hCb, ← haH]
  refine ah_decCallX ha hcs hf hLc hgw hgr (amhp_callee_of_sumSpecA (cs := cs) hf' hcost) ?_ hargs hpost hL1 hk hres
  intro s Γ q hs hL hh hE vs hvs callee
  obtain ⟨hA, -, hpre⟩ := hargs s Γ q hs hL hh hE vs hvs
  have hG : G guestC (guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s callee) := by
    have := Struct.G_congr (s := s) ha.hH rfl rfl rfl rfl hh.1
    rwa [haC, haH] at this
  exact ⟨Γ, q, hG, (Frames.ptrsOf_congr rfl).trans hh.2.1, hCb ▸ hA, hpre callee⟩

/-- `ah_allocQ`: `alloc(n)` under `AH`! -/
private theorem ah_allocQ (ha : ActOK a guestCtx) (haC : a.C = Types.guestC)
    (hCb : a.Cb = Types.guestC) (haH : a.H = Hooks.guestHooksR (σ := σ)) {n : Nat}
    (hn64 : n < 2 ^ 64) (hn8 : n % 8 = 0) {x : MlS} {kv : List (MlS × ValueHOL 64)}
    (hx : ∀ p ∈ kv, p.1 ≠ x) {E : Gam → Ptrs → Mem → Prop}
    (Q : BitVec 64 → Gam → Ptrs → Mem → Prop)
    (hQ : ∀ (s st : State σ) (Γ Γ' : Gam) (q q' : Ptrs) (H : BitVec 64), Ext Γ Γ' → Heap a Γ q s →
      Heap a Γ' q' st → q.Mono q' → NewFresh Γ Γ' q q' →
      Mod a ⟨[PT.any], [RT.freshArg 0 1 0], [], false⟩ [] [.val (.word (BitVec.ofNat 64 n))] Γ q s st →
      E Γ q s.memory → H.toNat = q.hp → FBlk a.p0 H n Γ' q' → st.memory = s.memory →
      Q H Γ' q' st.memory)
    {k : ProgHOL 64} {Bkn Bka : Nat} {L2 L3 : LocalsH → Prop} {E2 : Gam → Ptrs → Mem → Prop}
    (hk : ∀ H : BitVec 64, AH σ (GI a (LV ((x, ValueHOL.val (.word H)) :: kv)) (Q H)) k
      (GP a L2 E2 Rv) Bkn Bka)
    (hres : ∀ m0 m : LocalsH, LV kv m0 → L2 m → L3 (m.resVarEq (x, m0.lookup x))) :
    AH σ (GI a (LV kv) E) (.decCall x .one (nm "alloc") [cw n] k) (GP a L3 E2 Rv)
      (1 + tb (nm "alloc") + Bkn) (max (1 + tb (nm "alloc")) (1 + tb (nm "alloc") + Bka)) := by
  have hX := (Rec.foldOK_guestR (σ := σ)).hX
  have hev : ∀ s : State σ, evs s [cw n] = some [.val (.word (BitVec.ofNat 64 n))] := fun s =>
    evs_cons (ev_cw s n) evs_nil
  have hZ : (BitVec.ofNat 64 n).toNat = n := by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt hn64]
  refine ah_decCallT ha haC hCb haH (cs := []) (capSub_nil _) (sa_cast hCb haH Dn.alloc_R) (funSpec_allocRel hX)
    (by simp) (fun h => by simp at h)
    (L1 := fun v m => ∃ H : BitVec 64, v = .val (.word H) ∧ LV ((x, v) :: kv) m)
    (E1 := fun v Γ q mm => ∀ H : BitVec 64, v = .val (.word H) → Q H Γ q mm)
    ?_ ?_ ?_ ?_ hres
  · intro s Γ q hs hL hh hE vs hvs
    rw [hev s] at hvs; cases hvs
    exact ⟨(anyArgsG (by simp) rfl (hev s)).1, fun x hx => argCells_any (by simp) hx |>.elim, fun _ => trivial⟩
  · intro s st vs callee r Γ Γ' q q' hs hL hvs he hE hLc hQ' hh hext hh' hmo hnf hnfp hmd hret
    rw [hev s] at hvs; cases hvs
    have hnoarg : ∀ y, ¬ ArgCells [PT.any] [.val (.word (BitVec.ofNat 64 n))] y :=
      fun y => argCells_any (by simp)
    refine ⟨scrOld_of_nf0 (layout_of_heap haC hh') (hnfp rfl), fun v hv hsh H hH => ?_⟩
    have co : CO a ⟨[PT.any], [RT.freshArg 0 1 0], [], false⟩ [.val (.word (BitVec.ofNat 64 n))] Γ Γ' q q'
        s st r := ⟨hh, hext, hh', hmo, hnf, hnfp,
      fun x hw hal => hmd x hw (hnoarg x) (by rintro ⟨-, c, hc, -⟩; simp [capSub] at hc) hal, hret⟩
    obtain ⟨H', hv', hHn, hFB, hmem⟩ := alloc_fblk haC rfl co hLc hv (by rw [hZ]; exact hn8)
    rw [hv'] at hH; simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hH; subst hH
    rw [hZ] at hFB
    exact hQ s st Γ Γ' q q' H' hext hh hh' hmo hnf hmd hE hHn hFB hmem
  · intro s st v hL hsh
    obtain ⟨H, rfl⟩ := val_of_shapeEq_one' hsh
    exact ⟨H, rfl, lv_cons (lv_set hL hx _) (by simp [setVarHOLFinite, FUPDATE])⟩
  · intro v
    by_cases hw : ∃ H : BitVec 64, v = .val (.word H)
    swap
    · exact ah_false fun s _ h => hw (by obtain ⟨H, hH, -⟩ := h.1; exact ⟨H, hH⟩)
    obtain ⟨H, rfl⟩ := hw
    exact ah_pre (hk H) (fun s _ ⟨⟨H', hH', hL⟩, Γ, q, he, hh, hsc, hE⟩ => by
      simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hH'; subst hH'
      exact ⟨hL, Γ, q, he, hh, hsc, hE H rfl⟩)

end ah_rules

/-! ## 4. Amortized `csr_root_1` → `csr_pass_1` → `csr_vbuf_1` → `csr_mpt_1` → `csr_s_1` → `csr_i_1` -/

def bRootAmN : Nat := 1 + tb (nm "alloc") + ((1 + FillAmort.bMrAmN) + (1 + tb (nm "htab_set") + 0))
def bRootAmA : Nat := max (1 + tb (nm "alloc")) (1 + tb (nm "alloc") +
  max (1 + FillAmort.bMrAmA) ((1 + FillAmort.bMrAmN) + (1 + tb (nm "htab_set") + 0)))

def bPassLoop : Nat := 2 * (FourthCsrCaller.cb csr_j_1 + 1)
def bPassAmN : Nat := bPassLoop + bRootAmN
def bPassAmA : Nat := max bPassLoop (bPassLoop + bRootAmA)

def bVbufAmN : Nat := 1 + tb (nm "alloc") + bPassAmN
def bVbufAmA : Nat := max (1 + tb (nm "alloc")) (1 + tb (nm "alloc") + bPassAmA)

def bMptAmN : Nat := 1 + bMfwAmN + bVbufAmN
def bMptAmA : Nat := max (1 + bMfwAmA) (1 + bMfwAmN + bVbufAmA)

def bOldRootAmN : Nat := 1 + tb (nm "ws_storage_root_of") + bMptAmN
def bOldRootAmA : Nat := max (1 + tb (nm "ws_storage_root_of")) (1 + tb (nm "ws_storage_root_of") + bMptAmA)

def bHasSet : Nat := max (1 + tb (nm "htab_set") + 0) 0
def bHasAmN : Nat := 1 + tb (nm "htab_has") + (bHasSet + bOldRootAmN)
def bHasAmA : Nat := max (1 + tb (nm "htab_has")) (1 + tb (nm "htab_has") + max bHasSet (bHasSet + bOldRootAmA))

def bBodyAmN : Nat := 1 + tb (nm "htab_item") + (max bHasAmN 0 + 0)
def bBodyAmA : Nat := max (1 + tb (nm "htab_item")) (1 + tb (nm "htab_item") + max (max bHasAmA 0) (max bHasAmN 0 + 0))

def bLoopAmN : Nat := MemSafe.CsrCost.capMax * (bBodyAmN + 1)
def bLoopAmA : Nat := bLoopAmN + bBodyAmA

def bI_m6 : Nat := hpPotMaxPure + max bLoopAmN bLoopAmA + MemSafe.CsrCost.bState

private theorem ah_chset {a : Act σ} (ha : ActOK a guestCtx) (hCb : a.Cb = Types.guestC)
    (haH : a.H = Hooks.guestHooksR (σ := σ)) (hgr : a.sg.grows = true) {th : Nat}
    (hth : th ∈ hdrTys) (hcT : capSub (HtabEntries.capsHT th) a.caps = true)
    {T key val : BitVec 64} {args : List (ExpHOL 64)}
    {L : LocalsH → Prop} {E : Gam → Ptrs → Mem → Prop} {Rv : Gam → Ptrs → Mem → ValueHOL 64 → Prop}
    (hev : ∀ (s : State σ), L s.locals → evs s args = some [.val (.word T), .val (.word key), .val (.word val)])
    (hT : ∀ (s : State σ) Γ q, Heap a Γ q s → E Γ q s.memory → ∃ o ∈ Γ, o.base = T ∧ o.ty = th)
    (hV : ∀ (s : State σ) Γ q, Heap a Γ q s → E Γ q s.memory → Fits Γ (valK th) val)
    (hK : ∀ (s : State σ) Γ q, Heap a Γ q s → E Γ q s.memory →
      key.toNat + htKL th ≤ 2 ^ 64 ∧ ∃ o ∈ Γ, o.base = T ∧ o.ty = th ∧
      ∀ a : Nat, key.toNat ≤ a → a < key.toNat + htKL th → ∃ x ∈ Γ, x.lo ≤ a ∧ a < x.hi ∧ ¬ Owns o x)
    (hpres : ∀ (s st : State σ) Γ Γ' q q', Ext Γ Γ' → Heap a Γ q s → Heap a Γ' q' st → q.Mono q' →
      NewFresh Γ Γ' q q' → Mod a (HtabEntries.setSigR th) (HtabEntries.capsHT th)
        [.val (.word T), .val (.word key), .val (.word val)] Γ q s st →
      E Γ q s.memory → E Γ' q' st.memory) :
    AH σ (GI a L E) (.call (some (none, none)) (nm "htab_set") args) (GP a L E Rv)
      (1 + tb (nm "htab_set") + 0) (1 + tb (nm "htab_set") + 0) := by
  have hch := chset_stmt ha hCb haH hgr hth hcT hev hT hV hK hpres (Rv := Rv)
  refine ⟨hch.1, amhp_of_cost hch.2 fun s hs hP hg _ => ?_⟩
  have hbm : hpMonoB csrHpMonoNames (.call (some (none, none)) (nm "htab_set") args) = true := by
    unfold hpMonoB; decide_cbv
  exact (csrHpMono_prog hbm s hs (hpState_of_gi hP) hg).2

theorem stage_root_ah {a : Act σ} (ha : ActOK a guestCtx) (haC : a.C = Types.guestC)
    (hCb : a.Cb = Types.guestC) (haH : a.H = Hooks.guestHooksR (σ := σ)) (hgr : a.sg.grows = true)
    (hcH : capSub (HtabEntries.capsHT Types.tHTh20) a.caps = true)
    {kv : List (MlS × ValueHOL 64)} {C NR SW AW ND M VB ADDR : BitVec 64}
    {K : Gam → Prop}
    (hK : ∀ Γ Γ' : Gam, Ext Γ Γ' → GamOK Γ' → K Γ → K Γ')
    (hAd : ∀ Γ, K Γ → KAd SW ADDR Γ)
    (hmpt : (nm "mpt", ValueHOL.val (.word M)) ∈ kv) (haddr : (nm "addr", ValueHOL.val (.word ADDR)) ∈ kv)
    (hnr : (nm "new_roots", ValueHOL.val (.word NR)) ∈ kv)
    (hfr : ∀ p ∈ kv, p.1 ≠ nm "root")
    {Rv : Gam → Ptrs → Mem → ValueHOL 64 → Prop} :
    AH σ (GI a (LV kv) (IA a K C NR SW AW ND M VB)) csr_root_1
      (GP a (LV kv) (IA a K C NR SW AW ND M VB) Rv) bRootAmN bRootAmA := by
  unfold csr_root_1 bRootAmN bRootAmA
  refine ah_allocQ ha haC hCb haH (n := 32) (by norm_num) (by norm_num) hfr
    (E := IA a K C NR SW AW ND M VB)
    (Q := fun H Γ q mm => IA a K C NR SW AW ND M VB Γ q mm ∧ FBlk a.p0 H 32 Γ q ∧ VB.toNat + 96 ≤ H.toNat)
    ?_ ?_ (L2 := fun m => ∃ H : BitVec 64, LV ((nm "root", ValueHOL.val (.word H)) :: kv) m)
    (fun m0 m _ ⟨H, h⟩ => lv_res (lv_mono h (fun p hp => List.mem_cons_of_mem _ hp)) hfr _)
  · intro s st Γ Γ' q q' H hext hh hh' hmo hnf hmd hE hHn hFB hmem
    refine ⟨ia_nb haC hCb hK (by decide) (by intro c hc; simp at hc) hmd hext hnf hmo hh hh' hE, hFB, ?_⟩
    have := hE.2.2.2.1.2.2.2.1; omega
  · intro H
    let kvr : List (MlS × ValueHOL 64) := (nm "root", ValueHOL.val (.word H)) :: kv
    have hmptr : (nm "mpt", ValueHOL.val (.word M)) ∈ kvr := List.mem_cons_of_mem _ hmpt
    have haddrr : (nm "addr", ValueHOL.val (.word ADDR)) ∈ kvr := List.mem_cons_of_mem _ haddr
    have hnrr : (nm "new_roots", ValueHOL.val (.word NR)) ∈ kvr := List.mem_cons_of_mem _ hnr
    have hrootr : (nm "root", ValueHOL.val (.word H)) ∈ kvr := List.mem_cons_self ..
    refine ah_weakL (L := LV kvr) (fun m hm => ⟨H, hm⟩) (ah_seq (L := LV kvr)
      (E := IA a K C NR SW AW ND M VB) ?_ ?_)
    · refine ah_pre (P := GI a (LV kvr) (fun Γ q mm => IA a K C NR SW AW ND M VB Γ q mm ∧
        FBlk a.p0 H 32 Γ q ∧ VB.toNat + 96 ≤ H.toNat)) ?_ (fun s _ h => h)
      refine ah_callX ha (cs := []) (capSub_nil _) (sa_mpt_root hCb haH) (funSpec_true _)
        (by simp [mrSig]) (fun h => by simp [mrSig] at h) mr8_amhp ?_ ?_ ?_
      · intro s Γ q hs hL hh hE vs hvs callee
        have hev : evs s [lv (nm "mpt"), lv (nm "root")] = some [.val (.word M), .val (.word H)] :=
          evs_cons (lv_ev hL hmptr) (evs_cons (lv_ev hL hrootr) evs_nil)
        rw [hev] at hvs; cases hvs
        obtain ⟨hIA, hFB, hVH⟩ := hE
        obtain ⟨e0, hb, hbo⟩ := blk_buf hCb hFB (WaveHelpers.heap_ord hh) (off := 0) (n := 32) (by omega) (by omega)
        have e0' : H + BitVec.ofNat 64 0 = H := by simp
        rw [e0'] at hb hbo; rw [hCb] at hb
        exact preMr_of_heap haC haH hh callee (argsOK_ab hb) hIA.2.2.1.1.2.2.2.2.2
      · intro s Γ q hs hL hh hE vs hvs
        have hev : evs s [lv (nm "mpt"), lv (nm "root")] = some [.val (.word M), .val (.word H)] :=
          evs_cons (lv_ev hL hmptr) (evs_cons (lv_ev hL hrootr) evs_nil)
        rw [hev] at hvs; cases hvs
        obtain ⟨hIA, hFB, hVH⟩ := hE
        obtain ⟨e0, hb, hbo⟩ := blk_buf hCb hFB (WaveHelpers.heap_ord hh) (off := 0) (n := 32) (by omega) (by omega)
        have e0' : H + BitVec.ofNat 64 0 = H := by simp
        rw [e0'] at hb hbo
        exact ⟨argsOK_ab hb, fun x hx => Or.inr (Or.inr (Or.inl (hbo x (argCells_ab hx)).2.1)),
          fun callee => ⟨M, H, rfl, mrecF_of_hRec hh.2.1 hIA.2.2.1.1⟩⟩
      · intro s st vs callee r Γ Γ' q q' hs hL hvs he hE hLc hQ hh hext hh' hmo hnf hnfp hmd hret
        have hev : evs s [lv (nm "mpt"), lv (nm "root")] = some [.val (.word M), .val (.word H)] :=
          evs_cons (lv_ev hL hmptr) (evs_cons (lv_ev hL hrootr) evs_nil)
        rw [hev] at hvs; cases hvs
        obtain ⟨hIA, hFB, hVH⟩ := hE
        refine ⟨scrOld_of_nf0 (layout_of_heap haC hh') (hnfp rfl), fun _ => ?_⟩
        obtain ⟨e0, hb, hbo⟩ := blk_buf hCb hFB (WaveHelpers.heap_ord hh) (off := 0) (n := 32) (by omega) (by omega)
        have e0' : H + BitVec.ofNat 64 0 = H := by simp
        rw [e0'] at hbo
        have hM := hIA.2.2.2.2.1; have hV96 := hIA.2.2.2.1.2.2.2.1; have hV8 := hIA.2.2.2.1.1
        exact ia_call haC hCb hK (cs := []) (by intro c hc; simp at hc) hmd hext hnf hmo hh hh'
          (fun y hy => by
            have := hbo y (argCells_ab hy); have hy8 := (argCells_ab hy).1
            exact ⟨this.1, by omega, by omega⟩) hIA
    · refine ah_chset ha hCb haH hgr (th := Types.tHTh20) (by decide) hcH (T := NR) (key := ADDR) (val := H)
        (E := IA a K C NR SW AW ND M VB) (L := LV kvr) ?_ ?_ ?_ ?_ ?_
      · exact fun s hL => evs_cons (lv_ev hL hnrr) (evs_cons (lv_ev hL haddrr) (evs_cons (lv_ev hL hrootr) evs_nil))
      · exact fun s Γ q hh hE => hE.1.2.1
      · intro s Γ q hh hE; change Fits Γ .scalar H; trivial
      · intro s Γ q hh hE
        have hT : ∃ od ∈ Γ, od.base = NR ∧ od.ty = Types.tHTh20 := hE.1.2.1
        have hkl : htKL Types.tHTh20 = 20 := by decide
        refine rdkey_core (gamOK_of_layout (layout_of_heap haC hh)) (th := Types.tHTh20) (t := Types.tHTbt20)
          (B := SW) (key := ADDR) (by decide) (by decide) (by decide) (by decide) ?_ hT
        rw [hkl]; exact hAd Γ hE.2.2.2.2.2
      · intro s st Γ Γ' q q' hext hh hh' hmo hnf hmd hE
        exact ia_nb haC hCb hK (setSigR_nb _) (by unfold CapsAvoid HtabEntries.capsHT; decide) hmd hext hnf hmo hh hh' hE

private theorem pass_while_hpMonoB :
    hpMonoB csrHpMonoNames (.while (.cmp .less (lv (nm "pass")) (cw 2)) csr_j_1) = true := by
  decide_cbv

theorem stage_pass_ah {a : Act σ} (ha : ActOK a guestCtx) (haC : a.C = Types.guestC)
    (hCb : a.Cb = Types.guestC) (haH : a.H = Hooks.guestHooksR (σ := σ)) (hgr : a.sg.grows = true)
    (hcI : capSub insCaps a.caps = true)
    (hcH : capSub (HtabEntries.capsHT Types.tHTh20) a.caps = true)
    {B : List (MlS × ValueHOL 64)} {C NR SW AW ND M VB INN ADDR : BitVec 64}
    {K : Gam → Prop}
    (hK : ∀ Γ Γ' : Gam, Ext Γ Γ' → GamOK Γ' → K Γ → K Γ')
    (hAd : ∀ Γ, K Γ → KAd SW ADDR Γ)
    (hFit : ∀ Γ, K Γ → FourthCsrInnerLink.InnerFits INN Γ)
    (hinn : (nm "inner", ValueHOL.val (.word INN)) ∈ B)
    (hvb : (nm "vbuf", ValueHOL.val (.word VB)) ∈ B) (hmpt : (nm "mpt", ValueHOL.val (.word M)) ∈ B)
    (haddr : (nm "addr", ValueHOL.val (.word ADDR)) ∈ B)
    (hnr : (nm "new_roots", ValueHOL.val (.word NR)) ∈ B)
    (hfr : ∀ p ∈ B, p.1 ≠ nm "pass" ∧ p.1 ≠ nm "j" ∧ p.1 ≠ nm "icount" ∧ p.1 ≠ nm "e" ∧ p.1 ≠ nm "v" ∧
      p.1 ≠ nm "z" ∧ p.1 ≠ nm "n" ∧ p.1 ≠ nm "w" ∧ p.1 ≠ nm "enc" ∧ p.1 ≠ nm "root")
    {Rv : Gam → Ptrs → Mem → ValueHOL 64 → Prop} :
    AH σ (GI a (LV B) (IA a K C NR SW AW ND M VB)) csr_pass_1
      (GP a (LV B) (IA a K C NR SW AW ND M VB) Rv) bPassAmN bPassAmA := by
  unfold csr_pass_1 bPassAmN bPassAmA
  refine ah_dec ha.hH (L1 := LV ((nm "pass", ValueHOL.val (.word 0#64)) :: B))
    (L2 := fun m => ∃ P : BitVec 64, LV ((nm "pass", ValueHOL.val (.word P)) :: B) m) ?_ ?_
    (fun m0 m _ ⟨P, h⟩ => lv_res (lv_mono h (fun p hp => List.mem_cons_of_mem _ hp)) (fun p hp => (hfr p hp).1) _)
  · intro s _ hL v hv; rw [ev_cw] at hv; cases hv
    exact lv_cons (lv_set hL (fun p hp => (hfr p hp).1) _) (by simp [setVarHOLFinite, FUPDATE])
  · refine ah_seq (L := fun m => ∃ P : BitVec 64, LV ((nm "pass", ValueHOL.val (.word P)) :: B) m)
      (E := IA a K C NR SW AW ND M VB) ?_ ?_
    · have hPassCH : CH σ (GI a (LV ((nm "pass", ValueHOL.val (.word 0#64)) :: B)) (IA a K C NR SW AW ND M VB))
          (.while (.cmp .less (lv (nm "pass")) (cw 2)) csr_j_1)
          (GP a (fun m => ∃ P : BitVec 64, LV ((nm "pass", ValueHOL.val (.word P)) :: B) m) (IA a K C NR SW AW ND M VB) Rv)
          bPassLoop := by
        refine ch_pre (P := fun s => GI a (fun m => ∃ P : BitVec 64, LV ((nm "pass", ValueHOL.val (.word P)) :: B) m)
            (IA a K C NR SW AW ND M VB) s ∧ ∃ w : BitVec 64,
              s.locals.lookup (nm "pass") = some (.val (.word w)) ∧ w.toNat ≤ (2#64 : BitVec 64).toNat)
          (FourthCsrExactCH.gc_while_bounded_exact ha.hH (i := nm "pass") (E0 := cw 2) (M := 2) (by decide) ?_
            (fun s _ h _ => h) (noContB_sound _ (by decide_cbv)) (stepsB_sound (nm "pass") true _ (by decide_cbv))
            (fun s _ _ => ⟨2#64, ev_cw s 2, by decide⟩))
          (fun s _ ⟨hL, rest⟩ => ⟨⟨⟨_, hL⟩, rest⟩, 0#64, hL _ (List.mem_cons_self ..), by decide⟩)
        refine ch_pre (FourthCsrCaller.cstage_pass_typed ha haC hCb haH hgr hcI hK hFit hinn hvb hmpt
          (fun p hp => ⟨(hfr p hp).1, (hfr p hp).2.1, (hfr p hp).2.2.1, (hfr p hp).2.2.2.1, (hfr p hp).2.2.2.2.1,
            (hfr p hp).2.2.2.2.2.1, (hfr p hp).2.2.2.2.2.2.1, (hfr p hp).2.2.2.2.2.2.2.1, (hfr p hp).2.2.2.2.2.2.2.2.1⟩))
          (fun _ _ h => h.1)
      exact ⟨hPassCH.1, amhp_of_cost hPassCH.2 fun s hs hP hg _ =>
        (csrHpMono_prog pass_while_hpMonoB s hs (hpState_of_gi hP) hg).2⟩
    · refine ah_exL fun P => ?_
      let kvp : List (MlS × ValueHOL 64) := (nm "pass", ValueHOL.val (.word P)) :: B
      refine ah_weakL (L := LV kvp) (fun m hm => ⟨P, hm⟩) ?_
      exact stage_root_ah ha haC hCb haH hgr hcH hK hAd (List.mem_cons_of_mem _ hmpt)
        (List.mem_cons_of_mem _ haddr) (List.mem_cons_of_mem _ hnr)
        (fun p hp => by
          rcases List.mem_cons.mp hp with rfl | hp
          · dsimp only; decide
          · exact (hfr p hp).2.2.2.2.2.2.2.2.2)

theorem stage_vbuf_ah {a : Act σ} (ha : ActOK a guestCtx) (haC : a.C = Types.guestC)
    (hCb : a.Cb = Types.guestC) (haH : a.H = Hooks.guestHooksR (σ := σ)) (hgr : a.sg.grows = true)
    (hcI : capSub insCaps a.caps = true)
    (hcH : capSub (HtabEntries.capsHT Types.tHTh20) a.caps = true)
    {B : List (MlS × ValueHOL 64)} {C NR SW AW ND M INN ADDR : BitVec 64}
    {K : Gam → Prop}
    (hK : ∀ Γ Γ' : Gam, Ext Γ Γ' → GamOK Γ' → K Γ → K Γ')
    (hAd : ∀ Γ, K Γ → KAd SW ADDR Γ)
    (hFit : ∀ Γ, K Γ → FourthCsrInnerLink.InnerFits INN Γ)
    (hinn : (nm "inner", ValueHOL.val (.word INN)) ∈ B) (hmpt : (nm "mpt", ValueHOL.val (.word M)) ∈ B)
    (haddr : (nm "addr", ValueHOL.val (.word ADDR)) ∈ B) (hnr : (nm "new_roots", ValueHOL.val (.word NR)) ∈ B)
    (hfr : ∀ p ∈ B, ∀ x ∈ nm "vbuf" :: nsV, p.1 ≠ x)
    {Rv : Gam → Ptrs → Mem → ValueHOL 64 → Prop} :
    AH σ (GI a (LV B) (IM a K C NR SW AW ND M)) csr_vbuf_1
      (GP a (LV B) (IM a K C NR SW AW ND M) Rv) bVbufAmN bVbufAmA := by
  unfold csr_vbuf_1 bVbufAmN bVbufAmA
  refine ah_allocQ ha haC hCb haH (n := 96) (by norm_num) (by norm_num) (x := nm "vbuf")
    (fun p hp => hfr p hp _ (by decide)) (E := IM a K C NR SW AW ND M)
    (Q := fun H Γ q mm => IA a K C NR SW AW ND M H Γ q mm) ?_ ?_
    (L2 := fun m => ∃ H : BitVec 64, LV ((nm "vbuf", ValueHOL.val (.word H)) :: B) m)
    (fun m0 m _ ⟨H, h⟩ => lv_res (lv_mono h (fun p hp => List.mem_cons_of_mem _ hp)) (fun p hp => hfr p hp _ (by decide)) _)
  · intro s st Γ Γ' q q' H hext hh hh' hmo hnf hmd hE hHn hFB hmem
    refine ia_of_im (im_nb haC hCb hK (by decide) (by intro c hc; simp at hc) hmd hext hnf hmo hh hh' hE) hFB ?_
    have := hE.2.2.1.1.2.2.1; omega
  · intro H
    let B' : List (MlS × ValueHOL 64) := (nm "vbuf", ValueHOL.val (.word H)) :: B
    have hfr' : ∀ p ∈ B', ∀ x ∈ nsV, p.1 ≠ x := fresh_cons (fun p hp x hx => hfr p hp x (List.mem_cons_of_mem _ hx)) (by decide)
    refine ah_weakL (L := LV B') (fun m hm => ⟨H, hm⟩) (ah_weakE (E := fun Γ q mm => IA a K C NR SW AW ND M H Γ q mm)
      (fun Γ q mm h => im_of_ia h) ?_)
    refine stage_pass_ah ha haC hCb haH hgr hcI hcH hK hAd hFit (INN := INN) (ADDR := ADDR)
      (List.mem_cons_of_mem _ hinn) (List.mem_cons_self ..) (List.mem_cons_of_mem _ hmpt)
      (List.mem_cons_of_mem _ haddr) (List.mem_cons_of_mem _ hnr) ?_
    intro p hp
    exact ⟨hfr' p hp _ (by simp [nsV]), hfr' p hp _ (by simp [nsV]), hfr' p hp _ (by simp [nsV]),
      hfr' p hp _ (by simp [nsV]), hfr' p hp _ (by simp [nsV]), hfr' p hp _ (by simp [nsV]),
      hfr' p hp _ (by simp [nsV]), hfr' p hp _ (by simp [nsV]), hfr' p hp _ (by simp [nsV]),
      hfr' p hp _ (by simp [nsV])⟩

theorem stage_mpt_ah {a : Act σ} (ha : ActOK a guestCtx) (haC : a.C = Types.guestC)
    (hCb : a.Cb = Types.guestC) (haH : a.H = Hooks.guestHooksR (σ := σ)) (hgr : a.sg.grows = true)
    (hcI : capSub insCaps a.caps = true)
    (hcH : capSub (HtabEntries.capsHT Types.tHTh20) a.caps = true)
    {B : List (MlS × ValueHOL 64)} {C NR SW AW ND OR INN ADDR : BitVec 64}
    {K : Gam → Prop}
    (hK : ∀ Γ Γ' : Gam, Ext Γ Γ' → GamOK Γ' → K Γ → K Γ')
    (hAd : ∀ Γ, K Γ → KAd SW ADDR Γ)
    (hFit : ∀ Γ, K Γ → FourthCsrInnerLink.InnerFits INN Γ)
    (hnd : (nm "nodedb", ValueHOL.val (.word ND)) ∈ B) (hor : (nm "old_root", ValueHOL.val (.word OR)) ∈ B)
    (hinn : (nm "inner", ValueHOL.val (.word INN)) ∈ B) (haddr : (nm "addr", ValueHOL.val (.word ADDR)) ∈ B)
    (hnr : (nm "new_roots", ValueHOL.val (.word NR)) ∈ B)
    (hfr : ∀ p ∈ B, ∀ x ∈ nm "mpt" :: nm "vbuf" :: nsV, p.1 ≠ x)
    {Rv : Gam → Ptrs → Mem → ValueHOL 64 → Prop} :
    AH σ (GI a (LV B) (IB a K C NR SW AW ND)) csr_mpt_1
      (GP a (LV B) (IB a K C NR SW AW ND) Rv) bMptAmN bMptAmA := by
  unfold csr_mpt_1 bMptAmN bMptAmA
  refine ah_decCallX ha (cs := []) (capSub_nil _) (sa_mfw hCb haH) (funSpec_true _) (by simp [mfwSig])
    (fun _ => hgr) mfw_amhp
    (L1 := fun v m => ∃ M : BitVec 64, v = .val (.word M) ∧ LV ((nm "mpt", v) :: B) m)
    (E1 := fun v Γ q mm => ∀ M : BitVec 64, v = .val (.word M) → IM a K C NR SW AW ND M Γ q mm)
    (L2 := fun m => ∃ M : BitVec 64, LV ((nm "mpt", ValueHOL.val (.word M)) :: B) m) ?_ ?_ ?_ ?_ ?_
    (fun m0 m _ ⟨M, h⟩ => lv_res (lv_mono h (fun p hp => List.mem_cons_of_mem _ hp)) (fun p hp => hfr p hp _ (by decide)) _)
  · intro s Γ q hs hL hh hE vs hvs callee
    have hev : evs s [lv (nm "nodedb"), lv (nm "old_root"), cw 1] =
        some [.val (.word ND), .val (.word OR), .val (.word 1#64)] :=
      evs_cons (lv_ev hL hnd) (evs_cons (lv_ev hL hor) (evs_cons (ev_cw s 1) evs_nil))
    rw [hev] at hvs; cases hvs
    have hGc : G Types.guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s callee) := by
      have := Struct.G_congr (s := s) ha.hH rfl rfl rfl rfl hh.1; rwa [haC, haH] at this
    obtain ⟨ow, how, hty, hndv⟩ := hE.2.1
    have hdw := dwTPre_of_obj hGc how hty (.val (.word OR))
    have e : MemSafe.rd (callEntryStateHOLFinite s callee).memory ow.base = ND := hndv.symm
    rw [e] at hdw
    exact mfw_map _ _ Γ ⟨ND, OR, 1#64, rfl, hdw⟩
  · intro s Γ q hs hL hh hE vs hvs
    have hev : evs s [lv (nm "nodedb"), lv (nm "old_root"), cw 1] =
        some [.val (.word ND), .val (.word OR), .val (.word 1#64)] :=
      evs_cons (lv_ev hL hnd) (evs_cons (lv_ev hL hor) (evs_cons (ev_cw s 1) evs_nil))
    rw [hev] at hvs; cases hvs
    refine ⟨(anyArgsG (by simp [mfwSig]) rfl hev).1, fun x hx => (argCells_nb (by decide) hx).elim, fun callee => ?_⟩
    have hGc : G Types.guestC (Hooks.guestHooksR (σ := σ)) Γ (callEntryStateHOLFinite s callee) := by
      have := Struct.G_congr (s := s) ha.hH rfl rfl rfl rfl hh.1; rwa [haC, haH] at this
    obtain ⟨ow, how, hty, hndv⟩ := hE.2.1
    have hdw := dwTPre_of_obj hGc how hty (.val (.word OR))
    have e : MemSafe.rd (callEntryStateHOLFinite s callee).memory ow.base = ND := hndv.symm
    rw [e] at hdw
    exact ⟨ND, OR, 1#64, rfl, hdw⟩
  · intro s st vs callee r Γ Γ' q q' hs hL hvs he hE hLc hQ hh hext hh' hmo hnf hnfp hmd hret
    have hev : evs s [lv (nm "nodedb"), lv (nm "old_root"), cw 1] =
        some [.val (.word ND), .val (.word OR), .val (.word 1#64)] :=
      evs_cons (lv_ev hL hnd) (evs_cons (lv_ev hL hor) (evs_cons (ev_cw s 1) evs_nil))
    rw [hev] at hvs; cases hvs
    refine ⟨hQ.1, fun v hv hsh M hM => ?_⟩
    have hq0 : ptrsOf (callEntryStateHOLFinite s callee) = some q :=
      (InitECandidate.Solver.Band.ptrsOf_glob (t := callEntryStateHOLFinite s callee) (s := s) rfl).trans hh.2.1
    obtain ⟨M', hM', hHR⟩ := hQ.2 v hv q q' hq0 hh'.2.1
    rw [hM] at hM'; simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hM'; subst hM'
    exact im_of_ib (ib_nb haC hCb hK (by decide) (by intro c hc; simp at hc) hmd hext hh hh' hE)
      ⟨hHR.1, fun c hc => Struct.notAlloc_mono hh.2.2.1 (hHR.2 c hc)⟩
  · intro s st v hL hsh
    obtain ⟨M, rfl⟩ := val_of_shapeEq_one' hsh
    exact ⟨M, rfl, lv_cons (lv_set hL (fun p hp => hfr p hp _ (by decide)) _) (by simp [setVarHOLFinite, FUPDATE])⟩
  · intro v
    by_cases hw : ∃ M : BitVec 64, v = .val (.word M)
    swap
    · exact ah_false fun s _ h => hw (by obtain ⟨M, hM, -⟩ := h.1; exact ⟨M, hM⟩)
    obtain ⟨M, rfl⟩ := hw
    let B' : List (MlS × ValueHOL 64) := (nm "mpt", ValueHOL.val (.word M)) :: B
    have hfr' : ∀ p ∈ B', ∀ x ∈ nm "vbuf" :: nsV, p.1 ≠ x := fresh_cons
      (fun p hp x hx => hfr p hp x (List.mem_cons_of_mem _ hx)) (by decide)
    refine ah_pre (P := GI a (LV B') (IM a K C NR SW AW ND M)) ?_
      (fun s _ ⟨⟨M', hM', hL⟩, Γ, q, he, hh, hsc, hE⟩ => by
        simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hM'; subst hM'
        exact ⟨hL, Γ, q, he, hh, hsc, hE M rfl⟩)
    refine ah_weakL (L := LV B') (fun m hm => ⟨M, hm⟩) (ah_weakE (E := fun Γ q mm => IM a K C NR SW AW ND M Γ q mm)
      (fun Γ q mm h => ib_of_im h) ?_)
    exact stage_vbuf_ah ha haC hCb haH hgr hcI hcH hK hAd hFit (INN := INN) (List.mem_cons_of_mem _ hinn)
      (List.mem_cons_self ..) (List.mem_cons_of_mem _ haddr) (List.mem_cons_of_mem _ hnr) hfr'

theorem stage_oldroot_ah {a : Act σ} (ha : ActOK a guestCtx) (haC : a.C = Types.guestC)
    (hCb : a.Cb = Types.guestC) (haH : a.H = Hooks.guestHooksR (σ := σ)) (hgr : a.sg.grows = true)
    (hcI : capSub insCaps a.caps = true)
    (hcH : capSub (HtabEntries.capsHT Types.tHTh20) a.caps = true)
    {B : List (MlS × ValueHOL 64)} {C NR SW AW ND INN ADDR : BitVec 64}
    {K : Gam → Prop}
    (hK : ∀ Γ Γ' : Gam, Ext Γ Γ' → GamOK Γ' → K Γ → K Γ')
    (hAd : ∀ Γ, K Γ → KAd SW ADDR Γ)
    (hFit : ∀ Γ, K Γ → FourthCsrInnerLink.InnerFits INN Γ)
    (hnd : (nm "nodedb", ValueHOL.val (.word ND)) ∈ B) (hinn : (nm "inner", ValueHOL.val (.word INN)) ∈ B)
    (haddr : (nm "addr", ValueHOL.val (.word ADDR)) ∈ B) (hnr : (nm "new_roots", ValueHOL.val (.word NR)) ∈ B)
    (hfr : ∀ p ∈ B, ∀ x ∈ nm "old_root" :: nm "mpt" :: nm "vbuf" :: nsV, p.1 ≠ x)
    {Rv : Gam → Ptrs → Mem → ValueHOL 64 → Prop} :
    AH σ (GI a (LV B) (IB a K C NR SW AW ND)) csr_old_root_1
      (GP a (LV B) (IB a K C NR SW AW ND) Rv) bOldRootAmN bOldRootAmA := by
  unfold csr_old_root_1 bOldRootAmN bOldRootAmA
  refine ah_decCallT ha haC hCb haH (cs := []) (capSub_nil _) (sa_cast hCb haH wsroot_R) (funSpec_true _)
    (by simp) (fun h => by simp at h)
    (L1 := fun v m => ∃ OR : BitVec 64, v = .val (.word OR) ∧ LV ((nm "old_root", v) :: B) m)
    (E1 := fun _ => IB a K C NR SW AW ND)
    (L2 := fun m => ∃ OR : BitVec 64, LV ((nm "old_root", ValueHOL.val (.word OR)) :: B) m)
    (E2 := IB a K C NR SW AW ND) ?_ ?_ ?_ ?_
    (fun m0 m _ ⟨OR, h⟩ => lv_res (lv_mono h (fun p hp => List.mem_cons_of_mem _ hp)) (fun p hp => hfr p hp _ (by decide)) _)
  · intro s Γ q hs hL hh hE vs hvs
    have hev : evs s [lv (nm "addr")] = some [.val (.word ADDR)] := evs_cons (lv_ev hL haddr) evs_nil
    rw [hev] at hvs; cases hvs
    exact ⟨(anyArgsG (by simp) rfl hev).1, fun x hx => (argCells_nb (by decide) hx).elim, fun _ => trivial⟩
  · intro s st vs callee r Γ Γ' q q' hs hL hvs he hE hLc hQ hh hext hh' hmo hnf hnfp hmd hret
    refine ⟨scrOld_of_nf0 (layout_of_heap haC hh') (hnfp rfl), fun v hv' hsh => ?_⟩
    exact ib_nb haC hCb hK (by decide) (by intro c hc; simp at hc) hmd hext hh hh' hE
  · intro s st v hL hsh
    obtain ⟨OR, rfl⟩ := val_of_shapeEq_one' hsh
    exact ⟨OR, rfl, lv_cons (lv_set hL (fun p hp => hfr p hp _ (by decide)) _) (by simp [setVarHOLFinite, FUPDATE])⟩
  · intro v
    by_cases hw : ∃ OR : BitVec 64, v = .val (.word OR)
    swap
    · exact ah_false fun s _ h => hw (by obtain ⟨OR, hOR, -⟩ := h.1; exact ⟨OR, hOR⟩)
    obtain ⟨OR, rfl⟩ := hw
    let B' : List (MlS × ValueHOL 64) := (nm "old_root", ValueHOL.val (.word OR)) :: B
    have hfr' : ∀ p ∈ B', ∀ x ∈ nm "mpt" :: nm "vbuf" :: nsV, p.1 ≠ x := fresh_cons
      (fun p hp x hx => hfr p hp x (List.mem_cons_of_mem _ hx)) (by decide)
    refine ah_pre (P := GI a (LV B') (IB a K C NR SW AW ND)) ?_
      (fun s _ ⟨⟨OR', hOR', hL⟩, Γ, q, he, hh, hsc, hE⟩ => by
        simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hOR'; subst hOR'
        exact ⟨hL, Γ, q, he, hh, hsc, hE⟩)
    refine ah_weakL (L := LV B') (fun m hm => ⟨OR, hm⟩) ?_
    exact stage_mpt_ah ha haC hCb haH hgr hcI hcH hK hAd hFit (OR := OR) (INN := INN) (List.mem_cons_of_mem _ hnd)
      (List.mem_cons_self ..) (List.mem_cons_of_mem _ hinn) (List.mem_cons_of_mem _ haddr)
      (List.mem_cons_of_mem _ hnr) hfr'

theorem stage_hasset_ah {a : Act σ} (ha : ActOK a guestCtx) (haC : a.C = Types.guestC)
    (hCb : a.Cb = Types.guestC) (haH : a.H = Hooks.guestHooksR (σ := σ)) (hgr : a.sg.grows = true)
    (hcI : capSub insCaps a.caps = true)
    (hcH : capSub (HtabEntries.capsHT Types.tHTh20) a.caps = true)
    (hcC : capSub (HtabEntries.capsHT Types.tHTb20) a.caps = true)
    {B : List (MlS × ValueHOL 64)} {C NR SW AW ND INN ADDR : BitVec 64}
    {K : Gam → Prop}
    (hK : ∀ Γ Γ' : Gam, Ext Γ Γ' → GamOK Γ' → K Γ → K Γ')
    (hAd : ∀ Γ, K Γ → KAd SW ADDR Γ)
    (hFit : ∀ Γ, K Γ → FourthCsrInnerLink.InnerFits INN Γ)
    (hcache : (nm "cache", ValueHOL.val (.word C)) ∈ B) (hnd : (nm "nodedb", ValueHOL.val (.word ND)) ∈ B)
    (hinn : (nm "inner", ValueHOL.val (.word INN)) ∈ B) (haddr : (nm "addr", ValueHOL.val (.word ADDR)) ∈ B)
    (hnr : (nm "new_roots", ValueHOL.val (.word NR)) ∈ B)
    (hfr : ∀ p ∈ B, ∀ x ∈ nm "has" :: nm "old_root" :: nm "mpt" :: nm "vbuf" :: nsV, p.1 ≠ x)
    {Rv : Gam → Ptrs → Mem → ValueHOL 64 → Prop} :
    AH σ (GI a (LV B) (IB a K C NR SW AW ND)) csr_has_1
      (GP a (LV B) (IB a K C NR SW AW ND) Rv) bHasAmN bHasAmA := by
  unfold csr_has_1 bHasAmN bHasAmA
  refine ah_decCallT ha haC hCb haH (cs := []) (capSub_nil _) (sa_cast hCb haH has_R) (funSpec_true _)
    (by simp) (fun h => by simp at h)
    (L1 := fun v m => ∃ HS : BitVec 64, v = .val (.word HS) ∧ LV ((nm "has", v) :: B) m)
    (E1 := fun _ => IB a K C NR SW AW ND)
    (L2 := fun m => ∃ HS : BitVec 64, LV ((nm "has", ValueHOL.val (.word HS)) :: B) m)
    (E2 := IB a K C NR SW AW ND) ?_ ?_ ?_ ?_
    (fun m0 m _ ⟨HS, h⟩ => lv_res (lv_mono h (fun p hp => List.mem_cons_of_mem _ hp)) (fun p hp => hfr p hp _ (by decide)) _)
  · intro s Γ q hs hL hh hE vs hvs
    have hev : evs s [lv (nm "cache"), lv (nm "addr")] = some [.val (.word C), .val (.word ADDR)] :=
      evs_cons (lv_ev hL hcache) (evs_cons (lv_ev hL haddr) evs_nil)
    rw [hev] at hvs; cases hvs
    exact ⟨(anyArgsG (by simp) rfl hev).1, fun x hx => (argCells_nb (by decide) hx).elim, fun _ => trivial⟩
  · intro s st vs callee r Γ Γ' q q' hs hL hvs he hE hLc hQ hh hext hh' hmo hnf hnfp hmd hret
    refine ⟨scrOld_of_nf0 (layout_of_heap haC hh') (hnfp rfl), fun v hv' hsh => ?_⟩
    exact ib_nb haC hCb hK (by decide) (by intro c hc; simp at hc) hmd hext hh hh' hE
  · intro s st v hL hsh
    obtain ⟨HS, rfl⟩ := val_of_shapeEq_one' hsh
    exact ⟨HS, rfl, lv_cons (lv_set hL (fun p hp => hfr p hp _ (by decide)) _) (by simp [setVarHOLFinite, FUPDATE])⟩
  · intro v
    by_cases hw : ∃ HS : BitVec 64, v = .val (.word HS)
    swap
    · exact ah_false fun s _ h => hw (by obtain ⟨HS, hHS, -⟩ := h.1; exact ⟨HS, hHS⟩)
    obtain ⟨HS, rfl⟩ := hw
    let B' : List (MlS × ValueHOL 64) := (nm "has", ValueHOL.val (.word HS)) :: B
    have hfr' : ∀ p ∈ B', ∀ x ∈ nm "old_root" :: nm "mpt" :: nm "vbuf" :: nsV, p.1 ≠ x := fresh_cons
      (fun p hp x hx => hfr p hp x (List.mem_cons_of_mem _ hx)) (by decide)
    refine ah_pre (P := GI a (LV B') (IB a K C NR SW AW ND)) ?_
      (fun s _ ⟨⟨HS', hHS', hL⟩, Γ, q, he, hh, hsc, hE⟩ => by
        simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hHS'; subst hHS'
        exact ⟨hL, Γ, q, he, hh, hsc, hE⟩)
    refine ah_weakL (L := LV B') (fun m hm => ⟨HS, hm⟩) ?_
    refine ah_seq (L := LV B') (E := IB a K C NR SW AW ND) ?_ ?_
    · refine ah_ite ?_ (ah_skip (fun s h => h.1))
      refine ah_pre (ah_chset ha hCb haH hgr (th := Types.tHTb20) (by decide) hcC (T := C) (key := ADDR)
        (val := 1#64) (E := IB a K C NR SW AW ND) (L := LV B') ?_ ?_ ?_ ?_ ?_) (fun s _ h => h.1)
      · exact fun s hL => evs_cons (lv_ev hL (List.mem_cons_of_mem _ hcache))
          (evs_cons (lv_ev hL (List.mem_cons_of_mem _ haddr)) (evs_cons (ev_cw s 1) evs_nil))
      · exact fun s Γ q hh hE => hE.1.1
      · intro s Γ q hh hE; change Fits Γ .scalar 1#64; trivial
      · intro s Γ q hh hE
        have hT : ∃ od ∈ Γ, od.base = C ∧ od.ty = Types.tHTb20 := hE.1.1
        have hkl : htKL Types.tHTb20 = 20 := by decide
        refine rdkey_core (gamOK_of_layout (layout_of_heap haC hh)) (th := Types.tHTb20) (t := Types.tHTbt20)
          (by decide) (by decide) (by decide) (B := SW) (key := ADDR) (by decide) ?_ hT
        rw [hkl]; exact hAd Γ hE.2.2
      · intro s st Γ Γ' q q' hext hh hh' hmo hnf hmd hE
        exact ib_nb haC hCb hK (setSigR_nb _) (by unfold CapsAvoid HtabEntries.capsHT; decide) hmd hext hh hh' hE
    · exact stage_oldroot_ah ha haC hCb haH hgr hcI hcH hK hAd hFit (INN := INN) (List.mem_cons_of_mem _ hnd)
        (List.mem_cons_of_mem _ hinn) (List.mem_cons_of_mem _ haddr) (List.mem_cons_of_mem _ hnr)
        (fun p hp x hx => hfr' p hp x hx)

theorem stage_item_ah {a : Act σ} (ha : ActOK a guestCtx) (haC : a.C = Types.guestC)
    (hCb : a.Cb = Types.guestC) (haH : a.H = Hooks.guestHooksR (σ := σ)) (hgr : a.sg.grows = true)
    (hcI : capSub insCaps a.caps = true)
    (hcH : capSub (HtabEntries.capsHT Types.tHTh20) a.caps = true)
    (hcC : capSub (HtabEntries.capsHT Types.tHTb20) a.caps = true)
    {B : List (MlS × ValueHOL 64)} {C NR SW AW ND : BitVec 64}
    (hsw : (nm "sw", ValueHOL.val (.word SW)) ∈ B)
    (hcache : (nm "cache", ValueHOL.val (.word C)) ∈ B)
    (hnd : (nm "nodedb", ValueHOL.val (.word ND)) ∈ B)
    (hnr : (nm "new_roots", ValueHOL.val (.word NR)) ∈ B)
    (hfr : ∀ p ∈ B, ∀ w ∈ nm "i" :: nsA, p.1 ≠ w)
    {Rv : Gam → Ptrs → Mem → ValueHOL 64 → Prop} :
    AH σ (GI a (fun m => ∃ I : BitVec 64, LV ((nm "i", ValueHOL.val (.word I)) :: B) m)
        (IB a (fun _ => True) C NR SW AW ND)) csr_s_1
      (GP a (fun m => ∃ I : BitVec 64, LV ((nm "i", ValueHOL.val (.word I)) :: B) m)
        (IB a (fun _ => True) C NR SW AW ND) Rv) bBodyAmN bBodyAmA := by
  have hX := (Rec.foldOK_guestR (σ := σ)).hX
  have hKt : ∀ Γ Γ' : Gam, Ext Γ Γ' → GamOK Γ' → True → True := fun _ _ _ _ h => h
  refine ah_exL fun I => ?_
  let kvi : List (MlS × ValueHOL 64) := (nm "i", ValueHOL.val (.word I)) :: B
  have hfri : ∀ p ∈ kvi, ∀ w ∈ nsA, p.1 ≠ w := fresh_cons
    (fun p hp w hw => hfr p hp w (List.mem_cons_of_mem _ hw)) (by decide)
  unfold csr_s_1 bBodyAmN bBodyAmA
  refine ah_decCallT ha haC hCb haH (cs := []) (capSub_nil _) (sa_cast hCb haH item_R) (HtabEntries.funSpec_item_j hX)
    (by simp) (fun h => by simp at h)
    (L1 := fun v m => (∃ x y z : BitVec 64, v = wv [x, y, z]) ∧ LV ((nm "s", v) :: kvi) m)
    (E1 := fun v Γ q mm => IB a (fun _ => True) C NR SW AW ND Γ q mm ∧
      ∀ x y z : BitVec 64, v = wv [x, y, z] → x ≠ 0 → (KeyIn Γ SW Types.tHTbt20 y 20 ∧ FourthCsrInnerLink.InnerFits z Γ))
    (L2 := fun m => ∃ x y z J : BitVec 64, LV ((nm "s", wv [x, y, z]) :: (nm "i", ValueHOL.val (.word J)) :: B) m)
    (E2 := IB a (fun _ => True) C NR SW AW ND) ?_ ?_ ?_ ?_
    (fun m0 m _ ⟨x, y, z, J, h⟩ => ⟨J, lv_res (lv_mono h (fun p hp => List.mem_cons_of_mem _ hp))
      (fun p hp => by
        rcases List.mem_cons.mp hp with rfl | hp
        · dsimp only; decide
        · exact hfr p hp _ (by decide)) _⟩)
  · intro s Γ q hs hL hh hE vs hvs
    have hev : evs s [lv (nm "sw"), lv (nm "i")] = some [.val (.word SW), .val (.word I)] :=
      evs_cons (lv_ev hL (List.mem_cons_of_mem _ hsw)) (evs_cons (lv_ev hL (List.mem_cons_self ..)) evs_nil)
    rw [hev] at hvs; cases hvs
    exact ⟨(anyArgsG (by simp) rfl hev).1, fun x hx => (argCells_nb (by decide) hx).elim, fun _ => trivial⟩
  · intro s st vs callee r Γ Γ' q q' hs hL hvs he hE hLc hQ hh hext hh' hmo hnf hnfp hmd hret
    have hev : evs s [lv (nm "sw"), lv (nm "i")] = some [.val (.word SW), .val (.word I)] :=
      evs_cons (lv_ev hL (List.mem_cons_of_mem _ hsw)) (evs_cons (lv_ev hL (List.mem_cons_self ..)) evs_nil)
    rw [hev] at hvs; cases hvs
    refine ⟨scrOld_of_nf0 (layout_of_heap haC hh') (hnfp rfl), fun v hv hsh => ⟨ib_nb haC hCb hKt
      (by decide) (by intro c hc; simp at hc) hmd hext hh hh' hE, ?_⟩⟩
    intro x y z hxyz hx
    obtain ⟨hmem, -, -, -, hRet⟩ := hLc
    have hret' := hRet v hv SW I rfl
    have hG' : G Types.guestC (Hooks.guestHooksR (σ := σ)) Γ' st := by have := hh'.1; rwa [haC, haH] at this
    obtain ⟨o, ho, hob, hot⟩ := (tb_ext hext hE.1).2.2.1
    subst hxyz
    have hr2 : HtabEntries.HiRet st SW I (wv [x, y, z]) := hiret_mem hmem.symm hret'
    obtain ⟨hKey, hFit⟩ := keyin_of_item hG' (t := Types.tHTbt20) (by decide) ho hob hot hr2 hx
    have hkl : htKL Types.tHTbt20 = 20 := by decide
    rw [hkl] at hKey; exact ⟨hKey, hFit⟩
  · intro s st v hL hsh
    obtain ⟨x, y, z, rfl⟩ := wv3_of_shape hsh
    exact ⟨⟨x, y, z, rfl⟩, lv_cons (lv_set hL (fun p hp => hfri p hp _ (by decide)) _) (by simp [setVarHOLFinite, FUPDATE])⟩
  · intro v
    by_cases hw : ∃ x y z : BitVec 64, v = wv [x, y, z]
    swap
    · exact ah_false fun s _ h => hw h.1.1
    obtain ⟨x, y, z, rfl⟩ := hw
    let kvs : List (MlS × ValueHOL 64) := (nm "s", wv [x, y, z]) :: kvi
    have hfrs : ∀ p ∈ kvs, ∀ w ∈ nm "addr" :: nm "inner" :: nm "has" :: nm "old_root" :: nm "mpt" ::
        nm "vbuf" :: nsV, p.1 ≠ w := fresh_cons
      (fun p hp w hw => hfri p hp w (List.mem_cons_of_mem _ hw)) (by decide)
    refine ah_pre (P := GI a (LV kvs) (fun Γ q mm => IB a (fun _ => True) C NR SW AW ND Γ q mm ∧
        ∀ x' y' z' : BitVec 64, wv [x, y, z] = wv [x', y', z'] → x' ≠ 0 → (KeyIn Γ SW Types.tHTbt20 y' 20 ∧ FourthCsrInnerLink.InnerFits z' Γ))) ?_
      (fun s _ ⟨⟨_, hL⟩, rest⟩ => ⟨hL, rest⟩)
    refine ah_weakL (L := fun m => ∃ x y z J : BitVec 64,
      LV ((nm "s", wv [x, y, z]) :: (nm "i", ValueHOL.val (.word J)) :: B) m) (fun m hm => hm) ?_
    refine ah_seq (L := LV kvs) (E := IB a (fun _ => True) C NR SW AW ND) ?_ ?_
    · refine ah_ite ?_ (ah_skip fun s h => let ⟨⟨hL, Γ, q, he, hh, hsc, hE⟩, _⟩ := h; ⟨hL, Γ, q, he, hh, hsc, hE.1⟩)
      refine ah_pre (P := GI a (LV kvs) (IB a (FourthCsrCaller.TypedK SW y z) C NR SW AW ND)) ?_ ?_
      · refine ah_weakE (E := IB a (FourthCsrCaller.TypedK SW y z) C NR SW AW ND) (fun Γ q mm h => ⟨h.1, h.2.1, trivial⟩) ?_
        unfold csr_addr_1 csr_inner_1
        let B1 : List (MlS × ValueHOL 64) := (nm "addr", ValueHOL.val (.word y)) :: kvs
        let B2 : List (MlS × ValueHOL 64) := (nm "inner", ValueHOL.val (.word z)) :: B1
        have hfr1 : ∀ p ∈ B1, ∀ w ∈ nm "inner" :: nm "has" :: nm "old_root" :: nm "mpt" :: nm "vbuf" :: nsV, p.1 ≠ w :=
          fresh_cons (fun p hp w hw => hfrs p hp w (List.mem_cons_of_mem _ hw)) (by decide)
        have hfr2 : ∀ p ∈ B2, ∀ w ∈ nm "has" :: nm "old_root" :: nm "mpt" :: nm "vbuf" :: nsV, p.1 ≠ w :=
          fresh_cons (fun p hp w hw => hfr1 p hp w (List.mem_cons_of_mem _ hw)) (by decide)
        refine ah_dec ha.hH (L1 := LV B1) (L2 := LV B1) ?_ ?_
          (fun m0 m _ h => lv_res (lv_mono h (fun p hp => List.mem_cons_of_mem _ hp)) (fun p hp => hfrs p hp _ (by decide)) _)
        · intro s' _ hL v' hv'
          rw [ev_rfield_wv (ws := [x, y, z]) (lv_ev hL (List.mem_cons_self ..)) (i := 1) (by simp)] at hv'; cases hv'
          exact lv_cons (lv_set hL (fun p hp => hfrs p hp _ (by decide)) _) (by simp [setVarHOLFinite, FUPDATE])
        · refine ah_dec ha.hH (L1 := LV B2) (L2 := LV B2) ?_ ?_
            (fun m0 m _ h => lv_res (lv_mono h (fun p hp => List.mem_cons_of_mem _ hp)) (fun p hp => hfr1 p hp _ (by decide)) _)
          · intro s' _ hL v' hv'
            rw [ev_rfield_wv (ws := [x, y, z]) (lv_ev hL (List.mem_cons_of_mem _ (List.mem_cons_self ..))) (i := 2) (by simp)] at hv'; cases hv'
            exact lv_cons (lv_set hL (fun p hp => hfr1 p hp _ (by decide)) _) (by simp [setVarHOLFinite, FUPDATE])
          · exact stage_hasset_ah ha haC hCb haH hgr hcI hcH hcC (INN := z) (ADDR := y)
              (FourthCsrCaller.typedK_stable SW y z) (fun Γ h => h.1) (fun Γ h => h.2)
              (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ hcache))))
              (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ hnd))))
              (List.mem_cons_self ..) (List.mem_cons_of_mem _ (List.mem_cons_self ..))
              (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (List.mem_cons_of_mem _ hnr)))) hfr2
      · intro st _ ⟨⟨hL, Γ, q, he, hh, hsc, hE⟩, hc⟩
        have hx0 : x ≠ 0 := ne0_of_then (ev_rfield_wv (ws := [x, y, z]) (lv_ev hL (List.mem_cons_self ..)) (i := 0) (by simp)) hc
        exact ⟨hL, Γ, q, he, hh, hsc, hE.1.1, hE.1.2.1, hE.2 x y z rfl hx0⟩
    · refine ah_assign ha.hH fun s' _ hL v' hv' => ?_
      rw [ev_add2 (lv_ev hL (List.mem_cons_of_mem _ (List.mem_cons_self ..))) (ev_cw s' 1)] at hv'; cases hv'
      have hB : LV B s'.locals := lv_mono hL (fun p hp => List.mem_cons_of_mem _ (List.mem_cons_of_mem _ hp))
      have h1 := lv_set hB (fun p hp => hfr p hp (nm "i") (List.mem_cons_self ..)) (.val (.word (I + 1#64)))
      have h2 := lv_cons h1 (x := nm "i") (v := .val (.word (I + 1#64))) (by simp [setVarHOLFinite, FUPDATE])
      have h3 := lv_cons h2 (x := nm "s") (v := wv [x, y, z]) (lk_keep (x := nm "i") (y := nm "s") (by decide) (hL _ (List.mem_cons_self ..)))
      exact ⟨x, y, z, I + 1#64, h3⟩

private theorem csr_s_1_noContB : noContB csr_s_1 = true := by
  unfold csr_s_1 csr_addr_1 csr_inner_1 csr_has_1 csr_old_root_1 csr_mpt_1 csr_vbuf_1 csr_pass_1 csr_root_1
  simp only [noContB, Bool.and_self]

private theorem csr_s_1_noCont : ∀ s : State σ, (evaluateHOLFiniteState s csr_s_1).1 ≠ some .continue :=
  noContB_sound (σ := σ) csr_s_1 csr_s_1_noContB

private theorem csr_s_1_stepB : stepsB (nm "i") true csr_s_1 = true := by
  have hj : keepsB (nm "i") csr_j_1 = true := by decide +kernel
  unfold csr_s_1 csr_addr_1 csr_inner_1 csr_has_1 csr_old_root_1 csr_mpt_1 csr_vbuf_1 csr_pass_1 csr_root_1
  simp only [stepsB, keepsB, hj]
  decide

private theorem csr_s_1_step : Steps σ (nm "i") (· + 1) csr_s_1 := by
  simpa [stepFun] using stepsB_sound (σ := σ) (nm "i") true csr_s_1 csr_s_1_stepB

private theorem csr_s_1_noBrk : ∀ s : State σ, (evaluateHOLFiniteState s csr_s_1).1 ≠ some .break := by
  have nb_dec : ∀ {x sh e k}, (∀ t : State σ, (evaluateHOLFiniteState t k).1 ≠ some .break) →
      ∀ t : State σ, (evaluateHOLFiniteState t (.dec x sh e k)).1 ≠ some .break := by
    intro x sh e k hk t; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · simp
    · split
      · exact hk _
      · simp
  have nb_dc : ∀ {x sh fn args k}, (∀ t : State σ, (evaluateHOLFiniteState t k).1 ≠ some .break) →
      ∀ t : State σ, (evaluateHOLFiniteState t (.decCall x sh fn args k)).1 ≠ some .break := by
    intro x sh fn args k hk t; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · simp
    · split
      · simp
      · split
        · simp
        · cases evaluateHOLFiniteState (_ : State σ) _ with
          | mk r st =>
            cases r with
            | none => simp
            | some rv =>
              cases rv with
              | returned _ =>
                dsimp only; split
                · exact hk _
                · simp
              | _ => simp
  have nb_cd : ∀ {fn args}, ∀ t : State σ, (evaluateHOLFiniteState t (.call (some (none, none)) fn args)).1 ≠ some .break := by
    intro fn args t; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · simp
    · split
      · simp
      · split
        · simp
        · cases evaluateHOLFiniteState (_ : State σ) _ with
          | mk r st =>
            cases r with
            | none => simp
            | some rv =>
              cases rv with
              | returned _ => dsimp only; split <;> simp
              | _ => simp
  have nb_seq : ∀ {a b}, (∀ t : State σ, (evaluateHOLFiniteState t a).1 ≠ some .break) →
      (∀ t : State σ, (evaluateHOLFiniteState t b).1 ≠ some .break) →
      ∀ t : State σ, (evaluateHOLFiniteState t (.seq a b)).1 ≠ some .break := by
    intro a b ha hb t; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    cases h1 : evaluateHOLFiniteState t a with
    | mk r1 t1 =>
      cases r1 with
      | none => exact hb t1
      | some rv => dsimp only; intro h; cases h; exact ha t (by rw [h1])
  have nb_ite : ∀ {c a b}, (∀ t : State σ, (evaluateHOLFiniteState t a).1 ≠ some .break) →
      (∀ t : State σ, (evaluateHOLFiniteState t b).1 ≠ some .break) →
      ∀ t : State σ, (evaluateHOLFiniteState t (.ite c a b)).1 ≠ some .break := by
    intro c a b ha hb t; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · split
      · exact hb t
      · exact ha t
    · simp
  have nb_skip : ∀ t : State σ, (evaluateHOLFiniteState t .skip).1 ≠ some .break := fun t => by
    rw [evaluateHOLFiniteState_skip]; simp
  have nb_assign : ∀ {k x e} (t : State σ), (evaluateHOLFiniteState t (.assign k x e)).1 ≠ some .break := by
    intro k x e t; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
    split
    · simp
    · split <;> simp
  have nb_while : ∀ {c b} (t : State σ), (evaluateHOLFiniteState t (.while c b)).1 ≠ some .break := by
    intro c b t
    induction hclk : t.clock using Nat.strong_induction_on generalizing t with
    | h k ih =>
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · split
        · split
          · simp
          · cases hb : evaluateHOLFiniteState (decClockHOLFinite t) b with
            | mk r1 t1 =>
              have hlt : t1.clock < k := by
                have hle := evaluateHOLFiniteState_clock_le (decClockHOLFinite t) b
                rw [hb] at hle; simp [decClockHOLFinite] at hle; omega
              cases r1 with
              | none => exact ih t1.clock hlt t1 rfl
              | some rv =>
                cases rv with
                | «continue» => exact ih t1.clock hlt t1 rfl
                | _ => simp
        · simp
      · simp
  unfold csr_s_1 csr_addr_1 csr_inner_1 csr_has_1 csr_old_root_1 csr_mpt_1 csr_vbuf_1 csr_pass_1 csr_root_1
  exact nb_dc (nb_seq (nb_ite (nb_dec (nb_dec (nb_dc (nb_seq (nb_ite nb_cd nb_skip)
    (nb_dc (nb_dc (nb_dc (nb_dec (nb_seq nb_while (nb_dc (nb_seq nb_cd nb_cd))))))))))) nb_skip) nb_assign)

/-- **`csr_i_1` amortized then converted to `Inv.CostP` at `bI_m6 ≈ 0.00131e24`**! -/
theorem stage_i_m6 {a : Act σ} (ha : ActOK a guestCtx) (haC : a.C = guestC)
    (hCb : a.Cb = guestC) (haH : a.H = guestHooksR (σ := σ)) (hgr : a.sg.grows = true)
    (hcI : capSub insCaps a.caps = true)
    (hcH : capSub (HtabEntries.capsHT tHTh20) a.caps = true)
    (hcC : capSub (HtabEntries.capsHT tHTb20) a.caps = true)
    {B : List (MlS × ValueHOL 64)} {C NR SW AW ND OUT CP : BitVec 64}
    (hnd : (nm "nodedb", .val (.word ND)) ∈ B) (hsw : (nm "sw", .val (.word SW)) ∈ B)
    (hcache : (nm "cache", .val (.word C)) ∈ B) (haw : (nm "aw", .val (.word AW)) ∈ B)
    (hnr : (nm "new_roots", .val (.word NR)) ∈ B) (hout : (nm "out", .val (.word OUT)) ∈ B)
    (hcap : (nm "cap", .val (.word CP)) ∈ B) (hCP : CP.toNat ≤ MemSafe.CsrCost.capMax)
    (hfr : ∀ p ∈ B, ∀ w ∈ nsAll, p.1 ≠ w)
    (hOutB : ∀ (s : State σ) (Γ : Gam) (q : Ptrs), Heap a Γ q s → BufOK a.Cb Γ q OUT.toNat 32)
    (hOutF : ∀ x : BitVec 64, Overlap OUT.toNat 32 x → a.Foot x)
    {Rv : Gam → Ptrs → Mem → ValueHOL 64 → Prop}
    (hRv : ∀ Γ q mm, Rv Γ q mm (.val (.word 0#64))) :
    CH σ (GI a (Trie.LV B) (IB a (fun _ => True) C NR SW AW ND)) csr_i_1
      (GP a (fun _ => False) (fun _ _ _ => True) Rv) bI_m6 := by
  refine ⟨(cstage_i ha haC hCb haH hgr hcI hcH hcC hnd hsw hcache haw hnr hout hfr hOutB hOutF hRv).1, ?_⟩
  let L : LocalsH → Prop := fun m => ∃ I : BitVec 64, Trie.LV ((nm "i", .val (.word I)) :: B) m
  let E : Gam → Ptrs → Mem → Prop := IB a (fun _ => True) C NR SW AW ND
  let J : State σ → Prop := GI a L E
  have hSubA : ∀ w ∈ nm "i" :: nsA, w ∈ nsAll := by decide
  have hItemAH := stage_item_ah ha haC hCb haH hgr hcI hcH hcC (AW := AW) hsw hcache hnd hnr (Rv := Rv)
    (fun p hp w hw => hfr p hp w (hSubA w hw))
  let Iinv : State σ → Prop := fun s => J s ∧ ∃ w : BitVec 64, s.locals.lookup (nm "i") = some (.val (.word w)) ∧ w.toNat ≤ CP.toNat
  let μ : State σ → Nat := fun s => match s.locals.lookup (nm "i") with
    | some (.val (.word w)) => CP.toNat - w.toNat
    | _ => 0
  have hCap63 : MemSafe.CsrCost.capMax < 2 ^ 63 := by decide
  have hNoCont := csr_s_1_noCont (σ := σ)
  have hNoBrk := csr_s_1_noBrk (σ := σ)
  have hStep := csr_s_1_step (σ := σ)
  have hSlt : ∀ a b : BitVec 64, a.toNat < 2 ^ 63 → b.toNat < 2 ^ 63 →
      Flapjack.Compiler.Encoders.Asm.wordCmpHOL .less a b = true → a.toNat < b.toNat := by
    intro a b ha hb h
    have h1 : a.toNat < 9223372036854775808 := by omega
    have h2 : b.toNat < 9223372036854775808 := by omega
    simpa [Flapjack.Compiler.Encoders.Asm.wordCmpHOL, Flapjack.Compiler.Encoders.Asm.holAsmSignedLess, h1, h2] using h
  have hWhileAm : AmortHp σ guestCtx Iinv (.while (.cmp .less (lv (nm "i")) (lv (nm "cap"))) csr_s_1)
      bLoopAmN bLoopAmA := by
    refine amhp_while_exact μ MemSafe.CsrCost.capMax
      (fun s ⟨⟨hL, Γ, q, he, hh, hsc, hE⟩, w, hw, hle⟩ =>
        ⟨⟨hL, Γ, q, he, heap_congr (s := s) ha.hH rfl rfl rfl rfl hh, hsc, hE⟩, w, hw, hle⟩)
      (fun _ => rfl)
      (hItemAH.2.pre fun _ _ h => h.1.1)
      ?_ (fun s _ _ _ => hNoCont s) (fun s _ _ _ => hNoBrk s) ?_ ?_ ?_
    · intro s hs ⟨⟨hJ, w, hw, hle⟩, hc⟩ ht hexit
      rcases hexit with hnone | hcont
      · have ⟨⟨I, hLI⟩, _⟩ := hJ
        have hcap_ev : ev s (lv (nm "cap")) = some (.val (.word CP)) := lv_ev hLI (List.mem_cons_of_mem _ hcap)
        obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hc.choose_spec.1 hc.choose_spec.2
        rw [ev_lw hw] at hx; cases hx; rw [hcap_ev] at hy; cases hy
        have hlt : w.toNat < CP.toNat := hSlt w CP (by omega) (by omega) hxy
        have hJ' := (Frames.hoare_of_hoareG hItemAH.1 s hs hJ ht).1 (by rw [hnone])
        have hw' := hStep s w hw (Or.inl hnone)
        have hwp1 : (w + 1#64).toNat = w.toNat + 1 := by rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega
        exact ⟨hJ', w + 1#64, hw', by omega⟩
      · exact absurd hcont (hNoCont s)
    · intro s _ ⟨_, w, hw, _⟩ _; simp only [μ, hw]; omega
    · intro s _ ⟨⟨⟨I, hLI⟩, _⟩, w, hw, hle⟩ hc
      have hcap_ev : ev s (lv (nm "cap")) = some (.val (.word CP)) := lv_ev hLI (List.mem_cons_of_mem _ hcap)
      obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hc.choose_spec.1 hc.choose_spec.2
      rw [ev_lw hw] at hx; cases hx; rw [hcap_ev] at hy; cases hy
      have hlt : w.toNat < CP.toNat := hSlt w CP (by omega) (by omega) hxy
      simp only [μ, hw]; omega
    · intro k s hs ⟨⟨⟨⟨I, hLI⟩, _⟩, w, hw, hle⟩, hc, hk⟩ _ hexit
      rcases hexit with hnone | hcont
      · have hcap_ev : ev s (lv (nm "cap")) = some (.val (.word CP)) := lv_ev hLI (List.mem_cons_of_mem _ hcap)
        obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hc.choose_spec.1 hc.choose_spec.2
        rw [ev_lw hw] at hx; cases hx; rw [hcap_ev] at hy; cases hy
        have hlt : w.toNat < CP.toNat := hSlt w CP (by omega) (by omega) hxy
        have hw' := hStep s w hw (Or.inl hnone)
        simp only [μ, hw] at hk; simp only [μ, hw']
        rw [BitVec.toNat_add, show (1 : BitVec 64).toNat = 1 from rfl]; omega
      · exact absurd hcont (hNoCont s)
  have hWhileCost : Inv.CostP σ guestCtx Iinv (.while (.cmp .less (lv (nm "i")) (lv (nm "cap"))) csr_s_1)
      (hpPotMaxPure + max bLoopAmN bLoopAmA) :=
    amhp_to_costP_tight hWhileAm fun s h => by
      obtain ⟨_, Γ, q, _, hh, _, _⟩ := h.1
      rw [hpOf_of hh.2.1]; exact (MemSafe.heap_ord hh).1
  have hWhileHoare : HoareG σ guestCtx J (.while (.cmp .less (lv (nm "i")) (lv (nm "cap"))) csr_s_1)
      (GP a L E Rv) :=
    hoareG_while
      (fun s ⟨hL, Γ, q, he, hh, hsc, hE⟩ => ⟨hL, Γ, q, he, heap_congr (s := s) ha.hH rfl rfl rfl rfl hh, hsc, hE⟩)
      (fun s hs ⟨hJ, _⟩ hg => by
        have hQ := hItemAH.1 s hs hJ hg
        exact ⟨hQ.1, fun h => absurd h (hNoCont s), fun h => absurd h (hNoBrk s), fun r' hr' _ _ =>
          ⟨(fun h0 => by rw [hr'] at h0; cases h0), fun r'' hr'' => hQ.2 r'' hr''⟩⟩)
      (fun s _ hJ _ => ⟨fun _ => hJ, fun _ h => by cases h⟩)
  have hSubSt : ∀ w ∈ nm "state_mpt" :: (nm "acap" :: nm "i" :: (Trie.nsB ++ nsC)), w ∈ nsAll := by decide
  have ht0 : CH σ J csr_state_mpt_1 (GP a (fun _ => False) (fun _ _ _ => True) Rv)
      FourthCsrState.stateBound :=
    FourthCsrState.cstage_state_bounded ha haC hCb haH hgr hcI hcC hcap hCP hnd hsw hcache haw hout
      (fun p hp w hw => hfr p hp w (hSubSt w hw))
      hOutB hOutF hRv
  have hseq := Inv.costP_seq hWhileCost
    (fun s hs hp hg hr => (Frames.hoare_of_hoareG hWhileHoare s hs hp.1 hg).1 hr)
    (ht0.2.mono MemSafe.CsrCost.state_le)
  unfold csr_i_1 bI_m6
  refine Inv.costP_dec fun s _ hp v hv _ => ?_
  rw [ev_cw] at hv; cases hv
  obtain ⟨hL, Γ, q, he, hh, hsc, hE⟩ := hp
  have hL0 : Trie.LV ((nm "i", .val (.word 0#64)) :: B)
      (setVarHOLFinite (nm "i") (.val (.word 0#64)) s).locals :=
    Trie.lv_cons (Trie.lv_set hL (fun p hp => hfr p hp (nm "i") (by simp [nsAll])) _) (by simp [setVarHOLFinite, FUPDATE])
  exact hseq.pre (fun t _ heq => by
    subst t
    exact ⟨⟨⟨0#64, hL0⟩, Γ, q, he, heap_congr (s := s) ha.hH rfl rfl rfl rfl hh, hsc, hE⟩,
      0#64, by simp [setVarHOLFinite, FUPDATE], Nat.zero_le _⟩)

end InitECandidate.Solver.M6.CsrAmort

#print axioms InitECandidate.Solver.M6.CsrAmort.stage_i_m6
