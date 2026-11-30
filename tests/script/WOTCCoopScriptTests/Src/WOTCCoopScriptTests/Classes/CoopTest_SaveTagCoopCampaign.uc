// The Load screen tags a save of a co-op campaign in front of its name line with the players who joined it:
// "CO-OP" with Ann, Bob, middle dots between the parts, then "Geoscape"; the save's other lines stay as the game wrote them.
// Break: CoopSaveTags.TaggedDescription puts the tag on another line, leaves the players out, or loses a line.
class CoopTest_SaveTagCoopCampaign extends CoopScriptTest;

function Run()
{
	local array<CoopSaveTags.CoopCampaignPlayers> List;
	local array<string> Saves;
	local SaveGameHeader Header;

	class'CoopSaveTags'.static.NoteCampaign(List, "2026.11.29-10.00.00", 3, "");
	class'CoopSaveTags'.static.NoteCampaign(List, "2026.11.29-10.00.00", 3, "Ann");
	class'CoopSaveTags'.static.NoteCampaign(List, "2026.11.29-10.00.00", 3, "Bob");
	class'CoopSaveTags'.static.NoteSave(Saves, "save_Save 12", true);
	Header.CampaignStartTime = "2026.11.29-10.00.00";
	Header.GameNum = 3;
	Header.Description = "11/29/2026\n10:05\nSave 12\nGeoscape\nMarch 3, 2035 6:00 AM";
	ExpectStr("description", class'CoopSaveTags'.static.TaggedDescription(List, Saves, "save_Save 12", Header),
		"11/29/2026\n10:05\nSave 12\nCO-OP" @ Chr(183) @ "with Ann, Bob" @ Chr(183) @ "Geoscape\nMarch 3, 2035 6:00 AM");
}
