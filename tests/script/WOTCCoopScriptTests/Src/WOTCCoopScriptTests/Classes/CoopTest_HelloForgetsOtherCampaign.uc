// The host gave slot 2 to a new player in one campaign, then loads another campaign of two players in the same game
// process. A guest that claims slot 2 there, the slot it remembers from the first campaign, gets slot 1, the lowest free
// slot.
// Break: the slots the host gave to new players outlast the load (CoopLink.HostLoadedGame), or the host keeps the claim
// of every slot it gave out (CoopJoin.HelloSlots).
class CoopTest_HelloForgetsOtherCampaign extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_CoopCampaign Coop;

	HostBeforeHellos();
	Frame = NewFrame();
	Coop = XComGameState_CoopCampaign(Frame.CreateNewStateObject(class'XComGameState_CoopCampaign'));
	Coop.PlayerCount = 2;
	Submit(Frame);
	Hello(11, 0);
	Hello(12, 0);

	// the guests' connections closed on the way to the main menu; the host hosts the loaded campaign by hand (a
	// commandlet opens no server)
	NewEngineState();
	Frame = NewFrame();
	Coop = XComGameState_CoopCampaign(Frame.CreateNewStateObject(class'XComGameState_CoopCampaign'));
	Coop.PlayerCount = 2;
	Submit(Frame);
	class'CoopRole'.default.ConnectedSlots.Length = 0;
	class'CoopLink'.default.bAutoHostOnLoad = false;
	class'CoopLink'.static.HostLoadedGame("the Avenger");
	Hello(31, 2);
	ExpectInts("guest slots connected", class'CoopRole'.default.ConnectedSlots, Ints(1));
}
