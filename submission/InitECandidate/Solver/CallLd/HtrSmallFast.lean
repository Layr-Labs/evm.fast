import InitECandidate.Solver.Ssz.MerkleFast
import InitECandidate.Solver.Copy.Tiny
import InitECandidate.Solver.Band.Rules
import InitECandidate.Solver.MemSafe.Frames.FinCost

/-!
# Fast Fixed-Size SSZ HTR Helpers (`CallLd/HtrSmallFast.lean`)

Prices `mix_in_length`, `htr_u64_at`, `pack_bytes` (`n ≤ 96`), `htr_bytes_vector` (`n ≤ 32` and
`n ≤ 96`), and the six fixed-field request/withdrawal HTR functions (`htr_withdrawal`,
`htr_deposit`, `htr_wdreq`, `htr_cons`, `htr_bdep`, `htr_bexit`) using `Copy.Tiny.memcpy_tiny`
and `Copy.Tiny.memzero_tiny` instead of `9.66B` unbounded copy/zero prices.
-/

set_option autoImplicit false
set_option maxRecDepth 200000
set_option maxHeartbeats 4000000
set_option cbv.maxSteps 4000000000
set_option cbv.warning false
set_option linter.unusedVariables false
set_option linter.unusedSectionVars false

namespace InitECandidate.Solver.CallLd.HtrSmallFast
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (ProgHOL ExpHOL MlS ShapeHOL)
open Flapjack.Compiler.Encoders.Asm (wordCmpHOL)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec
open InitECandidate.Solver.MemSafe.Helpers
open InitECandidate.Solver.Copy.Tiny

private abbrev State (σ : Type) := PanSemStateFiniteExact 64 σ
private abbrev Locs := HolFiniteMapExact MlS (ValueHOL 64)

variable {σ : Type}

private theorem costP_false' {P : State σ → Prop} {p : ProgHOL 64} {B : Nat}
    (h : ∀ s, P s → False) : Inv.CostP σ guestCtx P p B :=
  fun s _ hp _ => False.elim (h s hp)

private theorem hoare_false' {P : State σ → Prop} {p : ProgHOL 64}
    {Q : Option (PanSemResultExact 64) → State σ → Prop}
    (h : ∀ s, P s → False) : Hoare σ guestCtx P p Q :=
  fun s _ hp _ => False.elim (h s hp)

/-! ## 1. Locals-preservation helper for `callD` and `decCall` -/

private theorem hoare_callD_locals (L : Locs) (f : MlS) (args : List (ExpHOL 64)) :
    Hoare σ guestCtx (fun s => s.locals = L) (callD f args) (fun r t => r = none → t.locals = L) :=
  Spec.hoare_callD (funSpec_true _) (fun _ _ hL _ _ _ _ _ _ _ _ => hL)

private theorem costP_callD_seq {P : State σ → Prop} {f : MlS} {args : List (ExpHOL 64)}
    {k : ProgHOL 64} {Pre : List (ValueHOL 64) → State σ → Prop} {Bf Bk : Nat}
    (hf : Inv.CalleeCostP σ guestCtx f Pre Bf)
    (hpre : ∀ s, InCtx s guestCtx → P s → ∀ vs, evs s args = some vs →
      ∀ callee, Pre vs (callEntryStateHOLFinite s callee))
    (hloc : ∀ s t : State σ, P s → t.locals = s.locals → P t)
    (hk : Inv.CostP σ guestCtx P k Bk) :
    Inv.CostP σ guestCtx P (.seq (callD f args) k) ((1 + Bf + 0) + Bk) := by
  intro s hs hp hg
  have h1 : Inv.CostP σ guestCtx (fun u => u.locals = s.locals) (.seq (callD f args) k) ((1 + Bf + 0) + Bk) :=
    Inv.costP_seq (R := fun u => u.locals = s.locals)
      (Inv.costP_callD hf fun u hu huL vs hvs cal => hpre u hu (hloc s u hp huL) vs hvs cal)
      (hoare_callD_locals s.locals f args)
      (hk.pre fun u _ huL => hloc s u hp huL)
  exact h1 s hs rfl hg

private theorem costP_call_uncond_seq {P : State σ → Prop} {f : MlS} {args : List (ExpHOL 64)}
    {k : ProgHOL 64} {Bf Bk : Nat}
    (hf : CalleeCost σ guestCtx f Bf)
    (hloc : ∀ s t : State σ, P s → t.locals = s.locals → P t)
    (hk : Inv.CostP σ guestCtx P k Bk) :
    Inv.CostP σ guestCtx P (.seq (callD f args) k) ((1 + Bf + 0) + Bk) :=
  costP_callD_seq (Pre := fun _ _ => True) (Inv.calleeCostP_of_calleeCost hf) (fun _ _ _ _ _ _ => trivial) hloc hk

private theorem costP_decCall_uncond {rn : MlS} {sh : ShapeHOL} {f : MlS} {args : List (ExpHOL 64)}
    {k : ProgHOL 64} {Bf Bk : Nat}
    (hf : CalleeCost σ guestCtx f Bf)
    (hk : Inv.CostP σ guestCtx (fun _ => True) k Bk) :
    Inv.CostP σ guestCtx (fun _ => True) (.decCall rn sh f args k) (1 + Bf + Bk) :=
  Band.costP_decCallT hf fun _ _ _ _ _ => hk.pre (fun _ _ _ => trivial)

/-! ## 2. Batched base callee costs (`st_le64`, `sha256_pair`, `heap_mark`, `heap_release`, `alloc`, `merkleize`) -/

private def accPairs : List (MlS × Nat) :=
  [(nm "st_le64", 2), (nm "sha256_pair", 0), (nm "heap_release", 0),
   (nm "heap_mark", 0), (nm "alloc", 2)]

private theorem accPairs_all :
    accPairs.all (fun p => Shards.finalState.1.lookup p.1 == some p.2) = true := by decide_cbv

private theorem acc_cost {f : MlS} {B : Nat} (h : (f, B) ∈ accPairs := by decide) :
    CalleeCost σ guestCtx f B :=
  calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1
    (beq_iff_eq.mp (List.all_eq_true.mp accPairs_all (f, B) h))

private theorem c_st_le64 : CalleeCost σ guestCtx (nm "st_le64") 2 := acc_cost
private theorem c_sha256_pair : CalleeCost σ guestCtx (nm "sha256_pair") 0 := acc_cost
private theorem c_heap_mark : CalleeCost σ guestCtx (nm "heap_mark") 0 := acc_cost
private theorem c_heap_release : CalleeCost σ guestCtx (nm "heap_release") 0 := acc_cost
private theorem c_alloc : CalleeCost σ guestCtx (nm "alloc") 2 := acc_cost

private theorem c_merkleize : CalleeCost σ guestCtx (nm "merkleize") 21273510264 :=
  InitECandidate.Solver.Ssz.MerkleFast.merkleize_cost_fast.mono' (by decide +kernel)

/-! ## 3. `mix_in_length` (`≤ 25`) and `htr_u64_at` (`≤ 40`) -/

private def mixBody : ProgHOL 64 :=
  .seq (callD (nm "memzero") [.var .global (nm "ssz_len_chunk"), cw 32])
    (.seq (callD (nm "st_le64") [.var .global (nm "ssz_len_chunk"), lv (nm "len")])
      (.seq (callD (nm "sha256_pair") [lv (nm "root"), .var .global (nm "ssz_len_chunk"), lv (nm "out")])
        (.return (cw 0))))

private theorem code_mix :
    guestCode (nm "mix_in_length") = some ([(nm "root", .one), (nm "len", .one), (nm "out", .one)], mixBody, .one) := by
  refine code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 187) (by decide)) ⟨_, rfl⟩ ?_
  conv => lhs; cbv
  conv => rhs; cbv
  all_goals rfl

theorem mix_in_length_fast : CalleeCost σ guestCtx (nm "mix_in_length") 25 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, -, -, rfl, -, -, -, -, -, -⟩ := lookupCode_three code_mix (by decide) (by decide) (by decide) hl
  apply Inv.cost_of_costP_true
  unfold mixBody
  refine (costP_callD_seq (memzero_tiny (M := 32) (by decide) guestCtx_code) (fun s _ _ vs hvs _ => ?_)
    (fun _ _ _ _ => trivial)
    (Inv.costP_of_cost (cost_seq (cost_call (Bh := 0) c_st_le64 (fun _ _ _ _ h => by cases h))
      (cost_seq (cost_call (Bh := 0) c_sha256_pair (fun _ _ _ _ h => by cases h)) (cost_return _))))).mono (by decide +kernel)
  obtain ⟨v1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs
  obtain ⟨v2, r2, rfl, h2, hr2⟩ := evs_cons_inv hr1
  rw [evs_nil] at hr2; cases hr2
  rw [ev_cw] at h2; cases h2
  exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩

private def u64Body : ProgHOL 64 :=
  .seq (callD (nm "memzero") [lv (nm "out"), cw 32])
    (.seq (callD (nm "memcpy") [lv (nm "out"), lv (nm "p"), cw 8])
      (.return (cw 0)))

private theorem code_u64 :
    guestCode (nm "htr_u64_at") = some ([(nm "p", .one), (nm "out", .one)], u64Body, .one) := by
  refine code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 195) (by decide)) ⟨_, rfl⟩ ?_
  conv => lhs; cbv
  conv => rhs; cbv
  all_goals rfl

theorem htr_u64_at_fast : CalleeCost σ guestCtx (nm "htr_u64_at") 40 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, -, rfl, -, -, -, -⟩ := lookupCode_two code_u64 (by decide) hl
  apply Inv.cost_of_costP_true
  unfold u64Body
  refine (costP_callD_seq (memzero_tiny (M := 32) (by decide) guestCtx_code) (fun s _ _ vs hvs _ => ?_)
    (fun _ _ _ _ => trivial)
    (costP_callD_seq (memcpy_tiny (M := 8) (by decide) guestCtx_code) (fun s _ _ vs hvs _ => ?_)
      (fun _ _ _ _ => trivial) (Inv.costP_of_cost (cost_return _)))).mono (by decide +kernel)
  · obtain ⟨v1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs
    obtain ⟨v2, r2, rfl, h2, hr2⟩ := evs_cons_inv hr1
    rw [evs_nil] at hr2; cases hr2
    rw [ev_cw] at h2; cases h2
    exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩
  · obtain ⟨v1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs
    obtain ⟨v2, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
    obtain ⟨v3, r3, rfl, h3, hr3⟩ := evs_cons_inv hr2
    rw [evs_nil] at hr3; cases hr3
    rw [ev_cw] at h3; cases h3
    exact ⟨BitVec.ofNat 64 8, rfl, by decide⟩

/-! ## 4. `pack_bytes` (`n ≤ 96`: `≤ 50`) and `htr_bytes_vector` (`n ≤ 32`: `≤ 45`, `n ≤ 96`: `≤ 21273510340`) -/

private def pbBody : ProgHOL 64 :=
  .dec (nm "count") .one (.shift .lsr (.op .add [lv (nm "n"), cw 31]) (cw 5))
    (.decCall (nm "buf") .one (nm "alloc") [.panop .mul [lv (nm "count"), cw 32]]
      (.seq (callD (nm "memcpy") [lv (nm "buf"), lv (nm "p"), lv (nm "n")])
        (.seq (callD (nm "memzero") [.op .add [lv (nm "buf"), lv (nm "n")],
            .op .sub [.panop .mul [lv (nm "count"), cw 32], lv (nm "n")]])
          (.return (.rstruct [lv (nm "buf"), lv (nm "count")])))))

private theorem code_pb :
    guestCode (nm "pack_bytes") = some ([(nm "p", .one), (nm "n", .one)], pbBody, .comb [.one, .one]) := by
  refine code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 192) (by decide)) ⟨_, rfl⟩ ?_
  conv => lhs; cbv
  conv => rhs; cbv
  all_goals rfl

private theorem pack_count_sub_le32 (N : BitVec 64) (hN : N.toNat ≤ 96) :
    (((N + BitVec.ofNat 64 31) >>> (5 : Nat)) * BitVec.ofNat 64 32 - N).toNat ≤ 32 := by
  have h1 : (N + BitVec.ofNat 64 31).toNat = N.toNat + 31 := by
    rw [BitVec.toNat_add, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : 31 < 2 ^ 64), Nat.mod_eq_of_lt (by omega)]
  have h2 : ((N + BitVec.ofNat 64 31) >>> (5 : Nat)).toNat = (N.toNat + 31) / 32 := by
    rw [BitVec.toNat_ushiftRight, h1]; exact Nat.shiftRight_eq_div_pow _ 5
  have h3 : (((N + BitVec.ofNat 64 31) >>> (5 : Nat)) * BitVec.ofNat 64 32).toNat = ((N.toNat + 31) / 32) * 32 := by
    rw [BitVec.toNat_mul, h2, BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega : 32 < 2 ^ 64), Nat.mod_eq_of_lt (by omega)]
  have hge : N ≤ ((N + BitVec.ofNat 64 31) >>> (5 : Nat)) * BitVec.ofNat 64 32 := by
    rw [BitVec.le_def, h3]; omega
  rw [BitVec.toNat_sub_of_le hge, h3]; omega

theorem pack_bytes_le96 :
    Inv.CalleeCostP σ guestCtx (nm "pack_bytes")
      (fun vs _ => ∃ N : BitVec 64, vs[1]? = some (.val (.word N)) ∧ N.toNat ≤ 96) 60 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, rfl, -, -, -, hB⟩ := lookupCode_two code_pb (by decide) hl
  rintro s hs ⟨hloc, N, hNvs, hNle⟩ hg
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hNvs
  subst hNvs
  have hln : s.locals.lookup (nm "n") = some (.val (.word N)) := by rw [hloc]; exact hB
  let C : BitVec 64 := (N + BitVec.ofNat 64 31) >>> (5 : Nat)
  have H : Inv.CostP σ guestCtx (fun u => u.locals.lookup (nm "n") = some (.val (.word N))) pbBody 60 := by
    unfold pbBody
    refine Inv.costP_dec fun u _ hun vc hvc _ => ?_
    have hvc' : vc = .val (.word C) := by
      have hadd := ev_add2 (by rw [ev_lv]; exact hun) (ev_cw u 31)
      have hsh : ev u (.shift .lsr (.op .add [lv (nm "n"), cw 31]) (cw 5)) = some (.val (.word C)) := by
        simp only [ev, evalHOLFinite, evalHOLExact] at hadd ⊢
        rw [hadd]
        simp only [cw, wordShiftHOL, BitVec.toNat_ofNat]
        rfl
      rw [hsh] at hvc; exact (Option.some.inj hvc).symm
    subst hvc'
    refine (Band.costP_decCallT (Bk := (1 + tinyCopy 96 + 0) + ((1 + tinyCopy 32 + 0) + 0))
      c_alloc fun u1 _ hu1 vb st1 => ?_).mono (by decide +kernel)
    have h1n : (setVarHOLFinite (nm "buf") vb { st1 with locals := u1.locals }).locals.lookup (nm "n") =
        some (.val (.word N)) := by
      rw [hu1, lk_set_ne _ _ (by decide), lk_set_ne _ _ (by decide)]; exact hun
    have h1c : (setVarHOLFinite (nm "buf") vb { st1 with locals := u1.locals }).locals.lookup (nm "count") =
        some (.val (.word C)) := by
      rw [hu1, lk_set_ne _ _ (by decide), lk_set_self]
    refine (costP_callD_seq (P := fun t => t.locals.lookup (nm "n") = some (.val (.word N)) ∧
        t.locals.lookup (nm "count") = some (.val (.word C)))
      (memcpy_tiny (M := 96) (by decide) guestCtx_code)
      (fun t _ ⟨htn, _⟩ vs hvs _ => ?_)
      (fun t1 t2 h1 hloc => by rw [hloc]; exact h1)
      (costP_callD_seq (P := fun t => t.locals.lookup (nm "n") = some (.val (.word N)) ∧
          t.locals.lookup (nm "count") = some (.val (.word C)))
        (memzero_tiny (M := 32) (by decide) guestCtx_code)
        (fun t _ ⟨htn, htc⟩ vs hvs _ => ?_)
        (fun t1 t2 h1 hloc => by rw [hloc]; exact h1)
        (Inv.costP_of_cost (cost_return _)))).pre (fun t _ ht => by subst ht; exact ⟨h1n, h1c⟩)
    · obtain ⟨v1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs
      obtain ⟨v2, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
      obtain ⟨v3, r3, rfl, h3, hr3⟩ := evs_cons_inv hr2
      rw [evs_nil] at hr3; cases hr3
      rw [ev_lv, htn] at h3; cases h3
      exact ⟨N, rfl, hNle⟩
    · obtain ⟨v1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs
      obtain ⟨v2, r2, rfl, h2, hr2⟩ := evs_cons_inv hr1
      rw [evs_nil] at hr2; cases hr2
      have hmul : ev t (.panop .mul [lv (nm "count"), cw 32]) = some (.val (.word (C * BitVec.ofNat 64 32))) :=
        ev_mul2 (by rw [ev_lv]; exact htc) (ev_cw t 32)
      have hsub := ev_sub2 hmul (by rw [ev_lv]; exact htn)
      rw [hsub] at h2; cases h2
      exact ⟨C * BitVec.ofNat 64 32 - N, rfl, pack_count_sub_le32 N hNle⟩
  exact H s hs hln hg

private def hbvBody : ProgHOL 64 :=
  .seq (.ite (.cmp .notLower (cw 32) (lv (nm "n")))
    (.seq (callD (nm "memzero") [lv (nm "out"), cw 32])
      (.seq (callD (nm "memcpy") [lv (nm "out"), lv (nm "p"), lv (nm "n")])
        (.return (cw 0))))
    .skip)
  (.decCall (nm "mark") .one (nm "heap_mark") []
    (.decCall (nm "pk") (.comb [.one, .one]) (nm "pack_bytes") [lv (nm "p"), lv (nm "n")]
      (.seq (callD (nm "merkleize") [.rfield 0 (lv (nm "pk")), .rfield 1 (lv (nm "pk")), .rfield 1 (lv (nm "pk")), lv (nm "out")])
        (.seq (callD (nm "heap_release") [lv (nm "mark")])
          (.return (cw 0))))))

private theorem code_hbv :
    guestCode (nm "htr_bytes_vector") = some ([(nm "p", .one), (nm "n", .one), (nm "out", .one)], hbvBody, .one) := by
  refine code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 193) (by decide)) ⟨_, rfl⟩ ?_
  conv => lhs; cbv
  conv => rhs; cbv
  all_goals rfl

private theorem hoare_hbv_then {P : State σ → Prop} :
    Hoare σ guestCtx P
      (.seq (callD (nm "memzero") [lv (nm "out"), cw 32])
        (.seq (callD (nm "memcpy") [lv (nm "out"), lv (nm "p"), lv (nm "n")])
          (.return (cw 0))))
      (fun r _ => r = none → False) := by
  intro u hu _ htr hr
  revert htr hr
  rw [evaluateHOLFiniteState_eq_evaluate_def]
  dsimp only
  cases h1 : evaluateHOLFiniteState u (callD (nm "memzero") [lv (nm "out"), cw 32]) with
  | mk r1 t1 =>
    dsimp only
    cases r1 with
    | none =>
      rw [evaluateHOLFiniteState_eq_evaluate_def]
      dsimp only
      cases h2 : evaluateHOLFiniteState t1 (callD (nm "memcpy") [lv (nm "out"), lv (nm "p"), lv (nm "n")]) with
      | mk r2 t2 =>
        dsimp only
        cases r2 with
        | none =>
          rw [evaluateHOLFiniteState_return]
          dsimp only
          split
          · intro _ h; cases h
          · split <;> (intro _ h; cases h)
        | some _ => intro _ h; cases h
    | some _ => intro _ h; cases h

theorem htr_bytes_vector_le32 :
    Inv.CalleeCostP σ guestCtx (nm "htr_bytes_vector")
      (fun vs _ => ∃ N : BitVec 64, vs[1]? = some (.val (.word N)) ∧ N.toNat ≤ 32) 45 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, hB, -⟩ :=
    lookupCode_three code_hbv (by decide) (by decide) (by decide) hl
  rintro s hs ⟨hloc, N, hNvs, hNle⟩ hg
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hNvs
  subst hNvs
  have hln : s.locals.lookup (nm "n") = some (.val (.word N)) := by rw [hloc]; exact hB
  have H : Inv.CostP σ guestCtx (fun u => u.locals.lookup (nm "n") = some (.val (.word N))) hbvBody 45 := by
    unfold hbvBody
    refine Inv.CostP.mono (Inv.costP_seq (Ba := 45) (Bb := 0) (R := fun _ => False) ?_ ?_ (costP_false' (B := 0) fun _ h => h)) (by omega)
    · refine Inv.CostP.mono (Inv.costP_ite (Ba := 45) (Bb := 0) ?_ (costP_false' (B := 0) ?_)) (by omega)
      · have hbody : Inv.CostP σ guestCtx (fun u => u.locals.lookup (nm "n") = some (.val (.word N)))
            (.seq (callD (nm "memzero") [lv (nm "out"), cw 32])
              (.seq (callD (nm "memcpy") [lv (nm "out"), lv (nm "p"), lv (nm "n")]) (.return (cw 0))))
            ((1 + tinyCopy 32 + 0) + ((1 + tinyCopy 32 + 0) + 0)) := by
          refine costP_callD_seq (memzero_tiny (M := 32) (by decide) guestCtx_code)
            (fun u _ _ vs hvs _ => ?_) (fun u1 u2 h1 hloc => by rw [hloc]; exact h1)
            (costP_callD_seq (memcpy_tiny (M := 32) (by decide) guestCtx_code)
              (fun u _ hun vs hvs _ => ?_) (fun u1 u2 h1 hloc => by rw [hloc]; exact h1)
              (Inv.costP_of_cost (cost_return _)))
          · obtain ⟨v1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs
            obtain ⟨v2, r2, rfl, h2, hr2⟩ := evs_cons_inv hr1
            rw [evs_nil] at hr2; cases hr2; rw [ev_cw] at h2; cases h2
            exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩
          · obtain ⟨v1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs
            obtain ⟨v2, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
            obtain ⟨v3, r3, rfl, h3, hr3⟩ := evs_cons_inv hr2
            rw [evs_nil] at hr3; cases hr3; rw [ev_lv, hun] at h3; cases h3
            exact ⟨N, rfl, hNle⟩
        exact (hbody.pre fun _ _ h => h.1).mono (by decide +kernel)
      · intro u ⟨hun, hc⟩
        obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
        rw [ev_cw] at hx; rw [ev_lv, hun] at hy; cases hx; cases hy
        simp [wordCmpHOL, BitVec.lt_def] at hxy; omega
    · refine Spec.hoare_ite hoare_hbv_then (hoare_false' ?_)
      intro u ⟨hun, hc⟩
      obtain ⟨x, y, hx, hy, hxy⟩ := cmp_false hc
      rw [ev_cw] at hx; rw [ev_lv, hun] at hy; cases hx; cases hy
      simp [wordCmpHOL, BitVec.lt_def] at hxy; omega
  exact H s hs hln hg

theorem htr_bytes_vector_le96 :
    Inv.CalleeCostP σ guestCtx (nm "htr_bytes_vector")
      (fun vs _ => ∃ N : BitVec 64, vs[1]? = some (.val (.word N)) ∧ N.toNat ≤ 96) 21273510400 := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, A, B, C, rfl, -, -, -, -, hB, -⟩ :=
    lookupCode_three code_hbv (by decide) (by decide) (by decide) hl
  rintro s hs ⟨hloc, N, hNvs, hNle⟩ hg
  simp only [List.getElem?_cons_succ, List.getElem?_cons_zero, Option.some.injEq] at hNvs
  subst hNvs
  have hln : s.locals.lookup (nm "n") = some (.val (.word N)) := by rw [hloc]; exact hB
  have H : Inv.CostP σ guestCtx (fun u => u.locals.lookup (nm "n") = some (.val (.word N))) hbvBody 21273510400 := by
    unfold hbvBody
    refine (Inv.costP_seq (Ba := 45) (Bb := 21273510345)
      (R := fun u => u.locals.lookup (nm "n") = some (.val (.word N))) ?_ ?_ ?_).mono (by omega)
    · refine Inv.CostP.mono (Inv.costP_ite (Ba := 45) (Bb := 0) ?_ (Inv.costP_of_cost cost_skip)) (by omega)
      have hbody : Inv.CostP σ guestCtx (fun u => u.locals.lookup (nm "n") = some (.val (.word N)) ∧ N.toNat ≤ 32)
          (.seq (callD (nm "memzero") [lv (nm "out"), cw 32])
            (.seq (callD (nm "memcpy") [lv (nm "out"), lv (nm "p"), lv (nm "n")]) (.return (cw 0))))
          ((1 + tinyCopy 32 + 0) + ((1 + tinyCopy 32 + 0) + 0)) := by
        refine costP_callD_seq (memzero_tiny (M := 32) (by decide) guestCtx_code)
          (fun u _ _ vs hvs _ => ?_) (fun u1 u2 h1 hloc => ⟨by rw [hloc]; exact h1.1, h1.2⟩)
          (costP_callD_seq (memcpy_tiny (M := 32) (by decide) guestCtx_code)
            (fun u _ ⟨hun, h32⟩ vs hvs _ => ?_) (fun u1 u2 h1 hloc => ⟨by rw [hloc]; exact h1.1, h1.2⟩)
            (Inv.costP_of_cost (cost_return _)))
        · obtain ⟨v1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs
          obtain ⟨v2, r2, rfl, h2, hr2⟩ := evs_cons_inv hr1
          rw [evs_nil] at hr2; cases hr2; rw [ev_cw] at h2; cases h2
          exact ⟨BitVec.ofNat 64 32, rfl, by decide⟩
        · obtain ⟨v1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs
          obtain ⟨v2, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
          obtain ⟨v3, r3, rfl, h3, hr3⟩ := evs_cons_inv hr2
          rw [evs_nil] at hr3; cases hr3; rw [ev_lv, hun] at h3; cases h3
          exact ⟨N, rfl, h32⟩
      refine (hbody.pre fun u _ ⟨hun, hc⟩ => ?_).mono (by decide +kernel)
      obtain ⟨w, hw, hw0⟩ := hc
      obtain ⟨x, y, hx, hy, hxy⟩ := cmp_true hw hw0
      rw [ev_cw] at hx; rw [ev_lv, hun] at hy; cases hx; cases hy
      simp [wordCmpHOL, BitVec.lt_def] at hxy
      exact ⟨hun, by omega⟩
    · refine Spec.hoare_ite (hoare_post hoare_hbv_then fun _ _ _ _ h hr => False.elim (h hr))
        (hoare_skip fun u _ h _ => h.1)
    · refine (Band.costP_decCallT (Bk := 21273510344) c_heap_mark fun u1 _ hu1 vm st1 => ?_).mono (by omega)
      have h1n : (setVarHOLFinite (nm "mark") vm { st1 with locals := u1.locals }).locals.lookup (nm "n") =
          some (.val (.word N)) := by rw [lk_set_ne _ _ (by decide)]; exact hu1
      have htail : Inv.CostP σ guestCtx (fun t => t.locals.lookup (nm "n") = some (.val (.word N)))
          (.decCall (nm "pk") (.comb [.one, .one]) (nm "pack_bytes") [lv (nm "p"), lv (nm "n")]
            (.seq (callD (nm "merkleize") [.rfield 0 (lv (nm "pk")), .rfield 1 (lv (nm "pk")), .rfield 1 (lv (nm "pk")), lv (nm "out")])
              (.seq (callD (nm "heap_release") [lv (nm "mark")]) (.return (cw 0)))))
          (1 + 60 + ((1 + 21273510264 + 0) + ((1 + 0 + 0) + 0))) := by
        refine Band.costP_decCall pack_bytes_le96 (fun t _ ht vs hvs _ => ?_) (funSpec_true _)
          (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost
            (cost_seq (cost_call (Bh := 0) c_merkleize (fun _ _ _ _ h => by cases h))
              (cost_seq (cost_call (Bh := 0) c_heap_release (fun _ _ _ _ h => by cases h)) (cost_return _))))
        obtain ⟨v1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs
        obtain ⟨v2, r2, rfl, h2, hr2⟩ := evs_cons_inv hr1
        rw [evs_nil] at hr2; cases hr2; rw [ev_lv, ht] at h2; cases h2
        exact ⟨N, rfl, hNle⟩
      exact (htail.pre fun t _ ht => by subst ht; exact h1n).mono (by omega)
  exact H s hs hln hg

/-! ## 5. Six fixed-field HTR functions (`htr_withdrawal`, `htr_deposit`, `htr_wdreq`, `htr_cons`, `htr_bdep`, `htr_bexit`) -/

private theorem hbv_arg_le32 {k : Nat} (hk : k ≤ 32) {s : State σ} {a b : ExpHOL 64} {vs : List (ValueHOL 64)}
    (hvs : evs s [a, cw k, b] = some vs) : ∃ N : BitVec 64, vs[1]? = some (.val (.word N)) ∧ N.toNat ≤ 32 := by
  obtain ⟨v1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs
  obtain ⟨v2, r2, rfl, h2, hr2⟩ := evs_cons_inv hr1
  obtain ⟨v3, r3, rfl, -, hr3⟩ := evs_cons_inv hr2
  rw [evs_nil] at hr3; cases hr3; rw [ev_cw] at h2; cases h2
  exact ⟨BitVec.ofNat 64 k, rfl, by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]; exact hk⟩

private theorem hbv_arg_le96 {k : Nat} (hk : k ≤ 96) {s : State σ} {a b : ExpHOL 64} {vs : List (ValueHOL 64)}
    (hvs : evs s [a, cw k, b] = some vs) : ∃ N : BitVec 64, vs[1]? = some (.val (.word N)) ∧ N.toNat ≤ 96 := by
  obtain ⟨v1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs
  obtain ⟨v2, r2, rfl, h2, hr2⟩ := evs_cons_inv hr1
  obtain ⟨v3, r3, rfl, -, hr3⟩ := evs_cons_inv hr2
  rw [evs_nil] at hr3; cases hr3; rw [ev_cw] at h2; cases h2
  exact ⟨BitVec.ofNat 64 k, rfl, by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]; exact hk⟩

private theorem mc_arg_le32 {k : Nat} (hk : k ≤ 32) {s t : State σ} {a b : ExpHOL 64} {vs : List (ValueHOL 64)}
    (hvs : evs s [a, b, cw k] = some vs) : CopyPreM 32 vs t := by
  obtain ⟨v1, r1, rfl, -, hr1⟩ := evs_cons_inv hvs
  obtain ⟨v2, r2, rfl, -, hr2⟩ := evs_cons_inv hr1
  obtain ⟨v3, r3, rfl, h3, hr3⟩ := evs_cons_inv hr2
  rw [evs_nil] at hr3; cases hr3; rw [ev_cw] at h3; cases h3
  exact ⟨BitVec.ofNat 64 k, rfl, by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt (by omega)]; exact hk⟩

private theorem tail_merkleize_cost (a1 a2 a3 a4 : ExpHOL 64) :
    Inv.CostP σ guestCtx (fun _ => True)
      (.seq (callD (nm "merkleize") [a1, a2, a3, a4])
        (.seq (callD (nm "heap_release") [lv (nm "mark")]) (.return (cw 0))))
      (1 + 21273510264 + 0 + ((1 + 0 + 0) + 0)) :=
  Inv.costP_of_cost (cost_seq (cost_call (Bh := 0) c_merkleize (fun _ _ _ _ h => by cases h))
    (cost_seq (cost_call (Bh := 0) c_heap_release (fun _ _ _ _ h => by cases h)) (cost_return _)))

private def wdBody : ProgHOL 64 :=
  .decCall (nm "mark") .one (nm "heap_mark") []
    (.decCall (nm "ch") .one (nm "alloc") [.panop .mul [cw 4, cw 32]]
      (.seq (callD (nm "htr_u64_at") [lv (nm "w"), lv (nm "ch")])
        (.seq (callD (nm "htr_u64_at") [.op .add [lv (nm "w"), cw 8], .op .add [lv (nm "ch"), cw 32]])
          (.seq (callD (nm "htr_bytes_vector") [.op .add [lv (nm "w"), cw 16], cw 20, .op .add [lv (nm "ch"), cw 64]])
            (.seq (callD (nm "htr_u64_at") [.op .add [lv (nm "w"), cw 36], .op .add [lv (nm "ch"), cw 96]])
              (.seq (callD (nm "merkleize") [lv (nm "ch"), cw 4, cw 4, lv (nm "out")])
                (.seq (callD (nm "heap_release") [lv (nm "mark")]) (.return (cw 0)))))))))

private theorem code_wd :
    guestCode (nm "htr_withdrawal") = some ([(nm "w", .one), (nm "out", .one)], wdBody, .one) := by
  refine code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 208) (by decide)) ⟨_, rfl⟩ ?_
  conv => lhs; cbv
  conv => rhs; cbv
  all_goals rfl

def bWdFast : Nat := 21273510500

theorem htr_withdrawal_fast : CalleeCost σ guestCtx (nm "htr_withdrawal") bWdFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, -, rfl, -, -, -, -⟩ := lookupCode_two code_wd (by decide) hl
  apply Inv.cost_of_costP_true
  unfold wdBody bWdFast
  refine (costP_decCall_uncond c_heap_mark (costP_decCall_uncond c_alloc
    (costP_call_uncond_seq htr_u64_at_fast (fun _ _ _ _ => trivial)
      (costP_call_uncond_seq htr_u64_at_fast (fun _ _ _ _ => trivial)
        (costP_callD_seq htr_bytes_vector_le32 (fun _ _ _ _ hvs _ => hbv_arg_le32 (by omega) hvs)
          (fun _ _ _ _ => trivial)
          (costP_call_uncond_seq htr_u64_at_fast (fun _ _ _ _ => trivial)
            (tail_merkleize_cost _ _ _ _))))))).mono (by decide +kernel)

private def depBody : ProgHOL 64 :=
  .decCall (nm "mark") .one (nm "heap_mark") []
    (.decCall (nm "ch") .one (nm "alloc") [.panop .mul [cw 5, cw 32]]
      (.seq (callD (nm "htr_bytes_vector") [lv (nm "e"), cw 48, lv (nm "ch")])
        (.seq (callD (nm "memcpy") [.op .add [lv (nm "ch"), cw 32], .op .add [lv (nm "e"), cw 48], cw 32])
          (.seq (callD (nm "htr_u64_at") [.op .add [lv (nm "e"), cw 80], .op .add [lv (nm "ch"), cw 64]])
            (.seq (callD (nm "htr_bytes_vector") [.op .add [lv (nm "e"), cw 88], cw 96, .op .add [lv (nm "ch"), cw 96]])
              (.seq (callD (nm "htr_u64_at") [.op .add [lv (nm "e"), cw 184], .op .add [lv (nm "ch"), cw 128]])
                (.seq (callD (nm "merkleize") [lv (nm "ch"), cw 5, cw 5, lv (nm "out")])
                  (.seq (callD (nm "heap_release") [lv (nm "mark")]) (.return (cw 0))))))))))

private theorem code_dep :
    guestCode (nm "htr_deposit") = some ([(nm "e", .one), (nm "out", .one)], depBody, .one) := by
  refine code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 211) (by decide)) ⟨_, rfl⟩ ?_
  conv => lhs; cbv
  conv => rhs; cbv
  all_goals rfl

def bDepFast : Nat := 63820531200

theorem htr_deposit_fast : CalleeCost σ guestCtx (nm "htr_deposit") bDepFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, -, rfl, -, -, -, -⟩ := lookupCode_two code_dep (by decide) hl
  apply Inv.cost_of_costP_true
  unfold depBody bDepFast
  refine (costP_decCall_uncond c_heap_mark (costP_decCall_uncond c_alloc
    (costP_callD_seq htr_bytes_vector_le96 (fun _ _ _ _ hvs _ => hbv_arg_le96 (by omega) hvs)
      (fun _ _ _ _ => trivial)
      (costP_callD_seq (memcpy_tiny (M := 32) (by decide) guestCtx_code)
        (fun _ _ _ _ hvs _ => mc_arg_le32 (by omega) hvs)
        (fun _ _ _ _ => trivial)
        (costP_call_uncond_seq htr_u64_at_fast (fun _ _ _ _ => trivial)
          (costP_callD_seq htr_bytes_vector_le96 (fun _ _ _ _ hvs _ => hbv_arg_le96 (by omega) hvs)
            (fun _ _ _ _ => trivial)
            (costP_call_uncond_seq htr_u64_at_fast (fun _ _ _ _ => trivial)
              (tail_merkleize_cost _ _ _ _)))))))).mono (by decide +kernel)

private def wdreqBody : ProgHOL 64 :=
  .decCall (nm "mark") .one (nm "heap_mark") []
    (.decCall (nm "ch") .one (nm "alloc") [.panop .mul [cw 3, cw 32]]
      (.seq (callD (nm "htr_bytes_vector") [lv (nm "e"), cw 20, lv (nm "ch")])
        (.seq (callD (nm "htr_bytes_vector") [.op .add [lv (nm "e"), cw 20], cw 48, .op .add [lv (nm "ch"), cw 32]])
          (.seq (callD (nm "htr_u64_at") [.op .add [lv (nm "e"), cw 68], .op .add [lv (nm "ch"), cw 64]])
            (.seq (callD (nm "merkleize") [lv (nm "ch"), cw 3, cw 3, lv (nm "out")])
              (.seq (callD (nm "heap_release") [lv (nm "mark")]) (.return (cw 0))))))))

private theorem code_wdreq :
    guestCode (nm "htr_wdreq") = some ([(nm "e", .one), (nm "out", .one)], wdreqBody, .one) := by
  refine code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 212) (by decide)) ⟨_, rfl⟩ ?_
  conv => lhs; cbv
  conv => rhs; cbv
  all_goals rfl

def bWdrFast : Nat := 42547020900

theorem htr_wdreq_fast : CalleeCost σ guestCtx (nm "htr_wdreq") bWdrFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, -, rfl, -, -, -, -⟩ := lookupCode_two code_wdreq (by decide) hl
  apply Inv.cost_of_costP_true
  unfold wdreqBody bWdrFast
  refine (costP_decCall_uncond c_heap_mark (costP_decCall_uncond c_alloc
    (costP_callD_seq htr_bytes_vector_le32 (fun _ _ _ _ hvs _ => hbv_arg_le32 (by omega) hvs)
      (fun _ _ _ _ => trivial)
      (costP_callD_seq htr_bytes_vector_le96 (fun _ _ _ _ hvs _ => hbv_arg_le96 (by omega) hvs)
        (fun _ _ _ _ => trivial)
        (costP_call_uncond_seq htr_u64_at_fast (fun _ _ _ _ => trivial)
          (tail_merkleize_cost _ _ _ _)))))).mono (by decide +kernel)

private def consBody : ProgHOL 64 :=
  .decCall (nm "mark") .one (nm "heap_mark") []
    (.decCall (nm "ch") .one (nm "alloc") [.panop .mul [cw 3, cw 32]]
      (.seq (callD (nm "htr_bytes_vector") [lv (nm "e"), cw 20, lv (nm "ch")])
        (.seq (callD (nm "htr_bytes_vector") [.op .add [lv (nm "e"), cw 20], cw 48, .op .add [lv (nm "ch"), cw 32]])
          (.seq (callD (nm "htr_bytes_vector") [.op .add [lv (nm "e"), cw 68], cw 48, .op .add [lv (nm "ch"), cw 64]])
            (.seq (callD (nm "merkleize") [lv (nm "ch"), cw 3, cw 3, lv (nm "out")])
              (.seq (callD (nm "heap_release") [lv (nm "mark")]) (.return (cw 0))))))))

private theorem code_cons :
    guestCode (nm "htr_cons") = some ([(nm "e", .one), (nm "out", .one)], consBody, .one) := by
  refine code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 213) (by decide)) ⟨_, rfl⟩ ?_
  conv => lhs; cbv
  conv => rhs; cbv
  all_goals rfl

def bConsFast : Nat := 63820531200

theorem htr_cons_fast : CalleeCost σ guestCtx (nm "htr_cons") bConsFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, -, rfl, -, -, -, -⟩ := lookupCode_two code_cons (by decide) hl
  apply Inv.cost_of_costP_true
  unfold consBody bConsFast
  refine (costP_decCall_uncond c_heap_mark (costP_decCall_uncond c_alloc
    (costP_callD_seq htr_bytes_vector_le32 (fun _ _ _ _ hvs _ => hbv_arg_le32 (by omega) hvs)
      (fun _ _ _ _ => trivial)
      (costP_callD_seq htr_bytes_vector_le96 (fun _ _ _ _ hvs _ => hbv_arg_le96 (by omega) hvs)
        (fun _ _ _ _ => trivial)
        (costP_callD_seq htr_bytes_vector_le96 (fun _ _ _ _ hvs _ => hbv_arg_le96 (by omega) hvs)
          (fun _ _ _ _ => trivial)
          (tail_merkleize_cost _ _ _ _)))))).mono (by decide +kernel)

private def bdepBody : ProgHOL 64 :=
  .decCall (nm "mark") .one (nm "heap_mark") []
    (.decCall (nm "ch") .one (nm "alloc") [.panop .mul [cw 4, cw 32]]
      (.seq (callD (nm "htr_bytes_vector") [lv (nm "e"), cw 48, lv (nm "ch")])
        (.seq (callD (nm "memcpy") [.op .add [lv (nm "ch"), cw 32], .op .add [lv (nm "e"), cw 48], cw 32])
          (.seq (callD (nm "htr_u64_at") [.op .add [lv (nm "e"), cw 80], .op .add [lv (nm "ch"), cw 64]])
            (.seq (callD (nm "htr_bytes_vector") [.op .add [lv (nm "e"), cw 88], cw 96, .op .add [lv (nm "ch"), cw 96]])
              (.seq (callD (nm "merkleize") [lv (nm "ch"), cw 4, cw 4, lv (nm "out")])
                (.seq (callD (nm "heap_release") [lv (nm "mark")]) (.return (cw 0)))))))))

private theorem code_bdep :
    guestCode (nm "htr_bdep") = some ([(nm "e", .one), (nm "out", .one)], bdepBody, .one) := by
  refine code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 214) (by decide)) ⟨_, rfl⟩ ?_
  conv => lhs; cbv
  conv => rhs; cbv
  all_goals rfl

def bBdepFast : Nat := 63820531200

theorem htr_bdep_fast : CalleeCost σ guestCtx (nm "htr_bdep") bBdepFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, -, rfl, -, -, -, -⟩ := lookupCode_two code_bdep (by decide) hl
  apply Inv.cost_of_costP_true
  unfold bdepBody bBdepFast
  refine (costP_decCall_uncond c_heap_mark (costP_decCall_uncond c_alloc
    (costP_callD_seq htr_bytes_vector_le96 (fun _ _ _ _ hvs _ => hbv_arg_le96 (by omega) hvs)
      (fun _ _ _ _ => trivial)
      (costP_callD_seq (memcpy_tiny (M := 32) (by decide) guestCtx_code)
        (fun _ _ _ _ hvs _ => mc_arg_le32 (by omega) hvs)
        (fun _ _ _ _ => trivial)
        (costP_call_uncond_seq htr_u64_at_fast (fun _ _ _ _ => trivial)
          (costP_callD_seq htr_bytes_vector_le96 (fun _ _ _ _ hvs _ => hbv_arg_le96 (by omega) hvs)
            (fun _ _ _ _ => trivial)
            (tail_merkleize_cost _ _ _ _))))))).mono (by decide +kernel)

private def bexitBody : ProgHOL 64 :=
  .decCall (nm "mark") .one (nm "heap_mark") []
    (.decCall (nm "ch") .one (nm "alloc") [.panop .mul [cw 2, cw 32]]
      (.seq (callD (nm "htr_bytes_vector") [lv (nm "e"), cw 20, lv (nm "ch")])
        (.seq (callD (nm "htr_bytes_vector") [.op .add [lv (nm "e"), cw 20], cw 48, .op .add [lv (nm "ch"), cw 32]])
          (.seq (callD (nm "merkleize") [lv (nm "ch"), cw 2, cw 2, lv (nm "out")])
            (.seq (callD (nm "heap_release") [lv (nm "mark")]) (.return (cw 0)))))))

private theorem code_bexit :
    guestCode (nm "htr_bexit") = some ([(nm "e", .one), (nm "out", .one)], bexitBody, .one) := by
  refine code_of_entry (List.getElem_mem (l := Guest.Software.guestAst) (n := 215) (by decide)) ⟨_, rfl⟩ ?_
  conv => lhs; cbv
  conv => rhs; cbv
  all_goals rfl

def bBexFast : Nat := 42547020900

theorem htr_bexit_fast : CalleeCost σ guestCtx (nm "htr_bexit") bBexFast := by
  intro vs body callee rs hl
  rw [guestCtx_code] at hl
  obtain ⟨rfl, -, -, -, rfl, -, -, -, -⟩ := lookupCode_two code_bexit (by decide) hl
  apply Inv.cost_of_costP_true
  unfold bexitBody bBexFast
  refine (costP_decCall_uncond c_heap_mark (costP_decCall_uncond c_alloc
    (costP_callD_seq htr_bytes_vector_le32 (fun _ _ _ _ hvs _ => hbv_arg_le32 (by omega) hvs)
      (fun _ _ _ _ => trivial)
      (costP_callD_seq htr_bytes_vector_le96 (fun _ _ _ _ hvs _ => hbv_arg_le96 (by omega) hvs)
        (fun _ _ _ _ => trivial)
        (tail_merkleize_cost _ _ _ _))))).mono (by decide +kernel)

end InitECandidate.Solver.CallLd.HtrSmallFast
