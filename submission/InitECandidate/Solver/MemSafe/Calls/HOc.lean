import InitECandidate.Solver.MemSafe.Calls.HK2
import InitECandidate.Solver.MemSafe.Calls.OpCall
import InitECandidate.Solver.Walk.H23A
import InitECandidate.Solver.Band3.GetAcctFast

/-! # `op_call` under `G`, paired (`HC`): `generic_call` priced by its conditional cost -/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedTactic false
set_option linter.unreachableTactic false
set_option linter.unusedVariables false
set_option linter.unusedSectionVars false

namespace InitECandidate.Solver.MemSafe.Calls
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Types InitECandidate.Solver.MemSafe.Frames
open InitECandidate.Solver

variable {σ : Type}

/-- `generic_call`'s conditional price, for every bound `M ≤ 30000002`. -/
def GcC (σ : Type) (Bgc : Nat) : Prop :=
  ∀ M, M ≤ 30000002 → CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "generic_call")
    (sgA 16 (nmEv :: nmCC :: ([Hooks.gJn] ++ [] ++ [Hooks.gJn]))) (PreGC M) Bgc

def bTailO : Nat := max (1 + 0 + 0) 0 + 0
def bGcO (Bgc : Nat) : Nat := 1 + 0 + (1 + 0 + (1 + 0 + (1 + 0 + (1 + Bgc + 0))))
def bInsO : Nat :=
  (1 + 9663676433 + 0) + ((1 + 9663676433 + 0) + (0 + (0 + max ((1 + 1 + 0) + 0) 0)))
def bK5 (Bgc : Nat) : Nat := 1 + Band3.GetAcctFast.pGetAcct + (1 + 0 + (max bInsO (bGcO Bgc) + bTailO))
def bK4 (Bgc : Nat) : Nat :=
  1 + 0 + (1 + 4 + ((1 + 0 + 0) + (0 + ((1 + 19327352863 + 0) + (0 + bK5 Bgc)))))
def bK3 (Bgc : Nat) : Nat := 1 + Band3.GetAcctFast.pExtCodeOf +
  (max (1 + Band3.GetAcctFast.pIsAcctAlive + max (0 + ((1 + 1 + 0) + 0)) 0) 0 + bK4 Bgc)
def bK2 (Bgc : Nat) : Nat := max ((1 + 180388626655 + 0) + 0) 0 + (1 + Band3.GetAcctFast.pCalcDelegCost +
  (max ((1 + 0 + 0) + ((1 + 180388626655 + 0) + 0)) 0 + bK3 Bgc))
def bK1 (Bgc : Nat) : Nat :=
  1 + 42 + (1 + 44023414833 + (max 0 0 + (max 0 0 + (1 + 0 + ((1 + 0 + 0) + bK2 Bgc)))))
def bK0 (Bgc : Nat) : Nat := 1 + 0 + (max 0 0 + bK1 Bgc)
def bBodyO (Bgc : Nat) : Nat :=
  1 + 0 + (1 + 0 + (1 + 9 + (1 + 0 + (1 + 0 + (1 + 0 + (1 + 0 + (1 + 0 + bK0 Bgc)))))))

section proof
variable {Γ0 : Gam} {s0 : State σ} {p0 : Ptrs} {fs : List Frame} {e c : BitVec 64}
  {rest : List Frame}
variable [Fact (ChainOf s0 fs)] [Fact (Phi s0 ≤ 30000002)]

local notation "KC" => KCall Γ0 s0 p0 fs

/-- A pure `sat_word` declaration on a `KCall` state with known locals. -/
theorem hoc_satw {Q : Option (PanSemResultExact 64) → State σ → Prop} (hQ : PostOK Γ0 s0 p0 fs Q)
    {rn x : MlS} {k : ProgHOL 64} {d : Nat} {Bk : Nat} {u0 : State σ} (hu : KC [] d u0)
    {xs : List (MlS × ValueHOL 64)} (hL : LocsAre u0.locals xs) {a0 a1 a2 a3 : BitVec 64}
    (hx : xs.lookup x = some (wv [a0, a1, a2, a3]))
    (hk : ∀ u1 : State σ, KC [] d u1 → u1.memory = u0.memory →
      LocsAre u1.locals ((rn, .val (.word (Struct.satWordF a0 a1 a2 a3))) :: xs) →
      HC σ guestCtx (fun t => t = u1) k Q Bk) :
    HC σ guestCtx (fun t => t = u0) (.decCall rn .one (nm "sat_word") [lv x] k) Q (1 + 0 + Bk) := by
  refine hcq_pure (hcf := Walk.hFind23_cost (B := 0) (by decide_cbv)) hQ (Struct.pure_sat_word guestCtx_code)
    fun vs hvs callee v st hm hg hd hbe hR _ => ?_
  rw [evs_cons (la_ev hL hx) evs_nil] at hvs
  cases hvs
  rw [hR a0 a1 a2 a3 rfl]
  exact hk _ (kcall_congr hu hm hg hd hbe) hm
    (la_set (s := { st with locals := u0.locals }) hL _ _)

/-- **`ocGc`**: the four `sat_word`s and `generic_call`. -/
theorem hoc_gc (hP : PreHyps σ) {Bgc : Nat} (hcg : GcC σ Bgc) (hfs : fs = (e, c) :: rest) (ha0 : act s0 = 1) {d : Nat}
    {u0 : State σ} (hu : KC [] d u0) {xs : List (MlS × ValueHOL 64)} (hL : LocsAre u0.locals xs)
    {a0 a1 a2 a3 b0 b1 b2 b3 o0 o1 o2 o3 z0 z1 z2 z3 M0 M1 R MSG CA C0 C1 D0 D1 D2 N : BitVec 64}
    {vval : ValueHOL 64}
    (l1 : xs.lookup (nm "in_start") = some (wv [a0, a1, a2, a3]))
    (l2 : xs.lookup (nm "in_size") = some (wv [b0, b1, b2, b3]))
    (l3 : xs.lookup (nm "out_start") = some (wv [o0, o1, o2, o3]))
    (l4 : xs.lookup (nm "out_size") = some (wv [z0, z1, z2, z3]))
    (l5 : xs.lookup (nm "mcg") = some (wv [M0, M1]))
    (l6 : xs.lookup (nm "reservoir") = some (.val (.word R)))
    (l7 : xs.lookup (nm "value") = some vval)
    (l8 : xs.lookup (nm "msg") = some (.val (.word MSG)))
    (l9 : xs.lookup (nm "to") = some (.val (.word (e + BitVec.ofNat 64 240))))
    (l10 : xs.lookup (nm "code_address") = some (.val (.word CA)))
    (l11 : xs.lookup (nm "code") = some (wv [C0, C1]))
    (l12 : xs.lookup (nm "dl") = some (wv [D0, D1, D2]))
    (l13 : xs.lookup (nm "new_account_charged") = some (.val (.word N)))
    (h112 : fld u0.memory e 112 = MSG)
    (hsp : (fld u0.memory e 16).toNat < (fld u0.memory e 232).toNat)
    (hout : Struct.isZeroF z0 z1 z2 z3 = 0 → (Struct.satWordF o0 o1 o2 o3).toNat +
      (Struct.satWordF z0 z1 z2 z3).toNat ≤ (fld u0.memory e 32).toNat)
    (hin : Struct.isZeroF b0 b1 b2 b3 = 0 → (Struct.satWordF a0 a1 a2 a3).toNat +
      (Struct.satWordF b0 b1 b2 b3).toNat ≤ (fld u0.memory e 32).toNat)
    (hcn : C1.toNat + 63 < 2 ^ 64) (hd : M1.toNat + 3 ≤ d) :
    HC σ guestCtx (fun t => t = u0) ocGc (QJ Γ0 s0) (bGcO Bgc) := by
  unfold bGcO
  have hQ := postOK_qj (Γ0 := Γ0) (p0 := p0) (fs := fs) ha0
  unfold ocGc
  refine hoc_satw hQ hu hL l1 fun u1 hu1 hm1 hL1 => ?_
  refine hoc_satw hQ hu1 hL1 (by rw [List.lookup]; exact l2) fun u2 hu2 hm2 hL2 => ?_
  refine hoc_satw hQ hu2 hL2 (by rw [List.lookup, List.lookup]; exact l3) fun u3 hu3 hm3 hL3 => ?_
  refine hoc_satw hQ hu3 hL3 (by rw [List.lookup, List.lookup, List.lookup]; exact l4)
    fun u4 hu4 hm4 hL4 => ?_
  have hm : u4.memory = u0.memory := hm4.trans (hm3.trans (hm2.trans hm1))
  set IS := Struct.satWordF a0 a1 a2 a3
  set ISZ := Struct.satWordF b0 b1 b2 b3
  set OS := Struct.satWordF o0 o1 o2 o3
  set OSZ := Struct.satWordF z0 z1 z2 z3
  have g : ∀ {x : MlS} {v : ValueHOL 64}, xs.lookup x = some v → x ≠ nm "is" → x ≠ nm "isz" →
      x ≠ nm "os" → x ≠ nm "osz" → u4.locals.lookup x = some v := by
    intro x v hx h1 h2 h3 h4
    refine hL4 x v ?_
    have e1 : (x == nm "osz") = false := by simpa using h4
    have e2 : (x == nm "os") = false := by simpa using h3
    have e3 : (x == nm "isz") = false := by simpa using h2
    have e4 : (x == nm "is") = false := by simpa using h1
    simp only [List.lookup, e1, e2, e3, e4]
    exact hx
  refine hcq_gc hP hfs hu4 (hcg := hcg) (gas := M1) (res := R) (value := vval) (tgt := e + BitVec.ofNat 64 240)
    (ca := CA) (tr := BitVec.ofNat 64 1) (st := BitVec.ofNat 64 0) (is := IS) (isz := ISZ) (os := OS)
    (osz := OSZ) (code := C0) (cn := C1) (dp := D0) (nac := N) ?_ ?_ ?_ ?_ hcn (by omega)
  · intro vs hvs
    obtain ⟨x1, r1, rfl, h1, hr1⟩ := evs_cons_inv hvs
    obtain ⟨x2, r2, rfl, h2, hr2⟩ := evs_cons_inv hr1
    obtain ⟨x3, r3, rfl, h3, hr3⟩ := evs_cons_inv hr2
    obtain ⟨x4, r4, rfl, h4, hr4⟩ := evs_cons_inv hr3
    rw [Struct.ev_wv_word (g l5 (by decide) (by decide) (by decide) (by decide)) (i := 1) (by simp)]
      at h1
    cases h1
    rw [ev_lv, g l6 (by decide) (by decide) (by decide) (by decide)] at h2
    cases h2
    rw [ev_lv, g l7 (by decide) (by decide) (by decide) (by decide)] at h3
    cases h3
    obtain ⟨w, hw, -, rfl⟩ := ev_load_one h4
    rw [ev_add2 (by rw [ev_lv, g l8 (by decide) (by decide) (by decide) (by decide)]) (ev_cw _ 32)]
      at hw
    cases hw
    have e9 : ev u4 (lv (nm "to")) = some (.val (.word (e + BitVec.ofNat 64 240))) := by
      rw [ev_lv, g l9 (by decide) (by decide) (by decide) (by decide)]
    have e10 : ev u4 (lv (nm "code_address")) = some (.val (.word CA)) := by
      rw [ev_lv, g l10 (by decide) (by decide) (by decide) (by decide)]
    have eC0 := Struct.ev_wv_word (g l11 (by decide) (by decide) (by decide) (by decide)) (i := 0)
      (by simp)
    have eC1 := Struct.ev_wv_word (g l11 (by decide) (by decide) (by decide) (by decide)) (i := 1)
      (by simp)
    have eD0 := Struct.ev_wv_word (g l12 (by decide) (by decide) (by decide) (by decide)) (i := 0)
      (by simp)
    have e13 : ev u4 (lv (nm "new_account_charged")) = some (.val (.word N)) := by
      rw [ev_lv, g l13 (by decide) (by decide) (by decide) (by decide)]
    have eIs : ev u4 (lv (nm "is")) = some (.val (.word IS)) := la_ev hL4 rfl
    have eIsz : ev u4 (lv (nm "isz")) = some (.val (.word ISZ)) := la_ev hL4 rfl
    have eOs : ev u4 (lv (nm "os")) = some (.val (.word OS)) := la_ev hL4 rfl
    have eOsz : ev u4 (lv (nm "osz")) = some (.val (.word OSZ)) := la_ev hL4 rfl
    rw [evs_cons e9 (evs_cons e10 (evs_cons (ev_cw _ 1) (evs_cons (ev_cw _ 0) (evs_cons eIs
      (evs_cons eIsz (evs_cons eOs (evs_cons eOsz (evs_cons eC0 (evs_cons eC1 (evs_cons eD0
      (evs_cons e13 evs_nil)))))))))))] at hr4
    cases hr4
    refine ⟨rd u4.memory (MSG + BitVec.ofNat 64 32), ?_, fun Γ1 p1 hrun hch hE =>
      ⟨?_, addr_bufOK hfs hrun hch⟩⟩
    · rw [mem_rd u4.memory (MSG + BitVec.ofNat 64 32)]
      rfl
    · have hgp := (hE.1 p1 hrun.2.1 (e, c) (by rw [hfs]; exact List.mem_cons_self ..)).2.1 32
        (by simp [msgXOffs])
      have hmsg : msgOf u4.memory (e, c) = MSG := by
        show fld u4.memory e 112 = MSG
        rw [hm]; exact h112
      rw [hmsg] at hgp
      exact hgp
  · show (fld u4.memory e 16).toNat < (fld u4.memory e 232).toNat
    rw [hm]; exact hsp
  · by_cases hz : Struct.isZeroF z0 z1 z2 z3 = 0
    · right
      show _ ≤ (fld u4.memory e 32).toNat
      rw [hm]; exact hout hz
    · left
      exact satW_zero_of hz
  · -- eon: `in_size < 2^32`
    by_cases hz : Struct.isZeroF b0 b1 b2 b3 = 0
    · have h1 := hin hz
      have h2 := (gk_memlen32 hfs (kcall_gk hu)).2
      omega
    · show (Struct.satWordF b0 b1 b2 b3).toNat < 2 ^ 32
      rw [satW_zero_of hz]; decide

/-- **The insufficient-balance branch.** -/
theorem hoc_ins (hfs : fs = (e, c) :: rest) (ha0 : act s0 = 1) {d : Nat} {u0 : State σ}
    (hu : KC [] d u0) {xs : List (MlS × ValueHOL 64)} (hL : LocsAre u0.locals xs)
    {M0 M1 : BitVec 64} (l5 : xs.lookup (nm "mcg") = some (wv [M0, M1]))
    (hd : M1.toNat + 1 ≤ d) :
    HC σ guestCtx (fun t => t = u0) ocIns (QJ Γ0 s0) (bInsO) := by
  unfold bInsO
  have hQ := postOK_qj (Γ0 := Γ0) (p0 := p0) (fs := fs) ha0
  unfold ocIns
  refine hcq_tabC (hcf := Walk.hFind23_cost (B := 9663676433) (by decide_cbv)) hfs hQ.toC (fun g h => h) spC_mem sp_fpC callE_sp hu
    (fun vs hvs Γ1 p1 _ _ _ _ => argsOK_any (by simp [spSgC]) (by rw [evs_len hvs]; rfl))
    fun st1 hk1 _ _ => ?_
  refine hc_dec fun s _ hs v _ _ => ?_
  subst s
  refine hc_conseq (Q := QJ Γ0 s0) ?_ (fun _ _ h => h) (fun r t _ _ hq => hQ.loc r t _ hq)
  have hL1 := la_set (s := { st1 with locals := u0.locals }) hL (nm "empty") v
  refine hcq_sd (hcf := Walk.hFind23_cost (B := 9663676433) (by decide_cbv)) hfs hQ.toC (kcall_congr (t := setVarHOLFinite (nm "empty") v { st1 with locals := u0.locals }) hk1 rfl rfl rfl rfl) fun st2 hk2 => ?_
  refine hcq_st64 (hcs := Walk.cost_guest_costAH23 (B := 0) (by decide_cbv)) hfs (y := M1) (kcall_loc hk2 _) ?_ hd fun st3 hk3 hl3 => ?_
  · intro v' hv'
    obtain ⟨w, rfl⟩ := ev_op_word hv'
    obtain ⟨y, z, hy, hz, rfl⟩ := ev_add2_inv hv'
    obtain ⟨hy', -⟩ := ev_gLoad_eq (gk_gword hfs (kcall_gk (kcall_loc hk2 _))) hy
    cases hy'
    rw [Struct.ev_wv_word (x := nm "mcg") (ws := [M0, M1]) (i := 1) ?_ (by simp)] at hz
    · cases hz
      rfl
    · exact hL1 _ _ (lk_cons_ne (by decide) l5)
  refine hcq_st (hcs := Walk.cost_guest_costAH23 (B := 0) (by decide_cbv)) hfs (j := 9) rfl (by simp [evDriverSlots]) (by decide) (by decide) (by decide) hk3
    (fun v' hv' => ev_op_word hv') fun x st4 hk4 _ _ => ?_
  have hd1 : 1 ≤ d - M1.toNat := by omega
  unfold ocCredit
  refine hc_ite (hc_pre (hc_unseq (hcq_credit (hcf := Walk.hFind23_cost (B := 1) (by decide_cbv)) hfs hQ.toC hk4 hd1 fun st5 hk5 =>
      hc_skip fun t _ ht => Or.inl ⟨rfl, ?_⟩)) fun s _ h => h.1)
    (hc_skip fun t _ ⟨ht, _⟩ => Or.inl ⟨rfl, ?_⟩)
  · rw [ht]; exact kf1_of_kcall (kcall_loc hk5 _) hd1
  · rw [ht]; exact kf1_of_kcall hk4 hd1

/-- **`ocK5`**: `get_account`, `u256_lt`, `started = 0`, both branches, the tail. -/
theorem hoc_k5 (hP : PreHyps σ) {Bgc : Nat} (hcg : GcC σ Bgc) (hfs : fs = (e, c) :: rest) (ha0 : act s0 = 1) {d : Nat}
    {u0 : State σ} (hu : KC [] d u0) {xs : List (MlS × ValueHOL 64)} (hL : LocsAre u0.locals xs)
    {a0 a1 a2 a3 b0 b1 b2 b3 o0 o1 o2 o3 z0 z1 z2 z3 M0 M1 R MSG CA C0 C1 D0 D1 D2 N : BitVec 64}
    {vval : ValueHOL 64}
    (l1 : xs.lookup (nm "in_start") = some (wv [a0, a1, a2, a3]))
    (l2 : xs.lookup (nm "in_size") = some (wv [b0, b1, b2, b3]))
    (l3 : xs.lookup (nm "out_start") = some (wv [o0, o1, o2, o3]))
    (l4 : xs.lookup (nm "out_size") = some (wv [z0, z1, z2, z3]))
    (l5 : xs.lookup (nm "mcg") = some (wv [M0, M1]))
    (l6 : xs.lookup (nm "reservoir") = some (.val (.word R)))
    (l7 : xs.lookup (nm "value") = some vval)
    (l8 : xs.lookup (nm "msg") = some (.val (.word MSG)))
    (l9 : xs.lookup (nm "to") = some (.val (.word (e + BitVec.ofNat 64 240))))
    (l10 : xs.lookup (nm "code_address") = some (.val (.word CA)))
    (l11 : xs.lookup (nm "code") = some (wv [C0, C1]))
    (l12 : xs.lookup (nm "dl") = some (wv [D0, D1, D2]))
    (l13 : xs.lookup (nm "new_account_charged") = some (.val (.word N)))
    (h112 : fld u0.memory e 112 = MSG)
    (hsp : (fld u0.memory e 16).toNat < (fld u0.memory e 232).toNat)
    (hout : Struct.isZeroF z0 z1 z2 z3 = 0 → (Struct.satWordF o0 o1 o2 o3).toNat +
      (Struct.satWordF z0 z1 z2 z3).toNat ≤ (fld u0.memory e 32).toNat)
    (hin : Struct.isZeroF b0 b1 b2 b3 = 0 → (Struct.satWordF a0 a1 a2 a3).toNat +
      (Struct.satWordF b0 b1 b2 b3).toNat ≤ (fld u0.memory e 32).toNat)
    (hcn : C1.toNat + 63 < 2 ^ 64) (hd : M1.toNat + 3 ≤ d) :
    HC σ guestCtx (fun t => t = u0) ocK5 (QCall Γ0 s0) (bK5 Bgc) := by
  unfold bK5
  unfold ocK5
  refine hcq_tab (hcf := Band3.GetAcctFast.get_account_cost) hfs ha0 (fun g h => h) ga_mem ga_fp callE_ga (funSpec_true _) hu ?_
    fun vs hvs callee v st hk1 hkE hk112 _ _ => ?_
  · intro vs hvs Γ1 p1 hrun hch hE _
    obtain ⟨x1, r1, rfl, h1, hr1⟩ := evs_cons_inv hvs
    have := evs_zero hr1
    subst this
    obtain ⟨w, hw, -, rfl⟩ := ev_load_one h1
    rw [ev_add2 (la_ev hL l8) (ev_cw _ 32)] at hw
    cases hw
    refine ⟨rfl, fun i pt v hpt hv => ?_⟩
    rcases i with _ | i
    · simp only [gaSg, List.getElem?_cons_zero, Option.some.injEq] at hpt hv
      subst hpt; subst hv
      refine ⟨rd u0.memory (MSG + BitVec.ofNat 64 32),
        by rw [mem_rd u0.memory (MSG + BitVec.ofNat 64 32)]; rfl, ?_⟩
      have hgp := (hE.1 p1 hrun.2.1 (e, c) (by rw [hfs]; exact List.mem_cons_self ..)).2.1 32
        (by simp [msgXOffs])
      have hmsg : msgOf u0.memory (e, c) = MSG := h112
      rw [hmsg] at hgp
      exact hgp
    · simp [gaSg] at hpt
  have hL1 := la_set (s := { st with locals := u0.locals }) hL (nm "sender") v
  refine hcq_tab (hcf := Walk.hFind23_cost (B := 0) (by decide_cbv)) hfs ha0 (fun g h => h) ultC_mem ult_fpC callE_ult (funSpec_true _)
    (kcall_congr hk1 rfl rfl rfl rfl) (fun vs hvs Γ1 p1 _ _ _ _ =>
      argsOK_any (by simp [ultSgC]) (by rw [evs_len hvs]; rfl))
    fun vs2 hvs2 callee2 v2 st2 hk2 hkE2 hk112' _ _ => ?_
  have hL2 := la_set (s := { st2 with locals := (setVarHOLFinite (nm "sender") v
    { st with locals := u0.locals }).locals }) hL1 (nm "insufficient") v2
  refine hc_dec fun s _ hs v3 hv3 _ => ?_
  subst s
  rw [ev_cw] at hv3
  cases hv3
  refine hc_conseq (Q := QCall Γ0 s0) ?_ (fun _ _ h => h)
    (fun r t _ _ hq => qcall_loc hq _)
  have hL3 := la_set hL2 (nm "started") (.val (.word (BitVec.ofNat 64 0)))
  have hk3 := kcall_congr (t := setVarHOLFinite (nm "started") (.val (.word (BitVec.ofNat 64 0)))
    (setVarHOLFinite (nm "insufficient") v2 { st2 with locals := (setVarHOLFinite (nm "sender") v
      { st with locals := u0.locals }).locals })) hk2 rfl rfl rfl rfl
  -- the slot facts at the branch point
  have k2 : ∀ j ∈ evProtSlots, fld st2.memory e (8 * j) = fld u0.memory e (8 * j) := fun j hj =>
    (hkE2 j hj (fun h => by simp [evKs] at h)).trans (hkE j hj (by rw [evKs_ga]; simp))
  have h16 : fld st2.memory e 16 = fld u0.memory e 16 := k2 2 (by simp [evProtSlots])
  have h232 : fld st2.memory e 232 = fld u0.memory e 232 := k2 29 (by simp [evProtSlots])
  have h32 : fld st2.memory e 32 = fld u0.memory e 32 := k2 4 (by simp [evProtSlots])
  refine hc_seq (R := QJ Γ0 s0) (hc_ite ?_ ?_)
    (fun r t _ hr _ h => h.elim (fun h' => absurd h'.1 hr) (fun h' => h'.2)) ?_
  · refine hc_pre (hoc_ins hfs ha0 hk3 hL3
      (lk_cons3 l5 (by decide) (by decide) (by decide)) (by omega)) fun t _ h => h.1
  · refine hc_pre (hoc_gc hP hcg hfs ha0 hk3 hL3
      (lk_cons3 l1 (by decide) (by decide) (by decide)) (lk_cons3 l2 (by decide) (by decide) (by decide))
      (lk_cons3 l3 (by decide) (by decide) (by decide)) (lk_cons3 l4 (by decide) (by decide) (by decide))
      (lk_cons3 l5 (by decide) (by decide) (by decide)) (lk_cons3 l6 (by decide) (by decide) (by decide))
      (lk_cons3 l7 (by decide) (by decide) (by decide)) (lk_cons3 l8 (by decide) (by decide) (by decide))
      (lk_cons3 l9 (by decide) (by decide) (by decide)) (lk_cons3 l10 (by decide) (by decide) (by decide))
      (lk_cons3 l11 (by decide) (by decide) (by decide)) (lk_cons3 l12 (by decide) (by decide) (by decide))
      (lk_cons3 l13 (by decide) (by decide) (by decide))
      (by show fld st2.memory e 112 = MSG; exact hk112'.trans (hk112.trans h112))
      (by show (fld st2.memory e 16).toNat < (fld st2.memory e 232).toNat; rw [h16, h232]; exact hsp)
      (fun hz => by show _ ≤ (fld st2.memory e 32).toNat; rw [h32]; exact hout hz)
      (fun hz => by show _ ≤ (fld st2.memory e 32).toNat; rw [h32]; exact hin hz) hcn hd)
      fun t _ h => h.1
  · refine hc_pt fun t hJ => ?_
    rcases hJ with ⟨-, hkf⟩ | ⟨h', -⟩
    · exact hcq_tail (Walk.hFind23_cost (B := 0) (by decide_cbv)) (Walk.cost_guest_costAH23 (B := 0) (by decide_cbv)) hkf
    · exact absurd rfl h'

/-- **`ocK4`**. -/
theorem hoc_k4 (hP : PreHyps σ) {Bgc : Nat} (hcg : GcC σ Bgc) (hfs : fs = (e, c) :: rest) (hPh : Phi s0 < 2 ^ 64)
    (ha0 : act s0 = 1) {d : Nat} {u0 : State σ} (hu : KC [] d u0) {xs : List (MlS × ValueHOL 64)}
    (hL : LocsAre u0.locals xs)
    {g0 g1 g2 g3 v0 v1 v2 v3 X0 X1 a0 a1 a2 a3 b0 b1 b2 b3 o0 o1 o2 o3 z0 z1 z2 z3 MSG CA C0 C1
      D0 D1 D2 N cur : BitVec 64}
    (lg : xs.lookup (nm "gasv") = some (wv [g0, g1, g2, g3]))
    (lv7 : xs.lookup (nm "value") = some (wv [v0, v1, v2, v3]))
    (lx : xs.lookup (nm "x") = some (wv [X0, X1]))
    (l1 : xs.lookup (nm "in_start") = some (wv [a0, a1, a2, a3]))
    (l2 : xs.lookup (nm "in_size") = some (wv [b0, b1, b2, b3]))
    (l3 : xs.lookup (nm "out_start") = some (wv [o0, o1, o2, o3]))
    (l4 : xs.lookup (nm "out_size") = some (wv [z0, z1, z2, z3]))
    (l8 : xs.lookup (nm "msg") = some (.val (.word MSG)))
    (l9 : xs.lookup (nm "to") = some (.val (.word (e + BitVec.ofNat 64 240))))
    (l10 : xs.lookup (nm "code_address") = some (.val (.word CA)))
    (l11 : xs.lookup (nm "code") = some (wv [C0, C1]))
    (l12 : xs.lookup (nm "dl") = some (wv [D0, D1, D2]))
    (l13 : xs.lookup (nm "new_account_charged") = some (.val (.word N)))
    (h112 : fld u0.memory e 112 = MSG)
    (hsp : (fld u0.memory e 16).toNat < (fld u0.memory e 232).toNat)
    (hcur : fld u0.memory e 32 = cur) (hX32 : X1.toNat % 32 = 0)
    (hXb : cur.toNat + X1.toNat < 2 ^ 37)
    (hout : Struct.isZeroF z0 z1 z2 z3 = 0 → (Struct.satWordF o0 o1 o2 o3).toNat +
      (Struct.satWordF z0 z1 z2 z3).toNat ≤ cur.toNat + X1.toNat)
    (hin : Struct.isZeroF b0 b1 b2 b3 = 0 → (Struct.satWordF a0 a1 a2 a3).toNat +
      (Struct.satWordF b0 b1 b2 b3).toNat ≤ cur.toNat + X1.toNat)
    (hcn : C1.toNat + 63 < 2 ^ 64) (hd : (mcgSt v0 v1 v2 v3).toNat + 3 ≤ d) :
    HC σ guestCtx (fun t => t = u0) ocK4 (QCall Γ0 s0) (bK4 Bgc) := by
  unfold bK4
  have hQ := postOK_qc (Γ0 := Γ0) (p0 := p0) (fs := fs) ha0
  unfold ocK4
  -- `gw = sat_word(gasv)`
  refine hoc_satw hQ hu hL lg fun u1 hu1 hm1 hL1 => ?_
  set GW := Struct.satWordF g0 g1 g2 g3
  -- `mcg = calculate_message_call_gas(value, gw, GAS, 0, 0)`
  refine hcq_pure (hcf := Walk.hFind23_cost (B := 4) (by decide_cbv)) hQ (pure_mcg guestCtx_code) fun vs hvs callee v st2 hm2 hg2 hd2 hb2 hR2 hsh2 => ?_
  obtain ⟨x1, r1, rfl, h1, hr1⟩ := evs_cons_inv hvs
  obtain ⟨x2, r2, rfl, h2, hr2⟩ := evs_cons_inv hr1
  obtain ⟨x3, r3, rfl, h3, hr3⟩ := evs_cons_inv hr2
  rw [la_ev hL1 (lk_cons_ne (by decide) lv7)] at h1
  cases h1
  rw [la_ev hL1 rfl] at h2
  cases h2
  obtain ⟨h3', -⟩ := ev_gLoad_eq (gk_gword hfs (kcall_gk hu1)) h3
  subst h3'
  rw [evs_cons (ev_cw _ 0) (evs_cons (ev_cw _ 0) evs_nil)] at hr3
  cases hr3
  obtain ⟨M0, M1, rfl, hM⟩ := hR2 v0 v1 v2 v3 GW _ rfl
  have hu2 : KC [] d (setVarHOLFinite (nm "mcg") (wv [M0, M1]) { st2 with locals := u1.locals }) :=
    kcall_congr hu1 hm2 hg2 hd2 hb2
  have hL2 := la_set (s := { st2 with locals := u1.locals }) hL1 (nm "mcg") (wv [M0, M1])
  have hm2' : st2.memory = u0.memory := hm2.trans hm1
  -- `charge_gas(mcg.0)`
  refine hcq_charge (hcf := Walk.hFind23_cost (B := 0) (by decide_cbv)) hfs hPh hQ.toC (a := M0) hu2
    (Struct.ev_wv_word (hL2 (nm "mcg") (wv [M0, M1]) rfl) (i := 0) (by simp)) fun st3 hk3 _ _ hm3 _ => ?_
  -- `st ev + 184, …`
  refine hcq_st (hcs := Walk.cost_guest_costAH23 (B := 0) (by decide_cbv)) hfs (j := 23) rfl (by simp [evDriverSlots]) (by decide) (by decide) (by decide)
    (kcall_loc hk3 _) (fun v' hv' => ev_op_word hv') fun x4 st4 hk4 hm4 hl4 => ?_
  have k3 : ∀ k, k < 2 ^ 64 → k ≠ 64 → k ≠ 184 → fld st3.memory e k = fld u0.memory e k :=
    fun k hk h64 h184 => by
      rw [hm3]
      show fld (chargeMem st2.memory e M0) e k = _
      rw [fld_chargeK _ _ _ hk h64 h184, hm2']
  have k4 : ∀ k, k < 2 ^ 64 → k ≠ 64 → k ≠ 184 → fld st4.memory e k = fld u0.memory e k :=
    fun k hk h64 h184 => by
      rw [hm4]
      show fld (upd st3.memory (e + BitVec.ofNat 64 184) x4) e k = _
      rw [fld_upd_ne _ (off_ne e hk (by decide) h184)]
      exact k3 k hk h64 h184
  -- `extend_memory(x.1)`
  unfold ocK4b
  have hL4 : LocsAre st4.locals ((nm "mcg", wv [M0, M1]) :: (nm "gw", .val (.word GW)) :: xs) := by
    rw [hl4]; exact hL2
  refine hcq_emX (hcf := Walk.hFind23_cost (B := 19327352863) (by decide_cbv)) hfs hk4 (X := X1)
    (Struct.ev_wv_word (hL4 _ _ (lk_cons_ne (by decide) (lk_cons_ne (by decide) lx))) (i := 1)
      (by simp)) hX32 (by rw [k4 32 (by decide) (by decide) (by decide), hcur]; omega)
    fun st5 hk5 hlen5 hkeep5 h112' => ?_
  have hm16 : fld st5.memory e 16 = fld u0.memory e 16 := by
    rw [show (16 : Nat) = 8 * 2 from rfl, hkeep5 2 (by simp [evProtSlots]) (by decide)]
    exact k4 16 (by decide) (by decide) (by decide)
  have hm232 : fld st5.memory e 232 = fld u0.memory e 232 := by
    rw [show (232 : Nat) = 8 * 29 from rfl, hkeep5 29 (by simp [evProtSlots]) (by decide)]
    exact k4 232 (by decide) (by decide) (by decide)
  have hm112 : fld st5.memory e 112 = MSG := by
    rw [h112', k4 112 (by decide) (by decide) (by decide), h112]
  have hm32 : (fld st5.memory e 32).toNat = cur.toNat + X1.toNat := by
    rw [hlen5, k4 32 (by decide) (by decide) (by decide), hcur]
  -- `reservoir = EV 72`
  refine hc_dec fun s _ hs vr hvr _ => ?_
  subst s
  obtain ⟨hvr', -⟩ := ev_gLoad_eq (gk_gword hfs (kcall_gk (kcall_loc hk5 st4.locals))) hvr
  subst hvr'
  refine hc_conseq (Q := QCall Γ0 s0) ?_ (fun _ _ h => h) (fun r t _ _ hq => qcall_loc hq _)
  set R := fld st5.memory e 72
  have hL5 := la_set (s := { st5 with locals := st4.locals }) hL4 (nm "reservoir") (.val (.word R))
  -- `st ev + 72, 0`
  refine hcq_st (hcs := Walk.cost_guest_costAH23 (B := 0) (by decide_cbv)) hfs (j := 9) rfl (by simp [evDriverSlots]) (by decide) (by decide) (by decide)
    (kcall_loc hk5 _) (fun v' hv' => by rw [ev_cw] at hv'; exact ⟨_, (Option.some.inj hv').symm⟩)
    fun x6 st6 hk6 hm6 hl6 => ?_
  have k6 : ∀ k, k < 2 ^ 64 → k ≠ 72 → fld st6.memory e k = fld st5.memory e k :=
    fun k hk h72 => by
      rw [hm6]
      show fld (upd st5.memory (e + BitVec.ofNat 64 72) x6) e k = _
      rw [fld_upd_ne _ (off_ne e hk (by decide) h72)]
  have hL6 : LocsAre st6.locals ((nm "reservoir", .val (.word R)) :: (nm "mcg", wv [M0, M1]) ::
      (nm "gw", .val (.word GW)) :: xs) := by rw [hl6]; exact hL5
  refine hoc_k5 hP hcg hfs ha0 hk6 hL6 (lk_cons3 l1 (by decide) (by decide) (by decide))
    (lk_cons3 l2 (by decide) (by decide) (by decide)) (lk_cons3 l3 (by decide) (by decide) (by decide))
    (lk_cons3 l4 (by decide) (by decide) (by decide)) (lk_cons_ne (by decide) rfl) rfl
    (lk_cons3 lv7 (by decide) (by decide) (by decide)) (lk_cons3 l8 (by decide) (by decide) (by decide))
    (lk_cons3 l9 (by decide) (by decide) (by decide)) (lk_cons3 l10 (by decide) (by decide) (by decide))
    (lk_cons3 l11 (by decide) (by decide) (by decide)) (lk_cons3 l12 (by decide) (by decide) (by decide))
    (lk_cons3 l13 (by decide) (by decide) (by decide))
    (by rw [k6 112 (by decide) (by decide)]; exact hm112)
    (by rw [k6 16 (by decide) (by decide), k6 232 (by decide) (by decide), hm16, hm232]; exact hsp)
    (fun hz => by rw [k6 32 (by decide) (by decide), hm32]; exact hout hz)
    (fun hz => by rw [k6 32 (by decide) (by decide), hm32]; exact hin hz) hcn
    (by have := hM; omega)

/-- **`ocK3`**. -/
theorem hoc_k3 (hP : PreHyps σ) (hCH : CallHyps σ) {Bgc : Nat} (hcg : GcC σ Bgc) (hfs : fs = (e, c) :: rest)
    (hPh : Phi s0 < 2 ^ 64) (ha0 : act s0 = 1) {d : Nat} {u0 : State σ} {CA : BitVec 64}
    (hu : KC [CA] d u0) {xs : List (MlS × ValueHOL 64)} (hL : LocsAre u0.locals xs)
    {g0 g1 g2 g3 v0 v1 v2 v3 X0 X1 a0 a1 a2 a3 b0 b1 b2 b3 o0 o1 o2 o3 z0 z1 z2 z3 MSG
      D0 D1 D2 cur : BitVec 64}
    (hfr : xs.lookup (nm "alive") = none)
    (lg : xs.lookup (nm "gasv") = some (wv [g0, g1, g2, g3]))
    (lv7 : xs.lookup (nm "value") = some (wv [v0, v1, v2, v3]))
    (lx : xs.lookup (nm "x") = some (wv [X0, X1]))
    (l1 : xs.lookup (nm "in_start") = some (wv [a0, a1, a2, a3]))
    (l2 : xs.lookup (nm "in_size") = some (wv [b0, b1, b2, b3]))
    (l3 : xs.lookup (nm "out_start") = some (wv [o0, o1, o2, o3]))
    (l4 : xs.lookup (nm "out_size") = some (wv [z0, z1, z2, z3]))
    (l8 : xs.lookup (nm "msg") = some (.val (.word MSG)))
    (l9 : xs.lookup (nm "to") = some (.val (.word (e + BitVec.ofNat 64 240))))
    (l10 : xs.lookup (nm "code_address") = some (.val (.word CA)))
    (l12 : xs.lookup (nm "dl") = some (wv [D0, D1, D2]))
    (h112 : fld u0.memory e 112 = MSG)
    (hsp : (fld u0.memory e 16).toNat < (fld u0.memory e 232).toNat)
    (hcur : fld u0.memory e 32 = cur) (hX32 : X1.toNat % 32 = 0)
    (hXb : cur.toNat + X1.toNat < 2 ^ 37)
    (hout : Struct.isZeroF z0 z1 z2 z3 = 0 → (Struct.satWordF o0 o1 o2 o3).toNat +
      (Struct.satWordF z0 z1 z2 z3).toNat ≤ cur.toNat + X1.toNat)
    (hin : Struct.isZeroF b0 b1 b2 b3 = 0 → (Struct.satWordF a0 a1 a2 a3).toNat +
      (Struct.satWordF b0 b1 b2 b3).toNat ≤ cur.toNat + X1.toNat)
    (hd : (mcgSt v0 v1 v2 v3).toNat + 3 ≤ d) :
    HC σ guestCtx (fun t => t = u0) ocK3 (QCall Γ0 s0) (bK3 Bgc) := by
  unfold bK3
  unfold ocK3
  refine hcq_eco (hcf := Band3.GetAcctFast.ext_code_of_cost) hCH.eco hfs ha0 hu (la_ev hL l10) fun C0 C1 st hk1 hcn hkE hk112 => ?_
  have hL1 := la_set (s := { st with locals := u0.locals }) hL (nm "code") (wv [C0, C1])
  refine hc_dec fun s _ hs v hv _ => ?_
  subst s
  rw [ev_cw] at hv
  cases hv
  refine hc_conseq (Q := QCall Γ0 s0) ?_ (fun _ _ h => h) (fun r t _ _ hq => qcall_loc hq _)
  set u2 := setVarHOLFinite (nm "new_account_charged") (.val (.word (BitVec.ofNat 64 0)))
    (setVarHOLFinite (nm "code") (wv [C0, C1]) { st with locals := u0.locals }) with hu2def
  have hk2 : KC [] d u2 := kcall_congr hk1 rfl rfl rfl rfl
  have hL2 : LocsAre u2.locals ((nm "new_account_charged", .val (.word (BitVec.ofNat 64 0))) ::
      (nm "code", wv [C0, C1]) :: xs) := la_set hL1 _ _
  -- the slots to carry
  have hS : ∀ k ∈ [16, 232, 32, 112], fld u2.memory e k = fld u0.memory e k := by
    intro k hk
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hk
    rcases hk with rfl | rfl | rfl | rfl
    · exact hkE 2 (by simp [evProtSlots])
    · exact hkE 29 (by simp [evProtSlots])
    · exact hkE 4 (by simp [evProtSlots])
    · exact hk112
  let ys := (nm "code", wv [C0, C1]) :: xs
  have hfr' : ys.lookup (nm "alive") = none := lkn_cons (by decide) hfr
  let F : State σ → Prop := fun t => ∃ N : BitVec 64, KC [] d t ∧
    LocsAre t.locals ((nm "new_account_charged", .val (.word N)) :: ys) ∧
    ∀ k ∈ [16, 232, 32, 112], fld t.memory e k = fld u0.memory e k
  refine hc_seq (R := JP Γ0 s0 F) (hc_ite ?_ ?_)
    (fun r t _ hr _ h => h.elim (fun h' => absurd h'.1 hr) (fun h' => h'.2)) ?_
  · -- `alive = is_account_alive(to); if alive == 0 { nac = 1; charge_state_gas(183600) }`
    refine hc_pre (P := fun t => t = u2) ?_ (fun t _ h => h.1)
    unfold ocAlive
    refine hc_decCall (Pre := fun _ _ => True) (FunSpec.and (sumSpecA_relX (tabJL_guestR _ _ _ alive_mem)) alive_fp)
      (Inv.calleeCostP_of_calleeCost Band3.GetAcctFast.is_account_alive_cost)
      (fun _ _ _ _ _ _ => trivial) ?_ ?_
    · intro s _ hs vs hvs callee va st3 ⟨hR, hfk⟩ _ _
      subst s
      obtain ⟨hk3, hkE3, hk3_112⟩ := kcall_tab hfs (fun g h => h) callE_alive hk2
        (fun Γ1 p1 hrun hch _ _ => to_argsOK hfs hL2 (lk_cons_ne (by decide)
          (lk_cons_ne (by decide) l9)) hvs hrun hch) hR (hfk (by simp [Good]) (not_abortive_ret va))
        (by simp [Good]) (not_abortive_ret va)
      have hS3 : ∀ k ∈ [16, 232, 32, 112], fld st3.memory e k = fld u0.memory e k := by
        intro k hk
        rw [← hS k hk]
        simp only [List.mem_cons, List.not_mem_nil, or_false] at hk
        rcases hk with rfl | rfl | rfl | rfl
        · exact hkE3 2 (by simp [evProtSlots]) (by rw [evKs_ga]; simp)
        · exact hkE3 29 (by simp [evProtSlots]) (by rw [evKs_ga]; simp)
        · exact hkE3 4 (by simp [evProtSlots]) (by rw [evKs_ga]; simp)
        · exact hk3_112
      have hLa := la_set (s := { st3 with locals := u2.locals }) hL2 (nm "alive") va
      refine hc_ite ?_ ?_
      · -- `nac = 1; charge_state_gas(183600)`
        refine hc_seq (R := fun ro t => ro = none ∧ t = setVarHOLFinite (nm "new_account_charged")
            (.val (.word (BitVec.ofNat 64 1))) (setVarHOLFinite (nm "alive") va
              { st3 with locals := u2.locals }))
          (hc_cost (hoareG_assign fun t _ ⟨ht, _⟩ w hw _ => by
            subst ht; rw [ev_cw] at hw; cases hw; exact ⟨rfl, rfl⟩) (Walk.cost_guest_costAH23 (B := 0) (by decide_cbv)))
          (fun r t _ hr _ h => absurd h.1 hr) ?_
        refine hc_pre (P := fun t => t = setVarHOLFinite (nm "new_account_charged")
            (.val (.word (BitVec.ofNat 64 1))) (setVarHOLFinite (nm "alive") va
              { st3 with locals := u2.locals })) ?_ (fun t _ h => h.2)
        have hLb := la_set hLa (nm "new_account_charged") (.val (.word (BitVec.ofNat 64 1)))
        refine hc_unseq (hcq_csg (hcf := Walk.hFind23_cost (B := 1) (by decide_cbv)) hfs (Q := fun r t => JP Γ0 s0 F r
            { t with locals := t.locals.resVarEq (nm "alive", u2.locals.lookup (nm "alive")) })
          ⟨fun r t l h => (postOKC_jp (p0 := p0) (fs := fs) ha0 F).locA r
              { t with locals := t.locals.resVarEq (nm "alive", u2.locals.lookup (nm "alive")) }
              (l.resVarEq (nm "alive", u2.locals.lookup (nm "alive"))) h,
            fun r t Bs d' habn hk => (postOKC_jp (p0 := p0) (fs := fs) ha0 F).abn r _ Bs d' habn
              fun hna => kcall_loc (hk hna) _⟩
          (kcall_congr (t := setVarHOLFinite (nm "new_account_charged") (.val (.word (BitVec.ofNat 64 1))) (setVarHOLFinite (nm "alive") va { st3 with locals := u2.locals })) hk3 rfl rfl rfl rfl) (by omega) fun st4 hk4 hkj4 => ?_)
        refine hc_skip fun t _ ht => Or.inl ⟨rfl, BitVec.ofNat 64 1, ?_, ?_, ?_⟩
        · rw [ht]; exact kcall_loc hk4 _
        · rw [ht]
          exact la_shadow (la_res2 hLb (by decide) (lkn_cons (by decide) hfr') _)
        · intro k hk
          rw [ht]
          show fld st4.memory e k = _
          have hk' : k = 16 ∨ k = 232 ∨ k = 32 ∨ k = 112 := by simpa using hk
          rw [hkj4 k (by omega) (by omega) (by omega) (by omega)]
          exact hS3 k hk
      · refine hc_skip fun t _ ⟨ht, _⟩ => Or.inl ⟨rfl, BitVec.ofNat 64 0, ?_, ?_, ?_⟩
        · rw [ht]; exact kcall_loc (kcall_congr hk3 rfl rfl rfl rfl) _
        · rw [ht]; exact la_res hLa (lkn_cons (by decide) hfr') _
        · rw [ht]; exact hS3
    · intro s _ hs vs hvs callee r st3 ⟨hR, hfk⟩ _ habn
      subst s
      refine Or.inr ⟨by simp, (postOK_qc (p0 := p0) (fs := fs) ha0).abn r _ [] d habn
        fun hna => kcall_loc (kcall_tab hfs (fun g h => h) callE_alive hk2
          (fun Γ1 p1 hrun hch _ _ => to_argsOK hfs hL2 (lk_cons_ne (by decide)
            (lk_cons_ne (by decide) l9)) hvs hrun hch) hR (hfk (good_of_abn habn) hna)
          (good_of_abn habn) hna).1 _⟩
  · exact hc_skip fun t _ ⟨ht, _⟩ => Or.inl ⟨rfl, BitVec.ofNat 64 0,
      by rw [ht]; exact hk2, by rw [ht]; exact hL2, by rw [ht]; exact hS⟩
  · refine hc_pt fun t hJ => ?_
    rcases hJ with ⟨-, N, hkt, hLt, hSt⟩ | ⟨h', -⟩
    · have e16 := hSt 16 (by simp)
      have e232 := hSt 232 (by simp)
      have e32 := hSt 32 (by simp)
      have e112 := hSt 112 (by simp)
      refine hoc_k4 hP hcg hfs hPh ha0 hkt hLt
        (lk_cons_ne (by decide) (lk_cons_ne (by decide) lg))
        (lk_cons_ne (by decide) (lk_cons_ne (by decide) lv7))
        (lk_cons_ne (by decide) (lk_cons_ne (by decide) lx))
        (lk_cons_ne (by decide) (lk_cons_ne (by decide) l1))
        (lk_cons_ne (by decide) (lk_cons_ne (by decide) l2))
        (lk_cons_ne (by decide) (lk_cons_ne (by decide) l3))
        (lk_cons_ne (by decide) (lk_cons_ne (by decide) l4))
        (lk_cons_ne (by decide) (lk_cons_ne (by decide) l8))
        (lk_cons_ne (by decide) (lk_cons_ne (by decide) l9))
        (lk_cons_ne (by decide) (lk_cons_ne (by decide) l10))
        (lk_cons_ne (by decide) rfl)
        (lk_cons_ne (by decide) (lk_cons_ne (by decide) l12)) rfl
        (by rw [e112, h112]) (by rw [e16, e232]; exact hsp) (by rw [e32, hcur]) hX32 hXb hout hin hcn hd
    · exact absurd rfl h'

/-- **`ocK2`**. -/
theorem hoc_k2 (hP : PreHyps σ) (hCH : CallHyps σ) {Bgc : Nat} (hcg : GcC σ Bgc) (hfs : fs = (e, c) :: rest)
    (hPh : Phi s0 < 2 ^ 64) (ha0 : act s0 = 1) {d : Nat} {u0 : State σ} (hu : KC [] d u0)
    {xs : List (MlS × ValueHOL 64)} (hL : LocsAre u0.locals xs)
    {g0 g1 g2 g3 v0 v1 v2 v3 X0 X1 a0 a1 a2 a3 b0 b1 b2 b3 o0 o1 o2 o3 z0 z1 z2 z3 MSG
      cur : BitVec 64}
    (hfr : xs.lookup (nm "alive") = none)
    (lg : xs.lookup (nm "gasv") = some (wv [g0, g1, g2, g3]))
    (lv7 : xs.lookup (nm "value") = some (wv [v0, v1, v2, v3]))
    (lx : xs.lookup (nm "x") = some (wv [X0, X1]))
    (l1 : xs.lookup (nm "in_start") = some (wv [a0, a1, a2, a3]))
    (l2 : xs.lookup (nm "in_size") = some (wv [b0, b1, b2, b3]))
    (l3 : xs.lookup (nm "out_start") = some (wv [o0, o1, o2, o3]))
    (l4 : xs.lookup (nm "out_size") = some (wv [z0, z1, z2, z3]))
    (l8 : xs.lookup (nm "msg") = some (.val (.word MSG)))
    (l9 : xs.lookup (nm "to") = some (.val (.word (e + BitVec.ofNat 64 240))))
    (h112 : fld u0.memory e 112 = MSG)
    (hsp : (fld u0.memory e 16).toNat < (fld u0.memory e 232).toNat)
    (hcur : fld u0.memory e 32 = cur) (hX32 : X1.toNat % 32 = 0)
    (hXb : cur.toNat + X1.toNat < 2 ^ 37)
    (hout : Struct.isZeroF z0 z1 z2 z3 = 0 → (Struct.satWordF o0 o1 o2 o3).toNat +
      (Struct.satWordF z0 z1 z2 z3).toNat ≤ cur.toNat + X1.toNat)
    (hin : Struct.isZeroF b0 b1 b2 b3 = 0 → (Struct.satWordF a0 a1 a2 a3).toNat +
      (Struct.satWordF b0 b1 b2 b3).toNat ≤ cur.toNat + X1.toNat)
    (hd : (mcgSt v0 v1 v2 v3).toNat + 3 ≤ d) :
    HC σ guestCtx (fun t => t = u0) ocK2 (QCall Γ0 s0) (bK2 Bgc) := by
  unfold bK2
  unfold ocK2
  let F1 : State σ → Prop := fun t => KC [] d t ∧ t.locals = u0.locals ∧ Slots e t.memory u0.memory
  have hS0 : Slots e u0.memory u0.memory := fun k _ => rfl
  refine hc_seq (R := JP Γ0 s0 F1) (hc_ite ?_ ?_)
    (fun r t _ hr _ h => h.elim (fun h' => absurd h'.1 hr) (fun h' => h'.2)) ?_
  · refine hc_pre (hc_unseq (hcq_tabC (hcf := Walk.hFind23_cost (B := 180388626655) (by decide_cbv)) hfs (postOKC_jp (p0 := p0) (fs := fs) ha0 F1)
      (fun g h => h) wa_memC wa_fpC callE_wa hu
      (fun vs hvs Γ1 p1 hrun hch _ _ => to_argsOK hfs hL l9 hvs hrun hch)
      fun st hk hkE hk112 => hc_skip fun t _ ht => Or.inl ⟨rfl, ?_⟩)) fun t _ h => h.1
    rw [ht]
    exact ⟨kcall_loc hk _, rfl, slots_tab hkE hk112 hS0⟩
  · exact hc_skip fun t _ ⟨ht, _⟩ => Or.inl ⟨rfl, by rw [ht]; exact ⟨hu, rfl, hS0⟩⟩
  refine hc_pt fun t1 hJ => ?_
  rcases hJ with ⟨-, hk1, hl1, hS1⟩ | ⟨h', -⟩
  swap
  · exact absurd rfl h'
  have hL1 : LocsAre t1.locals xs := by rw [hl1]; exact hL
  -- `dl = calculate_delegation_cost(to)`
  refine hcq_dlg (hcf := Band3.GetAcctFast.calculate_delegation_cost_cost) hCH.dlg hfs ha0 hk1 (la_ev hL1 l9)
    fun a b cc st hk2 hab hkE2 hk112 => ?_
  have hS2 : Slots e st.memory u0.memory := by
    intro k hk
    rw [← hS1 k hk]
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hk
    rcases hk with rfl | rfl | rfl | rfl
    · exact hkE2 2 (by simp [evProtSlots])
    · exact hkE2 29 (by simp [evProtSlots])
    · exact hkE2 4 (by simp [evProtSlots])
    · exact hk112
  have hL2 := la_set (s := { st with locals := t1.locals }) hL1 (nm "dl") (wv [a, b, cc])
  -- `code_address = dl.1`
  refine hc_dec fun s _ hs v hv _ => ?_
  subst s
  rw [Struct.ev_wv_word (hL2 (nm "dl") (wv [a, b, cc]) rfl) (i := 1) (by simp)] at hv
  cases hv
  refine hc_conseq (Q := QCall Γ0 s0) ?_ (fun _ _ h => h) (fun r t _ _ hq => qcall_loc hq _)
  set u3 := setVarHOLFinite (nm "code_address") (.val (.word b))
    (setVarHOLFinite (nm "dl") (wv [a, b, cc]) { st with locals := t1.locals }) with hu3def
  have hk3 : KC [b] d u3 := kcall_congr hk2 rfl rfl rfl rfl
  have hL3 : LocsAre u3.locals ((nm "code_address", .val (.word b)) :: (nm "dl", wv [a, b, cc]) :: xs) :=
    la_set hL2 _ _
  let F2 : State σ → Prop := fun t => KC [b] d t ∧ t.locals = u3.locals ∧ Slots e t.memory u0.memory
  refine hc_seq (R := JP Γ0 s0 F2) ?_
    (fun r t _ hr _ h => h.elim (fun h' => absurd h'.1 hr) (fun h' => h'.2)) ?_
  · unfold ocDlgIte
    refine hc_ite ?_ (hc_skip fun t _ ⟨ht, _⟩ => Or.inl ⟨rfl, by rw [ht]; exact ⟨hk3, rfl, hS2⟩⟩)
    refine hc_pre (P := fun t => t = u3) ?_ fun t _ h => h.1
    refine hcq_charge (hcf := Walk.hFind23_cost (B := 0) (by decide_cbv)) hfs hPh (postOKC_jp (p0 := p0) (fs := fs) ha0 F2) (a := cc) hk3
      (Struct.ev_wv_word (hL3 (nm "dl") (wv [a, b, cc]) rfl) (i := 2) (by simp))
      fun st4 hk4 _ _ hm4 _ => ?_
    have hS4 : Slots e st4.memory u0.memory := by rw [hm4]; exact slots_charge hS2
    refine hc_unseq (hcq_tabC (hcf := Walk.hFind23_cost (B := 180388626655) (by decide_cbv)) hfs (postOKC_jp (p0 := p0) (fs := fs) ha0 F2)
      (fun g h => h) wa_memC wa_fpC callE_wa (kcall_mono (kcall_loc hk4 u3.locals) (Nat.le_add_right d _))
      (fun vs hvs Γ1 p1 hrun hch hE hB => ?_)
      fun st5 hk5 hkE5 hk5_112 => hc_skip fun t _ ht => Or.inl ⟨rfl, ?_⟩)
    · rw [evs_cons (la_ev (s := { st4 with locals := u3.locals }) (x := nm "code_address")
        (v := .val (.word b)) hL3 rfl) evs_nil] at hvs
      cases hvs
      refine ⟨rfl, fun i pt v hpt hv => ?_⟩
      rcases i with _ | i
      · simp only [waSg, List.getElem?_cons_zero, Option.some.injEq] at hpt hv
        subst hpt; subst hv
        exact ⟨_, rfl, hB b (by simp)⟩
      · simp [waSg] at hpt
    · rw [ht]
      exact ⟨kcall_loc hk5 _, rfl, slots_tab hkE5 hk5_112 hS4⟩
  refine hc_pt fun t4 hJ => ?_
  rcases hJ with ⟨-, hk4, hl4, hS4⟩ | ⟨h', -⟩
  swap
  · exact absurd rfl h'
  have hL4 : LocsAre t4.locals ((nm "code_address", .val (.word b)) :: (nm "dl", wv [a, b, cc]) :: xs) := by
    rw [hl4]; exact hL3
  have e16 := hS4 16 (by simp)
  have e232 := hS4 232 (by simp)
  have e32 := hS4 32 (by simp)
  have e112 := hS4 112 (by simp)
  exact hoc_k3 hP hCH hcg hfs hPh ha0 hk4 hL4 (lkn_cons (by decide) (lkn_cons (by decide) hfr))
    (lk_cons_ne (by decide) (lk_cons_ne (by decide) lg))
    (lk_cons_ne (by decide) (lk_cons_ne (by decide) lv7))
    (lk_cons_ne (by decide) (lk_cons_ne (by decide) lx))
    (lk_cons_ne (by decide) (lk_cons_ne (by decide) l1))
    (lk_cons_ne (by decide) (lk_cons_ne (by decide) l2))
    (lk_cons_ne (by decide) (lk_cons_ne (by decide) l3))
    (lk_cons_ne (by decide) (lk_cons_ne (by decide) l4))
    (lk_cons_ne (by decide) (lk_cons_ne (by decide) l8))
    (lk_cons_ne (by decide) (lk_cons_ne (by decide) l9)) rfl (lk_cons_ne (by decide) rfl)
    (by rw [e112, h112]) (by rw [e16, e232]; exact hsp) (by rw [e32, hcur]) hX32 hXb hout hin hd

/-- **`ocK1`**. -/
theorem hoc_k1 (hP : PreHyps σ) (hCH : CallHyps σ) {Bgc : Nat} (hcg : GcC σ Bgc) (hfs : fs = (e, c) :: rest)
    (hPh : Phi s0 < 2 ^ 64) (ha0 : act s0 = 1) {u0 : State σ} (hu : KC [] 0 u0)
    {xs : List (MlS × ValueHOL 64)} (hL : LocsAre u0.locals xs)
    {g0 g1 g2 g3 v0 v1 v2 v3 a0 a1 a2 a3 b0 b1 b2 b3 o0 o1 o2 o3 z0 z1 z2 z3 MSG Z : BitVec 64}
    (hfr : xs.lookup (nm "alive") = none)
    (lg : xs.lookup (nm "gasv") = some (wv [g0, g1, g2, g3]))
    (lv7 : xs.lookup (nm "value") = some (wv [v0, v1, v2, v3]))
    (l1 : xs.lookup (nm "in_start") = some (wv [a0, a1, a2, a3]))
    (l2 : xs.lookup (nm "in_size") = some (wv [b0, b1, b2, b3]))
    (l3 : xs.lookup (nm "out_start") = some (wv [o0, o1, o2, o3]))
    (l4 : xs.lookup (nm "out_size") = some (wv [z0, z1, z2, z3]))
    (l8 : xs.lookup (nm "msg") = some (.val (.word MSG)))
    (l9 : xs.lookup (nm "to") = some (.val (.word (e + BitVec.ofNat 64 240))))
    (lvz : xs.lookup (nm "vz") = some (.val (.word Z))) (hZ : Z = Struct.isZeroF v0 v1 v2 v3)
    (h112 : fld u0.memory e 112 = MSG)
    (hsp : (fld u0.memory e 16).toNat < (fld u0.memory e 232).toNat) :
    HC σ guestCtx (fun t => t = u0) ocK1 (QCall Γ0 s0) (bK1 Bgc) := by
  unfold bK1
  have hQ := postOK_qc (Γ0 := Γ0) (p0 := p0) (fs := fs) ha0
  have hE : u0.globals.lookup Struct.gEv = some (.val (.word e)) :=
    AllocImpl.lookup_of_gword (gk_gword hfs (kcall_gk hu))
  obtain ⟨hc32, hcb⟩ := gk_memlen hfs (kcall_gk hu)
  set cur := fld u0.memory e 32 with hcur
  unfold ocK1
  -- `x = extend_memory_cost2(…)`
  refine hcq_pure (hcf := Walk.hFind23_cost (B := 42) (by decide_cbv)) hQ (pure_emc2 guestCtx_code) fun vs hvs callee v st1 hm1 hg1 hd1 hb1 hR1 _ => ?_
  rw [evs_cons (la_ev hL l1) (evs_cons (la_ev hL l2) (evs_cons (la_ev hL l3)
    (evs_cons (la_ev hL l4) evs_nil)))] at hvs
  cases hvs
  have hv := hR1 a0 a1 a2 a3 b0 b1 b2 b3 o0 o1 o2 o3 z0 z1 z2 z3 e rfl hE
  subst hv
  set XX := emc2F a0 a1 a2 a3 b0 b1 b2 b3 o0 o1 o2 o3 z0 z1 z2 z3 cur with hXX
  have hu1 : KC [] 0 (setVarHOLFinite (nm "x") (wv [XX.1, XX.2]) { st1 with locals := u0.locals }) :=
    kcall_congr hu hm1 hg1 hd1 hb1
  have hL1 := la_set (s := { st1 with locals := u0.locals }) hL (nm "x") (wv [XX.1, XX.2])
  have hm1' : st1.memory = u0.memory := hm1
  -- `warm = is_warm_address(to)`
  refine hcq_tab (hcf := Walk.hFind23_cost (B := 44023414833) (by decide_cbv)) hfs ha0 (fun g h => h) iwa_mem iwa_fp callE_iwa (funSpec_true _) hu1
    (fun vs hvs Γ1 p1 _ _ _ _ => argsOK_any (by simp [iwaSg]) (by rw [evs_len hvs]; rfl))
    fun vs2 hvs2 callee2 vw st2 hk2 hkE2 hk2_112 _ hshw => ?_
  obtain ⟨W, rfl⟩ := val_of_shapeEq_one' hshw
  have hS2 : Slots e st2.memory u0.memory := by
    intro k hk
    have h0 : fld st1.memory e k = fld u0.memory e k := by rw [hm1']
    rw [← h0]
    simp only [List.mem_cons, List.not_mem_nil, or_false] at hk
    rcases hk with rfl | rfl | rfl | rfl
    · exact hkE2 2 (by simp [evProtSlots]) (fun h => by simp [evKs] at h)
    · exact hkE2 29 (by simp [evProtSlots]) (fun h => by simp [evKs] at h)
    · exact hkE2 4 (by simp [evProtSlots]) (fun h => by simp [evKs] at h)
    · exact hk2_112
  set u2 := setVarHOLFinite (nm "warm") (.val (.word W))
    { st2 with locals := (setVarHOLFinite (nm "x") (wv [XX.1, XX.2]) { st1 with locals := u0.locals }).locals }
    with hu2
  have hk2' : KC [] 0 u2 := kcall_congr hk2 rfl rfl rfl rfl
  have hL2 : LocsAre u2.locals ((nm "warm", .val (.word W)) :: (nm "x", wv [XX.1, XX.2]) :: xs) :=
    la_set hL1 _ _
  -- `access_cost = 100; if warm == 0 { access_cost = 3000 }`
  refine hc_dec fun s _ hs v hv _ => ?_
  subst s
  rw [ev_cw] at hv
  cases hv
  refine hc_conseq (Q := QCall Γ0 s0) ?_ (fun _ _ h => h) (fun r t _ _ hq => qcall_loc hq _)
  let ys2 := (nm "warm", ValueHOL.val (.word W)) :: (nm "x", wv [XX.1, XX.2]) :: xs
  let FA : State σ → Prop := fun t => t.memory = st2.memory ∧ t.globals = st2.globals ∧
    t.memaddrs = st2.memaddrs ∧ t.be = st2.be ∧ ∃ AC : BitVec 64,
      (AC = BitVec.ofNat 64 100 ∨ AC = BitVec.ofNat 64 3000) ∧
      LocsAre t.locals ((nm "access_cost", .val (.word AC)) :: ys2)
  have hLa := la_set hL2 (nm "access_cost") (.val (.word (BitVec.ofNat 64 100)))
  refine hc_seq (R := fun ro t => ro = none ∧ FA t) (hc_ite ?_ ?_)
    (fun r t _ hr _ h => absurd h.1 hr) ?_
  · refine hc_cost (hoareG_assign fun t _ ⟨ht, _⟩ w hw _ => ?_) (Walk.cost_guest_costAH23 (B := 0) (by decide_cbv))
    subst ht
    rw [ev_cw] at hw
    cases hw
    exact ⟨rfl, rfl, rfl, rfl, rfl, _, Or.inr rfl, la_shadow (la_set hLa _ _)⟩
  · exact hc_skip fun t _ ⟨ht, _⟩ => by
      subst ht; exact ⟨rfl, rfl, rfl, rfl, rfl, _, Or.inl rfl, hLa⟩
  refine hc_pt fun t3 ⟨_, hm3, hg3, hd3, hb3, AC, hAC, hL3⟩ => ?_
  have hk3 : KC [] 0 t3 := kcall_congr hk2 hm3 hg3 hd3 hb3
  -- `transfer_cost = 0; if vz == 0 { transfer_cost = 11300 }`
  refine hc_dec (Q := QCall Γ0 s0) fun s _ hs v hv _ => ?_
  subst s
  rw [ev_cw] at hv
  cases hv
  refine hc_conseq (Q := QCall Γ0 s0) ?_ (fun _ _ h => h) (fun r t _ _ hq => qcall_loc hq _)
  let ys3 := (nm "access_cost", ValueHOL.val (.word AC)) :: ys2
  have hLt := la_set hL3 (nm "transfer_cost") (.val (.word (BitVec.ofNat 64 0)))
  have hvz : ev (setVarHOLFinite (nm "transfer_cost") (.val (.word (BitVec.ofNat 64 0))) t3)
      (lv (nm "vz")) = some (.val (.word Z)) :=
    la_ev hLt (lk_cons_ne (by decide) (lk_cons_ne (by decide) (lk_cons_ne (by decide)
      (lk_cons_ne (by decide) lvz))))
  let FT : State σ → Prop := fun t => t.memory = t3.memory ∧ t.globals = t3.globals ∧
    t.memaddrs = t3.memaddrs ∧ t.be = t3.be ∧ ∃ TC : BitVec 64,
      (TC = if Z = 0 then BitVec.ofNat 64 11300 else 0) ∧
      LocsAre t.locals ((nm "transfer_cost", .val (.word TC)) :: ys3)
  refine hc_seq (R := fun ro t => ro = none ∧ FT t) (hc_ite ?_ ?_)
    (fun r t _ hr _ h => absurd h.1 hr) ?_
  · refine hc_cost (hoareG_assign fun t _ ⟨ht, w, hw, hw0⟩ w' hw' _ => ?_) (Walk.cost_guest_costAH23 (B := 0) (by decide_cbv))
    subst ht
    rw [ev_cw] at hw'
    cases hw'
    rw [Struct.cmp_eq_val hvz (ev_cw _ 0)] at hw
    have hZ0 : Z = 0 := by
      by_contra h
      simp only [Option.some.injEq, ValueHOL.val.injEq, HolWordLab.word.injEq] at hw
      split at hw
      · rename_i hz; exact h (of_decide_eq_true hz)
      · exact hw0 hw.symm
    exact ⟨rfl, rfl, rfl, rfl, rfl, _, by rw [if_pos hZ0], la_shadow (la_set hLt _ _)⟩
  · refine hc_skip fun t _ ⟨ht, hc⟩ => ?_
    subst ht
    rw [Struct.cmp_eq_val hvz (ev_cw _ 0)] at hc
    have hZ0 : Z ≠ 0 := by
      intro h
      simp [h] at hc
    exact ⟨rfl, rfl, rfl, rfl, rfl, _, by rw [if_neg hZ0]; rfl, hLt⟩
  refine hc_pt fun t4 ⟨_, hm4, hg4, hd4, hb4, TC, hTC, hL4⟩ => ?_
  have hk4 : KC [] 0 t4 := kcall_congr hk3 hm4 hg4 hd4 hb4
  -- `need = add_sat(access_cost + transfer_cost, x.0)`
  have hACn : AC.toNat = 100 ∨ AC.toNat = 3000 := by rcases hAC with rfl | rfl <;> decide
  have hTCn : TC.toNat = 0 ∨ TC.toNat = 11300 := by
    rw [hTC]; split <;> decide
  refine hcq_pure (hcf := Walk.hFind23_cost (B := 0) (by decide_cbv)) hQ (Struct.pure_add_sat guestCtx_code)
    fun vs hvs callee v st5 hm5 hg5 hd5 hb5 hR5 _ => ?_
  rw [evs_cons (ev_add2 (la_ev hL4 (lk_cons_ne (by decide) rfl)) (la_ev hL4 rfl))
    (evs_cons (Struct.ev_wv_word (hL4 (nm "x") (wv [XX.1, XX.2])
      (lk_cons_ne (by decide) (lk_cons_ne (by decide) (lk_cons_ne (by decide) rfl)))) (i := 0)
      (by simp)) evs_nil)] at hvs
  cases hvs
  rw [hR5 _ _ rfl]
  set NEED := Struct.addSatF (AC + TC) XX.1 with hNEED
  have hk5 : KC [] 0 (setVarHOLFinite (nm "need") (.val (.word NEED)) { st5 with locals := t4.locals }) :=
    kcall_congr hk4 hm5 hg5 hd5 hb5
  have hL5 := la_set (s := { st5 with locals := t4.locals }) hL4 (nm "need") (.val (.word NEED))
  -- `charge_gas(need)`
  refine hcq_charge (hcf := Walk.hFind23_cost (B := 0) (by decide_cbv)) hfs hPh hQ.toC (a := NEED) hk5 (la_ev hL5 rfl)
    fun st6 hk6 hN1 _ hm6 _ => ?_
  have hACTC : (AC + TC).toNat = AC.toNat + TC.toNat := by
    rw [BitVec.toNat_add]; exact Nat.mod_eq_of_lt (by omega)
  have hNne : NEED ≠ Struct.wMax := by
    intro h
    rw [h] at hN1
    exact absurd hN1 (by decide)
  obtain ⟨hNv, hNlt⟩ := Struct.addSatF_ne_max hNne
  have hNv' : NEED.toNat = (AC + TC).toNat + XX.1.toNat := hNv
  have hX0 : XX.1 ≠ Struct.wMax := by
    intro h
    rw [h] at hNlt
    have : (Struct.wMax).toNat = 2 ^ 64 - 1 := by decide
    omega
  obtain ⟨hX32, hXb, hin, hout⟩ := emc2_ok hc32 hcb hX0
  have hS6 : Slots e st6.memory u0.memory := by
    rw [hm6]
    have : Slots e st5.memory u0.memory := by
      intro k hk; rw [hm5, hm4, hm3]; exact hS2 k hk
    exact slots_charge this
  have e16 := hS6 16 (by simp)
  have e232 := hS6 232 (by simp)
  have e32 := hS6 32 (by simp)
  have e112 := hS6 112 (by simp)
  have hd : (mcgSt v0 v1 v2 v3).toNat + 3 ≤ 0 + NEED.toNat := by
    have := mcgSt_le hZ hTC
    rcases hTCn with h | h
    · rw [h] at this; omega
    · omega
  have hL6 : LocsAre ({ st6 with locals := (setVarHOLFinite (nm "need") (.val (.word NEED))
      { st5 with locals := t4.locals }).locals } : State σ).locals
      ((nm "need", .val (.word NEED)) :: (nm "transfer_cost", .val (.word TC)) ::
        (nm "access_cost", .val (.word AC)) :: (nm "warm", .val (.word W)) ::
        (nm "x", wv [XX.1, XX.2]) :: xs) := hL5
  have lk5 : ∀ {x : MlS} {v : ValueHOL 64}, xs.lookup x = some v → x ≠ nm "need" →
      x ≠ nm "transfer_cost" → x ≠ nm "access_cost" → x ≠ nm "warm" → x ≠ nm "x" →
      ((nm "need", ValueHOL.val (.word NEED)) :: (nm "transfer_cost", .val (.word TC)) ::
        (nm "access_cost", .val (.word AC)) :: (nm "warm", .val (.word W)) ::
        (nm "x", wv [XX.1, XX.2]) :: xs).lookup x = some v :=
    fun hx h1 h2 h3 h4 h5 => lk_cons_ne h1 (lk_cons_ne h2 (lk_cons_ne h3 (lk_cons_ne h4
      (lk_cons_ne h5 hx))))
  exact hoc_k2 hP hCH hcg hfs hPh ha0 (kcall_loc hk6 _) hL6
    (lkn_cons (by decide) (lkn_cons (by decide) (lkn_cons (by decide) (lkn_cons (by decide)
      (lkn_cons (by decide) hfr)))))
    (lk5 lg (by decide) (by decide) (by decide) (by decide) (by decide))
    (lk5 lv7 (by decide) (by decide) (by decide) (by decide) (by decide))
    (lk_cons_ne (by decide) (lk_cons_ne (by decide) (lk_cons_ne (by decide)
      (lk_cons_ne (by decide) rfl))))
    (lk5 l1 (by decide) (by decide) (by decide) (by decide) (by decide))
    (lk5 l2 (by decide) (by decide) (by decide) (by decide) (by decide))
    (lk5 l3 (by decide) (by decide) (by decide) (by decide) (by decide))
    (lk5 l4 (by decide) (by decide) (by decide) (by decide) (by decide))
    (lk5 l8 (by decide) (by decide) (by decide) (by decide) (by decide))
    (lk5 l9 (by decide) (by decide) (by decide) (by decide) (by decide))
    (by show fld st6.memory e 112 = MSG; rw [e112, h112])
    (by show (fld st6.memory e 16).toNat < (fld st6.memory e 232).toNat; rw [e16, e232]; exact hsp)
    (by show fld st6.memory e 32 = cur; rw [e32]) hX32 hXb hout hin hd

/-- **`ocK0`**. -/
theorem hoc_k0 (hP : PreHyps σ) (hCH : CallHyps σ) {Bgc : Nat} (hcg : GcC σ Bgc) (hfs : fs = (e, c) :: rest)
    (hPh : Phi s0 < 2 ^ 64) (ha0 : act s0 = 1) {u0 : State σ} (hu : KC [] 0 u0)
    {xs : List (MlS × ValueHOL 64)} (hL : LocsAre u0.locals xs)
    {g0 g1 g2 g3 v0 v1 v2 v3 a0 a1 a2 a3 b0 b1 b2 b3 o0 o1 o2 o3 z0 z1 z2 z3 : BitVec 64}
    (hfr : xs.lookup (nm "alive") = none)
    (lg : xs.lookup (nm "gasv") = some (wv [g0, g1, g2, g3]))
    (lv7 : xs.lookup (nm "value") = some (wv [v0, v1, v2, v3]))
    (l1 : xs.lookup (nm "in_start") = some (wv [a0, a1, a2, a3]))
    (l2 : xs.lookup (nm "in_size") = some (wv [b0, b1, b2, b3]))
    (l3 : xs.lookup (nm "out_start") = some (wv [o0, o1, o2, o3]))
    (l4 : xs.lookup (nm "out_size") = some (wv [z0, z1, z2, z3]))
    (l9 : xs.lookup (nm "to") = some (.val (.word (e + BitVec.ofNat 64 240))))
    (hsp : (fld u0.memory e 16).toNat < (fld u0.memory e 232).toNat) :
    HC σ guestCtx (fun t => t = u0) ocK0 (QCall Γ0 s0) (bK0 Bgc) := by
  unfold bK0
  have hQ := postOK_qc (Γ0 := Γ0) (p0 := p0) (fs := fs) ha0
  unfold ocK0
  -- `msg = EV 112`
  refine hc_dec fun s _ hs v hv _ => ?_
  subst s
  obtain ⟨hv', -⟩ := ev_gLoad_eq (g := "ev") (k := 112) (gk_gword hfs (kcall_gk hu)) hv
  subst hv'
  refine hc_conseq (Q := QCall Γ0 s0) ?_ (fun _ _ h => h) (fun r t _ _ hq => qcall_loc hq _)
  set MSG := fld u0.memory e 112 with hMSG
  have hu1 : KC [] 0 (setVarHOLFinite (nm "msg") (.val (.word MSG)) u0) := kcall_congr hu rfl rfl rfl rfl
  have hL1 := la_set hL (nm "msg") (.val (.word MSG))
  -- `vz = u256_is_zero(value)`
  refine hcq_pure (hcf := Walk.hFind23_cost (B := 0) (by decide_cbv)) hQ (Struct.pure_u256_is_zero guestCtx_code)
    fun vs hvs callee v st2 hm2 hg2 hd2 hb2 hR2 _ => ?_
  rw [evs_cons (la_ev hL1 (lk_cons_ne (by decide) lv7)) evs_nil] at hvs
  cases hvs
  rw [hR2 v0 v1 v2 v3 rfl]
  set Z := Struct.isZeroF v0 v1 v2 v3 with hZ
  set u2 := setVarHOLFinite (nm "vz") (.val (.word Z))
    { st2 with locals := (setVarHOLFinite (nm "msg") (.val (.word MSG)) u0).locals } with hu2def
  have hu2 : KC [] 0 u2 := kcall_congr hu1 hm2 hg2 hd2 hb2
  have hL2 : LocsAre u2.locals ((nm "vz", .val (.word Z)) :: (nm "msg", .val (.word MSG)) :: xs) :=
    la_set hL1 _ _
  have hm2' : u2.memory = u0.memory := hm2
  -- the static check
  refine hc_seq (R := JP Γ0 s0 (fun t => t = u2)) (hc_ite ?_ ?_)
    (fun r t _ hr _ h => h.elim (fun h' => absurd h'.1 hr) (fun h' => h'.2)) ?_
  · refine hc_cost (hoareG_raise fun t _ ⟨ht, _⟩ v' _ => Or.inr ⟨by simp, ?_⟩) (Walk.cost_guest_costAH23 (B := 0) (by decide_cbv))
    subst ht
    exact hQ.abn _ _ [] 0 (Or.inl ⟨_, _, rfl⟩) fun _ => kcall_loc hu2 _
  · exact hc_skip fun t _ ⟨ht, _⟩ => Or.inl ⟨rfl, ht⟩
  refine hc_pt fun t hJ => ?_
  rcases hJ with ⟨-, htu⟩ | ⟨h', -⟩
  swap
  · exact absurd rfl h'
  subst htu
  exact hoc_k1 hP hCH hcg hfs hPh ha0 hu2 hL2 (lkn_cons (by decide) (lkn_cons (by decide) hfr))
    (lk_cons_ne (by decide) (lk_cons_ne (by decide) lg))
    (lk_cons_ne (by decide) (lk_cons_ne (by decide) lv7))
    (lk_cons_ne (by decide) (lk_cons_ne (by decide) l1))
    (lk_cons_ne (by decide) (lk_cons_ne (by decide) l2))
    (lk_cons_ne (by decide) (lk_cons_ne (by decide) l3))
    (lk_cons_ne (by decide) (lk_cons_ne (by decide) l4))
    (lk_cons_ne (by decide) rfl)
    (lk_cons_ne (by decide) (lk_cons_ne (by decide) l9)) rfl hZ
    (by rw [hm2']) (by rw [hm2']; exact hsp)

/-- **`op_call`'s body**: the pops, `to_address_masked`, then `hoc_k0`. -/
theorem hoc_body (hP : PreHyps σ) (hCH : CallHyps σ) {Bgc : Nat} (hcg : GcC σ Bgc) (hfs : fs = (e, c) :: rest)
    (hPh : Phi s0 < 2 ^ 64) (ha0 : act s0 = 1) {u0 : State σ} (hu : KC [] 0 u0) :
    HC σ guestCtx (fun t => t = u0) ocBody (QCall Γ0 s0) (bBodyO Bgc) := by
  unfold bBodyO
  unfold ocBody
  have hL0 := la_nil u0.locals
  -- `gasv`, `tov`
  refine hcq_pop (hcf := Walk.hFind23_cost (B := 0) (by decide_cbv)) hfs ha0 hu fun v1 st1 hk1 hv1 _ _ _ => ?_
  obtain ⟨w1, hw1, rfl⟩ := hv1
  obtain ⟨g0, g1, g2, g3, rfl⟩ := Struct.wv4 hw1
  have hL1 := la_set (s := { st1 with locals := u0.locals }) hL0 (nm "gasv") (wv [g0, g1, g2, g3])
  refine hcq_pop (hcf := Walk.hFind23_cost (B := 0) (by decide_cbv)) hfs ha0 (kcall_congr hk1 rfl rfl rfl rfl) fun v2 st2 hk2 hv2 _ _ _ => ?_
  obtain ⟨w2, hw2, rfl⟩ := hv2
  have hL2 := la_set (s := { st2 with locals := _ }) hL1 (nm "tov") (wv w2)
  -- `to = to_address_masked(tov)`
  refine hcq_tab (hcf := Walk.hFind23_cost (B := 9) (by decide_cbv)) hfs ha0 (fun g h => h) tam_memC tam_fpC callE_tam (tam_spec (σ := σ))
    (kcall_congr hk2 rfl rfl rfl rfl)
    (fun vs hvs Γ1 p1 _ _ _ _ => argsOK_any (by simp [tamSgC]) (by rw [evs_len hvs]; rfl))
    fun vs3 hvs3 callee3 v3 st3 hk3 _ _ hR3 _ => ?_
  obtain ⟨G, hG, rfl⟩ := hR3 (by simp [Good]) v3 rfl
  have hGe : G = e := by
    have := gk_gword hfs (kcall_gk hk2)
    exact Option.some.inj (hG.symm.trans this)
  subst hGe
  have hL3 := la_set (s := { st3 with locals := _ }) hL2 (nm "to") (.val (.word (G + BitVec.ofNat 64 240)))
  -- `value`, `in_start`, `in_size`, `out_start`, `out_size`
  refine hcq_pop (hcf := Walk.hFind23_cost (B := 0) (by decide_cbv)) hfs ha0 (kcall_congr hk3 rfl rfl rfl rfl) fun v4 st4 hk4 hv4 _ _ _ => ?_
  obtain ⟨w4, hw4, rfl⟩ := hv4
  obtain ⟨v0, v1', v2', v3', rfl⟩ := Struct.wv4 hw4
  have hL4 := la_set (s := { st4 with locals := _ }) hL3 (nm "value") (wv [v0, v1', v2', v3'])
  refine hcq_pop (hcf := Walk.hFind23_cost (B := 0) (by decide_cbv)) hfs ha0 (kcall_congr hk4 rfl rfl rfl rfl) fun v5 st5 hk5 hv5 _ _ _ => ?_
  obtain ⟨w5, hw5, rfl⟩ := hv5
  obtain ⟨a0, a1, a2, a3, rfl⟩ := Struct.wv4 hw5
  have hL5 := la_set (s := { st5 with locals := _ }) hL4 (nm "in_start") (wv [a0, a1, a2, a3])
  refine hcq_pop (hcf := Walk.hFind23_cost (B := 0) (by decide_cbv)) hfs ha0 (kcall_congr hk5 rfl rfl rfl rfl) fun v6 st6 hk6 hv6 _ _ _ => ?_
  obtain ⟨w6, hw6, rfl⟩ := hv6
  obtain ⟨b0, b1, b2, b3, rfl⟩ := Struct.wv4 hw6
  have hL6 := la_set (s := { st6 with locals := _ }) hL5 (nm "in_size") (wv [b0, b1, b2, b3])
  refine hcq_pop (hcf := Walk.hFind23_cost (B := 0) (by decide_cbv)) hfs ha0 (kcall_congr hk6 rfl rfl rfl rfl) fun v7 st7 hk7 hv7 _ _ _ => ?_
  obtain ⟨w7, hw7, rfl⟩ := hv7
  obtain ⟨o0, o1, o2, o3, rfl⟩ := Struct.wv4 hw7
  have hL7 := la_set (s := { st7 with locals := _ }) hL6 (nm "out_start") (wv [o0, o1, o2, o3])
  refine hcq_pop (hcf := Walk.hFind23_cost (B := 0) (by decide_cbv)) hfs ha0 (kcall_congr hk7 rfl rfl rfl rfl)
    fun v8 st8 hk8 hv8 hsp8 _ _ => ?_
  obtain ⟨w8, hw8, rfl⟩ := hv8
  obtain ⟨z0, z1, z2, z3, rfl⟩ := Struct.wv4 hw8
  have hL8 := la_set (s := { st8 with locals := _ }) hL7 (nm "out_size") (wv [z0, z1, z2, z3])
  exact hoc_k0 hP hCH hcg hfs hPh ha0 (kcall_congr hk8 rfl rfl rfl rfl) hL8 rfl rfl rfl rfl rfl rfl
    rfl rfl hsp8

end proof

/-- **`op_call` under `PreOpX … M`**: `generic_call` priced by its conditional cost. -/
theorem op_call_condCost (hP : PreHyps σ) (hCH : CallHyps σ) {Bgc : Nat} (hcg : GcC σ Bgc)
    {M : Nat} (hM : M ≤ 30000002) :
    CondCost σ guestCtx guestC (Hooks.guestHooksR (σ := σ)) (nm "op_call") (sg0 [])
      (PreOpX guestC tEV tCK GP GR M) (bBodyO Bgc) := by
  obtain ⟨_, hcode⟩ : PairValid (declPair Guest.Software.guestFn_op_call) :=
    declPair_valid (List.getElem_mem (l := Guest.Software.guestAst) (n := 603) (by decide)) ⟨_, rfl⟩
  intro vs body callee rs hl s0 hs0 ⟨hloc, Γ, p, hG, hps0, _, hpre⟩
  obtain ⟨⟨⟨fs, hch, hE⟩, hΦM, hrdy⟩, hJ⟩ := hpre
  rw [guestCtx_code] at hl
  obtain ⟨ps', hps, -⟩ := lookupCode_k hl
  rw [show nm "op_call" = (declPair Guest.Software.guestFn_op_call).1 from rfl, hcode] at hps
  simp only [Option.some.injEq, Prod.mk.injEq] at hps
  obtain ⟨-, rfl, -⟩ := hps
  obtain ⟨e, c, rest, hfs, -, -, -⟩ := hch.chain
  have hk0 : GK (Hooks.guestHooksR (σ := σ)) [Hooks.gJn] Γ s0 p fs 0 s0 :=
    ⟨⟨hJ, Γ, p, runT_refl hG hps0, hch, hE⟩, by omega, Or.inl rfl⟩
  haveI : Fact (ChainOf s0 fs) := ⟨hch.chain⟩
  haveI : Fact (Phi s0 ≤ 30000002) := ⟨le_trans hΦM hM⟩
  rw [ocBody_eq]
  exact (hoc_body hP hCH hcg hfs (by omega) (by unfold act; rw [if_pos hrdy]) (kcall_of_gk hk0)).2
    s0 hs0 rfl

end InitECandidate.Solver.MemSafe.Calls

#print axioms InitECandidate.Solver.MemSafe.Calls.op_call_condCost
