import InitECandidate.Solver.Walk.HFind23
import InitECandidate.Solver.Tight.Find
import InitECandidate.Solver.Improvements.CompactChildEffects
import InitECandidate.Solver.Improvements.CompactCreateFinish
import InitECandidate.Solver.MemSafe.Wire.Guest
import InitECandidate.Solver.Walk.HFind
import InitECandidate.Solver.MemSafe.Frames.FinRb

/-!
# Wiring: the callee costs of `finish_child`

`finBsGuest`: the callee bounds of `finish_child` in the challenge context. They are discharged
(`Frames.FinCosts`) for `guestHooksR` in `Wire/FinCostsR.lean`. They come in three kinds:

* fifteen all-states costs, read off the kernel-checked cost table with `calleeCost_guest`. Each
  literal below is the table's entry; `decide_cbv` checks it against `Shards.finalState`;
* the conditional cost of `rollback_child_access`, from `Frames.rb_condCost` with the guest
  fold hypotheses (`foldOK_guest`), the htab hook laws (`htabHooks_guest`) and the table cost
  of `htab_del`;
* the conditional cost of `create_finish` at its summary precondition (`Frames.cf_condCost`):
  `set_code` is priced under `G` (`Dst.sc_cost`) instead of its table price;
* the conditional cost of `incorporate_child_on_success` at its summary precondition
  (`Inc.ios_condCost`): the child's deletion table is a live `Γ` table, so `htab_union_into`
  takes `Dst.un_cost`'s bound instead of its 2^64-iteration table price.
-/

set_option maxRecDepth 1000000
set_option maxHeartbeats 0
set_option cbv.maxSteps 4000000000
set_option cbv.warning false

namespace InitECandidate.Solver.MemSafe.Wire
open Flapjack Flapjack.PanSemStateFiniteExact
open Flapjack.Pancake.PanLang (MlS)
open InitECandidate.Solver.SourceCost InitECandidate.Solver.Spec

/-- The `finish_child` callee bounds in the challenge context: the cost table's literals, and
`rollback_child_access`'s conditional bound with `htab_del`'s table cost. -/
def finBsGuest : Frames.FinBs where
  sr := 1267650669034584834160323466304
  rf := 0
  fh := 0
  cf := 620291040923874532148456
  rb := 2 + 2 * (576460752303423488 * (44023414832 + 2))
  ie := 0
  cr := 1
  sd := 73786976294838206472
  sp := 73786976294838206472
  ios := 178263366026774216050936056726
  au := 18446744073709551622
  mn := 0
  mc := 73786976294838206468
  scr := 0
  fmr := 0
  pc := 0

end InitECandidate.Solver.MemSafe.Wire

