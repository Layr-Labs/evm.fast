import InitECandidate.Solver.MemSafe.Frames.CreateFin
import InitECandidate.Solver.MemSafe.HtabEntries.NoExc
import InitECandidate.Solver.Walk.HFind23

/-!
# `create_finish` raises `EvmErr` in at most `6` ticks (`M6/CfNoEvmErr.lean`)

`cfBody` only raises `EvmErr` before `cfTail` (the 0xEF guard, the 65536 size guard, `charge_gas`,
and `charge_state_gas`). `cfTail` calls only `alloc`, `memcpy`, and `set_code`, whose entire
58-function transitive call graph contains zero `raise EvmErr`. Therefore any `EvmErr` exit from
`create_finish` takes at most `1 + 2 + 1 + 0 + 1 + 1 = 6` ticks (never running `set_code`'s `54.55B`!).
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 2000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.M6.CfNoEvmErr
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Frames

variable {σ : Type}

/-! ## 1. Syntactic `noEvmErrB` checker and soundness -/

def noEvmErrB (names : List MlS) : ProgHOL 64 → Bool
  | .skip | .assign _ _ _ | .store _ _ | .storeByte _ _ | .store32 _ _
  | .return _ | .break | .continue | .tick | .annot _ _ | .primitive _ _ _
  | .shMemStore _ _ _ => true
  | .extCall _ _ _ _ (.const c) => c == 0
  | .raise e _ => e != nmEvmErr
  | .seq a b => noEvmErrB names a && noEvmErrB names b
  | .ite _ a b => noEvmErrB names a && noEvmErrB names b
  | .while _ b => noEvmErrB names b
  | .dec _ _ _ b => noEvmErrB names b
  | .decCall _ _ f _ k => names.contains f && noEvmErrB names k
  | .call ret f _ =>
      names.contains f &&
        match ret with
        | some (_, some (_, _, h)) => noEvmErrB names h
        | _ => true
  | .extCall _ _ _ _ _ | .shMemLoad _ _ _ _ => false

def NoEvmErrClosed (names : List MlS) (code : MlS → Option (List (MlS × ShapeHOL) × ProgHOL 64 × ShapeHOL)) : Prop :=
  ∀ f, names.contains f = true → ∀ ps body rs, code f = some (ps, body, rs) → noEvmErrB names body = true

private abbrev QNoEvmErr (r : Option (PanSemResultExact 64)) (_ : State σ) : Prop :=
  ∀ v, r ≠ some (.exception nmEvmErr v)

private theorem noEvmErr_level {names : List MlS}
    (hC : NoEvmErrClosed names guestCtx.code.lookup) (n : Nat)
    (ih : ∀ m < n, ∀ (p : ProgHOL 64) (s : State σ), s.clock ≤ m → InCtx s guestCtx →
      noEvmErrB names p = true → Good (evaluateHOLFiniteState s p).1 →
      ∀ v, (evaluateHOLFiniteState s p).1 ≠ some (.exception nmEvmErr v)) :
    ∀ (p : ProgHOL 64) (s : State σ), s.clock ≤ n → InCtx s guestCtx →
      noEvmErrB names p = true → Good (evaluateHOLFiniteState s p).1 →
      ∀ v, (evaluateHOLFiniteState s p).1 ≠ some (.exception nmEvmErr v)
  | .skip, s, _, hs, _, hg =>
      hoareG_skip (P := fun _ => True) (Q := QNoEvmErr) (fun _ _ _ _ h => by cases h) s hs trivial hg
  | .annot _ _, s, _, hs, _, hg =>
      hoareG_annot (P := fun _ => True) (Q := QNoEvmErr) (fun _ _ _ _ h => by cases h) s hs trivial hg
  | .tick, s, _, hs, _, hg =>
      hoareG_tick (P := fun _ => True) (Q := QNoEvmErr) (fun _ _ _ _ _ h => by cases h) s hs trivial hg
  | .break, s, _, hs, _, hg =>
      hoareG_break (P := fun _ => True) (Q := QNoEvmErr) (fun _ _ _ _ h => by cases h) s hs trivial hg
  | .continue, s, _, hs, _, hg =>
      hoareG_continue (P := fun _ => True) (Q := QNoEvmErr) (fun _ _ _ _ h => by cases h) s hs trivial hg
  | .return _, s, _, hs, _, hg =>
      hoareG_return (P := fun _ => True) (Q := QNoEvmErr) (fun _ _ _ _ _ _ h => by cases h) s hs trivial hg
  | .assign _ _ _, s, _, hs, _, hg =>
      hoareG_assignK (P := fun _ => True) (Q := QNoEvmErr) (fun _ _ _ _ _ _ _ h => by cases h) s hs trivial hg
  | .store _ _, s, _, hs, _, hg =>
      hoareG_store (P := fun _ => True) (Q := QNoEvmErr) (fun _ _ _ _ _ _ _ _ _ _ h => by cases h) s hs trivial hg
  | .store32 _ _, s, _, hs, _, hg =>
      hoareG_store32 (P := fun _ => True) (Q := QNoEvmErr) (fun _ _ _ _ _ _ _ _ _ _ h => by cases h) s hs trivial hg
  | .storeByte _ _, s, _, hs, _, hg =>
      hoareG_storeByte (P := fun _ => True) (Q := QNoEvmErr) (fun _ _ _ _ _ _ _ _ _ _ h => by cases h) s hs trivial hg
  | .primitive _ _ _, s, _, hs, _, hg =>
      hoareG_primitive (P := fun _ => True) (Q := QNoEvmErr) (fun _ _ _ _ _ h => by cases h) s hs trivial hg
  | .shMemStore op ea ev, s, _, hs, _, hg => by
      obtain ⟨-, h⟩ := AllocImpl.hoareG_shMemStore_same (X := guestCtx) (o := op) (a := ea)
        (v := ev) (s0 := s) s hs ⟨rfl, rfl, rfl⟩ hg
      intro v; rcases h with h | ⟨_, h⟩ <;> rw [h] <;> simp
  | .extCall f a b c e, s, _, hs, hok, hg => by
      cases e with
      | const z =>
        have hz : z = 0 := by simpa [noEvmErrB] using hok
        subst hz
        have H := AllocImpl.hoareG_extCall_same (X := guestCtx) (f := f) (a := a) (b := b) (c := c)
          (s0 := s) s hs ⟨rfl, rfl, rfl⟩ hg
        intro v; change (evaluateHOLFiniteState s (ProgHOL.extCall f a b c (cw 0))).1 ≠ _
        rcases H with ⟨h1, -⟩ | ⟨⟨_, h1⟩, -⟩ <;> rw [h1] <;> simp
      | _ => simp [noEvmErrB] at hok
  | .shMemLoad _ _ _ _, _, _, _, hok, _ => by simp [noEvmErrB] at hok
  | .raise e _, s, _, hs, hok, hg => by
      have hne : e ≠ nmEvmErr := by simpa [noEvmErrB] using hok
      exact hoareG_raise (P := fun _ => True) (Q := QNoEvmErr) (fun _ _ _ _ _ _ h => by
        simp only [Option.some.injEq, PanSemResultExact.exception.injEq] at h
        exact hne h.1) s hs trivial hg
  | .seq a b, s, hclk, hs, hok, hg => by
      simp only [noEvmErrB, Bool.and_eq_true] at hok
      intro v; revert hg
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      cases h1 : evaluateHOLFiniteState s a with
      | mk r1 t1 =>
        dsimp only
        cases r1 with
        | none =>
          intro hg2
          have hclk1 : t1.clock ≤ n :=
            le_trans (by have := evaluateHOLFiniteState_clock_le s a; rw [h1] at this; exact this) hclk
          have hs1 : InCtx t1 guestCtx := by have := inCtx_eval hs a; rwa [h1] at this
          exact noEvmErr_level hC n ih b t1 hclk1 hs1 hok.2 hg2 v
        | some rv =>
          intro hg1
          have hne := noEvmErr_level hC n ih a s hclk hs hok.1 (by rw [h1]; exact hg1) v
          rw [h1] at hne; exact hne
  | .ite _ a b, s, hclk, hs, hok, hg => by
      simp only [noEvmErrB, Bool.and_eq_true] at hok
      intro v; revert hg
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · split
        · intro hg; exact noEvmErr_level hC n ih b s hclk hs hok.2 hg v
        · intro hg; exact noEvmErr_level hC n ih a s hclk hs hok.1 hg v
      · intro hg; simp [Good] at hg
  | .dec x _ _ b, s, hclk, hs, hok, hg => by
      simp only [noEvmErrB] at hok
      intro v; revert hg
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · intro hg; simp [Good] at hg
      · rename_i val _
        split
        · intro hg
          exact noEvmErr_level hC n ih b (setVarHOLFinite x val s) hclk hs hok hg v
        · intro hg; simp [Good] at hg
  | .while c b, s, hclk, hs, hok, hg => by
      simp only [noEvmErrB] at hok
      intro v; revert hg
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split
      · split
        · split
          · intro hg; exact absurd rfl hg.1
          · rename_i hclk0
            have hdec_lt : (decClockHOLFinite s).clock < n := by simp [decClockHOLFinite]; omega
            cases h1 : evaluateHOLFiniteState (decClockHOLFinite s) b with
            | mk r1 t1 =>
              dsimp only
              cases r1 with
              | none =>
                intro hg2
                have ht1_lt : t1.clock < n := by
                  have := evaluateHOLFiniteState_clock_le (decClockHOLFinite s) b; rw [h1] at this; dsimp only at this; omega
                have hs1 : InCtx t1 guestCtx := by have := inCtx_eval (s := decClockHOLFinite s) hs b; rwa [h1] at this
                exact ih t1.clock ht1_lt (.while c b) t1 le_rfl hs1 hok hg2 v
              | some rv =>
                cases rv with
                | «continue» =>
                  intro hg2
                  have ht1_lt : t1.clock < n := by
                    have := evaluateHOLFiniteState_clock_le (decClockHOLFinite s) b; rw [h1] at this; dsimp only at this; omega
                  have hs1 : InCtx t1 guestCtx := by have := inCtx_eval (s := decClockHOLFinite s) hs b; rwa [h1] at this
                  exact ih t1.clock ht1_lt (.while c b) t1 le_rfl hs1 hok hg2 v
                | «break» => intro _; simp
                | _ =>
                  intro hg1
                  have hne1 := ih (decClockHOLFinite s).clock hdec_lt b (decClockHOLFinite s) le_rfl hs hok (by rw [h1]; exact hg1) v
                  rw [h1] at hne1; exact hne1
        · intro _; simp
      · intro hg; simp [Good] at hg
  | .decCall rn _ f _ k, s, hclk, hs, hok, hg => by
      simp only [noEvmErrB, Bool.and_eq_true] at hok
      intro v; revert hg
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split; · intro hg; simp [Good] at hg
      rw [hs.1]
      split; · intro hg; simp [Good] at hg
      rename_i vs hvs body callee rs hl
      split; · intro hg; exact absurd rfl hg.1
      rename_i hclk0
      have hce_lt : (callEntryStateHOLFinite s callee).clock < n := by simp [callEntryStateHOLFinite]; omega
      obtain ⟨ps, hps⟩ := lookupCode_some hl
      have hbody := hC f hok.1 ps body rs hps
      cases h1 : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
      | mk r1 t1 =>
        dsimp only
        cases r1 with
        | none => intro hg; simp [Good] at hg
        | some rv =>
          cases rv with
          | returned val =>
            dsimp only
            split
            · intro hgk
              have ht1_le : t1.clock ≤ n := by
                have := evaluateHOLFiniteState_clock_le (callEntryStateHOLFinite s callee) body
                rw [h1] at this; dsimp only at this; omega
              have hs1 : InCtx t1 guestCtx := by
                have := inCtx_eval (s := callEntryStateHOLFinite s callee) hs body; rwa [h1] at this
              exact noEvmErr_level hC n ih k (setVarHOLFinite rn val { t1 with locals := s.locals }) ht1_le hs1 hok.2 hgk v
            · intro hg; simp [Good] at hg
          | exception eid ev =>
            intro hg1
            have hne1 := ih (callEntryStateHOLFinite s callee).clock hce_lt body (callEntryStateHOLFinite s callee)
              le_rfl hs hbody (by rw [h1]; exact hg1) v
            rw [h1] at hne1; exact hne1
          | finalFfi _ | timeOut | error | «break» | «continue» => intro _; simp
  | .call ret f _, s, hclk, hs, hok, hg => by
      have hfn : names.contains f = true := by
        cases ret with
        | none => simpa [noEvmErrB] using hok
        | some rp =>
          rcases rp with ⟨dst, hd⟩
          cases hd with
          | none => simpa [noEvmErrB] using hok
          | some hnd =>
            rcases hnd with ⟨eh, evar, hprog⟩
            simp only [noEvmErrB, Bool.and_eq_true] at hok
            exact hok.1
      intro v; revert hg
      rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split; · intro hg; simp [Good] at hg
      rw [hs.1]
      split; · intro hg; simp [Good] at hg
      rename_i vs hvs body callee rs hl
      split; · intro hg; exact absurd rfl hg.1
      rename_i hclk0
      have hce_lt : (callEntryStateHOLFinite s callee).clock < n := by simp [callEntryStateHOLFinite]; omega
      obtain ⟨ps, hps⟩ := lookupCode_some hl
      have hbody := hC f hfn ps body rs hps
      cases h1 : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
      | mk r1 t1 =>
        cases r1 with
        | none => intro hg; simp [Good] at hg
        | some rv =>
          cases rv with
          | returned val =>
            dsimp only
            cases ret with
            | none =>
              split <;> intro _ <;> simp
            | some rp =>
              rcases rp with ⟨dst, hd⟩
              split
              · cases dst with
                | none => intro _; simp
                | some d =>
                  rcases d with ⟨vk, vn⟩
                  cases vk <;> dsimp only <;> (repeat split) <;> intro _ <;> simp
              · intro hg; simp [Good] at hg
          | exception eid ev =>
            dsimp only
            have hne1 := ih (callEntryStateHOLFinite s callee).clock hce_lt body (callEntryStateHOLFinite s callee)
              le_rfl hs hbody (by rw [h1]; simp [Good]) v
            rw [h1] at hne1
            cases ret with
            | none => intro _; exact hne1
            | some rp =>
              rcases rp with ⟨dst, hd⟩
              cases hd with
              | none => intro _; exact hne1
              | some hnd =>
                rcases hnd with ⟨eh, evar, hprog⟩
                simp only [noEvmErrB, Bool.and_eq_true] at hok
                dsimp only
                split
                · split
                  · split
                    · intro hgh
                      have ht1_lt : t1.clock < n := by
                        have := evaluateHOLFiniteState_clock_le (callEntryStateHOLFinite s callee) body
                        rw [h1] at this; dsimp only at this; omega
                      have hs1 : InCtx t1 guestCtx := by
                        have := inCtx_eval (s := callEntryStateHOLFinite s callee) hs body; rwa [h1] at this
                      exact ih t1.clock ht1_lt hprog (setVarHOLFinite evar ev { t1 with locals := s.locals })
                        le_rfl hs1 hok.2 hgh v
                    · intro hg; simp [Good] at hg
                  · intro hg; simp [Good] at hg
                · intro _; exact hne1
          | finalFfi _ | timeOut | error | «break» | «continue» => intro _; simp

private theorem noEvmErr_sound {names : List MlS}
    (hC : NoEvmErrClosed names guestCtx.code.lookup) :
    ∀ (n : Nat) (p : ProgHOL 64) (s : State σ), s.clock ≤ n → InCtx s guestCtx →
      noEvmErrB names p = true → Good (evaluateHOLFiniteState s p).1 →
      ∀ v, (evaluateHOLFiniteState s p).1 ≠ some (.exception nmEvmErr v) := by
  intro n
  induction n using Nat.strongRecOn with
  | ind n ih => exact noEvmErr_level hC n ih

/-! ## 2. 58-function `set_code` DAG closure (`noEvmErr_cfTail`) -/

def setCodeEntries : EntryList := [
  fnEntry Guest.Software.guestFn_trap_with,
  fnEntry Guest.Software.guestFn_alloc,
  fnEntry Guest.Software.guestFn_memcpy,
  fnEntry Guest.Software.guestFn_acct_copy,
  fnEntry Guest.Software.guestFn_acct_new,
  fnEntry Guest.Software.guestFn_acct_empty,
  fnEntry Guest.Software.guestFn_htab_find_leaf,
  fnEntry Guest.Software.guestFn_memeq,
  fnEntry Guest.Software.guestFn_htab_get,
  fnEntry Guest.Software.guestFn_htab_first_diff,
  fnEntry Guest.Software.guestFn_htab_grow,
  fnEntry Guest.Software.guestFn_htab_new_node,
  fnEntry Guest.Software.guestFn_htab_new_internal,
  fnEntry Guest.Software.guestFn_htab_new_leaf,
  fnEntry Guest.Software.guestFn_htab_set,
  fnEntry Guest.Software.guestFn_record_pre_state_read,
  fnEntry Guest.Software.guestFn_memzero,
  fnEntry Guest.Software.guestFn_mpt_fail,
  fnEntry Guest.Software.guestFn_rlp_fail,
  fnEntry Guest.Software.guestFn_rlp_read_length,
  fnEntry Guest.Software.guestFn_rlp_item_header,
  fnEntry Guest.Software.guestFn_scratch_alloc,
  fnEntry Guest.Software.guestFn_scratch_mark,
  fnEntry Guest.Software.guestFn_scratch_release,
  fnEntry Guest.Software.guestFn__rlp_validate_items_body,
  fnEntry Guest.Software.guestFn_rlp_validate_items,
  fnEntry Guest.Software.guestFn_rlp_item_total,
  fnEntry Guest.Software.guestFn_rlp_list_count,
  fnEntry Guest.Software.guestFn_rlp_item,
  fnEntry Guest.Software.guestFn_rlp_decode_fully,
  fnEntry Guest.Software.guestFn_rlp_item_total_unchecked,
  fnEntry Guest.Software.guestFn_rlp_list_to_slices,
  fnEntry Guest.Software.guestFn_decode_account_from_leaf,
  fnEntry Guest.Software.guestFn_heap_mark,
  fnEntry Guest.Software.guestFn_heap_release,
  fnEntry Guest.Software.guestFn_keccak_f1600,
  fnEntry Guest.Software.guestFn_keccak_absorb_block,
  fnEntry Guest.Software.guestFn_keccak256,
  fnEntry Guest.Software.guestFn_key_to_nibbles,
  fnEntry Guest.Software.guestFn_trie_walk,
  fnEntry Guest.Software.guestFn_trie_lookup,
  fnEntry Guest.Software.guestFn_ws_account_leaf,
  fnEntry Guest.Software.guestFn_ws_get_account_optional,
  fnEntry Guest.Software.guestFn_get_pre_state_account_optional,
  fnEntry Guest.Software.guestFn_get_account_optional,
  fnEntry Guest.Software.guestFn_get_account,
  fnEntry Guest.Software.guestFn_jset,
  fnEntry Guest.Software.guestFn_u256_is_zero,
  fnEntry Guest.Software.guestFn_acct_is_empty,
  fnEntry Guest.Software.guestFn_htab_item,
  fnEntry Guest.Software.guestFn_htab_del,
  fnEntry Guest.Software.guestFn_jdel,
  fnEntry Guest.Software.guestFn_sk_make,
  fnEntry Guest.Software.guestFn_destroy_storage,
  fnEntry Guest.Software.guestFn_set_account,
  fnEntry Guest.Software.guestFn_destroy_account,
  fnEntry Guest.Software.guestFn_modify_state_commit,
  fnEntry Guest.Software.guestFn_set_code
]

def setCodeNames : List MlS := setCodeEntries.map Prod.fst

private theorem setCodeEntries_valid : ∀ e ∈ setCodeEntries, guestCode e.1 = some e.2 := by
  intro e he
  simp only [setCodeEntries, List.mem_cons, List.not_mem_nil, or_false] at he
  rcases he with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 3) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 7) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 16) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 363) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 361) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 362) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 131) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 18) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 132) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 130) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 137) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 134) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 136) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 135) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 138) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 364) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 17) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 246) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 105) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 106) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 109) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 13) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 14) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 15) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 110) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 111) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 112) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 113) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 107) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 108) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 114) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 115) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 293) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 8) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 9) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 101) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 102) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 103) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 248) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 266) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 267) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 365) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 366) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 372) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 374) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 375) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 356) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 42) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 384) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 143) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 139) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 357) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 360) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 389) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 387) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 390) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 391) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 399) (by decide)) ⟨_, rfl⟩

private theorem setCode_all_noEvmErr :
    setCodeEntries.all (fun e => noEvmErrB setCodeNames e.2.2.1) = true := by
  decide_cbv

private theorem setCode_closed : NoEvmErrClosed setCodeNames guestCtx.code.lookup := by
  intro f hf ps body rs hcode
  rw [guestCtx_code] at hcode
  obtain ⟨e, he, he1⟩ := List.mem_map.mp (List.contains_iff_mem.mp hf)
  rw [← he1] at hcode
  have hgv := setCodeEntries_valid e he
  rw [hcode] at hgv
  simp only [Option.some.injEq] at hgv
  have hok := List.all_eq_true.mp setCode_all_noEvmErr e he
  rw [← hgv] at hok
  exact hok

private theorem cfTail_noEvmErrB : noEvmErrB setCodeNames cfTail = true := by
  decide_cbv

theorem noEvmErr_cfTail (s : State σ) (hs : InCtx s guestCtx)
    (hg : Good (evaluateHOLFiniteState s cfTail).1) (v : ValueHOL 64) :
    (evaluateHOLFiniteState s cfTail).1 ≠ some (.exception nmEvmErr v) :=
  noEvmErr_sound setCode_closed s.clock cfTail s le_rfl hs cfTail_noEvmErrB hg v

/-! ## 3. `create_finish` on `EvmErr` costs at most `6` ticks -/

/-- Any execution of `create_finish` that exits with `exception nmEvmErr _` never runs `cfTail`
(it fails in one of the guards or gas charges), so it takes at most `6` ticks! -/
theorem cf_evmErr_cost :
    ∀ vs body callee rs, lookupCodeHOLFinite guestCtx.code.lookup (nm "create_finish") vs = some (body, callee, rs) →
    ∀ (s : State σ), InCtx s guestCtx → s.locals = callee →
      Good (evaluateHOLFiniteState s body).1 →
      ∀ v, (evaluateHOLFiniteState s body).1 = some (.exception nmEvmErr v) →
        s.clock ≤ (evaluateHOLFiniteState s body).2.clock + 6 := by
  have cwo : CalleeCost σ guestCtx (nm "words_of") 2 := InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
  have ccg : CalleeCost σ guestCtx (nm "charge_gas") 0 := InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
  have ccs : CalleeCost σ guestCtx (nm "charge_state_gas") 1 := InitECandidate.Solver.Walk.hFind23_cost (by decide_cbv)
  intro vs body callee rs hl s hs _ hg v hexc
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, -, rfl, -, -, -, -⟩ := lookupCode_two code_cf (by decide) hl
  have seqE : ∀ {a b : ProgHOL 64} {Ba Bb : Nat} (u : State σ), InCtx u guestCtx →
      Cost σ guestCtx a Ba →
      (∀ t : State σ, InCtx t guestCtx → Good (evaluateHOLFiniteState t b).1 →
        (evaluateHOLFiniteState t b).1 = some (.exception nmEvmErr v) →
        t.clock ≤ (evaluateHOLFiniteState t b).2.clock + Bb) →
      Good (evaluateHOLFiniteState u (.seq a b)).1 →
      (evaluateHOLFiniteState u (.seq a b)).1 = some (.exception nmEvmErr v) →
      u.clock ≤ (evaluateHOLFiniteState u (.seq a b)).2.clock + (Ba + Bb) := by
    intro a b Ba Bb u hu ha hb hgu heu
    revert hgu heu
    rw [evaluateHOLFiniteState_eq_evaluate_def u (.seq a b)]
    dsimp only
    cases h1 : evaluateHOLFiniteState u a with
    | mk r1 t1 =>
      dsimp only
      cases r1 with
      | none =>
        dsimp only
        intro hgu heu
        have hc1 := ha u hu (by rw [h1]; simp [Good])
        rw [h1] at hc1; dsimp only at hc1
        have ht1 : InCtx t1 guestCtx := by have := inCtx_eval hu a; rwa [h1] at this
        have hc2 := hb t1 ht1 hgu heu
        omega
      | some rv =>
        dsimp only
        intro hgu _
        have hc1 := ha u hu (by rw [h1]; exact hgu)
        rw [h1] at hc1; dsimp only at hc1
        omega
  have hTailE : ∀ (u : State σ), InCtx u guestCtx → Good (evaluateHOLFiniteState u cfTail).1 →
      (evaluateHOLFiniteState u cfTail).1 = some (.exception nmEvmErr v) →
      u.clock ≤ (evaluateHOLFiniteState u cfTail).2.clock + 0 :=
    fun u hu hgu h => absurd h (noEvmErr_cfTail u hu hgu v)
  have hGasE : ∀ (u : State σ), InCtx u guestCtx → Good (evaluateHOLFiniteState u cfGas).1 →
      (evaluateHOLFiniteState u cfGas).1 = some (.exception nmEvmErr v) →
      u.clock ≤ (evaluateHOLFiniteState u cfGas).2.clock + 6 := by
    intro u hu hgu heu
    revert hgu heu
    unfold cfGas
    rw [evaluateHOLFiniteState_eq_evaluate_def u (.decCall _ _ _ _ _)]
    dsimp only
    split
    · intro _ h; simp at h
    · rename_i vs' hvs'
      rw [hu.1]
      split
      · intro _ h; simp at h
      · rename_i b1 cal1 rs1 hl1
        split
        · intro _ h; simp at h
        · rename_i hclk1
          have hce_clk : (callEntryStateHOLFinite u cal1).clock + 1 = u.clock := by
            simp [callEntryStateHOLFinite]; omega
          cases h1 : evaluateHOLFiniteState (callEntryStateHOLFinite u cal1) b1 with
          | mk r1 t1 =>
            dsimp only
            cases r1 with
            | none => intro _ h; simp at h
            | some rv =>
              cases rv with
              | returned val =>
                dsimp only
                split
                · intro hgu heu
                  have hc1 := cwo vs' b1 cal1 rs1 hl1 (callEntryStateHOLFinite u cal1) hu (by rw [h1]; simp [Good])
                  rw [h1] at hc1; dsimp only at hc1
                  have ht1 : InCtx t1 guestCtx := by
                    have := inCtx_eval (s := callEntryStateHOLFinite u cal1) hu b1; rwa [h1] at this
                  set u1 := setVarHOLFinite (nm "w") val { t1 with locals := u.locals }
                  let pRest : ProgHOL 64 :=
                    .seq (callD (nm "charge_gas") [.panop .mul [cw 6, lv (nm "w")]])
                      (.seq (callD (nm "charge_state_gas") [.panop .mul [lv (nm "n"), cw 1530]]) cfTail)
                  have hseq2 := seqE u1 ht1
                    (cost_call (Bh := 0) ccg (fun _ _ _ _ h => by cases h))
                    (fun t2 ht2 hgt2 het2 =>
                      seqE t2 ht2 (cost_call (Bh := 0) ccs (fun _ _ _ _ h => by cases h)) hTailE hgt2 het2)
                    hgu heu
                  have hu1_clk : u1.clock = t1.clock := rfl
                  change u.clock ≤ (evaluateHOLFiniteState u1 pRest).2.clock + 6
                  change u1.clock ≤ (evaluateHOLFiniteState u1 pRest).2.clock + ((1 + 0 + 0) + ((1 + 1 + 0) + 0)) at hseq2
                  omega
                · intro _ h; simp at h
              | exception _ _ =>
                dsimp only
                intro hgu _
                have hc1 := cwo vs' b1 cal1 rs1 hl1 (callEntryStateHOLFinite u cal1) hu (by rw [h1]; exact hgu)
                rw [h1] at hc1; dsimp only at hc1
                have hclk_el : t1.emptyLocalsHOLFinite.clock = t1.clock := rfl
                omega
              | finalFfi _ | timeOut | error | «break» | «continue» => intro _ h; simp at h
  have hGuardsE : ∀ (u : State σ), InCtx u guestCtx →
      Good (evaluateHOLFiniteState u (.seq (.ite (.cmp .lower (cw 0) (lv (nm "n")))
          (.ite (.cmp .equal (.loadByte (lv (nm "code"))) (cw 239)) (.raise nmEvmErr (cw 11)) .skip) .skip)
        (.seq (.ite (.cmp .lower (cw 65536) (lv (nm "n"))) (.raise nmEvmErr (cw 4)) .skip) cfGas))).1 →
      (evaluateHOLFiniteState u (.seq (.ite (.cmp .lower (cw 0) (lv (nm "n")))
          (.ite (.cmp .equal (.loadByte (lv (nm "code"))) (cw 239)) (.raise nmEvmErr (cw 11)) .skip) .skip)
        (.seq (.ite (.cmp .lower (cw 65536) (lv (nm "n"))) (.raise nmEvmErr (cw 4)) .skip) cfGas))).1 =
        some (.exception nmEvmErr v) →
      u.clock ≤ (evaluateHOLFiniteState u (.seq (.ite (.cmp .lower (cw 0) (lv (nm "n")))
          (.ite (.cmp .equal (.loadByte (lv (nm "code"))) (cw 239)) (.raise nmEvmErr (cw 11)) .skip) .skip)
        (.seq (.ite (.cmp .lower (cw 65536) (lv (nm "n"))) (.raise nmEvmErr (cw 4)) .skip) cfGas))).2.clock + 6 := by
    intro u hu hgu heu
    have h1 := seqE u hu
      ((cost_ite (cost_ite (cost_raise _ _) cost_skip) cost_skip).mono (by omega : max (max 0 0) 0 ≤ 0))
      (fun t1 ht1 hgt1 het1 =>
        seqE t1 ht1 ((cost_ite (cost_raise _ _) cost_skip).mono (by omega : max (max 0 0) 0 ≤ 0)) hGasE hgt1 het1)
      hgu heu
    omega
  revert hg hexc
  unfold cfBody
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.dec _ _ _ _)]
  dsimp only
  split
  · intro _ h; simp at h
  · split
    · rename_i v1 _ _
      set s1 := setVarHOLFinite (nm "code") v1 s
      rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.dec _ _ _ _)]
      dsimp only
      split
      · intro _ h; simp at h
      · split
        · rename_i v2 _ _
          intro hg hexc
          exact hGuardsE (setVarHOLFinite (nm "n") v2 s1) hs hg hexc
        · intro _ h; simp at h
    · intro _ h; simp at h

end InitECandidate.Solver.M6.CfNoEvmErr
