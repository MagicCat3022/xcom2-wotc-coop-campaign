// The host's Exit to Main Menu is often a reload: it says so first (CoopLeaving, KIND_MENU), and when the connection
// closes its guest keeps reconnecting. The guest's screen names the host and says the guest rejoins once the host
// loads a save, with Stop waiting.
// Break: CoopLink.GuestLostHost ends the reconnect for a host at the main menu, or CoopMissionLoading's texts say
// nothing of the main menu.
class CoopTest_HostMenuKeepsReconnect extends CoopScriptTest;

function Run()
{
	GuestOnAvenger();
	HostSays(class'CoopLeaving'.const.KIND_MENU);
	class'CoopLink'.static.GuestLostHost(1);
	Expect(class'CoopLink'.default.bReconnecting, "the guest stopped reconnecting when the host went to the main menu");
	ExpectStr("the screen's line under its title", class'CoopMissionLoading'.static.Subtitle(), "Ann went to the main menu");
	ExpectStr("the screen's hint", class'CoopMissionLoading'.static.Hint(), "You rejoin when they load a save.");
	ExpectStr("the screen's button", class'CoopMissionLoading'.static.StopLabel(), "Stop waiting");
}

// A guest of the host "Ann" in the co-op campaign, connected as player 1, its screen and reconnect idle.
static function GuestOnAvenger()
{
	local XComGameState Frame;

	Frame = NewFrame();
	AddSquadCampaign(Frame);
	Submit(Frame);
	class'CoopRole'.default.LocalSlotOverride = -1;
	class'CoopRole'.default.AssignedSlot = 1;
	class'CoopLink'.default.GuestHost = "127.0.0.1";
	class'CoopLink'.default.HostPort = 0;
	class'CoopLink'.default.WantSlot = 1;
	class'CoopLink'.default.bReconnecting = false;
	class'CoopLink'.default.bTearDownPending = false;
	class'CoopLink'.default.ReconnectSeconds = 600;
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.AddItem("Ann");
	class'CoopRoster'.default.Toasts.Length = 0;
	class'CoopMissionLoading'.default.bActive = false;
	class'CoopMissionLoading'.default.bJoin = false;
	class'CoopLeaving'.default.HostKind = 0;
	class'CoopLeaving'.default.EndedBy = "";
	class'CoopLink'.default.DropReason = "";    // no drop of this game's own (CoopLink.DropHost)
}

// The host's "CoopLeaving"(0, Kind).
static function HostSays(int Kind)
{
	local CoopLeaving Leaving;
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(class'XComGameState_CoopCampaign'.const.SLOT_HOST, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Kind, Params);
	Leaving = new class'CoopLeaving';
	Leaving.OnRemoteCommand("CoopLeaving", Params);
}
