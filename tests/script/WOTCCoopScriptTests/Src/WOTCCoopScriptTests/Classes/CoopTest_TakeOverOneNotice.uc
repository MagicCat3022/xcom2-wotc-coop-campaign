// After Take over now the host hears once what became of the dropped guest: the take-over's note "Bob is away: you play
// for them", and no roster toast that Bob left the game (run 20261207-112724-test_shared_holder_drop-k6t2hkoq showed
// "Bob left the game" 0.5 s after the note). The roster counts a guest the host plays for as one the mission waits for
// (CoopRoster.MissionWaitsFor), and gives such a player no toast of its own.
// Break: MissionWaitsFor leaves out the guests the host plays for, or Apply toasts that a waited-for player left.
class CoopTest_TakeOverOneNotice extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_CoopCampaign Coop;

	DropGuestInMission(1);
	Frame = NewFrame();
	Coop = XComGameState_CoopCampaign(Frame.CreateNewStateObject(class'XComGameState_CoopCampaign'));
	Coop.PlayerCount = 2;
	Submit(Frame);
	class'CoopRoster'.default.PlayerNames.Length = class'CoopRoster'.const.MAX_PLAYERS;
	class'CoopRoster'.default.PlayerNames[1] = "Bob";
	class'CoopRoster'.default.PlayerStates.Length = 0;
	class'CoopRoster'.default.PlayerStates.Length = class'CoopRoster'.const.MAX_PLAYERS;
	class'CoopRoster'.default.PlayerStates[1] = class'CoopRoster'.const.PS_CONNECTED;
	class'CoopRoster'.static.Tick();
	ExpectInt("Bob's state while his soldiers wait for him", class'CoopRoster'.static.StateOf(1), class'CoopRoster'.const.PS_RECONNECTING);
	class'CoopRoster'.default.Toasts.Length = 0;
	class'CoopDropWait'.static.TakeOverAll();
	class'CoopRoster'.static.Tick();
	ExpectStr("the toasts after Take over now", Toasts(), "Bob is away: you play for them");
	class'CoopRoster'.default.Toasts.Length = 0;
	class'CoopRoster'.default.PlayerStates.Length = 0;
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopDropWait'.static.Reset();
	class'CoopLink'.default.bMissionRunning = false;
}
