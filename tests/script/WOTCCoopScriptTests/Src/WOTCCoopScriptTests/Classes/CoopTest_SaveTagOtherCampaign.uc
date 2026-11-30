// The tag of a co-op save names only the players of that save's campaign: a campaign started at another time with
// the same game number, and one started at the same time with another game number, add no names.
// Break: CoopSaveTags.FindCampaign matches the start time alone or the game number alone.
class CoopTest_SaveTagOtherCampaign extends CoopScriptTest;

function Run()
{
	local array<CoopSaveTags.CoopCampaignPlayers> List;
	local array<string> Saves;
	local SaveGameHeader Header;
	local string NoNames;

	class'CoopSaveTags'.static.NoteCampaign(List, "2026.11.29-10.00.00", 3, "Ann");
	class'CoopSaveTags'.static.NoteSave(Saves, "save_Save 12", true);
	Header.Description = "11/29/2026\n10:05\nSave 12\nGeoscape\nMarch 3, 2035 6:00 AM";
	NoNames = "11/29/2026\n10:05\nSave 12\nCO-OP" @ Chr(183) @ "Geoscape\nMarch 3, 2035 6:00 AM";
	Header.CampaignStartTime = "2026.11.28-09.00.00";
	Header.GameNum = 3;
	ExpectStr("a save of a campaign started at another time",
		class'CoopSaveTags'.static.TaggedDescription(List, Saves, "save_Save 12", Header), NoNames);
	Header.CampaignStartTime = "2026.11.29-10.00.00";
	Header.GameNum = 4;
	ExpectStr("a save of a campaign with another game number",
		class'CoopSaveTags'.static.TaggedDescription(List, Saves, "save_Save 12", Header), NoNames);
}
