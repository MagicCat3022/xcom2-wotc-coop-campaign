// The loadout changes of two soldiers in the same window make one line per soldier (CoopAvengerFeed.NoteEquip).
// Break: NoteEquip puts the second soldier's change into the first soldier's line.
class CoopTest_FeedLoadoutPerSoldier extends CoopScriptTest;

function Run()
{
	local array<string> Lines;

	class'CoopTest_FeedLoadoutWindow'.static.PlayerKim();
	class'CoopAvengerFeed'.static.NoteEquip(7, "Rk. Anna Ilyushina", 101, "Plated Armor", 90, 0.0);
	class'CoopAvengerFeed'.static.NoteEquip(8, "Sqd. Ji-woo Park", 102, "a Medikit", 91, 0.5);
	Lines = class'CoopAvengerFeed'.static.TakeDue(4.0);
	ExpectInt("lines", Lines.Length, 2);
	ExpectStr("the first soldier's line", Lines.Length > 0 ? Lines[0] : "", "Kim equipped Rk. Anna Ilyushina with Plated Armor");
	ExpectStr("the second soldier's line", Lines.Length > 1 ? Lines[1] : "", "Kim equipped Sqd. Ji-woo Park with a Medikit");
}
