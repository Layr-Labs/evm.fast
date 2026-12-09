import InitECandidate.Solver.Improvements.FourthEncoderPhase2Final
import InitECandidate.Solver.MemSafe.BalCost.Phase2
import InitECandidate.Solver.Tight.Analyzer
import InitECandidate.Solver.MemSafe.BalEnc.Bbl10
import InitECandidate.Solver.MemSafe.CsrCost.Span
import InitECandidate.Solver.Improvements.BoundedInitializedLoop
set_option autoImplicit false
set_option linter.unusedVariables false
set_option linter.unusedSimpArgs false
set_option maxHeartbeats 0
set_option maxRecDepth 100000
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.HtabEntries InitECandidate.Solver.MemSafe.Hooks
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Bal
open InitECandidate.Solver.MemSafe.BalEnc
open InitECandidate.Solver.MemSafe.Aw (Below G_heapOnly AwInv AwE awInv_init)
namespace InitECandidate.Solver.MemSafe.BalCost.Main
variable {σ : Type}

private abbrev scanCap : Nat := 4127616
private abbrev storageIteration : Nat := 92233724491716363483
private abbrev accountIteration : Nat := 55340234351432434332

def cSR : Nat := scanCap * (storageIteration + 1)
def cAR : Nat := scanCap * (accountIteration + 1)

private def ScanPre (s : State σ) : Prop :=
  AcceptedInitializedLoopCost.Nonneg cI s ∧ BoundedInitializedLoop.LocalCap cCap scanCap s

private theorem scan_cost {body : ProgHOL 64} {B : Nat} (hbody : Cost σ guestCtx body B)
    (hnc : NoCont σ body) (hstep : Steps σ cI (· + 1) body) (hkeep : Keeps σ cCap body) :
    Inv.CostP σ guestCtx ScanPre (.while (.cmp .less (lv cI) (lv cCap)) body)
      (scanCap * (B + 1)) :=
  (BoundedInitializedLoop.costP_while_local_cap (I := fun _ => True)
    (fun _ _ => trivial) (Inv.costP_of_cost hbody) (fun _ _ _ _ _ => trivial)
    hnc hstep hkeep).pre (fun _ _ h => ⟨trivial, h⟩)

private theorem loopSR_cost : Inv.CostP σ guestCtx ScanPre loopSR cSR :=
  scan_cost (InitECandidate.Solver.Tight.cost_guest_costAT (by decide_cbv))
    (noContB_sound _ (by decide_cbv)) (stepsB_sound cI true _ (by decide_cbv))
    (keepsB_sound cCap _ (by decide_cbv))

private theorem loopAR_cost : Inv.CostP σ guestCtx ScanPre loopAR cAR :=
  scan_cost (InitECandidate.Solver.Tight.cost_guest_costAT (by decide_cbv))
    (noContB_sound _ (by decide_cbv)) (stepsB_sound cI true _ (by decide_cbv))
    (keepsB_sound cCap _ (by decide_cbv))

private def CountValue (v : ValueHOL 64) : Prop :=
  ∃ count : BitVec 64, v = .val (.word count) ∧ count.toNat ≤ scanCap

private theorem count_of_load {s : State σ} {Γ : Gam} {o : Obj} {x : String}
    (hG : G guestC (guestHooksR (σ := σ)) Γ s) (ho : o ∈ Γ) (ht : hkOf o.ty = .tab)
    (hl : s.locals.lookup (nm x) = some (.val (.word o.base)))
    {v : ValueHOL 64} (hv : ev s (lLoad x 24) = some v) :
    CountValue v :=
  ⟨fld s.memory o.base 24, ev_lLoad_eq hl hv,
    CsrCost.Span.g_table_count_live_span htabHooks_guestR hG ho ht⟩

private theorem at_index_zero {s : State σ} {cap : ValueHOL 64}
    (hi : s.locals.lookup cI = some (.val (.word (0 : BitVec 64))))
    (hc : s.locals.lookup cCap = some cap) (hcap : CountValue cap) :
    ScanPre s := by
  obtain ⟨count, rfl, hcount⟩ := hcap
  exact ⟨⟨0, hi, by decide⟩, ⟨count, hc, hcount⟩⟩
theorem tail_cost {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} (hp0 : ptrsOf s0 = some p0)
    (Ent : BbEnt Γ0 s0 p0) (hev : ∃ e, gword s0 nmEv = some e ∧ e.toNat < nullMax)
    (hcc : ∃ c, gword s0 nmCC = some c ∧ c.toNat < nullMax) {L : Gam → State σ → Prop} :
    Inv.CostP σ guestCtx (fun s => ∃ Γ, PI bbc Γ0 s0 p0 L Γ s)
      phase2 FourthEncoderPhase2Final.phase2BoundTight := by
  intro s hs ⟨Γ, hIV, hL⟩ hg
  have hIV' := hIV
  obtain ⟨hT, hb4⟩ := hIV
  have hT' := hT
  obtain ⟨p1, hp1, hm, hxE, hnf, hG1, hmod1, hpg1, hd1, hbe1⟩ := hT
  obtain ⟨q1, hq1, hord1, hL1, -⟩ := id hG1
  rw [hp1] at hq1
  cases hq1
  have hevS : ∃ e, gword s nmEv = some e ∧ e.toNat < nullMax := by
    obtain ⟨e, he, hlt⟩ := hev
    exact ⟨e, by rw [gword_eq_of_lookup (hpg1 nmEv (by decide))]; exact he, hlt⟩
  have hccS : ∃ c, gword s nmCC = some c ∧ c.toNat < nullMax := by
    obtain ⟨c, hc, hlt⟩ := hcc
    exact ⟨c, by rw [gword_eq_of_lookup (hpg1 nmCC (by decide))]; exact hc, hlt⟩
  have hGh : G guestC (guestHooksR (σ := σ)) (heapOf Γ) s :=
    G_heapOnly relCfg_guestR drvCfg_guestHooksR hrg_guestC hG1 hevS hccS
  let a : AwE σ := ⟨guestCS, nwH (guestHooksR (σ := σ)), [], s, heapOf Γ, p1, p1.hp⟩
  have hGa : G guestCS (nwH (guestHooksR (σ := σ))) (heapOf Γ) s := g_iff.2 hGh
  have hK : Aw.AwOK a := ⟨hooksLawful_cs, tagSlots_cs, allocGlobs_cs, hord1.2.2.2.2.2.1, le_rfl, hord1,
    hord1.1⟩
  have hB : Below (heapOf Γ) p1.hp := by
    intro o ho
    obtain ⟨hoΓ, hr⟩ := mem_heapOf.1 ho
    have := (hL1.1 o hoΓ).2.2.2.2
    rw [hr] at this
    unfold Region.Live at this
    unfold Obj.hi
    unfold Obj.lo at this
    omega
  have hBA : Bal.BalNN a.s0 a.Γ0 := by
    obtain ⟨w, hw, o, ho, hob, hot⟩ := (bb_facts Ent hIV').ba
    exact ⟨o, mem_heapOf.2 ⟨ho, by rw [hot]; decide⟩, hot, by rw [hob]; exact hw⟩
  exact FourthEncoderPhase2Final.phase2_cost hK ⟨rfl, rfl⟩ rfl hBA s hs
    (awInv_init a hGa hp1 hB) hg
#print axioms tail_cost
section rules
variable {cs : List Cap} {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs}
theorem cost_decF {n : MlS} {sh : ShapeHOL} {e : ExpHOL 64}
    {body : ProgHOL 64} {E : Env} {F : Gam → Prop} {B : Nat}
    (G : ValueHOL 64 → Gam → Prop)
    (hfact : ∀ Γ s v, PI cs Γ0 s0 p0 (LE E F) Γ s → ev s e = some v → G v Γ)
    (hH : HooksLawful guestC (guestHooksR (σ := σ)))
    (hbody : ∀ v, Inv.CostP σ guestCtx
      (PE cs Γ0 s0 p0 (E.set n v) (fun Γ => F Γ ∧ G v Γ)) body B) :
    Inv.CostP σ guestCtx (PE cs Γ0 s0 p0 E F) (.dec n sh e body) B := by
  refine Inv.costP_dec fun s hs hp v hv hsh => ?_
  obtain ⟨Γ, hIV, hLL, hFF⟩ := hp
  apply (hbody v).pre
  intro t ht heq
  subst t
  exact ⟨Γ, ⟨Struct.trk_congr hH hIV.1 rfl rfl rfl rfl, hIV.2⟩,
    le_set ⟨hLL, hFF⟩ n v, hFF, hfact Γ s v ⟨hIV, hLL, hFF⟩ hv⟩

theorem cost_decU {n : MlS} {sh : ShapeHOL} {e : ExpHOL 64}
    {body : ProgHOL 64} {E : Env} {F : Gam → Prop} {B : Nat} (hn : E n = none)
    (hH : HooksLawful guestC (guestHooksR (σ := σ)))
    (hbody : Inv.CostP σ guestCtx (PE cs Γ0 s0 p0 E F) body B) :
    Inv.CostP σ guestCtx (PE cs Γ0 s0 p0 E F) (.dec n sh e body) B := by
  refine Inv.costP_dec fun s hs hp v hv hsh => ?_
  obtain ⟨Γ, hIV, hLL, hFF⟩ := hp
  apply hbody.pre
  intro t ht heq
  subst t
  refine ⟨Γ, ⟨Struct.trk_congr hH hIV.1 rfl rfl rfl rfl, hIV.2⟩, fun y w hy => ?_, hFF⟩
  have hne : n ≠ y := fun e => by rw [← e, hn] at hy; cases hy
  exact (lk_set_ne _ _ hne).trans (hLL y w hy)

theorem cost_seqRRP {P L : Gam → State σ → Prop} {a b : ProgHOL 64} {Ba Bb : Nat}
    (ha : HoareG σ guestCtx (fun s => ∃ Γ, P Γ s) a (RR cs Γ0 s0 p0 L))
    (hca : Inv.CostP σ guestCtx (fun s => ∃ Γ, P Γ s) a Ba)
    (hb : Inv.CostP σ guestCtx (fun s => ∃ Γ, PI cs Γ0 s0 p0 L Γ s) b Bb) :
    Inv.CostP σ guestCtx (fun s => ∃ Γ, P Γ s) (.seq a b) (Ba + Bb) := by
  refine Inv.costP_seq hca ?_ hb
  intro s hs hp hg hn
  have h := ha s hs hp (by rw [hn]; exact good_none)
  rcases h with ⟨hr, h⟩ | ⟨hr, h⟩
  · exact h
  · exact absurd hn hr

theorem cost_seqRR {P L : Gam → State σ → Prop} {a b : ProgHOL 64} {Ba Bb : Nat}
    (ha : HoareG σ guestCtx (fun s => ∃ Γ, P Γ s) a (RR cs Γ0 s0 p0 L))
    (hca : Cost σ guestCtx a Ba)
    (hb : Inv.CostP σ guestCtx (fun s => ∃ Γ, PI cs Γ0 s0 p0 L Γ s) b Bb) :
    Inv.CostP σ guestCtx (fun s => ∃ Γ, P Γ s) (.seq a b) (Ba + Bb) :=
  cost_seqRRP ha (Inv.costP_of_cost hca) hb
end rules
#print axioms cost_seqRR
section main
variable {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs}

/-- From the assignment to `cap`: the second loop and the tail. -/
theorem bb_rest (hp0 : ptrsOf s0 = some p0) (Ent : BbEnt Γ0 s0 p0)
    (hev : ∃ e, gword s0 nmEv = some e ∧ e.toNat < nullMax)
    (hcc : ∃ c, gword s0 nmCC = some c ∧ c.toNat < nullMax) (SR AR : BitVec 64) :
    Inv.CostP σ guestCtx (PE bbc Γ0 s0 p0 (E3 SR AR) (fun Γ => FB1 SR Γ ∧ FB2 AR Γ))
      (.seq (.assign .local cCap (.load .one (.op .add [lv cAr, cw 24])))
        (.seq (.assign .local cI (cw 0)) (.seq loopAR phase2)))
      (cAR + FourthEncoderPhase2Final.phase2BoundTight) := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  let F : Gam → Prop := fun Γ => FB1 SR Γ ∧ FB2 AR Γ
  rw [← Nat.zero_add (cAR + FourthEncoderPhase2Final.phase2BoundTight)]
  refine cost_seqRR (cs := bbc) (Γ0 := Γ0) (s0 := s0) (p0 := p0)
    (Ba := 0) (Bb := cAR + FourthEncoderPhase2Final.phase2BoundTight)
    (L := fun Γ t => ∃ v, CountValue v ∧ LE ((E3 SR AR).set cCap v) F Γ t)
    (hassignT hH (E := E3 SR AR) (F := F) CountValue ?_) (cost_assign _ _ _) ?_
  · intro Γ s v hP hv
    obtain ⟨o, ho, hb, ht⟩ := hP.2.2.2
    have hl := hP.2.1 cAr _ (show E3 SR AR cAr = some (.val (.word AR)) by rfl)
    rw [← hb] at hl
    exact count_of_load (Struct.trk_G hP.1.1) ho (by rw [ht]; decide) hl hv
  intro s hs ⟨Γ, hIV, cap, hcap, hLoc⟩ hgood
  have hnext : Inv.CostP σ guestCtx (PE bbc Γ0 s0 p0 ((E3 SR AR).set cCap cap) F)
      (.seq (.assign .local cI (cw 0)) (.seq loopAR phase2))
      (cAR + FourthEncoderPhase2Final.phase2BoundTight) := by
    rw [← Nat.zero_add (cAR + FourthEncoderPhase2Final.phase2BoundTight)]
    refine cost_seqRR (cs := bbc) (Γ0 := Γ0) (s0 := s0) (p0 := p0)
      (Ba := 0) (Bb := cAR + FourthEncoderPhase2Final.phase2BoundTight)
      (hassignT hH (n := cI) (E := (E3 SR AR).set cCap cap) (F := F)
      (fun v => v = .val (.word (0 : BitVec 64))) ?_) (cost_assign _ _ _) ?_
    · intro Γ' t v _ hv
      rw [ev_cw] at hv
      exact (Option.some.inj hv).symm
    refine cost_seqRRP (cs := bbc) (Γ0 := Γ0) (s0 := s0) (p0 := p0)
      (L := fun Γ t => ∃ IW, LE (EB2 AR IW) (FB2 AR) Γ t)
      ?_ (loopAR_cost.pre ?_) (tail_cost hp0 Ent hev hcc)
    · refine hoareG_pre (bb_loop2 Ent AR) ?_
      rintro t _ ⟨Γ', hTrack, v, rfl, hl⟩
      refine ⟨Γ', hTrack, le_mono ?_ (fun _ h => h.2) hl⟩
      intro x w hw
      by_cases hi : x = cI
      · subst x
        simpa (config := {decide := true}) [EB2, Env.set, cI] using hw
      by_cases ha : x = cAr
      · subst x
        simpa (config := {decide := true}) [EB2, E3, Env.set, cAr, cI, cCap] using hw
      have hi' : x ≠ nm "i" := hi
      have ha' : x ≠ nm "ar" := ha
      simp [EB2, E0, Env.set, hi', ha'] at hw
    · rintro t _ ⟨Γ', _, v, rfl, hl⟩
      exact at_index_zero (hl.1 cI _ rfl) (hl.1 cCap _ rfl) hcap
  exact hnext s hs ⟨Γ, hIV, hLoc⟩ hgood

set_option maxHeartbeats 8000000 in
theorem bb_after_loop1 (hp0 : ptrsOf s0 = some p0) (Ent : BbEnt Γ0 s0 p0)
    (hev : ∃ e, gword s0 nmEv = some e ∧ e.toNat < nullMax)
    (hcc : ∃ c, gword s0 nmCC = some c ∧ c.toNat < nullMax) (SR : BitVec 64) :
    Inv.CostP σ guestCtx (PE bbc Γ0 s0 p0 (E0.set cSr (.val (.word SR))) (FB1 SR))
      (.dec cAr .one (.load .one (.op .add [gE "bs", cw 8]))
        (.seq (.assign .local cCap (.load .one (.op .add [lv cAr, cw 24])))
          (.seq (.assign .local cI (cw 0)) (.seq loopAR phase2))))
      (cAR + FourthEncoderPhase2Final.phase2BoundTight) := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  have hQ := bblPost_locals (s0 := s0) (Γ0 := Γ0) (p0 := p0) hH
  refine cost_decF (G := fun v Γ => ∃ AR, v = .val (.word AR) ∧ FB2 AR Γ) ?_ hH ?_
  · intro Γ s v hP hv
    obtain ⟨A, rfl, S, hS, hSb, hSt⟩ := bs_slot Ent hP.1 (k := 1) (j := 8) (th := tHTb20) rfl (by decide)
      (by decide) hv
    exact ⟨A, rfl, S, hS, hSb, hSt⟩
  intro v s hs ⟨Γ, hIV, hLL, hFF⟩ hg
  obtain ⟨AR, rfl, hAR⟩ := hFF.2
  exact bb_rest hp0 Ent hev hcc SR AR s hs ⟨Γ, hIV, hLL, hFF.1, hAR⟩ hg

theorem bb_seq1 (hp0 : ptrsOf s0 = some p0) (Ent : BbEnt Γ0 s0 p0)
    (hev : ∃ e, gword s0 nmEv = some e ∧ e.toNat < nullMax)
    (hcc : ∃ c, gword s0 nmCC = some c ∧ c.toNat < nullMax) (SR : BitVec 64)
    (cap : ValueHOL 64) (hcap : CountValue cap) :
    Inv.CostP σ guestCtx (PE bbc Γ0 s0 p0 ((EB1 SR (BitVec.ofNat 64 0)).set cCap cap) (FB1 SR))
      (.seq loopSR
        (.dec cAr .one (.load .one (.op .add [gE "bs", cw 8]))
          (.seq (.assign .local cCap (.load .one (.op .add [lv cAr, cw 24])))
            (.seq (.assign .local cI (cw 0)) (.seq loopAR phase2)))))
      (cSR + (cAR + FourthEncoderPhase2Final.phase2BoundTight)) := by
  refine cost_seqRRP (cs := bbc) (Γ0 := Γ0) (s0 := s0) (p0 := p0)
    (L := fun Γ t => ∃ IW, LE (EB1 SR IW) (FB1 SR) Γ t)
    ?_ (loopSR_cost.pre ?_) ?_
  · refine hoareG_pre (bb_loop1 Ent SR) ?_
    rintro t _ ⟨Γ, hIV, hl⟩
    refine ⟨Γ, hIV, le_mono ?_ (fun _ h => h) hl⟩
    intro x w hw
    have hne : x ≠ cCap := by
      intro hx
      subst x
      simp (config := {decide := true}) [EB1, E0, Env.set, cCap] at hw
    simpa [Env.set, hne] using hw
  · rintro t _ ⟨Γ, _, hl⟩
    exact at_index_zero (hl.1 cI _ rfl) (hl.1 cCap _ rfl) hcap
  refine Inv.CostP.pre (bb_after_loop1 hp0 Ent hev hcc SR) (fun s _ ⟨Γ, hIV, IW, hl⟩ => ⟨Γ, hIV, ?_⟩)
  refine le_mono ?_ (fun Γ h => h) hl
  intro x w h
  by_cases hs : x = cSr
  · subst hs
    simp (config := {decide := true}) [E0, Env.set, cSr, cI] at h
    simp (config := {decide := true}) [EB1, E0, Env.set, cSr, cI, h]
  · have hs' : ¬ x = nm "sr" := hs
    simp (config := {decide := true}) [E0, Env.set, cSr, cI, hs'] at h

set_option maxHeartbeats 8000000 in
theorem bb_after_sr (hp0 : ptrsOf s0 = some p0) (Ent : BbEnt Γ0 s0 p0)
    (hev : ∃ e, gword s0 nmEv = some e ∧ e.toNat < nullMax)
    (hcc : ∃ c, gword s0 nmCC = some c ∧ c.toNat < nullMax) (SR : BitVec 64) :
    Inv.CostP σ guestCtx (PE bbc Γ0 s0 p0 (E0.set cSr (.val (.word SR))) (FB1 SR))
      (.dec cCap .one (.load .one (.op .add [lv cSr, cw 24]))
        (.dec cI .one (cw 0)
          (.seq loopSR
            (.dec cAr .one (.load .one (.op .add [gE "bs", cw 8]))
              (.seq (.assign .local cCap (.load .one (.op .add [lv cAr, cw 24])))
                (.seq (.assign .local cI (cw 0)) (.seq loopAR phase2)))))))
      (cSR + (cAR + FourthEncoderPhase2Final.phase2BoundTight)) := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  have hQ := bblPost_locals (s0 := s0) (Γ0 := Γ0) (p0 := p0) hH
  refine cost_decF (G := fun v _ => CountValue v) ?_ hH ?_
  · intro Γ s v hP hv
    obtain ⟨o, ho, hb, ht⟩ := hP.2.2
    have hl := hP.2.1 cSr _ (show (E0.set cSr (.val (.word SR))) cSr = some (.val (.word SR)) by rfl)
    rw [← hb] at hl
    exact count_of_load (Struct.trk_G hP.1.1) ho (by rw [ht]; decide) hl hv
  intro cap
  refine cost_decF (G := fun v _ => v = .val (.word (BitVec.ofNat 64 0))) ?_ hH ?_
  · intro Γ s v hP hv
    rw [ev_cw] at hv
    exact (Option.some.inj hv).symm
  intro v s hs ⟨Γ, hIV, hLL, hFF⟩ hg
  obtain ⟨⟨hF, hcap⟩, rfl⟩ := hFF
  have hLL' : LE ((EB1 SR 0).set cCap cap) (FB1 SR) Γ s := by
    refine ⟨?_, hF⟩
    intro x w hw
    apply hLL x w
    by_cases hi : x = cI
    · subst x
      simpa (config := {decide := true}) [EB1, Env.set, cI, cCap] using hw
    by_cases hC : x = cCap
    · subst x
      simpa (config := {decide := true}) [EB1, Env.set, cI, cCap] using hw
    change (((E0.set cSr (.val (.word SR))).set cI (.val (.word 0))).set cCap cap) x =
      some w at hw
    rw [env_set_ne _ _ hi, env_set_ne _ _ hC]
    rw [env_set_ne _ _ hC, env_set_ne _ _ hi] at hw
    exact hw
  exact bb_seq1 hp0 Ent hev hcc SR cap hcap s hs ⟨Γ, hIV, hLL'⟩ hg


theorem bblMain_cost (hp0 : ptrsOf s0 = some p0) (Ent : BbEnt Γ0 s0 p0)
    (hev : ∃ e, gword s0 nmEv = some e ∧ e.toNat < nullMax)
    (hcc : ∃ c, gword s0 nmCC = some c ∧ c.toNat < nullMax) :
    Inv.CostP σ guestCtx (PE bbc Γ0 s0 p0 E0 (fun _ => True)) bblBody (cSR + (cAR + FourthEncoderPhase2Final.phase2BoundTight)) := by
  have hH := (Rec.foldOK_guestR (σ := σ)).hH
  have hQ := bblPost_locals (s0 := s0) (Γ0 := Γ0) (p0 := p0) hH
  unfold bblBody phase1
  refine cost_decF (G := fun v Γ => ∃ SR, v = .val (.word SR) ∧ FB1 SR Γ) ?_ hH ?_
  · intro Γ s v hP hv
    obtain ⟨A, rfl, S, hS, hSb, hSt⟩ := bs_slot Ent hP.1 (k := 3) (j := 24) (th := tHTb52) rfl (by decide)
      (by decide) hv
    exact ⟨A, rfl, S, hS, hSb, hSt⟩
  intro v s hs ⟨Γ, hIV, hLL, hFF⟩ hg
  obtain ⟨SR, rfl, hSR⟩ := hFF.2
  exact bb_after_sr hp0 Ent hev hcc SR s hs ⟨Γ, hIV, hLL, hSR⟩ hg

#print axioms bblMain_cost
end main
def mainBound : Nat := cSR +
  (cAR + FourthEncoderPhase2Final.phase2BoundTight)

def mainPre (vs : List (ValueHOL 64)) (s : State σ) : Prop :=
  vs = [] ∧ ∃ Γ p, G guestC (guestHooksR (σ := σ)) Γ s ∧ ptrsOf s = some p ∧ BblPre s Γ

theorem callee_cost : Inv.CalleeCostP σ guestCtx (nm "build_block_access_list_rlp")
    mainPre mainBound := by
  have hF := Rec.foldOK_guestR (σ := σ)
  intro vs body callee rs hl s0 hs ⟨hloc, hvs, Γ, p, hG, hp, hpre⟩ hg
  have hl' := hl
  rw [hF.hX] at hl'
  obtain ⟨rfl, -, rfl⟩ := Struct.lookupCode_zero code_build_block_access_list_rlp hl'
  obtain ⟨hbs, hba, hev, hcc⟩ := hpre
  obtain ⟨q0, hq0, hord0, hL0, -⟩ := id hG
  rw [hp] at hq0
  cases hq0
  have Ent : BbEnt Γ s0 p := by
    obtain ⟨B, hB, hBt, hBg⟩ := hbs
    obtain ⟨T, hT, hTt, hTg⟩ := hba
    exact ⟨hord0, hL0, ⟨B.base, hBg, B, hB, rfl, hBt⟩, ⟨T.base, hTg, T, hT, rfl, hTt⟩⟩
  exact bblMain_cost hp Ent hev hcc s0 hs
    ⟨Γ, ⟨Struct.trk_refl hG hp, fun g _ => rfl⟩,
      fun x w h => absurd h (by simp [E0]), trivial⟩ hg

#print axioms callee_cost
end InitECandidate.Solver.MemSafe.BalCost.Main
