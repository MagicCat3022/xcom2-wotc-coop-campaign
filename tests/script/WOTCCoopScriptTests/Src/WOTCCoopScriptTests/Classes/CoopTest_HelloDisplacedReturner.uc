// Player 1's game restarts and joins again before the host has noticed the old game, which still runs: the old
// connection holds slot 1 and answers the roll call the restarted game's claim of slot 1 starts, so the restarted game
// gets slot 2. It is player 1, not a new player: the campaign keeps two players. The old game then leaves, the
// restarted game leaves and joins again, claims slot 2 (the slot it got) and gets slot 1 back.
// Break: the host counts the slot of a guest whose claimed slot was held (CoopHostActions.CountPlayer), or keeps the
// claim of every slot it gave out (CoopJoin.HelloSlots), so player 1's game keeps slot 2.
class CoopTest_HelloDisplacedReturner extends CoopScriptTest;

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
	ExpectInt("players", class'XComGameState_CoopCampaign'.static.Get().PlayerCount, 2);

	class'CoopJoin'.default.ClosedCount = 1;
	class'CoopRole'.default.RollToken = 1;
	class'CoopRole'.default.RollReplies = Ints(2);
	class'CoopRole'.static.RollCallDone();
	class'CoopJoin'.default.ClosedCount = 2;
	RollCallUnanswered();
	Hello(12, 2);
	ExpectInts("guest slots connected", class'CoopRole'.default.ConnectedSlots, Ints(1));
}
