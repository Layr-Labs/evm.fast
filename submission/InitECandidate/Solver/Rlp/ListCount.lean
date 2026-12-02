import InitECandidate.Solver.Rlp.Amort
import InitECandidate.Solver.Rlp.Hdr
import InitECandidate.Solver.Spec.WalkGuest

/-!
# `rlp_list_count` in the guest: amortized over the hits of the list

`Spec.lc_callee` with the guest domain (`2^35` bytes), `rlp_item_header ≤ 32` (`Rlp.hdr_callee`) and the accepted
prices of `scratch_alloc` / `scratch_mark` / `scratch_release`: `lcP ≈ 1.3 × 10^13` (was `(2^35 + 9) ·
rlp_item_total ≈ 8.7 × 10^22`).
-/

set_option autoImplicit false
set_option maxRecDepth 100000
set_option maxHeartbeats 0

namespace InitECandidate.Solver.Rlp
open Flapjack Flapjack.PanSemStateFiniteExact
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

variable {σ : Type}

abbrev lcP : Nat := (2 * lcK 32 2 0 0 + 1) * (2 ^ 35 + 8) + lcK 32 2 0 0 + 1 + 0

theorem lc_guest : CalleeCost σ guestCtx (nm "rlp_list_count") lcP :=
  lc_callee guestCtx_code (guest_domIn' rfl) (by decide) hdr_callee
    (calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (f := nm "scratch_alloc") (B := 2) (by rfl))
    (calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (f := nm "scratch_mark") (B := 0) (by rfl))
    (calleeCost_of_tbl (Shards.finalState_sound_guest (σ := σ)).1 (f := nm "scratch_release") (B := 0) (by rfl))

theorem lcP_eq : lcP = 12884901891188 := by decide

end InitECandidate.Solver.Rlp
