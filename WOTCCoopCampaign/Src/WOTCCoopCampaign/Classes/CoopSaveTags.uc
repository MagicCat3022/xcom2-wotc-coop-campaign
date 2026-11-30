//---------------------------------------------------------------------------------------
//  FILE:    CoopSaveTags.uc
//  PURPOSE: The host's list of its co-op campaigns and the players who joined each (XComCoopSaves.ini in the
//           player's config folder), for the Load screen's tag, CO-OP with Ann, Bob (UIScreenListener_CoopLoadScreen).
//           A campaign is known by what every save's header carries: the campaign's start time and game number
//           (XComGameState_CampaignSettings). The tag exists on the Load screen only; no save is changed, so loading
//           and Ironman work as the game made them.
//           The static functions that take a list are the logic; NoteThisCampaign applies them to the config.
//---------------------------------------------------------------------------------------
class CoopSaveTags extends Object config(CoopSaves);

struct CoopCampaignPlayers
{
	var string StartTime;          // XComGameState_CampaignSettings.StartTime, SaveGameHeader.CampaignStartTime
	var int GameNum;               // XComGameState_CampaignSettings.GameIndex, SaveGameHeader.GameNum
	var array<string> Players;     // the guests who joined, by name, in the order they first joined
};

var config array<CoopCampaignPlayers> Campaigns;

static function int FindCampaign(const out array<CoopCampaignPlayers> List, string StartTime, int GameNum)
{
	local int i;

	for (i = 0; i < List.Length; i++)
	{
		if (List[i].StartTime == StartTime && List[i].GameNum == GameNum)
		{
			return i;
		}
	}
	return INDEX_NONE;
}

// The campaign is a co-op one; PlayerName ("" = none) joined it. Returns true when the list changed.
static function bool NoteCampaign(out array<CoopCampaignPlayers> List, string StartTime, int GameNum, string PlayerName)
{
	local CoopCampaignPlayers Entry;
	local int i;

	i = FindCampaign(List, StartTime, GameNum);
	if (i == INDEX_NONE)
	{
		Entry.StartTime = StartTime;
		Entry.GameNum = GameNum;
		List.AddItem(Entry);
		i = List.Length - 1;
	}
	else if (PlayerName == "" || List[i].Players.Find(PlayerName) != INDEX_NONE)
	{
		return false;
	}
	if (PlayerName != "")
	{
		List[i].Players.AddItem(PlayerName);
	}
	return true;
}

// The save's description with the co-op tag in front of its name line, or "" when the save is not of a co-op
// campaign. The game writes the description as lines: date, time, the save's name, the game type ("Geoscape", the
// mission's name), more detail; UISaveLoadGameListItem.UpdateData shows them.
static function string TaggedDescription(const out array<CoopCampaignPlayers> List, SaveGameHeader Header)
{
	local array<string> Lines;
	local string Tag, Out;
	local int i, p;

	i = FindCampaign(List, Header.CampaignStartTime, Header.GameNum);
	if (i == INDEX_NONE)
	{
		return "";
	}
	Lines = SplitString(Header.Description, "\n");
	if (Lines.Length < 4)
	{
		return "";
	}
	Tag = "CO-OP";
	for (p = 0; p < List[i].Players.Length; p++)
	{
		Tag $= (p == 0 ? " " $ Chr(183) $ " with " : ", ") $ List[i].Players[p];
	}
	Lines[3] = Tag @ Chr(183) @ Lines[3];
	JoinArray(Lines, Out, "\n", false);
	return Out;
}

// The host's campaign is a co-op one (CoopMenu.HostFromAvenger); PlayerName joined it (CoopRoster, "" = nobody).
static function NoteThisCampaign(optional string PlayerName)
{
	local XComGameState_CampaignSettings Settings;

	Settings = XComGameState_CampaignSettings(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_CampaignSettings', true));
	if (Settings == none || !class'CoopRole'.static.CoopActive())
	{
		return;
	}
	if (NoteCampaign(default.Campaigns, Settings.StartTime, Settings.GameIndex, PlayerName))
	{
		StaticSaveConfig();
		`log("save tags: campaign" @ Settings.GameIndex @ "of" @ Settings.StartTime @ (PlayerName == "" ? "is a co-op campaign" : "joined by" @ PlayerName),, 'CoopMenu');
	}
}
