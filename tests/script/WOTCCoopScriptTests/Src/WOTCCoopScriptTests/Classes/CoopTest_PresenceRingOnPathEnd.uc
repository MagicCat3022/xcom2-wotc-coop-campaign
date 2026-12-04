// While a player plans a move, their cursor ring stands on the tile where the game's path ends. The path ends short of
// the cursor when the cursor is on a tile the soldier cannot reach, and a ring left on the cursor's tile then floats
// away from the ribbon's end. With no path the ring stays on the cursor's tile.
// Break: RingTile returns the cursor's tile for a path, or the path's first tile, or the path's last tile for no path.
class CoopTest_PresenceRingOnPathEnd extends CoopScriptTest;

function Run()
{
	local TTile Cursor, Start, End, Ring;
	local array<TTile> PathTiles;

	Cursor.X = 22;
	Cursor.Y = 6;
	Start.X = 10;
	Start.Y = 6;
	End.X = 21;
	End.Y = 6;
	PathTiles.AddItem(Start);
	PathTiles.AddItem(End);
	Ring = class'CoopPresence'.static.RingTile(Cursor, PathTiles);
	ExpectInt("the ring's tile X while the path ends short of the cursor", Ring.X, 21);
	ExpectInt("the ring's tile Y while the path ends short of the cursor", Ring.Y, 6);
	PathTiles.Length = 0;
	Ring = class'CoopPresence'.static.RingTile(Cursor, PathTiles);
	ExpectInt("the ring's tile X with no path", Ring.X, 22);
}
