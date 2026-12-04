import InitECandidate.Solver.MemSafe.Frames.SCGuestX
import InitECandidate.Solver.MemSafe.Frames.HC
import InitECandidate.Solver.MemSafe.D0.ProCost
import InitECandidate.Solver.Walk.H23A

/-!
# `start_child` under the frame invariant

`start_child`'s kind-2 callees (`destroy_storage`, `increment_nonce`) and `frame_start` are priced
under `G`; the paired judgment `HC` follows `sc_sumSpecT`'s memory-safety proof step by step, which
gives the callee entry facts at each call.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 3200000
set_option linter.unusedTactic false
set_option linter.unreachableTactic false
set_option linter.unusedVariables false

namespace InitECandidate.Solver.MemSafe.Frames
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type} {X : Ctx 64}

/-- One record store `st cur_cont + 8j, x` on its own (the step of `stsT_store`). -/
theorem stsT_store1 {C : Cfg} {H : Hooks σ} {St : Nat → Bool} {tEV tCK : Nat}
    (hF : FrameCfg C H tEV tCK) {gwF : List MlS} {Γ : Gam} {s0 : State σ} {p : Ptrs}
    {cm e0 c0 kind q : BitVec 64} {lw : List (MlS × BitVec 64)} {L : List (Nat × BitVec 64)}
    (hord : p.Ordered) (hL : Layout C p Γ) {j : Nat} (hj0 : 2 < j)
    (hj : j < 13) (hj5 : j ≠ 5) {x : MlS} {w : BitVec 64} (hx : (x, w) ∈ lw) (hnd : ∀ kx ∈ L, kx.1 ≠ j) :
    HoareG σ X (STsT C H St tEV tCK gwF Γ s0 p cm e0 c0 kind q lw L)
      (stG "cur_cont" (8 * j) (lv x))
      (fun r u => r = none ∧ STsT C H St tEV tCK gwF Γ s0 p cm e0 c0 kind q lw ((j, w) :: L) u) := by
  refine hoareG_stG fun u _ ⟨hsf, hq, hlw, hLs⟩ g0 v hg0 hv => ?_
  obtain rfl : g0 = q := Option.some.inj (hg0.symm.trans hq)
  rw [ev_lv, hlw _ hx] at hv
  cases hv
  refine ⟨w, rfl, fun _ => ⟨rfl, sfT_store hF hsf hord hL hq hj0 hj hj5 w, hq, hlw, ?_⟩⟩
  intro kx hkx
  rcases List.mem_cons.mp hkx with rfl | hkx
  · exact ⟨hj, fld_upd_eq _⟩
  · obtain ⟨h1, h2⟩ := hLs kx hkx
    refine ⟨h1, ?_⟩
    rw [fld_upd_ne _ (q_off_ne h1 hj (hnd kx hkx))]
    exact h2

/-- The pushed chain at the end of the record stores (the `key` step of `sc_tailT`). -/
theorem sc_key {C : Cfg} {H : Hooks σ} {tEV tCK : Nat} (hF : FrameCfg C H tEV tCK)
    {St : Nat → Bool} (hSt : St tEV = false ∧ St tCK = false)
    {gwA : List MlS} {Γ : Gam}
    {s0 : State σ} {p : Ptrs} (hG : G C H Γ s0) {fs rest : List Frame}
    {e0 c0 : BitVec 64} (hch : ChainL C tEV tCK Γ s0 fs) (hfs : fs = (e0, c0) :: rest)
    (hsp : (fld s0.memory e0 evSp).toNat < (fld s0.memory e0 evStackCap).toNat)
    {cm kind cmm os osz q : BitVec 64} (hkd : kind ≠ 0)
    (hmm : cmm.toNat = (fld s0.memory e0 evMem).toNat + (fld s0.memory e0 evMemCap).toNat)
    (hout : osz = 0 ∨ os.toNat + osz.toNat ≤ (fld s0.memory e0 evMemLen).toNat)
    {P : Gam → Mem → Ptrs → Frame → Prop} {R : Gam → Mem → Frame → Frame → Prop}
    {XP : Gam → State σ → List Frame → BitVec 64 → BitVec 64 → BitVec 64 → Prop}
    (hPush : PushEH σ C H St tEV tCK P R XP)
    {lw : List (MlS × BitVec 64)} {cmark : BitVec 64}
    (hxp : XP Γ s0 fs cm cmark cmm)
    (hmk0 : MarkOK C tEV Γ s0 cmark.toNat cmm.toNat)
    (hfa0 : ∀ f ∈ fs, FrameAbove C tEV tCK Γ cmark.toNat cmm.toNat f)
    (hrel0 : rest ≠ [] → cmark.toNat < mkOf s0.memory c0 ∧ mmOf s0.memory c0 < cmm.toNat)
    {L : List (Nat × BitVec 64)} (h48 : (6, cmark) ∈ L) (h56 : (7, cmm) ∈ L) (h72 : (9, os) ∈ L)
    (h80 : (10, osz) ∈ L) :
    ∀ u, STsT C H St tEV tCK (nmEv :: nmCC :: gwA) Γ s0 p cm e0 c0 kind q lw L u →
      ∃ Γ2 p2, RunT C H (nmEv :: nmCC :: gwA) Γ s0 Γ2 u p p2 ∧ ChainX C tEV tCK P R Γ2 u ∧
        Phi u ≤ Phi s0 + (fld s0.memory cm 40).toNat + 2 ∧ RootK s0 u := by
  have hH := hF.hooks
  intro u ⟨hsf, hq, _, hLs⟩
  obtain ⟨Γ2, p2, e, q', hrun, hpk, he, hq', hrec, hblk, ⟨o, ho, hob, hot, hfr⟩, f64, f192,
    ftop, fpar, fparc, fknd, f216, ⟨y, hy, hyl⟩, hfplt, hnx, hq40⟩ := hsf
  rw [hq, Option.some.injEq] at hq'
  subst hq'
  have ⟨p0, hp0, hord, hL, _⟩ := hG
  obtain rfl : p0 = p := Option.some.inj (hp0.symm.trans hrun.1)
  have ⟨pp2, hpp2, hord2, hL2, _⟩ := hrun.2.2.2.2.2.1
  have hp2e : pp2 = p2 := Option.some.inj (hpp2.symm.trans hrun.2.1)
  rw [hp2e] at hord2 hL2
  have hfk := framesKept_of_protKeepS hF hSt hL hch hpk
  have hosz := ev_size hF hL2 ho hot
  have hm6 : fld u.memory q 48 = cmark := (hLs _ h48).2
  have hm7 : fld u.memory q 56 = cmm := (hLs _ h56).2
  have hm9 : fld u.memory q 72 = os := (hLs _ h72).2
  have hm10 : fld u.memory q 80 = osz := (hLs _ h80).2
  have hps0 := hrun.1
  have hpu := hrun.2.1
  have hmo := hrun.2.2.1
  have hext := hrun.2.2.2.1
  have hnf := hrun.2.2.2.2.1
  have hrun' := hrun
  have hcmm : cmm.toNat = p0.fp := by
    rw [hmm]; exact hch.topMem e0 c0 rest hfs p0 hps0
  have hfm : cmm.toNat < p0.fp ∨ ∃ y ∈ Γ2, y.lo = cmm.toNat := Or.inr ⟨y, hy, hyl.trans hcmm.symm⟩
  have hmf : cmm.toNat ≤ p0.fp := le_of_eq hcmm
  have hsp0 := (hmk0.ptrs p0 hps0).1
  have hnew : ∀ o' ∈ Γ2, o'.base = e → o'.ty = tEV → ∀ p', ptrsOf s0 = some p' → o'.hi ≤ p'.sp := by
    intro o' ho' hb' ht' p' hp'
    obtain rfl := ptrs_some hps0 hp'
    obtain rfl : o' = o := base_unique hL2 ho' ho (hb'.trans hob.symm)
    have hr : (C.ty o'.ty).region = .scratch := by rw [ht']; exact hmk0.rg.1
    have hv := (live_of hL2 ho').2.2 hr
    have hpos := (lay_obj hL2 ho').2.2.1
    have hs : scratchEnd < 2 ^ 64 := by decide
    have hlt : o'.hi - 1 < 2 ^ 64 := by unfold Obj.hi at *; omega
    have hin : InO o' (BitVec.ofNat 64 (o'.hi - 1)) := by
      unfold InO; rw [toNat_ofNat_lt hlt]; unfold Obj.hi Obj.lo at *; omega
    have hna := hfr _ hin
    rw [toNat_ofNat_lt hlt] at hna
    unfold Ptrs.Allocated at hna
    have hO := hord
    have hO2 := hord2
    unfold Ptrs.Ordered at hO hO2
    obtain ⟨m1, m2, m3⟩ := hmo
    unfold Obj.hi Obj.lo at *
    omega
  have hmk : ChildMarks C tEV tCK Γ2 u [] (e, q) (e0, c0) rest := by
    unfold ChildMarks mkOf mmOf
    dsimp only
    rw [show ckMark = 48 from rfl, show ckMemMark = 56 from rfl, hm6, hm7]
    refine ⟨markOK_step hps0 hpu hord hord2 hL hL2 hmo hext hnf hfm
      (fun e' he' het _ => ev13_of_protKeepS hF hSt.1 hL hpk he' het) hmk0, ?_, ?_, ?_, ?_⟩
    · intro f hf o' ho' hb' ht' hab
      simp only [List.nil_append, List.mem_singleton] at hf
      subst hf
      have := hnew o' ho' hb' ht' p0 hps0
      unfold Above at hab
      rw [ht', hmk0.rg.1] at hab
      simp only at hab
      have hpos := (lay_obj hL2 ho').2.2.1
      unfold Obj.hi Obj.lo at *
      omega
    · intro f hf
      rw [← hfs] at hf
      have hfo := hch.objs f hf
      exact frameAbove_step hord hord2 hL hL2 hmo hext hnf hmf hfm hfo.1 hfo.2 (hfa0 f hf)
    · intro l3 f l4 hf hne
      have hfm : f ∈ fs := by rw [hfs, hf]; simp
      have h1 := fk_ck hfk hfm (k := 48) (by simp)
      have h2 := fk_ck hfk hfm (k := 56) (by simp)
      rw [h1, h2]
      cases l3 with
      | nil =>
          simp only [List.nil_append, List.cons.injEq] at hf
          obtain ⟨rfl, rfl⟩ := hf
          obtain ⟨a1, a2⟩ := hrel0 hne
          simp only [mkOf, mmOf, ckMark, ckMemMark] at a1 a2
          exact ⟨a1, a2⟩
      | cons g l3' =>
          simp only [List.cons_append, List.cons.injEq] at hf
          obtain ⟨-, hf'⟩ := hf
          cases rest with
          | nil => simp at hf'
          | cons r0 r1 =>
              obtain ⟨a1, a2⟩ := hrel0 (by simp)
              have hcm := (hch.marks [] (e0, c0) r0 r1 (by rw [hfs]; rfl)).2.2.2.1 l3' f l4 hf' hne
              simp only [mkOf, mmOf, ckMark, ckMemMark] at a1 a2 hcm
              exact ⟨lt_trans a1 hcm.1, lt_trans hcm.2 a2⟩
    · intro p' hp'
      obtain rfl := ptrs_some hpu hp'
      omega
  have hcl : ChainL C tEV tCK Γ2 u ((e, q) :: fs) := by
    refine chainL_push hch hfs hext hfk he hq ⟨o, ho, hob, hot⟩ ⟨_, hrec, rfl, rfl⟩
      ?_ ?_ ?_ fpar fparc hsp ?_ ?_ ?_ (gStep_of_runT hF hSt.1 hG hrun' hpk e0) hnew hmk
      (Or.inl f216)
    · intro hm
      obtain ⟨f, hf, hfe⟩ := List.mem_map.mp hm
      obtain ⟨o1, ho1, hob1, hot1⟩ := ev_obj hch hf
      have hsz1 := ev_size hF hL ho1 hot1
      have h1 := congrArg BitVec.toNat (hob1.trans hfe)
      have h2 := congrArg BitVec.toNat hob
      refine hfr e ⟨Nat.le_of_eq h2, by unfold Obj.hi; omega⟩
        (Helpers.allocated_of_inObj hL ⟨o1, ho1, Nat.le_of_eq h1, by unfold Obj.hi; omega⟩)
    · intro hm
      obtain ⟨f, hf, hfe⟩ := List.mem_map.mp hm
      obtain ⟨o1, ho1, hob1, hot1⟩ := ck_obj hch hf
      have hsz1 := ck_size hF hL ho1 hot1
      have h1 := congrArg BitVec.toNat (hob1.trans hfe)
      exact hblk q (Nat.le_refl _) (by omega)
        (Helpers.allocated_of_inObj hL ⟨o1, ho1, Nat.le_of_eq h1, by unfold Obj.hi; omega⟩)
    · show fld u.memory q 16 ≠ 0
      rw [fknd]; exact hkd
    · show (fld u.memory q 56).toNat = _
      rw [hm7]; exact hmm
    · show fld u.memory q 80 = 0 ∨ (fld u.memory q 72).toNat + (fld u.memory q 80).toNat ≤ _
      rw [hm9, hm10]; exact hout
    · intro p' hp'
      rw [hrun.2.1, Option.some.injEq] at hp'
      subst hp'
      exact ftop
  refine ⟨Γ2, p2, hrun', ⟨_, hcl, hPush hG hch hfs hxp hrun' hpk ⟨o, ho, hob, hot, hfr⟩ hrec hnx
    hq40 hm6 hm7⟩, ?_,
    rootK_push hch.chain (by rw [hfs]; exact List.cons_ne_nil _ _) hcl.chain⟩
  have hw := wt_le u.memory e q
  have h64 : (fld u.memory e 64).toNat = (fld s0.memory cm 40).toNat := by rw [f64]
  have h192 : (fld u.memory e 192).toNat = 0 := by rw [f192]; rfl
  show Phi u ≤ Phi s0 + (fld s0.memory cm 40).toNat + 2
  rw [phi_eq hcl.chain, wsum_push hfk, phi_eq hch.chain]
  omega

/-- The entry facts of a kind-2 callee (`buf 20` target) from `SKT`. -/
theorem skT_cost {C : Cfg} {H : Hooks σ} (hH : HooksLawful C H) {St : Nat → Bool} (hJ : JrPG C)
    {gwK : List MlS} (hgJ : JrOut gwK) {Γ : Gam} {s0 : State σ} {p : Ptrs}
    (hG0 : G C H Γ s0) (hJ0 : JrNZ s0) {tgt : BitVec 64} (hbuf : BufOK C Γ p tgt.toNat 20)
    {f : MlS} {Bf : Nat} (hcf : CondCost σ X C H f (sgB gwK) (fun _ s _ => JrNZ s) Bf) :
    Inv.CostP σ X (fun u => SKT C H St gwK Γ s0 p u ∧
        u.locals.lookup (nm "target") = some (.val (.word tgt)))
      (callD f [lv (nm "target")]) (1 + Bf + 0) := by
  refine Inv.costP_callD hcf ?_
  rintro s - ⟨⟨-, -, Γ1, p1, hrun, -, -⟩, htg⟩ vs hvs callee
  rw [evs_cons (ev_lv_eq htg) evs_nil] at hvs
  cases hvs
  have hb1 := bufOK_runT hG0 hrun hbuf
  refine ⟨Γ1, p1, (G_locFree hH s _ _).mpr hrun.2.2.2.2.2.1, (ptrsOf_congr rfl).trans hrun.2.1, ?_,
    jrNZ_congr (s := s) rfl (jrNZ_runT hJ hgJ hrun hJ0)⟩
  refine ⟨rfl, fun i pt v hpt hv => ?_⟩
  match i, hpt, hv with
  | 0, hpt, hv =>
    simp only [List.getElem?_cons_zero, Option.some.injEq] at hpt hv
    subst hpt hv
    exact ⟨tgt, rfl, hb1⟩

/-- `x = f(args)` with an unconditionally priced callee of price `0`. -/
theorem costP_callA0 {P : State σ → Prop} {k : VarKind} {x f : MlS} {args : List (ExpHOL 64)}
    (cf : CalleeCost σ X f 0) :
    Inv.CostP σ X P (.call (some (some (k, x), none)) f args) (1 + 0 + 0) :=
  Inv.costP_call (Pre := fun _ _ => True) (Bh := 0) (Inv.calleeCostP_of_calleeCost cf)
    (fun _ _ _ _ _ _ => trivial) (by intro _ _ _ _ h; cases h)

/-- A record store, paired. -/
theorem hc_stsT {C : Cfg} {H : Hooks σ} {St : Nat → Bool} {tEV tCK : Nat}
    (hF : FrameCfg C H tEV tCK) {gwF : List MlS} {Γ : Gam} {s0 : State σ} {p : Ptrs}
    {cm e0 c0 kind q : BitVec 64} {lw : List (MlS × BitVec 64)} {L : List (Nat × BitVec 64)}
    (hord : p.Ordered) (hL : Layout C p Γ) {j k : Nat} {x : MlS}
    (hcost : Cost σ X (stG "cur_cont" k (lv x)) 0) (hk : k = 8 * j) (hj0 : 2 < j)
    (hj : j < 13) (hj5 : j ≠ 5) {w : BitVec 64} (hx : (x, w) ∈ lw) (hnd : ∀ kx ∈ L, kx.1 ≠ j)
    {c : ProgHOL 64} {Q : Option (PanSemResultExact 64) → State σ → Prop} {Bc : Nat}
    (hc : HC σ X (STsT C H St tEV tCK gwF Γ s0 p cm e0 c0 kind q lw ((j, w) :: L)) c Q Bc) :
    HC σ X (STsT C H St tEV tCK gwF Γ s0 p cm e0 c0 kind q lw L)
      (.seq (stG "cur_cont" k (lv x)) c) Q (0 + Bc) := by
  subst hk
  exact hc_seq (hc_cost (stsT_store1 hF hord hL hj0 hj hj5 hx hnd) hcost)
    (fun r t _ hr _ h => absurd h.1 hr) (hc_pre hc (fun u _ h => h.2))

/-- The tail (`frame_start(); return 0`), paired; `frame_start` priced under `G`. -/
theorem hc_tailSC {C : Cfg} {H : Hooks σ} {tEV tCK M : Nat} {gwS : List MlS}
    {P : Gam → Mem → Ptrs → Frame → Prop} {R : Gam → Mem → Frame → Frame → Prop} {Bfst : Nat}
    (cfst : CondCost σ X C H (nm "frame_start") (sg0 gwS) (PreInvX C tEV tCK P R M) Bfst)
    (hret : Cost σ X (.return (cw 0)) 0) (hF : FrameCfg C H tEV tCK)
    {St : Nat → Bool} (hSt : St tEV = false ∧ St tCK = false) (hJ : JrPG C)
    {gwA : List MlS} (hsubS : ∀ g, g ∈ gwS → g ∈ gwA) (hgJ : JrOut (gwA)) {Γ : Gam}
    {s0 : State σ} {p : Ptrs} (hG : G C H Γ s0) (hJ0 : JrNZ s0) {fs rest : List Frame}
    {e0 c0 : BitVec 64} (hch : ChainL C tEV tCK Γ s0 fs) (hfs : fs = (e0, c0) :: rest)
    (hsp : (fld s0.memory e0 evSp).toNat < (fld s0.memory e0 evStackCap).toNat)
    {cm kind cmm os osz q : BitVec 64} (hkd : kind ≠ 0)
    (hmm : cmm.toNat = (fld s0.memory e0 evMem).toNat + (fld s0.memory e0 evMemCap).toNat)
    (hout : osz = 0 ∨ os.toNat + osz.toNat ≤ (fld s0.memory e0 evMemLen).toNat)
    (hΦM : Phi s0 + (fld s0.memory cm 40).toNat + 2 ≤ M) {vs : List (ValueHOL 64)}
    (hvs : vs.head? = some (.val (.word cm)))
    {XP : Gam → State σ → List Frame → BitVec 64 → BitVec 64 → BitVec 64 → Prop}
    (hPush : PushEH σ C H St tEV tCK P R XP)
    (hfst : SumSpecT σ X C H (nm "frame_start") (sg0 gwS) (PreInvX C tEV tCK P R M)
      (QLeX C tEV tCK P R))
    (hfsE : NoEvm σ X (nm "frame_start")) {lw : List (MlS × BitVec 64)} {cmark : BitVec 64}
    (hxp : XP Γ s0 fs cm cmark cmm)
    (hmk0 : MarkOK C tEV Γ s0 cmark.toNat cmm.toNat)
    (hfa0 : ∀ f ∈ fs, FrameAbove C tEV tCK Γ cmark.toNat cmm.toNat f)
    (hrel0 : rest ≠ [] → cmark.toNat < mkOf s0.memory c0 ∧ mmOf s0.memory c0 < cmm.toNat)
    {L : List (Nat × BitVec 64)} (h48 : (6, cmark) ∈ L) (h56 : (7, cmm) ∈ L) (h72 : (9, os) ∈ L)
    (h80 : (10, osz) ∈ L) :
    HC σ X (STsT C H St tEV tCK (nmEv :: nmCC :: gwA) Γ s0 p cm e0 c0 kind q lw L)
      (.seq (callD (nm "frame_start") []) (.return (cw 0)))
      (SPostT C H tEV tCK P R gwA Γ s0 p vs) ((1 + Bfst + 0) + 0) := by
  have hH := hF.hooks
  refine ⟨sc_tailT hF hSt hJ hsubS hgJ hG hJ0 hch hfs hsp hkd hmm hout hΦM hvs hPush hfst hfsE hxp
    hmk0 hfa0 hrel0 h48 h56 h72 h80, ?_⟩
  have hgJF : JrOut (nmEv :: nmCC :: gwA) := by
    intro g hg
    simp only [List.mem_cons, not_or]
    rcases jrGs_cases hg with rfl | rfl
    · exact ⟨by decide, by decide, hgJ _ hg⟩
    · exact ⟨by decide, by decide, hgJ _ hg⟩
  refine Inv.costP_seq (R := fun _ => True) (Inv.costP_callD cfst ?_) (fun _ _ _ _ _ => trivial)
    (Inv.costP_of_cost hret)
  rintro u - hst vs' hvs' callee
  rw [evs_nil] at hvs'
  cases hvs'
  obtain ⟨Γ2, p2, hrun, hchn, hΦ, -⟩ := sc_key (P := P) (R := R) hF hSt hG hch hfs hsp hkd hmm hout hPush
    hxp hmk0 hfa0 hrel0 h48 h56 h72 h80 u hst
  have hph : Phi (callEntryStateHOLFinite u callee) = Phi u := phi_locFree u _ _
  refine ⟨Γ2, p2, (G_locFree hH u _ _).mpr hrun.2.2.2.2.2.1, (ptrsOf_congr rfl).trans hrun.2.1,
    argsOK_any (any_sg0 gwS) rfl, ⟨(chainX_locFree u _ _).mpr hchn, by rw [hph]; omega⟩,
    jrNZ_congr (s := u) rfl (jrNZ_runT hJ hgJF hrun hJ0)⟩

/-- The bound of `start_child`'s body. -/
def bSCB (Bds Bmac Binc Bfo Bfst : Nat) : Nat :=
  max ((1 + 0 + 0) + ((1 + Bds + 0) + ((1 + Bmac + 0) + (1 + Binc + 0)))) 0 +
    (max 0 0 + (0 + ((1 + Bfo + 0) + (0 + (0 + (1 + 0 +
      (0 + (0 + (0 + (0 + (0 + (0 + (0 + (0 + ((1 + Bfst + 0) + 0)))))))))))))))

/-- **`start_child` under `G`** (the paired version of `sc_sumSpecT`). -/
theorem sc_cost {C : Cfg} {H : Hooks σ} {tEV tCK M : Nat} (hC : X.code.lookup = guestCode)
    (hD : DrvCfg C H tEV tCK) {St : Nat → Bool} (hSt : St tEV = false ∧ St tCK = false)
    (hSb : ∀ t ∈ keepTys, St t = false) (hJ : JrPG C) {gwK gwN gwS : List MlS} (hgwK : nmEv ∉ gwK ∧ nmCC ∉ gwK)
    (hgJ : JrOut (gwK ++ gwN ++ gwS))
    {NewPre : List (ValueHOL 64) → State σ → Gam → Prop}
    (hNP : ∀ vs (s : State σ) Γ (l : Locs) (c : Nat),
      NewPre vs { s with locals := l, clock := c } Γ ↔ NewPre vs s Γ)
    (hNPr : ∀ vs Γ (s : State σ) Γ' t, NewPre vs s Γ → ProtKeep C (nst St Γ) s t → Ext Γ Γ' →
      NewPre vs t Γ')
    (hds : StSum σ X C H St (nm "destroy_storage") (sgB gwK))
    (hmac : StSum σ X C H St (nm "mark_account_created") (sgB gwK))
    (hinc : StSum σ X C H St (nm "increment_nonce") (sgB gwK))
    (hfo : SumSpecA σ X C H (nm "frame_open") (sgFO gwN) (PreFO NewPre) (fun _ _ _ _ => False)
      (FOQ tEV tCK))
    (hfoE : NoEvm σ X (nm "frame_open"))
    {P : Gam → Mem → Ptrs → Frame → Prop} {R : Gam → Mem → Frame → Frame → Prop}
    {XP : Gam → State σ → List Frame → BitVec 64 → BitVec 64 → BitVec 64 → Prop}
    (hKE : KeepEH σ C H St tEV tCK P R XP) (hPush : PushEH σ C H St tEV tCK P R XP)
    (hfst : SumSpecT σ X C H (nm "frame_start") (sg0 gwS) (PreInvX C tEV tCK P R M)
      (QLeX C tEV tCK P R))
    (hfsE : NoEvm σ X (nm "frame_start"))
    (hW : ∀ {p : ProgHOL 64} {B : Nat}, InitECandidate.Solver.Walk.costFinH23 p = some B → Cost σ X p B)
    {Bds Bmac Binc Bfo Bfst : Nat}
    (cds : CondCost σ X C H (nm "destroy_storage") (sgB gwK) (fun _ s _ => JrNZ s) Bds)
    (cmac : CondCost σ X C H (nm "mark_account_created") (sgB gwK) (fun _ s _ => JrNZ s) Bmac)
    (cinc : CondCost σ X C H (nm "increment_nonce") (sgB gwK) (fun _ s _ => JrNZ s) Binc)
    (cfo : CalleeCost σ X (nm "frame_open") Bfo) (csnap : CalleeCost σ X (nm "state_snapshot") 0)
    (cfst : CondCost σ X C H (nm "frame_start") (sg0 gwS) (PreInvX C tEV tCK P R M) Bfst) :
    CondCost σ X C H (nm "start_child") (sgSC (gwK ++ gwN ++ gwS))
      (PreSCX C St tEV tCK M NewPre XP) (bSCB Bds Bmac Binc Bfo Bfst) := by
  intro vs body callee rs hl
  rintro s0 hs0 ⟨hloc, Γ, p', hG, -, -,
    ⟨cm, kind, cmark, cmm, nac, os, osz, ca, hvs, hkd, fs, e0, c0, rest, hch, hfs, hsp, hmm,
      hout, hΦM, hnp, hcm40, hmk0, hfa0, hrel0, hJ0, hbuf2, hxp⟩⟩ hg
  subst hvs
  rw [hC] at hl
  obtain ⟨ps, hps8, hlk⟩ := lookupCode_k hl
  rw [code_sc] at hps8
  simp only [Option.some.injEq, Prod.mk.injEq] at hps8
  obtain ⟨rfl, rfl, -⟩ := hps8
  have L : ∀ k x v, scParams[k]? = some (x, ShapeHOL.one) →
      (scArgs cm kind cmark cmm nac os osz ca)[k]? = some v → s0.locals.lookup x = some v :=
    fun k x v h1 h2 => by rw [hloc]; exact hlk k _ v h1 h2
  have lcm := L 0 (nm "cm") _ rfl rfl
  have lkind := L 1 (nm "kind") _ rfl rfl
  have lcmark := L 2 (nm "child_mark") _ rfl rfl
  have lcmm := L 3 (nm "child_mem_mark") _ rfl rfl
  have lnac := L 4 (nm "new_account_charged") _ rfl rfl
  have los := L 5 (nm "out_start") _ rfl rfl
  have losz := L 6 (nm "out_size") _ rfl rfl
  have lca := L 7 (nm "contract_address") _ rfl rfl
  have ⟨p, hps, hord, hL, _⟩ := hG
  have hF := hD.fc
  have hH := hF.hooks
  let gwA := gwK ++ gwN ++ gwS
  let args := scArgs cm kind cmark cmm nac os osz ca
  let SP := SPostT C H tEV tCK P R gwA Γ s0 p args
  let SKs := SKT C H St gwK Γ s0 p
  let RR : Option (PanSemResultExact 64) → State σ → Prop := fun r u =>
    (r = none ∧ SKs u) ∨ (r ≠ none ∧ SP r u)
  have hsubK : ∀ g, g ∈ gwK → g ∈ gwA := fun g h => by simp [gwA, h]
  have hgJK : JrOut gwK := jrOut_mono hsubK hgJ
  have he0 : gword s0 nmEv = some e0 ∧ gword s0 nmCC = some c0 := by
    obtain ⟨e', c', rest', hfs', he', hc', -⟩ := hch.chain
    rw [hfs] at hfs'
    simp only [List.cons.injEq, Prod.mk.injEq] at hfs'
    obtain ⟨⟨rfl, rfl⟩, rfl⟩ := hfs'
    exact ⟨he', hc'⟩
  have hcm40k : ∀ (u : State σ), ProtKeep C (nst St Γ) s0 u →
      fld u.memory cm 40 = fld s0.memory cm 40 := by
    intro u hpk
    unfold fld rd
    rw [hpk _ hcm40]
  have hRR : ∀ r t, InCtx t X → r ≠ none → Good r → RR r t → SP r t :=
    fun r t _ hr _ h => h.elim (fun h => absurd h.1 hr) (fun h => h.2)
  have hRR' : ∀ (P' : State σ → Prop) r t, InCtx t X → r ≠ none → Good r →
      ((r = none ∧ P' t) ∨ (r ≠ none ∧ SP r t)) → SP r t :=
    fun _ r t _ hr _ h => h.elim (fun h => absurd h.1 hr) (fun h => h.2)
  have H0 : HC σ X (fun u => u = s0) scBody SP (bSCB Bds Bmac Binc Bfo Bfst) := by
    unfold bSCB
    refine hc_dec fun s _ hs v1 hv1 _ => ?_
    have hs' := hs.symm; subst hs'
    rw [ev_cw] at hv1; cases hv1
    refine hc_conseq (Q := SP) ?_ (fun _ _ h => h) (fun r t _ _ h => spostT_locals hH h _)
    have hsk1 : SKs (setVarHOLFinite (nm "csnap") (.val (.word (BitVec.ofNat 64 0))) s0) :=
      ⟨fun x hx => lk_set_ne _ _ (csnap_not_name hx).symm, ⟨_, lk_set_self _ _ _, _, rfl⟩, Γ, p,
        runT_locals hH (runT_refl hG hps) _, rfl, fun _ _ => rfl⟩
    -- the kind-2 part
    refine hc_seq (R := RR) ?_ hRR ?_
    · refine hc_ite ?_ (hc_skip fun u _ ⟨hu, _⟩ => Or.inl ⟨rfl, hu ▸ hsk1⟩)
      let SKm : State σ → Prop := fun u => SKs u ∧ u.memory = s0.memory
      let tgt := fld s0.memory cm 32
      let SKg : State σ → Prop := fun u =>
        SKs u ∧ u.locals.lookup (nm "target") = some (.val (.word tgt))
      let RRg : Option (PanSemResultExact 64) → State σ → Prop := fun r u =>
        (r = none ∧ SKg u) ∨ (r ≠ none ∧ SP r u)
      refine hc_pre (P := fun u => SKm u ∧ kind = 2) ?_ (fun u _ ⟨hu, w, hw, hw0⟩ => by
        subst hu
        refine ⟨⟨hsk1, rfl⟩, ?_⟩
        have hk : (setVarHOLFinite (nm "csnap") (.val (.word (BitVec.ofNat 64 0))) s0).locals.lookup
            (nm "kind") = some (.val (.word kind)) := by
          rw [lk_set_ne _ _ (by decide)]; exact lkind
        exact Spec.Inv.cmp_eq_true (ev_lv_eq hk) (ev_cw _ 2) hw hw0)
      refine hc_seq (R := fun r u => ((r = none ∧ SKm u) ∨ (r ≠ none ∧ SP r u)) ∧ kind = 2)
        ?_ (fun _ _ _ hr _ h => Or.inr ⟨hr, h.1.elim (fun h => absurd h.1 hr) (fun h => h.2)⟩) ?_
      · refine hc_mk (hoareG_callA (FunSpec.and (snapshot_spec hC) (funSpec_dom _)) ?_ ?_) (costP_callA0 csnap)
        · intro s _ ⟨⟨hsk, hm0⟩, hk2⟩ vs _ callee v st ⟨hR, hd, hbe⟩ _ hval
          obtain ⟨-, -, hm, hgl⟩ := hR (by simp [Good])
          obtain ⟨hlf, ⟨cv, hcv, w, rfl⟩, Γ1, p1, hrun, hfp, hpk⟩ := hsk
          obtain ⟨w', rfl⟩ := word_of_valid hcv hval
          refine ⟨Or.inl ⟨rfl, ⟨fun y hy => ?_, ⟨_, lk_set_self _ _ _, _, rfl⟩, Γ1, p1,
            runT_same hH hrun hm hgl hd hbe, hfp, fun a ha => ?_⟩, ?_⟩, hk2⟩
          · show (setVarHOLFinite _ _ _).locals.lookup y = _
            rw [lk_set_ne _ _ (csnap_not_name hy).symm]; exact hlf y hy
          · show st.memory a = _
            rw [hm]; exact hpk a ha
          · show st.memory = _
            rw [hm]; exact hm0
        · rintro s - - vs - callee r st ⟨hR, -, -⟩ - habn
          obtain ⟨-, ⟨v', hv', -⟩, -⟩ := hR (good_of_abn habn)
          subst hv'
          rcases habn with ⟨_, _, h⟩ | ⟨_, h⟩ <;> cases h
      · refine hc_pre (P := fun u => SKm u ∧ kind = 2) ?_ (fun u _ h => ⟨h.1.elim (fun h => h.2)
          (fun h => absurd rfl h.1), h.2⟩)
        refine hc_dec fun s _ ⟨⟨hsk, hm0⟩, hk2⟩ vt hvt _ => ?_
        have hcms : s.locals.lookup (nm "cm") = some (.val (.word cm)) :=
          (hsk.1 _ (by decide)).trans lcm
        have hvt' := ev_lLoad_eq hcms hvt
        rw [hm0] at hvt'
        subst hvt'
        have hbufT : BufOK C Γ p tgt.toNat 20 := hbuf2 hk2 p hps
        refine hc_conseq (Q := RRg) ?_ (fun _ _ h => h) ?_
        · refine hc_pre (P := SKg) ?_ (fun u _ hu => by
            subst hu
            exact ⟨skT_loc hH hsk _ (fun x hx => lk_set_ne _ _ (target_not_name hx).symm)
              (lk_set_ne _ _ (by decide)), lk_set_self _ _ _⟩)
          have hcall : ∀ {f : MlS} {Bf : Nat}, StSum σ X C H St f (sgB gwK) →
              CondCost σ X C H f (sgB gwK) (fun _ s _ => JrNZ s) Bf →
              HC σ X SKg (callD f [lv (nm "target")]) RRg (1 + Bf + 0) := fun hf hcf =>
            hc_mk (skT_callD_hoare (vs0 := args) (P := P) (R := R) (XP := XP) hF hSt hSb hJ hKE hsubK hgwK hgJK hG hJ0 hch hxp hbufT hf)
              (skT_cost hH hJ hgJK hG hJ0 hbufT hcf)
          refine hc_seq (R := RRg) (hcall hds cds) (fun _ _ _ _ _ h => h) ?_
          refine hc_pre (P := SKg) ?_ (fun u _ h => h.elim (fun h => h.2)
            (fun h => absurd rfl h.1))
          refine hc_seq (R := RRg) (hcall hmac cmac) (fun _ _ _ _ _ h => h) ?_
          refine hc_pre (P := SKg) (hcall hinc cinc)
            (fun u _ h => h.elim (fun h => h.2) (fun h => absurd rfl h.1))
        · intro r t _ _ h
          rcases h with ⟨h1, h2, -⟩ | ⟨h1, h2⟩
          · exact Or.inl ⟨h1, skT_loc hH h2 _ (fun x hx => lookup_resVarEq_ne _ _
              (target_not_name hx).symm) (lookup_resVarEq_ne _ _ (by decide))⟩
          · exact Or.inr ⟨h1, spostT_locals hH h2 _⟩
    -- the depth check and the rest
    refine hc_pre (P := SKs) ?_ (fun u _ h => h.elim (fun h => h.2) (fun h => absurd rfl h.1))
    refine hc_seq (R := RR) ?_ hRR ?_
    · refine hc_ite ?_ (hc_skip fun u _ ⟨hsk, _⟩ => Or.inl ⟨rfl, hsk⟩)
      refine hc_cost (hoareG_raise fun u _ ⟨hsk, _⟩ v _ => Or.inr ⟨by simp, ?_⟩) (hW (B := 0) (by decide_cbv))
      obtain ⟨-, -, Γ1, p1, hrun, hfp, hpk⟩ := hsk
      exact spostT_pre (P := P) (R := R) (XP := XP) hF hSt hKE hsubK hgwK hG hch hxp (runT_emptyLocals hH hrun) hfp hpk
        (fun v h => by cases h)
    refine hc_pre (P := SKs) ?_ (fun u _ h => h.elim (fun h => h.2) (fun h => absurd rfl h.1))
    refine hc_seq (R := fun r u => r = none ∧ SKs u) (hc_skip fun u _ h => ⟨rfl, h⟩)
      (fun r t _ hr _ h => absurd h.1 hr) ?_
    refine hc_pre (P := SKs) ?_ (fun u _ h => h.2)
    let gwF := nmEv :: nmCC :: gwA
    let SFs := SFT C H St tEV tCK gwF Γ s0 p cm e0 c0 kind
    have hpsO : ∀ pt ∈ (sgFO gwN).params, pt = .any := by
      intro pt h; simp only [List.mem_cons, List.mem_nil_iff, or_false] at h
      rcases h with rfl | rfl <;> rfl
    have hsubN : ∀ g, g ∈ (sgFO gwN).gw → g ∈ gwF := by
      intro g h
      simp only [List.mem_cons] at h
      rcases h with h | h | h
      · exact h ▸ List.mem_cons_self ..
      · exact h ▸ List.mem_cons_of_mem _ (List.mem_cons_self ..)
      · exact List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (by simp [gwA, h]))
    have hsubKF : ∀ g, g ∈ gwK → g ∈ gwF := fun g h =>
      List.mem_cons_of_mem _ (List.mem_cons_of_mem _ (hsubK g h))
    -- frame_open
    refine hc_seq (R := fun r u => (r = none ∧ SFs u ∧ LFs s0 u) ∨ (r ≠ none ∧ SP r u)) ?_
      (hRR' (fun u => SFs u ∧ LFs s0 u)) ?_
    · refine hc_mk (hoareG_callD (FunSpec.and hfo hfoE) ?_ ?_)
        (Inv.costP_callD (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost cfo) (fun _ _ _ _ _ _ => trivial))
      · intro s _ hsk vs' hvs' callee' v' st ⟨hR, _⟩ _
        obtain ⟨hlf, hcs, Γ1, p1, hrun, hfp, hpk⟩ := hsk
        have hev' : evs s [lv (nm "cm"), lv (nm "kind")] =
            some [.val (.word cm), .val (.word kind)] :=
          evs_cons (lv_of rfl ((hlf _ (by decide)).trans lcm))
            (evs_cons (lv_of rfl ((hlf _ (by decide)).trans lkind)) evs_nil)
        rw [hev'] at hvs'; cases hvs'
        have hGe : G C H Γ1 (callEntryStateHOLFinite s callee') :=
          (G_locFree hH s _ _).mpr hrun.2.2.2.2.2.1
        have hpe : ptrsOf (callEntryStateHOLFinite s callee') = some p1 :=
          (ptrsOf_congr rfl).trans hrun.2.1
        have hevs : gword s nmEv = some e0 := by
          rw [← he0.1]; unfold gword; rw [hrun.2.2.2.2.2.2.1 _ hF.pgEv hgwK.1]
        have hccs : gword s nmCC = some c0 := by
          rw [← he0.2]; unfold gword; rw [hrun.2.2.2.2.2.2.1 _ hF.pgCC hgwK.2]
        obtain ⟨Γ2, q1, p2, hc, hq⟩ := hR (by simp [Good]) (not_abortive_ret _) Γ1 hGe
          ⟨p1, hpe, argsOK_any hpsO rfl⟩
          ⟨cm, kind, rfl, (hNP _ s Γ1 callee' _).mpr (hNPr _ Γ s0 Γ1 s hnp hpk hrun.2.2.2.1),
            ⟨e0, hevs⟩, ⟨c0, hccs⟩⟩
        have hq1 : q1 = p1 := Option.some.inj (hc.1.symm.trans hpe)
        subst q1
        obtain ⟨cm', kind', e, q, hvs2, -, hge, hgc, hrec, hblk, hcf, hpar, hparc, hknd, hq40⟩ :=
          hq v' rfl
        simp only [List.cons.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq, and_true]
          at hvs2
        obtain ⟨rfl, rfl⟩ := hvs2
        obtain ⟨⟨o, ho, hob, hot, hfr⟩, f64, f192, -, -, -, -, f40, hfp2, f216, hmy, hnx⟩ := hcf
        have hrun2 : RunT C H gwF Γ s0 Γ2 st p p2 :=
          runT_trans (runT_gw hsubKF hrun) (runT_of_sumCore hsubN hc
            (bkeep_congr (s := callEntryStateHOLFinite s callee') rfl rfl
              (bkeep_of_sumCore' hGe (fun a ha => absurd ha (argCells_any hpsO)) hc
                (fun a h => absurd h.2 id))))
        have hpk2 : ProtKeep C (nst St Γ) s0 st := protKeep_trans_nst hrun.2.2.2.1 hpk
          (protKeep_nst_of (protKeep_of_sumCore (s := callEntryStateHOLFinite s callee') hpsO hGe hc))
        obtain ⟨hmem, hfp12⟩ := hfp2 p1 p2 hpe hc.2.1
        have h40 : (fld st.memory e 40).toNat = 1024 := by rw [f40]; rfl
        refine Or.inl ⟨rfl, ⟨Γ2, p2, e, q, runT_locals hH hrun2 _, hpk2, hge, hgc, hrec,
          fun a h1 h2 ha => hblk p1 hpe a h1 h2 (allocated_mono hrun.2.2.1 ha),
          ⟨o, ho, hob, hot, fun a ha hal => hfr p1 hpe a ha (allocated_mono hrun.2.2.1 hal)⟩,
          f64.trans (hcm40k s hpk), f192, ?_, hpar e0 hevs, hparc c0 hccs, hknd, f216,
          by obtain ⟨y, hy, hyl⟩ := hmy p1 hpe; exact ⟨y, hy, hyl.trans hfp⟩, by omega,
          newX_mono hrun.2.2.1 (hnx p1 hpe), hq40⟩,
          hlf, hcs⟩
        show (fld st.memory e 24).toNat + (fld st.memory e 40).toNat = p2.fp
        omega
      · intro s _ hsk vs' hvs' callee' r' st ⟨hR, hnoE⟩ _ habn
        obtain ⟨hlf, hcs, Γ1, p1, hrun, hfp, hpk⟩ := hsk
        have hev' : evs s [lv (nm "cm"), lv (nm "kind")] =
            some [.val (.word cm), .val (.word kind)] :=
          evs_cons (lv_of rfl ((hlf _ (by decide)).trans lcm))
            (evs_cons (lv_of rfl ((hlf _ (by decide)).trans lkind)) evs_nil)
        rw [hev'] at hvs'; cases hvs'
        have hGe : G C H Γ1 (callEntryStateHOLFinite s callee') :=
          (G_locFree hH s _ _).mpr hrun.2.2.2.2.2.1
        have hpe : ptrsOf (callEntryStateHOLFinite s callee') = some p1 :=
          (ptrsOf_congr rfl).trans hrun.2.1
        have hevs : gword s nmEv = some e0 := by
          rw [← he0.1]; unfold gword; rw [hrun.2.2.2.2.2.2.1 _ hF.pgEv hgwK.1]
        have hccs : gword s nmCC = some c0 := by
          rw [← he0.2]; unfold gword; rw [hrun.2.2.2.2.2.2.1 _ hF.pgCC hgwK.2]
        refine Or.inr ⟨by simp, fun r'' hr'' hna'' => ?_⟩
        cases hr''
        obtain ⟨Γ2, q1, p2, hc, -⟩ := hR (good_of_abn habn) hna'' Γ1 hGe
          ⟨p1, hpe, argsOK_any hpsO rfl⟩
          ⟨cm, kind, rfl, (hNP _ s Γ1 callee' _).mpr (hNPr _ Γ s0 Γ1 s hnp hpk hrun.2.2.2.1),
            ⟨e0, hevs⟩, ⟨c0, hccs⟩⟩
        have hq1 : q1 = p1 := Option.some.inj (hc.1.symm.trans hpe)
        subst q1
        have hrun2 : RunT C H gwF Γ s0 Γ2 st p p2 :=
          runT_trans (runT_gw hsubKF hrun) (runT_of_sumCore hsubN hc
            (bkeep_congr (s := callEntryStateHOLFinite s callee') rfl rfl
              (bkeep_of_sumCore' hGe (fun a ha => absurd ha (argCells_any hpsO)) hc
                (fun a h => absurd h.2 id))))
        exact ⟨Γ2, p2, runT_emptyLocals hH hrun2, fun _ _ => ⟨fun v hv => absurd hv
          (not_returned_of_abn habn v), fun v hv => absurd hv (hnoE v)⟩⟩
    refine hc_pre (P := fun u => SFs u ∧ LFs s0 u) ?_
      (fun u _ h => h.elim (fun h => h.2) (fun h => absurd rfl h.1))
    refine hc_seq (R := fun r u => r = none ∧ SFs u ∧ LFs s0 u) (hc_skip fun u _ h =>
      ⟨rfl, h⟩) (fun r t _ hr _ h => absurd h.1 hr) ?_
    refine hc_pre (P := fun u => SFs u ∧ LFs s0 u) ?_ (fun u _ h => h.2)
    refine hc_seq (R := fun r u => r = none ∧ SFs u ∧ LFs s0 u) (hc_skip fun u _ h =>
      ⟨rfl, h⟩) (fun r t _ hr _ h => absurd h.1 hr) ?_
    refine hc_pre (P := fun u => SFs u ∧ LFs s0 u) ?_ (fun u _ h => h.2)
    -- the journal snapshot
    refine hc_decCall (FunSpec.and (snapshot_spec hC) (funSpec_dom _)) (Pre := fun _ _ => True)
      (Inv.calleeCostP_of_calleeCost csnap) (fun _ _ _ _ _ _ => trivial) ?_ ?_
    rotate_left
    · rintro s - - vs' - callee' r' st ⟨hR, -, -⟩ - habn
      obtain ⟨-, ⟨v', hv', -⟩, -⟩ := hR (good_of_abn habn)
      subst hv'
      rcases habn with ⟨_, _, h⟩ | ⟨_, h⟩ <;> cases h
    intro s _ ⟨hsf, hlf, hcs⟩ vs' _ callee' v' st ⟨hR, hd, hbe⟩ _ hsh
    obtain ⟨-, -, hm, hgl⟩ := hR (by simp [Good])
    obtain ⟨wsn, rfl⟩ := val_of_shapeEq_one' hsh
    refine hc_conseq (Q := SP) ?_ (fun _ _ h => h) (fun r t _ _ h => spostT_locals hH h _)
    have hsf0 : SFs (setVarHOLFinite (nm "snapshot") (.val (.word wsn))
        { st with locals := s.locals }) := sfT_same hH hsf hm hgl hd hbe
    obtain ⟨-, -, -, q, -, -, -, hgc0, -⟩ := id hsf0
    obtain ⟨cv, hcv, wcs, rfl⟩ := hcs
    let lw : List (MlS × BitVec 64) := [(nm "snapshot", wsn), (nm "csnap", wcs),
      (nm "child_mark", cmark), (nm "child_mem_mark", cmm), (nm "new_account_charged", nac),
      (nm "out_start", os), (nm "out_size", osz), (nm "contract_address", ca)]
    have hlw : ∀ xw ∈ lw, (setVarHOLFinite (nm "snapshot") (.val (.word wsn))
        { st with locals := s.locals }).locals.lookup xw.1 = some (.val (.word xw.2)) := by
      intro xw hxw
      simp only [lw, List.mem_cons, List.mem_nil_iff, or_false] at hxw
      rcases hxw with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;> dsimp only
      · exact lk_set_self _ _ _
      · rw [lk_set_ne _ _ (by decide)]; exact hcv
      · rw [lk_set_ne _ _ (by decide)]; exact (hlf _ (by decide)).trans lcmark
      · rw [lk_set_ne _ _ (by decide)]; exact (hlf _ (by decide)).trans lcmm
      · rw [lk_set_ne _ _ (by decide)]; exact (hlf _ (by decide)).trans lnac
      · rw [lk_set_ne _ _ (by decide)]; exact (hlf _ (by decide)).trans los
      · rw [lk_set_ne _ _ (by decide)]; exact (hlf _ (by decide)).trans losz
      · rw [lk_set_ne _ _ (by decide)]; exact (hlf _ (by decide)).trans lca
    have hST0 : STsT C H St tEV tCK gwF Γ s0 p cm e0 c0 kind q lw []
        (setVarHOLFinite (nm "snapshot") (.val (.word wsn)) { st with locals := s.locals }) :=
      ⟨hsf0, hgc0, hlw, fun _ h => by simp at h⟩
    refine hc_pre (P := STsT C H St tEV tCK gwF Γ s0 p cm e0 c0 kind q lw []) ?_
      (fun u _ hu => by subst hu; exact hST0)
    unfold scStores stCC
    refine hc_stsT hF hord hL (hW (B := 0) (by decide_cbv)) (j := 3) (by decide) (by decide) (by decide) (by decide) (x := nm "snapshot")
      (w := wsn) (by simp [lw]) (by simp) ?_
    refine hc_stsT hF hord hL (hW (B := 0) (by decide_cbv)) (j := 12) (by decide) (by decide) (by decide) (by decide) (x := nm "csnap")
      (w := wcs) (by simp [lw]) (by simp) ?_
    refine hc_stsT hF hord hL (hW (B := 0) (by decide_cbv)) (j := 6) (by decide) (by decide) (by decide) (by decide)
      (x := nm "child_mark") (w := cmark) (by simp [lw]) (by simp) ?_
    refine hc_stsT hF hord hL (hW (B := 0) (by decide_cbv)) (j := 7) (by decide) (by decide) (by decide) (by decide)
      (x := nm "child_mem_mark") (w := cmm) (by simp [lw]) (by simp) ?_
    refine hc_stsT hF hord hL (hW (B := 0) (by decide_cbv)) (j := 8) (by decide) (by decide) (by decide) (by decide)
      (x := nm "new_account_charged") (w := nac) (by simp [lw]) (by simp) ?_
    refine hc_stsT hF hord hL (hW (B := 0) (by decide_cbv)) (j := 9) (by decide) (by decide) (by decide) (by decide)
      (x := nm "out_start") (w := os) (by simp [lw]) (by simp) ?_
    refine hc_stsT hF hord hL (hW (B := 0) (by decide_cbv)) (j := 10) (by decide) (by decide) (by decide) (by decide)
      (x := nm "out_size") (w := osz) (by simp [lw]) (by simp) ?_
    refine hc_stsT hF hord hL (hW (B := 0) (by decide_cbv)) (j := 11) (by decide) (by decide) (by decide) (by decide)
      (x := nm "contract_address") (w := ca) (by simp [lw]) (by simp) ?_
    exact hc_tailSC cfst (hW (B := 0) (by decide_cbv)) (P := P) (R := R) (XP := XP) hF hSt hJ (fun g h => by simp [h]) (fun h => hgJ h) hG hJ0 hch hfs hsp
      (by rcases hkd with rfl | rfl <;> decide) hmm hout hΦM rfl hPush hfst hfsE hxp hmk0 hfa0 hrel0
      (by simp) (by simp) (by simp) (by simp)
  exact H0.2 s0 hs0 rfl hg

end InitECandidate.Solver.MemSafe.Frames
#print axioms InitECandidate.Solver.MemSafe.Frames.sc_key
#print axioms InitECandidate.Solver.MemSafe.Frames.stsT_store1
#print axioms InitECandidate.Solver.MemSafe.Frames.sc_cost
#print axioms InitECandidate.Solver.MemSafe.Frames.hc_tailSC
#print axioms InitECandidate.Solver.MemSafe.Frames.hc_stsT
#print axioms InitECandidate.Solver.MemSafe.Frames.skT_cost
#print axioms InitECandidate.Solver.MemSafe.Frames.costP_callA0
