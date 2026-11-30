// The refused join's dialog lists the mods in two lists, one name per line: the host's mods this guest lacks, then
// this guest's mods the host lacks. A name with spaces (this mod's build) stays one entry, and a side with no mod
// has no heading.
// Break: CoopJoin.DiffLists makes each word an entry, puts a "+" mod under the host's list, or writes the heading of an
// empty list.
class CoopTest_ModDiffLists extends CoopScriptTest;

function Run()
{
	ExpectStr("mods on both sides",
		class'CoopJoin'.static.DiffLists(" -LongWar -WOTCCoopCampaign build 20261130-090000 +CoopDummyMod +WOTCCoopCampaign build 20261119-215154"),
		"The host has, you lack:\nLongWar\nWOTCCoopCampaign build 20261130-090000\n\n"
		$ "You have, the host lacks:\nCoopDummyMod\nWOTCCoopCampaign build 20261119-215154");
	ExpectStr("only this guest's mods", class'CoopJoin'.static.DiffLists(" +CoopDummyMod"),
		"You have, the host lacks:\nCoopDummyMod");
}
