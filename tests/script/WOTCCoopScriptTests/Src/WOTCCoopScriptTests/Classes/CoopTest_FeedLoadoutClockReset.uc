// A loadout line pending when the clock starts again (a new map) goes out at the next tick, not after the old clock's
// time (CoopAvengerFeed.TakeDue).
// Break: TakeDue waits for the clock to reach the line's due time.
class CoopTest_FeedLoadoutClockReset extends CoopScriptTest;

function Run()
{
	local array<string> Lines;

	class'CoopTest_FeedLoadoutWindow'.static.PlayerKim();
	class'CoopAvengerFeed'.static.NoteEquip(7, "Rk. Anna Ilyushina", 101, "Plated Armor", 90, 500.0);
	Lines = class'CoopAvengerFeed'.static.TakeDue(2.0);
	ExpectInt("lines on the new map's clock", Lines.Length, 1);
}
