//---------------------------------------------------------------------------------------
//  FILE:    CoopSaveTags.uc
//  PURPOSE: The Load screen's tag, CO-OP with Ann, Bob (UIScreenListener_CoopLoadScreen), from XComCoopSaves.ini in
//           the player's config folder:
//             CoopSaves: the save files the game wrote while co-op was on (CoopSaveWatch hears every write, so a
//               save written over by a single-player save loses its tag);
//             Campaigns: the host's co-op campaigns and the players who joined each, by what every save's header
//               carries, the campaign's start time and game number (XComGameState_CampaignSettings).
//           The tag exists on the Load screen only; no save is changed, so loading and Ironman work as the game
//           made them.
//           The static functions that take a list are the logic; NoteThisCampaign and NoteWrittenSave apply them to
//           the config.
//---------------------------------------------------------------------------------------
class CoopSaveTags extends Object config(CoopSaves);

struct CoopCampaignPlayers
{
	var string StartTime;          // XComGameState_CampaignSettings.StartTime, SaveGameHeader.CampaignStartTime
	var int GameNum;               // XComGameState_CampaignSettings.GameIndex, SaveGameHeader.GameNum
	var array<string> Players;     // the guests who joined, by name, in the order they first joined
	var array<int> Slots;          // the slot each of Players got at their first join (0 or missing: not recorded)
};

var config array<CoopCampaignPlayers> Campaigns;
var config array<string> CoopSaves;    // file names (SaveKey)

// "save_Save 12" for "save_Save 12" or "C:\...\SaveData\save_Save 12"
static function string SaveKey(string FileName)
{
	local array<string> Parts;

	ParseStringIntoArray(Repl(FileName, "/", "\\"), Parts, "\\", true);
	return Parts.Length == 0 ? "" : Parts[Parts.Length - 1];
}

// The game wrote FileName, while co-op was on (bCoop) or not. Returns true when the list changed.
static function bool NoteSave(out array<string> List, string FileName, bool bCoop)
{
	local int i;

	i = List.Find(SaveKey(FileName));
	if (bCoop && i == INDEX_NONE)
	{
		List.AddItem(SaveKey(FileName));
		return true;
	}
	if (!bCoop && i != INDEX_NONE)
	{
		List.Remove(i, 1);
		return true;
	}
	return false;
}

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

// The campaign is a co-op one; PlayerName ("" = none) joined it, given Slot (0 = not known). A player keeps the first
// slot recorded for them, also one listed before slots were recorded. Returns true when the list changed.
static function bool NoteCampaign(out array<CoopCampaignPlayers> List, string StartTime, int GameNum, string PlayerName,
	optional int Slot)
{
	local CoopCampaignPlayers Entry;
	local int i, p;

	i = FindCampaign(List, StartTime, GameNum);
	if (i == INDEX_NONE)
	{
		Entry.StartTime = StartTime;
		Entry.GameNum = GameNum;
		List.AddItem(Entry);
		i = List.Length - 1;
	}
	else if (PlayerName == "")
	{
		return false;
	}
	else
	{
		p = List[i].Players.Find(PlayerName);
		if (p != INDEX_NONE)
		{
			if (Slot <= 0 || (p < List[i].Slots.Length && List[i].Slots[p] > 0))
			{
				return false;
			}
			List[i].Slots.Length = Max(List[i].Slots.Length, p + 1);
			List[i].Slots[p] = Slot;
			return true;
		}
	}
	if (PlayerName != "")
	{
		List[i].Players.AddItem(PlayerName);
		List[i].Slots.Length = List[i].Players.Length;
		List[i].Slots[List[i].Players.Length - 1] = Slot;
	}
	return true;
}

// The slot PlayerName had in that campaign, 0 when they never joined it. A player listed without a slot joined in the
// order of the list: the first guest got slot 1.
static function int SlotIn(const out array<CoopCampaignPlayers> List, string StartTime, int GameNum, string PlayerName)
{
	local int i, p;

	i = FindCampaign(List, StartTime, GameNum);
	p = (i != INDEX_NONE && PlayerName != "") ? List[i].Players.Find(PlayerName) : INDEX_NONE;
	if (p == INDEX_NONE)
	{
		return 0;
	}
	return (p < List[i].Slots.Length && List[i].Slots[p] > 0) ? List[i].Slots[p] : p + 1;
}

// The save's description with the co-op tag in front of its name line, or "" when the game did not write the save
// while co-op was on. The game writes the description as lines: date, time, the save's name, the game type
// ("Geoscape", the mission's name), more detail; UISaveLoadGameListItem.UpdateData shows them.
static function string TaggedDescription(const out array<CoopCampaignPlayers> List, const out array<string> Saves,
	string FileName, SaveGameHeader Header)
{
	local array<string> Lines;
	local string Tag, Out;
	local int i, p;

	if (Saves.Find(SaveKey(FileName)) == INDEX_NONE)
	{
		return "";
	}
	Lines = SplitString(Header.Description, "\n");
	if (Lines.Length < 4)
	{
		return "";
	}
	Tag = "CO-OP";
	i = FindCampaign(List, Header.CampaignStartTime, Header.GameNum);
	for (p = 0; i != INDEX_NONE && p < List[i].Players.Length; p++)
	{
		Tag $= (p == 0 ? " " $ Chr(183) $ " with " : ", ") $ List[i].Players[p];
	}
	Lines[3] = Tag @ Chr(183) @ Lines[3];
	JoinArray(Lines, Out, "\n", false);
	return Out;
}

// The game wrote FileName (CoopSaveWatch); co-op is on or not right then.
static function NoteWrittenSave(string FileName)
{
	local bool bCoop;

	bCoop = class'CoopRole'.static.CoopActive();
	if (NoteSave(default.CoopSaves, FileName, bCoop))
	{
		StaticSaveConfig();
	}
	`log("save tags: wrote" @ SaveKey(FileName) @ (bCoop ? "in co-op" : "without co-op"),, 'CoopMenu');
}

// The host's campaign is a co-op one (CoopMenu.HostFromAvenger); PlayerName joined it as Slot (CoopRoster, "" = nobody).
static function NoteThisCampaign(optional string PlayerName, optional int Slot)
{
	local XComGameState_CampaignSettings Settings;

	Settings = XComGameState_CampaignSettings(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_CampaignSettings', true));
	if (Settings == none || !class'CoopRole'.static.CoopActive())
	{
		return;
	}
	if (NoteCampaign(default.Campaigns, Settings.StartTime, Settings.GameIndex, PlayerName, Slot))
	{
		StaticSaveConfig();
		`log("save tags: campaign" @ Settings.GameIndex @ "of" @ Settings.StartTime @ (PlayerName == "" ? "is a co-op campaign" : "joined by" @ PlayerName),, 'CoopMenu');
	}
}

// Host: the slot PlayerName had in the campaign in play (0 = none), for a joining player that asks for no slot.
static function int SlotOfPlayer(string PlayerName)
{
	local XComGameState_CampaignSettings Settings;

	Settings = XComGameState_CampaignSettings(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_CampaignSettings', true));
	return (Settings == none) ? 0 : SlotIn(default.Campaigns, Settings.StartTime, Settings.GameIndex, PlayerName);
}

// Host, for the log of a hello (CoopJoin.HostOnHello): where the slot SlotOfPlayer gave PlayerName comes from. A player
// listed before slots were recorded (v0.2.6 and older) gets the slot of their place in the list, which can be wrong when
// guests first joined out of slot order.
static function string SlotSourceOfPlayer(string PlayerName)
{
	local XComGameState_CampaignSettings Settings;
	local int i, p;

	Settings = XComGameState_CampaignSettings(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_CampaignSettings', true));
	i = (Settings == none) ? INDEX_NONE : FindCampaign(default.Campaigns, Settings.StartTime, Settings.GameIndex);
	p = (i == INDEX_NONE) ? INDEX_NONE : default.Campaigns[i].Players.Find(PlayerName);
	if (p == INDEX_NONE)
	{
		return "not listed";
	}
	if (p < default.Campaigns[i].Slots.Length && default.Campaigns[i].Slots[p] > 0)
	{
		return "recorded at a join";
	}
	return "listed without a recorded slot: guest" @ (p + 1) @ "in the order of first joins";
}
