// A planned move goes over the wire as its corners "x:y:z;..."; a path of more than 12 corners or fewer than two goes
// as "-" (the cursor ring still shows).
// Break: EncodePath sends a longer path (a command has a size limit), or drops the last corner.
class CoopTest_PresencePathCap extends CoopScriptTest;

static function array<vector> Corners(int Count)
{
	local array<vector> Points;
	local vector P;
	local int i;

	for (i = 0; i < Count; i++)
	{
		P.X = 96 * i;
		P.Y = 96;
		P.Z = 64;
		Points.AddItem(P);
	}
	return Points;
}

function Run()
{
	local array<vector> Back;

	Back = class'CoopPresence'.static.ParsePath(class'CoopPresence'.static.EncodePath(Corners(12)));
	ExpectInt("a path of 12 corners comes back whole", Back.Length, 12);
	ExpectInt("its last corner", int(Back[11].X), 96 * 11);
	ExpectStr("a path of 13 corners", class'CoopPresence'.static.EncodePath(Corners(13)), "-");
	ExpectStr("a path of one corner", class'CoopPresence'.static.EncodePath(Corners(1)), "-");
	Back = class'CoopPresence'.static.ParsePath("-");
	ExpectInt("no path", Back.Length, 0);
}
