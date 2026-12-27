import InitECandidate.Solver.Band2.DeleteNode
import InitECandidate.Solver.Band2.HpAmort
import InitECandidate.Solver.Copy.Memeq
import InitECandidate.Solver.Copy.MemeqTiny

/-!
# Fast `_mpt_delete_node` bound under `klen ≤ 64` (`DeleteNodeFast`)

Sharpens `_mpt_delete_node` from `4.38 × 10^{17}` to `6.08 × 10^{15}` (**`72×` drop**, dropping
`Plug.bCsrL` from `29.71 × 10^{30}` to `0.41 × 10^{30}`):

1. **`cpl_cost64`**: `common_prefix_length(a, al, b, bl)` with `bl ≤ 64` runs at most `65` loop
   iterations (`cost ≤ 66`, down **`520 million×`** from `34,359,738,378`).
2. **`delDesc_hoare40`**: every iteration of `delDescBody` that sets `go ≠ 0` succeeds at
   `scratch_alloc(40)`, so `arenaV` drops by **`≥ 40`** bytes (`descMu40 = arenaV / 40 ≤ 314,572`,
   **`40×` fewer iterations** than `12,582,913`).
3. **`costP_while_goZero`**: any branch that invokes `memeq` (`delLeaf`) or `_collapse_branch`
   (`delBrEnd`) leaves `go = 0`, terminating the descent loop immediately (`0` more ticks). Every
   continuing iteration (`go ≠ 0`) costs at most `B_cont = 72` ticks (`delExt` or `delBranch` push).
   Total descent cost drops **`22 million×`** from `4.32 × 10^{17}` to `19.35 × 10^9`!
4. **Scaled unwind measure `/ 40` + `max` body**: `delUnwind` costs `314,574 * 19.33e9 = 6.08 × 10^{15}`.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Band2.DeleteNodeFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe (rd ptrsOf Ptrs heapEnd heapBase scratchEnd State)
open InitECandidate.Solver.Spec.Mpt

variable {σ : Type} {X : Ctx 64}

/-! ## 1. `common_prefix_length` when `bl ≤ 64` (`cost ≤ 66`) -/

def CplPre64 (vs : List (ValueHOL 64)) (_ : State σ) : Prop :=
  ∃ bl : BitVec 64, vs[3]? = some (.val (.word bl)) ∧ bl.toNat ≤ 64

private def cplJ (m : BitVec 64) (s : State σ) : Prop :=
  s.locals.lookup (nm "n") = some (.val (.word m)) ∧
  ∃ I : BitVec 64, s.locals.lookup (nm "i") = some (.val (.word I)) ∧ I.toNat ≤ m.toNat

private def cplMu (m : BitVec 64) (s : State σ) : Nat :=
  match s.locals.lookup (nm "i") with
  | some (.val (.word I)) => m.toNat - I.toNat
  | _ => 0

theorem cpl_cost64 : Inv.CalleeCostP σ guestCtx (nm "common_prefix_length") CplPre64 66 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, Cc, D, rfl, -, -, -, hD⟩ := lookupCode_four code_common_prefix_length
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hl
  have hMin0 : CalleeCost σ guestCtx (nm "min") 0 :=
    calleeCost_of_tbl InitECandidate.Solver.Walk.HChunk.hd22_sound.1 (by decide_cbv)
  have hLoopBody : Cost σ guestCtx cplLoopBody 0 :=
    (cost_seq (cost_ite (cost_return _) cost_skip) (cost_assign _ _ _)).mono (by simp)
  have hStep : Steps σ (nm "i") (· + BitVec.ofNat 64 1) cplLoopBody :=
    InitECandidate.Solver.CopyS.stepsKB_sound _ _ _ (by decide)
  have hKeepN : Keeps σ (nm "n") cplLoopBody := keepsB_sound (nm "n") cplLoopBody (by decide)
  intro s hs ⟨hloc, bl, hbl, hbl64⟩ hg
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hbl
  subst hbl
  have hD' : s.locals.lookup (nm "bl") = some (.val (.word bl)) := by rw [hloc]; exact hD
  have hP : Inv.CostP σ guestCtx (fun t => t.locals.lookup (nm "bl") = some (.val (.word bl))) cplBody 66 := by
    unfold cplBody
    refine Inv.CostP.mono (Band.costP_decCall (Pre := fun _ _ => True) (Bk := (64 + 1) * (0 + 1) + 0)
      (Inv.calleeCostP_of_calleeCost hMin0) (fun _ _ _ _ _ _ => trivial)
      (funSpec_of_funRet (funRet_min guestCtx_code)) ?_) (by omega)
    intro t _ ht vs0 hvs0 _ v st hRet _ _
    obtain ⟨_, r1, rfl, -, hr1⟩ := evs_cons_inv hvs0
    obtain ⟨vbl, r2, rfl, hvbl, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    rw [ev_lw ht] at hvbl; cases hvbl
    obtain ⟨a, b, m, hvsEq, rfl, -, hmb⟩ := hRet v rfl
    simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvsEq
    obtain ⟨-, rfl⟩ := hvsEq
    have hm64 : m.toNat ≤ 64 := by omega
    refine Inv.costP_dec fun u _ hu vi hvi _ => ?_
    subst hu
    rw [ev_cw] at hvi; cases hvi
    refine Inv.costP_seq (R := fun _ => True) ?_ (fun _ _ _ _ _ => trivial)
      (Inv.costP_of_cost (cost_return _))
    refine Inv.CostP.pre (Inv.costP_while
      (I := fun t => t.locals.lookup (nm "n") = some (.val (.word m)) ∧
        ∃ I : BitVec 64, t.locals.lookup (nm "i") = some (.val (.word I)) ∧ I.toNat ≤ m.toNat)
      (cplMu m) 64 (fun _ h => h) (fun _ => rfl)
      (Inv.costP_of_cost hLoopBody) ?_ ?_ ?_) ?_
    · intro x _ ⟨⟨hnx, I, hix, hIle⟩, w, hw, hw0⟩ _ hexit
      obtain ⟨x1, y1, hx1, hy1, hxy⟩ := cmp_true hw hw0
      rw [ev_lv, hix] at hx1; cases hx1
      rw [ev_lv, hnx] at hy1; cases hy1
      have hlt := InitECandidate.Solver.Spec.lower_true hxy
      have hi1 := hStep x I hix (by rcases hexit with h | h <;> simp [h])
      have hn1 := hKeepN x (by rcases hexit with h | h <;> simp [LoopExit, h])
      refine ⟨hn1.trans hnx, I + BitVec.ofNat 64 1, hi1, ?_⟩
      rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega
    · intro x _ ⟨_, I, hix, _⟩ _
      simp only [cplMu, hix]; omega
    · intro k x _ ⟨⟨hnx, I, hix, hIle⟩, ⟨w, hw, hw0⟩, hk⟩ _ hexit
      obtain ⟨x1, y1, hx1, hy1, hxy⟩ := cmp_true hw hw0
      rw [ev_lv, hix] at hx1; cases hx1
      rw [ev_lv, hnx] at hy1; cases hy1
      have hlt := InitECandidate.Solver.Spec.lower_true hxy
      have hi1 := hStep x I hix (by rcases hexit with h | h <;> simp [h])
      simp only [cplMu, hix] at hk
      simp only [cplMu, hi1]
      rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega
    · rintro x _ rfl
      refine ⟨by rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _,
        BitVec.ofNat 64 0, lk_set_self _ _ _, by simp⟩
  exact hP s hs hD' hg

/-! ## 2. `delDescBody`: `arenaV` drops by `≥ 40` whenever `go ≠ 0` -/

private def Strict40 (P0 F0 : Nat) (t : State σ) : Prop :=
  ow (t.globals.lookup fpN) = F0 ∧
  (F0 ≤ P0 → arenaV (ow (t.globals.lookup spN)) F0 + 40 ≤ arenaV P0 F0) ∧
  arenaV (ow (t.globals.lookup spN)) F0 < arenaV P0 F0

private def DPost40 (P0 F0 : Nat) (t : State σ) : Prop := GoZ t ∨ Strict40 P0 F0 t

private theorem dpost40_restore {P0 F0 : Nat} {t : State σ} {y : MlS} (hy : y ≠ go_)
    (old : Option (ValueHOL 64)) (h : DPost40 P0 F0 t) :
    DPost40 P0 F0 { t with locals := t.locals.resVarEq (y, old) } := by
  rcases h with h | h
  · left
    show (t.locals.resVarEq (y, old)).lookup go_ = _
    rw [lookup_resVarEq_ne _ _ hy]; exact h
  · exact Or.inr h

private theorem kp40_restore {P0 F0 : Nat} {r : Option (PanSemResultExact 64)}
    {t : State σ} {y : MlS} (hy : y ≠ go_) (old : Option (ValueHOL 64))
    (h : KP (DPost40 P0 F0) r t) :
    KP (DPost40 P0 F0) r { t with locals := t.locals.resVarEq (y, old) } :=
  h.mono (dpost40_restore hy old)

private theorem hoare_goZ40 {p : ProgHOL 64} (hp : kpB [go_] [] [] p = true) {P0 F0 : Nat}
    {P : State σ → Prop} (hP : ∀ s, P s → GoZ s) :
    Hoare σ X P p (KP (DPost40 P0 F0)) := by
  refine hoare_conseq (hoare_kp (gs := []) (L := L0) (G := fun _ => none) nil_closed p hp)
    (fun s _ h => ⟨fun x hx => by simp at hx; subst hx; exact hP s h, fun g hg => by cases hg⟩)
    (fun _ _ _ _ h => h.mono fun hk => Or.inl (goZ_of_keeps hk))

private theorem hoare_alloc_push40 (hC : X.code.lookup = guestCode) {fr : MlS} (hfr : fr ≠ go_)
    {push : ProgHOL 64} (hpush : kpB [] arenaGs arenaNames push = true)
    {G : MlS → Option (ValueHOL 64)} {P : State σ → Prop}
    (hP : ∀ s, P s → ∀ g ∈ arenaGs, s.globals.lookup g = G g) :
    Hoare σ X P (.decCall fr .one (nm "scratch_alloc") [cw 40] push)
      (KP (DPost40 (ow (G spN)) (ow (G fpN)))) := by
  refine hoare_decCallS (funSpec_scratch_alloc hC) fun s _ hs vs hvs callee v st hR _ _ => ?_
  obtain ⟨N, P', F', Q, hN, hP', hF', rfl, hsp', hfp', -, h1, h2, h3⟩ := hR _ rfl
  have hvs' : vs = [.val (.word (BitVec.ofNat 64 40))] := by
    rw [evs_cons (ev_cw _ 40) evs_nil] at hvs; exact (Option.some.inj hvs).symm
  rw [hvs'] at hN
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hN
  subst hN
  have hG := hP s hs
  have hGsp : G spN = some (.val (.word P')) := by rw [← hG spN (by simp [arenaGs])]; exact hP'
  have hGfp : G fpN = some (.val (.word F')) := by rw [← hG fpN (by simp [arenaGs])]; exact hF'
  have hdrop : (F'.toNat ≤ P'.toNat → arenaV Q.toNat F'.toNat + 40 ≤ arenaV P'.toNat F'.toNat) ∧
      arenaV Q.toNat F'.toNat < arenaV P'.toNat F'.toNat := by
    have hQ := Q.isLt
    have hP'lt := P'.isLt
    unfold arenaV
    rw [BitVec.toNat_sub] at h1 h2
    simp only [BitVec.toNat_ofNat] at h1 h2
    by_cases hle : F'.toNat ≤ P'.toNat
    · rw [if_pos hle, if_pos h3]
      rw [show (2 ^ 64 - F'.toNat + P'.toNat) % 2 ^ 64 = P'.toNat - F'.toNat by omega] at h1
      rw [show (2 ^ 64 - 40 % 2 ^ 64 + P'.toNat) % 2 ^ 64 = P'.toNat - 40 by omega] at h2
      exact ⟨fun _ => by omega, by omega⟩
    · rw [if_neg hle, if_pos h3]
      exact ⟨fun h => absurd h hle, by omega⟩
  refine hoare_conseq (hoare_kp (xs := []) (L := fun _ => none)
      (G := fun g => st.globals.lookup g) (arenaGs_closed hC) push hpush)
    (fun t _ ht => by subst ht; exact ⟨fun x hx => (by cases hx), fun g _ => rfl⟩) ?_
  intro r t _ _ hq
  refine hq.mono fun hk => Or.inr ?_
  have e1 : t.globals.lookup spN = some (.val (.word Q)) :=
    (hk.2 spN (by simp [arenaGs])).trans hsp'
  have e2 : t.globals.lookup fpN = some (.val (.word F')) :=
    (hk.2 fpN (by simp [arenaGs])).trans hfp'
  refine ⟨?_, ?_, ?_⟩
  · show ow (t.globals.lookup fpN) = ow (G fpN); rw [e2, hGfp]
  · show ow (G fpN) ≤ ow (G spN) → arenaV (ow (t.globals.lookup spN)) (ow (G fpN)) + 40 ≤ arenaV (ow (G spN)) (ow (G fpN))
    rw [e1, hGsp, hGfp]; exact hdrop.1
  · show arenaV (ow (t.globals.lookup spN)) (ow (G fpN)) < arenaV (ow (G spN)) (ow (G fpN))
    rw [e1, hGsp, hGfp]; exact hdrop.2

private theorem delDesc_hoare40 (hC : X.code.lookup = guestCode) (G : MlS → Option (ValueHOL 64)) :
    Hoare σ X (fun s => ∀ g ∈ arenaGs, s.globals.lookup g = G g) delDescBody
      (KP (DPost40 (ow (G spN)) (ow (G fpN)))) := by
  have hS := arenaGs_closed (X := X) hC
  refine hoare_seq (R := fun r t => r = none ∧ Keeps [go_] L0 arenaGs G t) ?_
    (fun _ _ _ hr _ h => absurd h.1 hr) ?_
  · refine hoare_assign fun s _ h v hv _ => ⟨rfl, fun x hx => ?_, fun g hg => h g hg⟩
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hx
    subst hx; rw [ev_cw] at hv; cases hv; exact lk_set_self _ _ _
  refine hoare_ite (hoare_goZ40 kp_res0 fun s h => goZ_of_keeps h.1.2) ?_
  refine hoare_dec fun s _ hs vk _ _ => ?_
  have hks : Keeps [go_] L0 arenaGs G (setVarHOLFinite (nm "k") vk s) :=
    keeps_setVar (notin_go (by decide : nm "k" ≠ go_)) vk hs.1.2
  refine hoare_conseq (P := Keeps [go_] L0 arenaGs G) ?_ (fun t _ ht => ht ▸ hks)
    (fun _ _ _ _ h => kp40_restore ((by decide : nm "k" ≠ go_)) _ h)
  refine hoare_seq (hoare_kp hS failHashed kp_failHashed) (fun _ _ _ _ _ h => ?_) ?_
  · exact h.mono fun hk => Or.inl (goZ_of_keeps hk)
  refine hoare_pre (P := Keeps [go_] L0 arenaGs G) ?_ (fun _ _ h => h.none_of)
  refine hoare_seq (hoare_kp hS _ kp_inval) (fun _ _ _ _ _ h => ?_) ?_
  · exact h.mono fun hk => Or.inl (goZ_of_keeps hk)
  refine hoare_pre (P := Keeps [go_] L0 arenaGs G) ?_ (fun _ _ h => h.none_of)
  refine hoare_ite (hoare_goZ40 kp_leaf fun _ h => goZ_of_keeps h.1) (hoare_ite ?_ ?_)
  · refine hoare_dec fun s1 _ hs1 vseg _ _ => ?_
    refine hoare_conseq (P := Keeps [go_] L0 arenaGs G) ?_
      (fun t _ ht => ht ▸ keeps_setVar (notin_go (by decide : nm "seg" ≠ go_)) vseg hs1.1.1)
      (fun _ _ _ _ h => kp40_restore ((by decide : nm "seg" ≠ go_)) _ h)
    refine hoare_dec fun s2 _ hs2 vsl _ _ => ?_
    refine hoare_conseq (P := Keeps [go_] L0 arenaGs G) ?_
      (fun t _ ht => ht ▸ keeps_setVar (notin_go (by decide : nm "sl" ≠ go_)) vsl hs2)
      (fun _ _ _ _ h => kp40_restore ((by decide : nm "sl" ≠ go_)) _ h)
    refine hoare_decCallS (funSpec_keepG hS cpl_callOk)
      fun s3 _ hs3 _ _ callee vpl st hR _ _ => ?_
    have hks3 : Keeps [go_] L0 arenaGs G
        (setVarHOLFinite (nm "pl") vpl { st with locals := s3.locals }) :=
      keeps_setVar (notin_go (by decide : nm "pl" ≠ go_)) vpl (keeps_call callee hR hs3)
    refine hoare_conseq (P := Keeps [go_] L0 arenaGs G) ?_ (fun t _ ht => ht ▸ hks3)
      (fun _ _ _ _ h => kp40_restore ((by decide : nm "pl" ≠ go_)) _ h)
    refine hoare_ite (hoare_goZ40 kp_resNode fun _ h => goZ_of_keeps h.1) ?_
    exact hoare_alloc_push40 hC ((by decide : nm "fr" ≠ go_)) kp_pushE fun _ h => h.1.2
  · refine hoare_ite (hoare_goZ40 kp_brEnd fun _ h => goZ_of_keeps h.1.1.1) ?_
    refine hoare_dec fun s1 _ hs1 vidx _ _ => ?_
    refine hoare_conseq (P := Keeps [go_] L0 arenaGs G) ?_
      (fun t _ ht => ht ▸ keeps_setVar (notin_go (by decide : nm "idx" ≠ go_)) vidx hs1.1.1.1)
      (fun _ _ _ _ h => kp40_restore ((by decide : nm "idx" ≠ go_)) _ h)
    exact hoare_alloc_push40 hC ((by decide : nm "fr2" ≠ go_)) kp_pushB fun _ h => h.2

/-! ## 3. Early-exit descent loop (`go = 0` terminates on next check) -/

private def hpKeepEntries : List (MlS × (List (MlS × ShapeHOL) × ProgHOL 64 × ShapeHOL)) := [
  fnEntry Guest.Software.guestFn_trap_with,
  fnEntry Guest.Software.guestFn_scratch_alloc,
  fnEntry Guest.Software.guestFn_scratch_mark,
  fnEntry Guest.Software.guestFn_scratch_release,
  fnEntry Guest.Software.guestFn_memeq,
  fnEntry Guest.Software.guestFn_min,
  fnEntry Guest.Software.guestFn_mpt_fail,
  fnEntry Guest.Software.guestFn_common_prefix_length,
  fnEntry Guest.Software.guestFn_node_invalidate
]

private def hpKeepNames : List MlS := hpKeepEntries.map Prod.fst

private theorem hpKeepEntries_valid : ∀ e ∈ hpKeepEntries, guestCode e.1 = some e.2 := by
  intro e he
  simp only [hpKeepEntries, List.mem_cons, List.not_mem_nil, or_false] at he
  rcases he with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 3) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 13) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 14) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 15) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 18) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 31) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 246) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 251) (by decide)) ⟨_, rfl⟩
  · exact Spec.entry_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 259) (by decide)) ⟨_, rfl⟩

private theorem hpKeep_gwClosed : Spec.GwClosed MemSafe.gHeap hpKeepNames guestCode := by
  have hall : hpKeepEntries.all (fun e => Spec.gwFreeB MemSafe.gHeap hpKeepNames e.2.2.1) = true := by
    decide_cbv
  intro f hf ps b rs hc
  simp only [hpKeepNames, List.contains_eq_mem, decide_eq_true_eq, List.mem_map] at hf
  obtain ⟨⟨en, eps, eb, ers⟩, he, rfl⟩ := hf
  have hce := hpKeepEntries_valid _ he
  rw [hce] at hc
  simp only [Option.some.injEq, Prod.mk.injEq] at hc
  obtain ⟨rfl, rfl, rfl⟩ := hc
  exact List.all_eq_true.mp hall _ he

private theorem hpPot_le_of_gHeap {s t : State σ}
    (hpt : ∃ p, ptrsOf s = some p)
    (hg : t.globals.lookup MemSafe.gHeap = s.globals.lookup MemSafe.gHeap) :
    HpAmort.hpPot t ≤ HpAmort.hpPot s := by
  obtain ⟨p, hp⟩ := hpt
  unfold HpAmort.hpPot
  rw [hp]
  cases ht : ptrsOf t with
  | none => exact Nat.zero_le _
  | some q =>
    dsimp only
    have hEq : q.hp = p.hp := by
      unfold ptrsOf at hp ht
      have hg' : MemSafe.gword t MemSafe.gHeap = MemSafe.gword s MemSafe.gHeap := by
        unfold MemSafe.gword; rw [hg]
      rw [hg'] at ht
      cases h1 : MemSafe.gword s MemSafe.gHeap with
      | none => simp [h1] at hp
      | some wh =>
        simp only [h1] at hp ht
        cases h2 : MemSafe.gword s MemSafe.gFrame <;> simp [h2] at hp
        cases h3 : MemSafe.gword s MemSafe.gScratch <;> simp [h3] at hp
        cases h4 : MemSafe.gword t MemSafe.gFrame <;> simp [h4] at ht
        cases h5 : MemSafe.gword t MemSafe.gScratch <;> simp [h5] at ht
        rw [← hp, ← ht]
    rw [hEq]

private theorem hpCostP_of_cost_gHeap {P : State σ → Prop} {p : ProgHOL 64} {B : Nat}
    (hc : Inv.CostP σ guestCtx P p B)
    (hpt : ∀ s, P s → ∃ q, ptrsOf s = some q)
    (hgw : Spec.gwFreeB MemSafe.gHeap hpKeepNames p = true) :
    HpAmort.HpCostP σ guestCtx P p B := by
  intro s hs hp hgood
  have h1 := hc s hs hp hgood
  have hg := Spec.gw_preserved hpKeep_gwClosed p s hgw (by rw [hs.1]; exact guestCtx_code)
  have h2 := hpPot_le_of_gHeap (hpt s hp) hg
  omega

private theorem hpCostP_while_goZero_aux {I : State σ → Prop} {body : ProgHOL 64}
    (mu : State σ → Nat) (B_cont B_exit : Nat)
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hmuclk : ∀ s, mu (decClockHOLFinite s) = mu s)
    (hstep : ∀ s, InCtx s guestCtx → I s → CondTrue s goCond →
      Good (evaluateHOLFiniteState s body).1 →
      ((evaluateHOLFiniteState s body).1 = none ∧ wl (evaluateHOLFiniteState s body).2 go_ ≠ 0 →
        s.clock + HpAmort.hpPot (evaluateHOLFiniteState s body).2 ≤
          (evaluateHOLFiniteState s body).2.clock + HpAmort.hpPot s + B_cont ∧
        I (evaluateHOLFiniteState s body).2 ∧
        mu (evaluateHOLFiniteState s body).2 < mu s) ∧
      ((evaluateHOLFiniteState s body).1 = none ∧ wl (evaluateHOLFiniteState s body).2 go_ = 0 →
        s.clock + HpAmort.hpPot (evaluateHOLFiniteState s body).2 ≤
          (evaluateHOLFiniteState s body).2.clock + HpAmort.hpPot s + B_exit) ∧
      ((evaluateHOLFiniteState s body).1 ≠ none →
        (evaluateHOLFiniteState s body).1 ≠ some .continue ∧
        s.clock + HpAmort.hpPot (evaluateHOLFiniteState s body).2 ≤
          (evaluateHOLFiniteState s body).2.clock + HpAmort.hpPot s + B_exit)) :
    ∀ M (s : State σ), InCtx s guestCtx → I s → mu s ≤ M →
      Good (evaluateHOLFiniteState s (.while goCond body)).1 →
      s.clock + HpAmort.hpPot (evaluateHOLFiniteState s (.while goCond body)).2 ≤
        (evaluateHOLFiniteState s (.while goCond body)).2.clock + HpAmort.hpPot s +
          (M * (B_cont + 1) + (B_exit + 1)) := by
  have hGo0 : ∀ t : State σ, wl t go_ = 0 →
      (evaluateHOLFiniteState t (.while goCond body)).2 = t := by
    intro t hwl
    rw [evaluateHOLFiniteState_eq_evaluate_def t (.while goCond body)]
    dsimp only
    split
    · rename_i wd hwd
      have hwd0 : wd = 0 := by
        have h1 : ev t goCond = some (.val (.word wd)) := hwd
        unfold goCond at h1
        obtain ⟨x, y, hx, hy, hxy⟩ := ev_cmp_inv h1
        rw [ev_lv] at hx; rw [ev_cw] at hy; cases hy
        rw [show wl t go_ = x from wl_of hx] at hwl; subst hwl
        simp [Flapjack.Compiler.Encoders.Asm.wordCmpHOL] at hxy
        exact hxy
      subst hwd0; simp
    · rfl
  intro M
  induction M with
  | zero =>
    intro s hs hI hmu hgood
    revert hgood
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.while goCond body)]
    dsimp only
    split
    · rename_i w hw
      split
      · rename_i hne
        have hcond : CondTrue s goCond := ⟨w, hw, hne⟩
        split
        · intro hto; exact absurd rfl hto.1
        · rename_i hclock
          have hcl : (decClockHOLFinite s).clock + 1 = s.clock := by simp [decClockHOLFinite]; omega
          have hpotD : HpAmort.hpPot (decClockHOLFinite s) = HpAmort.hpPot s := rfl
          have hstep' := hstep (decClockHOLFinite s) hs (hclk s hI) (Inv.condTrue_decClock.mpr hcond)
          cases ho : (evaluateHOLFiniteState (decClockHOLFinite s) body).1 with
          | none =>
            simp only []; intro _
            by_cases hgo : wl (evaluateHOLFiniteState (decClockHOLFinite s) body).2 go_ = 0
            · have h2 := (hstep' (by rw [ho]; simp [Good])).2.1 ⟨ho, hgo⟩
              rw [hGo0 _ hgo]; omega
            · have h1 := (hstep' (by rw [ho]; simp [Good])).1 ⟨ho, hgo⟩
              rw [hmuclk] at h1; omega
          | some r =>
            cases r with
            | «continue» =>
              simp only []; intro _
              have h3 := (hstep' (by rw [ho]; simp [Good])).2.2 (by simp [ho])
              exact absurd ho h3.1
            | «break» =>
              simp only []; intro _
              have h3 := (hstep' (by rw [ho]; simp [Good])).2.2 (by simp [ho])
              omega
            | _ =>
              simp only []; intro hto
              have h3 := (hstep' (by rw [ho]; exact hto)).2.2 (by simp [ho])
              omega
      · intro _; dsimp only; omega
    · intro _; dsimp only; omega
  | succ M ih =>
    intro s hs hI hmu hgood
    revert hgood
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.while goCond body)]
    dsimp only
    split
    · rename_i w hw
      split
      · rename_i hne
        have hcond : CondTrue s goCond := ⟨w, hw, hne⟩
        split
        · intro hto; exact absurd rfl hto.1
        · rename_i hclock
          have hcl : (decClockHOLFinite s).clock + 1 = s.clock := by simp [decClockHOLFinite]; omega
          have hpotD : HpAmort.hpPot (decClockHOLFinite s) = HpAmort.hpPot s := rfl
          have hctx := inCtx_eval (X := guestCtx) (s := decClockHOLFinite s) hs body
          have hstep' := hstep (decClockHOLFinite s) hs (hclk s hI) (Inv.condTrue_decClock.mpr hcond)
          cases ho : (evaluateHOLFiniteState (decClockHOLFinite s) body).1 with
          | none =>
            simp only []; intro hto
            by_cases hgo : wl (evaluateHOLFiniteState (decClockHOLFinite s) body).2 go_ = 0
            · have h2 := (hstep' (by rw [ho]; simp [Good])).2.1 ⟨ho, hgo⟩
              rw [hGo0 _ hgo]; omega
            · obtain ⟨hc1, hI', hlt⟩ := (hstep' (by rw [ho]; simp [Good])).1 ⟨ho, hgo⟩
              rw [hmuclk] at hlt
              have r1 := ih _ hctx hI' (by omega) hto
              have e : (M + 1) * (B_cont + 1) = M * (B_cont + 1) + (B_cont + 1) := by ring
              omega
          | some r =>
            cases r with
            | «continue» =>
              simp only []; intro _
              have h3 := (hstep' (by rw [ho]; simp [Good])).2.2 (by simp [ho])
              exact absurd ho h3.1
            | «break» =>
              simp only []; intro _
              have h3 := (hstep' (by rw [ho]; simp [Good])).2.2 (by simp [ho])
              omega
            | _ =>
              simp only []; intro hto
              have h3 := (hstep' (by rw [ho]; exact hto)).2.2 (by simp [ho])
              omega
      · intro _; dsimp only; omega
    · intro _; dsimp only; omega

private theorem hpCostP_while_goZero {I : State σ → Prop} {body : ProgHOL 64}
    (mu : State σ → Nat) (M B_cont B_exit : Nat)
    (hclk : ∀ s, I s → I (decClockHOLFinite s))
    (hmuclk : ∀ s, mu (decClockHOLFinite s) = mu s)
    (hmuM : ∀ s, I s → CondTrue s goCond → mu s ≤ M)
    (hstep : ∀ s, InCtx s guestCtx → I s → CondTrue s goCond →
      Good (evaluateHOLFiniteState s body).1 →
      ((evaluateHOLFiniteState s body).1 = none ∧ wl (evaluateHOLFiniteState s body).2 go_ ≠ 0 →
        s.clock + HpAmort.hpPot (evaluateHOLFiniteState s body).2 ≤
          (evaluateHOLFiniteState s body).2.clock + HpAmort.hpPot s + B_cont ∧
        I (evaluateHOLFiniteState s body).2 ∧
        mu (evaluateHOLFiniteState s body).2 < mu s) ∧
      ((evaluateHOLFiniteState s body).1 = none ∧ wl (evaluateHOLFiniteState s body).2 go_ = 0 →
        s.clock + HpAmort.hpPot (evaluateHOLFiniteState s body).2 ≤
          (evaluateHOLFiniteState s body).2.clock + HpAmort.hpPot s + B_exit) ∧
      ((evaluateHOLFiniteState s body).1 ≠ none →
        (evaluateHOLFiniteState s body).1 ≠ some .continue ∧
        s.clock + HpAmort.hpPot (evaluateHOLFiniteState s body).2 ≤
          (evaluateHOLFiniteState s body).2.clock + HpAmort.hpPot s + B_exit)) :
    HpAmort.HpCostP σ guestCtx I (.while goCond body) (M * (B_cont + 1) + (B_exit + 1)) := by
  intro s hs hI hg
  by_cases hc : CondTrue s goCond
  · exact hpCostP_while_goZero_aux mu B_cont B_exit hclk hmuclk hstep M s hs hI (hmuM s hI hc) hg
  · revert hg
    rw [evaluateHOLFiniteState_eq_evaluate_def s (.while goCond body)]
    dsimp only
    split
    · rename_i w hw
      split
      · rename_i hne; exact absurd ⟨w, hw, hne⟩ hc
      · intro _; dsimp only; omega
    · intro _; dsimp only; omega

/-! ## 4. Per-iteration costs for `delDescBody` under `DInv` with `KL ≤ 64` -/

private def bMemeqFast : Nat := Copy.Tiny.tinyCopy 64
private def bCollapseHp : Nat := 1 + HpAmort.bCbHp
private def bDescCont : Nat := 72
private def bDescExitHp : Nat := 1 + 0 + (1 + 0 + max (1 + bMemeqFast) (max 70 (max bCollapseHp 3)))

private theorem nh0 : ∀ {r : Option (VarKind × MlS)}, ∀ r' hid hv (hp : ProgHOL 64),
    (some (r, none) : Option (Option (VarKind × MlS) × Option (MlS × MlS × ProgHOL 64))) =
      some (r', some (hid, hv, hp)) → Cost σ guestCtx hp 0 := by
  intro _ _ _ _ _ h; cases h

private theorem cPushE0 : Cost σ guestCtx delPushE 0 := by
  unfold delPushE
  exact cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
    (cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_seq (cost_assign _ _ _)
      (cost_seq (cost_assign _ _ _) (cost_seq (cost_assign _ _ _) (cost_assign _ _ _))))))))

private theorem cPushB0 : Cost σ guestCtx delPushB 0 := by
  unfold delPushB
  exact cost_seq (cost_store _ _) (cost_seq (cost_store _ _) (cost_seq (cost_store _ _)
    (cost_seq (cost_store _ _) (cost_seq (cost_assign _ _ _) (cost_seq (cost_assign _ _ _)
      (cost_seq (cost_assign _ _ _) (cost_assign _ _ _)))))))

private theorem cExt64 {be0 : Bool} {Nd : BitVec 64 → Prop} {S0 : Nat} {K KL : BitVec 64}
    (hKL64 : KL.toNat ≤ 64) :
    Inv.CostP σ guestCtx
      (fun u => u.locals.lookup (nm "klen") = some (.val (.word KL)) ∧
        ∃ Lv : BitVec 64, u.locals.lookup (nm "level") = some (.val (.word Lv)) ∧ Lv.toNat ≤ KL.toNat)
      delExt 70 := by
  unfold delExt
  have ha : CalleeCost σ guestCtx (nm "scratch_alloc") 2 := MemSafe.Wire.calleeCost_guest rfl
  refine Inv.costP_dec fun s1 _ ⟨hkl1, Lv, hlv1, hle⟩ v1 _ _ => ?_
  refine Inv.costP_dec fun s2 _ hs2 v2 _ _ => ?_
  subst hs2
  have hkl2 : (setVarHOLFinite (nm "sl") v2 (setVarHOLFinite (nm "seg") v1 s1)).locals.lookup (nm "klen") =
      some (.val (.word KL)) := by
    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hkl1
  have hlv2 : (setVarHOLFinite (nm "sl") v2 (setVarHOLFinite (nm "seg") v1 s1)).locals.lookup (nm "level") =
      some (.val (.word Lv)) := by
    rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hlv1
  refine Inv.CostP.mono (Band.costP_decCall (Pre := CplPre64) cpl_cost64 ?_ (funSpec_true _)
    (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost
      (cost_ite (cost_assign _ _ _) (cost_decCall ha cPushE0)))) (by omega)
  rintro u _ rfl vs' hvs' _
  obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
  obtain ⟨_, r2, rfl, -, h2⟩ := evs_cons_inv h1
  obtain ⟨_, r3, rfl, -, h3⟩ := evs_cons_inv h2
  obtain ⟨v4, r4, rfl, h4, h5⟩ := evs_cons_inv h3
  rw [evs_nil] at h5; cases h5
  rw [ev_sub2 (ev_lw hkl2) (ev_lw hlv2)] at h4; cases h4
  refine ⟨KL - Lv, rfl, ?_⟩
  rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; exact hle)]; omega

/-- Split `HpCostP` of `delDescBody`: `≤ bDescCont` (`72`) whenever `go ≠ 0` after execution,
and `≤ bDescExitHp` (`83`, ZERO `heapEnd - heapBase` charge!) on any execution. -/
private theorem delDescBody_hpCost_split {be0 : Bool} {Nd : BitVec 64 → Prop} {S0 : Nat} {K KL : BitVec 64}
    (hKL64 : KL.toNat ≤ 64) (s : State σ) (hs : InCtx s guestCtx)
    (hI : DInv be0 Nd S0 K KL s ∧ s.be = be0) (hc : CondTrue s goCond)
    (hg : Good (evaluateHOLFiniteState s delDescBody).1) :
    ((evaluateHOLFiniteState s delDescBody).1 = none ∧
      wl (evaluateHOLFiniteState s delDescBody).2 go_ ≠ 0 →
        s.clock + HpAmort.hpPot (evaluateHOLFiniteState s delDescBody).2 ≤
          (evaluateHOLFiniteState s delDescBody).2.clock + HpAmort.hpPot s + bDescCont) ∧
    s.clock + HpAmort.hpPot (evaluateHOLFiniteState s delDescBody).2 ≤
      (evaluateHOLFiniteState s delDescBody).2.clock + HpAmort.hpPot s + bDescExitHp := by
  have hf : CalleeCost σ guestCtx (nm "mpt_fail") 0 := MemSafe.Wire.calleeCost_guest rfl
  have hi : CalleeCost σ guestCtx (nm "node_invalidate") 0 := MemSafe.Wire.calleeCost_guest rfl
  have ha : CalleeCost σ guestCtx (nm "scratch_alloc") 2 := MemSafe.Wire.calleeCost_guest rfl
  have hBrPushC : Cost σ guestCtx (.dec (nm "idx") .one (.loadByte (.op .add [lv (nm "key"), lv (nm "level")]))
      (.decCall (nm "fr2") .one (nm "scratch_alloc") [cw 40] delPushB)) 3 := by
    refine (cost_dec (cost_decCall ha cPushB0)).mono (by omega)
  -- Extract `klen` and `level` from `DInv`
  have hgoNe : wl s go_ ≠ 0 := by
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    rw [ev_lv] at hx; rw [ev_cw] at hy; cases hy
    rw [show wl s go_ = x from wl_of hx]; exact notEqual_true hxy
  obtain ⟨⟨hdf, _, hda⟩, _⟩ := hI
  obtain ⟨p0, hpt0, hord0, -⟩ := hdf.1
  have hda' := hda hgoNe
  obtain ⟨-, -, Lv, hLv, hkn⟩ := hda'
  have hKLloc := hdf.2.2.2.2
  have hLvLe : Lv.toNat ≤ KL.toNat := hkn.1
  have hLeafC : Inv.CostP σ guestCtx
      (fun u => u.locals.lookup (nm "klen") = some (.val (.word KL)) ∧
        u.locals.lookup (nm "level") = some (.val (.word Lv)))
      delLeaf (1 + bMemeqFast) := by
    unfold delLeaf bMemeqFast
    refine Inv.CostP.mono (Inv.costP_seq
      (R := fun u => u.locals.lookup (nm "klen") = some (.val (.word KL)) ∧
        u.locals.lookup (nm "level") = some (.val (.word Lv)))
      (Inv.costP_of_cost (cost_assign _ _ _))
      (hoare_assign fun u _ ⟨hkl, hlv⟩ _ _ _ _ =>
        ⟨by rw [lk_set_ne _ _ (by decide)]; exact hkl, by rw [lk_set_ne _ _ (by decide)]; exact hlv⟩)
      (Inv.costP_ite
        (Band.costP_decCall (Pre := Copy.Tiny.CopyPreM 64)
          (Copy.Tiny.memeq_tiny (M := 64) (by decide))
          (fun u _ ⟨⟨hkl, hlv⟩, _⟩ vs' hvs' _ => by
            obtain ⟨_, r1, rfl, -, h1⟩ := evs_cons_inv hvs'
            obtain ⟨_, r2, rfl, -, h2⟩ := evs_cons_inv h1
            obtain ⟨v3, r3, rfl, h3, h4⟩ := evs_cons_inv h2
            rw [evs_nil] at h4; cases h4
            rw [ev_sub2 (ev_lw hkl) (ev_lw hlv)] at h3; cases h3
            refine ⟨KL - Lv, rfl, ?_⟩
            rw [BitVec.toNat_sub_of_le (by rw [BitVec.le_def]; exact hLvLe)]; omega)
          (funSpec_true _)
          (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost (cost_ite (cost_assign _ _ _) cost_skip)))
        (Inv.costP_of_cost cost_skip))) (by omega)
  have hBrEndHp : HpAmort.HpCostP σ guestCtx
      (fun u => ∃ p, ptrsOf u = some p ∧ p.Ordered)
      delBrEnd bCollapseHp := by
    unfold delBrEnd bCollapseHp
    refine HpAmort.hpCostP_mono (HpAmort.hpCostP_ite
      HpAmort.hpCostP_assign_local
      (HpAmort.hpCostP_seq (R := fun t => ∃ p, ptrsOf t = some p ∧ p.Ordered)
        HpAmort.hpCostP_store
        (fun t _ ht _ => by
          rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
          repeat (first | (intro _; exact ht.1) | split))
        (HpAmort.hpCostP_seq (R := fun t => ∃ p, ptrsOf t = some p ∧ p.Ordered)
          HpAmort.hpCostP_store
          (fun t _ ht _ => by
            rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
            repeat (first | (intro _; exact ht) | split))
          (HpAmort.hpCostP_callRet HpAmort.cb_hpCallee fun _ _ h _ _ _ => h)))) (by omega)
  -- Evaluate `delDescBody` step by step to track `go` and amortized cost!
  -- First, total `HpCostP` bound `≤ bDescExitHp` (`83`) on `delDescBody`
  have hExit : s.clock + HpAmort.hpPot (evaluateHOLFiniteState s delDescBody).2 ≤
      (evaluateHOLFiniteState s delDescBody).2.clock + HpAmort.hpPot s + bDescExitHp := by
    have hP : HpAmort.HpCostP σ guestCtx
        (fun u => u.locals.lookup (nm "klen") = some (.val (.word KL)) ∧
          u.locals.lookup (nm "level") = some (.val (.word Lv)) ∧
          ∃ p, ptrsOf u = some p ∧ p.Ordered)
        delDescBody bDescExitHp := by
      unfold delDescBody delNode failHashed delKinds delBranch bDescExitHp
      refine HpAmort.hpCostP_mono (HpAmort.hpCostP_seq
        (R := fun u => u.locals.lookup (nm "klen") = some (.val (.word KL)) ∧
          u.locals.lookup (nm "level") = some (.val (.word Lv)) ∧
          ∃ p, ptrsOf u = some p ∧ p.Ordered)
        HpAmort.hpCostP_assign_local
        (hoare_assign fun u _ ⟨hkl, hlv, hpt⟩ _ _ _ _ =>
          ⟨by rw [lk_set_ne _ _ (by decide)]; exact hkl,
           by rw [lk_set_ne _ _ (by decide)]; exact hlv, hpt⟩)
        (HpAmort.hpCostP_ite HpAmort.hpCostP_assign_local
          (HpAmort.hpCostP_dec fun u _ ⟨⟨hkl, hlv, hpt⟩, _⟩ _ _ _ =>
            HpAmort.hpCostP_pre
              (HpAmort.hpCostP_seq (R := fun w => w.locals.lookup (nm "klen") = some (.val (.word KL)) ∧
                  w.locals.lookup (nm "level") = some (.val (.word Lv)) ∧
                  ∃ p, ptrsOf w = some p ∧ p.Ordered)
                (hpCostP_of_cost_gHeap (Inv.costP_of_cost (cost_ite (cost_call (Bh := 0) hf nh0) cost_skip))
                  (fun _ ⟨_, _, p, hp, _⟩ => ⟨p, hp⟩) (by decide_cbv))
                (hoare_ite
                  (hoare_callD (Spec.Mpt.Leaves.funSpec_mpt_fail_keep guestCtx_code)
                    fun _ _ _ _ _ _ _ _ h _ _ => False.elim (h.2.2 _ rfl))
                  (hoare_skip fun w _ ⟨hw, _⟩ _ => hw))
                (HpAmort.hpCostP_seq (R := fun w => w.locals.lookup (nm "klen") = some (.val (.word KL)) ∧
                    w.locals.lookup (nm "level") = some (.val (.word Lv)) ∧
                    ∃ p, ptrsOf w = some p ∧ p.Ordered)
                  (hpCostP_of_cost_gHeap (Inv.costP_of_cost (cost_call (Bh := 0) hi nh0))
                    (fun _ ⟨_, _, p, hp, _⟩ => ⟨p, hp⟩) (by decide_cbv))
                  (hoare_callD (Spec.Mpt.funSpec_node_invalidate guestCtx_code)
                    fun w _ ⟨hkl', hlv', p', hp', hord'⟩ _ _ _ v st hspec _ _ =>
                      ⟨hkl', hlv', p', by
                        obtain ⟨_, _, _, hgl⟩ := hspec v rfl
                        show ptrsOf { st with locals := w.locals } = some p'
                        unfold ptrsOf MemSafe.gword
                        dsimp only
                        rw [hgl]
                        exact hp', hord'⟩)
                  (HpAmort.hpCostP_ite
                    (hpCostP_of_cost_gHeap (hLeafC.pre fun _ _ ⟨⟨hkl', hlv', _⟩, _⟩ => ⟨hkl', hlv'⟩)
                      (fun _ ⟨⟨_, _, p, hp, _⟩, _⟩ => ⟨p, hp⟩) (by decide_cbv))
                    (HpAmort.hpCostP_ite
                      (hpCostP_of_cost_gHeap
                        ((cExt64 (be0 := be0) (Nd := Nd) (S0 := S0) (K := K) hKL64).pre
                          fun w _ ⟨⟨⟨hkl', hlv', _⟩, _⟩, _⟩ => ⟨hkl', Lv, hlv', hLvLe⟩)
                        (fun _ ⟨⟨⟨_, _, p, hp, _⟩, _⟩, _⟩ => ⟨p, hp⟩) (by decide_cbv))
                      (HpAmort.hpCostP_ite
                        (HpAmort.hpCostP_pre hBrEndHp fun _ _ ⟨⟨⟨⟨_, _, hpt'⟩, _⟩, _⟩, _⟩ => hpt')
                        (hpCostP_of_cost_gHeap (Inv.costP_of_cost hBrPushC)
                          (fun _ ⟨⟨⟨⟨_, _, p, hp, _⟩, _⟩, _⟩, _⟩ => ⟨p, hp⟩) (by decide_cbv)))))))
              (fun w _ hw => by
                subst hw
                exact ⟨by rw [lk_set_ne _ _ (by decide)]; exact hkl,
                       by rw [lk_set_ne _ _ (by decide)]; exact hlv, hpt⟩)))) (by omega)
    exact hP s hs ⟨hKLloc, hLv, p0, hpt0, hord0⟩ hg
  refine ⟨?_, hExit⟩
  -- For the `go ≠ 0` case: trace `delDescBody`; any branch with `go = 0` contradicts `hgo'`!
  intro ⟨hr, hgo'⟩
  -- Helper: if `p` satisfies `kpB [go_] [] [] p = true` and starts with `GoZ`, then post-state has `wl go_ = 0`
  have hGoZ_of_kp : ∀ {p : ProgHOL 64} {u : State σ}, InCtx u guestCtx →
      kpB [go_] [] [] p = true → GoZ u →
      (evaluateHOLFiniteState u p).1 = none → wl (evaluateHOLFiniteState u p).2 go_ = 0 := by
    intro p u hu hkp hgz hnone
    have hH := hoare_kp (σ := σ) (X := guestCtx) (xs := [go_]) (L := L0) (gs := []) (G := fun _ => none)
      nil_closed p hkp u hu
      ⟨fun x hx => by simp at hx; subst hx; exact hgz, fun g hg => by cases hg⟩
      (by rw [hnone]; simp [Good])
    rw [hnone] at hH
    exact wl_of (goZ_of_keeps hH.none_of)
  -- Step 1: `go = 0`
  clear hg hExit
  unfold delDescBody at hr hgo' ⊢
  rw [evaluateHOLFiniteState_eq_evaluate_def s (.seq _ _)] at hr hgo' ⊢
  dsimp only at hr hgo' ⊢
  cases hp0 : evaluateHOLFiniteState s (.assign .local (nm "go") (cw 0)) with
  | mk r0 s0 =>
    rw [hp0] at hr hgo'
    cases r0 with
    | some _ => dsimp only at hr; simp at hr
    | none =>
      dsimp only at hr hgo' ⊢
      have hs0_clk : s.clock ≤ s0.clock + 0 := by
        have := cost_assign (σ := σ) (X := guestCtx) .local (nm "go") (cw 0) s hs
          (by rw [show (evaluateHOLFiniteState s _).1 = none from congrArg Prod.fst hp0]; simp [Good])
        rw [show (evaluateHOLFiniteState s _).2 = s0 from congrArg Prod.snd hp0] at this; exact this.1
      have hs0_ctx : InCtx s0 guestCtx := by
        have := inCtx_eval (X := guestCtx) hs (.assign .local (nm "go") (cw 0))
        rwa [show (evaluateHOLFiniteState s _).2 = s0 from congrArg Prod.snd hp0] at this
      have hs0_eq : s0 = setVarHOLFinite (nm "go") (.val (.word 0)) s := by
        have h := InitECandidate.Solver.Spec.hoare_assign (σ := σ) (X := guestCtx)
          (P := fun t => t = s) (Q := fun r t => r = none → t = setVarHOLFinite (nm "go") (.val (.word 0)) s)
          (n := nm "go") (e := cw 0)
          (fun _ _ ht v hv _ _ => by subst ht; rw [ev_cw] at hv; cases hv; rfl) s hs rfl
          (by rw [show (evaluateHOLFiniteState s _).1 = none from congrArg Prod.fst hp0]; trivial)
        rw [show (evaluateHOLFiniteState s _).1 = none from congrArg Prod.fst hp0,
            show (evaluateHOLFiniteState s _).2 = s0 from congrArg Prod.snd hp0] at h
        exact h rfl
      have hs0_go : GoZ s0 := by rw [hs0_eq]; exact lk_set_self _ _ _
      have hs0_kl : s0.locals.lookup (nm "klen") = some (.val (.word KL)) ∧
          s0.locals.lookup (nm "level") = some (.val (.word Lv)) := by
        rw [hs0_eq]
        exact ⟨by rw [lk_set_ne _ _ (by decide)]; exact hKLloc,
               by rw [lk_set_ne _ _ (by decide)]; exact hLv⟩
      -- Step 2: `if node == 0 { res = 0 } else delNode`
      rw [evaluateHOLFiniteState_eq_evaluate_def s0 (.ite _ _ _)] at hr hgo' ⊢
      dsimp only at hr hgo' ⊢
      revert hgo'; revert hr
      split
      · split
        · intro hr hgo'
          unfold delNode at hr hgo' ⊢
          rw [evaluateHOLFiniteState_eq_evaluate_def s0 (.dec _ _ _ _)] at hr hgo' ⊢
          dsimp only at hr hgo' ⊢
          revert hgo'; revert hr
          split
          · intro hr _; simp at hr
          · rename_i vk hvk
            split
            · intro hr hgo'
              set s1 := setVarHOLFinite (nm "k") vk s0
              have hs1_ctx : InCtx s1 guestCtx := hs0_ctx
              have hs1_go : GoZ s1 := by rw [GoZ, lk_set_ne _ _ (by decide)]; exact hs0_go
              have hs1_kl : s1.locals.lookup (nm "klen") = some (.val (.word KL)) ∧
                  s1.locals.lookup (nm "level") = some (.val (.word Lv)) :=
                ⟨by rw [lk_set_ne _ _ (by decide)]; exact hs0_kl.1,
                 by rw [lk_set_ne _ _ (by decide)]; exact hs0_kl.2⟩
              have hgo1 : wl (evaluateHOLFiniteState s1 (.seq failHashed (.seq (callD (nm "node_invalidate") [lv (nm "node")]) delKinds))).2 go_ ≠ 0 := by
                intro h0
                apply hgo'
                show wl { (evaluateHOLFiniteState s1 _).2 with locals := _ } go_ = 0
                unfold wl at h0 ⊢
                rw [lookup_resVarEq_ne _ _ (by decide)]
                exact h0
              change s.clock + HpAmort.hpPot (evaluateHOLFiniteState s1 (.seq failHashed (.seq (callD (nm "node_invalidate") [lv (nm "node")]) delKinds))).2 ≤
                (evaluateHOLFiniteState s1 (.seq failHashed (.seq (callD (nm "node_invalidate") [lv (nm "node")]) delKinds))).2.clock + HpAmort.hpPot s + bDescCont
              rw [evaluateHOLFiniteState_eq_evaluate_def s1 (.seq _ _)] at hr hgo1 ⊢
              dsimp only at hr hgo1 ⊢
              cases hfh : evaluateHOLFiniteState s1 failHashed with
              | mk rfh sfh =>
                rw [hfh] at hr hgo1
                cases rfh with
                | some _ => dsimp only at hr; simp at hr
                | none =>
                  dsimp only at hr hgo1 ⊢
                  have hsfh_gl : sfh.globals.lookup MemSafe.gHeap = s.globals.lookup MemSafe.gHeap := by
                    have h1 := Spec.gw_preserved hpKeep_gwClosed failHashed s1 (by decide_cbv) (by rw [hs1_ctx.1]; exact guestCtx_code)
                    rw [show (evaluateHOLFiniteState s1 failHashed).2 = sfh from congrArg Prod.snd hfh] at h1
                    have h2 : s1.globals = s.globals := by change s0.globals = s.globals; rw [hs0_eq]; rfl
                    rw [h1, h2]
                  have hsfh_clk : s1.clock ≤ sfh.clock + 1 := by
                    have hc1 : Cost σ guestCtx failHashed 1 :=
                      (cost_ite (cost_call (Bh := 0) hf nh0) cost_skip).mono (by omega)
                    have := hc1 s1 hs1_ctx (by rw [show (evaluateHOLFiniteState s1 _).1 = none from congrArg Prod.fst hfh]; simp [Good])
                    rw [show (evaluateHOLFiniteState s1 _).2 = sfh from congrArg Prod.snd hfh] at this; exact this.1
                  have hsfh_ctx : InCtx sfh guestCtx := by
                    have := inCtx_eval (X := guestCtx) hs1_ctx failHashed
                    rwa [show (evaluateHOLFiniteState s1 _).2 = sfh from congrArg Prod.snd hfh] at this
                  have hsfh_go : GoZ sfh := by
                    have h := hoare_kp (σ := σ) (X := guestCtx) (xs := [go_]) (L := L0) (gs := []) (G := fun _ => none)
                      nil_closed failHashed (by decide_cbv) s1 hs1_ctx
                      ⟨fun x hx => by simp at hx; subst hx; exact hs1_go, fun g hg => by cases hg⟩
                      (by rw [show (evaluateHOLFiniteState s1 _).1 = none from congrArg Prod.fst hfh]; trivial)
                    rw [show (evaluateHOLFiniteState s1 _).1 = none from congrArg Prod.fst hfh,
                        show (evaluateHOLFiniteState s1 _).2 = sfh from congrArg Prod.snd hfh] at h
                    exact goZ_of_keeps h.none_of
                  have hsfh_kl : sfh.locals.lookup (nm "klen") = some (.val (.word KL)) ∧
                      sfh.locals.lookup (nm "level") = some (.val (.word Lv)) := by
                    have h : Hoare σ guestCtx
                        (fun t =>
                          t.locals.lookup (nm "klen") = some (.val (.word KL)) ∧
                          t.locals.lookup (nm "level") = some (.val (.word Lv)))
                        failHashed
                        (fun r t => r = none →
                          t.locals.lookup (nm "klen") = some (.val (.word KL)) ∧
                          t.locals.lookup (nm "level") = some (.val (.word Lv))) :=
                      InitECandidate.Solver.Spec.hoare_ite
                        (hoare_callD (funSpec_true _) fun w _ hw _ _ _ _ _ _ _ _ => hw.1)
                        (hoare_skip fun w _ hw _ => hw.1)
                    have h' := h s1 hs1_ctx hs1_kl
                      (by rw [show (evaluateHOLFiniteState s1 failHashed).1 = none from congrArg Prod.fst hfh]; trivial)
                    rw [show (evaluateHOLFiniteState s1 failHashed).1 = none from congrArg Prod.fst hfh,
                        show (evaluateHOLFiniteState s1 failHashed).2 = sfh from congrArg Prod.snd hfh] at h'
                    exact h' rfl
                  rw [evaluateHOLFiniteState_eq_evaluate_def sfh (.seq _ _)] at hr hgo1 ⊢
                  dsimp only at hr hgo1 ⊢
                  cases hinv : evaluateHOLFiniteState sfh (callD (nm "node_invalidate") [lv (nm "node")]) with
                  | mk rinv sinv =>
                    rw [hinv] at hr hgo1
                    cases rinv with
                    | some _ => dsimp only at hr; simp at hr
                    | none =>
                      dsimp only at hr hgo1 ⊢
                      have hsinv_gl : sinv.globals.lookup MemSafe.gHeap = s.globals.lookup MemSafe.gHeap := by
                        have h1 := Spec.gw_preserved hpKeep_gwClosed (callD (nm "node_invalidate") [lv (nm "node")]) sfh (by decide_cbv) (by rw [hsfh_ctx.1]; exact guestCtx_code)
                        rw [show (evaluateHOLFiniteState sfh _).2 = sinv from congrArg Prod.snd hinv] at h1
                        exact h1.trans hsfh_gl
                      have hsinv_clk : sfh.clock ≤ sinv.clock + 1 := by
                        have hc1 : Cost σ guestCtx (callD (nm "node_invalidate") [lv (nm "node")]) 1 :=
                          (cost_call (Bh := 0) hi nh0).mono (by omega)
                        have := hc1 sfh hsfh_ctx (by rw [show (evaluateHOLFiniteState sfh _).1 = none from congrArg Prod.fst hinv]; simp [Good])
                        rw [show (evaluateHOLFiniteState sfh _).2 = sinv from congrArg Prod.snd hinv] at this; exact this.1
                      have hsinv_ctx : InCtx sinv guestCtx := by
                        have := inCtx_eval (X := guestCtx) hsfh_ctx (callD (nm "node_invalidate") [lv (nm "node")])
                        rwa [show (evaluateHOLFiniteState sfh _).2 = sinv from congrArg Prod.snd hinv] at this
                      have hsinv_go : GoZ sinv := by
                        have h : Hoare σ guestCtx GoZ (callD (nm "node_invalidate") [lv (nm "node")])
                            (fun r t => r = none → GoZ t) :=
                          hoare_callD (funSpec_true _) (fun w _ hw _ _ _ _ _ _ _ _ => hw)
                        have h' := h sfh hsfh_ctx hsfh_go
                          (by rw [show (evaluateHOLFiniteState sfh _).1 = none from congrArg Prod.fst hinv]; trivial)
                        rw [show (evaluateHOLFiniteState sfh _).1 = none from congrArg Prod.fst hinv,
                            show (evaluateHOLFiniteState sfh _).2 = sinv from congrArg Prod.snd hinv] at h'
                        exact h' rfl
                      have hsinv_kl : sinv.locals.lookup (nm "klen") = some (.val (.word KL)) ∧
                          sinv.locals.lookup (nm "level") = some (.val (.word Lv)) := by
                        have h : Hoare σ guestCtx
                            (fun t =>
                              t.locals.lookup (nm "klen") = some (.val (.word KL)) ∧
                              t.locals.lookup (nm "level") = some (.val (.word Lv)))
                            (callD (nm "node_invalidate") [lv (nm "node")])
                            (fun r t => r = none →
                              t.locals.lookup (nm "klen") = some (.val (.word KL)) ∧
                              t.locals.lookup (nm "level") = some (.val (.word Lv))) :=
                          hoare_callD (funSpec_true _) (fun w _ hw _ _ _ _ _ _ _ _ => hw)
                        have h' := h sfh hsfh_ctx hsfh_kl
                          (by rw [show (evaluateHOLFiniteState sfh _).1 = none from congrArg Prod.fst hinv]; trivial)
                        rw [show (evaluateHOLFiniteState sfh _).1 = none from congrArg Prod.fst hinv,
                            show (evaluateHOLFiniteState sfh _).2 = sinv from congrArg Prod.snd hinv] at h'
                        exact h' rfl
                      unfold delKinds at hr hgo1 ⊢
                      rw [evaluateHOLFiniteState_eq_evaluate_def sinv (.ite _ _ _)] at hr hgo1 ⊢
                      dsimp only at hr hgo1 ⊢
                      revert hgo1; revert hr
                      split
                      · split
                        · intro hr hgo1
                          rw [evaluateHOLFiniteState_eq_evaluate_def sinv (.ite _ _ _)] at hr hgo1 ⊢
                          dsimp only at hr hgo1 ⊢
                          revert hgo1; revert hr
                          split
                          · split
                            · intro hr hgo1
                              unfold delBranch at hr hgo1 ⊢
                              rw [evaluateHOLFiniteState_eq_evaluate_def sinv (.ite _ _ _)] at hr hgo1 ⊢
                              dsimp only at hr hgo1 ⊢
                              revert hgo1; revert hr
                              split
                              · split
                                · intro hr _
                                  have hc3 := hBrPushC sinv hsinv_ctx (by rw [hr]; simp [Good])
                                  have hgl := (Spec.gw_preserved hpKeep_gwClosed
                                    (.dec (nm "idx") .one (.loadByte (.op .add [lv (nm "key"), lv (nm "level")]))
                                      (.decCall (nm "fr2") .one (nm "scratch_alloc") [cw 40] delPushB))
                                    sinv (by decide_cbv) (by rw [hsinv_ctx.1]; exact guestCtx_code)).trans hsinv_gl
                                  have hpot := hpPot_le_of_gHeap ⟨p0, hpt0⟩ hgl
                                  have : s1.clock = s0.clock := rfl
                                  unfold bDescCont; omega
                                · intro hr hgo1
                                  exact absurd (hGoZ_of_kp hsinv_ctx kp_brEnd hsinv_go hr) hgo1
                              · intro hr _; simp at hr
                            · intro hr _
                              have hc70 := cExt64 (be0 := be0) (Nd := Nd) (S0 := S0) (K := K) hKL64
                                sinv hsinv_ctx ⟨hsinv_kl.1, Lv, hsinv_kl.2, hLvLe⟩ (by rw [hr]; simp [Good])
                              have hgl := (Spec.gw_preserved hpKeep_gwClosed delExt sinv (by decide_cbv) (by rw [hsinv_ctx.1]; exact guestCtx_code)).trans hsinv_gl
                              have hpot := hpPot_le_of_gHeap ⟨p0, hpt0⟩ hgl
                              have : s1.clock = s0.clock := rfl
                              unfold bDescCont; omega
                          · intro hr _; simp at hr
                        · intro hr hgo1
                          exact absurd (hGoZ_of_kp hsinv_ctx kp_leaf hsinv_go hr) hgo1
                      · intro hr _; simp at hr
            · intro hr _; simp at hr
        · intro hr hgo'
          exact absurd (hGoZ_of_kp hs0_ctx kp_res0 hs0_go hr) hgo'
      · intro hr _; simp at hr

/-! ## 5. Descent loop bound (`descMu40` + `costP_while_goZero`) -/

private def descMu40 (s : State σ) : Nat :=
  arenaV (ow (s.globals.lookup spN)) (ow (s.globals.lookup fpN)) / 40

private theorem arenaV_of_ptrs {s : State σ} {p : MemSafe.Ptrs}
    (hp : MemSafe.ptrsOf s = some p) (hord : p.Ordered) :
    ow (s.globals.lookup fpN) ≤ ow (s.globals.lookup spN) ∧
    arenaV (ow (s.globals.lookup spN)) (ow (s.globals.lookup fpN)) ≤ scratchEnd - heapEnd := by
  unfold MemSafe.ptrsOf MemSafe.gword at hp
  have hsp : ow (s.globals.lookup spN) = p.sp ∧ ow (s.globals.lookup fpN) = p.fp := by
    revert hp
    split <;> try (intro h; cases h)
    rename_i h f q hh hf hq
    revert hh hf hq
    unfold MemSafe.gHeap MemSafe.gFrame MemSafe.gScratch spN fpN
    split <;> intro hh <;> (try cases hh)
    split <;> intro hf <;> (try cases hf)
    split <;> intro hq <;> (try cases hq)
    rename_i a1 ha1 a2 ha2 a3 ha3
    simp [ow, ha2, ha3]
  rw [hsp.1, hsp.2]
  obtain ⟨-, -, hhf, hfs, hse, -⟩ := hord
  exact ⟨hfs, by unfold arenaV; rw [if_pos hfs]; omega⟩

private theorem delDesc_hpCostP_fast64 {be0 : Bool} {Nd : BitVec 64 → Prop} {S0 : Nat} {K KL : BitVec 64}
    (hKL64 : KL.toNat ≤ 64) :
    HpAmort.HpCostP σ guestCtx (fun s => DInv be0 Nd S0 K KL s ∧ s.be = be0) (.while goCond delDescBody)
      (((scratchEnd - heapEnd) / 40) * (bDescCont + 1) + (bDescExitHp + 1)) := by
  have hNC : NoCont σ delDescBody := noContB_sound delDescBody (by decide_cbv)
  refine hpCostP_while_goZero (I := fun s => DInv be0 Nd S0 K KL s ∧ s.be = be0)
    descMu40 ((scratchEnd - heapEnd) / 40) bDescCont bDescExitHp
    (fun _ h => h) (fun _ => rfl) ?_ ?_
  · intro s hI _
    obtain ⟨p, hp, hord, -⟩ := hI.1.1.1
    have hA := (arenaV_of_ptrs hp hord).2
    exact Nat.div_le_div_right hA
  · intro s hs hI hc hg
    have hsplit := delDescBody_hpCost_split hKL64 s hs hI hc hg
    obtain ⟨p, hp, hord, -⟩ := hI.1.1.1
    have hfpLeSp := (arenaV_of_ptrs hp hord).1
    refine ⟨?_, ?_, ?_⟩
    · intro ⟨hr, hgo'⟩
      have htr : Tracked (evaluateHOLFiniteState s delDescBody).1 := by rw [hr]; simp [Tracked]
      have hstepD := desc_step' (σ := σ) (X := guestCtx) (be0 := be0) (Nd := Nd) (S0 := S0) (K := K) (KL := KL)
        guestCtx_code MemSafe.nullSafe_guestCtx (MemSafe.allocSpec_scratch_alloc guestCtx_code)
        (Spec.Mpt.Leaves.belowSP_collapse_branch guestCtx_code MemSafe.Helpers.alignedDom_guestCtx
          Spec.Mpt.Leaves.domTop_guestCtx)
        s hs ⟨⟨hI.1, hc⟩, hI.2⟩ htr
      have hstep40 := delDesc_hoare40 (σ := σ) (X := guestCtx) guestCtx_code (fun g => s.globals.lookup g)
        s hs (fun _ _ => rfl) htr
      rw [hr] at hstepD hstep40
      refine ⟨hsplit.1 ⟨hr, hgo'⟩, ⟨hstepD.1.none_of, hstepD.2⟩, ?_⟩
      rcases hstep40.none_of with hgz | ⟨hfp', h40, -⟩
      · exact absurd (wl_of hgz) hgo'
      · unfold descMu40
        rw [hfp']
        have hsub := h40 hfpLeSp
        omega
    · intro ⟨_, _⟩
      exact hsplit.2
    · intro hne
      refine ⟨?_, hsplit.2⟩
      intro hcont
      exact hNC s hcont

/-! ## 6. Unwind loop (`/ 40` scaled measure + heap-potential amortized `HpAmort`) -/

private def uMuFast (S0 : Nat) (s : State σ) : Nat :=
  if wl s (nm "top") = 0 then 0 else (S0 - (wl s (nm "top")).toNat) / 40 + 1

private theorem delUnwindBody_hpCost {SE S0 : Nat} :
    HpAmort.HpCostP σ guestCtx (fun s => UInv SE S0 s ∧ CondTrue s delUnwindCond) delUnwindBody
      (max (1 + HpAmort.bDefHp) (1 + HpAmort.bCbHp)) := by
  have hpre : ∀ s : State σ, UInv SE S0 s → ∃ p, ptrsOf s = some p ∧ p.Ordered :=
    fun _ ⟨⟨p, hp, hord, _⟩, _⟩ => ⟨p, hp, hord⟩
  have hc : HpAmort.HpCostP σ guestCtx (fun s => UInv SE S0 s ∧ CondTrue s delUnwindCond) delUnwindBody
      (max (1 + HpAmort.bDefHp) (0 + (1 + HpAmort.bCbHp)) + 0) := by
    unfold delUnwindBody
    refine HpAmort.hpCostP_dec fun s1 _ h1 _ _ _ => ?_
    refine HpAmort.hpCostP_seq (R := fun _ => True)
      (HpAmort.hpCostP_ite
        (HpAmort.hpCostP_callRet HpAmort.def_hpCallee fun t _ ht _ _ _ => by
          rcases ht.1 with rfl; exact hpre s1 h1.1)
        (HpAmort.hpCostP_seq (R := fun t => ∃ p, ptrsOf t = some p ∧ p.Ordered)
          HpAmort.hpCostP_store
          (fun t _ ht _ => by
            rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
            repeat (first | (intro _; rcases ht.1 with rfl; exact hpre s1 h1.1) | split))
          (HpAmort.hpCostP_callRet HpAmort.cb_hpCallee fun _ _ h _ _ _ => h)))
      (fun _ _ _ _ _ => trivial) HpAmort.hpCostP_assign_local
  exact HpAmort.hpCostP_mono hc (by omega)

private theorem delUnwind_hpCostP_fast
    (hdef' : BelowSP σ guestCtx (nm "_delete_ext_finish") (fun vs _ => arg0 vs + 56 ≤ heapEnd))
    (hcb' : BelowSP σ guestCtx (nm "_collapse_branch") (fun vs _ => arg0 vs + 176 ≤ heapEnd))
    {SE S0 : Nat} :
    HpAmort.HpCostP σ guestCtx (UInv SE S0) (.while delUnwindCond delUnwindBody)
      (((scratchEnd - heapEnd) / 40 + 1 + 1) * (max (1 + HpAmort.bDefHp) (1 + HpAmort.bCbHp) + 1)) := by
  refine HpAmort.hpCostP_while (uMuFast S0) ((scratchEnd - heapEnd) / 40 + 1) (fun _ h => h) (fun _ => rfl)
    delUnwindBody_hpCost ?_ ?_ ?_
  · intro s hs ⟨hI, hc⟩ ht
    obtain ⟨T, hT, hT0⟩ := top_of_cond hc
    obtain ⟨hr, hu, -⟩ := unwind_step hdef' hcb' s hs ⟨hI, hT, hT0⟩ ht
    intro _; exact hu
  · intro s _ hI _
    unfold uMuFast
    split
    · omega
    · rename_i hne
      obtain ⟨⟨p, -, hord, hsp⟩, hS0, -, T, hT, hch⟩ := hI
      rw [wl_of hT] at hne ⊢
      obtain ⟨h1, -, -, -⟩ := chainOK_unfold hch hne
      have hhe := heapEnd_le_sp hord
      omega
  · intro k s hs ⟨hI, hc, hk⟩ ht
    obtain ⟨T, hT, hT0⟩ := top_of_cond hc
    obtain ⟨hr, hu, hm⟩ := unwind_step hdef' hcb' s hs ⟨hI, hT, hT0⟩ ht
    intro _
    obtain ⟨T', hT', hch⟩ := hI.2.2.2
    rw [hT] at hT'
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hT'
    subst hT'
    obtain ⟨h1, h2, -, -⟩ := chainOK_unfold hch hT0
    rw [← hk]
    unfold uMuFast
    rw [wl_of hT, if_neg hT0]
    rcases hm with h0 | hup
    · rw [if_pos h0]; omega
    · split <;> omega

/-! ## 7. Combined `_mpt_delete_node_body` and `_mpt_delete_node` under `DelPre64` -/

def DelPre64 (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  DelPre vs s ∧ ∃ klen : BitVec 64, vs[2]? = some (.val (.word klen)) ∧ klen.toNat ≤ 64

def delBGHpFast : Nat :=
  ((scratchEnd - heapEnd) / 40) * (bDescCont + 1) + (bDescExitHp + 1) +
    (((scratchEnd - heapEnd) / 40 + 1 + 1) * (max (1 + HpAmort.bDefHp) (1 + HpAmort.bCbHp) + 1) + 0)

def delBGFast : Nat := delBGHpFast + (heapEnd - heapBase)

private theorem delRoot_hpCostP_fast {vs : List (ValueHOL 64)} {body : ProgHOL 64}
    {callee : HolFiniteMapExact MlS (ValueHOL 64)} {rs : ShapeHOL}
    (hl : lookupCodeHOLFinite guestCtx.code.lookup (nm "_mpt_delete_node_body") vs = some (body, callee, rs)) :
    HpAmort.HpCostP σ guestCtx (fun t => t.locals = callee ∧ DelPre64 vs t) body delBGHpFast := by
  have hdef' := Spec.Mpt.Leaves.belowSP_delete_ext_finish (σ := σ) guestCtx_code MemSafe.Helpers.alignedDom_guestCtx
    Spec.Mpt.Leaves.domTop_guestCtx
  have hcb' := Spec.Mpt.Leaves.belowSP_collapse_branch (σ := σ) guestCtx_code MemSafe.Helpers.alignedDom_guestCtx
    Spec.Mpt.Leaves.domTop_guestCtx
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, Cc, D, rfl, hA, hB, hCc, hD⟩ := lookupCode_four code_mpt_delete_node_body
    (by decide) (by decide) (by decide) (by decide) (by decide) (by decide) hl
  unfold delBody delBGHpFast
  refine HpAmort.hpCostP_dec fun s _ ⟨hloc, hpre, klen0, hklen0, hkl64⟩ v0 hv0 _ => ?_
  refine HpAmort.hpCostP_dec fun s1 _ hs1 v1 hv1 _ => ?_
  subst s1
  refine HpAmort.hpCostP_dec fun s2 _ hs2 v2 hv2 _ => ?_
  subst s2
  rw [ev_cw] at hv0 hv1 hv2
  cases hv0; cases hv1; cases hv2
  obtain ⟨node, key, klen, level, hvs, ⟨p, hp0, hord⟩, Nd, hcl, hnn, hkn⟩ := hpre
  simp only [List.cons.injEq, and_true] at hvs
  obtain ⟨rfl, rfl, rfl, rfl⟩ := hvs
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq,
    ValueHOL.val.injEq, HolWordLab.word.injEq] at hklen0
  subst hklen0
  set s3 := setVarHOLFinite (nm "go") (.val (.word (BitVec.ofNat 64 1)))
    (setVarHOLFinite (nm "res") (.val (.word (BitVec.ofNat 64 0)))
      (setVarHOLFinite (nm "top") (.val (.word (BitVec.ofNat 64 0))) s))
  have hl3 : ∀ y, y ≠ nm "go" → y ≠ nm "res" → y ≠ nm "top" → s3.locals.lookup y = callee.lookup y := by
    intro y h1 h2 h3
    show (setVarHOLFinite _ _ _).locals.lookup y = _
    rw [lk_set_ne _ _ (Ne.symm h1), lk_set_ne _ _ (Ne.symm h2), lk_set_ne _ _ (Ne.symm h3), hloc]
  have hS0 : p.sp ≤ scratchEnd := hord.2.2.2.2.1
  have hI3 : DInv s.be Nd p.sp key klen s3 := by
    refine ⟨⟨⟨p, hp0, hord, le_refl _, 0, ?_, chainOK_zero _ _ _⟩, hS0, ⟨0, ?_⟩,
      by rw [hl3 _ (by decide) (by decide) (by decide)]; exact hB,
      by rw [hl3 _ (by decide) (by decide) (by decide)]; exact hCc⟩, ⟨1, lk_set_self _ _ _⟩,
      fun _ => ⟨hcl, ⟨node, by rw [hl3 _ (by decide) (by decide) (by decide)]; exact hA, hnn⟩,
        level, by rw [hl3 _ (by decide) (by decide) (by decide)]; exact hD, hkn⟩⟩
    · show (setVarHOLFinite _ _ _).locals.lookup _ = _
      rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_self]; rfl
    · show (setVarHOLFinite _ _ _).locals.lookup _ = _
      rw [lk_set_ne _ _ (by decide), lk_set_self]; rfl
  refine HpAmort.hpCostP_seq (R := fun t => ∃ SE, UInv SE p.sp t)
    (HpAmort.hpCostP_pre (delDesc_hpCostP_fast64 (be0 := s.be) (Nd := Nd) (S0 := p.sp) (K := key) hkl64)
      fun t _ ht => by subst ht; exact ⟨hI3, rfl⟩) ?_ ?_
  · refine hoare_pre (hoare_post (desc_loop (be0 := s.be) (S0 := p.sp) (K := key) (KL := klen)
        guestCtx_code MemSafe.nullSafe_guestCtx (MemSafe.allocSpec_scratch_alloc guestCtx_code) hcb')
      fun r t _ _ h hr => uinv_of_dinv (h hr)) fun t _ ht => by subst ht; exact ⟨hI3, rfl⟩
  · refine HpAmort.hpCostP_seq (R := fun _ => True)
      (fun t ht ⟨SE, hSE⟩ hgt => delUnwind_hpCostP_fast (SE := SE) (S0 := p.sp) hdef' hcb' t ht hSE hgt)
      (fun _ _ _ _ _ => trivial) HpAmort.hpCostP_return

theorem delRoot_hp_fast : HpAmort.HpCalleeP σ guestCtx (nm "_mpt_delete_node_body") DelPre64 delBGHpFast :=
  fun _ _ _ _ hl s hs hloc hpre _ hres hg => delRoot_hpCostP_fast hl s hs ⟨hloc, hpre⟩ (by rw [hres]; exact hg)

theorem delRoot_fast : Inv.CalleeCostP σ guestCtx (nm "_mpt_delete_node_body") DelPre64 delBGFast := by
  intro vs body callee rs hl
  unfold delBGFast
  exact HpAmort.hpCostP_to_costP (delRoot_hpCostP_fast hl) fun s ⟨_, ⟨_, _, _, _, _, ⟨p, hp, hord⟩, _⟩, _⟩ =>
    HpAmort.hpPot_le hp hord

def dnBFast : Nat := 1 + 0 + ((1 + delBGFast + (1 + 0 + 0 + 0)) + ((1 + 0 + 0) + 0))

theorem mpt_delete_node_costP_fast :
    Inv.CalleeCostP σ guestCtx (nm "_mpt_delete_node") DelPre64 dnBFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, hbind⟩ := MemSafe.lookupCode_gen code_dn hl
  unfold dnBody dnBFast
  refine Band.costP_decCall (Pre := fun _ _ => True)
    (Inv.calleeCostP_of_calleeCost (MemSafe.Wire.calleeCost_guest rfl)) (fun _ _ _ _ _ _ => trivial)
    ((MemSafe.markSpec'_scratch_mark guestCtx_code).and (MemSafe.funSpec_be' _)) ?_
  rintro s _ ⟨hloc, hdel, klen0, hklen0, hkl64⟩ vs0 hvs0 callee0 vm st ⟨hR, hbe⟩ _ _
  rw [evs_nil] at hvs0
  cases hvs0
  obtain ⟨hm, hg, -⟩ := hR (by simp [Good]) rfl
  have hdel' : DelPre vs st := delPre_congr hm hg hbe hdel
  obtain ⟨a, b, c, d, rfl, -⟩ := id hdel
  have hA := (hbind 0 (by decide) (by simp)).1
  have hB := (hbind 1 (by decide) (by simp)).1
  have hC := (hbind 2 (by decide) (by simp)).1
  have hD := (hbind 3 (by decide) (by simp)).1
  refine Inv.costP_dec fun s1 _ hs1 v0 _ _ => ?_
  subst hs1
  refine Inv.costP_dec fun s2 _ hs2 v1 _ _ => ?_
  subst hs2
  have hl3 : ∀ y, nm "res" ≠ y → nm "e" ≠ y → nm "mark" ≠ y →
      (setVarHOLFinite (nm "res") v1 (setVarHOLFinite (nm "e") v0
        (setVarHOLFinite (nm "mark") vm { st with locals := s.locals }))).locals.lookup y =
        callee.lookup y := by
    intro y h1 h2 h3
    rw [lk_set_ne _ _ h1, lk_set_ne _ _ h2, lk_set_ne _ _ h3]
    exact congrArg (fun l => l.lookup y) hloc
  refine Inv.costP_seq (R := fun _ => True)
    (Inv.costP_call (Bh := 1 + 0 + 0 + 0) delRoot_fast ?_ ?_) (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_seq (cost_call (MemSafe.Wire.calleeCost_guest rfl)
      (by intro _ _ _ _ h; cases h)) (cost_return _)))
  · rintro t _ rfl vs' hvs' callee'
    rw [evs_cons (by rw [ev_lv, hl3 _ (by decide) (by decide) (by decide)]; exact hA)
      (evs_cons (by rw [ev_lv, hl3 _ (by decide) (by decide) (by decide)]; exact hB)
        (evs_cons (by rw [ev_lv, hl3 _ (by decide) (by decide) (by decide)]; exact hC)
          (evs_cons (by rw [ev_lv, hl3 _ (by decide) (by decide) (by decide)]; exact hD) evs_nil)))] at hvs'
    cases hvs'
    exact ⟨delPre_congr rfl rfl rfl hdel', klen0, hklen0, hkl64⟩
  · intro r hid hv hp hinfo
    simp only [Option.some.injEq, Prod.mk.injEq] at hinfo
    obtain ⟨-, rfl, rfl, rfl⟩ := hinfo
    exact Band.cost_relRaise (MemSafe.Wire.calleeCost_guest (f := nm "scratch_release") (B := 0) rfl)

#eval ("dnBFast", dnBFast)
#print axioms mpt_delete_node_costP_fast

end InitECandidate.Solver.Band2.DeleteNodeFast
