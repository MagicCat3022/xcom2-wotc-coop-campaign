// A watcher reads the presence the player whose turn it is sends: the soldier selected, the cursor tile, what the player
// does, the unit aimed at, where the soldier and the target stand, and the planned path (CoopPresence.Receive).
// Break: Receive reads a field at another index (the target's tile from the soldier's fields, the path from field 11), or
// the decoder wants fewer fields than the sender writes.
class CoopTest_PresenceDecode extends CoopScriptTest;

static function string Tile(vector Spot)
{
	return int(Spot.X) $ "," $ int(Spot.Y) $ "," $ int(Spot.Z);
}

function Run()
{
	local CoopPresence Listener;
	local array<byte> Params;
	local array<vector> Points;
	local int Slot;

	HostInMission();
	class'CoopPresence'.default.Slot = -1;
	class'CoopPresence'.default.Serial = 0;
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(1, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String("7,96,192,0,2,9,288,384,64,480,576,128,10:20:30;40:50:60", Params);
	Listener = new class'CoopPresence';
	Listener.OnRemoteCommand("CoopPresence", Params);

	Expect(class'CoopPresence'.static.Current(Slot), "the presence is current");
	ExpectInt("the player", Slot, 1);
	ExpectInt("the soldier", class'CoopPresence'.default.PresUnit, 7);
	ExpectStr("the cursor", Tile(class'CoopPresence'.default.PresCursor), "96,192,0");
	ExpectInt("what the player does", class'CoopPresence'.default.Doing, class'CoopPresence'.const.DO_AIM);
	ExpectInt("the target", class'CoopPresence'.default.TargetID, 9);
	ExpectStr("the soldier's tile", Tile(class'CoopPresence'.default.PresUnitPos), "288,384,64");
	ExpectStr("the target's tile", Tile(class'CoopPresence'.default.PresTargetPos), "480,576,128");
	Points = class'CoopPresence'.static.ParsePath(class'CoopPresence'.default.PresPath);
	ExpectInt("the path's points", Points.Length, 2);
	ExpectInt("the path's second point", int(Points[1].Z), 60);
	ExpectInt("one presence received", class'CoopPresence'.default.Serial, 1);
}
