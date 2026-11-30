// The Load screen leaves untagged the saves of other campaigns: a campaign started at another time with the same game
// number, and one started at the same time with another game number.
// Break: CoopSaveTags.FindCampaign matches the start time alone or the game number alone.
class CoopTest_SaveTagOtherCampaign extends CoopScriptTest;

function Run()
{
	local array<CoopSaveTags.CoopCampaignPlayers> List;
	local SaveGameHeader Header;

	class'CoopSaveTags'.static.NoteCampaign(List, "2026.11.29-10.00.00", 3, "Ann");
	Header.Description = "11/29/2026\n10:05\nSave 12\nGeoscape\nMarch 3, 2035 6:00 AM";
	Header.CampaignStartTime = "2026.11.28-09.00.00";
	Header.GameNum = 3;
	ExpectStr("a save of a campaign started at another time", class'CoopSaveTags'.static.TaggedDescription(List, Header), "");
	Header.CampaignStartTime = "2026.11.29-10.00.00";
	Header.GameNum = 4;
	ExpectStr("a save of a campaign with another game number", class'CoopSaveTags'.static.TaggedDescription(List, Header), "");
}
