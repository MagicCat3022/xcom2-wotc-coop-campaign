// A guest claims slot 1 of a two-player campaign, the slot it remembers from another campaign of this host. Player 1's
// game holds slot 1 and answers the roll call the claim starts, so it is a live game and the claimant is another
// player: it gets slot 2 and counts, and the campaign has three players. Both guests leave; the claimant joins again,
// claims slot 2 and gets it, though slot 1 is free.
// Break: the host counts no guest that claims a slot the campaign counts (CoopJoin.AnswerHello), so the campaign keeps
// two players and the claimant's next hello gets slot 1.
class CoopTest_HelloClaimantOfLiveSlotCounted extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_CoopCampaign Coop;

	HostRuleset();
	HostBeforeHellos();
	Frame = NewFrame();
	Coop = XComGameState_CoopCampaign(Frame.CreateNewStateObject(class'XComGameState_CoopCampaign'));
	Coop.PlayerCount = 2;
	Submit(Frame);
	Hello(11, 1);

	Hello(12, 1);
	class'CoopRole'.default.RollReplies = Ints(1);
	class'CoopRole'.static.RollCallDone();
	ExpectInt("players", class'XComGameState_CoopCampaign'.static.Get().PlayerCount, 3);

	class'CoopJoin'.default.ClosedCount = 2;
	RollCallUnanswered();
	Hello(12, 2);
	ExpectInts("guest slots connected", class'CoopRole'.default.ConnectedSlots, Ints(2));
}
