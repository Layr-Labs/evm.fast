import InitECandidate.Solver.Spec.Mpt.Decode.Body
import InitECandidate.Solver.Rlp.LcFast

/-!
# Mode-weighted potential for `_decode_witness_node_body` (`MuFast`)

Replaces the uniform `(scratchEnd - heapEnd + 4) * max(C1, C2, C0)` bound (`12,582,916 * 51.15B`)
with a tight mode-weighted potential `wdPhi` using the exact `Spec.Mpt.Dec.wPot`:

- Every 88-byte scratch record (`≤ 142,987` records in the 12 MiB scratch arena) has `psi ≤ 46`,
  contributing at most `46 * u + (C1 + 1) + (C2 + 1)` where `u = max (C0 + 1) ((C1 + C2 + 5) / 3)`.
- Mode 1 (`_decode_step`) pays `C1 + 1`; Mode 2 (`_resolve_step`) pays `C2 + 1`;
  Mode 0 `top == 0` and `wdAdv` (`i < 15`) pay `0 + 1 = 1` tick;
  Mode 0 `wdExt` and `wdBrPop` (`i = 15`) pay `≤ C0 + 1`.
- Drops `decBGFast` from `~6.40 × 10^17` to **`~7.21 × 10^16`** (**`8.87×` drop**)!
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Wit.MuFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe (rd ptrsOf Ptrs heapEnd heapBase scratchEnd)
open InitECandidate.Solver.Spec.Mpt (goCond upd upd_out rd_upd mem_word ptrsOf_frame)
open InitECandidate.Solver.Spec.Mpt.Dec

variable {σ : Type}

/-! ## 1. Weighted potential definitions and arithmetic helpers -/

def wdUnit (C1 C2 C0 : Nat) : Nat := max (C0 + 1) ((C1 + 1 + (C2 + 1) + 3) / 3)
def wdRecW (C1 C2 C0 : Nat) : Nat := 46 * wdUnit C1 C2 C0 + (C1 + 1) + (C2 + 1)
def wdModeW (C1 C2 : Nat) (Mo : BitVec 64) : Nat :=
  if Mo = 1 then C1 + 1 else if Mo = 2 then (C1 + 1) + (C2 + 1) else 0

def wdPhi (C1 C2 C0 sp0 : Nat) (s : State σ) : Nat :=
  if wl s (nm "go") = 0 then 0 else
    ((spOf s - heapEnd) / 88) * wdRecW C1 C2 C0 +
    wPot s.memory (spOf s) sp0 (wl s (nm "top")) * wdUnit C1 C2 C0 +
    wdModeW C1 C2 (wl s (nm "mode")) + 1

theorem wdPhi_of {C1 C2 C0 sp0 : Nat} {s : State σ} {p : Ptrs} {DB T R Mo S N G : BitVec 64}
    (hp : ptrsOf s = some p) (hl : WLoc DB T R Mo S N G s.locals) (hG : G ≠ 0) :
    wdPhi C1 C2 C0 sp0 s =
      ((p.sp - heapEnd) / 88) * wdRecW C1 C2 C0 +
      wPot s.memory p.sp sp0 T * wdUnit C1 C2 C0 +
      wdModeW C1 C2 Mo + 1 := by
  unfold wdPhi spOf
  rw [wl_of hl.2.2.2.2.2.2, if_neg hG, hp, wl_of hl.2.1, wl_of hl.2.2.2.1]

theorem wdPhi_go0 {C1 C2 C0 sp0 : Nat} {s : State σ}
    (h : s.locals.lookup (nm "go") = some (.val (.word 0))) :
    wdPhi C1 C2 C0 sp0 s = 0 := by
  unfold wdPhi; rw [wl_of h, if_pos rfl]

theorem wdModeW_0 (C1 C2 : Nat) : wdModeW C1 C2 (BitVec.ofNat 64 0) = 0 := by unfold wdModeW; simp
theorem wdModeW_1 (C1 C2 : Nat) : wdModeW C1 C2 (BitVec.ofNat 64 1) = C1 + 1 := by unfold wdModeW; simp
theorem wdModeW_1' (C1 C2 : Nat) : wdModeW C1 C2 1 = C1 + 1 := by unfold wdModeW; simp
theorem wdModeW_2 (C1 C2 : Nat) : wdModeW C1 C2 (BitVec.ofNat 64 2) = (C1 + 1) + (C2 + 1) := by unfold wdModeW; simp
theorem wdModeW_2' (C1 C2 : Nat) : wdModeW C1 C2 2 = (C1 + 1) + (C2 + 1) := by unfold wdModeW; simp
theorem wdModeW_other (C1 C2 : Nat) {Mo : BitVec 64} (h1 : Mo ≠ 1) (h2 : Mo ≠ 2) :
    wdModeW C1 C2 Mo = 0 := by unfold wdModeW; rw [if_neg h1, if_neg h2]

theorem div88_succ {a b : Nat} (h : a + 88 ≤ b) : a / 88 + 1 ≤ b / 88 := by omega
theorem div88_mono {a b : Nat} (h : a ≤ b) : a / 88 ≤ b / 88 := Nat.div_le_div_right h

def WPostPhi (W : BitVec 64 → Nat → Mem → Prop) (DB : BitVec 64) (H sp0 C1 C2 C0 target : Nat)
    (r : Option (PanSemResultExact 64)) (t : State σ) : Prop :=
  r = none ∨ r = some .continue → WI W DB H sp0 t ∧ wdPhi C1 C2 C0 sp0 t ≤ target

theorem wPostPhi_congr {W : BitVec 64 → Nat → Mem → Prop} {DB : BitVec 64} {H sp0 C1 C2 C0 target : Nat}
    {r : Option (PanSemResultExact 64)} {t t' : State σ} (hm : t'.memory = t.memory)
    (hg : t'.globals = t.globals) (hl : ∀ x ∈ wdVars, t'.locals.lookup x = t.locals.lookup x)
    (h : WPostPhi W DB H sp0 C1 C2 C0 target r t) : WPostPhi W DB H sp0 C1 C2 C0 target r t' := by
  intro hr
  obtain ⟨⟨p, T, R, Mo, S, N, G, U, hp, hloc, hcore⟩, hphi⟩ := h hr
  refine ⟨⟨p, T, R, Mo, S, N, G, U, by rw [ptrsOf_frame hg]; exact hp, wLoc_congr hl hloc,
    by rw [hm]; exact hcore⟩, ?_⟩
  have e : wdPhi C1 C2 C0 sp0 t' = wdPhi C1 C2 C0 sp0 t := by
    simp only [wdVars, List.mem_cons, List.not_mem_nil, or_false, forall_eq_or_imp, forall_eq] at hl
    unfold wdPhi spOf
    rw [wl_congr' hl.2.2.2.2.2.2.1, wl_congr' hl.2.1, wl_congr' hl.2.2.2.1, ptrsOf_frame hg, hm]
  rw [e]; exact hphi

theorem wPostPhi_restore {W : BitVec 64 → Nat → Mem → Prop} {DB : BitVec 64} {H sp0 C1 C2 C0 target : Nat}
    {y : MlS} (hy : wdVars.contains y = false) (old : Option (ValueHOL 64))
    {r : Option (PanSemResultExact 64)} {t : State σ} (h : WPostPhi W DB H sp0 C1 C2 C0 target r t) :
    WPostPhi W DB H sp0 C1 C2 C0 target r { t with locals := t.locals.resVarEq (y, old) } :=
  wPostPhi_congr (t := t) (t' := { t with locals := t.locals.resVarEq (y, old) }) rfl rfl
    (fun x hx => lookup_resVarEq_ne _ _ (Ne.symm (not_wdVar hy x hx))) h

/-! ## 2. `wdLoopBody` never returns `.break` -/

private theorem nb_dec {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64} {b : ProgHOL 64}
    (hb : InitECandidate.Solver.Copy.NoBrk (σ := σ) b) :
    InitECandidate.Solver.Copy.NoBrk (σ := σ) (.dec x sh e b) := by
  intro s; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  split
  · simp
  · split
    · exact hb _
    · simp

private theorem nb_decCall {rn : MlS} {sh : ShapeHOL} {f : MlS} {args : List (ExpHOL 64)} {b : ProgHOL 64}
    (hb : InitECandidate.Solver.Copy.NoBrk (σ := σ) b) :
    InitECandidate.Solver.Copy.NoBrk (σ := σ) (.decCall rn sh f args b) := by
  intro s; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  split
  · simp
  · split
    · simp
    · split
      · simp
      · cases (evaluateHOLFiniteState (callEntryStateHOLFinite s _) _).1 with
        | none => simp
        | some r =>
          cases r with
          | returned _ =>
            dsimp only
            split
            · exact hb _
            · simp
          | _ => simp

private theorem nb_callD {f : MlS} {args : List (ExpHOL 64)} :
    InitECandidate.Solver.Copy.NoBrk (σ := σ) (callD f args) := by
  intro s; unfold callD; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  split
  · simp
  · split
    · simp
    · rename_i bdy cl rs _
      split
      · simp
      · cases hr : evaluateHOLFiniteState (callEntryStateHOLFinite s cl) bdy with
        | mk r st =>
          cases r with
          | none => simp
          | some r' =>
            cases r' with
            | returned _ => dsimp only; split <;> simp
            | _ => simp

private theorem nb_ite {c : ExpHOL 64} {a b : ProgHOL 64}
    (ha : InitECandidate.Solver.Copy.NoBrk (σ := σ) a)
    (hb : InitECandidate.Solver.Copy.NoBrk (σ := σ) b) :
    InitECandidate.Solver.Copy.NoBrk (σ := σ) (.ite c a b) := by
  intro s; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  split
  · split
    · exact hb _
    · exact ha _
  · simp

private theorem nb_store {a e : ExpHOL 64} :
    InitECandidate.Solver.Copy.NoBrk (σ := σ) (.store a e) := by
  intro s; rw [evaluateHOLFiniteState_eq_evaluate_def]; dsimp only
  split <;> (try split) <;> (try split) <;> simp

private theorem nb_skip : InitECandidate.Solver.Copy.NoBrk (σ := σ) .skip := by
  intro s; rw [evaluateHOLFiniteState_skip]; simp

theorem wdLoopBody_noBrk :
    ∀ s : PanSemStateFiniteExact 64 σ, (evaluateHOLFiniteState s wdLoopBody).1 ≠ some .break := by
  open InitECandidate.Solver.Copy in
  unfold wdLoopBody wdM1 wdM1K wdM2 wdM2K wdM0 wdPopK wdHashSt wdExt wdExtCk wdExtK
    wdBranch wdBrI wdOccSt wdAdv wdBrPop wdOccK wdBrFin
  refine nb_ite
    (nb_decCall (nb_ite (nb_seq (nb_assign _ _) (nb_assign _ _))
      (nb_seq nb_store (nb_seq (nb_assign _ _) (nb_seq (nb_ite (nb_assign _ _) (nb_assign _ _)) (nb_assign _ _))))))
    (nb_ite
      (nb_dec (nb_decCall (nb_ite (nb_seq nb_store (nb_seq (nb_assign _ _) (nb_assign _ _)))
        (nb_seq nb_store (nb_seq (nb_assign _ _) (nb_seq (nb_assign _ _) (nb_assign _ _)))))))
      (nb_ite (nb_assign _ _)
        (nb_dec (nb_seq (nb_ite nb_store nb_skip)
          (nb_ite
            (nb_seq (nb_ite nb_callD nb_skip) (nb_dec (nb_seq (nb_ite nb_callD nb_skip)
              (nb_decCall (nb_seq nb_store (nb_seq nb_store (nb_seq (nb_assign _ _) (nb_assign _ _))))))))
            (nb_dec (nb_dec (nb_seq nb_store (nb_seq (nb_ite nb_store nb_skip) (nb_seq (nb_assign _ _)
              (nb_ite (nb_seq nb_store (nb_seq (nb_assign _ _) (nb_assign _ _)))
                (nb_dec (nb_decCall (nb_dec (nb_seq (nb_ite (nb_seq nb_store (nb_seq nb_store
                  (nb_ite (nb_assign _ _) nb_skip))) nb_skip)
                  (nb_seq (nb_ite nb_callD nb_skip)
                    (nb_seq nb_store (nb_seq nb_store (nb_seq (nb_assign _ _) (nb_assign _ _))))))))))))))))))))

/-! ## 3. Weighted step lemmas for Mode 1, Mode 2, Mode 0 -/

theorem wdPhi_m1 {W : BitVec 64 → Nat → Mem → Prop} (hW : WFrame W) {H : Nat}
    (hds : FreshFoot σ guestCtx (nm "_decode_step") (DecPreS H) (DecQ H)) {DB : BitVec 64} {sp0 C1 C2 C0 : Nat} :
    ∀ s : State σ, InCtx s guestCtx →
      (∃ (p : Ptrs) (T R S N G : BitVec 64) (U : Nat), ptrsOf s = some p ∧
        WLoc DB T R 1 S N G s.locals ∧ G ≠ 0 ∧ WCore W DB H sp0 s.memory p T R 1 S N U) →
      Hoare σ guestCtx (fun t => t = s) wdM1
        (WPostPhi W DB H sp0 C1 C2 C0 (wdPhi C1 C2 C0 sp0 s - (C1 + 1))) := by
  intro s hs ⟨p, T, R, S, N, G, U, hp, hloc, hG, hcore⟩
  have hphi_s : wdPhi C1 C2 C0 sp0 s =
      ((p.sp - heapEnd) / 88) * wdRecW C1 C2 C0 +
      wPot s.memory p.sp sp0 T * wdUnit C1 C2 C0 + (C1 + 1) + 1 := by
    rw [wdPhi_of hp hloc hG, wdModeW_1']
  unfold wdM1
  refine hoare_decCallS hds fun s' _ hs' vs hvs callee v st hR _ _ => ?_
  subst s'
  obtain ⟨hdb, htop, hres, hmode, -, hcn, hgo⟩ := hloc
  obtain ⟨hN, hPl⟩ := hcn rfl
  obtain ⟨hsp0, hHb, hWm, hord, hsp, hHU, hUhp, hch, -, hNlt, -⟩ := hcore
  obtain ⟨hSb, hSN⟩ := hNlt rfl
  obtain ⟨vdb, r1, rfl, -, hr1⟩ := evs_cons_inv hvs
  obtain ⟨vp, r2, rfl, hv2, hr2⟩ := evs_cons_inv hr1
  obtain ⟨vn, r3, rfl, hv3, hr3⟩ := evs_cons_inv hr2
  simp only [evs, evalListHOLExact, Option.some.injEq] at hr3; subst hr3
  rw [ev_lv, hN] at hv3; simp only [Option.some.injEq] at hv3; subst hv3
  rw [ev_lv, hPl] at hv2; simp only [Option.some.injEq] at hv2; subst hv2
  obtain ⟨p', hp', hord', hmono, hfresh, d0, d1, rfl, hd0, hd1⟩ :=
    hR _ rfl p hp hord ⟨vdb, S, N, rfl, hSb, hSN, p, hp, by omega⟩
  obtain ⟨hhp, hesp⟩ := lt_heapEnd_sp hord
  obtain ⟨hhp', hesp'⟩ := lt_heapEnd_sp hord'
  have hUsp : U ≤ p.sp := by omega
  have hB : Benign p.sp sp0 U s.memory st.memory := freshFoot_benign le_rfl hsp0 hUhp hfresh
  have hfr := wChain_frame (M' := st.memory) hsp0 hHb (sp0 - p.sp) p.sp U U T rfl hUsp
    (fun hT => recW_top (wChain_unfold hch hT).2.2.1) hB hch
  have hW1 := w_benign hW hWm hB hHU
  obtain ⟨m1, m2, m3⟩ := hmono
  set t0 := setVarHOLFinite (nm "d") (.rStruct [.val (.word d0), .val (.word d1)])
    { st with locals := s.locals } with ht0
  have hp0 : ptrsOf t0 = some p' := (ptrsOf_frame rfl).trans hp'
  have hl0 : ∀ y, y ≠ nm "d" → t0.locals.lookup y = s.locals.lookup y :=
    fun y hy => lk_set_ne _ _ (Ne.symm hy)
  have hd0e : ev t0 (.rfield 0 (lv (nm "d"))) = some (.val (.word d0)) := ev_rfield_w (lk_set_self _ _ _) rfl
  have hd1e : ev t0 (.rfield 1 (lv (nm "d"))) = some (.val (.word d1)) := ev_rfield_w (lk_set_self _ _ _) rfl
  refine hoare_conseq (P := fun t => t = t0) ?_ (fun _ _ h => h)
    (fun r t _ _ h => wPostPhi_restore (y := nm "d") (by decide) _ h)
  unfold wdM1K
  refine hoare_ite ?_ ?_
  · -- node result: `mode: 1 → 0`, `p'.sp ≤ p.sp`, `wPot' = wPot`
    intro t hctx ⟨ht, hc⟩; subst ht
    have h0 : d0 = 0 := by have := eq_of_then hd0e hc; simpa using this
    refine (?_ : Hoare σ guestCtx (fun u => u = t0) _ _) _ hctx rfl
    refine hoare_seq_eq (hoare_assign_eq hd1e) (hoare_assign_fin (ev_cw _ 0) ?_)
    intro _
    set t2 := setVarHOLFinite (nm "mode") (.val (.word (BitVec.ofNat 64 0)))
      (setVarHOLFinite (nm "result") (.val (.word d1)) t0)
    have hl2 : ∀ y, y ≠ nm "mode" → y ≠ nm "result" → y ≠ nm "d" →
        t2.locals.lookup y = s.locals.lookup y := fun y h1 h2 h3 => by
      rw [lk_set_ne _ _ (Ne.symm h1), lk_set_ne _ _ (Ne.symm h2), hl0 y h3]
    have hloc2 : WLoc DB T d1 (BitVec.ofNat 64 0) S N G t2.locals :=
      ⟨by rw [hl2 _ (by decide) (by decide) (by decide)]; exact hdb,
        by rw [hl2 _ (by decide) (by decide) (by decide)]; exact htop,
        by rw [lk_set_ne _ _ (by decide), lk_set_self], lk_set_self _ _ _,
        fun h => absurd h (by decide), fun h => absurd h (by decide),
        by rw [hl2 _ (by decide) (by decide) (by decide)]; exact hgo⟩
    have hp2 : ptrsOf t2 = some p' := (ptrsOf_frame rfl).trans hp0
    have hmo := wChain_mono (lo' := p'.sp) (U' := U) m3 le_rfl hfr.1
    refine ⟨⟨p', T, d1, BitVec.ofNat 64 0, S, N, G, U, hp2, hloc2, hsp0, hHb, hW1, hord', by omega,
      hHU, by omega, hmo.1, fun _ _ => ?_, fun h => absurd h (by decide),
      fun h => absurd h (by decide)⟩, ?_⟩
    · rcases hd0 h0 with e | ⟨e1, e2⟩
      · exact Or.inl e
      · exact Or.inr ⟨by omega, e2⟩
    · rw [wdPhi_of hp2 hloc2 hG, hphi_s]
      show ((p'.sp - heapEnd) / 88) * wdRecW C1 C2 C0 + wPot st.memory p'.sp sp0 T * wdUnit C1 C2 C0 +
          wdModeW C1 C2 (BitVec.ofNat 64 0) + 1 ≤ _
      rw [hmo.2, hfr.2, wdModeW_0]
      have hdiv := Nat.mul_le_mul_right (wdRecW C1 C2 C0) (div88_mono (show p'.sp - heapEnd ≤ p.sp - heapEnd by omega))
      omega
  · -- record push: `p'.sp + 88 ≤ p.sp`, `wPot' ≤ wPot + 46`, `mode: 1 → 2`
    intro t hctx ⟨ht, hc⟩; subst ht
    have h0 : d0 ≠ 0 := by have := ne_of_else hd0e hc; simpa using this
    obtain ⟨hq1, hq2, hArr, hrec, hq32⟩ := hd1 h0
    have hd1z : d1 ≠ 0 := by
      intro e; subst e; simp at hq1; have := hesp'; unfold heapEnd at this; omega
    have hq64 : d1.toNat + 88 < 2 ^ 64 := by simp only [scratchEnd] at hsp0; omega
    have hA : ev t0 (.op .add [.rfield 1 (lv (nm "d")), cw 0]) = some (.val (.word d1)) := by
      rw [ev_add2 hd1e (ev_cw _ 0)]; simp
    have hTv : ev t0 (lv (nm "top")) = some (.val (.word T)) := by
      rw [ev_lv, hl0 _ (by decide)]; exact htop
    refine (?_ : Hoare σ guestCtx (fun u => u = t0) _ _) _ hctx rfl
    refine hoare_seq_eq (hoare_store_eq hA hTv) ?_
    set t1 := { t0 with memory := upd t0.memory d1 (.word T) } with ht1
    set M1 := upd st.memory d1 (.word T) with hM1
    refine hoare_seq_eq (hoare_assign_eq (x := nm "top") (s0 := t1) hd1e) ?_
    set t2 := setVarHOLFinite (nm "top") (.val (.word d1)) t1
    have htop2 : t2.locals.lookup (nm "top") = some (.val (.word d1)) := lk_set_self _ _ _
    have hne : ∀ j : BitVec 64, (j = 8 ∨ j = 16 ∨ j = 24 ∨ j = 32) → M1 (d1 + j) = st.memory (d1 + j) := by
      intro j hj; exact upd_out (by rcases hj with rfl | rfl | rfl | rfl <;> bv_omega)
    have hlow : ∀ b : BitVec 64, b.toNat < d1.toNat → M1 b = st.memory b :=
      fun b hb => upd_out (by intro e; subst e; omega)
    have hrec1 : RecW M1 H p'.hp d1 :=
      recW_frame hrec hne (fun b hb => hlow b (by omega)) (by omega)
    have hBl : Benign p.sp sp0 U st.memory M1 := benign_upd (Or.inl (by omega)) (Or.inr (by omega))
    have htl := wChain_frame (M' := M1) hsp0 hHb (sp0 - p.sp) p.sp U U T rfl hUsp
      (fun hT => recW_top (wChain_unfold hfr.1 hT).2.2.1) hBl hfr.1
    have h24 : rd M1 (d1 + 24) = rd st.memory (d1 + 24) := rd_eq_of (hne 24 (by decide))
    have hUa : U ≤ (rd M1 (d1 + 24)).toNat := by rw [h24]; omega
    have htl2 := wChain_mono (lo' := d1.toNat + 88) (U' := (rd M1 (d1 + 24)).toNat) (by omega) hUa htl.1
    have hlink : rd M1 d1 = T := by rw [hM1, rd_upd, if_pos rfl]
    have hch1 : WChain M1 p'.sp sp0 H p'.hp d1 :=
      wChain_cons hq1 (by omega) hrec1 (by rw [hlink]; exact htl2.1)
    have hW2 : W DB H M1 := w_benign hW hW1 hBl hHU
    have hl2 : ∀ y, y ≠ nm "top" → y ≠ nm "d" → t2.locals.lookup y = s.locals.lookup y :=
      fun y h1 h2 => by rw [lk_set_ne _ _ (Ne.symm h1)]; exact hl0 y h2
    have hm2 : t2.memory = M1 := rfl
    refine hoare_seq (R := fun r u => r = none ∧ ∃ S' : BitVec 64,
        u = setVarHOLFinite (nm "slot") (.val (.word S')) t2 ∧ (rd M1 (d1 + 8) = 1 → S' = 1) ∧
          (rd M1 (d1 + 8) ≠ 1 → S' = 0)) ?_ (fun _ _ _ hr _ h => absurd h.1 hr) ?_
    · refine hoare_ite ?_ ?_
      · intro u hctx ⟨hu, hc⟩; subst hu
        have hk1 := ld_then htop2 hc; rw [hm2] at hk1
        have hk1' : rd M1 (d1 + 8) = 1 := by simpa using hk1
        refine (hoare_post (Q' := fun r u => r = none ∧ ∃ S' : BitVec 64,
            u = setVarHOLFinite (nm "slot") (.val (.word S')) t2 ∧ (rd M1 (d1 + 8) = 1 → S' = 1) ∧
              (rd M1 (d1 + 8) ≠ 1 → S' = 0))
          (hoare_assign_eq (x := nm "slot") (ev_cw _ 1))
          (fun r u _ _ ⟨hr, hu⟩ => ⟨hr, BitVec.ofNat 64 1, hu, fun _ => by simp, fun h => absurd hk1' h⟩)) _ hctx rfl
      · intro u hctx ⟨hu, hc⟩; subst hu
        have hk1 := ld_else htop2 hc; rw [hm2] at hk1
        have hk1' : rd M1 (d1 + 8) ≠ 1 := by simpa using hk1
        refine (hoare_post (Q' := fun r u => r = none ∧ ∃ S' : BitVec 64,
            u = setVarHOLFinite (nm "slot") (.val (.word S')) t2 ∧ (rd M1 (d1 + 8) = 1 → S' = 1) ∧
              (rd M1 (d1 + 8) ≠ 1 → S' = 0))
          (hoare_assign_eq (x := nm "slot") (ev_cw _ 0))
          (fun r u _ _ ⟨hr, hu⟩ => ⟨hr, BitVec.ofNat 64 0, hu, fun h => absurd h hk1', fun _ => by simp⟩)) _ hctx rfl
    · intro u hctx ⟨_, S', hu, hS1, hS0⟩; subst hu
      refine hoare_assign_fin (ev_cw _ 2) ?_ _ hctx rfl
      intro _
      set t4 := setVarHOLFinite (nm "mode") (.val (.word (BitVec.ofNat 64 2)))
        (setVarHOLFinite (nm "slot") (.val (.word S')) t2)
      have hl4 : ∀ y, y ≠ nm "mode" → y ≠ nm "slot" → y ≠ nm "top" → y ≠ nm "d" →
          t4.locals.lookup y = s.locals.lookup y := fun y h1 h2 h3 h4 => by
        rw [lk_set_ne _ _ (Ne.symm h1), lk_set_ne _ _ (Ne.symm h2)]; exact hl2 y h3 h4
      have hloc4 : WLoc DB d1 R (BitVec.ofNat 64 2) S' N G t4.locals :=
        ⟨by rw [hl4 _ (by decide) (by decide) (by decide) (by decide)]; exact hdb,
          by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact htop2,
          by rw [hl4 _ (by decide) (by decide) (by decide) (by decide)]; exact hres,
          lk_set_self _ _ _, fun _ => by rw [lk_set_ne _ _ (by decide), lk_set_self],
          fun h => absurd h (by decide),
          by rw [hl4 _ (by decide) (by decide) (by decide) (by decide)]; exact hgo⟩
      have hp4 : ptrsOf t4 = some p' := (ptrsOf_frame rfl).trans hp0
      have hm4 : t4.memory = M1 := rfl
      have h8 : rd M1 (d1 + 8) = rd st.memory (d1 + 8) := rd_eq_of (hne 8 (by decide))
      have h32 : rd M1 (d1 + 32) = rd st.memory (d1 + 32) := rd_eq_of (hne 32 (by decide))
      refine ⟨⟨p', d1, R, BitVec.ofNat 64 2, S', N, G, p'.hp, hp4, hloc4, ?_⟩, ?_⟩
      · rw [hm4]
        refine ⟨hsp0, hHb, hW2, hord', by omega, by omega, le_rfl, hch1,
          fun _ h => absurd (by simp) h, fun h => absurd h (by decide), fun _ => ⟨hd1z, hS1, ?_⟩⟩
        intro hk; rw [hS0 hk, h32, hq32 (by rw [← h8]; exact hk)]
      · rw [wdPhi_of hp4 hloc4 hG, hphi_s, hm4, wPot_unfold hd1z hq1 (by omega), hlink, htl2.2, htl.2, hfr.2, wdModeW_2]
        have hpsi : psi M1 d1 ≤ 46 := psi_le M1 d1
        have hdiv : (p'.sp - heapEnd) / 88 + 1 ≤ (p.sp - heapEnd) / 88 := div88_succ (by omega)
        have hm1 := Nat.mul_le_mul_right (wdRecW C1 C2 C0) hdiv
        rw [Nat.add_mul, Nat.one_mul] at hm1
        have hm2 := Nat.mul_le_mul_right (wdUnit C1 C2 C0) hpsi
        rw [Nat.add_mul]
        unfold wdRecW at hm1 ⊢
        omega

theorem wdPhi_m2 {W : BitVec 64 → Nat → Mem → Prop} (hW : WFrame W) {H : Nat}
    (hrs : FreshFoot σ guestCtx (nm "_resolve_step") (ResPre W H) (ResQ H)) {DB : BitVec 64} {sp0 C1 C2 C0 : Nat} :
    ∀ s : State σ, InCtx s guestCtx →
      (∃ (p : Ptrs) (T R S N G : BitVec 64) (U : Nat), ptrsOf s = some p ∧
        WLoc DB T R 2 S N G s.locals ∧ G ≠ 0 ∧ WCore W DB H sp0 s.memory p T R 2 S N U) →
      Hoare σ guestCtx (fun t => t = s) wdM2
        (WPostPhi W DB H sp0 C1 C2 C0 (wdPhi C1 C2 C0 sp0 s - (C2 + 1))) := by
  intro s hs ⟨p, T, R, S, N, G, U, hp, hloc, hG, hcore⟩
  have hphi_s : wdPhi C1 C2 C0 sp0 s =
      ((p.sp - heapEnd) / 88) * wdRecW C1 C2 C0 +
      wPot s.memory p.sp sp0 T * wdUnit C1 C2 C0 + ((C1 + 1) + (C2 + 1)) + 1 := by
    rw [wdPhi_of hp hloc hG, wdModeW_2']
  unfold wdM2
  refine hoare_dec fun s' _ hs' va hva _ => ?_
  subst s'
  obtain ⟨hdb, htop, hres, hmode, hsl, -, hgo⟩ := hloc
  have hS := hsl rfl
  obtain ⟨hsp0, hHb, hWm, hord, hsp, hHU, hUhp, hch, -, -, hm2⟩ := hcore
  obtain ⟨hT0, hS1, hS2⟩ := hm2 rfl
  obtain ⟨hhp, hesp⟩ := lt_heapEnd_sp hord
  have hUsp : U ≤ p.sp := by omega
  obtain ⟨h1, h2, hrec, -⟩ := wChain_unfold hch hT0
  rw [ev_ld htop 24 _ hva]
  set A := rd s.memory (T + BitVec.ofNat 64 24) with hA
  set s1 := setVarHOLFinite (nm "arr") (.val (.word A)) s with hs1
  refine hoare_conseq (P := fun t => t = s1) ?_ (fun _ _ h => h)
    (fun r t _ _ h => wPostPhi_restore (y := nm "arr") (by decide) _ h)
  have hl1 : ∀ y, y ≠ nm "arr" → s1.locals.lookup y = s.locals.lookup y :=
    fun y hy => lk_set_ne _ _ (Ne.symm hy)
  have harr : s1.locals.lookup (nm "arr") = some (.val (.word A)) := lk_set_self _ _ _
  have hslen : heapBase ≤ (rd s.memory (A + S * BitVec.ofNat 64 16)).toNat ∧
      (rd s.memory (A + S * BitVec.ofNat 64 16)).toNat +
        (rd s.memory (A + (S * BitVec.ofNat 64 16 + BitVec.ofNat 64 8))).toNat ≤ H := by
    have hA' : rd s.memory (T + 24) = A := by rw [hA]; rfl
    by_cases hk1 : rd s.memory (T + 8) = 1
    · have hS' := hS1 hk1; subst hS'
      have e := (hrec.2.1 hk1).2 1 (by decide)
      rw [hA'] at e; rw [slot_addr (by decide), slot_addr0 (by decide)]; simpa using e
    · have hS' := hS2 hk1
      obtain ⟨-, -, hi16, hsl17⟩ := hrec.2.2 hk1
      rw [hA'] at hsl17; rw [← hS'] at hi16
      rw [slot_addr (by omega), slot_addr0 (by omega)]; exact hsl17 _ (by omega)
  refine hoare_decCallS hrs fun s1' _ hs1' vs hvs callee v st hR _ _ => ?_
  subst hs1'
  obtain ⟨vdb, r1, rfl, hv1, hr1⟩ := evs_cons_inv hvs
  obtain ⟨vb, r2, rfl, hv2, hr2⟩ := evs_cons_inv hr1
  obtain ⟨vn, r3, rfl, hv3, hr3⟩ := evs_cons_inv hr2
  simp only [evs, evalListHOLExact, Option.some.injEq] at hr3; subst hr3
  rw [ev_lv, hl1 _ (by decide), hdb] at hv1; simp only [Option.some.injEq] at hv1; subst hv1
  obtain ⟨wa, hwa, -, rfl⟩ := ev_load_one hv3
  have hslv : s1.locals.lookup (nm "slot") = some (.val (.word S)) := by rw [hl1 _ (by decide)]; exact hS
  rw [ev_add3 (ev_lw harr) (ev_mul2 (ev_lw hslv) (ev_cw _ 16)) (ev_cw _ 8)] at hwa
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hwa; subst hwa
  obtain ⟨wb, hwb, -, rfl⟩ := ev_load_one hv2
  rw [ev_add2 (ev_lw harr) (ev_mul2 (ev_lw hslv) (ev_cw _ 16))] at hwb
  simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hwb; subst hwb
  have hm1 : s1.memory = s.memory := rfl
  rw [mem_word s1.memory, mem_word s1.memory] at hR
  obtain ⟨p', hp', hord', hmono, hfresh, r0, r1, r2, r3, rfl, hr0, hr1⟩ :=
    hR _ rfl p hp hord ⟨DB, _, _, rfl, hslen.1, hslen.2, p, hp, by omega, hWm⟩
  obtain ⟨hhp', hesp'⟩ := lt_heapEnd_sp hord'
  obtain ⟨m1, m2, m3⟩ := hmono
  have hB : Benign p.sp sp0 U s.memory st.memory := freshFoot_benign le_rfl hsp0 hUhp hfresh
  have hfr := wChain_frame (M' := st.memory) hsp0 hHb (sp0 - p.sp) p.sp U U T rfl hUsp
    (fun hT => recW_top (wChain_unfold hch hT).2.2.1) hB hch
  have hW1 := w_benign hW hWm hB hHU
  have hmo := wChain_mono (lo' := p'.sp) (U' := U) m3 le_rfl hfr.1
  set t0 := setVarHOLFinite (nm "r") (.rStruct [.val (.word r0), .val (.word r1), .val (.word r2), .val (.word r3)])
    { st with locals := s1.locals } with ht0
  have hp0 : ptrsOf t0 = some p' := (ptrsOf_frame rfl).trans hp'
  have hl0 : ∀ y, y ≠ nm "r" → y ≠ nm "arr" → t0.locals.lookup y = s.locals.lookup y :=
    fun y hy hy' => by rw [lk_set_ne _ _ (Ne.symm hy)]; exact hl1 y hy'
  have hre : ∀ i w, [Option.some (ValueHOL.val (HolWordLab.word r0)),
      some (.val (.word r1)), some (.val (.word r2)), some (.val (.word r3))][i]? = some (some w) →
      ev t0 (.rfield i (lv (nm "r"))) = some w := by
    intro i w h; rw [ev_rfield (by rw [ev_lv]; exact lk_set_self _ _ _)]; rcases i with _ | _ | _ | _ | i <;> simp_all
  have hr0e := hre 0 _ rfl; have hr1e := hre 1 _ rfl; have hr2e := hre 2 _ rfl; have hr3e := hre 3 _ rfl
  have htop0 : t0.locals.lookup (nm "top") = some (.val (.word T)) := by rw [hl0 _ (by decide) (by decide)]; exact htop
  have hSt : ev t0 (.op .add [lv (nm "top"), cw 80]) = some (.val (.word (T + BitVec.ofNat 64 80))) := ev_add_cw htop0 80
  have hk80 : BitVec.ofNat 64 80 = 40 ∨ BitVec.ofNat 64 80 = 80 := Or.inr (by decide)
  refine hoare_conseq (P := fun t => t = t0) ?_ (fun _ _ h => h)
    (fun r t _ _ h => wPostPhi_restore (y := nm "r") (by decide) _ h)
  unfold wdM2K
  refine hoare_ite ?_ ?_
  · intro t hctx ⟨ht, hc⟩; subst ht
    have h0 : r0 = 0 := by have := eq_of_then hr0e hc; simpa using this
    refine (?_ : Hoare σ guestCtx (fun u => u = t0) _ _) _ hctx rfl
    refine hoare_seq_eq (hoare_store_eq hSt (ev_cw _ 0)) ?_
    set t1 := { t0 with memory := upd t0.memory (T + BitVec.ofNat 64 80) (.word (BitVec.ofNat 64 0)) }
    have hhd := wChain_head_keep (v := BitVec.ofNat 64 0) hsp0 hHb (by omega) hT0 hmo.1 hk80
    refine hoare_seq_eq (hoare_assign_eq (s0 := t1) (x := nm "result") hr1e) (hoare_assign_fin (ev_cw _ 0) ?_)
    intro _
    set t3 := setVarHOLFinite (nm "mode") (.val (.word (BitVec.ofNat 64 0)))
      (setVarHOLFinite (nm "result") (.val (.word r1)) t1)
    have hl3 : ∀ y, y ≠ nm "mode" → y ≠ nm "result" → y ≠ nm "r" → y ≠ nm "arr" →
        t3.locals.lookup y = s.locals.lookup y := fun y a b c d => by
      rw [lk_set_ne _ _ (Ne.symm a), lk_set_ne _ _ (Ne.symm b)]; exact hl0 y c d
    have hloc3 : WLoc DB T r1 (BitVec.ofNat 64 0) S N G t3.locals :=
      ⟨by rw [hl3 _ (by decide) (by decide) (by decide) (by decide)]; exact hdb,
        by rw [hl3 _ (by decide) (by decide) (by decide) (by decide)]; exact htop,
        by rw [lk_set_ne _ _ (by decide), lk_set_self], lk_set_self _ _ _,
        fun h => absurd h (by decide), fun h => absurd h (by decide),
        by rw [hl3 _ (by decide) (by decide) (by decide) (by decide)]; exact hgo⟩
    have hp3 : ptrsOf t3 = some p' := (ptrsOf_frame rfl).trans hp0
    have hm3 : t3.memory = upd st.memory (T + BitVec.ofNat 64 80) (.word (BitVec.ofNat 64 0)) := rfl
    refine ⟨⟨p', T, r1, BitVec.ofNat 64 0, S, N, G, U, hp3, hloc3, ?_⟩, ?_⟩
    · rw [hm3]
      refine ⟨hsp0, hHb, w_upd_high hW hW1 (by rw [toNat_add_lt (by simp only [scratchEnd] at hsp0; omega)]; omega),
        hord', by omega, hHU, by omega, hhd.1, fun _ _ => ?_, fun h => absurd h (by decide), fun h => absurd h (by decide)⟩
      rcases hr0 h0 with e | ⟨e1, e2⟩
      · exact Or.inl e
      · exact Or.inr ⟨by omega, e2⟩
    · rw [wdPhi_of hp3 hloc3 hG, hphi_s, hm3, hhd.2, hmo.2, hfr.2, wdModeW_0]
      have hdiv := Nat.mul_le_mul_right (wdRecW C1 C2 C0) (div88_mono (show p'.sp - heapEnd ≤ p.sp - heapEnd by omega))
      omega
  · intro t hctx ⟨ht, hc⟩; subst ht
    have h0 : r0 ≠ 0 := by have := ne_of_else hr0e hc; simpa using this
    refine (?_ : Hoare σ guestCtx (fun u => u = t0) _ _) _ hctx rfl
    refine hoare_seq_eq (hoare_store_eq hSt hr3e) ?_
    set t1 := { t0 with memory := upd t0.memory (T + BitVec.ofNat 64 80) (.word r3) }
    have hhd := wChain_head_keep (v := r3) hsp0 hHb (by omega) hT0 hmo.1 hk80
    refine hoare_seq_eq (hoare_assign_eq (s0 := t1) (x := nm "cur_p") hr1e) ?_
    refine hoare_seq_eq (hoare_assign_eq (x := nm "cur_n") hr2e) (hoare_assign_fin (ev_cw _ 1) ?_)
    intro _
    set t4 := setVarHOLFinite (nm "mode") (.val (.word (BitVec.ofNat 64 1)))
      (setVarHOLFinite (nm "cur_n") (.val (.word r2))
        (setVarHOLFinite (nm "cur_p") (.val (.word r1)) t1))
    have hl4 : ∀ y, y ≠ nm "mode" → y ≠ nm "cur_n" → y ≠ nm "cur_p" → y ≠ nm "r" →
        y ≠ nm "arr" → t4.locals.lookup y = s.locals.lookup y := fun y a b c d e => by
      rw [lk_set_ne _ _ (Ne.symm a), lk_set_ne _ _ (Ne.symm b), lk_set_ne _ _ (Ne.symm c)]; exact hl0 y d e
    have hloc4 : WLoc DB T R (BitVec.ofNat 64 1) r1 r2 G t4.locals :=
      ⟨by rw [hl4 _ (by decide) (by decide) (by decide) (by decide) (by decide)]; exact hdb,
        by rw [hl4 _ (by decide) (by decide) (by decide) (by decide) (by decide)]; exact htop,
        by rw [hl4 _ (by decide) (by decide) (by decide) (by decide) (by decide)]; exact hres,
        lk_set_self _ _ _, fun h => absurd h (by decide),
        fun _ => ⟨by rw [lk_set_ne _ _ (by decide), lk_set_self],
          by rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), lk_set_self]⟩,
        by rw [hl4 _ (by decide) (by decide) (by decide) (by decide) (by decide)]; exact hgo⟩
    have hp4 : ptrsOf t4 = some p' := (ptrsOf_frame rfl).trans hp0
    have hm4 : t4.memory = upd st.memory (T + BitVec.ofNat 64 80) (.word r3) := rfl
    refine ⟨⟨p', T, R, BitVec.ofNat 64 1, r1, r2, G, U, hp4, hloc4, ?_⟩, ?_⟩
    · rw [hm4]
      refine ⟨hsp0, hHb, w_upd_high hW hW1 (by rw [toNat_add_lt (by simp only [scratchEnd] at hsp0; omega)]; omega),
        hord', by omega, hHU, by omega, hhd.1, fun h => absurd (by decide) h, fun _ => hr1 h0, fun h => absurd h (by decide)⟩
    · rw [wdPhi_of hp4 hloc4 hG, hphi_s, hm4, hhd.2, hmo.2, hfr.2, wdModeW_1]
      have hdiv := Nat.mul_le_mul_right (wdRecW C1 C2 C0) (div88_mono (show p'.sp - heapEnd ≤ p.sp - heapEnd by omega))
      omega

/-- Pop helper for `wdPhi`: `wPot` drops by `psi ≥ 1`, `mode` stays `0`, `p'.sp ≤ p.sp` → drops by `≥ wdUnit ≥ C0 + 1`! -/
theorem close_pop_phi {W : BitVec 64 → Nat → Mem → Prop} (hW : WFrame W) {DB : BitVec 64}
    {H sp0 C1 C2 C0 : Nat} {s t : State σ} {p q : Ptrs} {T R Mo S N G R' : BitVec 64} {U V : Nat}
    (hp : ptrsOf s = some p)
    (hloc : WLoc DB T R Mo S N G s.locals) (hG : G ≠ 0) (hMo1 : Mo ≠ 1) (hMo2 : Mo ≠ 2)
    (hcore : WCore W DB H sp0 s.memory p T R Mo S N U) (hT : T ≠ 0)
    (hq : ptrsOf t = some q) (hqo : q.Ordered) (hqsp : q.sp ≤ p.sp) (_hqhp : p.hp ≤ q.hp)
    (hlocs : ∀ x ∈ wdVars, x ≠ nm "top" → x ≠ nm "result" → t.locals.lookup x = s.locals.lookup x)
    (htop : t.locals.lookup (nm "top") = some (.val (.word (rd s.memory T))))
    (hres : t.locals.lookup (nm "result") = some (.val (.word R')))
    (hR' : (rd s.memory (T + 24)).toNat ≤ R'.toNat ∧ R'.toNat + 32 ≤ q.hp)
    (hP : PopInv s.memory T sp0 V t.memory) (hV : (rd s.memory (T + 24)).toNat ≤ V) :
    WPostPhi W DB H sp0 C1 C2 C0 (wdPhi C1 C2 C0 sp0 s - (C0 + 1)) none t := by
  intro _
  have hloc0 := hloc
  obtain ⟨hdb, -, -, hmode, hsl, hcn, hgo⟩ := hloc0
  obtain ⟨hsp0, hHb, hWm, hord, hsp, hHU, hUhp, hch, -, -, -⟩ := hcore
  obtain ⟨hhp, hesp⟩ := lt_heapEnd_sp hord
  obtain ⟨h1, h2, hrec, htail⟩ := wChain_unfold hch hT
  have htop' := recW_top hrec
  set A := (rd s.memory (T + 24)).toNat
  have hAT : A ≤ T.toNat + 88 := by omega
  have hB : Benign (T.toNat + 88) sp0 A s.memory t.memory := benign_mono hP.1 le_rfl le_rfl hV
  have hfr := wChain_frame (M' := t.memory) hsp0 hHb (sp0 - (T.toNat + 88)) (T.toNat + 88) A A
    (rd s.memory T) rfl hAT (fun hn => recW_top (wChain_unfold htail hn).2.2.1) hB htail
  have hmo := wChain_mono (lo' := q.sp) (U' := A) (by omega) le_rfl hfr.1
  have hW1 := w_benign hW hWm hB hrec.1
  have hloc' : WLoc DB (rd s.memory T) R' Mo S N G t.locals :=
    ⟨by rw [hlocs _ (by decide) (by decide) (by decide)]; exact hdb, htop, hres,
      by rw [hlocs _ (by decide) (by decide) (by decide)]; exact hmode,
      fun h => absurd h hMo2, fun h => absurd h hMo1,
      by rw [hlocs _ (by decide) (by decide) (by decide)]; exact hgo⟩
  refine ⟨⟨q, rd s.memory T, R', Mo, S, N, G, A, hq, hloc', hsp0, hHb, hW1, hqo, by omega,
    hrec.1, by unfold arrSz at htop'; split at htop' <;> omega, hmo.1,
    fun _ _ => Or.inr ⟨hR'.1, hR'.2⟩, fun h => absurd h hMo1, fun h => absurd h hMo2⟩, ?_⟩
  rw [wdPhi_of hq hloc' hG, wdPhi_of hp hloc hG, hmo.2, hfr.2, wPot_unfold hT h1 h2]
  have hpsi := psi_pos s.memory T
  have hdiv := Nat.mul_le_mul_right (wdRecW C1 C2 C0) (div88_mono (show q.sp - heapEnd ≤ p.sp - heapEnd by omega))
  have hu : C0 + 1 ≤ wdUnit C1 C2 C0 := Nat.le_max_left _ _
  have hmul : wdUnit C1 C2 C0 ≤ psi s.memory T * wdUnit C1 C2 C0 := Nat.le_mul_of_pos_left _ (by omega)
  rw [Nat.add_mul]
  omega

/-- Advance helper for `wdPhi`: `wPot` drops by `3`, `mode: 0 → 2`, `sp` unchanged → drops by `≥ 1`! -/
theorem close_adv_phi {W : BitVec 64 → Nat → Mem → Prop} (hW : WFrame W) {DB : BitVec 64}
    {H sp0 C1 C2 C0 : Nat} {s t : State σ} {p : Ptrs} {T R Mo S N G : BitVec 64} {U : Nat}
    (hp : ptrsOf s = some p)
    (hloc : WLoc DB T R Mo S N G s.locals) (hG : G ≠ 0) (hMo1 : Mo ≠ 1) (hMo2 : Mo ≠ 2)
    (hcore : WCore W DB H sp0 s.memory p T R Mo S N U) (hT : T ≠ 0)
    (hkind : rd s.memory (T + 8) ≠ 1) (hq : ptrsOf t = some p) {I' : BitVec 64}
    (hI' : I' = rd s.memory (T + 32) + 1) (hI16 : I'.toNat < 16)
    (hlocs : ∀ x ∈ wdVars, x ≠ nm "slot" → x ≠ nm "mode" → t.locals.lookup x = s.locals.lookup x)
    (hslot : t.locals.lookup (nm "slot") = some (.val (.word I')))
    (hmode : t.locals.lookup (nm "mode") = some (.val (.word 2)))
    {M3 : Mem} (hP : PopInv s.memory T sp0 ((rd s.memory (T + 24)).toNat + 272) M3)
    (hmem : t.memory = upd M3 (T + 32) (.word I')) :
    WPostPhi W DB H sp0 C1 C2 C0 (wdPhi C1 C2 C0 sp0 s - 1) none t := by
  intro _
  have hloc0 := hloc
  obtain ⟨hdb, htop, hres, -, -, hcn, hgo⟩ := hloc0
  obtain ⟨hsp0, hHb, hWm, hord, hsp, hHU, hUhp, hch, -, -, -⟩ := hcore
  obtain ⟨hhp, hesp⟩ := lt_heapEnd_sp hord
  have hUlo : U ≤ p.sp := by omega
  obtain ⟨h1, h2, hrec, -⟩ := wChain_unfold hch hT
  have hI : (rd s.memory (T + 32)).toNat < 16 := ((hrec.2.2 hkind).2.2.1)
  have hI'v : I'.toNat = (rd s.memory (T + 32)).toNat + 1 := by subst hI'; bv_omega
  have hadv := adv_chain hsp0 hHb hUlo hT hch hkind hP hI16
  rw [← hmem] at hadv
  have hB : Benign (T.toNat + 88) sp0 (rd s.memory (T + 24)).toNat s.memory t.memory := by
    intro b hb
    have htopr := recW_top hrec
    have hsz : arrSz s.memory T = 272 := by unfold arrSz; rw [if_neg hkind]
    by_cases e : b = T + 32
    · subst e
      rw [toNat_add_bv (by simp; simp only [scratchEnd] at hsp0; omega)]
      have : (32 : BitVec 64).toNat = 32 := rfl
      rw [this]; exact ⟨Or.inl (by omega), Or.inr (by omega)⟩
    · rw [hmem, upd_out e] at hb; obtain ⟨x1, x2⟩ := hP.1 b hb; exact ⟨x1, by omega⟩
  have hW1 := w_benign hW hWm (benign_mono hB le_rfl le_rfl le_rfl) hrec.1
  have h8 : rd t.memory (T + 8) = rd s.memory (T + 8) := by
    rw [hmem, rd_upd, if_neg (by bv_omega)]; exact rd_eq_of (hP.2 8 (by decide))
  have h32 : rd t.memory (T + 32) = I' := by rw [hmem, rd_upd, if_pos rfl]
  have hloc' : WLoc DB T R 2 I' N G t.locals :=
    ⟨by rw [hlocs _ (by decide) (by decide) (by decide)]; exact hdb,
      by rw [hlocs _ (by decide) (by decide) (by decide)]; exact htop,
      by rw [hlocs _ (by decide) (by decide) (by decide)]; exact hres, hmode, fun _ => hslot,
      fun h => absurd h (by decide),
      by rw [hlocs _ (by decide) (by decide) (by decide)]; exact hgo⟩
  refine ⟨⟨p, T, R, 2, I', N, G, U, hq, hloc', hsp0, hHb, hW1, hord, hsp, hHU, hUhp, hadv.1,
    fun _ h => absurd rfl h, fun h => absurd h (by decide),
    fun _ => ⟨hT, fun h => absurd (h8 ▸ h) hkind, fun _ => h32.symm⟩⟩, ?_⟩
  rw [wdPhi_of hq hloc' hG, wdPhi_of hp hloc hG, hadv.2, wPot_unfold hT h1 h2]
  unfold psi; rw [if_neg hkind, wdModeW_2', wdModeW_other C1 C2 hMo1 hMo2]
  have h3 : (3 * (15 - I'.toNat) + 1) + 3 = 3 * (15 - (rd s.memory (T + 32)).toNat) + 1 := by omega
  have h3u : (C1 + 1) + (C2 + 1) + 1 ≤ 3 * wdUnit C1 C2 C0 := by
    have : (C1 + 1 + (C2 + 1) + 3) / 3 ≤ wdUnit C1 C2 C0 := Nat.le_max_right _ _
    omega
  rw [← h3]
  simp only [Nat.add_mul, Nat.one_mul]
  omega

/-- Target `B_step` for Mode 0 determined solely from the entry state `s`:
`0` if `T = 0` or `wdAdv` (`T ≠ 0 ∧ kind ≠ 1 ∧ I < 15`), else `C0`. -/
def m0StepB (C0 : Nat) (s : State σ) : Nat :=
  let T := wl s (nm "top")
  if T = 0 then 0
  else if rd s.memory (T + 8) = 1 then C0
  else if (rd s.memory (T + 32)).toNat < 15 then 0
  else C0

theorem m0StepB_le (C0 : Nat) (s : State σ) : m0StepB C0 s ≤ C0 := by
  unfold m0StepB; dsimp only; split <;> (try split) <;> (try split) <;> omega

theorem wdPhi_ext {W : BitVec 64 → Nat → Mem → Prop} (hW : WFrame W)
    {DB : BitVec 64} {H sp0 C1 C2 C0 : Nat} {s : State σ} {p : Ptrs} {T R Mo S N G : BitVec 64} {U : Nat}
    (hp : ptrsOf s = some p) (hloc : WLoc DB T R Mo S N G s.locals) (hG : G ≠ 0) (hMo1 : Mo ≠ 1)
    (hMo2 : Mo ≠ 2) (hcore : WCore W DB H sp0 s.memory p T R Mo S N U) (hT : T ≠ 0) :
    Hoare σ guestCtx (fun u => (Agree s u ∧ u.globals = s.globals) ∧ PopInv s.memory T sp0 U u.memory)
      wdExt (WPostPhi W DB H sp0 C1 C2 C0 (wdPhi C1 C2 C0 sp0 s - (C0 + 1))) := by
  have hcore' := hcore
  obtain ⟨hsp0, hHb, hWm, hord, hsp, hHU, hUhp, hch, -, -, -⟩ := hcore'
  obtain ⟨hhp, hesp⟩ := lt_heapEnd_sp hord
  obtain ⟨h1, h2, hrec, -⟩ := wChain_unfold hch hT
  have hT88 : T.toNat + 88 < 2 ^ 64 := by simp only [scratchEnd] at hsp0; omega
  have htopr := recW_top hrec
  have hsz : 32 ≤ arrSz s.memory T := by unfold arrSz; split <;> omega
  unfold wdExt
  refine hoare_guard_seq (funRet_mpt_fail guestCtx_code) ?_
  refine hoare_dec fun u _ ⟨⟨⟨hA, hg⟩, hP⟩, _⟩ vck _ _ => ?_
  refine hoare_conseq (P := fun u' => (Agree s u' ∧ u'.globals = s.globals) ∧ PopInv s.memory T sp0 U u'.memory) ?_
    (fun u' _ hu' => by subst hu'; exact ⟨⟨agree_set (by decide) _ hA, hg⟩, hP⟩)
    (fun r t _ _ h => wPostPhi_restore (y := nm "ck") (by decide) _ h)
  unfold wdExtCk
  refine hoare_guard_seq (funRet_mpt_fail guestCtx_code) ?_
  refine hoare_decCallS (freshFoot_node_new_ext guestCtx_code) fun u _ ⟨⟨⟨hA, hg⟩, hP⟩, _⟩ vs _ callee v st hR _ _ => ?_
  have hpu : ptrsOf u = some p := (ptrsOf_frame hg).trans hp
  obtain ⟨p', hp', hord', hmono, hfresh, e, rfl, he1, he2⟩ := hR _ rfl p hpu hord trivial
  obtain ⟨m1, m2, m3⟩ := hmono
  obtain ⟨hhp', hesp'⟩ := lt_heapEnd_sp hord'
  have hP2 : PopInv s.memory T sp0 U st.memory := popInv_fresh hP (q := p) (by omega) hsp0 h2 hUhp hfresh
  let F : State σ → Prop := fun t => Agree s t ∧ t.globals = st.globals ∧ t.locals.lookup (nm "ex") = some (.val (.word e))
  have hF : MemFreeP F := fun t m h => h
  refine hoare_conseq (P := fun t => F t ∧ PopInv s.memory T sp0 U t.memory) ?_
    (fun t _ ht => by subst ht; exact ⟨⟨agree_set (by decide) _ hA, rfl, lk_set_self _ _ _⟩, hP2⟩)
    (fun r t _ _ h => wPostPhi_restore (y := nm "ex") (by decide) _ h)
  unfold wdExtK
  have hstore : ∀ j : Nat, j < 56 → ∀ t, F t → ∀ A, ev t (.op .add [lv (nm "ex"), cw j]) =
      some (.val (.word A)) → A.toNat < T.toNat ∧ (A.toNat < heapBase ∨ U ≤ A.toNat) := by
    intro j hj t ht A hA; rw [ev_add_cw ht.2.2] at hA; cases hA; rw [toNat_add_lt (by omega)]; exact ⟨by omega, Or.inr (by omega)⟩
  refine hoare_seq_none (hoare_store_low hF hT88 (hstore 8 (by decide)) (fun t _ => wordE_ld t _)) ?_
  refine hoare_seq_none (hoare_store_low hF hT88 (hstore 16 (by decide)) (fun t _ => wordE_ld t _)) ?_
  have htopL : ∀ t, F t → t.locals.lookup (nm "top") = some (.val (.word T)) := fun t ht => (ht.1 _ (by decide)).trans hloc.2.1
  refine hoare_seq_none (R' := fun t => (∀ x ∈ wdVars, x ≠ nm "top" → t.locals.lookup x = s.locals.lookup x) ∧
      t.globals = st.globals ∧ t.locals.lookup (nm "ex") = some (.val (.word e)) ∧
      t.locals.lookup (nm "top") = some (.val (.word (rd s.memory T))) ∧ PopInv s.memory T sp0 U t.memory)
    (hoare_assign fun t _ ⟨⟨hA, hg, hex⟩, hP⟩ v hv _ => ⟨rfl, ?_⟩) ?_
  · have hv' := ev_ld (htopL t ⟨hA, hg, hex⟩) 0 v hv
    have e0 : rd t.memory (T + BitVec.ofNat 64 0) = rd s.memory T := by rw [rd_eq_of (hP.2 _ (by decide))]; simp
    rw [e0] at hv'; subst hv'
    exact ⟨fun x hx hxt => by rw [lk_set_ne _ _ (Ne.symm hxt)]; exact hA x hx, hg,
      by rw [lk_set_ne _ _ (by decide)]; exact hex, lk_set_self _ _ _, hP⟩
  refine hoare_assign fun t _ ⟨hA, hg, hex, htop, hP⟩ v hv _ => ?_
  rw [ev_lv, hex] at hv; cases hv
  exact close_pop_phi hW hp hloc hG hMo1 hMo2 hcore hT ((ptrsOf_frame hg).trans hp') hord' m3 m1
    (fun x hx h1 h2 => by rw [lk_set_ne _ _ (Ne.symm h2)]; exact hA x hx h1)
    (by rw [lk_set_ne _ _ (by decide)]; exact htop) (lk_set_self _ _ _) ⟨by omega, by omega⟩ hP (by omega)

theorem wdPhi_branch {W : BitVec 64 → Nat → Mem → Prop} (hW : WFrame W)
    (hri : FreshFoot σ guestCtx (nm "rlp_item") (fun _ _ => True) (fun _ _ _ _ _ => True))
    {DB : BitVec 64} {H sp0 C1 C2 C0 : Nat} {s : State σ} {p : Ptrs} {T R Mo S N G : BitVec 64} {U : Nat}
    (hp : ptrsOf s = some p) (hloc : WLoc DB T R Mo S N G s.locals) (hG : G ≠ 0) (hMo1 : Mo ≠ 1)
    (hMo2 : Mo ≠ 2) (hcore : WCore W DB H sp0 s.memory p T R Mo S N U) (hT : T ≠ 0)
    (hkind : rd s.memory (T + 8) ≠ 1) :
    Hoare σ guestCtx (fun u => (Agree s u ∧ u.globals = s.globals) ∧ PopInv s.memory T sp0 U u.memory)
      wdBranch (WPostPhi W DB H sp0 C1 C2 C0 (wdPhi C1 C2 C0 sp0 s - (m0StepB C0 s + 1))) := by
  have hcore' := hcore
  obtain ⟨hsp0, hHb, hWm, hord, hsp, hHU, hUhp, hch, -, -, -⟩ := hcore'
  obtain ⟨hhp, hesp⟩ := lt_heapEnd_sp hord
  obtain ⟨h1, h2, hrec, -⟩ := wChain_unfold hch hT
  have hT88 : T.toNat + 88 < 2 ^ 64 := by simp only [scratchEnd] at hsp0; omega
  obtain ⟨hA0, -, hBr⟩ := hrec
  obtain ⟨b1, b2, hI16, -⟩ := hBr hkind
  set BR := rd s.memory (T + 16); set ARR := rd s.memory (T + 24); set I := rd s.memory (T + 32)
  set V := ARR.toNat + 272
  have hVT : V ≤ T.toNat := by omega
  have htopS := hloc.2.1; have hresS := hloc.2.2.1
  have hm0B : m0StepB C0 s = if I.toNat < 15 then 0 else C0 := by
    unfold m0StepB; rw [wl_of htopS, if_neg hT, if_neg hkind]
  unfold wdBranch
  refine hoare_dec fun u _ ⟨⟨hA, hg⟩, hP⟩ vbr hvbr _ => ?_
  have hbr : vbr = .val (.word BR) := by rw [ev_ld ((hA _ (by decide)).trans htopS) 16 _ hvbr, rd_eq_of (hP.2 (BitVec.ofNat 64 16) (by decide))]; rfl
  subst hbr
  refine hoare_conseq (P := fun u' => u' = setVarHOLFinite (nm "br") (.val (.word BR)) u) ?_
    (fun _ _ h => h) (fun r t _ _ h => wPostPhi_restore (y := nm "br") (by decide) _ h)
  refine hoare_dec fun u1 _ hu1 vi hvi _ => ?_
  subst hu1
  have hi : vi = .val (.word I) := by
    have := ev_ld (s := setVarHOLFinite (nm "br") (.val (.word BR)) u)
      (by rw [lk_set_ne _ _ (by decide)]; exact (hA _ (by decide)).trans htopS) 32 _ hvi
    have e : (setVarHOLFinite (nm "br") (.val (.word BR)) u).memory = u.memory := rfl
    rw [this, e, rd_eq_of (hP.2 (BitVec.ofNat 64 32) (by decide))]; rfl
  subst hi
  refine hoare_conseq (P := fun u' => u' = setVarHOLFinite (nm "i") (.val (.word I))
      (setVarHOLFinite (nm "br") (.val (.word BR)) u)) ?_
    (fun _ _ h => h) (fun r t _ _ h => wPostPhi_restore (y := nm "i") (by decide) _ h)
  set u2 := setVarHOLFinite (nm "i") (.val (.word I)) (setVarHOLFinite (nm "br") (.val (.word BR)) u)
  have hA2 : Agree s u2 := agree_set (by decide) _ (agree_set (by decide) _ hA)
  have hbr2 : u2.locals.lookup (nm "br") = some (.val (.word BR)) := by rw [lk_set_ne _ _ (by decide), lk_set_self]
  have hi2 : u2.locals.lookup (nm "i") = some (.val (.word I)) := lk_set_self _ _ _
  unfold wdBrI
  let F : State σ → Prop := fun t => Agree s t ∧ t.globals = s.globals ∧
    t.locals.lookup (nm "br") = some (.val (.word BR)) ∧ t.locals.lookup (nm "i") = some (.val (.word I))
  have hF : MemFreeP F := fun t m h => h
  have htopF : ∀ t, F t → t.locals.lookup (nm "top") = some (.val (.word T)) := fun t ht => (ht.1 _ (by decide)).trans htopS
  refine hoare_pre (P := fun t => F t ∧ PopInv s.memory T sp0 V t.memory) ?_
    (fun t _ ht => by subst ht; exact ⟨⟨hA2, hg, hbr2, hi2⟩, popInv_monoV hP (by omega)⟩)
  refine hoare_seq_none (hoare_store_low hF hT88 (fun t ht A hA => ?_)
    (fun t ht => wordE_lw ((ht.1 _ (by decide)).trans hresS))) ?_
  · rw [ev_add3 (ev_lw ht.2.2.1) (ev_cw _ 32) (ev_mul2 (ev_lw ht.2.2.2) (ev_cw _ 8))] at hA
    simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hA; subst hA
    have e : (BR + (BitVec.ofNat 64 32 + I * BitVec.ofNat 64 8)).toNat = BR.toNat + 32 + 8 * I.toNat := by
      rw [BitVec.toNat_add, BitVec.toNat_add, BitVec.toNat_mul]; simp only [BitVec.toNat_ofNat]; omega
    rw [e]; exact ⟨by omega, Or.inr (by omega)⟩
  refine hoare_seq_none (R' := fun t => F t ∧ PopInv s.memory T sp0 V t.memory)
    (hoare_ite (hoare_pre (hoare_store_rec hF hT88 (by decide) (by decide) hVT htopF
      (fun t _ => wordE_op t _ _)) fun _ _ h => h.1)
      (hoare_skip fun _ _ h => ⟨rfl, h.1⟩)) ?_
  let F2 : State σ → Prop := fun t => Agree s t ∧ t.globals = s.globals ∧
    t.locals.lookup (nm "br") = some (.val (.word BR)) ∧
    t.locals.lookup (nm "i") = some (.val (.word (I + BitVec.ofNat 64 1)))
  have hF2 : MemFreeP F2 := fun t m h => h
  refine hoare_seq_none (R' := fun t => F2 t ∧ PopInv s.memory T sp0 V t.memory)
    (hoare_assign fun t _ ⟨⟨hA, hg, hb, hii⟩, hP⟩ v hv _ => ?_) ?_
  · rw [ev_add2 (ev_lw hii) (ev_cw _ 1)] at hv; cases hv
    exact ⟨rfl, ⟨agree_set (by decide) _ hA, hg, by rw [lk_set_ne _ _ (by decide)]; exact hb, lk_set_self _ _ _⟩, hP⟩
  refine hoare_ite ?_ ?_
  · -- `i + 1 < 16` → `I < 15`, so `m0StepB C0 s = 0`, `close_adv_phi` drops by `≥ 1`!
    intro t hctx ⟨⟨⟨hA, hg, hb, hii⟩, hP⟩, hc⟩
    obtain ⟨w, hw, hw0⟩ := hc
    obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
    rw [ev_lw hii] at hx; rw [ev_cw] at hy; cases hx; cases hy
    have hI' := less16 hI16 hxy
    have hI15 : I.toNat < 15 := by
      have : (I + BitVec.ofNat 64 1).toNat = I.toNat + 1 := by
        rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega
      omega
    have hm0_0 : m0StepB C0 s = 0 := by rw [hm0B, if_pos hI15]
    rw [hm0_0]
    unfold wdAdv
    have htop' : t.locals.lookup (nm "top") = some (.val (.word T)) := (hA _ (by decide)).trans htopS
    refine (hoare_seq_eq (hoare_store_eq (ev_add_cw htop' 32) (ev_lw hii))
      (hoare_seq_eq (hoare_assign_eq (ev_lw hii)) (hoare_assign_fin (ev_cw _ 2) ?_))) t hctx rfl
    exact close_adv_phi hW hp hloc hG hMo1 hMo2 hcore hT hkind ((ptrsOf_frame hg).trans hp) rfl hI'
      (fun x hx h1 h2 => by rw [lk_set_ne _ _ (Ne.symm h2), lk_set_ne _ _ (Ne.symm h1)]; exact hA x hx)
      (by rw [lk_set_ne _ _ (by decide), lk_set_self]; rfl) (lk_set_self _ _ _) hP rfl
  · -- `¬ (i + 1 < 16)` → `I = 15`, so `m0StepB C0 s = C0`, `close_pop_phi` drops by `≥ C0 + 1`!
    intro t hctx ⟨⟨⟨hA, hg, hb, hii⟩, hP⟩, hc0⟩
    have hI15 : ¬ I.toNat < 15 := by
      obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc0
      rw [ev_lw hii] at hx; rw [ev_cw] at hy; cases hx; cases hy
      intro hlt
      have h1 : (I + BitVec.ofNat 64 1).toNat < 16 := by
        rw [BitVec.toNat_add, BitVec.toNat_ofNat]; omega
      have h2 : wordCmpHOL .less (I + BitVec.ofNat 64 1) (BitVec.ofNat 64 16) = true := by
        have hIeq : I = BitVec.ofNat 64 I.toNat := by simp
        rw [hIeq]
        have key : ∀ n, n < 15 → wordCmpHOL .less (BitVec.ofNat 64 n + BitVec.ofNat 64 1)
            (BitVec.ofNat 64 16) = true := by decide
        exact key I.toNat hlt
      rw [h2] at hxy; cases hxy
    have hm0_C0 : m0StepB C0 s = C0 := by rw [hm0B, if_neg hI15]
    rw [hm0_C0]
    refine (?_ : Hoare σ guestCtx (fun u => u = t) _ _) t hctx rfl
    unfold wdBrPop
    refine hoare_dec fun t1 _ ht1 va _ _ => ?_
    subst t1
    refine hoare_conseq (P := fun u' => u' = setVarHOLFinite (nm "arr2") va t) ?_
      (fun _ _ h => h) (fun r t _ _ h => wPostPhi_restore (y := nm "arr2") (by decide) _ h)
    refine hoare_decCallS hri fun t2 _ ht2 vs _ callee v st hR _ hsh => ?_
    subst ht2
    have hpt : ptrsOf (setVarHOLFinite (nm "arr2") va t) = some p := (ptrsOf_frame hg).trans hp
    obtain ⟨p', hp', hord', hmono, hfresh, -⟩ := hR _ rfl p hpt hord trivial
    obtain ⟨m1, m2, m3⟩ := hmono
    have hP2 : PopInv s.memory T sp0 V st.memory := popInv_fresh hP (q := p) (by omega) hsp0 h2 (by omega) hfresh
    obtain ⟨ws, hwl, rfl⟩ := eq_wv_of_shapeEq' (k := 4) hsh
    let Fz : State σ → Prop := fun t => Agree s t ∧ t.globals = st.globals ∧
      t.locals.lookup (nm "br") = some (.val (.word BR)) ∧ t.locals.lookup (nm "bv") = some (wv ws)
    have hFz : MemFreeP Fz := fun t m h => h
    refine hoare_conseq (P := fun t => Fz t ∧ PopInv s.memory T sp0 V t.memory) ?_
      (fun t' _ ht' => by
        subst ht'
        exact ⟨⟨agree_set (by decide) _ (agree_set (by decide) _ hA), rfl,
          by rw [lk_set_ne _ _ (by decide)]; show (setVarHOLFinite _ _ t).locals.lookup _ = _
             rw [lk_set_ne _ _ (by decide)]; exact hb, lk_set_self _ _ _⟩, hP2⟩)
      (fun r t _ _ h => wPostPhi_restore (y := nm "bv") (by decide) _ h)
    refine hoare_dec fun t3 _ ⟨⟨hA3, hg3, hb3, hbv3⟩, hP3⟩ vo _ _ => ?_
    refine hoare_conseq (P := fun t => Fz t ∧ PopInv s.memory T sp0 V t.memory) ?_
      (fun t' _ ht' => by
        subst ht'
        exact ⟨⟨agree_set (by decide) _ hA3, hg3, by rw [lk_set_ne _ _ (by decide)]; exact hb3,
          by rw [lk_set_ne _ _ (by decide)]; exact hbv3⟩, hP3⟩)
      (fun r t _ _ h => wPostPhi_restore (y := nm "occ") (by decide) _ h)
    have hbvw : ∀ t, Fz t → ∀ (i : Nat) v, ev t (.rfield i (lv (nm "bv"))) = some v →
        ∃ x : BitVec 64, v = .val (.word x) := by
      intro t ht i v hv; rw [ev_rfield (by rw [ev_lv]; exact ht.2.2.2)] at hv
      simp only [wv, List.getElem?_map] at hv; obtain ⟨w, -, rfl⟩ := Option.map_eq_some_iff.mp hv; exact ⟨w, rfl⟩
    have hstoreB : ∀ j : Nat, j < 176 → ∀ t, Fz t → ∀ A, ev t (.op .add [lv (nm "br"), cw j]) =
        some (.val (.word A)) → A.toNat < T.toNat ∧ (A.toNat < heapBase ∨ V ≤ A.toNat) := by
      intro j hj t ht A hA; rw [ev_add_cw ht.2.2.1] at hA; cases hA; rw [toNat_add_lt (by omega)]; exact ⟨by omega, Or.inr (by omega)⟩
    unfold wdOccK
    refine hoare_seq_none (R' := fun t => Fz t ∧ PopInv s.memory T sp0 V t.memory)
      (hoare_ite (hoare_pre ?_ fun _ _ h => h.1) (hoare_skip fun _ _ h => ⟨rfl, h.1⟩)) ?_
    · refine hoare_seq_none (hoare_store_low hFz hT88 (hstoreB 160 (by decide)) (fun t ht => hbvw t ht 1)) ?_
      refine hoare_seq_none (hoare_store_low hFz hT88 (hstoreB 168 (by decide)) (fun t ht => hbvw t ht 2)) ?_
      refine hoare_ite (hoare_assign fun t _ ⟨⟨⟨hA, hg, hb, hbv⟩, hP⟩, _⟩ v _ _ => ⟨rfl,
        ⟨agree_set (by decide) _ hA, hg, by rw [lk_set_ne _ _ (by decide)]; exact hb,
          by rw [lk_set_ne _ _ (by decide)]; exact hbv⟩, hP⟩)
        (hoare_skip fun _ _ h => ⟨rfl, h.1⟩)
    refine hoare_guard_seq (funRet_mpt_fail guestCtx_code) ?_
    refine hoare_pre (P := fun t => Fz t ∧ PopInv s.memory T sp0 V t.memory) ?_ (fun _ _ h => h.1)
    unfold wdBrFin
    refine hoare_seq_none (hoare_store_low hFz hT88 (hstoreB 8 (by decide)) (fun t _ => wordE_ld t _)) ?_
    refine hoare_seq_none (hoare_store_low hFz hT88 (hstoreB 16 (by decide)) (fun t _ => wordE_ld t _)) ?_
    refine hoare_seq_none (R' := fun t => (∀ x ∈ wdVars, x ≠ nm "top" → t.locals.lookup x = s.locals.lookup x) ∧
        t.globals = st.globals ∧ t.locals.lookup (nm "br") = some (.val (.word BR)) ∧
        t.locals.lookup (nm "top") = some (.val (.word (rd s.memory T))) ∧ PopInv s.memory T sp0 V t.memory)
      (hoare_assign fun t _ ⟨⟨hA, hg, hb, hbv⟩, hP⟩ v hv _ => ⟨rfl, ?_⟩) ?_
    · have hv' := ev_ld ((hA _ (by decide)).trans htopS) 0 v hv
      have e0 : rd t.memory (T + BitVec.ofNat 64 0) = rd s.memory T := by rw [rd_eq_of (hP.2 _ (by decide))]; simp
      rw [e0] at hv'; subst hv'
      exact ⟨fun x hx hxt => by rw [lk_set_ne _ _ (Ne.symm hxt)]; exact hA x hx, hg,
        by rw [lk_set_ne _ _ (by decide)]; exact hb, lk_set_self _ _ _, hP⟩
    refine hoare_assign fun t _ ⟨hA, hg, hb, htop, hP⟩ v hv _ => ?_
    rw [ev_lv, hb] at hv; cases hv
    exact close_pop_phi hW hp hloc hG hMo1 hMo2 hcore hT ((ptrsOf_frame hg).trans hp') hord' m3 m1
      (fun x hx h1 h2 => by rw [lk_set_ne _ _ (Ne.symm h2)]; exact hA x hx h1)
      (by rw [lk_set_ne _ _ (by decide)]; exact htop) (lk_set_self _ _ _)
      ⟨show ARR.toNat ≤ BR.toNat by omega, by omega⟩ hP (show ARR.toNat ≤ V by unfold V; omega)

theorem wdPhi_m0 {W : BitVec 64 → Nat → Mem → Prop} (hW : WFrame W)
    (hri : FreshFoot σ guestCtx (nm "rlp_item") (fun _ _ => True) (fun _ _ _ _ _ => True))
    {DB : BitVec 64} {H sp0 C1 C2 C0 : Nat} :
    ∀ s : State σ, InCtx s guestCtx →
      (∃ (p : Ptrs) (T R Mo S N G : BitVec 64) (U : Nat), ptrsOf s = some p ∧
        WLoc DB T R Mo S N G s.locals ∧ G ≠ 0 ∧ Mo ≠ 1 ∧ Mo ≠ 2 ∧
        WCore W DB H sp0 s.memory p T R Mo S N U) →
      Hoare σ guestCtx (fun t => t = s) wdM0
        (WPostPhi W DB H sp0 C1 C2 C0 (wdPhi C1 C2 C0 sp0 s - (m0StepB C0 s + 1))) := by
  intro s hs ⟨p, T, R, Mo, S, N, G, U, hp, hloc, hG, hMo1, hMo2, hcore⟩
  unfold wdM0
  refine hoare_ite ?_ ?_
  · intro s' hs' ⟨hs'eq, hc⟩; subst s'
    have hT0 : T = 0 := by have := eq_of_then (ev_lw hloc.2.1) hc; simpa using this
    have hm0_0 : m0StepB C0 s = 0 := by unfold m0StepB; rw [wl_of hloc.2.1, if_pos hT0]
    rw [hm0_0]
    refine hoare_assign_fin (s0 := s) (ev_cw _ 0) ?_ s hs' rfl
    intro _
    obtain ⟨hdb, htop, hres, hmode, hsl, hcn, -⟩ := hloc
    refine ⟨⟨p, T, R, Mo, S, N, BitVec.ofNat 64 0, U, (ptrsOf_frame rfl).trans hp,
      ⟨by rw [lk_set_ne _ _ (by decide)]; exact hdb, by rw [lk_set_ne _ _ (by decide)]; exact htop,
        by rw [lk_set_ne _ _ (by decide)]; exact hres, by rw [lk_set_ne _ _ (by decide)]; exact hmode,
        fun h => by rw [lk_set_ne _ _ (by decide)]; exact hsl h,
        fun h => ⟨by rw [lk_set_ne _ _ (by decide)]; exact (hcn h).1,
          by rw [lk_set_ne _ _ (by decide)]; exact (hcn h).2⟩, lk_set_self _ _ _⟩, hcore⟩, ?_⟩
    rw [wdPhi_go0 (by simpa using lk_set_self s (nm "go") (.val (.word (BitVec.ofNat 64 0))))]; omega
  · intro s' hs' ⟨hs'eq, hc⟩; subst s'
    have hT : T ≠ 0 := by have := ne_of_else (ev_lw hloc.2.1) hc; simpa using this
    have hcore' := hcore
    obtain ⟨hsp0, hHb, hWm, hord, hsp, hHU, hUhp, hch, hres0, -, -⟩ := hcore'
    obtain ⟨hhp, hesp⟩ := lt_heapEnd_sp hord
    obtain ⟨h1, h2, hrec, -⟩ := wChain_unfold hch hT
    have hT88 : T.toNat + 88 < 2 ^ 64 := by simp only [scratchEnd] at hsp0; omega
    refine (?_ : Hoare σ guestCtx (fun u => u = s) _ _) s hs' rfl
    refine hoare_dec fun s1 _ hs1 vh hvh _ => ?_
    subst s1
    rw [ev_ld hloc.2.1 80 _ hvh]
    set HS := rd s.memory (T + BitVec.ofNat 64 80)
    let F : State σ → Prop := fun t => Agree s t ∧ t.globals = s.globals ∧ t.locals.lookup (nm "hash") = some (.val (.word HS))
    have hF : MemFreeP F := fun t m h => h
    refine hoare_conseq (P := fun t => F t ∧ PopInv s.memory T sp0 U t.memory) ?_
      (fun t _ ht => by subst ht; exact ⟨⟨agree_set (by decide) _ (fun _ _ => rfl), rfl, lk_set_self _ _ _⟩, popInv_refl _ _ _ _⟩)
      (fun r t _ _ h => wPostPhi_restore (y := nm "hash") (by decide) _ h)
    unfold wdPopK
    refine hoare_seq_none (R' := fun t => F t ∧ PopInv s.memory T sp0 U t.memory)
      (hoare_ite (hoare_pre (hoare_store_low hF hT88 (fun t ht A hA => ?_)
          (fun t ht => wordE_lw ht.2.2)) fun _ _ h => h.1)
        (hoare_skip fun _ _ h => ⟨rfl, h.1⟩)) ?_
    · rw [ev_add_cw ((ht.1 _ (by decide)).trans hloc.2.2.1)] at hA; cases hA
      rcases hres0 hMo1 hMo2 with e | ⟨e1, e2⟩
      · subst e; have : (0 + BitVec.ofNat 64 24 : BitVec 64).toNat = 24 := rfl; rw [this]
        have hE24 : (24 : Nat) < heapEnd := by decide
        have hB24 : (24 : Nat) < heapBase := by decide
        exact ⟨by omega, Or.inl hB24⟩
      · rw [toNat_add_lt (by omega)]; exact ⟨by omega, Or.inr (by omega)⟩
    · refine hoare_ite ?_ ?_
      · intro t hctx ⟨⟨⟨hA, hg, _⟩, hP⟩, hc1⟩
        have hk1 := ld_then ((hA _ (by decide)).trans hloc.2.1) hc1
        rw [rd_eq_of (hP.2 (BitVec.ofNat 64 8) (by decide))] at hk1
        have hk1' : rd s.memory (T + 8) = 1 := by simpa using hk1
        have hm0_C0 : m0StepB C0 s = C0 := by unfold m0StepB; rw [wl_of hloc.2.1, if_neg hT, if_pos hk1']
        rw [hm0_C0]
        exact wdPhi_ext hW hp hloc hG hMo1 hMo2 hcore hT t hctx ⟨⟨hA, hg⟩, hP⟩
      · intro t hctx ⟨⟨⟨hA, hg, _⟩, hP⟩, hc1⟩
        have hk1 := ld_else ((hA _ (by decide)).trans hloc.2.1) hc1
        rw [rd_eq_of (hP.2 (BitVec.ofNat 64 8) (by decide))] at hk1
        exact wdPhi_branch hW hri hp hloc hG hMo1 hMo2 hcore hT (by simpa using hk1) t hctx ⟨⟨hA, hg⟩, hP⟩

/-! ## 4. Main weighted loop bound for `_decode_witness_node_body` -/

theorem wd_loop_costP_weighted {W : BitVec 64 → Nat → Mem → Prop} (hW : WFrame W) {H : Nat}
    (hds : FreshFoot σ guestCtx (nm "_decode_step") (DecPreS H) (DecQ H))
    (hrs : FreshFoot σ guestCtx (nm "_resolve_step") (ResPre W H) (ResQ H))
    (hri : FreshFoot σ guestCtx (nm "rlp_item") (fun _ _ => True) (fun _ _ _ _ _ => True))
    {DB : BitVec 64} {sp0 C1 C2 C0 : Nat}
    (hM1 : Inv.CostP σ guestCtx (fun s => WI W DB H sp0 s ∧ wl s (nm "mode") = 1) wdM1 C1)
    (hM2 : Inv.CostP σ guestCtx (fun s => WI W DB H sp0 s ∧ wl s (nm "mode") = 2) wdM2 C2)
    (hM0 : ∀ s, InCtx s guestCtx → WI W DB H sp0 s → wl s (nm "mode") ≠ 1 → wl s (nm "mode") ≠ 2 →
      Inv.CostP σ guestCtx (fun t => t = s) wdM0 (m0StepB C0 s)) :
    ∀ s : State σ, InCtx s guestCtx → WI W DB H sp0 s →
      Good (evaluateHOLFiniteState s (.while goCond wdLoopBody)).1 →
      s.clock ≤ (evaluateHOLFiniteState s (.while goCond wdLoopBody)).2.clock +
        (wdPhi C1 C2 C0 sp0 s + max C1 (max C2 C0) + 1) := by
  intro s hs hI hg
  have haux := Rlp.LcFast.costP_while_weighted_aux (X := guestCtx) (I := WI W DB H sp0)
    (c := goCond) (body := wdLoopBody) (wdPhi C1 C2 C0 sp0) (max C1 (max C2 C0))
    wdLoopBody_noBrk (fun _ h => h) (fun _ => rfl) ?_ (wdPhi C1 C2 C0 sp0 s + 1) s hs hI (Nat.lt_succ_self _) hg
  · cases hr : Rlp.LcFast.isNoneRes (evaluateHOLFiniteState s (.while goCond wdLoopBody)).1 <;>
      simp only [hr, Bool.false_eq_true, ↓reduceIte] at haux <;> omega
  · intro u hu hIu hc
    obtain ⟨p, T, R, Mo, S, N, G, U, hp, hloc, hcore⟩ := hIu
    have hG := go_ne hloc hc
    have hMo_wl : wl u (nm "mode") = Mo := wl_of hloc.2.2.2.1
    by_cases h1 : Mo = 1
    · subst h1
      refine ⟨C1, Nat.le_max_left _ _, ?_, ?_⟩
      · intro t ht htu hgt
        subst htu
        have hcmp : @evalHOLExact 64 σ _ t.toExact (fun a => Classical.propDecidable (t.memaddrs a)) (.cmp .equal (lv (nm "mode")) (cw 1)) = some (.val (.word 1)) := by
          change ev t _ = _; rw [ev_cmp (ev_lw hloc.2.2.2.1) (ev_cw t 1)]; simp [wordCmpHOL]
        have hev : evaluateHOLFiniteState t wdLoopBody = evaluateHOLFiniteState t wdM1 := by
          unfold wdLoopBody; rw [evaluateHOLFiniteState_eq_evaluate_def t (.ite _ _ _)]
          dsimp only; rw [hcmp]; simp only [show (1 : BitVec 64) ≠ 0 by decide, ↓reduceIte]
        rw [hev] at hgt ⊢
        exact hM1 t ht ⟨⟨p, T, R, 1, S, N, G, U, hp, hloc, hcore⟩, hMo_wl⟩ hgt
      · intro t ht htu htr hr
        subst htu
        have hcmp : @evalHOLExact 64 σ _ t.toExact (fun a => Classical.propDecidable (t.memaddrs a)) (.cmp .equal (lv (nm "mode")) (cw 1)) = some (.val (.word 1)) := by
          change ev t _ = _; rw [ev_cmp (ev_lw hloc.2.2.2.1) (ev_cw t 1)]; simp [wordCmpHOL]
        have hev : evaluateHOLFiniteState t wdLoopBody = evaluateHOLFiniteState t wdM1 := by
          unfold wdLoopBody; rw [evaluateHOLFiniteState_eq_evaluate_def t (.ite _ _ _)]
          dsimp only; rw [hcmp]; simp only [show (1 : BitVec 64) ≠ 0 by decide, ↓reduceIte]
        rw [hev] at htr hr ⊢
        obtain ⟨hI', hle⟩ := wdPhi_m1 (C1 := C1) (C2 := C2) (C0 := C0) hW hds t ht
          ⟨p, T, R, S, N, G, U, hp, hloc, hG, hcore⟩ t ht rfl htr hr
        have hphi_ge : C1 + 1 ≤ wdPhi C1 C2 C0 sp0 t := by rw [wdPhi_of hp hloc hG, wdModeW_1']; omega
        exact ⟨hI', by omega⟩
    · by_cases h2 : Mo = 2
      · subst h2
        refine ⟨C2, le_trans (Nat.le_max_left _ _) (Nat.le_max_right _ _), ?_, ?_⟩
        · intro t ht htu hgt
          subst htu
          have hc1 : @evalHOLExact 64 σ _ t.toExact (fun a => Classical.propDecidable (t.memaddrs a)) (.cmp .equal (lv (nm "mode")) (cw 1)) = some (.val (.word 0)) := by
            change ev t _ = _; rw [ev_cmp (ev_lw hloc.2.2.2.1) (ev_cw t 1)]; simp [wordCmpHOL]
          have hc2 : @evalHOLExact 64 σ _ t.toExact (fun a => Classical.propDecidable (t.memaddrs a)) (.cmp .equal (lv (nm "mode")) (cw 2)) = some (.val (.word 1)) := by
            change ev t _ = _; rw [ev_cmp (ev_lw hloc.2.2.2.1) (ev_cw t 2)]; simp [wordCmpHOL]
          have hev : evaluateHOLFiniteState t wdLoopBody = evaluateHOLFiniteState t wdM2 := by
            unfold wdLoopBody; rw [evaluateHOLFiniteState_eq_evaluate_def t (.ite _ _ _)]
            dsimp only; rw [hc1]; simp only [↓reduceIte]
            rw [evaluateHOLFiniteState_eq_evaluate_def t (.ite _ _ _)]
            dsimp only; rw [hc2]; simp only [show (1 : BitVec 64) ≠ 0 by decide, ↓reduceIte]
          rw [hev] at hgt ⊢
          exact hM2 t ht ⟨⟨p, T, R, 2, S, N, G, U, hp, hloc, hcore⟩, hMo_wl⟩ hgt
        · intro t ht htu htr hr
          subst htu
          have hc1 : @evalHOLExact 64 σ _ t.toExact (fun a => Classical.propDecidable (t.memaddrs a)) (.cmp .equal (lv (nm "mode")) (cw 1)) = some (.val (.word 0)) := by
            change ev t _ = _; rw [ev_cmp (ev_lw hloc.2.2.2.1) (ev_cw t 1)]; simp [wordCmpHOL]
          have hc2 : @evalHOLExact 64 σ _ t.toExact (fun a => Classical.propDecidable (t.memaddrs a)) (.cmp .equal (lv (nm "mode")) (cw 2)) = some (.val (.word 1)) := by
            change ev t _ = _; rw [ev_cmp (ev_lw hloc.2.2.2.1) (ev_cw t 2)]; simp [wordCmpHOL]
          have hev : evaluateHOLFiniteState t wdLoopBody = evaluateHOLFiniteState t wdM2 := by
            unfold wdLoopBody; rw [evaluateHOLFiniteState_eq_evaluate_def t (.ite _ _ _)]
            dsimp only; rw [hc1]; simp only [↓reduceIte]
            rw [evaluateHOLFiniteState_eq_evaluate_def t (.ite _ _ _)]
            dsimp only; rw [hc2]; simp only [show (1 : BitVec 64) ≠ 0 by decide, ↓reduceIte]
          rw [hev] at htr hr ⊢
          obtain ⟨hI', hle⟩ := wdPhi_m2 (C1 := C1) (C2 := C2) (C0 := C0) hW hrs t ht
            ⟨p, T, R, S, N, G, U, hp, hloc, hG, hcore⟩ t ht rfl htr hr
          have hphi_ge : C2 + 1 ≤ wdPhi C1 C2 C0 sp0 t := by rw [wdPhi_of hp hloc hG, wdModeW_2']; omega
          exact ⟨hI', by omega⟩
      · refine ⟨m0StepB C0 u, le_trans (m0StepB_le C0 u) (le_trans (Nat.le_max_right _ _) (Nat.le_max_right _ _)), ?_, ?_⟩
        · intro t ht htu hgt
          subst htu
          have h1' : Mo ≠ BitVec.ofNat 64 1 := h1
          have h2' : Mo ≠ BitVec.ofNat 64 2 := h2
          have hc1 : @evalHOLExact 64 σ _ t.toExact (fun a => Classical.propDecidable (t.memaddrs a)) (.cmp .equal (lv (nm "mode")) (cw 1)) = some (.val (.word 0)) := by
            change ev t _ = _; rw [ev_cmp (ev_lw hloc.2.2.2.1) (ev_cw t 1)]
            have hf : wordCmpHOL .equal Mo (BitVec.ofNat 64 1) = false := by simp [wordCmpHOL, beq_false_of_ne h1']
            rw [hf]; rfl
          have hc2 : @evalHOLExact 64 σ _ t.toExact (fun a => Classical.propDecidable (t.memaddrs a)) (.cmp .equal (lv (nm "mode")) (cw 2)) = some (.val (.word 0)) := by
            change ev t _ = _; rw [ev_cmp (ev_lw hloc.2.2.2.1) (ev_cw t 2)]
            have hf : wordCmpHOL .equal Mo (BitVec.ofNat 64 2) = false := by simp [wordCmpHOL, beq_false_of_ne h2']
            rw [hf]; rfl
          have hev : evaluateHOLFiniteState t wdLoopBody = evaluateHOLFiniteState t wdM0 := by
            unfold wdLoopBody; rw [evaluateHOLFiniteState_eq_evaluate_def t (.ite _ _ _)]
            dsimp only; rw [hc1]; simp only [↓reduceIte]
            rw [evaluateHOLFiniteState_eq_evaluate_def t (.ite _ _ _)]
            dsimp only; rw [hc2]; simp only [↓reduceIte]
          rw [hev] at hgt ⊢
          exact hM0 t ht ⟨p, T, R, Mo, S, N, G, U, hp, hloc, hcore⟩ (by rw [hMo_wl]; exact h1) (by rw [hMo_wl]; exact h2) t ht rfl hgt
        · intro t ht htu htr hr
          subst htu
          have h1' : Mo ≠ BitVec.ofNat 64 1 := h1
          have h2' : Mo ≠ BitVec.ofNat 64 2 := h2
          have hc1 : @evalHOLExact 64 σ _ t.toExact (fun a => Classical.propDecidable (t.memaddrs a)) (.cmp .equal (lv (nm "mode")) (cw 1)) = some (.val (.word 0)) := by
            change ev t _ = _; rw [ev_cmp (ev_lw hloc.2.2.2.1) (ev_cw t 1)]
            have hf : wordCmpHOL .equal Mo (BitVec.ofNat 64 1) = false := by simp [wordCmpHOL, beq_false_of_ne h1']
            rw [hf]; rfl
          have hc2 : @evalHOLExact 64 σ _ t.toExact (fun a => Classical.propDecidable (t.memaddrs a)) (.cmp .equal (lv (nm "mode")) (cw 2)) = some (.val (.word 0)) := by
            change ev t _ = _; rw [ev_cmp (ev_lw hloc.2.2.2.1) (ev_cw t 2)]
            have hf : wordCmpHOL .equal Mo (BitVec.ofNat 64 2) = false := by simp [wordCmpHOL, beq_false_of_ne h2']
            rw [hf]; rfl
          have hev : evaluateHOLFiniteState t wdLoopBody = evaluateHOLFiniteState t wdM0 := by
            unfold wdLoopBody; rw [evaluateHOLFiniteState_eq_evaluate_def t (.ite _ _ _)]
            dsimp only; rw [hc1]; simp only [↓reduceIte]
            rw [evaluateHOLFiniteState_eq_evaluate_def t (.ite _ _ _)]
            dsimp only; rw [hc2]; simp only [↓reduceIte]
          rw [hev] at htr hr ⊢
          obtain ⟨hI', hle⟩ := wdPhi_m0 (C1 := C1) (C2 := C2) (C0 := C0) hW hri t ht
            ⟨p, T, R, Mo, S, N, G, U, hp, hloc, hG, h1, h2, hcore⟩ t ht rfl htr hr
          have hphi_ge : m0StepB C0 t + 1 ≤ wdPhi C1 C2 C0 sp0 t := by
            rw [wdPhi_of hp hloc hG]
            unfold m0StepB; rw [wl_of hloc.2.1]
            by_cases hT0 : T = 0
            · rw [if_pos hT0]; omega
            · rw [if_neg hT0]
              obtain ⟨-, -, -, -, -, -, -, hch, -⟩ := hcore
              obtain ⟨h1', h2', -⟩ := wChain_unfold hch hT0
              rw [wPot_unfold hT0 h1' h2']
              have hpsi := psi_pos t.memory T
              have hu : C0 + 1 ≤ wdUnit C1 C2 C0 := Nat.le_max_left _ _
              have hmul : wdUnit C1 C2 C0 ≤ psi t.memory T * wdUnit C1 C2 C0 := Nat.le_mul_of_pos_left _ (by omega)
              rw [Nat.add_mul]
              split <;> (try split) <;> omega
          exact ⟨hI', by omega⟩

end InitECandidate.Solver.Wit.MuFast

#print axioms InitECandidate.Solver.Wit.MuFast.wd_loop_costP_weighted
