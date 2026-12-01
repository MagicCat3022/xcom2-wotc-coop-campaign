// A guest that joined a running mission got a slot the campaign does not count yet: in a mission no frame of the host's
// counts a player (CoopHostActions.CountPlayer). After the mission the guest claims that slot again, and gets it back
// with its soldiers, though slot 1 is free.
// Break: the host drops every claim at or above the campaign's PlayerCount (as for a slot remembered from another
// campaign), so the guest takes another slot.
class CoopTest_HelloKeepsGivenSlot extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_CoopCampaign Coop;

	HostBeforeHellos();
	Frame = NewFrame();
	Coop = XComGameState_CoopCampaign(Frame.CreateNewStateObject(class'XComGameState_CoopCampaign'));
	Coop.PlayerCount = 2;
	Submit(Frame);
	// in the mission the host gave slot 1 to the game of nonce 11 and slot 2 to the game of nonce 12, both new players;
	// the server reopened on the Avenger and waits for both
	class'CoopJoin'.default.HelloNonces = Ints(11, 12);
	class'CoopJoin'.default.HelloSlots = Ints(1, 2);
	class'CoopJoin'.default.HelloClosed = Ints(0, 0);
	class'CoopJoin'.default.ClosedCount = 2;
	class'CoopJoin'.default.NewPlayerSlots = Ints(1, 2);
	class'CoopLink'.default.MissionSlots = Ints(1, 2);
	class'CoopLink'.default.bCampaignWait = true;

	Hello(12, 2);
	ExpectInts("guest slots connected", class'CoopRole'.default.ConnectedSlots, Ints(2));
}
