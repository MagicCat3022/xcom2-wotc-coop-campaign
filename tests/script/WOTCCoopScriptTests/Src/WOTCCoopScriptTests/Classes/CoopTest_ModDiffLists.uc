// The refused join's dialog says on its own line that this mod's builds differ (yours, then the host's), then lists the
// other mods in two lists, one name per line: the host's mods this guest lacks, then this guest's mods the host lacks.
// A side with no mod has no heading.
// Break: CoopJoin.DiffLists keeps the build in the lists, swaps yours and the host's, puts a "+" mod under the host's
// list, or writes the heading of an empty list.
class CoopTest_ModDiffLists extends CoopScriptTest;

function Run()
{
	ExpectStr("mods and builds on both sides",
		class'CoopJoin'.static.DiffLists(" -LongWar -WOTCCoopCampaign build 20261130-090000 +CoopDummyMod +WOTCCoopCampaign build 20261119-215154"),
		"Co-op mod versions differ. Yours: 20261119-215154. Host's: 20261130-090000. Install the host's version.\n\n"
		$ "The host has, you lack:\nLongWar\n\nYou have, the host lacks:\nCoopDummyMod");
	ExpectStr("only this guest's mods", class'CoopJoin'.static.DiffLists(" +CoopDummyMod"),
		"You have, the host lacks:\nCoopDummyMod");
}
