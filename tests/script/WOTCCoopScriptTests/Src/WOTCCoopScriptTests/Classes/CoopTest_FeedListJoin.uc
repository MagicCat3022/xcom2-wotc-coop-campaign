// The items of one line are joined with commas and a last "and" (CoopAvengerFeed.ListPhrase): "A, B and C".
// Break: ListPhrase joins the last item with a comma.
class CoopTest_FeedListJoin extends CoopScriptTest;

function Run()
{
	local array<string> Parts;

	Parts.AddItem("Plated Armor");
	Parts.AddItem("a Medikit");
	Parts.AddItem("a Frag Grenade");
	ExpectStr("three items", class'CoopAvengerFeed'.static.ListPhrase(Parts), "Plated Armor, a Medikit and a Frag Grenade");
}
