import InitE
import InitECandidate.Solver.PanDirect.GuestInstance

namespace InitE.Challenge
open Flapjack

/-- The direct-ROM submission compiled from `Guest.Software.guestAst` via `PanDirect`,
claimed at a finite step bound (`bootSteps + 11211 * bMain`). -/
def submission : InitE.Submission :=
  InitECandidate.Solver.PanDirect.guestSubmission

/-- The certified step bound. -/
def claimedScore : InitE.NatE := .finite 2877126040622453568713643058620

theorem certificate : InitE.Certificate submission claimedScore :=
  InitECandidate.Solver.PanDirect.guest_certificate

end InitE.Challenge
