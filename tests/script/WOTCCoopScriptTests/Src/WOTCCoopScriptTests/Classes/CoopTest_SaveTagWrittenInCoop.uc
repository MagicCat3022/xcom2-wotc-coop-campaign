// The Load screen tags only the saves the game wrote while co-op was on: a save of a co-op campaign written without
// co-op (a single-player save loaded again after Host co-op) gets no tag, and a co-op save written over without co-op
// loses its tag. The game may name the written file with its folder.
// Break: CoopSaveTags.TaggedDescription tags every save of a co-op campaign, NoteSave keeps a save written over
// without co-op, or SaveKey keeps the folder.
class CoopTest_SaveTagWrittenInCoop extends CoopScriptTest;

function Run()
{
	local array<CoopSaveTags.CoopCampaignPlayers> List;
	local array<string> Saves;
	local SaveGameHeader Header;

	class'CoopSaveTags'.static.NoteCampaign(List, "2026.11.29-10.00.00", 3, "Ann");
	class'CoopSaveTags'.static.NoteSave(Saves, "C:\\Users\\Ann\\SaveData\\save_Save 12", true);
	class'CoopSaveTags'.static.NoteSave(Saves, "save_Save 13", false);
	Header.CampaignStartTime = "2026.11.29-10.00.00";
	Header.GameNum = 3;
	Header.Description = "11/29/2026\n10:05\nSave 12\nGeoscape\nMarch 3, 2035 6:00 AM";
	ExpectStr("a save written in co-op", class'CoopSaveTags'.static.TaggedDescription(List, Saves, "save_Save 12", Header),
		"11/29/2026\n10:05\nSave 12\nCO-OP" @ Chr(183) @ "with Ann" @ Chr(183) @ "Geoscape\nMarch 3, 2035 6:00 AM");
	ExpectStr("a save written without co-op",
		class'CoopSaveTags'.static.TaggedDescription(List, Saves, "save_Save 13", Header), "");
	class'CoopSaveTags'.static.NoteSave(Saves, "save_Save 12", false);
	ExpectStr("a co-op save written over without co-op",
		class'CoopSaveTags'.static.TaggedDescription(List, Saves, "save_Save 12", Header), "");
}
