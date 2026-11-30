// A guest who joins a co-op campaign again (each mission, each time the host loads it) is named once in its tag.
// Break: CoopSaveTags.NoteCampaign adds a name the campaign has already.
class CoopTest_SaveTagPlayerOnce extends CoopScriptTest;

function Run()
{
	local array<CoopSaveTags.CoopCampaignPlayers> List;
	local array<string> Saves;
	local SaveGameHeader Header;

	class'CoopSaveTags'.static.NoteCampaign(List, "2026.11.29-10.00.00", 3, "Ann");
	class'CoopSaveTags'.static.NoteCampaign(List, "2026.11.29-10.00.00", 3, "Bob");
	class'CoopSaveTags'.static.NoteCampaign(List, "2026.11.29-10.00.00", 3, "Ann");
	class'CoopSaveTags'.static.NoteSave(Saves, "save_Save 12", true);
	Header.CampaignStartTime = "2026.11.29-10.00.00";
	Header.GameNum = 3;
	Header.Description = "11/29/2026\n10:05\nSave 12\nGeoscape\nMarch 3, 2035 6:00 AM";
	ExpectStr("description", class'CoopSaveTags'.static.TaggedDescription(List, Saves, "save_Save 12", Header),
		"11/29/2026\n10:05\nSave 12\nCO-OP" @ Chr(183) @ "with Ann, Bob" @ Chr(183) @ "Geoscape\nMarch 3, 2035 6:00 AM");
}
