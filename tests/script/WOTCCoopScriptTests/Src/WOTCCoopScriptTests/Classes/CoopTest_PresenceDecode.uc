// A watcher reads the presence another player sends: the soldier selected, the cursor tile, what the player does, the
// unit aimed at, where the soldier and the target stand, and the planned path (CoopPresence.Receive).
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
	local CoopPresence.PresenceMarks Marks;

	HostInMission();
	class'CoopPresence'.default.Received.Length = 0;
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(1, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String("7,96,192,0,2,9,288,384,64,480,576,128,10:20:30;40:50:60", Params);
	Listener = new class'CoopPresence';
	Listener.OnRemoteCommand("CoopPresence", Params);

	Expect(class'CoopPresence'.static.Current(1), "the presence of player 1 is current");
	Marks = class'CoopPresence'.static.Of(1);
	ExpectInt("the soldier", Marks.Unit, 7);
	ExpectStr("the cursor", Tile(Marks.Cursor), "96,192,0");
	ExpectInt("what the player does", Marks.Doing, class'CoopPresence'.const.DO_AIM);
	ExpectInt("the target", Marks.Target, 9);
	ExpectStr("the soldier's tile", Tile(Marks.UnitPos), "288,384,64");
	ExpectStr("the target's tile", Tile(Marks.TargetPos), "480,576,128");
	Points = class'CoopPresence'.static.ParsePath(Marks.Path);
	ExpectInt("the path's points", Points.Length, 2);
	ExpectInt("the path's second point", int(Points[1].Z), 60);
	ExpectInt("one presence received", Marks.Serial, 1);
}
