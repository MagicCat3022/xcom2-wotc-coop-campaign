// A guest that holds the token streams the frames of its action to the host one send at a time: the next send waits
// until the host acknowledged the last one.
// Break: CoopSharedTurn.GuestStreamDue drops the check that no acknowledgement is missing.
class CoopTest_SharedGuestStreamOneInFlight extends CoopScriptTest;

function Run()
{
	SharedTurnGuest(1);
	class'CoopSharedTurn'.default.bLease = true;
	class'CoopSharedTurn'.default.bActed = true;
	class'CoopSharedTurn'.default.FramesAtGrant = 5;
	class'CoopSharedTurn'.default.StreamedFrames = 8;
	Expect(!class'CoopSharedTurn'.static.GuestStreamDue(12, 1, false), "the guest streamed while the host had not acknowledged the last send");
	Expect(class'CoopSharedTurn'.static.GuestStreamDue(12, 0, false), "the guest did not stream frames past its last send after the host acknowledged it");
}
