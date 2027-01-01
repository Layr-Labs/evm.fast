import InitECandidate.Solver.MemSafe.Rcpt.Final

/-!
# Growth on a normal return from encode_receipt

Specialize Rcpt.Main2, Main4 and Main6. The writer advances its heap
floor twice. The first allocation requests the checked log bound
(16 + S) plus 400 bytes. The 256-byte bloom starts above that entire
region. Preserve both increases through the final return.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.MemSafe.Rcpt
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Helpers
open InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Aw

variable {σ : Type} {X : Ctx 64}

theorem decRise {I J : State σ → Prop} (hS : IStable I) (hT : IStable J) {x : MlS} {sh : ShapeHOL} {e : ExpHOL 64}
    {body : ProgHOL 64} {L Lout : Locals → Prop} {L' : Locals → Locals → Prop}
    {Ret : ValueHOL 64 → Prop}
    (h : ∀ s : State σ, InCtx s X → L s.locals → ∀ v, ev s e = some v →
      shapeEqHOL sh (shapeOfHOLExact v) = true →
      HoareG σ X (IPre I (fun m' => m' = s.locals.update (x, v))) body
        (IQ J (L' s.locals) Ret))
    (hout : ∀ m m', L m → L' m m' → Lout (m'.resVarEq (x, m.lookup x))) :
    HoareG σ X (IPre I L) (.dec x sh e body) (IQ J Lout Ret) := by
  refine hoareG_dec fun s hs hp v hv hsh => ?_
  refine hoareG_conseq (h s hs hp.2 v hv hsh) (fun t _ ht => ?_) ?_
  · subst ht
    exact ⟨hS hp.1 rfl rfl rfl rfl, rfl⟩
  · intro r t _ _ hq
    exact ⟨hq.1, fun hr => ⟨hT (hq.2.1 hr).1 rfl rfl rfl rfl,
      hout _ _ hp.2 (hq.2.1 hr).2⟩, fun v hv => ⟨hT (hq.2.2 v hv).1 rfl rfl rfl rfl,
      (hq.2.2 v hv).2⟩⟩

theorem seqRise {I J : State σ → Prop} {c d : ProgHOL 64} {L1 L2 L3 : Locals → Prop}
    {Ret : ValueHOL 64 → Prop}
    (hc : HoareG σ X (IPre I L1) c (IQ I L2 (fun _ => False))) (hd : HoareG σ X (IPre I L2) d (IQ J L3 Ret)) :
    HoareG σ X (IPre I L1) (.seq c d) (IQ J L3 Ret) :=
  hoareG_seq hc (fun _ _ _ hr _ h => ⟨h.1, fun h' => absurd h' hr, fun v hv => False.elim (h.2.2 v hv).2⟩)
    (hoareG_pre hd fun _ _ h => h.2.1 rfl)

theorem rcpt_headRise (hC : X.code.lookup = guestCode) (hA : AlignedDom X) {s : State σ} {Γ : Gam}
    {p : Ptrs} {h0 : Nat} (hK : AwOK (aOf s Γ p h0)) {logs CG : BitVec 64} {B S : Nat}
    (hBp : p.hp ≤ B) (hBE : B + S + 416 ≤ heapEnd)
    {k : ProgHOL 64}
    (hk : ∀ P1 : Nat, B + 11 ≤ P1 → P1 ≤ B + 20 →
      HoareG σ X (IPre (RI (aOf s Γ p h0) (B + S + 416))
        (fun m => LK logs CG B m ∧ LW m startN (B + 1) ∧ LW m Aw.pN P1)) k
        (IQ (RI (aOf s Γ p h0) (B + S + 672)) (fun _ => True) (KRet B S))) :
    HoareG σ X (IPre (RI (aOf s Γ p h0) (B + S + 416)) (LK logs CG B))
      (.dec startN .one (.op .add [lv Aw.bufN, cw 1])
        (.dec Aw.pN .one (.op .add [lv startN, cw 9])
          (.dec wN .one (cw 0)
            (.seq (.ite (.cmp .notEqual (lv succN) (cw 0))
                (.seq (.storeByte (lv Aw.pN) (cw 1)) (.assign .local wN (cw 1)))
                (.seq (.storeByte (lv Aw.pN) (cw 128)) (.assign .local wN (cw 1))))
              (.seq (.assign .local Aw.pN (.op .add [lv Aw.pN, lv wN]))
                (.seq (callW (nm "rlp_encode_word") [lv Aw.pN, lv cgN])
                  (.seq (.assign .local Aw.pN (.op .add [lv Aw.pN, lv wN])) k)))))))
      (IQ (RI (aOf s Γ p h0) (B + S + 672)) (fun _ => True) (KRet B S)) := by
  have hS : IStable (RI (aOf s Γ p h0) (B + S + 416)) := ri_stable hK (B + S + 416)
  have hhe : heapEnd < 2 ^ 40 := by decide
  have hT : IStable (RI (aOf s Γ p h0) (B + S + 672)) := ri_stable hK (B + S + 672)
  -- start = buf + 1
  refine decRise hS hT (L' := fun _ _ => True) ?_ (fun _ _ _ _ => trivial)
  intro s1 hs1 hL1 v1 hv1 hsh1
  rw [ev_add2 (ev_lwn hL1.2.2) (ev_cw _ 1), ofNat_add_ofNat'] at hv1
  cases hv1
  refine hoareG_preA (L' := fun m => LK logs CG B m ∧ LW m startN (B + 1)) ?_ (fun m hm => by
    subst hm
    exact ⟨lk_keep hL1 (by decide) (by decide) (by decide), lw_set⟩)
  -- p = start + 9
  refine decRise hS hT (L' := fun _ _ => True) ?_ (fun _ _ _ _ => trivial)
  intro s2 hs2 hL2 v2 hv2 hsh2
  rw [ev_add2 (ev_lwn hL2.2) (ev_cw _ 9), ofNat_add_ofNat'] at hv2
  cases hv2
  refine hoareG_preA (L' := fun m => (LK logs CG B m ∧ LW m startN (B + 1)) ∧ LW m Aw.pN (B + 10)) ?_
    (fun m hm => by
      subst hm
      exact ⟨⟨lk_keep hL2.1 (by decide) (by decide) (by decide), lw_keep hL2.2 (by decide)⟩, lw_set⟩)
  -- w = 0
  refine decRise hS hT (L' := fun _ _ => True) ?_ (fun _ _ _ _ => trivial)
  intro s3 hs3 hL3 v3 hv3 hsh3
  rw [ev_cw] at hv3
  cases hv3
  refine hoareG_preA (L' := fun m => ((LK logs CG B m ∧ LW m startN (B + 1)) ∧ LW m Aw.pN (B + 10)) ∧
      LW m wN 0) ?_ (fun m hm => by
    subst hm
    exact ⟨⟨⟨lk_keep hL3.1.1 (by decide) (by decide) (by decide), lw_keep hL3.1.2 (by decide)⟩,
      lw_keep hL3.2 (by decide)⟩, lw_set⟩)
  -- the status byte
  have hstore : ∀ c : Nat, HoareG σ X (IPre (RI (aOf s Γ p h0) (B + S + 416))
      (fun m => ((LK logs CG B m ∧ LW m startN (B + 1)) ∧ LW m Aw.pN (B + 10)) ∧ LW m wN 0))
      (.seq (.storeByte (lv Aw.pN) (cw c)) (.assign .local wN (cw 1)))
      (IQ (RI (aOf s Γ p h0) (B + S + 416))
        (fun m => ((LK logs CG B m ∧ LW m startN (B + 1)) ∧ LW m Aw.pN (B + 10)) ∧ LW m wN 1)
        (fun _ => False)) := fun c =>
    hoareG_seqA (L2 := fun m => ((LK logs CG B m ∧ LW m startN (B + 1)) ∧ LW m Aw.pN (B + 10)) ∧ LW m wN 0)
      (hoareG_storeByteRI hK (fun s' _ hL w hw => by
        rw [ev_lwn hL.1.2] at hw
        cases hw
        show p.hp ≤ _ ∧ _
        rw [toNat_ofNat_lt (by omega)]
        omega))
      (hoareG_assignA hS fun s' _ hL v hv => by
        rw [ev_cw] at hv
        cases hv
        exact ⟨⟨⟨lk_keep hL.1.1.1 (by decide) (by decide) (by decide), lw_keep hL.1.1.2 (by decide)⟩,
          lw_keep hL.1.2 (by decide)⟩, lw_set⟩)
  refine seqRise (L2 := fun m => ((LK logs CG B m ∧ LW m startN (B + 1)) ∧ LW m Aw.pN (B + 10)) ∧
      LW m wN 1) (hoareG_iteI (hstore 1) (hstore 128)) ?_
  -- p = p + w
  refine seqRise (L2 := fun m => (LK logs CG B m ∧ LW m startN (B + 1)) ∧ LW m Aw.pN (B + 11)) ?_ ?_
  · refine hoareG_assignA hS fun s' _ hL v hv => ?_
    rw [ev_add2 (ev_lwn hL.1.2) (ev_lwn hL.2), ofNat_add_ofNat'] at hv
    cases hv
    exact ⟨⟨lk_keep hL.1.1.1 (by decide) (by decide) (by decide), lw_keep hL.1.1.2 (by decide)⟩, lw_set⟩
  -- w = rlp_encode_word(p, cg)
  refine seqRise (L2 := fun m => ((LK logs CG B m ∧ LW m startN (B + 1)) ∧ LW m Aw.pN (B + 11)) ∧
      LW m wN (wordLen CG.toNat)) ?_ ?_
  · refine hoareG_callAsA hS (isp_word hK hC hA _) ?_ ?_
    · intro s' hs' hP vs hvs callee
      obtain ⟨v1, v2, rfl, e1, e2⟩ := evs_two hvs
      rw [ev_lwn hP.2.2] at e1
      rw [ev_lb hP.2.1.1.2.1] at e2
      cases e1
      cases e2
      have hw := wordLen_le CG.isLt
      refine ⟨_, CG, rfl, rfl, ?_, ?_⟩
      · show p.hp ≤ _
        rw [toNat_ofNat_lt (by omega)]
        omega
      · rw [toNat_ofNat_lt (by omega)]
        omega
    · intro s' vs v st hL hvs hRet hval
      obtain ⟨v1, v2, rfl, e1, e2⟩ := evs_two hvs
      rw [ev_lb hL.1.1.2.1] at e2
      cases e2
      have := hRet CG (by simp [argW, wordOf])
      subst this
      exact ⟨⟨⟨lk_keep hL.1.1 (by decide) (by decide) (by decide), lw_keep hL.1.2 (by decide)⟩,
        lw_keep hL.2 (by decide)⟩, lw_set⟩
  -- p = p + w
  refine seqRise (L2 := fun m => ∃ P1, B + 11 ≤ P1 ∧ P1 ≤ B + 20 ∧
      (LK logs CG B m ∧ LW m startN (B + 1) ∧ LW m Aw.pN P1)) ?_ ?_
  · refine hoareG_assignA hS fun s' _ hL v hv => ?_
    rw [ev_add2 (ev_lwn hL.1.2) (ev_lwn hL.2), ofNat_add_ofNat'] at hv
    cases hv
    have hw := wordLen_le CG.isLt
    exact ⟨B + 11 + wordLen CG.toNat, by omega, by omega,
      lk_keep hL.1.1.1 (by decide) (by decide) (by decide),
      lw_keep hL.1.1.2 (by decide), lw_set⟩
  · refine hoareG_pre (P := fun t => ∃ P1, B + 11 ≤ P1 ∧ P1 ≤ B + 20 ∧
        IPre (RI (aOf s Γ p h0) (B + S + 416))
          (fun m => LK logs CG B m ∧ LW m startN (B + 1) ∧ LW m Aw.pN P1) t) ?_
      (by rintro s' hs' ⟨hI, P1, h1, h2, hL⟩; exact ⟨P1, h1, h2, hI, hL⟩)
    exact hoareG_ex fun P1 => hoareG_prop fun h1 => hoareG_prop fun h2 => hk P1 h1 h2

theorem rcpt_bloomRise (hC : X.code.lookup = guestCode) (hA : AlignedDom X) {s : State σ} {Γ : Gam}
    {p : Ptrs} {h0 : Nat} (hK : AwOK (aOf s Γ p h0)) {logs CG : BitVec 64} {B S : Nat}
    (hLB : CSumm σ X guestC (Hooks.guestHooksR (σ := σ)) (nm "logs_bloom") bloomSig [])
    (hLK : LogsK Γ p s.memory h0 logs) (hL : Layout guestC p Γ)
    (hSe : S = Sk s.memory logs (lgN s.memory logs))
    (hBp : p.hp ≤ B) (hBE : B + S + 416 ≤ heapEnd) (P1 : Nat) (hP1 : B + 11 ≤ P1) (hP1' : P1 ≤ B + 20) :
    HoareG σ X (IPre (RI (aOf s Γ p h0) (B + S + 416))
      (fun m => LK logs CG B m ∧ LW m startN (B + 1) ∧ LW m Aw.pN P1)) erBloom
      (IQ (RI (aOf s Γ p h0) (B + S + 672)) (fun _ => True) (KRet B S)) := by
  have hS : IStable (RI (aOf s Γ p h0) (B + S + 416)) := ri_stable hK (B + S + 416)
  have hhe : heapEnd < 2 ^ 40 := by decide
  unfold erBloom
  refine hoareG_decCall (isp_alloc hK hC (B + S + 416)) ?_ (fun _ _ _ _ _ _ _ _ _ _ habn => aq_abn habn)
  intro s' hs' hP vs hvs callee v st hR hctx hsh
  have hL' := hP.2
  rw [evs_cons (ev_cw _ 256) evs_nil] at hvs
  cases hvs
  obtain ⟨hI, hRet⟩ := hR (awInv_entry hS hP.1 callee) ⟨_, rfl⟩ v rfl
  obtain ⟨n, q, p'', hvs', rfl, hq1, hq2, hp'', hq3, hq4, hq5⟩ := hRet
  simp only [List.cons.injEq, and_true, ValueHOL.val.injEq, HolWordLab.word.injEq] at hvs'
  subst hvs'
  have h256 : (BitVec.ofNat 64 256).toNat = 256 := toNat_ofNat_lt (by omega)
  rw [h256] at hq3
  have hq5' : p.hp ≤ q.toNat := hq5
  let Fl2 := q.toNat + 256
  have hIq : RI (aOf s Γ p h0) Fl2 st :=
    ⟨hI.1, hI.2.1, p'', hp'', by unfold Fl2; omega⟩
  have hS2 : IStable (RI (aOf s Γ p h0) Fl2) := ri_stable hK Fl2
  have hFl2q : q.toNat + 256 ≤ Fl2 := le_rfl
  have hFl2b : B + S + 416 ≤ Fl2 := by unfold Fl2; omega
  refine hoareG_conseq (Q := IQ (RI (aOf s Γ p h0) Fl2) (fun _ => True) (KRet B S)) ?_
    (fun _ _ h => h) (fun _ _ _ _ hq => ⟨hq.1, fun hr => ⟨ri_mono (hS2 (hq.2.1 hr).1 rfl rfl rfl rfl) (by unfold Fl2; omega), trivial⟩,
      fun w hw => ⟨ri_mono (hS2 (hq.2.2 w hw).1 rfl rfl rfl rfl) (by unfold Fl2; omega), (hq.2.2 w hw).2⟩⟩)
  refine hoareG_pre (P := IPre (RI (aOf s Γ p h0) Fl2)
    (fun m => (LK logs CG B m ∧ LW m startN (B + 1) ∧ LW m Aw.pN P1) ∧ LB m bloomN q)) ?_
    (fun t _ ht => by
      subst ht
      exact ⟨hS2 hIq rfl rfl rfl rfl, ⟨lk_keep hL'.1 (by decide) (by decide) (by decide),
        lw_keep hL'.2.1 (by decide), lw_keep hL'.2.2 (by decide)⟩, lb_set⟩)
  have hh : h0 ≤ p.hp := hK.hle
  have hord := hK.hord
  have hpe : p.hp ≤ heapEnd := by unfold Ptrs.Ordered at hord; omega
  -- logs_bloom(logs, bloom)
  refine hoareG_seqA (L2 := fun m => (LK logs CG B m ∧ LW m startN (B + 1) ∧ LW m Aw.pN P1) ∧
      LB m bloomN q) (hoareG_callAs hS2 (isp_bloom hK hLB Fl2) ?_ (fun _ _ _ _ hL _ _ => hL)) ?_
  · intro s3 hs3 hP3 vs hvs callee
    obtain ⟨v1, v2, rfl, e1, e2⟩ := evs_two hvs
    rw [ev_lb hP3.2.1.1.1] at e1
    rw [ev_lb hP3.2.2] at e2
    cases e1
    cases e2
    obtain ⟨pf, hpf, hfl⟩ := hP3.1.2.2
    refine ⟨⟨by simp [bloomSig], pf, ?_, ?_⟩, q, by simp [argW, wordOf], hq5', hq2⟩
    · rw [Frames.ptrsOf_congr (s := s3) (s' := callEntryStateHOLFinite s3 callee) rfl]
      exact hpf
    · intro i pt v hpt hv
      rcases i with _ | _ | i
      · simp [bloomSig] at hpt
        subst hpt
        trivial
      · simp [bloomSig] at hpt
        subst hpt
        simp at hv
        subst hv
        exact ⟨q, rfl, by show h0 ≤ _; omega, by omega⟩
      · simp [bloomSig] at hpt
  -- w = rlp_encode_bytes(p, bloom, 256)
  refine hoareG_seqA (L2 := fun m => ((LK logs CG B m ∧ LW m startN (B + 1) ∧ LW m Aw.pN P1) ∧
      LB m bloomN q) ∧ LW m wN 259) (hoareG_callAsA hS2 (isp_bytes hK hC hA Fl2) ?_ ?_) ?_
  · intro s3 hs3 hP3 vs hvs callee
    obtain ⟨v1, v2, v3, rfl, e1, e2, e3⟩ := evs_three hvs
    rw [ev_lwn hP3.2.1.2.2] at e1
    rw [ev_cw] at e3
    cases e1
    cases e3
    refine ⟨_, _, rfl, rfl, ?_, ?_⟩
    · show p.hp ≤ _
      rw [toNat_ofNat_lt (by omega)]
      omega
    · rw [toNat_ofNat_lt (by omega), toNat_ofNat_lt (by omega), hdr256]
      omega
  · intro s3 vs v st hL3 hvs hRet hval
    obtain ⟨v1, v2, v3, rfl, e1, e2, e3⟩ := evs_three hvs
    rw [ev_cw] at e3
    cases e3
    obtain ⟨k, hk, k1, k2, k3⟩ := hRet (BitVec.ofNat 64 256) (by simp [argW, wordOf])
    subst hk
    rw [toNat_ofNat_lt (by omega), hdr256] at k2 k3
    have hk259 : k = 259 := k3 (by omega)
    subst hk259
    exact ⟨⟨⟨lk_keep hL3.1.1 (by decide) (by decide) (by decide), lw_keep hL3.1.2.1 (by decide),
      lw_keep hL3.1.2.2 (by decide)⟩, lb_keep hL3.2 (by decide)⟩, lw_set⟩
  -- p = p + w
  refine hoareG_seqA (L2 := fun m => (LK logs CG B m ∧ LW m startN (B + 1) ∧ LW m Aw.pN (P1 + 259)) ∧
      LB m bloomN q) ?_ ?_
  · refine hoareG_assignA hS2 fun s3 _ hL v hv => ?_
    rw [ev_add2 (ev_lwn hL.1.1.2.2) (ev_lwn hL.2), ofNat_add_ofNat'] at hv
    cases hv
    exact ⟨⟨lk_keep hL.1.1.1 (by decide) (by decide) (by decide), lw_keep hL.1.1.2.1 (by decide), lw_set⟩,
      lb_keep hL.1.2 (by decide)⟩
  -- w = encode_logs(p, logs)
  refine hoareG_seqA (L2 := fun m => ((LK logs CG B m ∧ LW m startN (B + 1) ∧ LW m Aw.pN (P1 + 259)) ∧
      LB m bloomN q) ∧ ∃ k, LW m wN k ∧ 1 ≤ k ∧ k ≤ 9 + S) ?_ ?_
  · refine hoareG_callAsA hS2 (isp_encLogs hK hC hA Fl2 S) ?_ ?_
    · intro s3 hs3 hP3 vs hvs callee
      obtain ⟨v1, v2, rfl, e1, e2⟩ := evs_two hvs
      rw [ev_lwn hP3.2.1.2.2] at e1
      rw [ev_lb hP3.2.1.1.1] at e2
      cases e1
      cases e2
      have hmo : ModifiesOnly (fun x => WCell guestC Γ x ∨ ¬ p.Allocated x.toNat) s.memory s3.memory :=
        hP3.1.2.1
      obtain ⟨hEnv, hSk⟩ := env_of hLK hord hh hL hmo (D := BitVec.ofNat 64 (P1 + 259))
        (by rw [toNat_ofNat_lt (by omega)]; omega) (by rw [toNat_ofNat_lt (by omega), ← hSe]; omega)
      refine ⟨_, logs, rfl, rfl, hEnv, ?_, by show Sk s3.memory logs (lgN s3.memory logs) = S; rw [hSk, hSe]⟩
      show p.hp ≤ _
      rw [toNat_ofNat_lt (by omega)]
      omega
    · intro s3 vs v st hL3 hvs hRet hval
      obtain ⟨v1, v2, rfl, e1, e2⟩ := evs_two hvs
      obtain ⟨k, hk, k1, k2⟩ := hRet
      subst hk
      exact ⟨⟨⟨lk_keep hL3.1.1 (by decide) (by decide) (by decide), lw_keep hL3.1.2.1 (by decide),
        lw_keep hL3.1.2.2 (by decide)⟩, lb_keep hL3.2 (by decide)⟩, k, lw_set, k1, k2⟩
  -- p = p + w, then the end
  refine hoareG_seqA (L2 := fun m => ∃ P3, ((LK logs CG B m ∧ LW m startN (B + 1) ∧ LW m Aw.pN P3) ∧
      (B + 12 ≤ P3 ∧ P3 ≤ B + S + 288))) ?_ ?_
  · refine hoareG_assignA hS2 fun s3 _ hL v hv => ?_
    obtain ⟨⟨hL1, hb⟩, k, hw, k1, k2⟩ := hL
    rw [ev_add2 (ev_lwn hL1.2.2) (ev_lwn hw), ofNat_add_ofNat'] at hv
    cases hv
    exact ⟨P1 + 259 + k, ⟨lk_keep hL1.1 (by decide) (by decide) (by decide),
      lw_keep hL1.2.1 (by decide), lw_set⟩, by omega, by omega⟩
  · refine hoareG_exL fun P3 => ?_
    refine hoareG_pre (P := fun t => (B + 12 ≤ P3 ∧ P3 ≤ B + S + 288) ∧
      IPre (RI (aOf s Γ p h0) Fl2)
        (fun m => LK logs CG B m ∧ LW m startN (B + 1) ∧ LW m Aw.pN P3) t) ?_
      (by rintro t ht ⟨hI, hL, hp⟩; exact ⟨hp, hI, hL⟩)
    exact hoareG_prop fun hP3 => rcpt_end hC hA hK hBp (by omega) P3 hP3.1 hP3.2

theorem rcpt_KRise (hC : X.code.lookup = guestCode) (hA : AlignedDom X) {s : State σ} {Γ : Gam}
    {p : Ptrs} {h0 : Nat} (hK : AwOK (aOf s Γ p h0)) {logs CG : BitVec 64} {B S : Nat}
    (hLB : CSumm σ X guestC (Hooks.guestHooksR (σ := σ)) (nm "logs_bloom") bloomSig [])
    (hLK : LogsK Γ p s.memory h0 logs) (hL : Layout guestC p Γ)
    (hSe : S = Sk s.memory logs (lgN s.memory logs))
    (hBp : p.hp ≤ B) (hBE : B + S + 416 ≤ heapEnd) :
    HoareG σ X (IPre (RI (aOf s Γ p h0) (B + S + 416)) (LK logs CG B)) erK
      (IQ (RI (aOf s Γ p h0) (B + S + 672)) (fun _ => True) (KRet B S)) :=
  rcpt_headRise hC hA hK hBp hBE fun P1 h1 h2 => rcpt_bloomRise hC hA hK hLB hLK hL hSe hBp hBE P1 h1 h2

theorem funSpec_rcptRise
    (hLB : CSumm σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "logs_bloom") bloomSig []) :
    FunSpec σ guestCtx (nm "encode_receipt") (fun vs s r t => ∀ v, r = .returned v →
      ∀ (Γ : Gam) (h0 : Nat) (p : Ptrs) (logs : BitVec 64),
        G guestC (Hooks.guestHooksR (σ := σ)) Γ s → ptrsOf s = some p → Aw.Below Γ h0 → h0 % 8 = 0 →
        heapBase ≤ h0 → h0 ≤ p.hp → argW vs 3 = some logs → LogsK Γ p s.memory h0 logs →
        ∃ p', ptrsOf t = some p' ∧ p.hp + 672 ≤ p'.hp) := by
  have hF := Rec.foldOK_guestR (σ := σ)
  have hX := hF.hX
  have hA := hF.hal
  intro vs body callee rs hl s hs hloc r hr v hv Γ h0 p logs hG hp hB h8 hbase hh0 harg hLK
  subst hv
  rw [hX] at hl
  obtain ⟨rfl, -, A0, B0, C0, D0, rfl, hA', hB', hC', hD', hla, hlb, hlc, hld⟩ :=
    Bn.lookupCode_four code_encode_receipt (by decide) hl
  obtain ⟨CG, rfl⟩ := val_of_shapeEq_one hC'
  obtain ⟨Lg, rfl⟩ := val_of_shapeEq_one hD'
  simp only [argW, wordOf, List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at harg
  subst harg
  have hG0 := hG
  obtain ⟨p0, hp0, hord, hL, -⟩ := hG0
  have hpp : p0 = p := Option.some.inj (hp0.symm.trans hp)
  subst hpp
  have hK : AwOK (aOf s Γ p0 h0) :=
    ⟨Hooks.guestHooksR_lawful, Helpers.tagSlots_guestC, Annot.drv_allocG, h8, hh0, hord, hbase⟩
  have hRI0 : RI (aOf s Γ p0 h0) p0.hp s := ri_init hG hp hB
  have hSt : ∀ Fl, IStable (RI (aOf s Γ p0 h0) Fl) := fun Fl => ri_stable hK Fl
  set S := Sk s.memory Lg (lgN s.memory Lg) with hSdef
  have hBnd : BndB s.memory Lg := ⟨fun i hi => logsK_bounds hLK hi, hLK.2.2.2.2⟩
  have hLg : s.locals.lookup logsN = some (.val (.word Lg)) := by rw [hloc]; exact hld
  have hcg : s.locals.lookup cgN = some (.val (.word CG)) := by rw [hloc]; exact hlc
  have H : HoareG σ guestCtx (fun t => t = s) erBody (fun r t => ∀ v, r = some (.returned v) →
      ∃ p', ptrsOf t = some p' ∧ p0.hp + 672 ≤ p'.hp) := by
    rw [erBody_eq]
    refine hoareG_decCall (isp_bound hK hX p0.hp S) ?_ ?_
    · intro s0 hs0 hP vs0 hvs callee0 v0 st hR hctx hsh
      subst hP
      rw [evs_cons (ev_lw hLg) evs_nil] at hvs
      cases hvs
      obtain ⟨hIst, hRet⟩ := hR (hSt _ hRI0 rfl rfl rfl rfl) ⟨Lg, by simp [argW, wordOf], hBnd, rfl⟩ v0 rfl
      subst hRet
      refine hoareG_decCall (isp_alloc hK hX p0.hp) ?_ ?_
      · intro s1 hs1 hP1 vs1 hvs1 callee1 v1 st1 hR1 hctx1 hsh1
        subst hP1
        have hbound : (setVarHOLFinite boundN (.val (.word (BitVec.ofNat 64 (16 + S))))
            {st with locals := s0.locals}).locals.lookup boundN =
            some (.val (.word (BitVec.ofNat 64 (16 + S)))) := by
          rw [locals_setVar]; exact lookup_update_self _ _ _
        rw [evs_cons (ev_add2 (ev_lw hbound) (ev_cw _ 400)) evs_nil] at hvs1
        cases hvs1
        obtain ⟨hI2, n, q, p'', hvs', rfl, hq1, hq2, hp'', hq3, hq4, hq5⟩ :=
          hR1 (hSt _ (hSt _ hIst rfl rfl rfl rfl) rfl rfl rfl rfl) ⟨_, rfl⟩ _ rfl
        simp only [List.cons.injEq, and_true, ValueHOL.val.injEq, HolWordLab.word.injEq] at hvs'
        subst hvs'
        have hS56 : S ≤ 2 ^ 56 :=
          sk_small hBnd.2 (fun i hi => lgWb_le _ _ i (hBnd.1 i hi).1 (hBnd.1 i hi).2) (Nat.le_refl _)
        have hn : (BitVec.ofNat 64 (16 + S) + BitVec.ofNat 64 400).toNat = S + 416 := by
          rw [ofNat_add_ofNat', toNat_ofNat_lt (by omega)]; omega
        rw [hn] at hq3
        have hq1' : p0.hp ≤ q.toNat := hq1
        have hBE : q.toNat + S + 416 ≤ heapEnd := by omega
        have hIq : RI (aOf s0 Γ p0 h0) (q.toNat + S + 416) _ :=
          ⟨hI2.1, hI2.2.1, p'', hp'', by omega⟩
        have HK := rcpt_KRise hX hA hK hLB hLK hL rfl hq1' hBE (CG := CG)
        refine hoareG_conseq HK (fun t _ ht => ?_) (fun r t _ _ hq => ?_)
        · subst ht
          refine ⟨hSt _ hIq rfl rfl rfl rfl, ?_⟩
          show LK Lg CG q.toNat ((s0.locals.update (boundN, _)).update (Aw.bufN, _))
          refine ⟨lb_keep (lb_keep hLg (by decide)) (by decide), lb_keep (lb_keep hcg (by decide)) (by decide), ?_⟩
          unfold LW
          rw [lookup_update_self, ofNat_toNat_self]
        · intro v hv
          obtain ⟨hRI, hKR⟩ := hq.2.2 v hv
          obtain ⟨pf, hpf, hfl⟩ := hRI.2.2
          exact ⟨pf, hpf, by omega⟩
      · intro s0 hs0 hP vs0 hvs callee0 r0 st hR hctx habn v hv
        exact absurd (Option.some.inj hv) (abn_ne_returned habn v)
    · intro s0 hs0 hP vs0 hvs callee0 r0 st hR hctx habn v hv
      exact absurd (Option.some.inj hv) (abn_ne_returned habn v)
  have H1 := H s hs rfl (by rw [hr]; simp [Good])
  rw [hr] at H1
  exact H1 _ rfl

#print axioms funSpec_rcptRise
end InitECandidate.Solver.MemSafe.Rcpt
