import InitECandidate.Solver.MemSafe.Ops7.HCr
import InitECandidate.Solver.MemSafe.Ops7.Create2

/-! # `op_create2`, paired -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedTactic false
set_option linter.unreachableTactic false
set_option linter.unusedVariables false
set_option linter.unusedSectionVars false

namespace InitECandidate.Solver.MemSafe.Ops7
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Types InitECandidate.Solver.MemSafe.Frames

variable {σ : Type}

structure Cr2Costs (σ : Type) (Bgc : Nat) : Prop where
  base : CrCosts σ Bgc
  c2 : CalleeCost σ guestCtx (nm "compute_create2_contract_address") 130680795480
  u2b : CalleeCost σ guestCtx (nm "u256_to_be32") 20

def bC2 (Bgc : Nat) : Nat := (1 + 130680795480 + 0) + bGcrC Bgc
def bAl2 (Bgc : Nat) : Nat := 1 + 2 + bC2 Bgc
def bS2 (Bgc : Nat) : Nat := 1 + 0 + bAl2 Bgc
def bEm2 (Bgc : Nat) : Nat := (1 + 274877907021 + 0) + bS2 Bgc
def bSalt2 (Bgc : Nat) : Nat := 1 + 2 + ((1 + 20 + 0) + bEm2 Bgc)
def bCr2 (Bgc : Nat) : Nat :=
  (1 + 0 + 0) + (1 + 0 + (1 + 0 + (1 + 0 + (1 + 0 + bCostC (bSalt2 Bgc)))))

section create2
variable {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame} {e c : BitVec 64}
  {rest : List Frame}
variable [Fact (ChainOf s0 fs)] [Fact (Phi s0 ≤ 30000002)]

local notation "KC" => KCall Γ0 s0 p0 fs
local notation "QC" => QCall Γ0 s0

theorem hcr_gc {Bgc : Nat} (hC2 : Cr2Costs σ Bgc) (hP : PreHyps σ) (hfs : fs = (e, c) :: rest) {q : BitVec 64}
    {d : Nat} {u0 : State σ} (hu : KC [q] d u0) {xs : List (MlS × ValueHOL 64)}
    (hxs : LocsAre u0.locals xs) {ms nn : BitVec 64} {en : ValueHOL 64}
    (len : xs.lookup (nm "endowment") = some en)
    (lca : xs.lookup (nm "ca") = some (.val (.word q)))
    (ls : xs.lookup (nm "s") = some (.val (.word ms)))
    (ln : xs.lookup (nm "n") = some (.val (.word nn)))
    (hsp : (fld u0.memory e 16).toNat < (fld u0.memory e 232).toNat) (hd : 3 ≤ d) :
    HC σ guestCtx (fun t => t = u0) crGc QC (bGcrC Bgc) := by
  unfold bGcrC
  unfold crGc
  refine hcq_gcr hC2.base hP hfs hu (en := en) (ms := ms) (mz := nn) ?_ hsp hd
  rw [evs_cons (la_ev hxs len) (evs_cons (la_ev hxs lca) (evs_cons (la_ev hxs ls)
    (evs_cons (la_ev hxs ln) evs_nil)))]
  rfl


theorem hcr2_c {Bgc : Nat} (hC2 : Cr2Costs σ Bgc) (hP : PreHyps σ) (hfs : fs = (e, c) :: rest) (ha0 : act s0 = 1) {q : BitVec 64}
    {d : Nat} {u0 : State σ} (hu : KC [q] d u0) {xs : List (MlS × ValueHOL 64)}
    (hxs : LocsAre u0.locals xs) {ms nn : BitVec 64} {en : ValueHOL 64}
    (len : xs.lookup (nm "endowment") = some en)
    (lca : xs.lookup (nm "ca") = some (.val (.word q)))
    (ls : xs.lookup (nm "s") = some (.val (.word ms)))
    (ln : xs.lookup (nm "n") = some (.val (.word nn)))
    (hsp : (fld u0.memory e 16).toNat < (fld u0.memory e 232).toNat) (hd : 3 ≤ d) :
    HC σ guestCtx (fun t => t = u0) cr2C QC (bC2 Bgc) := by
  unfold bC2
  have hQ : PostOK Γ0 s0 p0 fs QC := postOK_qc ha0
  unfold cr2C
  refine hcq_tabC hfs hQ.toC (E := c2E) (by simp [c2E]) c2_mem c2_fp c2_ok hC2.c2 hu ?_ ?_
  · intro vs hvs Γ1 p1 hrun hch hE hB
    obtain ⟨x1, r1, rfl, h1, hr1⟩ := evs_cons_inv hvs
    obtain ⟨x2, r2, rfl, h2, hr2⟩ := evs_cons_inv hr1
    obtain ⟨x3, r3, rfl, h3, hr3⟩ := evs_cons_inv hr2
    obtain ⟨x4, r4, rfl, h4, hr4⟩ := evs_cons_inv hr3
    obtain ⟨x5, r5, rfl, h5, hr5⟩ := evs_cons_inv hr4
    have := evs_zero hr5
    subst this
    have hq5 : x5 = .val (.word q) := by
      have := la_ev hxs lca
      rw [show ev u0 (lv (nm "ca")) = _ from this] at h5
      exact (Option.some.inj h5).symm
    subst hq5
    refine ⟨rfl, fun i pt v hpt hv => ?_⟩
    rcases i with _ | _ | _ | _ | _ | i
    · simp only [c2Sg, List.getElem?_cons_zero, Option.some.injEq] at hpt; subst hpt; trivial
    · simp only [c2Sg, List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hpt
      subst hpt; trivial
    · simp only [c2Sg, List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hpt
      subst hpt; trivial
    · simp only [c2Sg, List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hpt
      subst hpt; trivial
    · simp only [c2Sg, List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hpt hv
      subst hpt; subst hv
      exact ⟨q, rfl, hB q (List.mem_singleton_self q)⟩
    · simp [c2Sg] at hpt
  · intro st hk1 hkE hk112
    have hsp1 : (fld st.memory e 16).toNat < (fld st.memory e 232).toNat := by
      have h16 : fld st.memory e 16 = fld u0.memory e 16 :=
        hkE 2 (by decide) (by simp [evKs])
      have h232 : fld st.memory e 232 = fld u0.memory e 232 :=
        hkE 29 (by decide) (by simp [evKs])
      rw [h16, h232]; exact hsp
    exact hcr_gc hC2 hP hfs (kcall_congr hk1 rfl rfl rfl rfl) hxs len lca ls ln hsp1 hd


theorem hcr2_al {Bgc : Nat} (hC2 : Cr2Costs σ Bgc) (hP : PreHyps σ) (hfs : fs = (e, c) :: rest) (ha0 : act s0 = 1)
    {d : Nat} {u0 : State σ} (hu : KC [] d u0) {xs : List (MlS × ValueHOL 64)}
    (hxs : LocsAre u0.locals xs) {ms nn : BitVec 64} {en : ValueHOL 64}
    (len : xs.lookup (nm "endowment") = some en)
    (ls : xs.lookup (nm "s") = some (.val (.word ms)))
    (ln : xs.lookup (nm "n") = some (.val (.word nn)))
    (hsp : (fld u0.memory e 16).toNat < (fld u0.memory e 232).toNat) (hd : 3 ≤ d) :
    HC σ guestCtx (fun t => t = u0) cr2Al QC (bAl2 Bgc) := by
  unfold bAl2
  have hQ : PostOK Γ0 s0 p0 fs QC := postOK_qc ha0
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  unfold cr2Al
  obtain ⟨m, Γw, pm, hW⟩ := win_start (kcall_gk hu)
  refine hcq_winAlloc hfs hQ hW (N := BitVec.ofNat 64 24) (ev_cw _ 24) hC2.base.al ?_
  intro st q pc' hm hmono hW' hq8 hbnd hT
  have hN : (BitVec.ofNat 64 24).toNat = 24 := by decide
  have hB : BufOK guestC _ pc' q.toNat 20 :=
    lg_bufOK_sub (tmpBuf_bufOK hT) (le_refl _) (by rw [hN]; omega)
  have hK1 := kcall_of_gkb (gkb_of_win hF hfs hW' hB)
  have hxs1 := la_set (s := { st with locals := u0.locals }) hxs (nm "ca") (.val (.word q))
  exact hcr2_c hC2 hP hfs ha0 hK1 hxs1 (by lkq) (by lkq) (by lkq) (by lkq)
    (by show (fld st.memory e 16).toNat < (fld st.memory e 232).toNat; rw [hm]; exact hsp) hd


theorem hcr2_s {Bgc : Nat} (hC2 : Cr2Costs σ Bgc) (hP : PreHyps σ) (hfs : fs = (e, c) :: rest) (ha0 : act s0 = 1)
    {d : Nat} {u0 : State σ} (hu : KC [] d u0) {xs : List (MlS × ValueHOL 64)}
    (hxs : LocsAre u0.locals xs) {a0 a1 a2 a3 nn : BitVec 64} {en : ValueHOL 64}
    (lst : xs.lookup (nm "mstart") = some (wv [a0, a1, a2, a3]))
    (len : xs.lookup (nm "endowment") = some en)
    (ln : xs.lookup (nm "n") = some (.val (.word nn)))
    (hsp : (fld u0.memory e 16).toNat < (fld u0.memory e 232).toNat) (hd : 3 ≤ d) :
    HC σ guestCtx (fun t => t = u0) cr2S QC (bS2 Bgc) := by
  unfold bS2
  have hQ : PostOK Γ0 s0 p0 fs QC := postOK_qc ha0
  unfold cr2S
  refine hcq_pure hQ (Struct.pure_sat_word guestCtx_code) hC2.base.sw ?_
  intro vs hvs callee sv st hm hg hd' hbe hRv hsh
  have hs0 : ev u0 (lv (nm "mstart")) = some (wv [a0, a1, a2, a3]) := la_ev hxs lst
  rw [evs_cons hs0 evs_nil] at hvs
  simp only [Option.some.injEq] at hvs; subst hvs
  have hsv := hRv a0 a1 a2 a3 rfl
  subst hsv
  have hxs1 := la_set (s := { st with locals := u0.locals }) hxs (nm "s")
    (.val (.word (Struct.satWordF a0 a1 a2 a3)))
  exact hcr2_al hC2 hP hfs ha0 (kcall_congr hu hm hg hd' hbe) hxs1 (by lkq) (by lkq) (by lkq)
    (by show (fld st.memory e 16).toNat < (fld st.memory e 232).toNat; rw [hm]; exact hsp) hd


theorem hcr2_msg {Bgc : Nat} (hC2 : Cr2Costs σ Bgc) (hP : PreHyps σ) (hfs : fs = (e, c) :: rest) (ha0 : act s0 = 1)
    {d : Nat} {u0 : State σ} (hu : KC [] d u0) {xs : List (MlS × ValueHOL 64)}
    (hxs : LocsAre u0.locals xs) {a0 a1 a2 a3 nn : BitVec 64} {en : ValueHOL 64}
    (lst : xs.lookup (nm "mstart") = some (wv [a0, a1, a2, a3]))
    (len : xs.lookup (nm "endowment") = some en)
    (ln : xs.lookup (nm "n") = some (.val (.word nn)))
    (hsp : (fld u0.memory e 16).toNat < (fld u0.memory e 232).toNat) (hd : 3 ≤ d) :
    HC σ guestCtx (fun t => t = u0) cr2Msg QC (bS2 Bgc) := by
  unfold bS2
  unfold cr2Msg
  refine hcq_dec (Q := QC) (fun ro t l h => qcall_loc h l) ?_
  intro v hv hsh
  have hxs1 := la_set (s := u0) hxs (nm "msg") v
  exact hcr2_s hC2 hP hfs ha0 (kcall_congr hu rfl rfl rfl rfl) hxs1 (by lkq) (by lkq) (by lkq) hsp hd


theorem hcr2_em {Bgc : Nat} (hC2 : Cr2Costs σ Bgc) (hP : PreHyps σ) (hfs : fs = (e, c) :: rest) (ha0 : act s0 = 1)
    {d : Nat} {u0 : State σ} (hu : KC [] d u0) {xs : List (MlS × ValueHOL 64)}
    (hxs : LocsAre u0.locals xs) {a0 a1 a2 a3 nn X1 X2 : BitVec 64} {en : ValueHOL 64}
    (lst : xs.lookup (nm "mstart") = some (wv [a0, a1, a2, a3]))
    (len : xs.lookup (nm "endowment") = some en)
    (ln : xs.lookup (nm "n") = some (.val (.word nn)))
    (lx : xs.lookup (nm "x") = some (wv [X1, X2]))
    (hsp : (fld u0.memory e 16).toNat < (fld u0.memory e 232).toNat) (hd : 3 ≤ d)
    (h32 : X2.toNat % 32 = 0) (hb : (fld u0.memory e 32).toNat + X2.toNat ≤ 2 ^ 40) :
    HC σ guestCtx (fun t => t = u0) cr2Em QC (bEm2 Bgc) := by
  unfold bEm2
  unfold cr2Em
  have hx : ev u0 (Struct.rf 1 "x") = some (.val (.word X2)) :=
    Struct.ev_wv_word (hxs _ _ lx) (i := 1) (by simp)
  refine hcq_em hfs hC2.base.em hu hx h32 hb ?_
  intro st hKst hlen hkeep
  have hsp1 : (fld st.memory e 16).toNat < (fld st.memory e 232).toNat := by
    have h16 : fld st.memory e 16 = fld u0.memory e 16 := hkeep 2 (by decide) (by decide)
    have h232 : fld st.memory e 232 = fld u0.memory e 232 := hkeep 29 (by decide) (by decide)
    rw [h16, h232]; exact hsp
  exact hcr2_msg hC2 hP hfs ha0 (kcall_congr hKst rfl rfl rfl rfl) hxs lst len ln hsp1 hd


theorem hcr2_salt {Bgc : Nat} (hC2 : Cr2Costs σ Bgc) (hP : PreHyps σ) (hfs : fs = (e, c) :: rest) (ha0 : act s0 = 1)
    {d : Nat} {u0 : State σ} (hu : KC [] d u0) {xs : List (MlS × ValueHOL 64)}
    (hxs : LocsAre u0.locals xs) {a0 a1 a2 a3 nn X1 X2 : BitVec 64} {en sv : ValueHOL 64}
    (lst : xs.lookup (nm "mstart") = some (wv [a0, a1, a2, a3]))
    (len : xs.lookup (nm "endowment") = some en)
    (ln : xs.lookup (nm "n") = some (.val (.word nn)))
    (lx : xs.lookup (nm "x") = some (wv [X1, X2]))
    (lsv : xs.lookup (nm "saltv") = some sv)
    (hsp : (fld u0.memory e 16).toNat < (fld u0.memory e 232).toNat) (hd : 3 ≤ d)
    (h32 : X2.toNat % 32 = 0) (hb : (fld u0.memory e 32).toNat + X2.toNat ≤ 2 ^ 40) :
    HC σ guestCtx (fun t => t = u0) cr2Salt QC (bSalt2 Bgc) := by
  unfold bSalt2
  have hQ : PostOK Γ0 s0 p0 fs QC := postOK_qc ha0
  have hF := Hooks.frameCfg_guestHooksR (σ := σ)
  unfold cr2Salt
  obtain ⟨m, Γw, pm, hW⟩ := win_start (kcall_gk hu)
  refine hcq_winAlloc hfs hQ hW (N := BitVec.ofNat 64 32) (ev_cw _ 32) hC2.base.al ?_
  intro st q pc' hm hmono hW' hq8 hbnd hT
  have hN : (BitVec.ofNat 64 32).toNat = 32 := by decide
  rw [hN] at hT
  have hxs1 := la_set (s := { st with locals := u0.locals }) hxs (nm "salt") (.val (.word q))
  refine hcq_winCall hfs hQ (sg := u2bSg) rfl rfl u2b_mem u2b_fp hC2.u2b hW' ?_ ?_
  · intro vs hvs
    obtain ⟨x1, r1, rfl, h1, hr1⟩ := evs_cons_inv hvs
    obtain ⟨x2, r2, rfl, h2, hr2⟩ := evs_cons_inv hr1
    have := evs_zero hr2
    subst this
    have hq2 : x2 = .val (.word q) := by
      have := la_ev hxs1 (x := nm "salt") (v := .val (.word q)) rfl
      rw [this] at h2
      exact (Option.some.inj h2).symm
    subst hq2
    refine ⟨rfl, fun i pt v hpt hv => ?_⟩
    rcases i with _ | _ | i
    · simp only [u2bSg, List.getElem?_cons_zero, Option.some.injEq] at hpt; subst hpt; trivial
    · simp only [u2bSg, List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hpt hv
      subst hpt; subst hv
      exact ⟨q, rfl, tmpBuf_bufOK hT⟩
    · simp [u2bSg] at hpt
  · rintro t hl ⟨Γ2, p2, hW2, -⟩
    have hK := kcall_of_gk (gk_of_win hF hfs hW2)
    obtain ⟨k16, k32, k232⟩ := winI_keep hfs hW2
    have hmem : st.memory = u0.memory := hm
    have hxsT : LocsAre t.locals ((nm "salt", .val (.word q)) :: xs) := la_cong hxs1 hl
    refine hcr2_em hC2 hP hfs ha0 hK hxsT (a0 := a0) (a1 := a1) (a2 := a2) (a3 := a3) (nn := nn)
      (X1 := X1) (X2 := X2) (en := en) (by lkq) (by lkq) (by lkq) (by lkq) ?_ hd h32 ?_
    · show (fld t.memory e 16).toNat < (fld t.memory e 232).toNat
      rw [k16, k232]; exact hsp
    · rw [k32]; exact hb


theorem hcr2_main {Bgc : Nat} (hC2 : Cr2Costs σ Bgc) (hP : PreHyps σ) (hfs : fs = (e, c) :: rest)
    (ha0 : act s0 = 1) (hk0 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ0 s0 p0 fs 0 s0)
    (hPhi : Phi s0 < 2 ^ 64) :
    HC σ guestCtx (fun t => t = s0) cr2Body QC (bCr2 Bgc) := by
  unfold bCr2
  unfold cr2Body
  have hQ : PostOK Γ0 s0 p0 fs QC := postOK_qc ha0
  refine hcq_tabC hfs hQ.toC (E := lgE2) (by simp [lgE2]) lg_rns_mem lg_rns_fp lg_rns_ok
    hC2.base.rns (kcall_of_gk hk0) (args := []) ?_ ?_
  · intro vs hvs Γ1 p1 _ _ _ _
    exact argsOK_any (by simp [lgRnsSg]) (by rw [evs_len hvs]; rfl)
  intro st1 hk1 hkE hk112
  refine hcq_pop hfs ha0 hC2.base.sp (kcall_congr hk1 (t := { st1 with locals := s0.locals }) rfl rfl rfl rfl) ?_
  intro v1 st2 hK2 ⟨ws1, hl1, hv1⟩ hsp2 h232 h32
  subst hv1
  have hxs1 := la_set (s := { st2 with locals := s0.locals }) (la_nil s0.locals) (nm "endowment") (wv ws1)
  refine hcq_pop hfs ha0 hC2.base.sp (kcall_congr hK2 rfl rfl rfl rfl) ?_
  intro v2 st3 hK3 ⟨ws2, hl2, hv2⟩ hsp3 h232' h32'
  subst hv2
  obtain ⟨a0, a1, a2, a3, rfl⟩ := Struct.wv4 hl2
  have hxs2 := la_set (s := { st3 with locals := (setVarHOLFinite (nm "endowment") (wv ws1)
    { st2 with locals := s0.locals }).locals }) hxs1 (nm "mstart") (wv [a0, a1, a2, a3])
  refine hcq_pop hfs ha0 hC2.base.sp (kcall_congr hK3 rfl rfl rfl rfl) ?_
  intro v3 st4 hK4 ⟨ws3, hl3, hv3⟩ hsp4 h232'' h32''
  subst hv3
  obtain ⟨b0, b1, b2, b3, rfl⟩ := Struct.wv4 hl3
  have hxs3 := la_set (s := { st4 with locals := (setVarHOLFinite (nm "mstart") (wv [a0, a1, a2, a3])
    { st3 with locals := (setVarHOLFinite (nm "endowment") (wv ws1)
      { st2 with locals := s0.locals }).locals }).locals }) hxs2 (nm "msize") (wv [b0, b1, b2, b3])
  refine hcq_pop hfs ha0 hC2.base.sp (kcall_congr hK4 rfl rfl rfl rfl) ?_
  intro v4 st5 hK5 ⟨ws4, hl4, hv4⟩ hsp5 h232''' h32'''
  subst hv4
  have hxs4 := la_set (s := { st5 with locals := (setVarHOLFinite (nm "msize") (wv [b0, b1, b2, b3])
    { st4 with locals := (setVarHOLFinite (nm "mstart") (wv [a0, a1, a2, a3])
    { st3 with locals := (setVarHOLFinite (nm "endowment") (wv ws1)
      { st2 with locals := s0.locals }).locals }).locals }).locals }) hxs3 (nm "saltv") (wv ws4)
  refine hcr_cost hC2.base hfs hPhi ha0 (ce := cr2Cost0) (c0f := fun W => BitVec.ofNat 64 12000 +
      (BitVec.ofNat 64 6 * W + BitVec.ofNat 64 2 * W)) ?_ (fun W hW => ?_)
    (kcall_congr hK5 rfl rfl rfl rfl) hxs4
    (a0 := a0) (a1 := a1) (a2 := a2) (a3 := a3) (b0 := b0) (b1 := b1) (b2 := b2) (b3 := b3)
    (by lkq) (by lkq) hsp5 ?_
  · intro t W hW
    exact ev_add3 (ev_cw _ 12000) (ev_mul2 (ev_cw _ 6) (by rw [ev_lv]; exact hW))
      (ev_mul2 (ev_cw _ 2) (by rw [ev_lv]; exact hW))
  · rw [BitVec.toNat_add, BitVec.toNat_add, BitVec.toNat_mul, BitVec.toNat_mul, BitVec.toNat_ofNat,
      BitVec.toNat_ofNat, BitVec.toNat_ofNat]
    have h1 : 12000 % 2 ^ 64 = 12000 := by norm_num
    have h2 : 2 % 2 ^ 64 = 2 := by norm_num
    have h6 : 6 % 2 ^ 64 = 6 := by norm_num
    rw [h1, h2, h6, Nat.mod_eq_of_lt (a := 2 * W.toNat) (by omega),
      Nat.mod_eq_of_lt (a := 6 * W.toNat) (by omega),
      Nat.mod_eq_of_lt (a := 6 * W.toNat + 2 * W.toNat) (by omega), Nat.mod_eq_of_lt (by omega)]
    omega
  · intro st X1 X2 W cv hKst hxs hcv hsp h32 hb
    exact hcr2_salt hC2 hP hfs ha0 hKst hxs (nn := Struct.satWordF b0 b1 b2 b3) (en := wv ws1)
      (sv := wv ws4) (by lkq) (by lkq) (by lkq) (by lkq) (by lkq) hsp (by omega) h32 hb

end create2

/-- **`op_create2` under `PreOpX … M`.** -/
theorem op_create2_condCost {Bgc : Nat} (hC2 : Cr2Costs σ Bgc) {M : Nat} (hM : M ≤ 30000002) :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "op_create2") (sg0 [])
      (PreOpX guestC tEV tCK GP GR M) (bCr2 Bgc) := by
  obtain ⟨_, hcode⟩ : PairValid (declPair Guest.Software.guestFn_op_create2) :=
    declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 600) (by decide)) ⟨_, rfl⟩
  intro vs body callee rs hl s0 hs0 ⟨hloc, Γ, p, hG, hps0, _, hpre⟩
  obtain ⟨⟨⟨fs, hch, hE⟩, hΦM, hrdy⟩, hJ⟩ := hpre
  rw [guestCtx_code] at hl
  obtain ⟨ps', hps, -⟩ := lookupCode_k hl
  rw [show nm "op_create2" = (declPair Guest.Software.guestFn_op_create2).1 from rfl, hcode] at hps
  simp only [Option.some.injEq, Prod.mk.injEq] at hps
  obtain ⟨-, rfl, -⟩ := hps
  obtain ⟨e, c, rest, hfs, -, -, -⟩ := hch.chain
  have hk0 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ s0 p fs 0 s0 :=
    ⟨⟨hJ, Γ, p, runT_refl hG hps0, hch, hE⟩, by omega, Or.inl rfl⟩
  have : Fact (ChainOf s0 fs) := ⟨hch.chain⟩
  have : Fact (Phi s0 ≤ 30000002) := ⟨le_trans hΦM hM⟩
  rw [cr2Body_eq]
  exact (hcr2_main hC2 preHyps_proved hfs (by unfold act; rw [if_pos hrdy]) hk0 (by omega)).2
    s0 hs0 rfl

end InitECandidate.Solver.MemSafe.Ops7
#print axioms InitECandidate.Solver.MemSafe.Ops7.hcr_gc
#print axioms InitECandidate.Solver.MemSafe.Ops7.hcr2_c
#print axioms InitECandidate.Solver.MemSafe.Ops7.hcr2_al
#print axioms InitECandidate.Solver.MemSafe.Ops7.hcr2_s
#print axioms InitECandidate.Solver.MemSafe.Ops7.hcr2_msg
#print axioms InitECandidate.Solver.MemSafe.Ops7.hcr2_em
#print axioms InitECandidate.Solver.MemSafe.Ops7.hcr2_salt
#print axioms InitECandidate.Solver.MemSafe.Ops7.hcr2_main
#print axioms InitECandidate.Solver.MemSafe.Ops7.op_create2_condCost
