// A watcher reads which soldier the player whose turn it is has selected while that player looks around:
// "<name> has <soldier> selected".
// Break: CoopPresence.Line words the look-around state another way ("is looking around - <soldier>").
class CoopTest_PresenceSelected extends CoopScriptTest;

function Run()
{
	local CoopPresence Listener;
	local XComGameState Frame;
	local XComGameState_Unit Unit;
	local array<byte> Params;

	HostInMission();
	Frame = NewFrame();
	Unit = AddUnit(Frame, class'CoopOwnership'.const.NO_OWNER);
	Unit.GetMyTemplate().bIsCivilian = true;
	Unit.SetUnitName("Jane", "Kelly", "");
	Submit(Frame);

	// player 2's presence: that unit selected, the cursor on a tile, looking around (0), no target
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(1, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Unit.ObjectID $ ",96,96,0,0,0", Params);
	Listener = new class'CoopPresence';
	Listener.OnRemoteCommand("CoopPresence", Params);
	ExpectStr("presence line", class'CoopPresence'.static.Line(), "Player 2 has Jane Kelly selected");
}
