import InitECandidate.Solver.MemSafe.Ptx.PtT22

/-!
# F3g: loop 2 (copy of the log record pointers into the stable list's array)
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
open InitECandidate.Solver.MemSafe.Hooks

variable {σ : Type}

theorem bv_mul_eight {x : BitVec 64} (hx : x.toNat < 2 ^ 58) : x * BitVec.ofNat 64 8 = BitVec.ofNat 64 (8 * x.toNat) := by
  apply BitVec.eq_of_toNat_eq
  rw [BitVec.toNat_mul, BitVec.toNat_ofNat, BitVec.toNat_ofNat]
  have h8 : (8 : Nat) % 2 ^ 64 = 8 := by norm_num
  rw [h8, Nat.mod_eq_of_lt (by omega : x.toNat * 8 < 2 ^ 64), Nat.mod_eq_of_lt (by omega : 8 * x.toNat < 2 ^ 64)]
  omega

section tb4
variable {K : TlCtx σ} {ref : BitVec 64 → BitVec 64} {Z : BitVec 64 → Prop} {O : List Obj} {En : Env}

/-- **Loop 2's body**: `st stable_lp + i * 8, lp[i]; i = i + 1` for `i < nl ≤ cap`. -/
theorem hn_body2 {q nlw : BitVec 64} {c : Nat} (hBC : ∀ a, Z a → ∃ o ∈ K.E.Γ0, o.ty ∈ bkTys ∧ ∃ k, o.HasSlot k ∧ a = o.cell k)
    (harr : (⟨q, tLSTAh, 8 * c⟩ : Obj) ∈ O) (hcl : nlw.toNat ≤ c) (hnlb : nlw.toNat ≤ 2 ^ 25)
    (hsp : En (nm "stable_lp") = some (.val (.word q))) (hnl : En (nm "nl") = some (.val (.word nlw)))
    (hi : En (nm "i") = none ∨ True) (x : BitVec 64) (hx : x.toNat < nlw.toNat) :
    HN (PAg (fun u => ∃ Γ p, TlS K.A ref Z O u Γ p ∧ BoLogsImp K Γ u p ∧
        (BoLogsOK K.E.Γ0 K.E.s0.memory K.q0.hp K.E.bo → q ≠ rd u.memory (rd u.memory (K.E.bo + BitVec.ofNat 64 40))))
        (En.set (nm "i") (.val (.word x)))) ptS182
      (PAg (fun u => ∃ Γ p, TlS K.A ref Z O u Γ p ∧ BoLogsImp K Γ u p ∧
        (BoLogsOK K.E.Γ0 K.E.s0.memory K.q0.hp K.E.bo → q ≠ rd u.memory (rd u.memory (K.E.bo + BitVec.ofNat 64 40))))
        (En.set (nm "i") (.val (.word (x + BitVec.ofNat 64 1))))) := by
  let Bq : State σ → Prop := fun u => ∃ Γ p, TlS K.A ref Z O u Γ p ∧ BoLogsImp K Γ u p ∧
    (BoLogsOK K.E.Γ0 K.E.s0.memory K.q0.hp K.E.bo → q ≠ rd u.memory (rd u.memory (K.E.bo + BitVec.ofNat 64 40)))
  have hB : BLoc Bq := fun s l clk ⟨Γ, p, hr, hbl, hq⟩ => ⟨Γ, p, tl_loc hr l clk, hbl, hq⟩
  unfold ptS182
  have h58 : (2 : Nat) ^ 25 < 2 ^ 58 := by norm_num
  have hxb : x.toNat < 2 ^ 58 := by omega
  refine hseqN (P1 := PAg Bq (En.set (nm "i") (.val (.word x)))) ?_ ?_
  · unfold ptS183
    refine hoare_store fun s hs hpa w v mem hw hv hmem => ?_
    obtain ⟨⟨Γ, p, hr, hbl, hqne⟩, hlk⟩ := hpa
    obtain ⟨arr', harr', hb, ht, hs'⟩ := hr.hO _ harr
    simp only at hb ht hs'
    have hk : arr'.HasSlot x.toNat := by unfold Obj.HasSlot; omega
    have hsp' : s.locals.lookup (nm "stable_lp") = some (.val (.word q)) := hlk _ _ (by
      rw [env_set_ne _ _ (by decide)]; exact hsp)
    have hi' : s.locals.lookup (nm "i") = some (.val (.word x)) := hlk _ _ (env_set_self _ _ _)
    have h1 := evI_add (evI_lv hsp') (evI_mul (evI_lv hi') (evI_cw s 8))
    have hw' := h1 _ hw
    simp only [ValueHOL.val.injEq, HolWordLab.word.injEq] at hw'
    rw [bv_mul_eight hxb] at hw'
    have hcell : w = arr'.cell x.toNat := by rw [hw']; unfold Obj.cell; rw [hb]
    obtain ⟨xx, rfl⟩ := ev_load_word hv
    simp only [flattenHOL] at hmem
    obtain ⟨hd, rfl⟩ := stores_one hmem
    rw [hcell]
    have hnz : ¬ Z (arr'.cell x.toNat) :=
      z_ne_cell hr (bc_ext hr hr.ext hBC) harr' (by rw [ht]; exact lstA_not_block (Or.inl rfl)) hk
    have hne_ty : ∀ o ∈ Γ, o.ty ≠ tLSTAh → arr'.base ≠ o.base := fun o ho hne he => by
      have := base_eq (gamOK_of_layout (tl_layout hr)) ho harr' he
      subst this; exact hne ht
    refine ⟨rfl, ⟨Γ, p, tl_store_gen hr hnz (cell_in (tl_ord hr) (tl_layout hr) harr' hk)
        (G_st_astore hr.hG harr' (by rw [ht]; exact Or.inl rfl) hk xx), ?_, ?_⟩, hlk⟩
    · intro hBL0
      have hBL := hbl hBL0
      obtain ⟨⟨ob, hob, hobb, hobt⟩, ⟨lg, hlg, hlgb, hlgt⟩, ⟨rl, hrl, hrlb, hrlt⟩, -⟩ := id hBL
      exact boLogs_upd_obj hr.hG hr.hp hBL harr' hk
        (hobb ▸ hne_ty ob hob (by rw [hobt]; decide))
        (hlgb ▸ hne_ty lg hlg (by rw [hlgt]; decide))
        (hrlb ▸ hne_ty rl hrl (by rw [hrlt]; decide))
        (hb ▸ hqne hBL0) (by rw [ht]; decide) xx
    · intro hBL0
      have hBL := hbl hBL0
      obtain ⟨⟨ob, hob, hobb, hobt⟩, ⟨lg, hlg, hlgb, hlgt⟩, -⟩ := hBL
      have hLay := tl_layout hr
      have hobSz : 88 ≤ ob.size := by have := (hLay.1 ob hob).2.2.2.1; rw [hobt] at this; exact this
      have hlgSz : 24 ≤ lg.size := lst_size (gamOK_of_layout hLay) hlg (by rw [hlgt]; decide)
      have h40 : rd (Frames.upd s.memory (arr'.cell x.toNat) xx) (K.E.bo + BitVec.ofNat 64 40) =
          rd s.memory (K.E.bo + BitVec.ofNat 64 40) := by
        have hco : ob.cell 5 = K.E.bo + BitVec.ofNat 64 40 := by unfold Obj.cell; rw [hobb]
        rw [← hco, rd_upd_ne _ _ (fun he => by
          obtain ⟨rfl, -⟩ := cell_inj (tl_ord hr) hLay hob harr' (by unfold Obj.HasSlot; omega) hk he
          rw [hobt] at ht; exact absurd ht (by decide))]
      have hlg0 : rd (Frames.upd s.memory (arr'.cell x.toNat) xx) (rd s.memory (K.E.bo + BitVec.ofNat 64 40)) =
          rd s.memory (rd s.memory (K.E.bo + BitVec.ofNat 64 40)) := by
        have hcl : lg.cell 0 = rd s.memory (K.E.bo + BitVec.ofNat 64 40) := by unfold Obj.cell; rw [hlgb]; simp
        rw [← hcl, rd_upd_ne _ _ (fun he => by
          obtain ⟨rfl, -⟩ := cell_inj (tl_ord hr) hLay hlg harr' (by unfold Obj.HasSlot; omega) hk he
          rw [hlgt] at ht; exact absurd ht (by decide))]
      show q ≠ rd (Frames.upd s.memory (arr'.cell x.toNat) xx)
        (rd (Frames.upd s.memory (arr'.cell x.toNat) xx) (K.E.bo + BitVec.ofNat 64 40))
      rw [h40, hlg0]; exact hqne hBL0
  · refine hoare_post (hassignT_g hB (w' := x + BitVec.ofNat 64 1) (fun s hpa v hv => ?_))
      (fun r t _ _ h => ⟨h.1, pag_mono h.2 (fun y v hy => by rw [env_set_set_same]; exact hy) (fun s h => h)⟩)
    have hi' : s.locals.lookup (nm "i") = some (.val (.word x)) := hpa.2 _ _ (env_set_self _ _ _)
    exact (evI_add (evI_lv hi') (evI_cw s 1)) v hv

/-- `ptS164`: loop 2, then the continuation. -/
theorem tb4 {q nlw : BitVec 64} {c : Nat} {QT : Option (PanSemResultExact 64) → State σ → Prop}
    (hBC : ∀ a, Z a → ∃ o ∈ K.E.Γ0, o.ty ∈ bkTys ∧ ∃ k, o.HasSlot k ∧ a = o.cell k)
    (harr : (⟨q, tLSTAh, 8 * c⟩ : Obj) ∈ O) (hcl : nlw.toNat ≤ c) (hnlb : nlw.toNat ≤ 2 ^ 25)
    (hsp : En (nm "stable_lp") = some (.val (.word q))) (hnl : En (nm "nl") = some (.val (.word nlw)))
    (hk : Hoare σ guestCtx (PAg (TLB K ref Z O) (En.set (nm "i") (.val (.word (BitVec.ofNat 64 nlw.toNat))))) ptS165 QT) :
    Hoare σ guestCtx (PAg (fun u => ∃ Γ p, TlS K.A ref Z O u Γ p ∧ BoLogsImp K Γ u p ∧
        (BoLogsOK K.E.Γ0 K.E.s0.memory K.q0.hp K.E.bo → q ≠ rd u.memory (rd u.memory (K.E.bo + BitVec.ofNat 64 40))))
        (En.set (nm "i") (.val (.word 0)))) ptS164 QT := by
  let Bq : State σ → Prop := fun u => ∃ Γ p, TlS K.A ref Z O u Γ p ∧ BoLogsImp K Γ u p ∧
    (BoLogsOK K.E.Γ0 K.E.s0.memory K.q0.hp K.E.bo → q ≠ rd u.memory (rd u.memory (K.E.bo + BitVec.ofNat 64 40)))
  have hB : BLoc Bq := fun s l clk ⟨Γ, p, hr, hbl, hq⟩ => ⟨Γ, p, tl_loc hr l clk, hbl, hq⟩
  unfold ptS164
  refine hseqN (P1 := PAg Bq (En.set (nm "i") (.val (.word (BitVec.ofNat 64 nlw.toNat))))) ?_
    (hoare_pre hk fun s _ ⟨⟨Γ, p, hr, hbl, _⟩, hlk⟩ => ⟨⟨Γ, p, hr, hbl⟩, hlk⟩)
  unfold ptS166
  have hnl' : ∀ x : BitVec 64, (En.set (nm "i") (.val (.word x))) (nm "nl") = some (.val (.word nlw)) := fun x => by
    rw [env_set_ne _ _ (by decide)]; exact hnl
  have h25 : (2 : Nat) ^ 25 < 2 ^ 63 := by norm_num
  have h58 : (2 : Nat) ^ 25 < 2 ^ 58 := by norm_num
  refine hn_cloopG (B := Bq) (N := nlw.toNat) hB ?_ ?_ (by omega) ?_
  · intro x s hx hpa hc
    exact cond_lt_gen (evI_lv (hpa.2 _ _ (env_set_self _ _ _))) (evI_lv (hpa.2 _ _ (hnl' x))) (by omega) (by omega) hc
  · intro x s hx hpa hc
    exact cond_lt_gen_false (evI_lv (hpa.2 _ _ (env_set_self _ _ _))) (evI_lv (hpa.2 _ _ (hnl' x))) (by omega) (by omega) hc
  · intro x hx
    exact hn_body2 hBC harr hcl hnlb hsp hnl (Or.inr trivial) x hx

end tb4

end InitECandidate.Solver.MemSafe.Ptx
