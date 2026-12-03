// A session's end drops the Avenger feed's lines that wait for the notices and its loadouts not yet sent: the next
// session shows neither.
// Break: CoopAvengerFeed.Reset leaves the waiting lines, or the pending loadouts.
class CoopTest_AvengerFeedReset extends CoopScriptTest;

function Run()
{
	class'CoopAvengerFeed'.default.Waiting.Length = 0;
	class'CoopAvengerFeed'.default.Pending.Length = 0;
	class'CoopAvengerFeed'.default.Waiting.AddItem("Kim built a Medikit");
	class'CoopAvengerFeed'.static.NoteEquip(7, "Kim", 11, "a Medikit", 0, 100.0);
	ExpectInt("the loadouts pending", class'CoopAvengerFeed'.default.Pending.Length, 1);
	class'CoopAvengerFeed'.static.Reset();
	ExpectInt("the lines still waiting after the session's end", class'CoopAvengerFeed'.default.Waiting.Length, 0);
	ExpectInt("the loadouts still pending after the session's end", class'CoopAvengerFeed'.default.Pending.Length, 0);
}
