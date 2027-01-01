import InitECandidate.Solver.Improvements.HeapCharge.ReceiptCall
import InitECandidate.Solver.Improvements.HeapCharge.StableRise

/-!
# Carry the 704-byte tail charge through release

Specialize Ptx.PtT31–35 and PtGrow. The persistent allocation witness
passes through both list loops and incorporation. Scratch and frame
release leave the heap pointer unchanged.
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

section end_
variable {K : TlCtx σ} {ref : BitVec 64 → BitVec 64} {Z : BitVec 64 → Prop} {O : List Obj} {En : Env}

theorem locIns_tailRise (K : TlCtx σ) :
    LocIns (fun (r : Option (PanSemResultExact 64)) (t : State σ) =>
      r = some (.returned (.val (.word 0))) ∧ TailPost K t ∧ (∃ p, ptrsOf t = some p ∧ K.q0.hp + 704 ≤ p.hp)) :=
  fun r t l c h => ⟨h.1, tailPost_loc h.2.1 l c, h.2.2.imp fun _ hp => ⟨(ptrsOf_congr rfl).trans hp.1, hp.2⟩⟩

/-- **The end of the tail.** -/
theorem tl_endRise (hP : TlPre K) (hgs : Bal.HGS σ)
    (hold : ∃ o ∈ O, K.q0.hp + 704 ≤ o.hi)
    (hBC : ∀ a, Z a → BlkC K a)
    (hblk : ∀ a, BlkC K a → ¬ K.Wt a → Z a ∧ ref a = K.ref0 a)
    (hrc : ∀ (Γ : Gam) (p : Ptrs) (u : State σ), TlS K.A ref Z O u Γ p →
      Z (K.E.rcs + K.E.idx * 16) ∧ Z (K.E.rcs + K.E.idx * 16 + 8) ∧
        Hooks.VInR tVAL Γ (ref (K.E.rcs + K.E.idx * 16)) (ref (K.E.rcs + K.E.idx * 16 + 8)))
    (h80 : Z (K.out + BitVec.ofNat 64 80) ∧ ref (K.out + BitVec.ofNat 64 80) = K.ref0 (K.out + BitVec.ofNat 64 80))
    (h88 : Z (K.out + BitVec.ofNat 64 88) ∧ ref (K.out + BitVec.ofNat 64 88) = K.ref0 (K.out + BitVec.ofNat 64 88))
    (hmv : K.ref0 (K.out + BitVec.ofNat 64 80) ≠ 0 →
      MarkVals (K.ref0 (K.out + BitVec.ofNat 64 80)) (K.ref0 (K.out + BitVec.ofNat 64 88)))
    (hout : En (nm "out") = some (.val (.word K.out))) (hmkv : En (nm "tx_frame_mark") = none) :
    Hoare σ guestCtx (PAg (TLB K ref Z O) En) ptS170
      (fun r t => r = some (.returned (.val (.word 0))) ∧ TailPost K t ∧ (∃ p, ptrsOf t = some p ∧ K.q0.hp + 704 ≤ p.hp)) := by
  have hB := bloc_tlB K ref Z (O := O)
  have hQT := locIns_tailRise K
  unfold ptS170
  refine hseqN (hn_incorp hP hgs (fun a ha => blkC_inl (hBC a ha))) ?_
  unfold ptS172
  set mk := K.ref0 (K.out + BitVec.ofNat 64 80) with hmkdef
  set mm := K.ref0 (K.out + BitVec.ofNat 64 88) with hmmdef
  refine hdecT_g hB (locIns_resIns hQT _) (w := mk) ?_ ?_
  · intro s hpa v hv
    obtain ⟨⟨Γ, p, hr, -⟩, hlk⟩ := hpa
    have h1 := evI_ld (evI_add (evI_lv (hlk _ _ hout)) (evI_cw s 80))
    have h2 := h1 v hv
    rw [h2]
    show ValueHOL.val (HolWordLab.word (rd s.memory (K.out + BitVec.ofNat 64 80))) = _
    rw [hr.keep _ h80.1, h80.2]
  unfold ptS173
  have hoL : ∀ x : ValueHOL 64, (En.set (nm "tx_frame_mark") x) (nm "out") = some (.val (.word K.out)) := fun x => by
    rw [env_set_ne _ _ (by decide)]; exact hout
  refine hseqN (P1 := fun t => TailPost K t ∧ (∃ p, ptrsOf t = some p ∧ K.q0.hp + 704 ≤ p.hp)) ?_ ?_
  · unfold ptS174
    refine hn_ite ?_ ?_
    · -- release
      refine hoare_of_eq' fun s hs ⟨hpa, hc⟩ => ?_
      obtain ⟨⟨Γ, p, hr, hbl⟩, hlk⟩ := hpa
      have hmid := tailMid_of_tl hP hr hbl hblk (hrc Γ p s hr)
      have hmk0 : s.locals.lookup (nm "tx_frame_mark") = some (.val (.word mk)) := hlk _ _ (env_set_self _ _ _)
      have hout0 : s.locals.lookup (nm "out") = some (.val (.word K.out)) := hlk _ _ (hoL _)
      have hm80 : rd s.memory (K.out + BitVec.ofNat 64 80) = mk := by rw [hr.keep _ h80.1, h80.2]
      have hm88 : rd s.memory (K.out + BitVec.ofNat 64 88) = mm := by rw [hr.keep _ h88.1, h88.2]
      have hmkne : mk ≠ 0 := cond_ne_gen (evI_lv hmk0) (evI_cw s 0) hc
      have hrel := hoare_rel (Γ := keepG Γ) (u0 := s) hmid.hG hmid.heap hout0 hmk0 hm80 hm88 (hmv hmkne)
      refine hoare_post hrel fun r t _ _ h => ⟨h.1, tailPost_rel hmid h.2, ?_⟩
      obtain ⟨p0, p1, hp0, hp1, he⟩ := h.2.2.2.1
      obtain rfl : p0 = p := Option.some.inj (hp0.symm.trans hr.hp)
      exact ⟨p1, hp1, he.symm ▸ persistentHigh hr hold⟩
    · refine hoare_skip fun s hs ⟨hpa, hc⟩ => ⟨rfl, ?_⟩
      obtain ⟨⟨Γ, p, hr, hbl⟩, hlk⟩ := hpa
      exact ⟨tailPost_of_mid (tailMid_of_tl hP hr hbl hblk (hrc Γ p s hr)), p, hr.hp, persistentHigh hr hold⟩
  · refine hoare_return fun s hs hp v hv => ?_
    have hv0 : v = .val (.word 0) := (evI_cw s 0) v hv
    subst hv0
    exact ⟨rfl, tailPost_loc hp.1 s.locals s.clock, hp.2.imp fun _ h => ⟨(ptrsOf_congr rfl).trans h.1, h.2⟩⟩

end end_

section g1
variable {K : TlCtx σ} {ref : BitVec 64 → BitVec 64} {Z : BitVec 64 → Prop} {O : List Obj} {En : Env}

/-- **From `ptS165` to the return.** -/
theorem tl_g1Rise {RLv l : BitVec 64} (hP : TlPre K) (hgs : Bal.HGS σ)
    (hold : ∃ o ∈ O, K.q0.hp + 704 ≤ o.hi)
    (hBC : ∀ a, Z a → BlkC K a)
    (hblk : ∀ a, BlkC K a → ¬ K.Wt a → Z a ∧ ref a = K.ref0 a)
    (hrc : ∀ (Γ : Gam) (p : Ptrs) (u : State σ), TlS K.A ref Z O u Γ p →
      Z (K.E.rcs + K.E.idx * 16) ∧ Z (K.E.rcs + K.E.idx * 16 + 8) ∧
        Hooks.VInR tVAL Γ (ref (K.E.rcs + K.E.idx * 16)) (ref (K.E.rcs + K.E.idx * 16 + 8)))
    (h80 : Z (K.out + BitVec.ofNat 64 80) ∧ ref (K.out + BitVec.ofNat 64 80) = K.ref0 (K.out + BitVec.ofNat 64 80))
    (h88 : Z (K.out + BitVec.ofNat 64 88) ∧ ref (K.out + BitVec.ofNat 64 88) = K.ref0 (K.out + BitVec.ofNat 64 88))
    (hmv : K.ref0 (K.out + BitVec.ofNat 64 80) ≠ 0 →
      MarkVals (K.ref0 (K.out + BitVec.ofNat 64 80)) (K.ref0 (K.out + BitVec.ofNat 64 88)))
    (h24 : Z (K.out + BitVec.ofNat 64 24) ∧ ref (K.out + BitVec.ofNat 64 24) = K.ref0 (K.out + BitVec.ofNat 64 24))
    (hz72 : Z (K.E.bo + BitVec.ofNat 64 72) ∧ ref (K.E.bo + BitVec.ofNat 64 72) = RLv)
    (hRL : ∃ o ∈ K.E.Γ0, o.base = RLv ∧ o.ty = tLSTh)
    (hout : En (nm "out") = some (.val (.word K.out))) (hrl : En (nm "rl") = none)
    (hsl : En (nm "stable_logs") = some (.val (.word l)))
    (hdel : En (nm "del") = none) (hdcap : En (nm "dcap") = none) (hs : En (nm "s") = none)
    (hmkv : En (nm "tx_frame_mark") = none) :
    Hoare σ guestCtx (PAg (TLB K ref Z O) En) ptS165
      (fun r t => r = some (.returned (.val (.word 0))) ∧ TailPost K t ∧ (∃ p, ptrsOf t = some p ∧ K.q0.hp + 704 ≤ p.hp)) := by
  have hQT := locIns_tailRise K
  refine tb5 hP hQT hz72 hRL (fun a ha => blkC_inl (hBC a ha)) hrl hsl ?_
  refine hoare_pre (P := PAg (TLB K ref Z O) (En.drop (nm "i"))) ?_ (fun s _ h => pag_drop h _)
  have hne : ∀ y : MlS, y ≠ nm "i" → En.drop (nm "i") y = En y := fun y h => env_drop_ne _ h
  refine tb6 hP hQT h24 (by rw [hne _ (by decide)]; exact hout) (by rw [hne _ (by decide)]; exact hdel)
    (by rw [hne _ (by decide)]; exact hdcap) (by rw [hne _ (by decide)]; exact hs) (env_drop_none _ _) ?_
  exact tl_endRise hP hgs hold hBC hblk hrc h80 h88 hmv (by rw [hne _ (by decide)]; exact hout)
    (by rw [hne _ (by decide)]; exact hmkv)

end g1

section g2
variable {K : TlCtx σ} {ref : BitVec 64 → BitVec 64} {Z : BitVec 64 → Prop} {O : List Obj} {En : Env}
  {rp rl : BitVec 64} {buf n : Nat}

/-- **From `ptS155` (loop 1) to the return.** -/
theorem tl_g2Rise {Z2 : BitVec 64 → Prop} {nlw lpw : BitVec 64} (hP : TlPre K) (hgs : Bal.HGS σ)
    (low : K.q0.hp + 672 ≤ buf + n) (F : BackF K ref Z rp rl buf n)
    (hZsub : ∀ a, Z a → Z2 a)
    (hBC2 : ∀ a, Z2 a → ∃ o ∈ K.E.Γ0, (o.ty ∈ bkTys ∨ o.ty = Hooks.tLSTAf) ∧ ∃ k, o.HasSlot k ∧ a = o.cell k)
    (hZaf : ∀ a, Za K a → (∃ o ∈ K.E.Γ0, o.ty = Hooks.tLSTAf ∧ ∃ k, o.HasSlot k ∧ a = o.cell k) →
      Z2 a ∧ ref a = K.ref0 a)
    (hEl : ∀ i : Nat, i < nlw.toNat →
      ((Za K (lpw + BitVec.ofNat 64 (8 * i)) ∧
        ∃ o ∈ K.E.Γ0, o.ty = Hooks.tLSTAf ∧ ∃ k, o.HasSlot k ∧ lpw + BitVec.ofNat 64 (8 * i) = o.cell k) ∨
        K.Y (lpw + BitVec.ofNat 64 (8 * i))) ∧
      RecOK K.E.Γ0 K.E.s0.memory K.q0.hp (K.ref0 (lpw + BitVec.ofNat 64 (8 * i))))
    (hx : (⟨BitVec.ofNat 64 buf, tVAL, n⟩ : Obj) ∈ O)
    (hnl : En (nm "nl") = some (.val (.word nlw))) (hnlb : nlw.toNat ≤ 2 ^ 25)
    (hlp_var : En (nm "lp") = some (.val (.word lpw)))
    (hslot : En (nm "slot") = none) (hi : En (nm "i") = none) (hcap : En (nm "stable_log_cap") = none)
    (hsl : En (nm "stable_logs") = none) (hlp : En (nm "stable_lp") = none) (hrl : En (nm "rl") = none)
    (hout : En (nm "out") = some (.val (.word K.out)))
    (hdel : En (nm "del") = none) (hdcap : En (nm "dcap") = none) (hs : En (nm "s") = none)
    (hmkv : En (nm "tx_frame_mark") = none) :
    Hoare σ guestCtx (PAg (TLB K ref Z2 O) (En.set (nm "i") (.val (.word 0)))) ptS155
      (fun r t => r = some (.returned (.val (.word 0))) ∧ TailPost K t ∧ (∃ p, ptrsOf t = some p ∧ K.q0.hp + 704 ≤ p.hp)) := by
  have hQT := locIns_tailRise K
  have hLL : ∃ o ∈ K.E.Γ0, o.base = K.ref0 (K.E.bo + BitVec.ofNat 64 40) ∧ o.ty = tLSTh := hP.B.logsObj
  have hRL : ∃ o ∈ K.E.Γ0, o.base = K.ref0 (K.E.bo + BitVec.ofNat 64 72) ∧ o.ty = tLSTh := hP.B.rlogsObj
  have hZlog : ∀ o ∈ K.E.Γ0, o.ty = tLOG → ∀ k, o.HasSlot k → Z2 (o.cell k) ∧ ref (o.cell k) = K.ref0 (o.cell k) := by
    intro o ho hot k hk
    have hrec : o.ty ∈ recKTys := by rw [hot]; decide
    have hbc : BlkC K (o.cell k) := ⟨o, ho, List.mem_append_right _ hrec, k, hk, by rw [hot]; rfl, rfl⟩
    have hnw : ¬ K.Wt (o.cell k) := fun hw => not_wset_ty hP.B ho (recK_ne hrec).1 (recK_ne hrec).2 hk (K.wt_wset hw)
    obtain ⟨hz, hr⟩ := F.hblk (o.cell k) hbc hnw
    exact ⟨hZsub _ hz, hr⟩
  refine tb2 hP ⟨hZsub _ F.h40.1, F.h40.2⟩ hLL hBC2 hZlog hZaf hEl hnl hnlb hlp_var hslot hi ?_
  refine hoare_pre (P := PAg (TLB K ref Z O) En) ?_
    (fun s _ ⟨⟨Γ, p, hr, hbl⟩, hlk⟩ => ⟨⟨Γ, p, tl_restrict hr hZsub, hbl⟩, hlk⟩)
  refine tb3a (bloc_tlB K ref Z (O := O)) hQT hnl hcap ?_
  set En1 := En.set (nm "stable_log_cap") (.val (.word (capOf nlw))) with hEn1
  have hnl1 : En1 (nm "nl") = some (.val (.word nlw)) := by rw [hEn1]; envne; exact hnl
  have hcap1 : En1 (nm "stable_log_cap") = some (.val (.word (capOf nlw))) := env_set_self _ _ _
  have hsl1 : En1 (nm "stable_logs") = none := by rw [hEn1]; envne; exact hsl
  have hlp1 : En1 (nm "stable_lp") = none := by rw [hEn1]; envne; exact hlp
  have hi1 : En1 (nm "i") = none := by rw [hEn1]; envne; exact hi
  have hinit : ∃ o ∈ O, K.q0.hp + 672 ≤ o.hi := by
    refine ⟨_, hx, ?_⟩
    have hb := F.rcb.2.2.2
    change _ ≤ (BitVec.ofNat 64 buf).toNat + n
    rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : buf < 2 ^ 64)]
    exact low
  refine tb3Rise hP hQT (fun a ha => blkC_inl (F.hBC a ha)) hnl1 hnlb hcap1 hsl1 hlp1 hi1 hinit ?_
  intro l q hhigh
  set c := (capOf nlw).toNat with hcdef
  have hxO : (⟨BitVec.ofNat 64 buf, tVAL, n⟩ : Obj) ∈ O ++ [⟨q, tLSTAh, 8 * c⟩] ++ [⟨l, tLSTh, 24⟩] := by
    simp [hx]
  have harr : (⟨q, tLSTAh, 8 * c⟩ : Obj) ∈ O ++ [⟨q, tLSTAh, 8 * c⟩] ++ [⟨l, tLSTh, 24⟩] := by simp
  have hspE : ((En1.set (nm "stable_logs") (.val (.word l))).set (nm "stable_lp") (.val (.word q)))
      (nm "stable_lp") = some (.val (.word q)) := env_set_self _ _ _
  have hnlE : ((En1.set (nm "stable_logs") (.val (.word l))).set (nm "stable_lp") (.val (.word q)))
      (nm "nl") = some (.val (.word nlw)) := by envne; exact hnl1
  refine tb4 (nlw := nlw) (fun a ha => blkC_inl (F.hBC a ha)) harr capOf_ge hnlb hspE hnlE ?_
  refine tl_g1Rise (l := l) hP hgs hhigh F.hBC F.hblk ?_ F.h80 F.h88 F.hmv F.h24 F.h72 hRL ?_ ?_ ?_ ?_ ?_ ?_ ?_
  · intro Γ p u h
    exact ⟨F.c1.1, F.c2.1, by
      rw [F.c1.2, F.c2.2]
      exact rc_fact h hxO F.rcb.1 F.rcb.2.1 F.rcb.2.2.1 F.rcb.2.2.2⟩
  · envne; exact hout
  · envne; exact hrl
  · envne; exact env_set_self _ _ _
  · envne; exact hdel
  · envne; exact hdcap
  · envne; exact hs
  · envne; exact hmkv

end g2

section g3
variable {K : TlCtx σ} {ref : BitVec 64 → BitVec 64} {Z : BitVec 64 → Prop} {O : List Obj} {lw rp rl : BitVec 64}
  {buf n : Nat}

/-- **From `ptS148` (the receipt slice stores) to the return.** -/
theorem tl_g3Rise (hP : TlPre K) (hgs : Bal.HGS σ) (hL : LgOut K ref Z O lw)
    (low : K.q0.hp + 672 ≤ buf + n) (hrl : 1 ≤ rl.toNat) (hb1 : buf ≤ rp.toNat) (hb2 : rp.toNat + rl.toNat ≤ buf + n) (hb3 : buf + n < 2 ^ 64) :
    Hoare σ guestCtx (PAg (TL K.A ref Z (O ++ [⟨BitVec.ofNat 64 buf, tVAL, n⟩])) (En3 K lw rp rl)) ptS148
      (fun r t => r = some (.returned (.val (.word 0))) ∧ TailPost K t ∧ (∃ p, ptrsOf t = some p ∧ K.q0.hp + 704 ≤ p.hp)) := by
  have hL' := lgOut_O (O' := O ++ [⟨BitVec.ofNat 64 buf, tVAL, n⟩]) (fun o ho => List.mem_append_left _ ho) hL
  have hb32 : Z (K.E.bo + BitVec.ofNat 64 32) ∧ ref (K.E.bo + BitVec.ofNat 64 32) = K.E.rcs := by
    have hk := bo_kc hP (j := 4) (by norm_num) (by norm_num) (by norm_num) (by norm_num) (by norm_num)
    have := hL.hz _ hk.2
    refine ⟨this.1, ?_⟩
    rw [this.2]
    exact hP.B.hrcs
  refine tb1 hP (locIns_tailRise K) hL' hb32 ?_
  intro ref2 Z2 nlw lpw hz21 hz2s hc1 hc2 hnl hlp
  let Z3 : BitVec 64 → Prop := fun a => Z2 a ∧ BlkC K a
  let Z3f : BitVec 64 → Prop := fun a => Z2 a ∧ (BlkC K a ∨ ∃ o ∈ K.E.Γ0, o.ty = Hooks.tLSTAf ∧ ∃ k, o.HasSlot k ∧ a = o.cell k)
  have keyZa : ∀ a, Za K a → Z2 a ∧ ref2 a = K.ref0 a := fun a hza => by
    obtain ⟨hZ, hr⟩ := hL.hz a hza
    obtain ⟨hZ2, hr2⟩ := hz21 a hZ
    exact ⟨hZ2, by rw [hr2, hr]⟩
  have key : ∀ a, BlkC K a → Za K a → Z3 a ∧ ref2 a = K.ref0 a := fun a hb hza => by
    obtain ⟨hZ2, hr2⟩ := keyZa a hza
    exact ⟨⟨hZ2, hb⟩, hr2⟩
  have hbc1 := blk_wt hP (wt_c1 K)
  have hbc2 := blk_wt hP (wt_c2 K)
  have hnb : nlw.toNat ≤ 2 ^ 25 := by rw [hnl]; exact hL.nb
  have F : BackF K ref2 Z3 rp rl buf n :=
    { hBC := fun a ha => ha.2
      hblk := fun a hb hw => key a hb (za_of_blk hb hw)
      c1 := ⟨⟨hc1.1, hbc1⟩, hc1.2⟩
      c2 := ⟨⟨hc2.1, hbc2⟩, hc2.2⟩
      h80 := key _ (out_kc hP (off := 80) (by norm_num) (by norm_num)).1 (out_kc hP (off := 80) (by norm_num) (by norm_num)).2
      h88 := key _ (out_kc hP (off := 88) (by norm_num) (by norm_num)).1 (out_kc hP (off := 88) (by norm_num) (by norm_num)).2
      hmv := hP.mv
      h24 := key _ (out_kc hP (off := 24) (by norm_num) (by norm_num)).1 (out_kc hP (off := 24) (by norm_num) (by norm_num)).2
      h40 := key _ (bo_kc hP (j := 5) (by norm_num) (by norm_num) (by norm_num) (by norm_num) (by norm_num)).1
        (bo_kc hP (j := 5) (by norm_num) (by norm_num) (by norm_num) (by norm_num) (by norm_num)).2
      h72 := key _ (bo_kc hP (j := 9) (by norm_num) (by norm_num) (by norm_num) (by norm_num) (by norm_num)).1
        (bo_kc hP (j := 9) (by norm_num) (by norm_num) (by norm_num) (by norm_num) (by norm_num)).2
      rcb := ⟨hrl, hb1, hb2, hb3⟩ }
  let EnB := ((En3 K lw rp rl).set (nm "nl") (.val (.word nlw))).set (nm "lp") (.val (.word lpw))
  have hZsub : ∀ a, Z3 a → Z3f a := fun a ⟨h1, h2⟩ => ⟨h1, Or.inl h2⟩
  have hBC2 : ∀ a, Z3f a → ∃ o ∈ K.E.Γ0, (o.ty ∈ bkTys ∨ o.ty = Hooks.tLSTAf) ∧ ∃ k, o.HasSlot k ∧ a = o.cell k := by
    rintro a ⟨-, h | ⟨o, ho, hot, k, hk, hc⟩⟩
    · obtain ⟨o, ho, hot, k, hk, -, hc⟩ := h
      exact ⟨o, ho, Or.inl hot, k, hk, hc⟩
    · exact ⟨o, ho, Or.inr hot, k, hk, hc⟩
  have hZaf : ∀ a, Za K a → (∃ o ∈ K.E.Γ0, o.ty = Hooks.tLSTAf ∧ ∃ k, o.HasSlot k ∧ a = o.cell k) →
      Z3f a ∧ ref2 a = K.ref0 a := fun a hza haf => by
    obtain ⟨hZ2, hr2⟩ := keyZa a hza
    exact ⟨⟨hZ2, Or.inr haf⟩, hr2⟩
  have hEl : ∀ i : Nat, i < nlw.toNat →
      ((Za K (lpw + BitVec.ofNat 64 (8 * i)) ∧
        ∃ o ∈ K.E.Γ0, o.ty = Hooks.tLSTAf ∧ ∃ k, o.HasSlot k ∧ lpw + BitVec.ofNat 64 (8 * i) = o.cell k) ∨
        K.Y (lpw + BitVec.ofNat 64 (8 * i))) ∧
      RecOK K.E.Γ0 K.E.s0.memory K.q0.hp (K.ref0 (lpw + BitVec.ofNat 64 (8 * i))) := fun i hi => by
    rw [hnl] at hi; rw [hlp]; exact hL.el i hi
  obtain ⟨q0, -, -, hLay0⟩ := pre_layoutB hP.B
  have hBL_of_tl : ∀ {s : State σ} {Γ : Gam} {p : Ptrs},
      TlS K.A ref2 Z2 (O ++ [⟨BitVec.ofNat 64 buf, tVAL, n⟩]) s Γ p → BoLogsImp K Γ s p := by
    intro s Γ p hr hBL0
    have keepZa : ∀ a, Za K a → rd s.memory a = rd K.E.s0.memory a := fun a hza => by
      obtain ⟨hZ2, hr2⟩ := keyZa a hza
      rw [hr.keep a hZ2, hr2]; rfl
    have hhp : K.q0.hp ≤ p.hp := And.left hr.mono
    refine boLogs_step hP.B.hG hr.ext hhp hBL0 ?_ ?_ ?_ ?_ ?_ ?_
    · exact keepZa _ (bo_kc hP (j := 5) (by norm_num) (by norm_num) (by norm_num) (by norm_num) (by norm_num)).2
    · exact keepZa _ (bo_kc hP (j := 9) (by norm_num) (by norm_num) (by norm_num) (by norm_num) (by norm_num)).2
    · intro L hL0 _ hLt k hk
      have hLsz : 24 ≤ L.size := Hooks.lst_size (Hooks.gamOK_of_layout hLay0) hL0 (by rw [hLt]; decide)
      have hLk : L.HasSlot k := by unfold Obj.HasSlot; omega
      exact keepZa _ ⟨⟨L, hL0, by rw [hLt]; decide, by rw [hLt]; decide, k, hLk,
        by rw [hLt]; exact Hooks.lst_prot tLSTh (by decide) k, rfl⟩,
        fun hw => not_wset_ty hP.B hL0 (by rw [hLt]; decide) (by rw [hLt]; decide) hLk (K.wt_wset hw)⟩
    · intro R hR0 _ hRt
      have hRsz : 24 ≤ R.size := Hooks.lst_size (Hooks.gamOK_of_layout hLay0) hR0 (by rw [hRt]; decide)
      have hRk : R.HasSlot 0 := by unfold Obj.HasSlot; omega
      exact keepZa _ ⟨⟨R, hR0, by rw [hRt]; decide, by rw [hRt]; decide, 0, hRk,
        by rw [hRt]; exact Hooks.lst_prot tLSTh (by decide) 0, rfl⟩,
        fun hw => not_wset_ty hP.B hR0 (by rw [hRt]; decide) (by rw [hRt]; decide) hRk (K.wt_wset hw)⟩
    · intro x hx0 hxAh _ k hk
      exact keepZa _ ⟨⟨x, hx0, by rw [hxAh]; decide, by rw [hxAh]; decide, k, hk,
        by rw [hxAh]; exact Hooks.lstA_prot (Or.inl rfl) k, rfl⟩,
        fun hw => not_wset_ty hP.B hx0 (by rw [hxAh]; decide) (by rw [hxAh]; decide) hk (K.wt_wset hw)⟩
    · intro o ho0 hot k hk
      exact keepZa _ ⟨⟨o, ho0, by rw [hot]; decide, by rw [hot]; decide, k, hk,
        by rw [hot]; rfl, rfl⟩,
        fun hw => not_wset_ty hP.B ho0 (by rw [hot]; decide) (by rw [hot]; decide) hk (K.wt_wset hw)⟩
  refine hoare_pre (tl_g2Rise (Z := Z3) (Z2 := Z3f) (En := EnB) (lpw := lpw) hP hgs low F hZsub hBC2 hZaf hEl
    (List.mem_append_right _ (List.mem_singleton.mpr rfl)) ?_ hnb (env_set_self _ _ _) ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_ ?_)
    (fun s _ ⟨⟨Γ, p, hr⟩, hlk⟩ => ⟨⟨Γ, p, tl_restrict hr (fun a ⟨h1, _⟩ => h1), hBL_of_tl hr⟩, hlk⟩)
  all_goals first
    | (dsimp only [EnB]; rw [env_set_ne _ _ (by decide)]; exact env_set_self _ _ _)
    | (dsimp only [EnB]; rw [env_set_ne _ _ (by decide), env_set_ne _ _ (by decide)]
       exact en3_none K lw rp rl (by decide) (by decide) (by decide) (by decide) (by decide))
    | (dsimp only [EnB]; rw [env_set_ne _ _ (by decide), env_set_ne _ _ (by decide)]; unfold En3
       rw [env_set_ne _ _ (by decide), env_set_ne _ _ (by decide)]
       exact enT0_out K)

end g3

theorem tl_tailRise {K : TlCtx σ} (hP : TlPre K) (hgs : Bal.HGS σ) :
    Hoare σ guestCtx (PAg (TL K.A K.ref0 (Za K) ([] : List Obj)) (EnT0 K)) ptS114
      (fun r t => r = some (.returned (.val (.word 0))) ∧ TailPost K t ∧ (∃ p, ptrsOf t = some p ∧ K.q0.hp + 704 ≤ p.hp)) :=
  tl_p1 hP (locIns_tailRise K) (tl_p2 hP (tl_p3 hP (locIns_tailRise K) (fun ref Z lw hL =>
    tl_p4Rise hP hL (locIns_tailRise K) (fun rp rl buf n h1 h2 h3 h4 low => tl_g3Rise hP hgs hL low h1 h2 h3 h4))))

theorem pt_callRise {E : PtE σ} {En : Env} {S : FS} {rp rl : BitVec 64} {buf n : Nat} {CV : List (BitVec 64)}
    {w wt wa ak nv nkv wm aaw akw v32 v96 v120 mg : BitVec 64} {nbl : Nat} {M : Nat}
    (hP : PtPreX E) (hOH : OwnerHeap E.Γ0)
    (hcoinR : heapBase ≤ (rd E.s0.memory (E.be + BitVec.ofNat 64 32)).toNat ∧
      (rd E.s0.memory (E.be + BitVec.ofNat 64 32)).toNat + 20 ≤ heapEnd)
    (hM : 2 ^ 24 + 2 ≤ M) (hpm : HypPmM σ M) (hpcm : HypPcm σ M) (hgs : Bal.HGS σ)
    (K : MsK E En S rp rl buf n CV w wt wa ak nv nkv wm nbl (MsL [(40, mg), (24, rd E.s0.memory (E.tx + BitVec.ofNat 64 152)), (16, w), (8, wt)] v32 v96 v120 aaw akw))
    (hoa : S (Fct.obj aaw tHTh20 0)) (hoak : S (Fct.obj akw tHTh52 0)) (hb32 : S (Fct.bufok0 v32 20))
    (htg : S (tgtF (rd E.s0.memory (E.tx + BitVec.ofNat 64 152)) v32))
    (hp120 : S (Fct.prop (v120.toNat + 63 < 2 ^ 64))) (hd96 : S (Fct.prop (v96.toNat < 2 ^ 32))) {c : Nat}
    (hcp' : ∀ (s : State σ), PA E En S s → ∀ D Γ p, PtRun D E.Γ0 E.s0 E.p0 Γ s p → HoldsAll E.p0 Γ p s S → c ≤ p.hp + 800) :
    Hoare σ guestCtx (PA E En S) ptS113
      (fun r t => r = some (.returned (.val (.word 0))) ∧ PtEnd E t ∧ ∃ p', ptrsOf t = some p' ∧ c ≤ p'.hp) := by
  have hQT := locIns_ptEndG E c
  unfold ptS113
  refine hdecCallK (locIns_resIns hQT _)
    ((pmc_funSpec (hypPm_of_M hpm) hpcm).and (funSpec_pt_gw_all guestCtx_code pmc_fin)) ?_
  intro s hs hpa vs hvs callee v st ⟨hRs, hgl⟩ hst hsh
  have hcp0 : ∃ p0', ptrsOf s = some p0' ∧ c ≤ p0'.hp + 800 := by
    obtain ⟨⟨D0, Γ0', p0', hr0, -, hL0⟩, -⟩ := id hpa
    exact ⟨p0', ptRun_ptrs hr0, hcp' s hpa D0 Γ0' p0' hr0 hL0⟩
  obtain ⟨D, Γ, p, hrun, hD, hHold, hlk, hfo, htc⟩ := pa_adopt_m K hoa hoak hb32 htg hp120 hd96 (K.h40 mg (by simp [MsL])) hM hpa
  obtain ⟨x, rfl, hx⟩ := evs_single hvs
  have hxw : x = .val (.word wm) := by
    have := hlk _ _ K.hm
    have h2 : ev s (lv (nm "m")) = some (.val (.word wm)) := this
    rw [h2] at hx
    exact (Option.some.inj hx).symm
  subst hxw
  have hrun' : PtRun D E.Γ0 E.s0 E.p0 (Γ ++ [⟨wm, tMSGh, 176⟩]) (callEntryStateHOLFinite s callee) p :=
    ptRun_loc hrun callee (s.clock - 1)
  have hfo' : FoPre M wm (Γ ++ [⟨wm, tMSGh, 176⟩]) (callEntryStateHOLFinite s callee) :=
    fopre_loc callee (s.clock - 1) hfo
  obtain ⟨outw, hv, Γ', hG', hkeep, hbk, hout', hev, hcc, hcase, h48, hFreshOut⟩ :=
    hRs _ (ptRun_G hrun') ⟨wm, rfl, hfo', htc⟩ v rfl
  subst hv
  obtain ⟨q, hq, hord, hL, -⟩ := id hG'
  have hpe := ptRun_ptrs hrun'
  have hcp : c ≤ p.hp + 800 := by
    obtain ⟨p0', hp0', hle⟩ := hcp0
    have : p0' = p := Option.some.inj (hp0'.symm.trans (ptRun_ptrs hrun))
    subst this; exact hle
  have hpq : p.hp + 96 ≤ q.hp := by
    obtain ⟨o, ho, hob, hot, hos⟩ := id hout'
    have hreg : (guestC.ty o.ty).region = .heap := by rw [hot]; decide
    have hhi := ((live_of hL ho).1 hreg).2
    unfold Obj.hi at hhi
    rw [hob] at hhi
    have hnew := (hkeep p q hpe hq (ptRun_ord hrun')).2.2 o ho hreg outw
      (by unfold Obj.lo; rw [hob]) (by unfold Obj.hi; rw [hob]; omega)
    rcases hnew with ⟨old, hold, _, _, hlo, hhi'⟩ | hnew
    · exact absurd ⟨old, hold, hlo, hhi'⟩ (hFreshOut outw.toNat le_rfl (by omega))
    · omega
  have hHold' : HoldsAll E.p0 (Γ ++ [⟨wm, tMSGh, 176⟩]) p (callEntryStateHOLFinite s callee) (SAm S wm) :=
    holdsAll_loc hHold callee (s.clock - 1)
  have hSa : ∀ f, S f → SafeK f → SAm S wm f := fun f hf hs => Or.inl ⟨hf, hs⟩
  have W : WalkEnd E D (Γ ++ [⟨wm, tMSGh, 176⟩]) (callEntryStateHOLFinite s callee) p w rp rl :=
    walkEnd_of hP hrun' hD hHold' rfl (hSa _ K.A.C0.osd trivial) (hSa _ K.A.C0.gl.ts trivial)
      (hSa _ K.A.C0.cv1 trivial) (hSa _ K.A.C0.cv2 trivial) (hSa _ K.A.C0.objE trivial) K.A.C0.bnd hcoinR
  have hglt : ∀ g, cW.contains g = false → st.globals.lookup g =
      (callEntryStateHOLFinite s callee).globals.lookup g := hgl
  have hPre := mk_pre hP.toB hOH W hG' hq hord hL hev hcc hkeep hbk hglt hout' hcase
  have hLink := mk_link hP.toB hOH hrun' hD hq hkeep hbk hG' hord hL outw w (rd st.memory (outw + BitVec.ofNat 64 24))
  set Kc := mkCtx E Γ' st q hq hord hL outw w (rd st.memory (outw + BitVec.ofNat 64 24)) with hKc
  have hB := hPre.B
  have hstart := tl_start Kc hB.hG hB.hJ hB.hev hB.hcc
  refine hoare_post (hoare_pre (tl_tailRise hPre hgs) ?_) (fun r t _ _ h => ⟨h.1, ⟨Kc, hLink, h.2.1⟩,
    h.2.2.imp fun p' hp' => ⟨hp'.1, by have hz : q.hp + 704 ≤ p'.hp := hp'.2; omega⟩⟩)
  intro t0 _ ht0
  subst ht0
  refine ⟨⟨Kc.E.Γ0, Kc.q0, tl_set (tl_loc hstart s.locals st.clock) (nm "out") _⟩, ?_⟩
  have h1 := lke_set (lke_restore (st := st) hlk) (nm "out") (.val (.word outw))
  refine lke_mono h1 (fun y v hy => ?_)
  have hne1 : nm "index" ≠ nm "out" := by decide
  have hne2 : nm "sender" ≠ nm "out" := by decide
  simp only [EnT0] at hy
  split_ifs at hy with e1 e2 e3
  · cases hy
    rw [e1, env_set_ne _ _ hne1]
    exact K.A.C0.idx
  · cases hy
    rw [e2, env_set_ne _ _ hne2]
    exact K.A.C0.sd
  · cases hy
    rw [e3]
    exact env_set_self _ _ _

#print axioms pt_callRise
end InitECandidate.Solver.MemSafe.Ptx
