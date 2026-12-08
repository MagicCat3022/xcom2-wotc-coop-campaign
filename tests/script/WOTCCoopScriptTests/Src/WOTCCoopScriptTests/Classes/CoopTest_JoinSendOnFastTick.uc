// A guest's join on the Avenger sends the campaign at a deadline (CoopLink.JoinSendAt). The link's one-second Tick
// checked it only once a second, so a 3 s wait took 4.0 to 5.0 s in the lab (n about 290); the fast tick
// (CoopLinkTimer.FAST_SECONDS) sends it once the deadline has passed.
// Break: the join's deadline goes back to the one-second Tick (CoopLink.FastTick does not send it).
class CoopTest_JoinSendOnFastTick extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;

	Net = TestNet();
	HostBeforeHellos();
	BatonPlayers(0, Ints(1));
	class'CoopLink'.default.LeaveAt = 0;
	class'CoopLink'.default.bJoinSendPending = true;
	class'CoopLink'.default.JoinSendAt = class'CoopLink'.static.Now() + 1.0;
	class'CoopLink'.static.FastTick();
	Expect(class'CoopLink'.default.bJoinSendPending, "the campaign went out before its deadline");
	class'CoopLink'.default.JoinSendAt = class'CoopLink'.static.Now();
	class'CoopLink'.static.FastTick();
	Expect(!class'CoopLink'.default.bJoinSendPending, "the campaign did not go out at its deadline");
	ExpectInts("guests the campaign waits for", class'CoopTacticalNet'.default.CampaignAckSlots, Ints(1));
	BatonPlayers(0);
}
