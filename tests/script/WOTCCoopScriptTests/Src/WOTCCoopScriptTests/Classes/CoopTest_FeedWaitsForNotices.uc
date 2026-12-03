// A line of the Avenger feed waits in CoopAvengerFeed.Waiting while the game's notices cannot show it (no player, the
// presentation layer or the notices' Flash side not up, a loading overlay): ShowWaiting takes none then.
// Break: ShowWaiting takes the line from Waiting before it checks that the notices can show it.
class CoopTest_FeedWaitsForNotices extends CoopScriptTest;

function Run()
{
	class'CoopAvengerFeed'.default.Waiting.Length = 0;
	class'CoopAvengerFeed'.default.Waiting.AddItem("Kim started research on Alien Biotech");
	class'CoopAvengerFeed'.default.Waiting.AddItem("Kim built a Medikit");
	class'CoopAvengerFeed'.static.ShowWaiting();
	ExpectInt("the lines still waiting", class'CoopAvengerFeed'.default.Waiting.Length, 2);
	ExpectStr("the oldest line", class'CoopAvengerFeed'.default.Waiting[0], "Kim started research on Alien Biotech");
	class'CoopAvengerFeed'.default.Waiting.Length = 0;
}
