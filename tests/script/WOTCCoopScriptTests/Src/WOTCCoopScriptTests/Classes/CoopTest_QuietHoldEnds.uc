// A held slot whose guest does not come back within HoldSeconds (12 s) leaves the normal way: the roll call starts.
// Break: TickHolds never ends a hold, or ends it early.
class CoopTest_QuietHoldEnds extends CoopScriptTest;

function Run()
{
	HostWithTwoGuests();
	QuietMission();
	SetNow(97);
	class'CoopQuietLink'.static.HostHeard(1);
	SetNow(100);
	EngineCloses(0);
	SetNow(111.9);
	class'CoopQuietLink'.static.TickHolds(111.9);
	Expect(class'CoopQuietLink'.static.Held(1), "the hold ended 11.9 s after the close");
	ExpectInt("roll calls before HoldSeconds", class'CoopRole'.default.RollToken, 0);
	SetNow(112.1);
	class'CoopQuietLink'.static.TickHolds(112.1);
	Expect(!class'CoopQuietLink'.static.Held(1), "the hold lasts past HoldSeconds");
	Expect(class'CoopRole'.default.RollToken > 0, "no roll call for a guest that did not come back");
}
