import InitECandidate.Solver.Pair.PrePc
import InitECandidate.Solver.Band.Rules

/-!
# `bn254_pairing_check` and `pre_alt_bn128_pairing_check` with bounded `ecp_is_inf`

The four `ecp_is_inf(k, pt)` calls inside `bn254_pairing_check`'s pair loop pass literal `k ∈ {1, 2}`,
for which `KeyF.cF` already gives `35` / `67` ticks instead of the `2^64 + 3` table entry.
This reduces the pair-loop body from `7.38 × 10^19` to `2.20 × 10^12`, dropping `pre_alt_bn128_pairing_check`
from `1.32 × 10^28` to `1.96 × 10^25` (below `pre_modexp`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option cbv.maxSteps 40000000000
set_option cbv.warning false

namespace InitECandidate.Solver.Pair
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

section
variable {σ : Type}

private theorem infDecCall {x : MlS} {k B Bk : Nat} {pt : ExpHOL 64} {rest : ProgHOL 64}
    (hk : k < 2 ^ 64)
    (hc : Inv.CalleeCostP σ guestCtx (nm "ecp_is_inf") (InitECandidate.Solver.KeyF.PreB 0 k) B)
    (hrest : Cost σ guestCtx rest Bk) :
    Cost σ guestCtx (.decCall x .one (nm "ecp_is_inf") [cw k, pt] rest) (1 + B + Bk) := by
  apply Inv.cost_of_costP_true
  refine Band.costP_decCall hc ?_ (funSpec_true _) (fun _ _ _ _ _ _ _ _ _ _ _ => Inv.costP_of_cost hrest)
  intro s _ _ vs hvs _
  obtain ⟨v0, r, rfl, h0, -⟩ := evs_cons_inv hvs
  rw [ev_cw] at h0
  cases h0
  exact ⟨BitVec.ofNat 64 k, rfl, by rw [BitVec.toNat_ofNat, Nat.mod_eq_of_lt hk]⟩

private theorem inf1_c : Inv.CalleeCostP σ guestCtx (nm "ecp_is_inf") (InitECandidate.Solver.KeyF.PreB 0 1) 35 :=
  InitECandidate.Solver.KeyF.tCL_sound InitECandidate.Solver.KeyF.cF_ok _ _ _ _ (by decide_cbv)

private theorem inf2_c : Inv.CalleeCostP σ guestCtx (nm "ecp_is_inf") (InitECandidate.Solver.KeyF.PreB 0 2) 67 :=
  InitECandidate.Solver.KeyF.tCL_sound InitECandidate.Solver.KeyF.cF_ok _ _ _ _ (by decide_cbv)

theorem cost19_fast : Cost σ guestCtx pcS19 2199368723593 := by
  have s := fun {p} {B} (h : CallLd.costS tbC p = some B) => CallLd.costS_sound (σ := σ) tbC_sound p B h
  have h41 := iteE (p := pcS41) ⟨_, rfl⟩
    (fun _ => cost_ite (KeyF.costT (p := pcS42) (B := 345352472) (by decide_cbv)) (s lskip))
  have h40 := seqE (p := pcS40) rfl (cost_seq h41 (s l40a))
  have h39 : Cost σ guestCtx pcS39 _ := infDecCall (by decide) inf2_c h40
  have h38 : Cost σ guestCtx pcS38 _ := infDecCall (by decide) inf1_c h39
  have h35 : Cost σ guestCtx pcS35 _ := cost_seq (s l36) h38
  have h34 : Cost σ guestCtx pcS34 _ := infDecCall (by decide) inf2_c h35
  have h33 := seqE (p := pcS33) rfl (cost_seq (mulCall (p := pcS33) ⟨_, _, rfl, by decide, by decide⟩) h34)
  have h30 : Cost σ guestCtx pcS30 _ := cost_seq (s l31) h33
  have h29 : Cost σ guestCtx pcS29 _ := infDecCall (by decide) inf1_c h30
  have h28 := seqE (p := pcS28) rfl (cost_seq (mulCall (p := pcS28) ⟨_, _, rfl, by decide, by decide⟩) h29)
  have h25 : Cost σ guestCtx pcS25 _ := cost_seq (s l26) h28
  have h24 : Cost σ guestCtx pcS24 _ :=
    cost_decCall (KeyF.tblF (f := nm "bn254_parse_g2") (B := 66080) (by decide_cbv)) h25
  have h21 : Cost σ guestCtx pcS21 _ := cost_seq (s l22) h24
  have h20 : Cost σ guestCtx pcS20 _ :=
    cost_decCall (KeyF.tblF (f := nm "bn254_parse_g1") (B := 49273) (by decide_cbv)) h21
  have h19 : Cost σ guestCtx pcS19 _ := cost_dec h20
  exact Cost.mono h19 (by omega)

theorem cost18D_fast : Cost σ guestCtx pcS18 (((2 ^ 35 + 8 + 191) / 192 + 1) * (2199368723593 + 1)) := by
  have hb : Cost σ guestCtx (plBody pcS21) 2199368723593 := cost19_fast
  exact cost_while_plD hb steps19 keeps19

abbrev pcInner3 : Nat :=
  ((2 ^ 35 + 8 + 191) / 192 + 1) * (2199368723593 + 1) + c472

abbrev pcPrice3 : Nat :=
  7 + (1 + 0 + (11 * 3 + (73786976294838206470 + (73786976294838206470 + pcInner3))))

theorem cost03 : Cost σ guestCtx pcS0 pcPrice3 := by
  have h16 : Cost σ guestCtx pcS16 pcInner3 := cost_dec (cost_seq cost18D_fast cost472)
  have h13 : Cost σ guestCtx pcS13 (73786976294838206470 + (73786976294838206470 + pcInner3)) :=
    cost_seq (CallLd.costS_sound tbC_sound _ _ (leafFe _))
      (cost_seq (CallLd.costS_sound tbC_sound _ _ (leafFe _)) (cost_dec h16))
  have a := tbC_sound (σ := σ) _ _ alloc2
  have h2 : Cost σ guestCtx pcS2 (11 * 3 + (73786976294838206470 + (73786976294838206470 + pcInner3))) := by
    have h : Cost σ guestCtx pcS2 (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (1 + 2 + (73786976294838206470 + (73786976294838206470 + pcInner3))))))))))))) :=
      cost_decCall a (cost_decCall a (cost_decCall a (cost_decCall a (cost_decCall a (cost_decCall a
        (cost_decCall a (cost_decCall a (cost_decCall a (cost_decCall a (cost_decCall a h13))))))))))
    exact Cost.mono h (by omega)
  exact cost_seq (CallLd.costS_sound tbC_sound _ _ leafInit)
    (cost_decCall (tbC_sound _ _ mark0) h2)

theorem pc_cost3 : CalleeCost σ guestCtx (nm "bn254_pairing_check") pcPrice3 := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_pcB] at h
  have : actual = pcS0 := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  exact cost03

abbrev ppPrice3 : Nat := 19593879511418791878077196

theorem pp_cost3 : CalleeCost σ guestCtx (nm "pre_alt_bn128_pairing_check") ppPrice3 := by
  intro vs actual callee rs lookup
  obtain ⟨ps, h⟩ := InitECandidate.Solver.SourceCost.lookupCode_some lookup
  rw [guestCtx_code, code_pp] at h
  have : actual = ppBody := (congrArg (fun entry => entry.2.1) (Option.some.inj h)).symm
  rw [this]
  have h7 : Cost σ guestCtx ppS7 73786976294838206472 := CallLd.costS_sound tbD_sound _ _ ppS7_c
  have h6 : Cost σ guestCtx ppS6 (1 + pcPrice3 + 73786976294838206472) := cost_decCall pc_cost3 h7
  have h5 : Cost σ guestCtx ppS5 0 := CallLd.costS_sound tbD_sound _ _ ppS5_c
  have h4 : Cost σ guestCtx ppS4 (0 + (1 + pcPrice3 + 73786976294838206472)) := cost_seq h5 h6
  have hcg : CalleeCost σ guestCtx (nm "charge_gas") 0 := tbC_sound _ _ (by decide_cbv)
  have h3 : Cost σ guestCtx ppS3 ((1 + 0 + 0) + (0 + (1 + pcPrice3 + 73786976294838206472))) :=
    cost_seq (cost_call (Bh := 0) hcg (by intro _ _ _ _ h; cases h)) h4
  have hudm : CalleeCost σ guestCtx (nm "udivmod") 18446744073709551618 := tbC_sound _ _ (by decide_cbv)
  have h2 : Cost σ guestCtx ppS2 (1 + 18446744073709551618 + ((1 + 0 + 0) + (0 + (1 + pcPrice3 + 73786976294838206472)))) :=
    cost_decCall hudm h3
  exact Cost.mono (cost_dec (cost_dec h2)) (by decide)

end

#print axioms pc_cost3
#print axioms pp_cost3

end InitECandidate.Solver.Pair
