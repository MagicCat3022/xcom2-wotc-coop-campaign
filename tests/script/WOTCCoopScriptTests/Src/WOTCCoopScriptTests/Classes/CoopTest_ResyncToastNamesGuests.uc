// The host's resync toast names the guests its game sends the campaign to (CoopResync.Start): with Ann and Bob
// connected it reads "Your game sends Ann and Bob the campaign again".
// Break: Start names only one guest, or joins the names without "and".
class CoopTest_ResyncToastNamesGuests extends CoopScriptTest;

function Run()
{
	local array<string> Names;

	Names.AddItem("Host");
	Names.AddItem("Ann");
	Names.AddItem("Bob");
	class'CoopRoster'.default.PlayerNames = Names;
	class'CoopRoster'.default.Toasts.Length = 0;
	class'CoopRole'.default.LocalSlotOverride = 0;
	class'CoopRole'.default.ConnectedSlots = Ints(1, 2);
	class'CoopLink'.default.bReopenPending = false;
	class'CoopLink'.default.bReturnPending = false;
	class'CoopLink'.default.bReopenAfterReturn = false;
	class'CoopLink'.default.bCampaignWait = false;
	class'CoopLink'.default.bJoinSendPending = false;
	class'CoopTacticalNet'.default.CampaignAckSlots.Length = 0;
	class'CoopTacticalNet'.default.HeldSend = "";
	class'CoopResync'.default.bStarting = false;
	class'CoopResync'.default.Attempts = 0;

	class'CoopResync'.static.Start();
	ExpectStr("the host's toast", Toasts(), "Your game sends Ann and Bob the campaign again");
}
