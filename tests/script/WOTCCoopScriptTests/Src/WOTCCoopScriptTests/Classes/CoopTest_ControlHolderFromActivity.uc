// With three players, a guest without control names the player who holds it from that player's activity ("CoopActivity"
// with control 1): the Control box reads "Control: <name>" and the player panel tags that row (CoopActivity.ControlSlot).
// When control moves, the next activity of each player moves the name.
// Break: ControlSlot ignores the activity's control flag, or OnRemoteCommand drops it.
class CoopTest_ControlHolderFromActivity extends CoopScriptTest;

function Run()
{
	local CoopActivity Listener;

	class'CoopLink'.default.GuestHost = "10.0.0.1";
	class'CoopRole'.default.AssignedSlot = 1;
	class'CoopRole'.default.LocalSlotOverride = 1;
	class'CoopRole'.default.ConnectedSlots.Length = 0;
	class'CoopRoster'.default.PlayerStates = Ints(1, 1, 1);
	class'CoopActivity'.default.SlotText.Length = 0;
	class'CoopActivity'.default.SlotControl.Length = 0;
	class'CoopSession'.default.bHasBaton = false;
	Listener = new class'CoopActivity';

	Listener.OnRemoteCommand("CoopActivity", Activity(0, "On the Geoscape", false));
	Listener.OnRemoteCommand("CoopActivity", Activity(2, "Choosing research", true));
	ExpectInt("the player with control while player 3 holds it", class'CoopActivity'.static.ControlSlot(), 2);

	Listener.OnRemoteCommand("CoopActivity", Activity(2, "Looking around the Avenger", false));
	Listener.OnRemoteCommand("CoopActivity", Activity(0, "On the Geoscape", true));
	ExpectInt("the player with control once the host took it", class'CoopActivity'.static.ControlSlot(), 0);
}

// A player's "CoopActivity" as its machine sends it: slot, text, editing 0, control.
static function array<byte> Activity(int Slot, string Text, bool bControl)
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Slot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Text, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(0, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(bControl ? 1 : 0, Params);
	return Params;
}
