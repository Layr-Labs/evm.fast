import InitECandidate.Solver.Improvements.HeapCharge.ReceiptRise
import InitECandidate.Solver.MemSafe.Rcpt.EncOut
import InitECandidate.Solver.MemSafe.Ptx.PtGrow

/-!
# Transfer the new receipt floor to the persistent receipt object

The writer leaves the typing below the old heap pointer. The entire
new allocation interval can therefore be adopted as the backing
object. This preserves its size through the remaining transaction.
Adapted from Rcpt.EncOut and Ptx.PtT12–13.
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.MemSafe.Ptx
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe InitECandidate.Solver.MemSafe.Types
open InitECandidate.Solver.MemSafe.Frames InitECandidate.Solver.MemSafe.Entry

variable {σ : Type}

def EncRise (Γ : Gam) (p : Ptrs) (s t : State σ) (v : ValueHOL 64) : Prop :=
  ∃ (Γ' : Gam) (p' : Ptrs) (rp rl : BitVec 64), G guestC (HR σ) Γ' t ∧ ptrsOf t = some p' ∧ Ext Γ Γ' ∧
    NewFresh Γ Γ' p p' ∧ p.Mono p' ∧ (∀ g ∈ guestC.PG, t.globals.lookup g = s.globals.lookup g) ∧
    flattenHOL v = [.word rp, .word rl] ∧ 1 ≤ rl.toNat ∧
    ∃ buf n : Nat, p.hp + 672 ≤ buf + n ∧ buf % 8 = 0 ∧ n % 8 = 0 ∧ p.hp ≤ buf ∧ buf ≤ rp.toNat ∧ rp.toNat + rl.toNat ≤ buf + n ∧
      buf + n ≤ p'.hp ∧ (∀ a : Nat, buf ≤ a → a < buf + n → ¬ InObj Γ' a) ∧
      ModifiesOnly (fun x => WCell guestC Γ x ∨ (buf ≤ x.toNat ∧ x.toNat < buf + n) ∨ ¬ p.Allocated x.toNat)
        s.memory t.memory

theorem funSpec_encode_receipt_rise : FunSpec σ guestCtx (nm "encode_receipt") (fun vs s r t => ∀ v, r = .returned v →
    ∀ (Γ : Gam) (h0 : Nat) (p : Ptrs) (logs : BitVec 64),
      G guestC (Hooks.guestHooksR (σ := σ)) Γ s → ptrsOf s = some p → Aw.Below Γ h0 → h0 % 8 = 0 →
      heapBase ≤ h0 → h0 ≤ p.hp → argW vs 3 = some logs → LogsK Γ p s.memory h0 logs → EncRise Γ p s t v) := by
  have H := FunSpec.and Rcpt.funSpec_rcptFresh ((Rcpt.awSpec_er_closed (σ := σ)).and (Rcpt.funSpec_rcptRise Rcpt.bloom_csumm))
  intro vs body callee rs hl s hs hloc r hr v hv Γ h0 p logs hG hp hB h8 hb hle hla hLK
  obtain ⟨H1, H2, H3⟩ := H vs body callee rs hl s hs hloc r hr
  obtain ⟨p', rp, rl, hp', hfl, hrl, buf, n, b8, n8, b1, b2, b3, b4, hmod⟩ :=
    H1 v hv Γ h0 p logs hG hp hB h8 hb hle hla hLK
  obtain ⟨Γ', q, hG', hq, hExt, hNF, hB', hMono, -, hpg, -⟩ := H2 v hv Γ h0 p hG hp hB h8 hb hle trivial
  have hqp : q = p' := Option.some.inj (hq.symm.trans hp')
  subst hqp
  obtain ⟨q', hq', hlow⟩ := H3 v hv Γ h0 p logs hG hp hB h8 hb hle hla hLK
  obtain rfl : q' = q := Option.some.inj (hq'.symm.trans hq)
  have h8p : p.hp % 8 = 0 := (ordered_of_G hG hp).2.2.2.2.2.1
  have h8q : q'.hp % 8 = 0 := (ordered_of_G hG' hq).2.2.2.2.2.1
  refine ⟨Γ', q', rp, rl, hG', hq, hExt, hNF, hMono, fun g hg => hpg g hg (by simp), hfl, hrl,
    p.hp, q'.hp - p.hp, by omega, h8p, by omega, le_rfl, by omega, by omega, by omega,
    fun a a1 a2 ⟨o, ho, o1, o2⟩ => ?_, ?_⟩
  · have := hB' o ho
    omega
  · refine hmod.mono ?_
    rintro x (h | ⟨h1, h2⟩ | h)
    · exact Or.inl h
    · exact Or.inr (Or.inl ⟨by omega, by omega⟩)
    · exact Or.inr (Or.inr h)

section hp
variable {A : TlA σ} {ref : BitVec 64 → BitVec 64} {Z : BitVec 64 → Prop} {O : List Obj} {u : State σ} {Γ : Gam} {p : Ptrs}

/-- **An encoder's fresh block adopted as a `tVAL` object keeps the run** (`tl` version of `adopt_enc`). -/
theorem tl_encoutRise {t : State σ} {v : ValueHOL 64} (h : TlS A ref Z O u Γ p) (hE : EncRise Γ p u t v)
    (hgl : ∀ g, cW.contains g = false → t.globals.lookup g = u.globals.lookup g) :
    ∃ (Γ'' : Gam) (p' : Ptrs) (rp rl : BitVec 64) (buf n : Nat), flattenHOL v = [.word rp, .word rl] ∧
      TlS A ref Z (O ++ [⟨BitVec.ofNat 64 buf, tVAL, n⟩]) t Γ'' p' ∧ Ext Γ Γ'' ∧ p.Mono p' ∧ 1 ≤ rl.toNat ∧ Hooks.VInR tVAL Γ'' rp rl ∧
      buf ≤ rp.toNat ∧ rp.toNat + rl.toNat ≤ buf + n ∧ buf + n < 2 ^ 64 ∧ p.hp + 672 ≤ buf + n := by
  obtain ⟨Γ', p', rp, rl, hG', hp', hext, hnf, hmono, hPG, hfl, hrl, buf, n, hlow, hb8, hn8, hbuf1, hbuf2, hbuf3, hbuf4, hdis,
    hmod⟩ := hE
  have hordp := tl_ord h
  have hL := tl_layout h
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
  have hn0 : 0 < n := by omega
  have hbnd : buf + n < 2 ^ 64 := by
    have := hord'.2.1; unfold heapEnd at *; omega
  have hbase : (BitVec.ofNat 64 buf).toNat = buf := by
    rw [BitVec.toNat_ofNat]; exact Nat.mod_eq_of_lt (by omega)
  let x : Obj := ⟨BitVec.ofNat 64 buf, tVAL, n⟩
  have hL' : Layout guestC p' Γ' := by
    obtain ⟨q, hq, -, hL1, -⟩ := hG'
    obtain rfl : q = p' := Option.some.inj (hq.symm.trans hp')
    exact hL1
  have hlive : heapBase ≤ buf := by
    have := hordp.1; omega
  have hGx : G guestC (HR σ) (Γ' ++ [x]) t := by
    refine g_adopt_plain hG' hp' (x := x) plain_tVAL tags_tVAL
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
  have hfrp : ∀ a : BitVec 64, x.lo ≤ a.toNat → a.toNat < x.hi → Fresh p p' a := by
    intro a h1 h2
    have h1' : buf ≤ a.toNat := by simpa [Obj.lo, x, hbase] using h1
    have h2' : a.toNat < buf + n := by simpa [Obj.hi, x, hbase] using h2
    exact Or.inl ⟨by omega, by omega⟩
  have hnfx : NewFresh Γ (Γ' ++ [x]) p p' := by
    intro o ho a ha1 ha2
    rcases List.mem_append.mp ho with ho | ho
    · rcases hnf o ho a ha1 ha2 with ⟨o0, ho0, e1, e2, e3, e4⟩ | hfr
      · exact Or.inl ⟨o0, ho0, e1, e2, e3, e4⟩
      · exact Or.inr hfr
    · simp only [List.mem_singleton] at ho
      subst ho
      exact Or.inr (hfrp a ha1 ha2)
  have hextx : Ext Γ (Γ' ++ [x]) := ext_trans hext (ext_append Γ' x)
  have hmem : x ∈ Γ' ++ [x] := List.mem_append_right _ (List.mem_singleton.mpr rfl)
  refine ⟨Γ' ++ [x], p', rp, rl, buf, n, hfl, ⟨hp', mono_trans h.mono hmono, ext_trans h.ext hextx,
    newFresh_trans h.mono hmono h.nf hnfx, hGx, fun g hg => (hgl g hg).trans (h.glob g hg), ?_, ?_, ?_,
    fun a ha => nstProt_ext hextx (h.hZ a ha), ?_, ?_, ?_, ?_⟩, hextx, hmono, hrl, ?_, hbuf2, hbuf3, hbnd, hlow⟩
  · exact jrNZ_of_lookup (fun g hg => hPG g (by simp [Frames.jrGs] at hg; rcases hg with rfl | rfl <;> decide)) h.jr
  · obtain ⟨e, he, hs⟩ := h.hev
    exact ⟨e, by unfold gword at he ⊢; rw [hPG _ (by decide)]; exact he, hs⟩
  · obtain ⟨e, he, hs⟩ := h.hcc
    exact ⟨e, by unfold gword at he ⊢; rw [hPG _ (by decide)]; exact he, hs⟩
  · intro a ha
    have := hkeep a (tl_prot h ha)
    have h1 : rd t.memory a = rd u.memory a := by unfold rd; rw [this]
    exact h1.trans (h.keep a ha)
  · intro o ho
    rcases List.mem_append.mp ho with ho | ho
    · obtain ⟨o1, ho1, hb1, ht1, hs1⟩ := h.hO o ho
      obtain ⟨o2, ho2, hb2, ht2, hs2⟩ := hextx o1 ho1
      exact ⟨o2, ho2, hb2.trans hb1, ht2.trans ht1, le_trans hs1 hs2⟩
    · simp only [List.mem_singleton] at ho
      subst ho
      exact ⟨x, hmem, by simp [x], rfl, le_refl _⟩
  · intro o ho
    rcases List.mem_append.mp ho with ho | ho
    · exact h.hOh o ho
    · simp only [List.mem_singleton] at ho
      subst ho
      show (guestC.ty tVAL).region = .heap
      decide
  · intro a ha
    obtain ⟨hn, hal⟩ := tl_yout h ha
    have hna : ¬ (buf ≤ a.toNat ∧ a.toNat < buf + n) := fun hh =>
      fresh_not_alloc hordp hord' hmono (x := a) (Or.inl ⟨by omega, by omega⟩) hal
    have := hmod a (by
      rintro (hw | hb | hn')
      · exact hn (inObj_of_wcell hordp hL hw)
      · exact hna hb
      · exact hn' hal)
    have h1 : rd t.memory a = rd u.memory a := by unfold rd; rw [this]
    exact h1.trans (h.kY a ha)
  · right
    refine ⟨x, hmem, rfl, ?_, ?_⟩
    · show x.lo ≤ rp.toNat
      simpa [Obj.lo, x, hbase] using hbuf2
    · show rp.toNat + rl.toNat ≤ x.hi
      simpa [Obj.hi, x, hbase] using hbuf3

end hp

/-- **`var rc = encode_receipt(a1, a2, a3, logs); k`**: the result is a slice of a fresh block adopted as a `tVAL`. -/
theorem tl_rcptRise {K : TlCtx σ} {ref : BitVec 64 → BitVec 64} {Z : BitVec 64 → Prop} {O : List Obj} {En : Env} {lw : BitVec 64}
    {a1 a2 a3 : ExpHOL 64} {k : ProgHOL 64} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    (hP : TlPre K) (hLg : LgOut K ref Z O lw) (hQT : ResIns (nm "rc") QT)
    (hlg : En (nm "logs") = some (.val (.word lw)))
    (hk : ∀ (rp rl : BitVec 64) (buf n : Nat), 1 ≤ rl.toNat → buf ≤ rp.toNat → rp.toNat + rl.toNat ≤ buf + n →
      buf + n < 2 ^ 64 → K.q0.hp + 672 ≤ buf + n →
      Hoare σ guestCtx (PAg (TL K.A ref Z (O ++ [⟨BitVec.ofNat 64 buf, tVAL, n⟩])) (En.set (nm "rc") (wv [rp, rl]))) k QT) :
    Hoare σ guestCtx (PAg (TL K.A ref Z O) En)
      (.decCall (nm "rc") (.comb [.one, .one]) (nm "encode_receipt") [a1, a2, a3, lv (nm "logs")] k) QT := by
  refine hdecCallK hQT (funSpec_encode_receipt_rise.and (funSpec_pt_gw_all guestCtx_code rcpt_fin)) ?_
  intro s hs hpa vs hvs callee v st ⟨hR', hgl⟩ hst hsh
  obtain ⟨⟨Γ, p, hr⟩, hlk⟩ := hpa
  obtain ⟨x1, x2, x3, w4, rfl, hw4⟩ := evs4 hvs
  have hw4' : w4 = .val (.word lw) := evI_lv (hlk _ _ hlg) w4 hw4
  subst hw4'
  have hre : TlS K.A ref Z O (callEntryStateHOLFinite s callee) Γ p := tl_loc hr callee (s.clock - 1)
  have hrh := tl_heapOnly hre hP.heap0
  have hLK := hLg.hLK _ _ _ hrh
  have hlay := tl_layout hrh
  have hord := tl_ord hrh
  have hBelow : Aw.Below (hpart Γ) p.hp := by
    intro o ho
    obtain ⟨ho', hreg⟩ := mem_hpart.mp ho
    have := (Struct.obj_bounds hord hlay ho).2.2.1 hreg
    exact this
  have hE := hR' v rfl (hpart Γ) p.hp p lw hrh.hG hrh.hp hBelow hord.2.2.2.2.2.1 hord.1 le_rfl (by simp [argW, wordOf]) hLK
  have hgl' : ∀ g, cW.contains g = false → st.globals.lookup g = (callEntryStateHOLFinite s callee).globals.lookup g :=
    hgl
  obtain ⟨Γ'', p', rp, rl, buf, n, hfl, hrun, -, -, hrl, -, hb1, hb2, hbnd, hlow⟩ := tl_encoutRise hrh hE hgl'
  obtain ⟨ws, hlen, rfl⟩ := eq_wv_of_shapeEq' (k := 2) hsh
  obtain ⟨a, b, rfl⟩ : ∃ a b, ws = [a, b] := by
    match ws, hlen with
    | [a, b], _ => exact ⟨a, b, rfl⟩
  rw [Spec.Fq12.flatten_wv] at hfl
  simp only [List.map_cons, List.map_nil, List.cons.injEq, HolWordLab.word.injEq, and_true] at hfl
  obtain ⟨rfl, rfl⟩ := hfl
  refine hoare_pre (hk a b buf n hrl hb1 hb2 hbnd (by have hm : K.q0.hp ≤ p.hp := hrh.mono.1; omega)) ?_
  intro t _ ht
  subst ht
  exact ⟨⟨Γ'', p', tl_set (tl_loc hrun s.locals st.clock) (nm "rc") _⟩, lke_set (lke_restore hlk) _ _⟩

/-- `ptS143` to `ptS148`: `var succeeded`, the receipt call. -/
theorem tl_p4Rise {K : TlCtx σ} {ref : BitVec 64 → BitVec 64} {Z : BitVec 64 → Prop} {O : List Obj} {lw : BitVec 64}
    {QT : Option (PanSemResultExact 64) → State σ → Prop} (hP : TlPre K) (hLg : LgOut K ref Z O lw)
    (hQT : LocIns QT)
    (hk : ∀ (rp rl : BitVec 64) (buf n : Nat), 1 ≤ rl.toNat → buf ≤ rp.toNat → rp.toNat + rl.toNat ≤ buf + n →
      buf + n < 2 ^ 64 → K.q0.hp + 672 ≤ buf + n →
      Hoare σ guestCtx (PAg (TL K.A ref Z (O ++ [⟨BitVec.ofNat 64 buf, tVAL, n⟩]))
        (((EnT0 K).set (nm "logs") (.val (.word lw))).set (nm "rc") (wv [rp, rl]))) ptS148 QT) :
    Hoare σ guestCtx (PAg (TL K.A ref Z O) ((EnT0 K).set (nm "logs") (.val (.word lw)))) ptS143 QT := by
  have hB := bloc_tl K.A ref Z (O := O)
  unfold ptS143
  refine hdecF_g hB (locIns_resIns hQT _)
    (enL_none K _ (by decide) (by decide) (by decide) (by decide)) ?_
  unfold ptS145
  refine hseqN (hn_iteAssign hB (enL_none K _ (by decide) (by decide) (by decide) (by decide))) ?_
  unfold ptS146
  exact tl_rcptRise hP hLg (locIns_resIns hQT _) (env_set_self _ _ _) hk

#print axioms tl_p4Rise
end InitECandidate.Solver.MemSafe.Ptx
