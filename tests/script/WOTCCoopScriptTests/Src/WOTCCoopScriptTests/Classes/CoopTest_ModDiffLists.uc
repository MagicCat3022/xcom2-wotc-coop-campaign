// The refused join's screen says on its own line that this mod's builds differ (yours, then the host's), then lists the
// other mods in two lists: the host's mods this guest lacks, then this guest's mods the host lacks. A side with no mod
// has no list, and the same builds make no line.
// Break: CoopJoin.VersionLine swaps yours and the host's or says a line for equal builds; CoopJoin.SplitDiff keeps the
// build in the lists or puts a "+" mod under the host's list.
class CoopTest_ModDiffLists extends CoopScriptTest;

function Run()
{
	local array<string> HostHas, YouHave, Rows;
	local string HostBuild, YourBuild;

	class'CoopJoin'.static.SplitDiff(" -LongWar -WOTCCoopCampaign build 20261130-090000 +CoopDummyMod +WOTCCoopCampaign build 20261119-215154",
		HostHas, YouHave);
	HostBuild = class'CoopJoin'.static.TakeBuild(HostHas);
	YourBuild = class'CoopJoin'.static.TakeBuild(YouHave);
	ExpectStr("the build line", class'CoopJoin'.static.VersionLine(HostBuild, YourBuild),
		"Co-op mod versions differ. Yours: 20261119-215154. Host's: 20261130-090000. Install the host's version.");
	Rows = class'CoopJoin'.static.Listed(HostHas);
	ExpectStr("the host's mods", Rows[0], "LongWar");
	ExpectInt("the host's mods, count", Rows.Length, 1);
	Rows = class'CoopJoin'.static.Listed(YouHave);
	ExpectStr("this guest's mods", Rows[0], "CoopDummyMod");
	ExpectInt("this guest's mods, count", Rows.Length, 1);
	ExpectStr("equal builds", class'CoopJoin'.static.VersionLine("", ""), "");
	HostHas.Length = 0;
	class'CoopJoin'.static.SplitDiff(" +CoopDummyMod", HostHas, YouHave);
	ExpectInt("only this guest's mods: the host's list", HostHas.Length, 0);
}
