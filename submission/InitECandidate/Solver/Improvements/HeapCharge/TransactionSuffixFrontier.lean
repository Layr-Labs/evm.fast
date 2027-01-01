import InitECandidate.Solver.Improvements.HeapCharge.TransactionBuffers
import InitECandidate.Solver.Improvements.HeapCharge.ReceiptTail
import InitECandidate.Solver.MemSafe.Rec.TxEncFresh

/-!
The transaction encoder allocates the full bound, including a fixed 655 bytes.
Strengthen the TxEnc and Ptx proofs to preserve that size and charge at least
656 aligned bytes before the environment is allocated.
-/
set_option maxHeartbeats 0
set_option maxRecDepth 100000
set_option autoImplicit false

namespace InitECandidate.Solver.MemSafe.Rec
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Helpers
open InitECandidate.Solver.MemSafe.WaveHelpers InitECandidate.Solver.MemSafe.Hooks
open InitECandidate.Solver.MemSafe.Types

variable {σ : Type} {X : Ctx 64}

def HQbBound (a : Act σ) (r : Option (PanSemResultExact 64)) (t : State σ) : Prop :=
  HQa a r t ∧ ∀ v, r = some (.returned v) → ∃ (Bf : BitVec 64) (Bn : Nat), Bf.toNat % 8 = 0 ∧ a.p0.hp ≤ Bf.toNat ∧
    Bf.toNat + Bn ≤ heapEnd ∧ 655 ≤ Bn ∧ EncV Bf Bn v ∧ BlkH a Bf Bn t

theorem hqb_localsBound {a : Act σ} (hH : HooksLawful a.C a.H) {r : Option (PanSemResultExact 64)} {t : State σ} (L : LocalsH)
    (h : HQbBound a r t) : HQbBound a r { t with locals := L } := by
  refine ⟨hqa_locals hH L h.1, fun v hv => ?_⟩
  obtain ⟨Bf, Bn, a1, a2, a3, hb, a4, a5⟩ := h.2 v hv
  exact ⟨Bf, Bn, a1, a2, a3, hb, a4, blkH_congr (s := t) hH rfl rfl rfl rfl a5⟩

theorem hqb_of_abnBound {a : Act σ} {r : PanSemResultExact 64} {t : State σ} (habn : Abn r) (h : ¬ Abortive r → HHa a t) :
    HQbBound a (some r) t :=
  ⟨fun r' hr' hna => by cases hr'; exact h hna, fun v hv => absurd (Option.some.inj hv) (abn_ne_retV habn v)⟩

/-- **The body of `tx_encode_generic`.** -/
theorem te_hoareBound {H : Hooks σ} {ALPf AUPf : Mem → BitVec 64 → BitVec 64 → Nat}
    (hF : FoldOK σ X guestC H) (hE : EncHyps ALPf AUPf σ X H) {vs : List (ValueHOL 64)} {body : ProgHOL 64}
    {callee : HolFiniteMapExact MlS (ValueHOL 64)} {rs : ShapeHOL}
    (hl : PanSemStateFiniteExact.lookupCodeHOLFinite X.code.lookup (nm "tx_encode_generic") vs = some (body, callee, rs))
    {s0 : State σ} (hloc : s0.locals = callee) {Γ0 : Gam} {p0 : Ptrs}
    (ha : ActOK (actOf guestC H teSig [] vs s0 Γ0 p0) X) (hh : Heap (actOf guestC H teSig [] vs s0 Γ0 p0) Γ0 p0 s0) :
    HoareG σ X (fun t => t = s0) body (HQbBound (actOf guestC H teSig [] vs s0 Γ0 p0)) := by
  have hX := hF.hX
  have hA : AlignedDom X := hF.hal
  have halloc : CSumm σ X guestC H (nm "alloc") allocSig [] :=
    csumm_of_summ (builtinTab_sound hX hF.hH hF.hAC _ _ (by simp [builtinTab]))
  have hpsa : ∀ pt ∈ allocSig.params, pt = .any := by simp [allocSig]
  have hpsb : ∀ pt ∈ tebSig.params, pt = .any := by simp [tebSig]
  rw [hX] at hl
  obtain ⟨rfl, -, A0, B0, C0, rfl, hsA, hsB, hsC, hA', hB', hC'⟩ :=
    lookupCode_three code_tx_encode_generic (by decide) (by decide) (by decide) hl
  obtain ⟨TX, rfl⟩ := val_of_shapeEq_one hsA
  obtain ⟨M, rfl⟩ := val_of_shapeEq_one hsB
  obtain ⟨CI, rfl⟩ := val_of_shapeEq_one hsC
  set a := actOf guestC H teSig [] [.val (.word TX), .val (.word M), .val (.word CI)] s0 Γ0 p0
    with hadef
  have hpT : s0.locals.lookup (nm "tx") = some (.val (.word TX)) := by rw [hloc]; exact hA'
  have hpM : s0.locals.lookup (nm "mode") = some (.val (.word M)) := by rw [hloc]; exact hB'
  have hpC : s0.locals.lookup (nm "chain_id") = some (.val (.word CI)) := by rw [hloc]; exact hC'
  -- the tx object and its record invariant
  obtain ⟨o, ho, hob, hot⟩ : ∃ o ∈ Γ0, o.base = TX ∧ o.ty = tTX := by
    obtain ⟨w, hw, o, ho, hob, hot⟩ := ha.hargs0.2 0 (.fits (.ptr tTX)) (.val (.word TX)) rfl rfl
    cases hw
    exact ⟨o, ho, hob, hot⟩
  have hG0 : G guestC H Γ0 s0 := heap_G ha hh
  obtain ⟨p1, hp1, hord, hL0, -, -, -, hW⟩ := hG0
  have hp10 : p1 = p0 := by rw [hh.2.1] at hp1; exact (Option.some.inj hp1).symm
  subst hp10
  have hTxW := hE.get Γ0 s0 o hot (hW o ho)
  set Bn := boundF s0.memory TX ALPf AUPf with hBndef
  have e25 : txF s0.memory o 25 = fld s0.memory TX 200 := by unfold txF fld Obj.cell; rw [hob]
  have e26 : txF s0.memory o 26 = fld s0.memory TX 208 := by unfold txF fld Obj.cell; rw [hob]
  have e27 : txF s0.memory o 27 = fld s0.memory TX 216 := by unfold txF fld Obj.cell; rw [hob]
  have e33 : txF s0.memory o 33 = fld s0.memory TX 264 := by unfold txF fld Obj.cell; rw [hob]
  have e35 : txF s0.memory o 35 = fld s0.memory TX 280 := by unfold txF fld Obj.cell; rw [hob]
  have hlen := hTxW.2.2.1
  unfold TxLen at hlen
  rw [e25, e26, e27, e33, e35] at hlen
  have hal := hE.alp s0.memory (fld s0.memory TX 208) (fld s0.memory TX 216) (by omega)
  have hau := hE.aup s0.memory (fld s0.memory TX 272) (fld s0.memory TX 280)
  have hBn63 : Bn < 2 ^ 63 := by
    rw [hBndef]
    unfold boundF
    -- AUTH_N at 280 is the 147 · n term
    have h35 : (fld s0.memory TX 280).toNat = (txF s0.memory o 35).toNat := by rw [e35]
    omega
  unfold teBody
  -- `bound = tx_encode_bound(tx)`
  refine hoareG_decCall ((summ_funSpec hE.bsum).and hE.bval) ?_ ?_
  rotate_left
  · intro s _ hs vs hvs callee r st ⟨hR, _⟩ _ habn
    subst s
    rw [evs_cons (ev_lw hpT) evs_nil] at hvs
    cases hvs
    refine hqb_of_abnBound habn fun hna => ?_
    obtain ⟨Γ1, q1, he1, hh1, -⟩ := heap_call ha hh hR (abn_good' habn) hna
      (argsOK_any hpsb rfl) (fun x hx => absurd hx (argCells_any hpsb)) (by simp [tebSig])
      (by simp [tebSig])
    exact ⟨Γ1, q1, he1, heap_congr (s := st) ha.hH rfl rfl rfl rfl hh1⟩
  intro s _ hs vs hvs callee v st ⟨hR, hB⟩ _ hsh
  subst s
  rw [evs_cons (ev_lw hpT) evs_nil] at hvs
  cases hvs
  obtain ⟨Γ1, q1, he1, hh1, hm1, -, -⟩ := heap_call ha hh hR (by simp [Good]) (by simp [Abortive])
    (argsOK_any hpsb rfl) (fun x hx => absurd hx (argCells_any hpsb)) (by simp [tebSig])
    (by simp [tebSig])
  have hv1 := hB (by simp [Good]) TX rfl v rfl
  subst hv1
  set s1 := setVarHOLFinite (nm "bound") (.val (.word (BitVec.ofNat 64 Bn)))
    { st with locals := s0.locals } with hs1
  have hh1' : Heap a Γ1 q1 s1 := heap_congr (s := st) ha.hH rfl rfl rfl rfl hh1
  have hbl1 : s1.locals.lookup (nm "bound") = some (.val (.word (BitVec.ofNat 64 Bn))) :=
    lk_set_self _ _ _
  refine hoareG_conseq (P := fun t => t = s1) (Q := HQbBound a) ?_ (fun _ _ h => h)
    (fun r t _ _ h => hqb_localsBound ha.hH _ h)
  -- `buf = alloc(bound)`
  refine hoareG_decCall ((summ_funSpec halloc).and (allocSpec_alloc hX)) ?_ ?_
  rotate_left
  · intro s _ hs vs hvs callee r st2 ⟨hR, _⟩ _ habn
    subst s
    rw [evs_cons (ev_lw hbl1) evs_nil] at hvs
    cases hvs
    refine hqb_of_abnBound habn fun hna => ?_
    obtain ⟨Γ2, q2, he2, hh2, -⟩ := heap_call ha hh1' hR (abn_good' habn) hna (argsOK_any hpsa rfl)
      (fun x hx => absurd hx (argCells_any hpsa)) (by simp [allocSig]) (by simp [allocSig])
    exact ⟨Γ2, q2, ext_trans he1 he2, heap_congr (s := st2) ha.hH rfl rfl rfl rfl hh2⟩
  intro s _ hs vs hvs callee v st2 ⟨hR, hAl⟩ _ hsh2
  subst s
  rw [evs_cons (ev_lw hbl1) evs_nil] at hvs
  cases hvs
  obtain ⟨Γ2, q2, he2, hh2, hm2, -, hret⟩ := heap_call ha hh1' hR (by simp [Good])
    (by simp [Abortive]) (argsOK_any hpsa rfl) (fun x hx => absurd hx (argCells_any hpsa))
    (by simp [allocSig]) (by simp [allocSig])
  obtain ⟨Bf, rfl⟩ := val_of_shapeEq_one' hsh2
  obtain ⟨x, hx, hfb⟩ := hret _ rfl 0 (.freshArg 0 1 0) Bf rfl (by rw [flattenHOL]; rfl)
  have hxe : x = BitVec.ofNat 64 Bn := by
    simp only [argW, wordOf, List.getElem?_cons_zero, Option.some.injEq] at hx
    exact hx.symm
  subst hxe
  have hBnn : (BitVec.ofNat 64 Bn).toNat = Bn := by
    rw [BitVec.toNat_ofNat]; exact Nat.mod_eq_of_lt (by omega)
  rw [hBnn] at hfb
  have hfb1 : ∀ y : BitVec 64, Overlap Bf.toNat Bn y → Fresh q1 q2 y ∧ ¬ InObj Γ2 y.toNat :=
    fun y hy => hfb.2 y (by simpa using hy)
  have hfb' : FreshBuf Γ2 q1 q2 Bf Bn := ⟨hfb.1, hfb1⟩
  have hord1 := heap_ord hh1'
  have hord2 := heap_ord hh2
  have htop : Bf.toNat + Bn ≤ heapEnd := by
    obtain ⟨-, -, p', hp', -, -, hq⟩ := hAl (by simp [Good]) _ q1 rfl hh1'.2.1 hord1
    obtain ⟨Q, hQ, -, hlive, -⟩ := hq _ rfl
    simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hQ
    subst hQ
    rw [hBnn] at hlive
    have e : p' = q2 := Option.some.inj (hp'.symm.trans hh2.2.1)
    subst e
    exact le_trans hlive.2 hord2.2.1
  have hBn0 : 0 < Bn := by rw [hBndef]; unfold boundF; omega
  have hBw : Bf.toNat + Bn < 2 ^ 64 := by
    rcases freshBuf_bound hord1 hord2 hfb' with h | h
    · omega
    · exact h
  have hBe : Bf.toNat + Bn ≤ scratchEnd := freshBuf_end hord1 hord2 hfb' hBn0 hBw
  have hm1' : a.p0.Mono q1 := hm1
  have hhp : a.p0.hp ≤ Bf.toNat := by
    have := freshBuf_start hord1 hord2 hfb' hBn0
    have := hm1'.1
    omega
  have hfr : ∀ y : BitVec 64, Overlap Bf.toNat Bn y → ¬ a.p0.Allocated y.toNat :=
    fun y hy => fresh_not_alloc ha.hord0 hord2 (mono_trans hm1 hm2) (fresh_mono hm1 (hfb1 y hy).1)
  have hv : EncEnv a X o TX Bf Bn ALPf AUPf :=
    ⟨ha, hL0, rfl, rfl, rfl, ho, hob, hot, hTxW, rfl, hBe, hhp⟩
  set s2 := setVarHOLFinite (nm "buf") (.val (.word Bf)) { st2 with locals := s1.locals } with hs2
  have hb2 : BlkH a Bf Bn s2 := ⟨Γ2, q2, ext_trans he1 he2,
    heap_congr (s := st2) ha.hH rfl rfl rfl rfl hh2, fun y hy =>
      ⟨(hfb1 y hy).2, fresh_alloc hord1 (hfb1 y hy).1, hfr y hy⟩⟩
  refine hoareG_conseq (P := fun t => t = s2) (Q := HQbBound a) ?_ (fun _ _ h => h)
    (fun r t _ _ h => hqb_localsBound ha.hH _ h)
  have hbf2 : s2.locals.lookup (nm "buf") = some (.val (.word Bf)) := lk_set_self _ _ _
  -- `body = buf + 10; p = body; t = tx[0]; w = 0`
  refine hoareG_dec fun s _ hs v hv' _ => ?_
  subst s
  rw [ev_add2 (ev_lw hbf2) (ev_cw _ 10)] at hv'
  cases hv'
  refine hoareG_conseq (Q := HQbBound a) ?_ (fun _ _ h => h) (fun r t _ _ h => hqb_localsBound ha.hH _ h)
  refine hoareG_dec fun s _ hs v hv' _ => ?_
  subst s
  rw [ev_lw (lk_set_self _ _ _)] at hv'
  cases hv'
  refine hoareG_conseq (Q := HQbBound a) ?_ (fun _ _ h => h) (fun r t _ _ h => hqb_localsBound ha.hH _ h)
  set s4 := setVarHOLFinite (nm "p") (.val (.word (Bf + BitVec.ofNat 64 10)))
    (setVarHOLFinite (nm "body") (.val (.word (Bf + BitVec.ofNat 64 10))) s2) with hs4
  have htx4 : s4.locals.lookup (nm "tx") = some (.val (.word TX)) := by
    rw [hs4, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hs2, lk_set_ne _ _ (by decide)]
    show (s1.locals).lookup _ = _
    rw [hs1, lk_set_ne _ _ (by decide)]
    exact hpT
  have hb4 : BlkH a Bf Bn s4 := blkH_congr (s := s2) ha.hH rfl rfl rfl rfl hb2
  have hlk4 : ∀ y, y ≠ nm "p" → y ≠ nm "body" → y ≠ nm "buf" → y ≠ nm "bound" →
      s4.locals.lookup y = s0.locals.lookup y := by
    intro y h1 h2 h3 h4
    rw [hs4, lk_set_ne _ _ (Ne.symm h1), lk_set_ne _ _ (Ne.symm h2), hs2, lk_set_ne _ _ (Ne.symm h3)]
    show (s1.locals).lookup _ = _
    rw [hs1, lk_set_ne _ _ (Ne.symm h4)]
  have hb4' := hb4
  refine hoareG_dec fun s _ hs v hv' _ => ?_
  subst s
  obtain ⟨Γ4, q4, -, hh4, -⟩ := hb4
  have hT := hv.ev_tw hh4 htx4 (by decide) hv'
  subst hT
  refine hoareG_conseq (Q := HQbBound a) ?_ (fun _ _ h => h) (fun r t _ _ h => hqb_localsBound ha.hH _ h)
  refine hoareG_dec fun s _ hs v hv' _ => ?_
  subst s
  rw [ev_cw] at hv'
  cases hv'
  refine hoareG_conseq (Q := HQbBound a) ?_ (fun _ _ h => h) (fun r t _ _ h => hqb_localsBound ha.hH _ h)
  refine hoareG_conseq (enc_mid (M := M) (CI := CI) (T := fld a.s0.memory TX 0) hv hE hX hA hqv_of_abnQ
    (enc_tail hv hX hA (by
      rw [hBndef]; unfold boundF encU encDN encAL encAU encBH
      rw [show a.s0 = s0 from rfl]
      omega))) (fun t _ ht => ?_) (fun r t _ _ h => ⟨h.1, fun v' hv' => ⟨Bf, Bn, hfb'.1, hhp, htop, by rw [hBndef]; unfold boundF; omega, h.2 v' hv'⟩⟩)
  subst ht
  refine ⟨⟨?_, ?_, ?_, ?_, ?_⟩, ⟨0, le_rfl, ?_⟩, ⟨_, lk_set_self _ _ _⟩,
    blkH_congr (s := s4) ha.hH rfl rfl rfl rfl hb4'⟩
  · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact htx4
  · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide),
      hlk4 _ (by decide) (by decide) (by decide) (by decide)]; exact hpM
  · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide),
      hlk4 _ (by decide) (by decide) (by decide) (by decide)]; exact hpC
  · rw [lk_set_ne _ _ (by decide)]; exact lk_set_self _ _ _
  · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hs4, lk_set_ne _ _ (by decide)]
    exact lk_set_self _ _ _
  · rw [lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide), hs4]
    exact lk_set_self _ _ _
/-- The post of an encoder with a fresh result (`Ptx.EncOut`). -/
def EncOutTBound (Γ : Gam) (p : Ptrs) (s t : State σ) (v : ValueHOL 64) : Prop :=
  ∃ (Γ' : Gam) (p' : Ptrs) (rp rl : BitVec 64), G guestC (guestHooksR (σ := σ)) Γ' t ∧ ptrsOf t = some p' ∧ Ext Γ Γ' ∧
    NewFresh Γ Γ' p p' ∧ p.Mono p' ∧ (∀ g ∈ guestC.PG, t.globals.lookup g = s.globals.lookup g) ∧
    flattenHOL v = [.word rp, .word rl] ∧ 1 ≤ rl.toNat ∧
    ∃ buf n : Nat, 656 ≤ n ∧ buf % 8 = 0 ∧ n % 8 = 0 ∧ p.hp ≤ buf ∧ buf ≤ rp.toNat ∧ rp.toNat + rl.toNat ≤ buf + n ∧
      buf + n ≤ p'.hp ∧ (∀ a : Nat, buf ≤ a → a < buf + n → ¬ InObj Γ' a) ∧
      ModifiesOnly (fun x => WCell guestC Γ x ∨ (buf ≤ x.toNat ∧ x.toNat < buf + n) ∨ ¬ p.Allocated x.toNat)
        s.memory t.memory

/-- **`tx_encode_generic`'s result.** -/
theorem funSpec_te_outBound : FunSpec σ guestCtx (nm "tx_encode_generic") (fun vs s r t => ∀ v, r = .returned v →
    ∀ (Γ : Gam) (p : Ptrs) (TX M CI : BitVec 64), G guestC (guestHooksR (σ := σ)) Γ s → ptrsOf s = some p →
      vs = [.val (.word TX), .val (.word M), .val (.word CI)] → (∃ o ∈ Γ, o.base = TX ∧ o.ty = tTX) → EncOutTBound Γ p s t v) := by
  have hF := foldOK_guestR (σ := σ)
  intro vs body callee rs hl s hs hloc r hr v hv Γ p TX M CI hG hp hvs ⟨o, ho, hob, hot⟩
  subst hv
  subst hvs
  have hargs : ArgsOK guestC Γ p teSig.params [.val (.word TX), .val (.word M), .val (.word CI)] := by
    refine ⟨rfl, fun i pt v hpt hv => ?_⟩
    rcases i with _ | _ | _ | i <;> simp [teSig] at hpt hv
    · subst hpt; subst hv; exact ⟨TX, rfl, o, ho, hob, hot⟩
    · subst hpt; trivial
    · subst hpt; trivial
  obtain ⟨ha, hh⟩ := act_entry hF.hH hF.hC hF.hal hF.hAC hF.hNS (capsOK_nil guestC teSig) hG hp hargs (fun c hc => by cases hc)
  have H := te_hoareBound hF encHyps_guestR hl hloc ha hh s hs rfl (by rw [hr]; simp [Good])
  rw [hr] at H
  obtain ⟨Bf, Bn, b1, b2, b3, h655, ⟨rp, rl, rfl, c1, c2, c3⟩, Γ', q', he, hh', hblk⟩ := H.2 _ rfl
  have hord' := heap_ord hh'
  have hLy : Layout guestC q' Γ' := by
    obtain ⟨p1, hp1, -, hL, -⟩ := hh'.1
    have e : q' = p1 := Option.some.inj (hh'.2.1.symm.trans hp1)
    subst e
    exact hL
  have he63 : heapEnd < 2 ^ 63 := by decide
  have hn0 : 0 < Bn := by omega
  have hcellN : ∀ c : Nat, c < 2 ^ 64 → (BitVec.ofNat 64 c).toNat = c := fun c hc => by
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt hc]
  have hovl : ∀ c : Nat, c % 8 = 0 → Bf.toNat < c + 8 → c < Bf.toNat + Bn → Overlap Bf.toNat Bn (BitVec.ofNat 64 c) := by
    intro c h8 h1 h2
    have e := hcellN c (by omega)
    exact ⟨by rw [e]; exact h8, by rw [e]; exact h1, by rw [e]; exact h2⟩
  have hlast : Bf.toNat + ((Bn + 7) / 8 * 8) ≤ q'.hp := by
    have hc := hovl ((Bf.toNat + Bn - 1) / 8 * 8) (by omega) (by omega) (by omega)
    obtain ⟨-, hal, -⟩ := hblk _ hc
    rw [hcellN _ (by omega)] at hal
    obtain ⟨-, o2, o3, o4, -, o6, -⟩ := hord'
    unfold Ptrs.Allocated at hal
    omega
  refine ⟨Γ', q', rp, rl, hh'.1, hh'.2.1, he, hh'.2.2.2.2.1, hh'.2.2.1, fun g hg => hh'.2.2.2.2.2.2.1 g hg (by simp [actOf, teSig]),
    by simp [flattenHOL], c3, Bf.toNat, (Bn + 7) / 8 * 8, by omega, b1, by omega, b2, c1, by omega, hlast, fun x x1 x2 hin => ?_, fun x hx => ?_⟩
  · have hc := hovl (x / 8 * 8) (by omega) (by omega) (by omega)
    obtain ⟨hni, -⟩ := hblk _ hc
    rw [hcellN _ (by have := hord'.2.1; omega)] at hni
    exact hni (inObj_cellR hLy hin)
  · refine hh'.2.2.2.2.2.1 x fun hf => hx ?_
    rcases hf with h | h | h | ⟨-, c, hc, -⟩
    · exact Or.inl h
    · obtain ⟨i, w, -, h⟩ := h
      rcases h with ⟨n, hn, -⟩ | ⟨j, c, d, y, hj, -⟩
      · rcases i with _ | _ | _ | i <;> simp [actOf, teSig] at hn
      · rcases i with _ | _ | _ | i <;> simp [actOf, teSig] at hj
    · exact Or.inr (Or.inr h)
    · cases hc

/-- **`encode_transaction`'s result** (`Ptx.HypEncTx`). -/
theorem funSpec_encode_transaction_outBound : FunSpec σ guestCtx (nm "encode_transaction") (fun vs s r t => ∀ v, r = .returned v →
    ∀ (Γ : Gam) (p : Ptrs) (tx : BitVec 64), G guestC (guestHooksR (σ := σ)) Γ s → ptrsOf s = some p →
      vs = [.val (.word tx)] → (∃ o ∈ Γ, o.base = tx ∧ o.ty = tTX) → EncOutTBound Γ p s t v) := by
  have hF := foldOK_guestR (σ := σ)
  have hX := hF.hX
  intro vs body callee rs hl s hs hloc r hr v hv Γ p tx hG hp hvs hobj
  subst hv
  subst hvs
  have hl' := hl
  rw [hX] at hl'
  obtain ⟨rfl, -, A, hA1, -, hla⟩ := lookupCode_one code_encode_transaction hl'
  have hA2 : A = .val (.word tx) := by
    simp only [List.cons.injEq, and_true] at hA1
    exact hA1.symm
  subst hA2
  have hlt : s.locals.lookup (nm "tx") = some (.val (.word tx)) := by rw [hloc]; exact hla
  have H : HoareG σ guestCtx (fun t => t = s) (.call none (nm "tx_encode_generic") [lv (nm "tx"), cw 0, cw 0])
      (fun r t => ∀ v, r = some (.returned v) → EncOutTBound Γ p s t v) := by
    refine hoareG_tailCall funSpec_te_outBound ?_ ?_
    · rintro s0 _ rfl vs hvs callee0 v0 st hR _ v' hv'
      cases hv'
      rw [evs_cons (ev_lw hlt) (evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0) evs_nil))] at hvs
      cases hvs
      have hH := guestHooksR_lawful (σ := σ)
      obtain ⟨Γ', p', rp, rl, e1, e2, e3, e4, e5, e6, e7, e8, buf, n, h656, f1, f2, f3, f4, f5, f6, f7, f8⟩ :=
        hR v0 rfl Γ p tx _ _ (G_congr (s := s0) hH rfl rfl rfl rfl hG) hp rfl hobj
      exact ⟨Γ', p', rp, rl, G_congr (s := st) hH rfl rfl rfl rfl e1, e2, e3, e4, e5, e6, e7, e8, buf, n, h656, f1, f2, f3, f4, f5, f6, f7, f8⟩
    · intro s0 _ _ vs _ callee0 r0 st _ _ habn v' hv'
      exact absurd (Option.some.inj hv') (abn_ne_retV habn v')
  have H1 := H s hs rfl (by rw [hr]; simp [Good])
  rw [hr] at H1
  exact H1 _ rfl

end InitECandidate.Solver.MemSafe.Rec

namespace InitECandidate.Solver.MemSafe.Ptx
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Hooks InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Entry

variable {σ : Type}

theorem ptRun_encoutBound {D : BitVec 64 → Option (BitVec 64)} {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {Γ : Gam}
    {u t : State σ} {p : Ptrs} {v : ValueHOL 64} (h : PtRun D Γ0 s0 p0 Γ u p) (hE : Rec.EncOutTBound Γ p u t v)
    (hgl : ∀ g, ptW.contains g = false → t.globals.lookup g = u.globals.lookup g) :
    ∃ Γ' p', PtRun D Γ0 s0 p0 Γ' t p' ∧ StepD Γ p u Γ' p' t ∧ ∃ (rp rl : BitVec 64) (buf n : Nat),
      656 ≤ n ∧ flattenHOL v = [.word rp, .word rl] ∧ 1 ≤ rl.toNat ∧ buf % 8 = 0 ∧ n % 8 = 0 ∧ p.hp ≤ buf ∧
      buf ≤ rp.toNat ∧ rp.toNat + rl.toNat ≤ buf + n ∧ buf + n ≤ p'.hp ∧
      (∀ a : Nat, buf ≤ a → a < buf + n → ¬ InObj Γ' a) := by
  obtain ⟨Γ', p', rp, rl, hG', hp', hext, hnf, hmono, hPG, hfl, hrl, buf, n, h656, hb8, hn8, hbuf1, hbuf2, hbuf3, hbuf4, hdis, hmod⟩ := hE
  have hordp := ptRun_ord h
  have hGu := ptRun_G h
  have hL : Layout guestC p Γ := by
    obtain ⟨q, hq, -, hL, -⟩ := hGu
    obtain rfl : q = p := Option.some.inj (hq.symm.trans (ptRun_ptrs h))
    exact hL
  have hord' := ordered_of_G hG' hp'
  have hkeep : ∀ a, ProtCell guestC Γ a → t.memory a = u.memory a := by
    intro a ha
    apply hmod
    rintro (hw | ⟨h1, h2⟩ | hna)
    · exact protCell_not_wcell hordp hL ha hw
    · have hin := inObj_of_protCell hordp hL ha
      rcases inObj_hp_or hL hordp hin with hlt | hge
      · omega
      · have := hord'.2.1
        omega
    · exact hna (Helpers.allocated_of_inObj hL (inObj_of_protCell hordp hL ha))
  obtain ⟨h1, h2, h3, h4, h5, h6, h7, h8, h9, h10, h11, h12, h13⟩ := h
  refine ⟨Γ', p', ⟨h1, hp', mono_trans h3 hmono, ext_trans h4 hext, newFresh_trans h3 hmono h5 hnf, hG',
    fun g hg hn => (hPG g hg).trans (h7 g hg hn), ?_, ?_, ?_, ?_, h12, fun g hg => (hgl g hg).trans (h13 g hg)⟩,
    ⟨h2, hp', hmono, hext, hnf, h6, hG'⟩, rp, rl, buf, n, h656, hfl, hrl, hb8, hn8, hbuf1, hbuf2, hbuf3, hbuf4, hdis⟩
  · intro a ha
    have hpc : ProtCell guestC Γ a := by
      obtain ⟨o, ho, k, hk, hp, e⟩ := protCell_ext (C := guestC) (ext_nst h4) ha
      exact ⟨o, (mem_nst.mp ho).1, k, hk, hp, e⟩
    have := hkeep a hpc
    exact ⟨fun hd => by rw [this]; exact (h8 a ha).1 hd, fun w hw => by unfold rd; rw [this]; exact (h8 a ha).2 w hw⟩
  · exact jrNZ_of_lookup (fun g hg => hPG g (by simp [Frames.jrGs] at hg; rcases hg with rfl | rfl <;> decide)) h9
  · obtain ⟨e, he, hs⟩ := h10
    exact ⟨e, by unfold gword at he ⊢; rw [hPG _ (by decide)]; exact he, hs⟩
  · obtain ⟨e, he, hs⟩ := h11
    exact ⟨e, by unfold gword at he ⊢; rw [hPG _ (by decide)]; exact he, hs⟩

theorem adopt_encBound {D : BitVec 64 → Option (BitVec 64)} {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {Γ : Gam}
    {u t : State σ} {p : Ptrs} {v : ValueHOL 64} (h : PtRun D Γ0 s0 p0 Γ u p) (hE : Rec.EncOutTBound Γ p u t v)
    (hgl : ∀ g, ptW.contains g = false → t.globals.lookup g = u.globals.lookup g) :
    ∃ (Γ'' : Gam) (p' : Ptrs) (rp rl : BitVec 64) (buf n : Nat), 656 ≤ n ∧ flattenHOL v = [.word rp, .word rl] ∧
      PtRun D Γ0 s0 p0 Γ'' t p' ∧ StepD Γ p u Γ'' p' t ∧ 1 ≤ rl.toNat ∧ buf ≤ rp.toNat ∧
      rp.toNat + rl.toNat ≤ buf + n ∧ ∃ o ∈ Γ'', o.base = BitVec.ofNat 64 buf ∧ o.ty = tVAL ∧ o.size = n ∧
        buf % 8 = 0 ∧ n % 8 = 0 ∧ p.hp ≤ buf ∧ buf + n ≤ p'.hp := by
  obtain ⟨Γ', p', hrun, hstep, rp, rl, buf, n, h656, hfl, hrl, hb8, hn8, hbuf1, hbuf2, hbuf3, hbuf4, hdis⟩ := ptRun_encoutBound h hE hgl
  have hordp := ptRun_ord h
  have hord' := ordered_of_G hstep.hG' hstep.hp'
  have hn0 : 0 < n := by omega
  have hbnd : buf + n < 2 ^ 64 := by
    have := hord'.2.1; unfold heapEnd at *; omega
  have hbase : (BitVec.ofNat 64 buf).toNat = buf := by
    rw [BitVec.toNat_ofNat]; exact Nat.mod_eq_of_lt (by omega)
  let x : Obj := ⟨BitVec.ofNat 64 buf, tVAL, n⟩
  have hL' : Layout guestC p' Γ' := by
    obtain ⟨q, hq, -, hL, -⟩ := hstep.hG'
    obtain rfl : q = p' := Option.some.inj (hq.symm.trans hstep.hp')
    exact hL
  have hlive : heapBase ≤ buf := by
    have := hordp.1; omega
  have hGx : G guestC (HR σ) (Γ' ++ [x]) t := by
    refine g_adopt_plain hstep.hG' hstep.hp' (x := x) plain_tVAL tags_tVAL
      (by simpa [Obj.lo, x, hbase] using hb8) (by simpa [x] using hn8)
      (by show (Types.guestC.ty tVAL).minSz ≤ n; show 8 ≤ n; omega) (by simpa [x] using hn0)
      (by show (Types.guestC.ty tVAL).region.Live p' (BitVec.ofNat 64 buf).toNat n
          show heapBase ≤ (BitVec.ofNat 64 buf).toNat ∧ (BitVec.ofNat 64 buf).toNat + n ≤ p'.hp
          rw [hbase]; exact ⟨hlive, hbuf4⟩)
      (fun a ha => by
        have h1 : buf ≤ a.toNat := by have := ha.1; simpa [Obj.lo, x, hbase] using this
        have h2 : a.toNat < buf + n := by have := ha.2; simpa [Obj.hi, x, hbase] using this
        exact hdis a.toNat h1 h2)
      (fun k hk => by rw [tval_slot]; trivial)
  have hfr : ∀ a : BitVec 64, x.lo ≤ a.toNat → a.toNat < x.hi → Fresh p0 p' a := by
    intro a h1 h2
    have h1' : buf ≤ a.toNat := by simpa [Obj.lo, x, hbase] using h1
    have h2' : a.toNat < buf + n := by simpa [Obj.hi, x, hbase] using h2
    have hp0 : p0.hp ≤ p.hp := h.2.2.1.1
    exact Or.inl ⟨by omega, by omega⟩
  have hfrp : ∀ a : BitVec 64, x.lo ≤ a.toNat → a.toNat < x.hi → Fresh p p' a := by
    intro a h1 h2
    have h1' : buf ≤ a.toNat := by simpa [Obj.lo, x, hbase] using h1
    have h2' : a.toNat < buf + n := by simpa [Obj.hi, x, hbase] using h2
    exact Or.inl ⟨by omega, by omega⟩
  refine ⟨Γ' ++ [x], p', rp, rl, buf, n, h656, hfl, ptRun_adopt hrun hGx hfr, ?_, hrl, hbuf2, hbuf3,
    x, List.mem_append_right _ (List.mem_singleton.mpr rfl), rfl, rfl, rfl, hb8, hn8, hbuf1, hbuf4⟩
  refine ⟨hstep.hp, hstep.hp', hstep.mono, ext_trans hstep.ext (ext_append Γ' x), ?_, hstep.hG, hGx⟩
  intro o ho a ha1 ha2
  rcases List.mem_append.mp ho with ho | ho
  · exact hstep.nf o ho a ha1 ha2
  · simp only [List.mem_singleton] at ho
    subst ho
    exact Or.inr (hfrp a ha1 ha2)

theorem hdecEncBound {E : PtE σ} {En : Env} {S : FS} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    (hQT : ResIns (nm "enc") QT)
    (hfin : ptAllNames.contains (nm "encode_transaction") = true)
    (htx : En (nm "tx") = some (.val (.word E.tx))) (hobj : S (Fct.obj E.tx tTX 0))
    (hGl : ∀ g ty, S (Fct.gobj g ty) → cW.contains g = false) {k : ProgHOL 64}
    (hk : ∀ (rp rl : BitVec 64) (buf n : Nat), 1 ≤ rl.toNat → buf % 8 = 0 → n % 8 = 0 → buf ≤ rp.toNat →
      rp.toNat + rl.toNat ≤ buf + n → buf + n < 2 ^ 64 → E.p0.hp + 656 ≤ buf + n →
      Hoare σ guestCtx (PA E (En.set (nm "enc") (wv [rp, rl]))
        (addF S [Fct.obj (BitVec.ofNat 64 buf) tVAL n])) k QT) :
    Hoare σ guestCtx (PA E En S)
      (.decCall (nm "enc") (.comb [.one, .one]) (nm "encode_transaction") [lv (nm "tx")] k) QT := by
  refine hdecCallK hQT (Rec.funSpec_encode_transaction_outBound.and (funSpec_pt_gw_all guestCtx_code hfin)) ?_
  intro s hs hpa vs hvs callee v st ⟨hR, hgl⟩ hst hsh
  obtain ⟨⟨D, Γ, p, hr, hD, hL⟩, hlk⟩ := hpa
  have h1 : ev s (lv (nm "tx")) = some (.val (.word E.tx)) := hlk _ _ htx
  have hvs' : vs = [.val (.word E.tx)] := by
    have h2 : evs s [lv (nm "tx")] = some [.val (.word E.tx)] := by
      simp only [evs, ev, evalListHOLExact] at h1 ⊢
      rw [h1]
    rw [h2] at hvs; exact (Option.some.inj hvs).symm
  have hre : PtRun D E.Γ0 E.s0 E.p0 Γ (callEntryStateHOLFinite s callee) p := ptRun_loc hr callee (s.clock - 1)
  have hLe : HoldsAll E.p0 Γ p (callEntryStateHOLFinite s callee) S := holdsAll_loc hL callee (s.clock - 1)
  have hGe := ptRun_G hre
  obtain ⟨o0, ho0, hb0, ht0, -⟩ := hLe _ hobj
  have hE' := hR v rfl Γ p E.tx hGe (ptRun_ptrs hre) hvs' ⟨o0, ho0, hb0, ht0⟩
  have hE0 : EncOut Γ p (callEntryStateHOLFinite s callee) st v := by
    obtain ⟨g, q, rp, rl, u1, u2, u3, u4, u5, u6, u7, u8, b, n, _, h⟩ := hE'
    exact ⟨g, q, rp, rl, u1, u2, u3, u4, u5, u6, u7, u8, b, n, h⟩
  have hgl' : ∀ g, ptW.contains g = false → st.globals.lookup g = (callEntryStateHOLFinite s callee).globals.lookup g :=
    fun g hg => hgl g (cW_of_ptW hg)
  obtain ⟨Γ'', p', rp, rl, buf, n, h656, hfl, hrun, hstep, hrl, hb2, hb3, o, ho, hob, hot, hos, hb8, hn8, hb1, hb4⟩ :=
    adopt_encBound hre hE' hgl'
  have hord' := ordered_of_G hstep.hG' hstep.hp'
  have hbnd : buf + n < 2 ^ 64 := by
    have := hord'.2.1; unfold heapEnd at *; omega
  obtain ⟨ws, hlen, rfl⟩ := eq_wv_of_shapeEq' (k := 2) hsh
  obtain ⟨a, b, rfl⟩ : ∃ a b, ws = [a, b] := by
    match ws, hlen with
    | [a, b], _ => exact ⟨a, b, rfl⟩
  rw [Spec.Fq12.flatten_wv] at hfl
  simp only [List.map_cons, List.map_nil, List.cons.injEq, HolWordLab.word.injEq, and_true] at hfl
  obtain ⟨rfl, rfl⟩ := hfl
  obtain ⟨q, hq, -, hLay, -⟩ := hGe
  obtain rfl : q = p := Option.some.inj (hq.symm.trans (ptRun_ptrs hre))
  have hgl2 : ∀ g ty, S (Fct.gobj g ty) → gword st g = gword (callEntryStateHOLFinite s callee) g := by
    intro g ty hg
    have := hgl g (hGl g ty hg)
    unfold gword
    rw [this]
  have hL' : HoldsAll E.p0 Γ'' p' st S :=
    holds_step hstep (ptRun_ord0 hr) (fun f hf a ha => encout_mem_keep (ptRun_ord hre) (ptRun_ord0 hr) hLay hE0 (hLe f hf) ha)
      hgl2 hLe
  have hL'' := holdsAll_loc hL' s.locals st.clock
  refine hoare_pre (hk a b buf n hrl hb8 hn8 hb2 hb3 hbnd (by have := (ptRun_mono hr).1; omega)) ?_
  intro t _ ht
  subst ht
  refine ⟨⟨D, Γ'', p', ptRun_set (ptRun_loc hrun s.locals st.clock) (nm "enc") _, hD, ?_⟩,
    lke_set (lke_restore hlk) _ _⟩
  intro f hf
  rcases hf with hf | hf
  · have := hL'' f hf
    cases f <;> exact this
  · rw [List.mem_singleton] at hf
    subst hf
    exact ⟨o, ho, by rw [hob], hot, by omega⟩

theorem pt_c1Bound {E : PtE σ} {En : Env} {S : FS} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    (hP : PtPre E) (hQT : LocIns QT) (C : Cx0 E En S)
    (hk : ∀ (rp rl : BitVec 64) (buf n : Nat) (En' : Env) (S' : FS), E.p0.hp + 656 ≤ buf + n → Cx1 E En' S' rp rl buf n
      [E.txs + E.idx * BitVec.ofNat 64 16, E.txs + E.idx * BitVec.ofNat 64 16 + BitVec.ofNat 64 8] →
      Hoare σ guestCtx (PA E En' S') ptS7 QT) :
    Hoare σ guestCtx (PA E En S) ptS0 QT := by
  unfold ptS0
  refine hseqN (hn_assignG (w' := E.idx + BitVec.ofNat 64 1) (g := nm "bal_index") (by decide) (by decide)
    (by decide) (by decide) (by decide) (by decide) C.nobal ?_) ?_
  · intro s hpa
    exact evI_add (evI_lv (hpa.2 _ _ C.idx)) (evI_cw s 1)
  unfold ptS1
  refine hdecEncBound (locIns_resIns hQT _) enc_fin C.tx C.obj (fun g ty h => (C.gl g ty h).1) ?_
  intro rp rl buf n h1 h2 h3 h4 h5 h6 h656
  have hne1 : nm "index" ≠ nm "enc" := by decide
  have hne2 : nm "tx" ≠ nm "enc" := by decide
  have hidx : (En.set (nm "enc") (wv [rp, rl])) (nm "index") = some (.val (.word E.idx)) := by
    rw [env_set_ne _ _ hne1]; exact C.idx
  have henc : (En.set (nm "enc") (wv [rp, rl])) (nm "enc") = some (wv [rp, rl]) := env_set_self _ _ _
  unfold ptS2
  refine hseqN (hn_st_txs0 hP hidx henc ?_) ?_
  · intro a v h
    rcases h with h | h
    · exact absurd h (C.nocv a v)
    · simp at h
  unfold ptS3
  refine hseqN (hn_st_txs1 hP hidx henc ?_) ?_
  · intro a v h
    rcases h with (h | h) | h
    · exact absurd h (C.nocv a v)
    · simp at h
    · have := (Fct.cellv.inj h).1
      rw [this]; exact c1_ne_c2 _
  unfold ptS5
  refine hseqN hn_skip ?_
  refine hk rp rl buf n _ _ h656 ⟨?_, hidx, henc, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_, ?_⟩
  · rw [env_set_ne _ _ hne2]; exact C.tx
  · exact Or.inl (Or.inl (Or.inl C.obj))
  · exact Or.inl (Or.inl (Or.inr (by simp)))
  · refine gl_one (gl_one (gl_addF C.gl ?_) ?_) ?_
    · intro X hX g ty; simp at hX; subst hX; simp
    · intro g ty; simp
    · intro g ty; simp
  · intro ty h
    rcases h with (h | h) | h
    · rcases h with h | h
      · exact C.nobal ty h
      · simp at h
    · cases h
    · cases h
  · exact Or.inl (Or.inr rfl)
  · exact Or.inr rfl
  · intro a v h
    rcases h with (h | h) | h
    · rcases h with h | h
      · exact absurd h (C.nocv a v)
      · simp at h
    · simp [(Fct.cellv.inj h).1]
    · simp [(Fct.cellv.inj h).1]
  · intro f hf ⟨y, hy⟩
    rcases hf with (hf | hf) | hf
    · rcases hf with hf | hf
      · exact C.nord f hf ⟨y, hy⟩
      · rcases List.mem_cons.mp hf with rfl | hf
        · simp [Fct.reads] at hy
        · exact absurd hf (by simp)
    · exact ⟨_, _, hf⟩
    · exact ⟨_, _, hf⟩
  · exact ⟨h1, h4, h5, h2, h3, h6⟩
  · intro y hy
    rw [env_set_ne _ _ (trk_ne (by simp [TRK]) hy)]; exact C.un y hy

theorem chain1Bound {E : PtE σ} {En : Env} {S : FS} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    (hP : PtPre E) (hQT : LocIns QT) (C : Cx0 E En S)
    (hk : ∀ (En' : Env) (S' : FS) (rp rl : BitVec 64) (buf n : Nat) (CV : List (BitVec 64)) (w a b c : BitVec 64)
      (pr : List (BitVec 64)) (mg rs : BitVec 64), E.p0.hp + 656 ≤ w.toNat → Cx3 E En' S' rp rl buf n CV w a b c pr mg rs →
      Hoare σ guestCtx (PA E En' S') ptS38 QT) :
    Hoare σ guestCtx (PA E En S) ptS0 QT :=
  pt_c1Bound hP hQT C fun rp rl buf n _ _ h656 C1 =>
  pt_c2aRise hQT C1 h656 fun w _ _ hw C2 =>
  pt_c3 hQT C2 fun En3 S3 a b c pr mg rs C3 => hk En3 S3 rp rl buf n _ w a b c pr mg rs hw C3

theorem pt_c4aBound {E : PtE σ} {En : Env} {S : FS} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    {rp rl : BitVec 64} {buf n : Nat} {CV : List (BitVec 64)} {w : BitVec 64}
    {ex : List (MlS × ValueHOL 64)} {fs : List Fct} (hQT : LocIns QT) (C : CyB E En S rp rl buf n CV w ex fs [])
    (hfr : nm "te" ∉ ex.map Prod.fst) (hsd : E.p0.hp + 656 ≤ w.toNat)
    (hk : ∀ (En' : Env) (S' : FS) (wt : BitVec 64), E.p0.hp + 680 ≤ wt.toNat →
      CyB E En' S' rp rl buf n CV w ((nm "te", .val (.word wt)) :: ex)
        (Fct.memw (wt + BitVec.ofNat 64 152) 0 :: Fct.memw (wt + BitVec.ofNat 64 144) 0 ::
          Fct.prop (BlkP wt 200) :: Fct.fbuf wt 200 :: fs)
        [Fct.memw (wt + BitVec.ofNat 64 144) 0, Fct.memw (wt + BitVec.ofNat 64 152) 0] →
      Hoare σ guestCtx (PA E En' S') ptS39 QT) :
    Hoare σ guestCtx (PA E En S) ptS38 QT := by
  obtain ⟨C0, hex, hfx, hrd0⟩ := C
  unfold ptS38
  refine hdecNewPRise (low := E.p0.hp + 680) (locIns_resIns hQT _) tn_spec tn_fin (by norm_num) (by norm_num) (by norm_num) [144, 152]
    (by intro o ho; simp at ho; rcases ho with rfl | rfl <;> norm_num)
    (fun g ty h => (C0.gl g ty h).1) [] (by simp) ?_ ?_
  · intro u D Γ p hr hL
    have hi := floor_obj (E := E) C0.osd (by decide) hr hL
    omega
  intro wt hwt
  have C1 := cy_setF C0 (x := nm "te") (by decide) (by decide) (.val (.word wt))
    [Fct.fbuf wt 200, Fct.prop (BlkP wt 200), Fct.memw (wt + BitVec.ofNat 64 144) 0,
      Fct.memw (wt + BitVec.ofNat 64 152) 0]
    (by intro X hX; simp at hX; rcases hX with rfl | rfl | rfl | rfl <;> simp)
  have hex1 := ex_cons hex (x := nm "te") hfr (.val (.word wt))
  have hfx1 : FXs (addF S [Fct.fbuf wt 200, Fct.prop (BlkP wt 200), Fct.memw (wt + BitVec.ofNat 64 144) 0,
      Fct.memw (wt + BitVec.ofNat 64 152) 0])
      (Fct.memw (wt + BitVec.ofNat 64 152) 0 :: Fct.memw (wt + BitVec.ofNat 64 144) 0 ::
        Fct.prop (BlkP wt 200) :: Fct.fbuf wt 200 :: fs) := by
    intro f hf
    rcases List.mem_cons.mp hf with rfl | hf
    · exact Or.inr (by simp)
    rcases List.mem_cons.mp hf with rfl | hf
    · exact Or.inr (by simp)
    rcases List.mem_cons.mp hf with rfl | hf
    · exact Or.inr (by simp)
    rcases List.mem_cons.mp hf with rfl | hf
    · exact Or.inr (by simp)
    · exact Or.inl (hfx f hf)
  exact hk _ _ wt hwt ⟨C1, hex1, hfx1, rdin_addF2 hrd0 _ (fun f hf => absurd hf (by simp)) (by
    intro X hX; simp at hX
    rcases hX with rfl | rfl | rfl | rfl
    · exact Or.inl (by simp [Fct.reads])
    · exact Or.inl (by simp [Fct.reads])
    · exact Or.inr (by simp)
    · exact Or.inr (by simp))⟩

theorem chain2GBound {E : PtE σ} {En : Env} {S : FS}
    {rp rl : BitVec 64} {buf n : Nat} {CV : List (BitVec 64)} {w a b c : BitVec 64} {pr : List (BitVec 64)}
    {mg rs : BitVec 64} {M : Nat} (hP : PtPreX E) (hOH : OwnerHeap E.Γ0)
    (hcoinR : heapBase ≤ (rd E.s0.memory (E.be + BitVec.ofNat 64 32)).toNat ∧
      (rd E.s0.memory (E.be + BitVec.ofNat 64 32)).toNat + 20 ≤ heapEnd)
    (hM : 2 ^ 24 + 2 ≤ M) (hpm : HypPmM σ M) (hpcm : HypPcm σ M) (hgs : Bal.HGS σ)
    (hsd : E.p0.hp + 656 ≤ w.toNat) (hpl : pr.length = 4) (C : Cx3 E En S rp rl buf n CV w a b c pr mg rs) :
    Hoare σ guestCtx (PA E En S) ptS38
      (fun r t => r = some (.returned (.val (.word 0))) ∧ PtEnd E t ∧
        ∃ p', ptrsOf t = some p' ∧ E.p0.hp + 7872 ≤ p'.hp) := by
  have hQT := locIns_ptEndG E (E.p0.hp + 7872)
  refine pt_c4aBound hQT (cyb_of_cx3 C) (by fresh) hsd fun En1 S1 wt hwt C1 => ?_
  refine pt_c4b (wt := wt) (mg := mg) (rs := rs) (pr := pr) hQT C1 (by simp) (by simp) (by simp) (by simp) hpl
    (by simp) (by simp) (by fresh) fun C2 => ?_
  refine pt_c5a hP.toPtPre hQT C2 (by fresh) fun nv hnv C3 => ?_
  refine pt_c5b hP hQT C3 hnv (by simp) (by simp) (by fresh) (by fresh) (by fresh) fun En2 S2 wa C4 => ?_
  refine pt_c6a (nbl := ((nv + BitVec.ofNat 64 1) * BitVec.ofNat 64 8).toNat) (wt := wt) (wa := wa) hP hnv
    (nal_n (nalOK_lt hP.toPtPre hnv)) (by simp) C4 (by fresh) (by fresh) fun En3 S3 nkv hnkv C5 => ?_
  have hnbl := nal_n (nalOK_lt hP.toPtPre hnv)
  -- The address array includes the coinbase, even for an empty access list.
  have haddr : HeapFloor E S3 (E.p0.hp + 888) := by
    intro s D Γ p hr hL
    have facts := C5.2.2.1
    have hord : wt.toNat + 200 ≤ wa.toNat := hL _ (facts (Fct.prop (wt.toNat + 200 ≤ wa.toNat)) (by simp))
    have hfb := facts (Fct.fbuf wa ((nv + BitVec.ofNat 64 1) * BitVec.ofNat 64 8).toNat) (by simp)
    have hblk := facts (Fct.prop (BlkP wa ((nv + BitVec.ofNat 64 1) * BitVec.ofNat 64 8).toNat)) (by simp)
    have hi := fbuf_end_le hL (ptRun_ord0 hr) (ptRun_ord hr) hfb hblk (by omega) (by omega)
    omega
  refine pt_c6bRise hQT (nk_bound hP.toPtPre hnv hnkv) C5 (by simp) (by fresh) (by fresh) (by fresh) haddr
    fun En4 S4 ak hakLow C6 => ?_
  refine pt_c7 hP hnv hnkv C6 (by simp) (by simp) (by simp) (by fresh) (by fresh) fun C7 => ?_
  have K7 : TeK E (LE2 En4 nv nkv) S4 rp rl buf n CV w wt wa ak nv nkv 0 0
      ((nv + BitVec.ofNat 64 1) * BitVec.ofNat 64 8).toNat :=
    tek_of_cyb C7 (by simp) (by simp) (by simp) (by simp) (by simp) ⟨a, b, c, by simp⟩ ⟨pr, by simp, hpl⟩
      ⟨mg, by simp, by simp⟩ ⟨rs, by simp⟩ hnv hnbl hnkv (by simp) (by simp) (by simp) (by simp) (by simp) (by simp)
      (by simp) (by simp) (by simp) (by simp) (by simp) (by simp) (by simp [TeRd2, TeRd])
  refine pt_c8a hQT K7 ?_
  refine pt_c8b hP hQT K7 K7.hm144 K7.hm152 fun v1 v2 hc K8 => ?_
  have hkeys : HeapFloor E (Sx S4 wt v1 v2) (E.p0.hp + 896) := by
    intro s D Γ p hr hL
    have hi := floor_obj (E := E) K8.hobj (by decide) hr hL
    have hmin := akN_ge nkv.toNat
    omega
  refine pt_c8cRise hQT K8 hkeys fun En9 S9 th hthLow K9 hth hobjth => ?_
  refine hoare_pre (P := PA E En9 (SAd S9 wt wa _ (nv.toNat + 1))) ?_ (fun t _ ht => pa_adopt_te hP.toPtPre K9 hc ht)
  have hhash : HeapFloor E (SAd S9 wt wa ((nv + BitVec.ofNat 64 1) * BitVec.ofNat 64 8).toNat (nv.toNat + 1))
      (th.toNat + 32) := floor_obj (ty := tVAL) (Or.inl ⟨hobjth, trivial⟩) (by decide)
  refine pt_c9Rise hP hQT (adk_of_tek K9) (rdin_of_tek K9) hhash fun En10 S10 wm mg' hwm hmgE hmgS K10 => ?_
  refine pt_c10G hP hQT K10 fun En11 S11 aaw akw K11 haa hak hoa hoak hhp11 _ => ?_
  have hL : ∀ p ∈ [(40, mg'), (24, rd E.s0.memory (E.tx + BitVec.ofNat 64 152)), (16, w), (8, wt)], p.1 ≤ 40 ∧ p.1 ≠ 32 ∧ p.1 % 8 = 0 := by
    intro p hp
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hp
    rcases hp with rfl | rfl | rfl | rfl <;> norm_num
  refine pt_c11G hP.toPtPre hQT K11 hL haa hak hoa hoak fun En12 S12 v32 v96 v120 K12 haa2 hak2 hoa2 hoak2 hb32 hp120 hd96 htg h12 => ?_
  refine pt_c12 hP.toPtPre K12 hL haa2 hak2 hoa2 hoak2 hb32 hd96 fun S13 K13 hmono => ?_
  have hhp13 := hmono _ (h12 _ hhp11)
  refine pt_callRise hP hOH hcoinR hM hpm hpcm hgs K13 (hmono _ hoa2) (hmono _ hoak2) (hmono _ hb32) (hmono _ htg) (hmono _ hp120) (hmono _ hd96) ?_
  intro s _ D Γ p hr hL
  have h1 : wm.toNat + 6144 ≤ p.hp := hL _ hhp13
  omega


#print axioms chain2GBound


end InitECandidate.Solver.MemSafe.Ptx

/-! Replay the installed suffix after state_fresh_tx with the post-allocation
state as its entry. The input typing and buffer conditions are stated at this
entry, so the final heap lower bound includes the fresh-state allocation. -/

set_option autoImplicit false
set_option maxRecDepth 100000
namespace TransactionSuffixFrontier
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Entry
open InitECandidate.Solver.MemSafe.Ptx

variable {σ : Type}

theorem reanchor {E : PtE σ} (hp : PtPre E)
    (ts : GObj E.Γ0 E.s0 nmTs tTS)
    (tx : E.s0.locals.lookup (nm "tx") = some (.val (.word E.tx)))
    (idx : E.s0.locals.lookup (nm "index") = some (.val (.word E.idx))) :
    PA E (En0 E) (S0 E) E.s0 := by
  obtain ⟨q, hq, hqp⟩ := hp.hp
  have ho := ordered_of_G hp.hG hq
  have hr : PtRun noD E.Γ0 E.s0 E.p0 E.Γ0 E.s0 q := by
    rw [hqp]
    exact ⟨⟨q, hq, Or.inr rfl⟩, hq, gp0_mono ho le_rfl,
      fun o ho => ⟨o, ho, rfl, rfl, le_rfl⟩,
      fun o ho a h1 h2 => Or.inl ⟨o, ho, rfl, rfl, h1, h2⟩, hp.hG,
      fun _ _ _ => rfl, fun a _ => ⟨fun _ => rfl, fun v hv => by simp [noD] at hv⟩,
      hp.hJ, hp.hev, hp.hcc, gp0_ord ho, fun _ _ => rfl⟩
  refine ⟨⟨noD, E.Γ0, q, hr, fun _ h => absurd rfl h, ?_⟩, ?_⟩
  · intro f hf
    rcases hf with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl
    · obtain ⟨o, h, hb, ht⟩ := hp.tx
      exact ⟨o, h, hb, ht, Nat.zero_le _⟩
    · exact hp.gbs
    · exact hp.gba
    · exact hp.gbk
    · exact hp.gbi
    · exact hp.gbs2
    · exact hp.gsk
    · exact ts
  · intro x v h
    unfold En0 at h
    split_ifs at h with h1 h2
    · cases h; subst h1; exact tx
    · cases h; subst h2; exact idx

theorem suffix_mono {M : Nat} (hpm : HypPmM σ M) (hcf : HypCfL σ)
    (hR : HypRcpt σ) (hgs : Bal.HGS σ) (hEnc : HypEncTx σ)
    {Γ : Gam} {s : State σ} {p : Ptrs} {tx idx bo be txs rcs : BitVec 64}
    (hG : G guestC (HR σ) Γ s) (hpre : PtPreD2 M Γ s p tx idx bo be txs rcs)
    (hts : GObj Γ s nmTs tTS)
    (htx : s.locals.lookup (nm "tx") = some (.val (.word tx)))
    (hidx : s.locals.lookup (nm "index") = some (.val (.word idx))) :
    Hoare σ guestCtx (fun t => t = s) ptS0
      (fun r t => r = some (.returned (.val (.word 0))) ∧ ∃ p', ptrsOf t = some p' ∧ p.hp ≤ p'.hp) := by
  let E := entryE Γ s p tx idx bo be txs rcs
  have hPX := ptPreX_of hG hpre
  have init := reanchor hPX.toPtPre hts htx hidx
  have h := chain1 hPX.toPtPre hEnc (locIns_ptEnd E) (cx0_enter E)
    (fun En' S' rp rl buf n CV w a b c pr mg rs C3 =>
      chain2 hPX hpre.own hpre.coinR hpre.hM hpm (pcm_funSpec hpm hcf) hR hgs C3.2.2.2.1 C3)
  intro t hc heq ht
  subst t
  obtain ⟨hr, hend⟩ := h s hc init ht
  obtain ⟨Γ', hpost⟩ := ptPost_of_end hend
  obtain ⟨p', hp', _⟩ := hpost.hG
  exact ⟨hr, p', hp', (hpost.keep p p' hpre.hp hp' (ordered_of_G hG hpre.hp)).1⟩

/-- The suffix advances the heap by at least `7872` bytes across the encoder buffer, sender, transaction environment,
address and key arrays, transaction hash, message, two warm tables, output record, receipt, bloom and stable log list. -/
theorem suffix_grow {M : Nat} (hpm : HypPmM σ M) (hcf : HypCfL σ)
    (hgs : Bal.HGS σ)
    {Γ : Gam} {s : State σ} {p : Ptrs} {tx idx bo be txs rcs : BitVec 64}
    (hG : G guestC (HR σ) Γ s) (hpre : PtPreD2 M Γ s p tx idx bo be txs rcs)
    (hts : GObj Γ s nmTs tTS)
    (htx : s.locals.lookup (nm "tx") = some (.val (.word tx)))
    (hidx : s.locals.lookup (nm "index") = some (.val (.word idx))) :
    Hoare σ guestCtx (fun t => t = s) ptS0
      (fun r t => r = some (.returned (.val (.word 0))) ∧ ∃ p', ptrsOf t = some p' ∧ p.hp + 7872 ≤ p'.hp) := by
  let E := entryE Γ s p tx idx bo be txs rcs
  have hPX := ptPreX_of hG hpre
  have init := reanchor hPX.toPtPre hts htx hidx
  have h := chain1Bound hPX.toPtPre (locIns_ptEndG E (E.p0.hp + 7872)) (cx0_enter E)
    (fun En' S' rp rl buf n CV w a b c pr mg rs hw C3 =>
      chain2GBound hPX hpre.own hpre.coinR hpre.hM hpm (pcm_funSpec hpm hcf) hgs hw C3.2.2.2.1 C3)
  intro t hc heq ht
  subst t
  obtain ⟨hr, -, p', hp', hle⟩ := h s hc init ht
  exact ⟨hr, p', hp', hle⟩

#print axioms reanchor
#print axioms suffix_mono
#print axioms suffix_grow
end TransactionSuffixFrontier
