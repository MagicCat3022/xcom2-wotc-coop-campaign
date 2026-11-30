// An item that replaces one equipped within the loadout window takes its place in the line: the soldier got a Medikit,
// then a Nanoscale Vest in its place, and the line names the vest only (CoopAvengerFeed.NoteEquip).
// Break: NoteEquip ignores the replaced item and adds the vest after the Medikit.
class CoopTest_FeedLoadoutReplace extends CoopScriptTest;

function Run()
{
	local array<string> Lines;

	class'CoopTest_FeedLoadoutWindow'.static.PlayerKim();
	class'CoopAvengerFeed'.static.NoteEquip(7, "Rk. Anna Ilyushina", 102, "a Medikit", 91, 0.0);
	class'CoopAvengerFeed'.static.NoteEquip(7, "Rk. Anna Ilyushina", 103, "a Nanoscale Vest", 102, 1.0);
	Lines = class'CoopAvengerFeed'.static.TakeDue(3.0);
	ExpectStr("the line", Lines.Length == 1 ? Lines[0] : "", "Kim equipped Rk. Anna Ilyushina with a Nanoscale Vest");
}
