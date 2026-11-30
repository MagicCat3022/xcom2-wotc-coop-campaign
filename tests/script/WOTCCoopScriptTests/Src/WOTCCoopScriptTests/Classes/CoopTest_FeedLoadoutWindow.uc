// Two loadout changes of one soldier within LOADOUT_SECONDS (3 s) of the first make one line, sent when the 3 s are up
// (CoopAvengerFeed.NoteEquip, TakeDue): nothing at 2.9 s, one line with both items at 3 s.
// Break: NoteEquip makes the line due at once, or opens a new line for the second change.
class CoopTest_FeedLoadoutWindow extends CoopScriptTest;

function Run()
{
	local array<string> Lines;

	PlayerKim();
	class'CoopAvengerFeed'.static.NoteEquip(7, "Rk. Anna Ilyushina", 101, "Plated Armor", 90, 0.0);
	class'CoopAvengerFeed'.static.NoteEquip(7, "Rk. Anna Ilyushina", 102, "a Medikit", 91, 1.0);
	Lines = class'CoopAvengerFeed'.static.TakeDue(2.9);
	ExpectInt("lines before the 3 s are up", Lines.Length, 0);
	Lines = class'CoopAvengerFeed'.static.TakeDue(3.0);
	ExpectInt("lines once the 3 s are up", Lines.Length, 1);
	ExpectStr("the line", Lines.Length > 0 ? Lines[0] : "", "Kim equipped Rk. Anna Ilyushina with Plated Armor and a Medikit");
}

// This machine plays as the host, named Kim, with no loadout line pending.
static function PlayerKim()
{
	class'CoopLink'.default.GuestHost = "";
	class'CoopRole'.default.LocalSlotOverride = 0;
	class'CoopRoster'.default.PlayerNames.Length = 0;
	class'CoopRoster'.default.PlayerNames.AddItem("Kim");
	class'CoopAvengerFeed'.default.Pending.Length = 0;
}
