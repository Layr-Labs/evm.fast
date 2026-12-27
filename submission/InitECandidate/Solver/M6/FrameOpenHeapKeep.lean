import InitECandidate.Solver.MemSafe.Frames.OpenSpec
import InitECandidate.Solver.MemSafe.Frames.Push
import InitECandidate.Solver.MemSafe.HtabEntries.LstNewScratchL
import InitECandidate.Solver.AuthorizationWork.AuthorizationBothPmc
import InitECandidate.Solver.MemSafe.Ptx.PtAdopt

/-!
# Preserving `te[152] ≤ 2144` from `process_message_call` into `depth0_prepare` (`M6/FrameOpenHeapKeep.lean`)

Provides two clean, zero-upstream-rebuild tools:
1. **`frame_open_allocKeep`**: `frame_open(msg, kind)` only writes freshly allocated scratch / frame
   memory (`¬ p0.Allocated a.toNat`), so every allocated cell at entry — including `msg + 8` (`MSG_TE`)
   and `te + 152` (`TE_AUTHS_N`) — is preserved byte-for-byte!
2. **`AuthPre2144 msg s`**: ghost typing `Γv` in which `msg` is typed as `tACC` (all-`.prot`, plain,
   heap, outside `guestSt`) alongside `te : tTE` (slot 19 `.prot`, outside `guestSt`) and `BufOK` for
   `msg[32]` (`20` bytes), together with `(fld s.memory (fld s.memory msg 8) 152).toNat ≤ 2144`.
   Preserved across `alloc(96)`, `memzero(out, 96)`, all `StSum ... guestSt` calls
   (`account_deployable`, `destroy_storage`, `mark_account_created`, `increment_nonce`),
   and `state_snapshot()`.
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedVariables false
set_option linter.unusedSectionVars false

namespace InitECandidate.Solver.M6.FrameOpenHeapKeep
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Helpers
open InitECandidate.Solver.MemSafe.HtabEntries

variable {σ : Type}
local notation "HJ" => (Hooks.guestHooksR (σ := σ))

/-! ## 1. `AllocKeepG` predicate & combinators -/

/-- Monotone allocator pointers, every cell allocated in `p0` unchanged, and every global other than
`scratch_ptr` / `frame_mem_ptr` unchanged. -/
def AllocKeepG (p0 : Ptrs) (s0 t : State σ) : Prop :=
  ∃ p, ptrsOf t = some p ∧ p.Ordered ∧ p0.Mono p ∧
    (∀ a : BitVec 64, p0.Allocated a.toNat → t.memory a = s0.memory a) ∧
    (∀ g, g ≠ gScratch → g ≠ gFrame → t.globals.lookup g = s0.globals.lookup g)

theorem allocKeepG_refl {p0 : Ptrs} {s0 : State σ} (hp : ptrsOf s0 = some p0) (hord : p0.Ordered) :
    AllocKeepG p0 s0 s0 :=
  ⟨p0, hp, hord, Frames.mono_refl p0, fun _ _ => rfl, fun _ _ _ => rfl⟩

theorem allocKeepG_loc {p0 : Ptrs} {s0 t : State σ} (h : AllocKeepG p0 s0 t) (l : Locs) (c : Nat) :
    AllocKeepG p0 s0 { t with locals := l, clock := c } := by
  obtain ⟨p, hp, hord, hmo, hmem, hgl⟩ := h
  exact ⟨p, (ptrsOf_congr rfl).trans hp, hord, hmo, hmem, hgl⟩

theorem allocKeepG_trans {p0 p1 : Ptrs} {s0 s1 t : State σ}
    (h1 : AllocKeepG p0 s0 s1) (hp1 : ptrsOf s1 = some p1) (h2 : AllocKeepG p1 s1 t) :
    AllocKeepG p0 s0 t := by
  obtain ⟨p1', hp1', -, hmo1, hmem1, hgl1⟩ := h1
  have hp_eq : p1' = p1 := Option.some.inj (hp1'.symm.trans hp1)
  subst hp_eq
  obtain ⟨p2, hp2, hord2, hmo2, hmem2, hgl2⟩ := h2
  exact ⟨p2, hp2, hord2, Frames.mono_trans hmo1 hmo2,
    fun a ha => (hmem2 a (HtabEntries.allocated_mono hmo1 ha)).trans (hmem1 a ha),
    fun g hgs hgf => (hgl2 g hgs hgf).trans (hgl1 g hgs hgf)⟩

theorem allocKeepG_gword {p0 : Ptrs} {s0 t : State σ} (h : AllocKeepG p0 s0 t)
    {g : MlS} (h1 : g ≠ gScratch) (h2 : g ≠ gFrame) {w : BitVec 64} (hg : gword s0 g = some w) :
    gword t g = some w := by
  obtain ⟨-, -, -, -, -, hgl⟩ := h
  unfold gword at hg ⊢
  rw [hgl g h1 h2]
  exact hg

/-- A fresh 8-aligned block `[B, B + sz)` disjoint from `p0.Allocated`. -/
def FreshBlk (p0 : Ptrs) (B : BitVec 64) (sz : Nat) : Prop :=
  B.toNat % 8 = 0 ∧ B.toNat + sz ≤ scratchEnd ∧
    ∀ a, B.toNat ≤ a → a < B.toNat + sz → ¬ p0.Allocated a

private theorem freshBlk_lt64 {p0 : Ptrs} {B : BitVec 64} {sz : Nat} (h : FreshBlk p0 B sz) :
    B.toNat + sz < 2 ^ 64 := by
  have h1 : scratchEnd < 2 ^ 64 := by decide
  have h2 := h.2.1
  omega

private theorem allocKeepG_mem {p0 : Ptrs} {s0 t : State σ} (h : AllocKeepG p0 s0 t) :
    ∀ a : BitVec 64, p0.Allocated a.toNat → t.memory a = s0.memory a := by
  obtain ⟨-, -, -, -, hmem, -⟩ := h
  exact hmem

private theorem allocKeepG_updW {p0 : Ptrs} {s0 u : State σ} {B : BitVec 64} {hw : HolWordLab 64} {sz k : Nat}
    (hak : AllocKeepG p0 s0 u) (hfb : FreshBlk p0 B sz) (hk : k < sz) :
    AllocKeepG p0 s0 { u with memory := fun a => if a = B + BitVec.ofNat 64 k then hw else u.memory a } := by
  obtain ⟨p, hp, hord, hmo, hmem, hgl⟩ := hak
  have hlt := freshBlk_lt64 hfb
  refine ⟨p, hp, hord, hmo, fun a ha => ?_, hgl⟩
  have hne : a ≠ B + BitVec.ofNat 64 k := by
    intro heq
    have hto : (B + BitVec.ofNat 64 k).toNat = B.toNat + k := by
      rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega),
          Nat.mod_eq_of_lt (by omega)]
    rw [heq, hto] at ha
    exact hfb.2.2 (B.toNat + k) (by omega) (by omega) ha
  dsimp only
  rw [if_neg hne]
  exact hmem a ha

private theorem allocKeepG_upd {p0 : Ptrs} {s0 u : State σ} {B w : BitVec 64} {sz k : Nat}
    (hak : AllocKeepG p0 s0 u) (hfb : FreshBlk p0 B sz) (hk : k < sz) :
    AllocKeepG p0 s0 { u with memory := upd u.memory (B + BitVec.ofNat 64 k) w } :=
  allocKeepG_updW (hw := .word w) hak hfb hk

private theorem ev_ldL_val {s : State σ} {x : String} {k : Nat} {v : ValueHOL 64}
    (hv : ev s (ldL x k) = some v) : ∃ hw, v = .val hw := by
  unfold ldL ev at hv
  simp only [evalHOLExact] at hv
  split at hv
  · split at hv
    · simp only [memLoadHOLExact, memLoadHOL] at hv
      split at hv
      · simp only [Option.some.injEq] at hv; subst hv; exact ⟨_, rfl⟩
      · cases hv
    · cases hv
  · cases hv

private theorem ev_mul_word {s : State σ} {a b : ExpHOL 64} {v : ValueHOL 64}
    (hv : ev s (.panop .mul [a, b]) = some v) : ∃ w, v = .val (.word w) := by
  unfold ev at hv
  simp only [evalHOLExact] at hv
  split at hv
  · split at hv
    · simp only [Option.map_eq_some_iff] at hv
      obtain ⟨w, -, rfl⟩ := hv
      exact ⟨w, rfl⟩
    · cases hv
  · cases hv

private theorem ev_gv_word {s : State σ} {g : MlS} {w : BitVec 64} (hg : gword s g = some w)
    {v : ValueHOL 64} (hv : ev s (gv g) = some v) : ∃ x, v = .val (.word x) := by
  have : ev s (gv g) = some (.val (.word w)) := gword_some hg
  rw [this] at hv
  cases hv
  exact ⟨w, rfl⟩

private theorem ev_lv_word {s : State σ} {x : MlS} {w : BitVec 64}
    (hx : s.locals.lookup x = some (.val (.word w)))
    {v : ValueHOL 64} (hv : ev s (lv x) = some v) : ∃ y, v = .val (.word y) := by
  rw [ev_lv_eq hx] at hv
  cases hv
  exact ⟨w, rfl⟩

private theorem ev_cw_word {s : State σ} {c : Nat} {v : ValueHOL 64}
    (hv : ev s (cw c) = some v) : ∃ y, v = .val (.word y) := by
  rw [ev_cw] at hv
  cases hv
  exact ⟨_, rfl⟩

private theorem hoareG_stL_akgV {p0 : Ptrs} {s0 : State σ} {x : String} {B : BitVec 64} {sz k : Nat}
    {e : ExpHOL 64} (hfb : FreshBlk p0 B sz) (hk : k < sz)
    (P : State σ → Prop)
    (hB : ∀ u, P u → u.locals.lookup (nm x) = some (.val (.word B)))
    (hAK : ∀ u, P u → AllocKeepG p0 s0 u)
    (hW : ∀ u v, P u → ev u e = some v → ∃ hw, v = .val hw)
    (hP : ∀ u, P u → ∀ hw : HolWordLab 64,
      P { u with memory := fun a => if a = B + BitVec.ofNat 64 k then hw else u.memory a }) :
    HoareG σ guestCtx P (stL x k e) (fun r t => r = none ∧ P t) := by
  refine hoareG_store fun s _ hp w v mem hw hv hmem => ?_
  obtain ⟨y, z, hy, hz, rfl⟩ := ev_add2_inv hw
  rw [ev_cw] at hz; cases hz
  have hBB : y = B := by
    have := (hB s hp).symm.trans hy
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at this
    exact this.symm
  subst hBB
  obtain ⟨hwv, rfl⟩ := hW s v hp hv
  simp only [flattenHOL] at hmem
  obtain ⟨-, rfl⟩ := stores_one hmem
  exact ⟨rfl, hP s hp hwv⟩

private theorem hoareG_stL_akg {p0 : Ptrs} {s0 : State σ} {x : String} {B : BitVec 64} {sz k : Nat}
    {e : ExpHOL 64} (hfb : FreshBlk p0 B sz) (hk : k < sz)
    (P : State σ → Prop)
    (hB : ∀ u, P u → u.locals.lookup (nm x) = some (.val (.word B)))
    (hAK : ∀ u, P u → AllocKeepG p0 s0 u)
    (hW : ∀ u v, P u → ev u e = some v → ∃ hw, v = .val hw)
    (hP : ∀ u, P u → ∀ hw : HolWordLab 64,
      P { u with memory := fun a => if a = B + BitVec.ofNat 64 k then hw else u.memory a }) :
    HoareG σ guestCtx P (stL x k e) (fun r t => r = none ∧ P t) :=
  hoareG_stL_akgV hfb hk P hB hAK hW hP

private theorem hoareG_seq_none {P R : State σ → Prop} {Q : Option (PanSemResultExact 64) → State σ → Prop}
    {a b : ProgHOL 64}
    (ha : HoareG σ guestCtx P a (fun r t => r = none ∧ R t))
    (hb : HoareG σ guestCtx R b Q) :
    HoareG σ guestCtx P (.seq a b) Q := by
  intro s hs hp hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  cases h1 : evaluateHOLFiniteState s a with
  | mk r1 t1 =>
    dsimp only
    cases r1 with
    | none =>
      intro hg2
      have h1' := ha s hs hp (by rw [h1]; simp [Good])
      rw [h1] at h1'; dsimp only at h1'
      exact hb t1 (by have := inCtx_eval hs a; rw [h1] at this; exact this) h1'.2 hg2
    | some rv =>
      intro hg1
      have h1' := ha s hs hp (by rw [h1]; exact hg1)
      rw [h1] at h1'; dsimp only at h1'
      cases h1'.1

/-! ## 2. Leaf `AllocKeepG` specs -/

private def hcBody : ProgHOL 64 := .return (.load .one (.op .add [lv (nm "t"), cw 24]))

private theorem entry_htab_count : fnEntry Guest.Software.guestFn_htab_count =
    (nm "htab_count", [(nm "t", .one)], hcBody, .one) := by
  conv => lhs; cbv
  conv => rhs; cbv
  all_goals rfl

private theorem code_htab_count :
    guestCode (nm "htab_count") = some ([(nm "t", .one)], hcBody, .one) :=
  code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 141) (by decide)) ⟨_, rfl⟩
    entry_htab_count

theorem htab_count_mw_gw :
    FunSpec σ guestCtx (nm "htab_count") (fun _ s r t => Good (some r) →
      t.memory = s.memory ∧ t.globals = s.globals) := by
  refine funSpec_of_hoareG fun vs body callee rs hl s0 _ _ => ?_
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, _, rfl, -, -⟩ := lookupCode_one code_htab_count hl
  exact hoareG_return fun u _ hu _ _ _ h => by subst hu; cases h; exact ⟨rfl, rfl⟩

theorem compute_jumpdests_akg :
    FunSpec σ guestCtx (nm "compute_jumpdests") (fun vs s r t => Good (some r) →
      ∀ code N p0, vs = [.val (.word code), .val (.word N)] →
        ptrsOf s = some p0 → p0.Ordered → N.toNat + 63 < 2 ^ 64 →
        AllocKeepG p0 s t) := by
  intro vs body callee rs hl s0 hs0 hloc r hr hg code N p0 hvs hp0 hord hN
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, hAB, -, -, -, hB⟩ := lookupCode_two code_compute_jumpdests (by decide) hl
  rw [hvs] at hAB
  simp only [List.cons.injEq, and_true] at hAB
  obtain ⟨rfl, rfl⟩ := hAB
  have hn : s0.locals.lookup nN = some (.val (.word N)) := by rw [hloc]; exact hB
  have hjd := hoareG_jd (σ := σ) (X := guestCtx) guestCtx_code alignedDom_guestCtx hp0 hord hN hn s0 hs0 rfl
    (by rw [hr]; exact hg)
  rw [hr] at hjd
  obtain ⟨p', hp', hord', hmo', hgl', hmod⟩ := hjd
  exact ⟨p', hp', hord', hmo', fun a ha => hmod a (fun h => h ha),
    fun g hgs _ => hgl' g hgs⟩

theorem htab_new_scratch_akg :
    FunSpec σ guestCtx (nm "htab_new_scratch") (fun vs s r t => Good (some r) →
      ∀ p0, vs = [.val (.word 20), .val (.word 4)] →
        ptrsOf s = some p0 → p0.Ordered →
        ∀ v, r = .returned v → AllocKeepG p0 s t) := by
  intro vs body callee rs hl s0 hs0 hloc r hr hg p0 hvs hp0 hord v hv
  have hns := funSpec_htab_new_scratch (σ := σ) (X := guestCtx) guestCtx_code vs body callee rs hl
    s0 hs0 hloc r hr 20 4 p0 hvs hp0 hord (by decide) (by decide) (by decide) v hv
  obtain ⟨T, p', -, -, -, -, -, hp', hord', hmo', hreg, hmod, hgl⟩ := hns
  refine ⟨p', hp', hord', hmo', fun a ha => hmod a fun hin => ?_, fun g hgs _ => hgl g hgs⟩
  exact (hreg a (Or.inl hin)).2.2.1 ha

theorem lst_new_scratch_akg :
    FunSpec σ guestCtx (nm "lst_new_scratch") (fun vs s r t => Good (some r) →
      ∀ p0, ptrsOf s = some p0 → p0.Ordered → AllocKeepG p0 s t) := by
  intro vs body callee rs hl s0 hs0 hloc r hr hg p0 hp0 hord
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, hshA, hshB, hA, hB⟩ :=
    lookupCode_two code_lst_new_scratchL (by decide) hl
  obtain ⟨esz, rfl⟩ := val_of_shapeEq_one hshA
  obtain ⟨cap, rfl⟩ := val_of_shapeEq_one hshB
  have hE : s0.locals.lookup (nm "esz") = some (.val (.word esz)) := by rw [hloc]; exact hA
  have hC : s0.locals.lookup (nm "cap") = some (.val (.word cap)) := by rw [hloc]; exact hB
  have hmain : HoareG σ guestCtx (fun t => t = s0) lnsBody (fun _ t => AllocKeepG p0 s0 t) := by
    unfold lnsBody
    refine hoareG_decCall (allocSpec_scratch_alloc guestCtx_code) ?_
      (fun s _ hs vs1 hvs1 _ _ _ hR _ habn => by
        subst s
        rw [evs_cons (ev_cw _ 24) evs_nil] at hvs1; cases hvs1
        obtain ⟨hm, hgl, p1, hp1, hord1, hmo1, -⟩ :=
          hR (good_of_abn habn) _ p0 rfl ((ptrsOf_congr rfl).trans hp0) hord
        exact allocKeepG_loc ⟨p1, hp1, hord1, hmo1, fun a _ => by rw [hm],
          fun g hgs _ => hgl g hgs⟩ _ _)
    intro s _ hs vs1 hvs1 cal1 v1 st1 hR _ hsh1
    subst s
    rw [evs_cons (ev_cw _ 24) evs_nil] at hvs1; cases hvs1
    obtain ⟨hm1, hgl1, p1, hp1, hord1, hmo1, hret1⟩ :=
      hR (by simp [Good]) _ p0 rfl ((ptrsOf_congr rfl).trans hp0) hord
    obtain ⟨l, rfl, hl8, hlive1, hna1⟩ := hret1 _ rfl
    have h24 : (BitVec.ofNat 64 24).toNat = 24 := rfl
    rw [h24] at hlive1 hna1
    dsimp only [Region.Live] at hlive1
    have hfl : FreshBlk p0 l 24 := ⟨hl8, hlive1.2, hna1⟩
    have hak1 : AllocKeepG p0 s0 st1 :=
      ⟨p1, hp1, hord1, hmo1, fun a _ => by rw [hm1]; rfl, fun g hgs _ => hgl1 g hgs⟩
    let s1 := setVarHOLFinite (nm "l") (.val (.word l)) { st1 with locals := s0.locals }
    have hp1s : ptrsOf s1 = some p1 := (ptrsOf_congr rfl).trans hp1
    have hC1 : s1.locals.lookup (nm "cap") = some (.val (.word cap)) :=
      (lk_set_ne _ _ (by decide)).trans hC
    have hL1 : s1.locals.lookup (nm "l") = some (.val (.word l)) := lk_set_self _ _ _
    refine hoareG_conseq (Q := fun _ t => AllocKeepG p0 s0 t) ?_ (fun _ _ h => h)
      (fun _ _ _ _ h => allocKeepG_loc h _ _)
    refine hoareG_decCall (allocSpec_scratch_alloc guestCtx_code) ?_
      (fun t _ ht vs2 hvs2 cal2 r2 st2 hR2 _ habn => by
        subst t
        obtain ⟨v, vs', rfl, hv, h'⟩ := evs_cons_inv hvs2
        rw [evs_nil] at h'; cases h'
        obtain ⟨n2, rfl⟩ := ev_mul_word hv
        obtain ⟨hm2, hgl2, p2, hp2, hord2, hmo2, -⟩ :=
          hR2 (good_of_abn habn) _ p1 rfl ((ptrsOf_congr rfl).trans hp1s) hord1
        exact allocKeepG_loc (allocKeepG_trans (allocKeepG_loc hak1 _ _) hp1s
          ⟨p2, hp2, hord2, hmo2, fun a _ => by rw [hm2]; rfl, fun g hgs _ => hgl2 g hgs⟩) _ _)
    intro t _ ht vs2 hvs2 cal2 v2 st2 hR2 _ hsh2
    subst t
    obtain ⟨v, vs', rfl, hv, h'⟩ := evs_cons_inv hvs2
    rw [evs_nil] at h'; cases h'
    obtain ⟨n2, rfl⟩ := ev_mul_word hv
    obtain ⟨hm2, hgl2, p2, hp2, hord2, hmo2, hret2⟩ :=
      hR2 (by simp [Good]) _ p1 rfl ((ptrsOf_congr rfl).trans hp1s) hord1
    obtain ⟨pv, rfl⟩ := val_of_shapeEq_one' hsh2
    have hak2 : AllocKeepG p0 s0 st2 :=
      allocKeepG_trans (allocKeepG_loc hak1 _ _) hp1s
        ⟨p2, hp2, hord2, hmo2, fun a _ => by rw [hm2]; rfl, fun g hgs _ => hgl2 g hgs⟩
    let s2 := setVarHOLFinite (nm "p") (.val (.word pv)) { st2 with locals := s1.locals }
    have hL2 : s2.locals.lookup (nm "l") = some (.val (.word l)) :=
      (lk_set_ne _ _ (by decide)).trans hL1
    have hC2 : s2.locals.lookup (nm "cap") = some (.val (.word cap)) :=
      (lk_set_ne _ _ (by decide)).trans hC1
    have hP2 : s2.locals.lookup (nm "p") = some (.val (.word pv)) := lk_set_self _ _ _
    let Inv (u : State σ) : Prop :=
      AllocKeepG p0 s0 u ∧ u.locals.lookup (nm "l") = some (.val (.word l)) ∧
      u.locals.lookup (nm "p") = some (.val (.word pv)) ∧
      u.locals.lookup (nm "cap") = some (.val (.word cap))
    refine hoareG_conseq (P := Inv) (Q := fun _ t => AllocKeepG p0 s0 t) ?_
      (fun u _ hu => by subst u; exact ⟨allocKeepG_loc hak2 _ _, hL2, hP2, hC2⟩)
      (fun _ _ _ _ h => allocKeepG_loc h _ _)
    have hs1 : HoareG σ guestCtx Inv (lpSt 0 (lv (nm "p"))) (fun r t => r = none ∧ Inv t) :=
      hoareG_stL_akg hfl (by decide) Inv (fun _ h => h.2.1) (fun _ h => h.1)
        (fun u _ h hv => let ⟨w, hw⟩ := ev_lv_word h.2.2.1 hv; ⟨.word w, hw⟩)
        (fun u h hw => ⟨allocKeepG_updW h.1 hfl (by decide), h.2.1, h.2.2.1, h.2.2.2⟩)
    have hs2 : HoareG σ guestCtx Inv (lpSt 8 (cw 0)) (fun r t => r = none ∧ Inv t) :=
      hoareG_stL_akg hfl (by decide) Inv (fun _ h => h.2.1) (fun _ h => h.1)
        (fun _ _ _ hv => let ⟨w, hw⟩ := ev_cw_word hv; ⟨.word w, hw⟩)
        (fun u h hw => ⟨allocKeepG_updW h.1 hfl (by decide), h.2.1, h.2.2.1, h.2.2.2⟩)
    have hs3 : HoareG σ guestCtx Inv (lpSt 16 (lv (nm "cap"))) (fun r t => r = none ∧ Inv t) :=
      hoareG_stL_akg hfl (by decide) Inv (fun _ h => h.2.1) (fun _ h => h.1)
        (fun u _ h hv => let ⟨w, hw⟩ := ev_lv_word h.2.2.2 hv; ⟨.word w, hw⟩)
        (fun u h hw => ⟨allocKeepG_updW h.1 hfl (by decide), h.2.1, h.2.2.1, h.2.2.2⟩)
    exact hoareG_seq_none hs1 (hoareG_seq_none hs2 (hoareG_seq_none hs3
      (hoareG_return fun u _ h _ _ => allocKeepG_loc h.1 _ _)))
  have hres := hmain s0 hs0 rfl (by rw [hr]; exact hg)
  rw [hr] at hres
  exact hres

private theorem memzero_akg_step {p0 : Ptrs} {s0 u0 : State σ} {B : BitVec 64} {sz : Nat}
    {x : String} (hfb : FreshBlk p0 B sz) (hsz64 : sz < 2 ^ 64)
    (hak : AllocKeepG p0 s0 u0) (hx : u0.locals.lookup (nm x) = some (.val (.word B))) :
    HoareG σ guestCtx (fun t => t = u0) (callD (nm "memzero") [lv (nm x), cw sz])
      (fun r t => (r = none ∧ AllocKeepG p0 s0 t ∧ t.locals = u0.locals) ∨
        (r ≠ none ∧ AllocKeepG p0 s0 t)) := by
  refine hoareG_callD (foot_memzero (σ := σ) (X := guestCtx) guestCtx_code alignedDom_guestCtx) ?_ ?_
  · intro s _ hs vs hvs cal v st hR _
    subst s
    rw [evs_cons (ev_lv_eq hx) (evs_cons (ev_cw _ sz) evs_nil)] at hvs; cases hvs
    have hszN : (BitVec.ofNat 64 sz).toNat = sz := by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt hsz64]
    have hpre : BufPre 0 1 [.val (.word B), .val (.word (BitVec.ofNat 64 sz))] :=
      ⟨B, BitVec.ofNat 64 sz, rfl, rfl, Or.inr (by rw [hszN]; exact hfb.2.1)⟩
    obtain ⟨hgl, hmod⟩ := hR (by simp [Good]) hpre
    obtain ⟨p1, hp1, hord1, hmo1, hmem1, hgl1⟩ := hak
    have hak' : AllocKeepG p0 s0 st := by
      refine ⟨p1, (ptrsOf_congr hgl).trans hp1, hord1, hmo1, fun a ha => ?_,
        fun g h1 h2 => by rw [hgl]; exact hgl1 g h1 h2⟩
      have hna : ¬ BufR 0 1 [.val (.word B), .val (.word (BitVec.ofNat 64 sz))] a := by
        rintro ⟨D', N', hD, hN, ha8, hlo, hhi⟩
        simp only [argW, List.getElem?_cons_zero, List.getElem?_cons_succ] at hD hN
        cases hD; cases hN
        rw [hszN] at hhi
        have hle : B.toNat ≤ a.toNat := by have := hfb.1; omega
        exact hfb.2.2 a.toNat hle hhi ha
      exact (hmod a hna).trans (hmem1 a ha)
    exact Or.inl ⟨rfl, allocKeepG_loc hak' _ _, rfl⟩
  · intro s _ hs vs hvs cal r st hR _ habn
    subst s
    rw [evs_cons (ev_lv_eq hx) (evs_cons (ev_cw _ sz) evs_nil)] at hvs; cases hvs
    have hszN : (BitVec.ofNat 64 sz).toNat = sz := by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt hsz64]
    have hpre : BufPre 0 1 [.val (.word B), .val (.word (BitVec.ofNat 64 sz))] :=
      ⟨B, BitVec.ofNat 64 sz, rfl, rfl, Or.inr (by rw [hszN]; exact hfb.2.1)⟩
    obtain ⟨hgl, hmod⟩ := hR (good_of_abn habn) hpre
    obtain ⟨p1, hp1, hord1, hmo1, hmem1, hgl1⟩ := hak
    have hak' : AllocKeepG p0 s0 st := by
      refine ⟨p1, (ptrsOf_congr hgl).trans hp1, hord1, hmo1, fun a ha => ?_,
        fun g h1 h2 => by rw [hgl]; exact hgl1 g h1 h2⟩
      have hna : ¬ BufR 0 1 [.val (.word B), .val (.word (BitVec.ofNat 64 sz))] a := by
        rintro ⟨D', N', hD, hN, ha8, hlo, hhi⟩
        simp only [argW, List.getElem?_cons_zero, List.getElem?_cons_succ] at hD hN
        cases hD; cases hN
        rw [hszN] at hhi
        have hle : B.toNat ≤ a.toNat := by have := hfb.1; omega
        exact hfb.2.2 a.toNat hle hhi ha
      exact (hmod a hna).trans (hmem1 a ha)
    exact Or.inr ⟨by simp, allocKeepG_loc hak' _ _⟩

/-! ## 3. `frame_new` and `frame_open` preserve every allocated byte -/

private theorem hoareG_seq_akg_na {p0 : Ptrs} {s0 : State σ} {P R : State σ → Prop}
    {a b : ProgHOL 64}
    (ha : HoareG σ guestCtx P a (fun r t => (r = none ∧ R t) ∨ (r ≠ none ∧ AllocKeepG p0 s0 t)))
    (hb : HoareG σ guestCtx R b (fun r t => ∀ rr, r = some rr → ¬ Abortive rr → AllocKeepG p0 s0 t)) :
    HoareG σ guestCtx P (.seq a b) (fun r t => ∀ rr, r = some rr → ¬ Abortive rr → AllocKeepG p0 s0 t) := by
  intro s hs hp hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  cases h1 : evaluateHOLFiniteState s a with
  | mk r1 t1 =>
    dsimp only
    cases r1 with
    | none =>
      intro hg2
      have h1' := ha s hs hp (by rw [h1]; simp [Good])
      rw [h1] at h1'; dsimp only at h1'
      rcases h1' with ⟨-, hR⟩ | ⟨hne, -⟩
      · exact hb t1 (by have := inCtx_eval hs a; rw [h1] at this; exact this) hR hg2
      · exact absurd rfl hne
    | some rv =>
      intro hg1 rr hrr _
      have h1' := ha s hs hp (by rw [h1]; exact hg1)
      rw [h1] at h1'; dsimp only at h1'
      rcases h1' with ⟨h, -⟩ | ⟨-, hak⟩
      · cases h
      · exact hak

private theorem allocKeepG_of_eq {p0 : Ptrs} {s0 u t : State σ}
    (hak : AllocKeepG p0 s0 u) (hm : t.memory = u.memory) (hgl : t.globals = u.globals) :
    AllocKeepG p0 s0 t := by
  obtain ⟨p, hp, hord, hmo, hmem, hgv⟩ := hak
  exact ⟨p, (ptrsOf_congr hgl).trans hp, hord, hmo,
    fun a ha => by rw [hm]; exact hmem a ha,
    fun g h1 h2 => by rw [hgl]; exact hgv g h1 h2⟩

private theorem hoareG_callA_hc {p0 : Ptrs} {s0 : State σ} {x : MlS} {args : List (ExpHOL 64)}
    {P : State σ → Prop}
    (hAK : ∀ u, P u → AllocKeepG p0 s0 u)
    (hP : ∀ u t w, P u → t.memory = u.memory → t.globals = u.globals → t.locals = u.locals →
      P (setVarHOLFinite x (.val (.word w)) t)) :
    HoareG σ guestCtx P (.call (some (some (.local, x), none)) (nm "htab_count") args)
      (fun r t => (r = none ∧ P t) ∨ (r ≠ none ∧ AllocKeepG p0 s0 t)) := by
  intro s hs hp hg
  revert hg
  rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  split; · intro hg; simp [Good] at hg
  rename_i vs hvs
  split; · intro hg; simp [Good] at hg
  rename_i body callee rs hlk
  have hlkX : lookupCodeHOLFinite guestCtx.code.lookup (nm "htab_count") vs = some (body, callee, rs) := by
    rw [← hs.1]; exact hlk
  split; · intro hg; simp [Good] at hg
  cases hcall : evaluateHOLFiniteState (callEntryStateHOLFinite s callee) body with
  | mk r1 st =>
    try dsimp only
    cases r1 with
    | none => intro hg; simp [Good] at hg
    | some rv =>
      cases rv with
      | returned v =>
        dsimp only; split; swap; · intro hg; simp [Good] at hg
        rename_i hsh
        split; swap; · intro hg; simp [Good] at hg
        intro _
        obtain ⟨hm, hgl⟩ := htab_count_mw_gw vs body callee rs hlkX (callEntryStateHOLFinite s callee)
          (entry_inCtx hs callee) rfl (.returned v) (by rw [hcall]) (by simp [Good])
        rw [hcall] at hm hgl; dsimp only at hm hgl
        rw [guestCtx_code] at hlkX
        obtain ⟨-, rfl, -, -, -, -⟩ := lookupCode_one code_htab_count hlkX
        obtain ⟨w, rfl⟩ := val_of_shapeEq_one' hsh
        exact Or.inl ⟨rfl, hP s { st with locals := s.locals } w hp hm hgl rfl⟩
      | exception eid ev =>
        intro hg
        obtain ⟨hm, hgl⟩ := htab_count_mw_gw vs body callee rs hlkX (callEntryStateHOLFinite s callee)
          (entry_inCtx hs callee) rfl (.exception eid ev) (by rw [hcall]) hg
        rw [hcall] at hm hgl; dsimp only at hm hgl
        exact Or.inr ⟨by simp, allocKeepG_of_eq (hAK s hp) hm hgl⟩
      | finalFfi ff =>
        intro hg
        obtain ⟨hm, hgl⟩ := htab_count_mw_gw vs body callee rs hlkX (callEntryStateHOLFinite s callee)
          (entry_inCtx hs callee) rfl (.finalFfi ff) (by rw [hcall]) hg
        rw [hcall] at hm hgl; dsimp only at hm hgl
        exact Or.inr ⟨by simp, allocKeepG_of_eq (hAK s hp) hm hgl⟩
      | timeOut => intro hg; exact absurd rfl hg.1
      | error | «break» | «continue» => intro hg; exact absurd rfl hg.2

private theorem fnewT5_akg {p0 : Ptrs} {s0 u0 : State σ} {e del ee : BitVec 64}
    (hfb : FreshBlk p0 e 280) (hak : AllocKeepG p0 s0 u0) (hee : gword s0 (nm "evm_empty") = some ee)
    (he : u0.locals.lookup (nm "e") = some (.val (.word e)))
    (hd : u0.locals.lookup (nm "del") = some (.val (.word del))) :
    HoareG σ guestCtx (fun t => t = u0) fnewT5 (fun r t => ∀ rr, r = some rr → ¬ Abortive rr → AllocKeepG p0 s0 t) := by
  let Inv (u : State σ) : Prop :=
    AllocKeepG p0 s0 u ∧ u.locals.lookup (nm "e") = some (.val (.word e)) ∧
    u.locals.lookup (nm "del") = some (.val (.word del))
  have hst := fun {k : Nat} (hk : k < 280) {ex : ExpHOL 64}
      (hW : ∀ u v, Inv u → ev u ex = some v → ∃ hw, v = .val hw) =>
    hoareG_stL_akg hfb hk Inv (fun _ h => h.2.1) (fun _ h => h.1) hW
      (fun u h hw => ⟨allocKeepG_updW h.1 hfb hk, h.2.1, h.2.2⟩)
  refine hoareG_pre (P := Inv) ?_ (fun u _ hu => by subst u; exact ⟨hak, he, hd⟩)
  unfold fnewT5
  refine hoareG_seq_none (hst (by decide) fun u _ h hv => let ⟨w, hw⟩ := ev_lv_word h.2.2 hv; ⟨.word w, hw⟩) ?_
  refine hoareG_seq_none (hst (by decide) fun _ _ _ hv => ev_ldL_val hv) ?_
  refine hoareG_seq_none (hst (by decide) fun _ _ _ hv => ev_ldL_val hv) ?_
  refine hoareG_decCall htab_count_mw_gw ?_
    (fun s _ h _ _ _ _ st hR _ habn _ _ _ => by
      obtain ⟨hm, hgl⟩ := hR (good_of_abn habn)
      exact allocKeepG_loc (allocKeepG_of_eq h.1 hm hgl) _ _)
  intro s _ h _ _ _ v st hR _ hsh
  obtain ⟨an, rfl⟩ := val_of_shapeEq_one' hsh
  obtain ⟨hm, hgl⟩ := hR (by simp [Good])
  let Inv2 (u : State σ) : Prop :=
    AllocKeepG p0 s0 u ∧ u.locals.lookup (nm "e") = some (.val (.word e)) ∧
    ∃ an', u.locals.lookup (nm "acc_n") = some (.val (.word an'))
  have hst2 := fun {k : Nat} (hk : k < 280) {ex : ExpHOL 64}
      (hW : ∀ u v, Inv2 u → ev u ex = some v → ∃ hw, v = .val hw) =>
    hoareG_stL_akg hfb hk Inv2 (fun _ h => h.2.1) (fun _ h => h.1) hW
      (fun u h hw => ⟨allocKeepG_updW h.1 hfb hk, h.2.1, h.2.2⟩)
  refine hoareG_conseq (P := Inv2) (Q := fun r t => ∀ rr, r = some rr → ¬ Abortive rr → AllocKeepG p0 s0 t) ?_
    (fun u _ hu => by
      subst u
      exact ⟨allocKeepG_loc (allocKeepG_of_eq h.1 hm hgl) _ _,
        (lk_set_ne { st with locals := s.locals } _ (by decide)).trans h.2.1, an, lk_set_self _ _ _⟩)
    (fun _ _ _ _ h rr hrr hna => allocKeepG_loc (h rr hrr hna) _ _)
  refine hoareG_seq_none (hst2 (by decide) fun u _ h hv => by
    obtain ⟨w, hw⟩ := h.2.2; let ⟨x, hx⟩ := ev_lv_word hw hv; exact ⟨.word x, hx⟩) ?_
  refine hoareG_seq_akg_na (hoareG_callA_hc (fun _ h => h.1) fun u t w h hm' hgl' hloc' =>
    ⟨allocKeepG_loc (allocKeepG_of_eq h.1 hm' hgl') _ _,
      (lk_set_ne t _ (by decide)).trans (by rw [hloc']; exact h.2.1), w, lk_set_self _ _ _⟩) ?_
  refine hoareG_seq_none (hst2 (by decide) fun u _ h hv => by
    obtain ⟨w, hw⟩ := h.2.2; let ⟨x, hx⟩ := ev_lv_word hw hv; exact ⟨.word x, hx⟩) ?_
  refine hoareG_seq_none (hst2 (by decide) fun u _ h hv =>
    let ⟨x, hx⟩ := ev_gv_word (allocKeepG_gword h.1 (by decide) (by decide) hee) hv; ⟨.word x, hx⟩) ?_
  refine hoareG_seq_none (hst2 (by decide) fun u _ h hv =>
    let ⟨x, hx⟩ := ev_gv_word (allocKeepG_gword h.1 (by decide) (by decide) hee) hv; ⟨.word x, hx⟩) ?_
  refine hoareG_seq_none (hst2 (by decide) fun _ _ _ hv => let ⟨x, hx⟩ := ev_cw_word hv; ⟨.word x, hx⟩) ?_
  exact hoareG_return fun u _ h _ _ _ _ _ => allocKeepG_loc h.1 _ _

private theorem fnewT4_akg {p0 : Ptrs} {s0 u0 : State σ} {e logs msg ee : BitVec 64}
    (hfb : FreshBlk p0 e 280) (hak : AllocKeepG p0 s0 u0) (hee : gword s0 (nm "evm_empty") = some ee)
    (he : u0.locals.lookup (nm "e") = some (.val (.word e)))
    (hl : u0.locals.lookup (nm "logs") = some (.val (.word logs)))
    (hm : u0.locals.lookup (nm "msg") = some (.val (.word msg))) :
    HoareG σ guestCtx (fun t => t = u0) fnewT4 (fun r t => ∀ rr, r = some rr → ¬ Abortive rr → AllocKeepG p0 s0 t) := by
  let Inv (u : State σ) : Prop :=
    AllocKeepG p0 s0 u ∧ u.locals.lookup (nm "e") = some (.val (.word e)) ∧
    u.locals.lookup (nm "logs") = some (.val (.word logs)) ∧
    u.locals.lookup (nm "msg") = some (.val (.word msg))
  have hst := fun {k : Nat} (hk : k < 280) {ex : ExpHOL 64}
      (hW : ∀ u v, Inv u → ev u ex = some v → ∃ hw, v = .val hw) =>
    hoareG_stL_akg hfb hk Inv (fun _ h => h.2.1) (fun _ h => h.1) hW
      (fun u h hw => ⟨allocKeepG_updW h.1 hfb hk, h.2.1, h.2.2.1, h.2.2.2⟩)
  refine hoareG_pre (P := Inv) ?_ (fun u _ hu => by subst u; exact ⟨hak, he, hl, hm⟩)
  unfold fnewT4
  refine hoareG_seq_none (hst (by decide) fun u _ h hv => let ⟨x, hx⟩ := ev_lv_word h.2.2.1 hv; ⟨.word x, hx⟩) ?_
  refine hoareG_seq_none (hst (by decide) fun _ _ _ hv => let ⟨x, hx⟩ := ev_cw_word hv; ⟨.word x, hx⟩) ?_
  refine hoareG_seq_none (hst (by decide) fun u _ h hv => let ⟨x, hx⟩ := ev_lv_word h.2.2.2 hv; ⟨.word x, hx⟩) ?_
  have hneHns : NoExc σ guestCtx (nm "htab_new_scratch") :=
    noExc_fnewX guestCtx_code (nm "htab_new_scratch") (by simp [fnewX])
  refine hoareG_decCall (FunSpec.and htab_new_scratch_akg hneHns) ?_
    (fun s _ h vs hvs _ r st ⟨_, hne⟩ _ habn rr hrr hna => by
      simp only [Option.some.injEq] at hrr; subst hrr
      rcases hne (good_of_abn habn) with ⟨v, hv⟩ | hab
      · exact absurd hv (not_returned_of_abn habn v)
      · exact absurd hab hna)
  intro s _ h vs hvs _ v st ⟨hR, _⟩ _ hsh
  rw [evs_cons (ev_cw _ 20) (evs_cons (ev_cw _ 4) evs_nil)] at hvs; cases hvs
  obtain ⟨del, rfl⟩ := val_of_shapeEq_one' hsh
  obtain ⟨p1, hp1, hord1, -, -, -⟩ := h.1
  have hak2 := allocKeepG_trans h.1 hp1 (hR (by simp [Good]) p1 rfl ((ptrsOf_congr rfl).trans hp1) hord1 _ rfl)
  refine hoareG_conseq (Q := fun r t => ∀ rr, r = some rr → ¬ Abortive rr → AllocKeepG p0 s0 t)
    (fnewT5_akg hfb (allocKeepG_loc hak2 _ _) hee
      ((lk_set_ne { st with locals := s.locals } _ (by decide)).trans h.2.1) (lk_set_self _ _ _))
    (fun _ _ ht => ht) (fun _ _ _ _ ht rr hrr hna => allocKeepG_loc (ht rr hrr hna) _ _)

private theorem fnewT3_akg {p0 : Ptrs} {s0 u0 : State σ} {e jd msg ee : BitVec 64}
    (hfb : FreshBlk p0 e 280) (hak : AllocKeepG p0 s0 u0) (hee : gword s0 (nm "evm_empty") = some ee)
    (he : u0.locals.lookup (nm "e") = some (.val (.word e)))
    (hj : u0.locals.lookup (nm "jd") = some (.val (.word jd)))
    (hm : u0.locals.lookup (nm "msg") = some (.val (.word msg))) :
    HoareG σ guestCtx (fun t => t = u0) fnewT3 (fun r t => ∀ rr, r = some rr → ¬ Abortive rr → AllocKeepG p0 s0 t) := by
  let Inv (u : State σ) : Prop :=
    AllocKeepG p0 s0 u ∧ u.locals.lookup (nm "e") = some (.val (.word e)) ∧
    u.locals.lookup (nm "jd") = some (.val (.word jd)) ∧
    u.locals.lookup (nm "msg") = some (.val (.word msg))
  refine hoareG_pre (P := Inv) ?_ (fun u _ hu => by subst u; exact ⟨hak, he, hj, hm⟩)
  unfold fnewT3
  refine hoareG_seq_none (hoareG_stL_akg hfb (by decide) Inv (fun _ h => h.2.1) (fun _ h => h.1)
    (fun u _ h hv => let ⟨x, hx⟩ := ev_lv_word h.2.2.1 hv; ⟨.word x, hx⟩)
    (fun u h hw => ⟨allocKeepG_updW h.1 hfb (by decide), h.2.1, h.2.2.1, h.2.2.2⟩)) ?_
  refine hoareG_decCall lst_new_scratch_akg ?_
    (fun s _ h _ _ _ _ st hR _ habn _ _ _ => by
      obtain ⟨p1, hp1, hord1, -, -, -⟩ := h.1
      exact allocKeepG_loc (allocKeepG_trans h.1 hp1
        (hR (good_of_abn habn) p1 ((ptrsOf_congr rfl).trans hp1) hord1)) _ _)
  intro s _ h _ _ _ v st hR _ hsh
  obtain ⟨logs, rfl⟩ := val_of_shapeEq_one' hsh
  obtain ⟨p1, hp1, hord1, -, -, -⟩ := h.1
  have hak2 := allocKeepG_trans h.1 hp1 (hR (by simp [Good]) p1 ((ptrsOf_congr rfl).trans hp1) hord1)
  refine hoareG_conseq (Q := fun r t => ∀ rr, r = some rr → ¬ Abortive rr → AllocKeepG p0 s0 t)
    (fnewT4_akg hfb (allocKeepG_loc hak2 _ _) hee
      ((lk_set_ne { st with locals := s.locals } _ (by decide)).trans h.2.1) (lk_set_self _ _ _)
      ((lk_set_ne { st with locals := s.locals } _ (by decide)).trans h.2.2.2))
    (fun _ _ ht => ht) (fun _ _ _ _ ht rr hrr hna => allocKeepG_loc (ht rr hrr hna) _ _)

private theorem fnewT2_akg {p0 : Ptrs} {s0 u0 : State σ} {e mem mm msg ee : BitVec 64}
    (hfb : FreshBlk p0 e 280) (hak : AllocKeepG p0 s0 u0) (hee : gword s0 (nm "evm_empty") = some ee)
    (hm120a : p0.Allocated (msg + BitVec.ofNat 64 120).toNat)
    (hm120 : (fld s0.memory msg 120).toNat + 63 < 2 ^ 64)
    (he : u0.locals.lookup (nm "e") = some (.val (.word e)))
    (hmem : u0.locals.lookup (nm "mem") = some (.val (.word mem)))
    (hmm : u0.locals.lookup (nm "mem_mark") = some (.val (.word mm)))
    (hm : u0.locals.lookup (nm "msg") = some (.val (.word msg))) :
    HoareG σ guestCtx (fun t => t = u0) fnewT2 (fun r t => ∀ rr, r = some rr → ¬ Abortive rr → AllocKeepG p0 s0 t) := by
  let Inv (u : State σ) : Prop :=
    AllocKeepG p0 s0 u ∧ u.locals.lookup (nm "e") = some (.val (.word e)) ∧
    u.locals.lookup (nm "mem") = some (.val (.word mem)) ∧
    u.locals.lookup (nm "mem_mark") = some (.val (.word mm)) ∧
    u.locals.lookup (nm "msg") = some (.val (.word msg))
  have hst := fun {k : Nat} (hk : k < 280) {ex : ExpHOL 64}
      (hW : ∀ u v, Inv u → ev u ex = some v → ∃ hw, v = .val hw) =>
    hoareG_stL_akg hfb hk Inv (fun _ h => h.2.1) (fun _ h => h.1) hW
      (fun u h hw => ⟨allocKeepG_updW h.1 hfb hk, h.2.1, h.2.2.1, h.2.2.2.1, h.2.2.2.2⟩)
  refine hoareG_pre (P := Inv) ?_ (fun u _ hu => by subst u; exact ⟨hak, he, hmem, hmm, hm⟩)
  unfold fnewT2
  refine hoareG_seq_none (hst (by decide) fun u _ h hv => let ⟨x, hx⟩ := ev_lv_word h.2.2.2.1 hv; ⟨.word x, hx⟩) ?_
  refine hoareG_seq_none (hst (by decide) fun u _ h hv => let ⟨x, hx⟩ := ev_lv_word h.2.2.1 hv; ⟨.word x, hx⟩) ?_
  refine hoareG_seq_none (hst (by decide) fun _ _ _ hv => let ⟨x, hx⟩ := ev_cw_word hv; ⟨.word x, hx⟩) ?_
  refine hoareG_seq_none (hst (by decide) fun _ _ _ hv => ev_ldL_val hv) ?_
  refine hoareG_seq_none (hst (by decide) fun _ _ _ hv => ev_ldL_val hv) ?_
  refine hoareG_seq_none (hst (by decide) fun _ _ _ hv => ev_ldL_val hv) ?_
  refine hoareG_seq_none (hst (by decide) fun _ _ _ hv => ev_ldL_val hv) ?_
  have hevArgs : ∀ (s : State σ), Inv s → ∀ vs, evs s [ldL "msg" 112, ldL "msg" 120] = some vs →
      ∃ code, vs = [.val (.word code), .val (.word (fld s0.memory msg 120))] := by
    intro s h vs hvs
    obtain ⟨v1, vs1, rfl, hv1, hvs1⟩ := evs_cons_inv hvs
    obtain ⟨v2, vs2, rfl, hv2, hvs2⟩ := evs_cons_inv hvs1
    rw [evs_nil] at hvs2; cases hvs2
    have hv1' : v1 = .val (.word (fld s.memory msg 112)) := ev_lLoad_eq h.2.2.2.2 hv1
    have hv2' : v2 = .val (.word (fld s.memory msg 120)) := ev_lLoad_eq h.2.2.2.2 hv2
    obtain ⟨-, -, -, -, hmemE, -⟩ := h.1
    have h120eq : fld s.memory msg 120 = fld s0.memory msg 120 := by
      unfold fld rd; rw [hmemE _ hm120a]
    rw [hv1', hv2', h120eq]
    exact ⟨fld s.memory msg 112, rfl⟩
  refine hoareG_decCall compute_jumpdests_akg ?_
    (fun s _ h vs hvs _ _ st hR _ habn _ _ _ => by
      obtain ⟨code, rfl⟩ := hevArgs s h vs hvs
      obtain ⟨p1, hp1, hord1, -, -, -⟩ := h.1
      exact allocKeepG_loc (allocKeepG_trans h.1 hp1
        (hR (good_of_abn habn) code (fld s0.memory msg 120) p1 rfl ((ptrsOf_congr rfl).trans hp1) hord1 hm120)) _ _)
  intro s _ h vs hvs _ v st hR _ hsh
  obtain ⟨code, rfl⟩ := hevArgs s h vs hvs
  obtain ⟨jd, rfl⟩ := val_of_shapeEq_one' hsh
  obtain ⟨p1, hp1, hord1, -, -, -⟩ := h.1
  have hak2 := allocKeepG_trans h.1 hp1
    (hR (by simp [Good]) code (fld s0.memory msg 120) p1 rfl ((ptrsOf_congr rfl).trans hp1) hord1 hm120)
  refine hoareG_conseq (Q := fun r t => ∀ rr, r = some rr → ¬ Abortive rr → AllocKeepG p0 s0 t)
    (fnewT3_akg hfb (allocKeepG_loc hak2 _ _) hee
      ((lk_set_ne { st with locals := s.locals } _ (by decide)).trans h.2.1) (lk_set_self _ _ _)
      ((lk_set_ne { st with locals := s.locals } _ (by decide)).trans h.2.2.2.2))
    (fun _ _ ht => ht) (fun _ _ _ _ ht rr hrr hna => allocKeepG_loc (ht rr hrr hna) _ _)

private theorem fnewT1_akg {p0 : Ptrs} {s0 u0 : State σ} {e stk sm mm msg ee : BitVec 64}
    (hfb : FreshBlk p0 e 280) (hak : AllocKeepG p0 s0 u0) (hee : gword s0 (nm "evm_empty") = some ee)
    (hm120a : p0.Allocated (msg + BitVec.ofNat 64 120).toNat)
    (hm120 : (fld s0.memory msg 120).toNat + 63 < 2 ^ 64)
    (he : u0.locals.lookup (nm "e") = some (.val (.word e)))
    (hstk : u0.locals.lookup (nm "stk") = some (.val (.word stk)))
    (hsm : u0.locals.lookup (nm "stack_mark") = some (.val (.word sm)))
    (hmm : u0.locals.lookup (nm "mem_mark") = some (.val (.word mm)))
    (hm : u0.locals.lookup (nm "msg") = some (.val (.word msg))) :
    HoareG σ guestCtx (fun t => t = u0) fnewT1 (fun r t => ∀ rr, r = some rr → ¬ Abortive rr → AllocKeepG p0 s0 t) := by
  let Inv (u : State σ) : Prop :=
    AllocKeepG p0 s0 u ∧ u.locals.lookup (nm "e") = some (.val (.word e)) ∧
    u.locals.lookup (nm "stk") = some (.val (.word stk)) ∧
    u.locals.lookup (nm "stack_mark") = some (.val (.word sm)) ∧
    u.locals.lookup (nm "mem_mark") = some (.val (.word mm)) ∧
    u.locals.lookup (nm "msg") = some (.val (.word msg))
  have hst := fun {k : Nat} (hk : k < 280) {ex : ExpHOL 64}
      (hW : ∀ u v, Inv u → ev u ex = some v → ∃ hw, v = .val hw) =>
    hoareG_stL_akg hfb hk Inv (fun _ h => h.2.1) (fun _ h => h.1) hW
      (fun u h hw => ⟨allocKeepG_updW h.1 hfb hk, h.2.1, h.2.2.1, h.2.2.2.1, h.2.2.2.2.1, h.2.2.2.2.2⟩)
  refine hoareG_pre (P := Inv) ?_ (fun u _ hu => by subst u; exact ⟨hak, he, hstk, hsm, hmm, hm⟩)
  unfold fnewT1
  refine hoareG_seq_none (hst (by decide) fun u _ h hv => let ⟨x, hx⟩ := ev_lv_word h.2.2.2.1 hv; ⟨.word x, hx⟩) ?_
  refine hoareG_seq_none (hst (by decide) fun u _ h hv => let ⟨x, hx⟩ := ev_lv_word h.2.2.1 hv; ⟨.word x, hx⟩) ?_
  refine hoareG_seq_none (hst (by decide) fun _ _ _ hv => let ⟨x, hx⟩ := ev_cw_word hv; ⟨.word x, hx⟩) ?_
  refine hoareG_decCall (allocSpec_frame_mem_alloc guestCtx_code) ?_
    (fun s _ h vs hvs _ _ st hR _ habn _ _ _ => by
      rw [evs_cons (ev_cw _ 1024) evs_nil] at hvs; cases hvs
      obtain ⟨p1, hp1, hord1, -, -, -⟩ := h.1
      obtain ⟨hm', hgl', p2, hp2, hord2, hmo2, -⟩ :=
        hR (good_of_abn habn) _ p1 rfl ((ptrsOf_congr rfl).trans hp1) hord1
      exact allocKeepG_loc (allocKeepG_trans h.1 hp1
        ⟨p2, hp2, hord2, hmo2, fun a _ => by rw [hm']; rfl, fun g _ hgf => hgl' g (by simpa [Region.global] using hgf)⟩) _ _)
  intro s _ h vs hvs _ v st hR _ hsh
  rw [evs_cons (ev_cw _ 1024) evs_nil] at hvs; cases hvs
  obtain ⟨mem, rfl⟩ := val_of_shapeEq_one' hsh
  obtain ⟨p1, hp1, hord1, -, -, -⟩ := h.1
  obtain ⟨hm', hgl', p2, hp2, hord2, hmo2, -⟩ :=
    hR (by simp [Good]) _ p1 rfl ((ptrsOf_congr rfl).trans hp1) hord1
  have hak2 := allocKeepG_trans h.1 hp1
    ⟨p2, hp2, hord2, hmo2, fun a _ => by rw [hm']; rfl, fun g _ hgf => hgl' g (by simpa [Region.global] using hgf)⟩
  refine hoareG_conseq (Q := fun r t => ∀ rr, r = some rr → ¬ Abortive rr → AllocKeepG p0 s0 t)
    (fnewT2_akg hfb (allocKeepG_loc hak2 _ _) hee hm120a hm120
      ((lk_set_ne { st with locals := s.locals } _ (by decide)).trans h.2.1) (lk_set_self _ _ _)
      ((lk_set_ne { st with locals := s.locals } _ (by decide)).trans h.2.2.2.2.1)
      ((lk_set_ne { st with locals := s.locals } _ (by decide)).trans h.2.2.2.2.2))
    (fun _ _ ht => ht) (fun _ _ _ _ ht rr hrr hna => allocKeepG_loc (ht rr hrr hna) _ _)

theorem frame_new_akg :
    FunSpec σ guestCtx (nm "frame_new") (fun vs s r t => Good (some r) → ¬ Abortive r →
      ∀ msg p0 ee, vs = [.val (.word msg)] →
        ptrsOf s = some p0 → p0.Ordered → gword s (nm "evm_empty") = some ee →
        p0.Allocated (msg + BitVec.ofNat 64 120).toNat →
        (fld s.memory msg 120).toNat + 63 < 2 ^ 64 →
        AllocKeepG p0 s t) := by
  intro vs body callee rs hl s0 hs0 hloc r hr hg hna msg p0 ee hvs hp0 hord hee hm120a hm120
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, hAeq, -, hA⟩ := lookupCode_one code_fnew hl
  rw [hvs] at hAeq; cases hAeq
  have hM0 : s0.locals.lookup (nm "msg") = some (.val (.word msg)) := by rw [hloc]; exact hA
  have hmain : HoareG σ guestCtx (fun t => t = s0) fnewBody
      (fun r t => ∀ rr, r = some rr → ¬ Abortive rr → AllocKeepG p0 s0 t) := by
    unfold fnewBody
    -- stack_mark = scratch_mark()
    refine hoareG_decCall (markSpec'_scratch_mark guestCtx_code) ?_
      (fun s _ hs _ hvs _ _ st hR _ habn _ _ _ => by
        subst s; obtain ⟨hm', hgl', -⟩ := hR (good_of_abn habn) (evs_zero hvs)
        exact allocKeepG_loc (allocKeepG_of_eq (allocKeepG_refl hp0 hord) hm' hgl') _ _)
    intro s _ hs _ hvs _ v1 st1 hR _ hsh1
    subst s
    obtain ⟨sm, rfl⟩ := val_of_shapeEq_one' hsh1
    obtain ⟨hm1, hgl1, -⟩ := hR (by simp [Good]) (evs_zero hvs)
    let s1 := setVarHOLFinite (nm "stack_mark") (.val (.word sm)) { st1 with locals := s0.locals }
    have hak1 : AllocKeepG p0 s0 s1 :=
      allocKeepG_loc (allocKeepG_of_eq (allocKeepG_refl hp0 hord) hm1 hgl1) _ _
    have hM1 : s1.locals.lookup (nm "msg") = some (.val (.word msg)) := (lk_set_ne _ _ (by decide)).trans hM0
    have hSM1 : s1.locals.lookup (nm "stack_mark") = some (.val (.word sm)) := lk_set_self _ _ _
    refine hoareG_conseq (Q := fun r t => ∀ rr, r = some rr → ¬ Abortive rr → AllocKeepG p0 s0 t) ?_ (fun _ _ ht => ht)
      (fun _ _ _ _ ht rr hrr hna' => allocKeepG_loc (ht rr hrr hna') _ _)
    -- mem_mark = frame_mem_mark()
    refine hoareG_decCall (markSpec'_frame_mem_mark guestCtx_code) ?_
      (fun t _ ht _ hvs2 _ _ st2 hR2 _ habn _ _ _ => by
        subst t; obtain ⟨hm2, hgl2, -⟩ := hR2 (good_of_abn habn) (evs_zero hvs2)
        exact allocKeepG_loc (allocKeepG_of_eq hak1 hm2 hgl2) _ _)
    intro t _ ht _ hvs2 _ v2 st2 hR2 _ hsh2
    subst t
    obtain ⟨mm, rfl⟩ := val_of_shapeEq_one' hsh2
    obtain ⟨hm2, hgl2, -⟩ := hR2 (by simp [Good]) (evs_zero hvs2)
    let s2 := setVarHOLFinite (nm "mem_mark") (.val (.word mm)) { st2 with locals := s1.locals }
    have hak2 : AllocKeepG p0 s0 s2 := allocKeepG_loc (allocKeepG_of_eq hak1 hm2 hgl2) _ _
    have hM2 : s2.locals.lookup (nm "msg") = some (.val (.word msg)) := (lk_set_ne _ _ (by decide)).trans hM1
    have hSM2 : s2.locals.lookup (nm "stack_mark") = some (.val (.word sm)) := (lk_set_ne _ _ (by decide)).trans hSM1
    have hMM2 : s2.locals.lookup (nm "mem_mark") = some (.val (.word mm)) := lk_set_self _ _ _
    obtain ⟨p2, hp2, hord2, hmo02, -, -⟩ := id hak2
    refine hoareG_conseq (Q := fun r t => ∀ rr, r = some rr → ¬ Abortive rr → AllocKeepG p0 s0 t) ?_ (fun _ _ hu => hu)
      (fun _ _ _ _ hu rr hrr hna' => allocKeepG_loc (hu rr hrr hna') _ _)
    -- e = scratch_alloc(280)
    refine hoareG_decCall (allocSpec_scratch_alloc guestCtx_code) ?_
      (fun u _ hu vs3 hvs3 _ _ st3 hR3 _ habn _ _ _ => by
        subst u; rw [evs_cons (ev_cw _ 280) evs_nil] at hvs3; cases hvs3
        obtain ⟨hm3, hgl3, p3, hp3, hord3, hmo3, -⟩ :=
          hR3 (good_of_abn habn) _ p2 rfl ((ptrsOf_congr rfl).trans hp2) hord2
        exact allocKeepG_loc (allocKeepG_trans hak2 hp2
          ⟨p3, hp3, hord3, hmo3, fun a _ => by rw [hm3]; rfl, fun g hgs _ => hgl3 g hgs⟩) _ _)
    intro u _ hu vs3 hvs3 _ v3 st3 hR3 _ hsh3
    subst u
    rw [evs_cons (ev_cw _ 280) evs_nil] at hvs3; cases hvs3
    obtain ⟨hm3, hgl3, p3, hp3, hord3, hmo3, hret3⟩ :=
      hR3 (by simp [Good]) _ p2 rfl ((ptrsOf_congr rfl).trans hp2) hord2
    obtain ⟨e, rfl, he8, hlive3, hna3⟩ := hret3 _ rfl
    have h280 : (BitVec.ofNat 64 280).toNat = 280 := rfl
    rw [h280] at hlive3 hna3
    dsimp only [Region.Live] at hlive3
    have hfb : FreshBlk p0 e 280 :=
      ⟨he8, hlive3.2, fun a h1 h2 ha => hna3 a h1 h2 (HtabEntries.allocated_mono hmo02 ha)⟩
    let s3 := setVarHOLFinite (nm "e") (.val (.word e)) { st3 with locals := s2.locals }
    have hak3 : AllocKeepG p0 s0 s3 :=
      allocKeepG_loc (allocKeepG_trans hak2 hp2
        ⟨p3, hp3, hord3, hmo3, fun a _ => by rw [hm3]; rfl, fun g hgs _ => hgl3 g hgs⟩) _ _
    have hE3 : s3.locals.lookup (nm "e") = some (.val (.word e)) := lk_set_self _ _ _
    have hM3 : s3.locals.lookup (nm "msg") = some (.val (.word msg)) := (lk_set_ne _ _ (by decide)).trans hM2
    have hSM3 : s3.locals.lookup (nm "stack_mark") = some (.val (.word sm)) := (lk_set_ne _ _ (by decide)).trans hSM2
    have hMM3 : s3.locals.lookup (nm "mem_mark") = some (.val (.word mm)) := (lk_set_ne _ _ (by decide)).trans hMM2
    refine hoareG_conseq (Q := fun r t => ∀ rr, r = some rr → ¬ Abortive rr → AllocKeepG p0 s0 t) ?_ (fun _ _ hv => hv)
      (fun _ _ _ _ hv rr hrr hna' => allocKeepG_loc (hv rr hrr hna') _ _)
    -- memzero(e, 280)
    refine hoareG_seq_akg_na (R := fun t => AllocKeepG p0 s0 t ∧ t.locals = s3.locals)
      (memzero_akg_step hfb (by decide) hak3 hE3) ?_
    -- stk = scratch_alloc(32 * 32)
    refine hoareG_decCall (allocSpec_scratch_alloc guestCtx_code) ?_
      (fun w _ ⟨hak4, hloc4⟩ vs4 hvs4 _ _ st4 hR4 _ habn _ _ _ => by
        obtain ⟨v, vs', rfl, hv, h'⟩ := evs_cons_inv hvs4
        rw [evs_nil] at h'; cases h'
        obtain ⟨n4, rfl⟩ := ev_mul_word hv
        obtain ⟨p4, hp4, hord4, -, -, -⟩ := id hak4
        obtain ⟨hm4, hgl4, p5, hp5, hord5, hmo5, -⟩ :=
          hR4 (good_of_abn habn) _ p4 rfl ((ptrsOf_congr rfl).trans hp4) hord4
        exact allocKeepG_loc (allocKeepG_trans hak4 hp4
          ⟨p5, hp5, hord5, hmo5, fun a _ => by rw [hm4]; rfl, fun g hgs _ => hgl4 g hgs⟩) _ _)
    intro w _ ⟨hak4, hloc4⟩ vs4 hvs4 _ v4 st4 hR4 _ hsh4
    obtain ⟨v, vs', rfl, hv, h'⟩ := evs_cons_inv hvs4
    rw [evs_nil] at h'; cases h'
    obtain ⟨n4, rfl⟩ := ev_mul_word hv
    obtain ⟨stk, rfl⟩ := val_of_shapeEq_one' hsh4
    obtain ⟨p4, hp4, hord4, -, -, -⟩ := id hak4
    obtain ⟨hm4, hgl4, p5, hp5, hord5, hmo5, -⟩ :=
      hR4 (by simp [Good]) _ p4 rfl ((ptrsOf_congr rfl).trans hp4) hord4
    have hak5 := allocKeepG_trans hak4 hp4
      ⟨p5, hp5, hord5, hmo5, fun a _ => by rw [hm4]; rfl, fun g hgs _ => hgl4 g hgs⟩
    refine hoareG_conseq (Q := fun r t => ∀ rr, r = some rr → ¬ Abortive rr → AllocKeepG p0 s0 t)
      (fnewT1_akg hfb (allocKeepG_loc hak5 _ _) hee hm120a hm120
        ((lk_set_ne { st4 with locals := w.locals } _ (by decide)).trans (by rw [hloc4]; exact hE3))
        (lk_set_self _ _ _)
        ((lk_set_ne { st4 with locals := w.locals } _ (by decide)).trans (by rw [hloc4]; exact hSM3))
        ((lk_set_ne { st4 with locals := w.locals } _ (by decide)).trans (by rw [hloc4]; exact hMM3))
        ((lk_set_ne { st4 with locals := w.locals } _ (by decide)).trans (by rw [hloc4]; exact hM3)))
      (fun _ _ hz => hz) (fun _ _ _ _ hz rr hrr hna' => allocKeepG_loc (hz rr hrr hna') _ _)
  have hres := hmain s0 hs0 rfl (by rw [hr]; exact hg)
  exact hres r hr hna

/-- **`frame_open(msg, kind)` preserves every cell allocated at entry (`p0.Allocated`).** -/
theorem frame_open_allocKeep :
    FunSpec σ guestCtx (nm "frame_open") (fun vs s r t => Good (some r) → ¬ Abortive r →
      ∀ msg kind p0 ee cc, vs = [.val (.word msg), .val (.word kind)] →
        ptrsOf s = some p0 → p0.Ordered →
        gword s (nm "evm_empty") = some ee → gword s nmCC = some cc →
        p0.Allocated (msg + BitVec.ofNat 64 120).toNat →
        (fld s.memory msg 120).toNat + 63 < 2 ^ 64 →
        ∀ a : BitVec 64, p0.Allocated a.toNat → t.memory a = s.memory a) := by
  intro vs body callee rs hl s0 hs0 hloc r hr hg hna msg kind p0 ee cc hvs hp0 hord hee hcc hm120a hm120
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, hAB, -, -, hA, hB⟩ := lookupCode_two code_open (by decide) hl
  rw [hvs] at hAB
  simp only [List.cons.injEq, and_true] at hAB
  obtain ⟨rfl, rfl⟩ := hAB
  have hM0 : s0.locals.lookup (nm "msg") = some (.val (.word msg)) := by rw [hloc]; exact hA
  have hK0 : s0.locals.lookup (nm "kind") = some (.val (.word kind)) := by rw [hloc]; exact hB
  have hmain : HoareG σ guestCtx (fun t => t = s0) openBody
      (fun r t => ∀ rr, r = some rr → ¬ Abortive rr →
        ∀ a : BitVec 64, p0.Allocated a.toNat → t.memory a = s0.memory a) := by
    unfold openBody
    refine hoareG_dec fun s _ hs v1 hv1 hsh1 => ?_
    subst s
    obtain ⟨par, rfl⟩ := val_of_shapeEq_one hsh1
    let s1 := setVarHOLFinite (nm "parent") (.val (.word par)) s0
    have hM1 : s1.locals.lookup (nm "msg") = some (.val (.word msg)) := (lk_set_ne _ _ (by decide)).trans hM0
    have hK1 : s1.locals.lookup (nm "kind") = some (.val (.word kind)) := (lk_set_ne _ _ (by decide)).trans hK0
    have hP1 : s1.locals.lookup (nm "parent") = some (.val (.word par)) := lk_set_self _ _ _
    refine hoareG_decCall frame_new_akg ?_
      (fun t _ ht vs1 hvs1 _ r1 st1 hR1 _ habn rr hrr hna' => by
        subst t; simp only [Option.some.injEq] at hrr; subst hrr
        rw [evs_cons (ev_lv_eq hM1) evs_nil] at hvs1; cases hvs1
        exact allocKeepG_mem (hR1 (good_of_abn habn) hna' msg p0 ee rfl ((ptrsOf_congr rfl).trans hp0) hord
          hee hm120a hm120))
    intro t _ ht vs1 hvs1 _ v2 st1 hR1 _ hsh2
    subst t
    rw [evs_cons (ev_lv_eq hM1) evs_nil] at hvs1; cases hvs1
    obtain ⟨ch, rfl⟩ := val_of_shapeEq_one' hsh2
    have hak1 := hR1 (by simp [Good]) (not_abortive_ret _) msg p0 ee rfl ((ptrsOf_congr rfl).trans hp0) hord hee hm120a hm120
    let s2 := setVarHOLFinite (nm "child") (.val (.word ch)) { st1 with locals := s1.locals }
    have hak1s : AllocKeepG p0 s0 s2 := allocKeepG_loc hak1 _ _
    have hM2 : s2.locals.lookup (nm "msg") = some (.val (.word msg)) := (lk_set_ne _ _ (by decide)).trans hM1
    have hK2 : s2.locals.lookup (nm "kind") = some (.val (.word kind)) := (lk_set_ne _ _ (by decide)).trans hK1
    have hP2 : s2.locals.lookup (nm "parent") = some (.val (.word par)) := (lk_set_ne _ _ (by decide)).trans hP1
    obtain ⟨p1, hp1, hord1, hmo01, -, -⟩ := id hak1s
    refine hoareG_decCall (allocSpec_scratch_alloc guestCtx_code) ?_
      (fun u _ hu vs2 hvs2 _ _ st2 hR2 _ habn _ _ _ => by
        subst u; rw [evs_cons (ev_cw _ 104) evs_nil] at hvs2; cases hvs2
        obtain ⟨hm2, hgl2, p2, hp2, hord2, hmo2, -⟩ :=
          hR2 (good_of_abn habn) _ p1 rfl ((ptrsOf_congr rfl).trans hp1) hord1
        exact allocKeepG_mem (allocKeepG_loc (allocKeepG_trans hak1s hp1
          ⟨p2, hp2, hord2, hmo2, fun a _ => by exact congrFun hm2 a, fun g hgs _ => hgl2 g hgs⟩) _ _))
    intro u _ hu vs2 hvs2 _ v3 st2 hR2 _ hsh3
    subst u
    rw [evs_cons (ev_cw _ 104) evs_nil] at hvs2; cases hvs2
    obtain ⟨hm2, hgl2, p2, hp2, hord2, hmo2, hret2⟩ :=
      hR2 (by simp [Good]) _ p1 rfl ((ptrsOf_congr rfl).trans hp1) hord1
    obtain ⟨rec, rfl, hr8, hlive2, hna2⟩ := hret2 _ rfl
    have h104 : (BitVec.ofNat 64 104).toNat = 104 := rfl
    rw [h104] at hlive2 hna2
    dsimp only [Region.Live] at hlive2
    have hfb : FreshBlk p0 rec 104 :=
      ⟨hr8, hlive2.2, fun a h1 h2 ha => hna2 a h1 h2 (HtabEntries.allocated_mono hmo01 ha)⟩
    let s3 := setVarHOLFinite (nm "rec") (.val (.word rec)) { st2 with locals := s2.locals }
    have hak2 : AllocKeepG p0 s0 s3 :=
      allocKeepG_loc (allocKeepG_trans hak1s hp1
        ⟨p2, hp2, hord2, hmo2, fun a _ => by rw [hm2]; rfl, fun g hgs _ => hgl2 g hgs⟩) _ _
    have hR3 : s3.locals.lookup (nm "rec") = some (.val (.word rec)) := lk_set_self _ _ _
    have hM3 : s3.locals.lookup (nm "msg") = some (.val (.word msg)) := (lk_set_ne _ _ (by decide)).trans hM2
    have hK3 : s3.locals.lookup (nm "kind") = some (.val (.word kind)) := (lk_set_ne _ _ (by decide)).trans hK2
    have hP3 : s3.locals.lookup (nm "parent") = some (.val (.word par)) := (lk_set_ne _ _ (by decide)).trans hP2
    have hseq_mem : ∀ {P R : State σ → Prop} {a b : ProgHOL 64},
        HoareG σ guestCtx P a (fun r t => (r = none ∧ R t) ∨ (r ≠ none ∧ AllocKeepG p0 s0 t)) →
        HoareG σ guestCtx R b (fun _ t => ∀ a : BitVec 64, p0.Allocated a.toNat → t.memory a = s0.memory a) →
        HoareG σ guestCtx P (.seq a b) (fun _ t => ∀ a : BitVec 64, p0.Allocated a.toNat → t.memory a = s0.memory a) := by
      intro P R a b ha hb w hw hp hg
      revert hg; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      cases h1 : evaluateHOLFiniteState w a with
      | mk r1 t1 =>
        dsimp only
        cases r1 with
        | none =>
          intro hg2
          have h1' := ha w hw hp (by rw [h1]; simp [Good])
          rw [h1] at h1'; dsimp only at h1'
          rcases h1' with ⟨-, hR⟩ | ⟨hne, -⟩
          · exact hb t1 (by have := inCtx_eval hw a; rw [h1] at this; exact this) hR hg2
          · exact absurd rfl hne
        | some rv =>
          intro hg1
          have h1' := ha w hw hp (by rw [h1]; exact hg1)
          rw [h1] at h1'; dsimp only at h1'
          rcases h1' with ⟨h, -⟩ | ⟨-, hak⟩
          · cases h
          · exact allocKeepG_mem hak
    refine hoareG_conseq (Q := fun _ t => ∀ a : BitVec 64, p0.Allocated a.toNat → t.memory a = s0.memory a)
      ?_ (fun _ _ hz => hz) (fun _ _ _ _ h _ _ _ => h)
    refine hseq_mem (R := fun t => AllocKeepG p0 s0 t ∧ t.locals = s3.locals)
      (memzero_akg_step hfb (by decide) hak2 hR3) ?_
    let Inv (w : State σ) : Prop :=
      AllocKeepG p0 s0 w ∧ w.locals.lookup (nm "rec") = some (.val (.word rec)) ∧
      w.locals.lookup (nm "parent") = some (.val (.word par)) ∧
      w.locals.lookup (nm "kind") = some (.val (.word kind)) ∧
      w.locals.lookup (nm "msg") = some (.val (.word msg))
    have hst := fun {k : Nat} (hk : k < 104) {ex : ExpHOL 64}
        (hW : ∀ w v, Inv w → ev w ex = some v → ∃ hw, v = .val hw) =>
      hoareG_stL_akg hfb hk Inv (fun _ h => h.2.1) (fun _ h => h.1) hW
        (fun w h hw => ⟨allocKeepG_updW h.1 hfb hk, h.2.1, h.2.2.1, h.2.2.2.1, h.2.2.2.2⟩)
    refine hoareG_pre (P := Inv) ?_ fun w _ ⟨hak3, hloc3⟩ =>
      ⟨hak3, by rw [hloc3]; exact hR3, by rw [hloc3]; exact hP3, by rw [hloc3]; exact hK3, by rw [hloc3]; exact hM3⟩
    refine hoareG_seq_none (hst (by decide) fun w _ h hv => let ⟨x, hx⟩ := ev_lv_word h.2.2.1 hv; ⟨.word x, hx⟩) ?_
    refine hoareG_seq_none (hst (by decide) fun w _ h hv =>
      let ⟨x, hx⟩ := ev_gv_word (allocKeepG_gword h.1 (by decide) (by decide) hcc) hv; ⟨.word x, hx⟩) ?_
    refine hoareG_seq_none (hst (by decide) fun w _ h hv => let ⟨x, hx⟩ := ev_lv_word h.2.2.2.1 hv; ⟨.word x, hx⟩) ?_
    refine hoareG_seq_none (hst (by decide) fun w _ h hv => let ⟨x, hx⟩ := ev_lv_word h.2.2.2.2 hv; ⟨.word x, hx⟩) ?_
    have ha1 : ∀ (g : MlS) (e : ExpHOL 64),
        HoareG σ guestCtx (fun w => ∀ a : BitVec 64, p0.Allocated a.toNat → w.memory a = s0.memory a)
          (.assign .global g e)
          (fun r t => r = none ∧ ∀ a : BitVec 64, p0.Allocated a.toNat → t.memory a = s0.memory a) := by
      intro g e w _ hw hg
      revert hg; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
      split; · intro hg; simp [Good] at hg
      split; · intro _; exact ⟨rfl, hw⟩
      · intro hg; simp [Good] at hg
    exact hoareG_pre
      (hoareG_seq_none (ha1 nmEv _) (hoareG_seq_none (ha1 nmCC _) (hoareG_return fun w _ hw _ _ => hw)))
      fun w _ hw => allocKeepG_mem hw.1
  have hres := hmain s0 hs0 rfl (by rw [hr]; exact hg)
  exact hres r hr hna

/-! ## 4. Ghost typing `AuthPre2144` and preservation across `process_message_call` -/

/-- Ghost typing invariant carrying `msg : tACC` (all `.prot`, outside `guestSt`), `te : tTE`
(slot 19 `.prot`, outside `guestSt`), `BufOK` on `msg[32]`, and `(fld s.memory te 152).toNat ≤ 2144`. -/
def AuthPre2144 (msg : BitVec 64) (s : State σ) : Prop :=
  (fld s.memory (fld s.memory msg 8) 152).toNat ≤ 2144 ∧
  ∃ Γv p, G guestC HJ Γv s ∧ ptrsOf s = some p ∧
    (∃ om ∈ Γv, om.base = msg ∧ om.ty = tACC ∧ 176 ≤ om.size) ∧
    (∃ ot ∈ Γv, ot.base = fld s.memory msg 8 ∧ ot.ty = tTE) ∧
    BufOK guestC Γv p (fld s.memory msg 32).toNat 20

theorem authPre2144_loc {msg : BitVec 64} {s : State σ} (h : AuthPre2144 msg s) (l : Locs) (c : Nat) :
    AuthPre2144 msg { s with locals := l, clock := c } := by
  obtain ⟨hle, Γv, p, hG, hp, hom, hot, hbuf⟩ := h
  exact ⟨hle, Γv, p, (G_locFree Hooks.guestHooksR_lawful s l c).mpr hG, (ptrsOf_congr rfl).trans hp,
    hom, hot, hbuf⟩

theorem authPre2144_eq {msg : BitVec 64} {s t : State σ} (h : AuthPre2144 msg s)
    (hm : t.memory = s.memory) (hgl : t.globals = s.globals)
    (hd : t.memaddrs = s.memaddrs) (hbe : t.be = s.be) :
    AuthPre2144 msg t := by
  obtain ⟨hle, Γv, p, hG, hp, hom, hot, hbuf⟩ := h
  have hG' : G guestC HJ Γv t :=
    Frames.G_congr Hooks.guestHooksR_lawful hm hgl hd hbe hG
  refine ⟨by unfold fld rd at hle ⊢; rw [hm]; exact hle, Γv, p, hG', (ptrsOf_congr hgl).trans hp,
    hom, ?_, ?_⟩
  · obtain ⟨ot, hot1, hot2, hot3⟩ := hot
    exact ⟨ot, hot1, by unfold fld rd at hot2 ⊢; rw [hm]; exact hot2, hot3⟩
  · unfold fld rd at hbuf ⊢; rw [hm]; exact hbuf

/-- Helper: cells 1 (`msg + 8`), 4 (`msg + 32`) of `tACC`, and cell 19 (`te + 152`) of `tTE` are `ProtCell`s. -/
private theorem auth_cells_prot {Γv : Gam} {s : State σ} (hG : G guestC HJ Γv s)
    {om ot : Obj} (hom : om ∈ Γv) (homt : om.ty = tACC) (homs : 176 ≤ om.size)
    (hot : ot ∈ Γv) (hott : ot.ty = tTE) :
    (om.HasSlot 1 ∧ ProtCell guestC Γv (om.cell 1) ∧ om.cell 1 = om.base + BitVec.ofNat 64 8) ∧
    (om.HasSlot 4 ∧ ProtCell guestC Γv (om.cell 4) ∧ om.cell 4 = om.base + BitVec.ofNat 64 32) ∧
    (ot.HasSlot 19 ∧ ProtCell guestC Γv (ot.cell 19) ∧ ot.cell 19 = ot.base + BitVec.ofNat 64 152) := by
  obtain ⟨p, -, -, hL, -⟩ := id hG
  have hminT := (hL.1 ot hot).2.2.2.1
  rw [hott] at hminT
  have h200 : (guestC.ty tTE).minSz = 200 := rfl
  rw [h200] at hminT
  have hs1 : om.HasSlot 1 := by unfold Obj.HasSlot; omega
  have hs4 : om.HasSlot 4 := by unfold Obj.HasSlot; omega
  have hs19 : ot.HasSlot 19 := by unfold Obj.HasSlot; omega
  refine ⟨⟨hs1, ⟨om, hom, 1, hs1, by rw [homt]; exact Hooks.acc_prot 1, rfl⟩, rfl⟩,
    ⟨hs4, ⟨om, hom, 4, hs4, by rw [homt]; exact Hooks.acc_prot 4, rfl⟩, rfl⟩,
    ⟨hs19, ⟨ot, hot, 19, hs19, by rw [hott]; decide, rfl⟩, rfl⟩⟩

/-- Generic preservation of `AuthPre2144` across any `SumCore` whose `PW` misses `tACC` and `tTE`! -/
private theorem authPre2144_of_sumCore {msg : BitVec 64} {sg : Sig} {PW : BitVec 64 → Prop}
    {Γv Γv' : Gam} {s t : State σ} {vs : List (ValueHOL 64)} {r : PanSemResultExact 64}
    {p p' : Ptrs}
    (hle : (fld s.memory (fld s.memory msg 8) 152).toNat ≤ 2144)
    (hG : G guestC HJ Γv s) (hp : ptrsOf s = some p)
    (hargs : ArgsOK guestC Γv p sg.params vs)
    (core : SumCore guestC HJ sg (fun a => ProtCell guestC Γv a ∧ PW a) Γv s vs r t Γv' p p')
    {om ot : Obj} (hom : om ∈ Γv) (homb : om.base = msg) (homt : om.ty = tACC) (homs : 176 ≤ om.size)
    (hot : ot ∈ Γv) (hotb : ot.base = fld s.memory msg 8) (hott : ot.ty = tTE)
    (hbuf : BufOK guestC Γv p (fld s.memory msg 32).toNat 20)
    (hnpw : ¬ PW (om.cell 1) ∧ ¬ PW (om.cell 4) ∧ ¬ PW (ot.cell 19)) :
    AuthPre2144 msg t := by
  obtain ⟨p0, hp0, hord, hL, -⟩ := id hG
  have hp_eq : p0 = p := Option.some.inj (hp0.symm.trans hp)
  subst hp_eq
  obtain ⟨p1', hp1', hord', -, -⟩ := id core.2.2.2.2.2.1
  have hp1_eq : p1' = p' := Option.some.inj (hp1'.symm.trans core.2.1)
  subst hp1_eq
  obtain ⟨⟨-, hpc1, hc1⟩, ⟨-, hpc4, hc4⟩, ⟨-, hpc19, hc19⟩⟩ := auth_cells_prot hG hom homt homs hot hott
  have hac : ∀ a, ArgCells sg.params vs a → ¬ ProtCell guestC Γv a :=
    fun a ha => argCells_not_prot hord hL hargs ha
  have hm8 : fld t.memory msg 8 = fld s.memory msg 8 := by
    unfold fld rd; rw [← homb, ← hc1, sumCore_prot core hG hac _ hpc1 hnpw.1]
  have hm32 : fld t.memory msg 32 = fld s.memory msg 32 := by
    unfold fld rd; rw [← homb, ← hc4, sumCore_prot core hG hac _ hpc4 hnpw.2.1]
  have ht152 : fld t.memory ot.base 152 = fld s.memory ot.base 152 := by
    unfold fld rd; rw [← hc19, sumCore_prot core hG hac _ hpc19 hnpw.2.2]
  obtain ⟨om', hom', hmb', hmt', hms'⟩ := core.2.2.2.1 om hom
  obtain ⟨ot', hot', htb', htt', -⟩ := core.2.2.2.1 ot hot
  refine ⟨by rw [hm8, ← hotb, ht152, hotb]; exact hle,
    Γv', p1', core.2.2.2.2.2.1, core.2.1,
    ⟨om', hom', hmb'.trans homb, hmt'.trans homt, by omega⟩,
    ⟨ot', hot', htb'.trans (hm8 ▸ hotb), htt'.trans hott⟩,
    by rw [hm32]; exact bufOK_ext hord hord' core.2.2.1 core.2.2.2.1 core.2.2.2.2.1 hbuf⟩

/-- Preserved across `alloc(96)` (also returning `BufOK` of the fresh `out` buffer in `Γv'`)! -/
theorem authPre2144_alloc {msg o : BitVec 64} {s t : State σ}
    (h : AuthPre2144 msg s)
    (hR : SumRelX guestC HJ ⟨[.any], [.freshArg 0 1 0], [], false⟩
      (fun _ s Γ => ReqOK [] s Γ) (fun _ s Γ a => ProtCell guestC Γ a ∧ CapPW [] s Γ a)
      (fun _ _ _ _ _ _ => True) [.val (.word (BitVec.ofNat 64 96))] s (.returned (.val (.word o))) t) :
    AuthPre2144 msg t ∧
      ∃ Γv' p', G guestC HJ Γv' t ∧ ptrsOf t = some p' ∧
        (∃ om ∈ Γv', om.base = msg ∧ om.ty = tACC ∧ 176 ≤ om.size) ∧
        (∃ ot ∈ Γv', ot.base = fld t.memory msg 8 ∧ ot.ty = tTE) ∧
        BufOK guestC Γv' p' (fld t.memory msg 32).toNat 20 ∧
        BufOK guestC Γv' p' o.toNat AuthorizationBothEntry2.n96 := by
  obtain ⟨hle, Γv, p, hG, hp, ⟨om, hom, homb, homt, homs⟩, ⟨ot, hot, hotb, hott⟩, hbuf⟩ := h
  obtain ⟨Γv', p0, p', core, -⟩ := hR (by simp [Good]) (by simp [Abortive]) Γv hG
    ⟨p, hp, argsOK_any (by simp) rfl⟩ (fun _ hc => absurd hc (by simp))
  have hp_eq : p0 = p := Option.some.inj (core.1.symm.trans hp)
  subst hp_eq
  have hnc : ∀ a, ¬ CapPW [] s Γv a := fun _ ⟨_, hc, _⟩ => by cases hc
  have hauth := authPre2144_of_sumCore hle hG hp (argsOK_any (by simp) rfl) core
    hom homb homt homs hot hotb hott hbuf ⟨hnc _, hnc _, hnc _⟩
  have ho_buf : BufOK guestC Γv' p' o.toNat AuthorizationBothEntry2.n96 := by
    have hret := core.2.2.2.2.2.2.2.2.2 (.val (.word o)) rfl 0 (.freshArg 0 1 0) o rfl (by simp [flattenHOL])
    dsimp only at hret
    obtain ⟨x, hx, hfb⟩ := hret
    simp only [argW, List.getElem?_cons_zero] at hx; cases hx
    obtain ⟨p0'', hp0'', hord0, -, -⟩ := id hG
    have heq0 : p0'' = p0 := Option.some.inj (hp0''.symm.trans hp)
    subst heq0
    intro a ha
    refine Or.inr ⟨(hfb.2 a ha).2, ?_⟩
    rcases (hfb.2 a ha).1 with ⟨h1, h2⟩ | ⟨h1, h2⟩ | ⟨h1, h2⟩
    · exact Or.inl ⟨by have := hord0.1; omega, h2⟩
    · exact Or.inr (Or.inl ⟨by have := hord0.2.2.1; omega, h2⟩)
    · exact Or.inr (Or.inr ⟨h1, by have := hord0.2.2.2.2.1; omega⟩)
  obtain ⟨p0', hp0', hord, hL, -⟩ := id hG
  have hp0_eq : p0' = p0 := Option.some.inj (hp0'.symm.trans hp)
  subst hp0_eq
  obtain ⟨p1', hp1', hord', -, -⟩ := id core.2.2.2.2.2.1
  have hp1_eq : p1' = p' := Option.some.inj (hp1'.symm.trans core.2.1)
  subst hp1_eq
  obtain ⟨⟨-, hpc1, hc1⟩, ⟨-, hpc4, hc4⟩, -⟩ := auth_cells_prot hG hom homt homs hot hott
  have hac : ∀ a, ArgCells [.any] [.val (.word (BitVec.ofNat 64 96))] a → ¬ ProtCell guestC Γv a :=
    fun a ha => argCells_not_prot hord hL (argsOK_any (by simp) rfl) ha
  have hm8 : fld t.memory msg 8 = fld s.memory msg 8 := by
    unfold fld rd; rw [← homb, ← hc1, sumCore_prot core hG hac _ hpc1 (hnc _)]
  have hm32 : fld t.memory msg 32 = fld s.memory msg 32 := by
    unfold fld rd; rw [← homb, ← hc4, sumCore_prot core hG hac _ hpc4 (hnc _)]
  obtain ⟨om', hom', hmb', hmt', hms'⟩ := core.2.2.2.1 om hom
  obtain ⟨ot', hot', htb', htt', -⟩ := core.2.2.2.1 ot hot
  exact ⟨hauth, Γv', p1', core.2.2.2.2.2.1, core.2.1,
    ⟨om', hom', hmb'.trans homb, hmt'.trans homt, by omega⟩,
    ⟨ot', hot', htb'.trans (hm8 ▸ hotb), htt'.trans hott⟩,
    by rw [hm32]; exact bufOK_ext hord hord' core.2.2.1 core.2.2.2.1 core.2.2.2.2.1 hbuf, ho_buf⟩

/-- Preserved across `memzero(out, 96)`. -/
theorem authPre2144_memzero {msg o : BitVec 64} {s t : State σ} {v : ValueHOL 64}
    (hle : (fld s.memory (fld s.memory msg 8) 152).toNat ≤ 2144)
    {Γv : Gam} {p : Ptrs} (hG : G guestC HJ Γv s) (hp : ptrsOf s = some p)
    (hom : ∃ om ∈ Γv, om.base = msg ∧ om.ty = tACC ∧ 176 ≤ om.size)
    (hot : ∃ ot ∈ Γv, ot.base = fld s.memory msg 8 ∧ ot.ty = tTE)
    (hbuf : BufOK guestC Γv p (fld s.memory msg 32).toNat 20)
    (ho : BufOK guestC Γv p o.toNat AuthorizationBothEntry2.n96)
    (hR : SumRelX guestC HJ Helpers.sigMemzero
      (fun _ s Γ => ReqOK [] s Γ) (fun _ s Γ a => ProtCell guestC Γ a ∧ CapPW [] s Γ a)
      (fun _ _ _ _ _ _ => True) [.val (.word o), .val (.word (BitVec.ofNat 64 96))] s (.returned v) t) :
    AuthPre2144 msg t := by
  obtain ⟨om, hom1, homb, homt, homs⟩ := hom
  obtain ⟨ot, hot1, hotb, hott⟩ := hot
  have hargs := AuthorizationBothEntry2.argsOK_mz ho
  obtain ⟨Γv', p0, p', core, -⟩ := hR (by simp [Good]) (by simp [Abortive]) Γv hG
    ⟨p, hp, hargs⟩ (fun _ hc => absurd hc (by simp))
  have hp_eq : p0 = p := Option.some.inj (core.1.symm.trans hp)
  subst hp_eq
  have hnc : ∀ a, ¬ CapPW [] s Γv a := fun _ ⟨_, hc, _⟩ => by cases hc
  exact authPre2144_of_sumCore hle hG hp hargs core hom1 homb homt homs hot1 hotb hott hbuf
    ⟨hnc _, hnc _, hnc _⟩

/-- Preserved across ANY `StSum ... guestSt` call (`account_deployable`, `destroy_storage`,
`mark_account_created`, `increment_nonce`)! -/
theorem authPre2144_stSum {msg : BitVec 64} {s t : State σ} {v : ValueHOL 64}
    (h : AuthPre2144 msg s) (hJ : JrNZ s)
    (hR : SumRelX guestC HJ (sgB [Hooks.gJn]) (fun _ s _ => JrNZ s)
      (fun _ _ Γ a => ProtCell guestC Γ a ∧ StCell guestSt Γ a)
      (fun _ s _ _ t _ => FpQ s t) [.val (.word (fld s.memory msg 32))] s (.returned v) t) :
    AuthPre2144 msg t := by
  obtain ⟨hle, Γv, p, hG, hp, ⟨om, hom, homb, homt, homs⟩, ⟨ot, hot, hotb, hott⟩, hbuf⟩ := h
  obtain ⟨p0, hp0, hord, hL, -⟩ := id hG
  have hp_eq : p0 = p := Option.some.inj (hp0.symm.trans hp)
  subst hp_eq
  have hargs : ArgsOK guestC Γv p0 (sgB [Hooks.gJn]).params [.val (.word (fld s.memory msg 32))] :=
    Entry2.argsOK_sgB hbuf
  obtain ⟨Γv', p1, p', core, -⟩ := hR (by simp [Good]) (by simp [Abortive]) Γv hG
    ⟨p0, hp, hargs⟩ hJ
  have hp1_eq : p1 = p0 := Option.some.inj (core.1.symm.trans hp)
  subst hp1_eq
  obtain ⟨⟨hs1, -, -⟩, ⟨hs4, -, -⟩, ⟨hs19, -, -⟩⟩ := auth_cells_prot hG hom homt homs hot hott
  have hnoSt : ∀ (x : Obj) (k : Nat), x ∈ Γv → x.HasSlot k → guestSt x.ty = false →
      ¬ StCell guestSt Γv (x.cell k) := by
    intro x k hx hsk hst ⟨o, ho, host, j, hj, hce⟩
    obtain ⟨rfl, -⟩ := cell_inj hord hL hx ho hsk hj hce
    rw [hst] at host; cases host
  exact authPre2144_of_sumCore hle hG hp hargs core hom homb homt homs hot hotb hott hbuf
    ⟨hnoSt om 1 hom hs1 (by rw [homt]; decide),
     hnoSt om 4 hom hs4 (by rw [homt]; decide),
     hnoSt ot 19 hot hs19 (by rw [hott]; decide)⟩

/-- Preserved across `state_snapshot()`. -/
theorem authPre2144_snap {msg : BitVec 64} {s t : State σ} {v : ValueHOL 64}
    (h : AuthPre2144 msg s)
    (hR : Good (some (.returned v)) →
      ([] : List (ValueHOL 64)) = [] ∧ (∃ v', PanSemResultExact.returned v = .returned v' ∧
        s.globals.lookup (nm "journal_n") = some v') ∧
      t.memory = s.memory ∧ t.globals = s.globals)
    (hd : t.memaddrs = s.memaddrs) (hbe : t.be = s.be) :
    AuthPre2144 msg t := by
  obtain ⟨-, -, hm, hgl⟩ := hR (by simp [Good])
  exact authPre2144_eq h hm hgl hd hbe

/-- After `frame_open(msg, 0)` from `AuthPre2144 msg s` + `FoR`, the root frame satisfies
`∀ e, gword st nmEv = some e → (fld st.memory (fld st.memory (fld st.memory e 112) 8) 152).toNat ≤ 2144`! -/
theorem ev_te152_after_frame_open {M : Nat} {msg : BitVec 64} {s st : State σ}
    {callee : Locs} {v : ValueHOL 64}
    (hP : Entry.P0 M msg s) (hA : AuthPre2144 msg s)
    (hFo : Entry.FoR [.val (.word msg), .val (.word (BitVec.ofNat 64 0))]
      (callEntryStateHOLFinite s callee) (.returned v) st)
    (hKeep : ∀ msg' kind p0 ee cc,
      ([.val (.word msg), .val (.word (BitVec.ofNat 64 0))] : List (ValueHOL 64)) =
        [.val (.word msg'), .val (.word kind)] →
      ptrsOf (callEntryStateHOLFinite s callee) = some p0 → p0.Ordered →
      gword (callEntryStateHOLFinite s callee) (nm "evm_empty") = some ee →
      gword (callEntryStateHOLFinite s callee) nmCC = some cc →
      p0.Allocated (msg' + BitVec.ofNat 64 120).toNat →
      (fld (callEntryStateHOLFinite s callee).memory msg' 120).toNat + 63 < 2 ^ 64 →
      ∀ a : BitVec 64, p0.Allocated a.toNat → st.memory a = (callEntryStateHOLFinite s callee).memory a) :
    ∀ e, gword st nmEv = some e →
      (fld st.memory (fld st.memory (fld st.memory e 112) 8) 152).toNat ≤ 2144 := by
  have hH := Hooks.guestHooksR_lawful (σ := σ)
  obtain ⟨Γ, p, hG, hp, ⟨hx, hnp, ⟨e0, he0, -⟩, ⟨c0, hc0, -⟩, -, -⟩, -⟩ := hP
  obtain ⟨hle, Γv, pv, hGv, hpv, ⟨om, hom, homb, homt, homs⟩, ⟨ot, hot, hotb, hott⟩, -⟩ := hA
  have hpv_eq : pv = p := Option.some.inj (hpv.symm.trans hp)
  subst hpv_eq
  obtain ⟨p', hp', hord, hLv, -, -, hGl, -⟩ := id hGv
  have hp'_eq : p' = pv := Option.some.inj (hp'.symm.trans hp)
  subst hp'_eq
  obtain ⟨ee, hee, -⟩ := hGl _ _ gt_evm_empty
  have hGe : G guestC HJ Γ (callEntryStateHOLFinite s callee) := (G_locFree hH s _ _).mpr hG
  have hpe : ptrsOf (callEntryStateHOLFinite s callee) = some p' := (ptrsOf_congr rfl).trans hp
  obtain ⟨Γ', -, -, -, hq⟩ := hFo (by simp [Good]) (by simp [Abortive]) Γ hGe
    ⟨p', hpe, argsOK_any (by simp) rfl⟩
    ⟨msg, 0, rfl, hnp, ⟨e0, he0⟩, ⟨c0, hc0⟩⟩
  obtain ⟨msg', _, child, _, hvs, _, hev, _, _, _, hcf, _, _, _, _⟩ := hq v rfl
  simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hvs
  obtain ⟨rfl, _⟩ := hvs
  have h112 : fld st.memory child 112 = msg := (hcf.2.2.2.2.2.2.2.2.2.2.2 p' hpe).1
  have h120lt : (fld s.memory msg 120).toNat + 63 < 2 ^ 64 := by
    obtain ⟨m0, hm0, -, h120⟩ := hnp
    simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true] at hm0
    subst hm0; exact h120
  have halloc := fun (x : Obj) (hx : x ∈ Γv) (k : Nat) (hk : x.HasSlot k) =>
    allocated_of_inObj hLv (cell_in hord hLv hx hk)
  have ha8 : p'.Allocated (msg + BitVec.ofNat 64 8).toNat := by
    have := halloc om hom 1 (by unfold Obj.HasSlot; omega)
    simpa only [Obj.cell, homb] using this
  have ha120 : p'.Allocated (msg + BitVec.ofNat 64 120).toNat := by
    have := halloc om hom 15 (by unfold Obj.HasSlot; omega)
    simpa only [Obj.cell, homb] using this
  have ha152 : p'.Allocated (fld s.memory msg 8 + BitVec.ofNat 64 152).toNat := by
    have hminT := (hLv.1 ot hot).2.2.2.1
    rw [hott] at hminT
    have h200 : (guestC.ty tTE).minSz = 200 := rfl
    rw [h200] at hminT
    have := halloc ot hot 19 (by unfold Obj.HasSlot; omega)
    simpa only [Obj.cell, hotb] using this
  have hmem := hKeep msg 0 p' ee c0 rfl hpe hord hee hc0 ha120 h120lt
  intro e he
  have hce : e = child := Option.some.inj (he.symm.trans hev)
  subst hce
  rw [h112]
  have hm8 : fld st.memory msg 8 = fld s.memory msg 8 := by
    unfold fld rd; rw [hmem _ ha8]; rfl
  rw [hm8]
  set T := fld s.memory msg 8
  have hm152 : fld st.memory T 152 = fld s.memory T 152 := by
    unfold fld rd; rw [hmem _ ha152]; rfl
  rw [hm152]
  exact hle

#print axioms frame_open_allocKeep
#print axioms authPre2144_alloc
#print axioms authPre2144_memzero
#print axioms authPre2144_stSum
#print axioms ev_te152_after_frame_open

end InitECandidate.Solver.M6.FrameOpenHeapKeep
