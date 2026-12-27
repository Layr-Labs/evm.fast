import InitECandidate.Solver.MemSafe.PtC.S1
import InitECandidate.Solver.M6.ValTxAuth

/-!
# PtC: stages 1 to 3
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.PtC
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Entry
open InitECandidate.Solver.MemSafe.Ptx

variable {σ : Type}
variable [BaseHp]


section ghost
variable {E : PtE σ} {En : Env} {S : FS} {c : ProgHOL 64} {B : Nat}
  {Q : Option (PanSemResultExact 64) → State σ → Prop}

theorem cw_ghost {P : Prop} (hP : ∀ s : State σ, PA E En S s → P)
    (h : CW' (PA E En (fun f => S f ∨ f = Fct.prop P)) c B Q) : CW' (PA E En S) c B Q :=
  cw_pre h (fun t _ ht => pa_addprop ht P (hP t ht))

theorem cw_ghostF (f : Fct)
    (hf : ∀ s : State σ, PA E En S s → ∀ D Γ p, PtRun D E.Γ0 E.s0 E.p0 Γ s p →
      HoldsAll E.p0 Γ p s S → f.holds E.p0 Γ p s)
    (h : CW' (PA E En (addF S [f])) c B Q) : CW' (PA E En S) c B Q := by
  refine cw_pre h (fun t _ ht => ?_)
  obtain ⟨⟨D, Γ, p, hr, hD, hL⟩, hk⟩ := ht
  have ht' : PA E En S t := ⟨⟨D, Γ, p, hr, hD, hL⟩, hk⟩
  refine ⟨⟨D, Γ, p, hr, hD, fun g hg => ?_⟩, hk⟩
  rcases hg with hg | hg
  · exact hL g hg
  · rw [List.mem_singleton] at hg
    subst hg
    exact hf t ht' D Γ p hr hL

theorem cw_ghostE {wa x : BitVec 64} {nbl cnt n : Nat}
    (harr : S (Fct.arrbuf wa nbl cnt n)) (hx : x.toNat < cnt) (hxb : 8 * x.toNat < 2 ^ 64)
    (h : ∀ kw : BitVec 64, CW' (PA E En (addF S [Fct.memw (wa + x * BitVec.ofNat 64 8) kw, Fct.bufok0 kw n])) c B Q) :
    CW' (PA E En S) c B Q := by
  refine cw_pre_ex fun s hs hpa => ?_
  obtain ⟨⟨D, Γ, p, hr, hD, hL⟩, hlk⟩ := hpa
  have e8 : x * BitVec.ofNat 64 8 = BitVec.ofNat 64 (8 * x.toNat) := bv_mul_c x 8 hxb (by norm_num)
  refine ⟨_, ⟨⟨D, Γ, p, hr, hD, fun f hf => ?_⟩, hlk⟩, h (rd s.memory (wa + x * BitVec.ofNat 64 8))⟩
  obtain ⟨h1, h2, h3, hent, hcells⟩ := hL _ harr
  rcases hf with hf | hf
  · exact hL f hf
  · simp only [List.mem_cons, List.mem_singleton, List.not_mem_nil, or_false] at hf
    rcases hf with rfl | rfl
    · rw [e8]
      exact ⟨rfl, (hcells x.toNat hx).1, (hcells x.toNat hx).2⟩
    · have := hent x.toNat hx
      rw [e8]
      exact this

end ghost

theorem cw_exC {α : Type} {C : α → Prop} {P : α → State σ → Prop} {c : ProgHOL 64} {B : Nat}
    {Q : Option (PanSemResultExact 64) → State σ → Prop} (h : ∀ a, C a → CW' (P a) c B Q) :
    CW' (fun s => ∃ a, C a ∧ P a s) c B Q :=
  cw_pre_ex fun s _ ⟨a, ha, hP⟩ => ⟨P a, hP, h a ha⟩

/-- Authorization-list cap implied by `validate_transaction` on a set-code transaction. -/
def AuthImplProp (E : PtE σ) : Prop :=
  rd E.s0.memory (E.tx + BitVec.ofNat 64 0) = BitVec.ofNat 64 4 →
  nsS E.s0.memory (lst0 E) (cnt0 E).toNat < 2 ^ 30 →
  (T2 E).toNat ≤ 2144

omit [BaseHp] in
private theorem nsS_eq_of_ptRun {E : PtE σ} (hP : PtPre E) {D Γ u p}
    (hr : PtRun D E.Γ0 E.s0 E.p0 Γ u p) (hD : ∀ a, D a ≠ none → E.WSet a) :
    ∀ k ≤ (cnt0 E).toNat, nsS u.memory (lst0 E) k = nsS E.s0.memory (lst0 E) k
  | 0, _ => rfl
  | k + 1, hk => by
    simp only [nsS, Hooks.accNs]
    rw [nsS_eq_of_ptRun hP hr hD k (by omega), rd_acc hP hr hD (by omega) (by norm_num) (by norm_num)]

private theorem hdec_validate_auth {E : PtE σ} {En : Env} {S : FS}
    {QT : Option (PanSemResultExact 64) → State σ → Prop}
    {k : ProgHOL 64} (hP : PtPre E) (hQT : ResIns (nm "intrinsic") QT)
    (htx : En (nm "tx") = some (.val (.word E.tx)))
    (hsd : ∃ w, En (nm "sender") = some (.val (.word w)))
    (hGl : ∀ g ty, S (Fct.gobj g ty) → cW.contains g = false)
    (hk : ∀ a b c : BitVec 64, AuthImplProp E → Hoare σ guestCtx
      (PA E (En.set (nm "intrinsic") (wv [a, b, c])) (fun f => S f ∨ f = Fct.prop (a.toNat ≤ 2 ^ 24))) k QT) :
    Hoare σ guestCtx (PA E En S)
      (.decCall (nm "intrinsic") (.comb [.one, .one, .one]) (nm "validate_transaction")
        [lv (nm "tx"), lv (nm "sender")] k) QT := by
  refine hdecCallC2 hQT tab_validate_transaction
    (callOK_any csOK_nil (by simp) rfl validate_fin (fun s _ vs hvs => by rw [evs_length hvs]; rfl) hGl)
    M6.ValTxAuth.validate_val_auth
    (fun v f => ∃ a b c, v = wv [a, b, c] ∧
      (f = Fct.prop (a.toNat ≤ 2 ^ 24) ∨ f = Fct.prop (AuthImplProp E))) ?_ ?_
  · intro s vs callee v st D Γ Γ' p p' hpa hvs hr hL hstep hrun hc hR2 hsh f ⟨a, b, c, hv, hf⟩
    subst hv
    obtain ⟨a', b', c', e, ha, hauth⟩ := hR2 _ rfl
    have hinj := Ptx.wv_inj e
    simp only [List.cons.injEq] at hinj
    rcases hf with rfl | rfl
    · show a.toNat ≤ 2 ^ 24; rw [hinj.1]; exact ha
    · show AuthImplProp E
      obtain ⟨w, hsdw⟩ := hsd
      have hev : evs s [lv (nm "tx"), lv (nm "sender")] = some [.val (.word E.tx), .val (.word w)] :=
        evs_cons (ev_lv_eq (hpa.2 _ _ htx)) (evs_cons (ev_lv_eq (hpa.2 _ _ hsdw)) evs_nil)
      rw [hev] at hvs; cases hvs
      intro h4 hns
      obtain ⟨⟨D0, Γ0, p0, hr0, hD0, -⟩, -⟩ := hpa
      have htx0 := rd_tx hP hr0 hD0 (off := 0) (by norm_num) (by norm_num)
      have htx200 := rd_tx hP hr0 hD0 (off := 200) (by norm_num) (by norm_num)
      have htx208 := rd_tx hP hr0 hD0 (off := 208) (by norm_num) (by norm_num)
      have htx216 := rd_tx hP hr0 hD0 (off := 216) (by norm_num) (by norm_num)
      have htx280 := rd_tx hP hr0 hD0 (off := 280) (by norm_num) (by norm_num)
      obtain ⟨o, -, hob, -, htxw⟩ := txw_entry hP
      have hdn : (rd E.s0.memory (E.tx + BitVec.ofNat 64 200)).toNat < 2 ^ 32 := by
        have := htxw.2.2.1.2
        unfold Hooks.txF Obj.cell at this; rw [hob] at this; exact this
      have hal : (rd E.s0.memory (E.tx + BitVec.ofNat 64 216)).toNat < 2 ^ 31 := by
        have hhe : heapEnd = 2952790016 := rfl
        rcases htxw.2.2.2.1 with h0 | ⟨x, -, -, -, -, hx2⟩
        · unfold Hooks.txF Obj.cell at h0; rw [hob] at h0
          change (rd E.s0.memory (E.tx + BitVec.ofNat 64 216)).toNat = 0 at h0; omega
        · unfold Hooks.txF Obj.cell at hx2; rw [hob] at hx2
          change (rd E.s0.memory (E.tx + BitVec.ofNat 64 208)).toNat + 24 * (rd E.s0.memory (E.tx + BitVec.ofNat 64 216)).toNat ≤ heapEnd at hx2; omega
      have hta : (rd E.s0.memory (E.tx + BitVec.ofNat 64 280)).toNat < 2 ^ 28 := by
        have hhe : heapEnd = 2952790016 := rfl
        rcases htxw.2.2.2.2 with h0 | ⟨x, -, -, -, -, hx2⟩
        · unfold Hooks.txF Obj.cell at h0; rw [hob] at h0
          change (rd E.s0.memory (E.tx + BitVec.ofNat 64 280)).toNat = 0 at h0; omega
        · unfold Hooks.txF Obj.cell at hx2; rw [hob] at hx2
          change (rd E.s0.memory (E.tx + BitVec.ofNat 64 272)).toNat + 120 * (rd E.s0.memory (E.tx + BitVec.ofNat 64 280)).toNat ≤ heapEnd at hx2; omega
      have hres := hauth E.tx w rfl
        (by change rd s.memory (E.tx + BitVec.ofNat 64 0) = _; rw [htx0]; exact h4)
        (by change (rd s.memory (E.tx + BitVec.ofNat 64 200)).toNat < _; rw [htx200]; exact hdn)
        (by change (rd s.memory (E.tx + BitVec.ofNat 64 216)).toNat < _; rw [htx216]; exact hal)
        (by
          change nsS s.memory (rd s.memory (E.tx + BitVec.ofNat 64 208)) (rd s.memory (E.tx + BitVec.ofNat 64 216)).toNat < _
          rw [htx208, htx216]
          show nsS s.memory (lst0 E) (cnt0 E).toNat < 2 ^ 30
          rw [nsS_eq_of_ptRun hP hr0 hD0 (cnt0 E).toNat (le_refl _)]; exact hns)
        (by change (rd s.memory (E.tx + BitVec.ofNat 64 280)).toNat < _; rw [htx280]; exact hta)
      change (rd s.memory (E.tx + BitVec.ofNat 64 280)).toNat ≤ 2144 at hres
      rw [htx280] at hres
      exact hres
  · intro v hsh
    obtain ⟨ws, hlen, rfl⟩ := eq_wv_of_shapeEq' (k := 3) hsh
    obtain ⟨a, b, c, rfl⟩ : ∃ a b c, ws = [a, b, c] := by
      match ws, hlen with
      | [a, b, c], _ => exact ⟨a, b, c, rfl⟩
    intro s hs hpa htr
    have hAuth : AuthImplProp E := pa_prop hpa (Or.inr ⟨a, b, c, rfl, Or.inr rfl⟩)
    exact hk a b c hAuth s hs
      (pa_mono hpa (fun _ _ h => h) (fun f hf => hf.elim Or.inl (fun h => Or.inr ⟨a, b, c, rfl, Or.inl h⟩))) htr

theorem cw_dec_validate {E : PtE σ} {En : Env} {S : FS} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    {k : ProgHOL 64} (hP : PtPre E) (hQT : ResIns (nm "intrinsic") QT)
    (htx : En (nm "tx") = some (.val (.word E.tx)))
    (hsd : ∃ w, En (nm "sender") = some (.val (.word w)))
    (hGl : ∀ g ty, S (Fct.gobj g ty) → cW.contains g = false)
    (hk : ∀ a b c : BitVec 64, AuthImplProp E → CW'
      (PA E (En.set (nm "intrinsic") (wv [a, b, c])) (fun f => S f ∨ f = Fct.prop (a.toNat ≤ 2 ^ 24))) k (cbd k) QT) :
    CW' (PA E En S)
      (.decCall (nm "intrinsic") (.comb [.one, .one, .one]) (nm "validate_transaction")
        [lv (nm "tx"), lv (nm "sender")] k)
      (cbd (.decCall (nm "intrinsic") (.comb [.one, .one, .one]) (nm "validate_transaction")
        [lv (nm "tx"), lv (nm "sender")] k)) QT := by
  refine cw_decCall_gen (B := PB E S) (En := En)
    (Bk := fun v t => ∃ a b c : BitVec 64, v = wv [a, b, c] ∧ AuthImplProp E ∧
      PB E (fun f => S f ∨ f = Fct.prop (a.toNat ≤ 2 ^ 24)) t)
    (Ek := fun v => En.set (nm "intrinsic") v) (PreC := fun _ _ => True) hQT ?_ ?_ ?_ ?_ (hszW _ (sz_comb 3 (by norm_num)))
    (calleeCostP_tbl (by decide_cbv)) (fun _ _ _ _ _ _ => trivial) ?_
  · intro k' Q' hQ' hk'
    refine hdec_validate_auth hP hQ' htx hsd hGl fun a b c hAuth => ?_
    exact hoare_pre (hk' (wv [a, b, c]) (shEq_wv _ _ rfl)) fun t _ ht => ⟨⟨a, b, c, rfl, hAuth, ht.1⟩, ht.2⟩
  · intro v t l c ⟨a, b, c', hv, hAuth, hb⟩
    exact ⟨a, b, c', hv, hAuth, pb_loc hb l c⟩
  · intro s st v hlk
    exact lke_set (lke_restore hlk) _ v
  · intro v t w hl hlw ⟨a, b, c', hv, hAuth, hb⟩
    have h1' := hl (nm "intrinsic") v (env_set_self _ _ _)
    rw [h1'] at hlw
    obtain rfl : v = w := Option.some.inj hlw
    exact ⟨a, b, c', hv, hAuth, hb⟩
  · intro v hv
    refine cw_pre_ex fun s _ ⟨⟨a, b, c', hv', hAuth, hb⟩, hl⟩ => ?_
    subst hv'
    exact ⟨_, ⟨hb, hl⟩, hk a b c' hAuth⟩

end InitECandidate.Solver.MemSafe.PtC
