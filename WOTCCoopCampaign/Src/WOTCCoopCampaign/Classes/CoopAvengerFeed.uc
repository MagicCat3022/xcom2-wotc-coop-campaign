//---------------------------------------------------------------------------------------
//  FILE:    CoopAvengerFeed.uc
//  PURPOSE: The Avenger feed: what the player in control does, one line per action on the other machines
//           ("Kim equipped a Magnetic Rifle on Rk. Anna Ilyushina"). Only the machine that holds control changes
//           the campaign. CoopSession.OnNewGameState gives it each frame that machine makes (never the merges it
//           receives, nor the batch frame it submits for its own merge), and FrameMade sends a line for each action
//           in it. The frame's change description (the base game's own, e.g. "Equip Item") and its objects against
//           their versions one frame before name the action. The loadout changes of one soldier within
//           LOADOUT_SECONDS make one line, sent when that time is up (Tick). Lines of finished work name "XCOM".
//           "CoopAvengerFeed"(slot, line) goes to the others; the host passes a guest's line on to the other guests.
//           The lines this machine receives wait in Waiting and go to the game's own notices (Pres.NotifyBanner, the
//           stack at the bottom left of the Avenger) once those can show them (ShowWaiting). CoopHUDScreen's timer
//           drives both that and Tick on the Avenger's map.
//           A plain Object; the state lives in class defaults.
//---------------------------------------------------------------------------------------
class CoopAvengerFeed extends Object config(CoopCampaign);

const LOADOUT_SECONDS = 3.0;
const MAX_WAITING = 8;    // received lines kept for the notices; the oldest goes first
const NOTICE_TITLE_CHARS = 28;   // the notice's bar holds about this many characters of its title
const NOTICE_BODY_CHARS = 40;    // and the line under it about this many
const NOTICE_COLON_CHARS = 40;   // a colon this far in ends the title of a line (SplitLine)
const REFUSED = ": join refused"; // the end of the host's refusal toast (CoopRoster.RefusalText)

struct PendingLoadout
{
	var int UnitID;
	var string UnitText;      // the soldier as the line names it
	var float Due;            // when the line goes out
	var array<int> ItemIDs;   // the items equipped since the first change, each with its text
	var array<string> Items;
};

var config bool bInited;
var config array<PendingLoadout> Pending;
var config array<string> Waiting;      // received lines the notices have not taken yet, oldest first
var config int Received;               // lines received since the game started (harness: @waitfeed)

static function Init()
{
	local CoopAvengerFeed Listener;

	if (default.bInited)
	{
		return;
	}
	default.bInited = true;
	Listener = new class'CoopAvengerFeed';
	`XCOMNETMANAGER.AddReceiveRemoteCommandDelegate(Listener.OnRemoteCommand);
}

// The player of this machine, as its lines name it.
static function string Actor()
{
	return class'CoopRoster'.static.DisplayName(class'CoopRoster'.static.MySlot());
}

static function Emit(string Text)
{
	`log("feed sent:" @ Text,, 'CoopAvengerFeed');
	Send(class'CoopRole'.static.LocalSlot(), Text);
}

static function Send(int FromSlot, string Text)
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(FromSlot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Text, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopAvengerFeed", Params);
}

function OnRemoteCommand(string Command, array<byte> RawParams)
{
	local int FromSlot;
	local string Text;

	if (Command != "CoopAvengerFeed")
	{
		return;
	}
	FromSlot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Text = class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams);
	if (FromSlot == class'CoopRole'.static.LocalSlot())
	{
		return;
	}
	`log("feed from player" @ FromSlot $ ":" @ Text,, 'CoopAvengerFeed');
	default.Received++;
	default.Waiting.AddItem(Text);
	if (default.Waiting.Length > MAX_WAITING)
	{
		default.Waiting.Remove(0, 1);
	}
	if (!class'CoopRole'.static.IsGuest() && class'CoopRole'.default.ConnectedSlots.Length > 1)
	{
		Send(FromSlot, Text);
	}
}

// "a Magnetic Rifle", "an Arc Thrower"; no article before armour or a plural ("Plated Armor", "AP Rounds").
static function string ItemPhrase(string ItemName)
{
	if (Right(ItemName, 5) ~= "Armor" || Right(ItemName, 1) ~= "s")
	{
		return ItemName;
	}
	return Article(ItemName) @ ItemName;
}

static function string Article(string Noun)
{
	return (Noun != "" && InStr("AEIOUaeiou", Left(Noun, 1)) != INDEX_NONE) ? "an" : "a";
}

// "A", "A and B", "A, B and C"
static function string ListPhrase(array<string> Parts)
{
	local string Text;
	local int i;

	for (i = 0; i < Parts.Length; i++)
	{
		if (i > 0)
		{
			Text $= (i == Parts.Length - 1) ? " and " : ", ";
		}
		Text $= Parts[i];
	}
	return Text;
}

// "Kim equipped Plated Armor and a Medikit on Rk. Anna Ilyushina": the items come first, as the notice cuts the end
// (a soldier's name is the part that may go)
static function string EquipLine(string ActorName, string UnitText, array<string> Items)
{
	return ActorName $ " equipped " $ ListPhrase(Items) $ " on " $ UnitText;
}

// One loadout change: ItemID (ItemText) went on the soldier, in place of ReplacedID (0: none). A change within
// LOADOUT_SECONDS of the soldier's first change joins that line; an item that replaces one equipped in that time
// takes its place in the line.
static function NoteEquip(int UnitID, string UnitText, int ItemID, string ItemText, int ReplacedID, float Now)
{
	local PendingLoadout Entry;
	local int i, j;

	i = default.Pending.Find('UnitID', UnitID);
	if (i == INDEX_NONE)
	{
		Entry.UnitID = UnitID;
		Entry.UnitText = UnitText;
		Entry.Due = Now + LOADOUT_SECONDS;
		default.Pending.AddItem(Entry);
		i = default.Pending.Length - 1;
	}
	Entry = default.Pending[i];
	j = ReplacedID != 0 ? Entry.ItemIDs.Find(ReplacedID) : INDEX_NONE;
	if (j == INDEX_NONE)
	{
		Entry.ItemIDs.AddItem(ItemID);
		Entry.Items.AddItem(ItemText);
	}
	else
	{
		Entry.ItemIDs[j] = ItemID;
		Entry.Items[j] = ItemText;
	}
	default.Pending[i] = Entry;
}

// The loadout lines whose time is up; they leave Pending. A line counts as due also when the clock is behind its
// start (a new map restarts the clock).
static function array<string> TakeDue(float Now)
{
	local array<string> Lines;
	local int i;

	for (i = 0; i < default.Pending.Length; i++)
	{
		if (Now >= default.Pending[i].Due || Now < default.Pending[i].Due - LOADOUT_SECONDS)
		{
			Lines.AddItem(EquipLine(Actor(), default.Pending[i].UnitText, default.Pending[i].Items));
			default.Pending.Remove(i, 1);
			i--;
		}
	}
	return Lines;
}

// CoopHUDScreen's timer: the loadout lines whose time is up go out.
static function Tick(float Now)
{
	local array<string> Lines;
	local string Line;

	if (default.Pending.Length == 0)
	{
		return;
	}
	Lines = TakeDue(Now);
	foreach Lines(Line)
	{
		Emit(Line);
	}
}

// A session ended (the guest stopped, the host closed its server, the main menu opened): the lines that waited for the
// notices and the loadouts not yet sent belong to it.
static function Reset()
{
	default.Waiting.Length = 0;
	default.Pending.Length = 0;
}

// None where no player runs (a commandlet).
static function XComPresentationLayerBase LocalPres()
{
	local XComPlayerController Controller;

	Controller = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	return Controller != none ? Controller.Pres : none;
}

// The game's notices can show a line now: the presentation layer runs, the notices' Flash side is up and active (a
// room screen, the Armory or a mirrored follow screen over the room grid deactivates them: they show a new banner
// then and never time it out), no loading overlay is up, and the notices have room (CoopChat.NoticeRoom: fewer on the
// Avenger's own screens, one over a game screen that owns the bottom left). With the room grid or the
// Geoscape on top (a mouse guard over it does not count) the notices are switched on here: the game switches them on
// at the grid's focus event, which a guard on the stack takes away.
static function bool NoticesReady()
{
	local XComPresentationLayerBase Pres;
	local UIScreen Top;

	Pres = LocalPres();
	if (Pres == none || !Pres.IsPresentationLayerReady() || Pres.m_kEventNotices == none || !Pres.m_kEventNotices.bIsInited)
	{
		return false;
	}
	Top = class'CoopHUDScreen'.static.PanelScreen(Pres.ScreenStack);
	if (!Pres.m_kEventNotices.IsInState('Active') && (UIFacilityGrid(Top) != none || UIStrategyMap(Top) != none))
	{
		Pres.m_kEventNotices.Activate();
	}
	return Pres.m_kEventNotices.IsInState('Active') && !class'CoopMissionLoading'.default.bActive
		&& class'CoopChat'.static.NoticeRoom(Pres.m_kEventNotices.Notices.Length, false, class'CoopChat'.default.bHidden);
}

// Why a line waits, for the log: the top screen, the notices' state and how many show.
static function string NoticesState()
{
	local XComPresentationLayerBase Pres;
	local UIScreen Top;

	Pres = LocalPres();
	if (Pres == none || Pres.m_kEventNotices == none)
	{
		return "no notices";
	}
	Top = class'CoopHUDScreen'.static.PanelScreen(Pres.ScreenStack);
	return "top=" $ (Top != none ? string(Top.Class.Name) : "none") @ "notices=" $ Pres.m_kEventNotices.GetStateName()
		@ "shown=" $ Pres.m_kEventNotices.Notices.Length @ "loading=" $ class'CoopMissionLoading'.default.bActive;
}

// A feed line or a toast as the game's notice shows it, as the chat's notices do: the title is "Join refused" for the host's
// refusal toast, else the words before the first ": " when it comes within NOTICE_COLON_CHARS ("Bob is away" / "You play
// for them"; a line of the feed has no such colon), else the player the line names (or "XCOM"), else "Co-op"; the body is the
// rest with a capital, each cut at a word boundary (CoopChat.CutText): "Ann" / "Is flying to Operation Blood Saga". A long
// name cuts the title and leaves the body whole. Every text the mod posts fits the body but the parts a player or the game
// names (soldier, mission, project); those are cut. The text is not escaped yet.
static function SplitLine(string Line, out string Title, out string Body)
{
	local string Name, Best;
	local int Slot, At, Colon;

	for (Slot = 0; Slot < class'CoopRoster'.const.MAX_PLAYERS; Slot++)
	{
		Name = class'CoopRoster'.static.DisplayName(Slot);
		if (Len(Name) > Len(Best) && Left(Line, Len(Name) + 1) ~= (Name $ " "))
		{
			Best = Name;
		}
	}
	if (Best == "" && Left(Line, 5) ~= "XCOM ")
	{
		Best = "XCOM";
	}
	At = InStr(Line, REFUSED);
	Colon = InStr(Line, ": ");
	if (At != INDEX_NONE)
	{
		// the build numbers stay in the log and the toast of the menus: "Cleo's mods differ" or "Cleo's co-op mod differs"
		Title = "Join refused";
		Body = Left(Line, At);
		if (Mid(Line, At + Len(REFUSED)) != "")
		{
			Body = Repl(Body, "mods differ", "co-op mod differs");
		}
	}
	else if (Colon > 0 && Colon <= NOTICE_COLON_CHARS)
	{
		Title = Left(Line, Colon);
		Body = Mid(Line, Colon + 2);
	}
	else if (Best != "")
	{
		Title = Best;
		Body = Mid(Line, Len(Best) + 1);
	}
	else
	{
		Title = "Co-op";
		Body = Line;
	}
	Body = Caps(Left(Body, 1)) $ Mid(Body, 1);
	Title = class'CoopChat'.static.CutText(Title, NOTICE_TITLE_CHARS);
	Body = class'CoopChat'.static.CutText(Body, NOTICE_BODY_CHARS);
}

// Shows Line as one of the game's notices (SplitLine); the staff icon marks a line of the other players' work.
static function PostLine(XComPresentationLayerBase Pres, string Line)
{
	local string Title, Body;

	SplitLine(Line, Title, Body);
	Pres.NotifyBanner(class'CoopChat'.static.Escape(Title), class'UIUtilities_Image'.const.EventQueue_Staff, class'CoopChat'.static.Escape(Body));
}

// CoopHUDScreen's timer: the lines that wait go to the game's notices, oldest first, while it can show them.
static function ShowWaiting()
{
	local string Line;

	while (default.Waiting.Length > 0 && NoticesReady())
	{
		Line = default.Waiting[0];
		default.Waiting.Remove(0, 1);
		PostLine(LocalPres(), Line);
		`log("feed shown:" @ Line,, 'CoopAvengerFeed');
	}
}

// The object as it was one frame before Frame; none for an object Frame created.
static function XComGameState_BaseObject Before(XComGameState Frame, int ObjectID)
{
	return `XCOMHISTORY.GetGameStateForObjectID(ObjectID, eReturnType_Reference, Frame.HistoryIndex - 1);
}

// "research on Alien Biotech", "Proving Ground project Experimental Ammo"
static function string ProjectName(XComGameState_Tech Tech)
{
	if (Tech.GetMyTemplate().bProvingGround)
	{
		return "Proving Ground project " $ Tech.GetDisplayName();
	}
	if (Tech.GetMyTemplate().bShadowProject)
	{
		return "Shadow Chamber project " $ Tech.GetDisplayName();
	}
	return "research on " $ Tech.GetDisplayName();
}

static function string ItemName(XComGameState_Item Item)
{
	return Item.GetMyTemplate().GetItemFriendlyNameNoStats();
}

static function string FacilityName(int ObjectID)
{
	local XComGameState_FacilityXCom Facility;

	Facility = XComGameState_FacilityXCom(`XCOMHISTORY.GetGameStateForObjectID(ObjectID));
	return Facility != none ? Facility.GetMyTemplate().DisplayName : "";
}

// A place on the Geoscape: a mission by its operation name, a region, haven or point of interest by its name.
static function string PlaceName(int ObjectID)
{
	local XComGameState_BaseObject Place;

	Place = `XCOMHISTORY.GetGameStateForObjectID(ObjectID);
	if (XComGameState_MissionSite(Place) != none)
	{
		return XComGameState_MissionSite(Place).GeneratedMission.BattleOpName;
	}
	if (XComGameState_ScanningSite(Place) != none)
	{
		return XComGameState_ScanningSite(Place).GetDisplayName();
	}
	return "";
}

// CoopSession.OnNewGameState: a frame this machine made while it holds control.
static function FrameMade(XComGameState Frame)
{
	local XComGameStateContext_ChangeContainer Container;
	local string Change;

	Init();
	Container = XComGameStateContext_ChangeContainer(Frame.GetContext());
	if (Container != none)
	{
		Change = Container.ChangeInfo;
	}
	HeadquartersLines(Frame, Change);
	ProjectLines(Frame, Change);
	UnitLines(Frame, Change);
	StaffLines(Frame);
	UpgradeLines(Frame);
	CovertActionLines(Frame);
	RegionLines(Frame, Change);
	if (Change == "Place Card in Slot" || Change == "Remove Card from Slot")
	{
		OrderLines(Frame);
	}
	else if (Change == "Buy Black Market Item")
	{
		BoughtLines(Frame);
	}
	else if (Change == "Trading Post Exchange")
	{
		SoldLines(Frame);
	}
	else if (Change == "Update Scanning Site")
	{
		ScanLines(Frame);
	}
	else if (Change == "Launch Mission Selected" && PlaceName(`XCOMHQ.MissionRef.ObjectID) != "")
	{
		Emit(Actor() @ "launched" @ PlaceName(`XCOMHQ.MissionRef.ObjectID));
	}
}

// Research done, a facility done, the Avenger's next destination.
static function HeadquartersLines(XComGameState Frame, string Change)
{
	local XComGameStateHistory History;
	local XComGameState_HeadquartersXCom HQ, Old;
	local StateObjectReference Ref;

	foreach Frame.IterateByClassType(class'XComGameState_HeadquartersXCom', HQ)
	{
		break;
	}
	if (HQ == none)
	{
		return;
	}
	Old = XComGameState_HeadquartersXCom(Before(Frame, HQ.ObjectID));
	if (Old == none)
	{
		return;
	}
	History = `XCOMHISTORY;
	foreach HQ.TechsResearched(Ref)
	{
		if (Old.TechsResearched.Find('ObjectID', Ref.ObjectID) == INDEX_NONE)
		{
			Emit("XCOM finished" @ ProjectName(XComGameState_Tech(History.GetGameStateForObjectID(Ref.ObjectID))));
		}
	}
	foreach HQ.Facilities(Ref)
	{
		if (Old.Facilities.Find('ObjectID', Ref.ObjectID) == INDEX_NONE)
		{
			Emit("XCOM finished building the" @ FacilityName(Ref.ObjectID));
		}
	}
	if (Change == "Set Pending Point Of Travel" && HQ.SelectedDestination.ObjectID != 0 && HQ.SelectedDestination.ObjectID != HQ.ObjectID
		&& PlaceName(HQ.SelectedDestination.ObjectID) != "")
	{
		Emit(Actor() @ "is flying to" @ PlaceName(HQ.SelectedDestination.ObjectID));
	}
}

// Research, a Proving Ground or Shadow Chamber project started or resumed; a facility or an item project started;
// an item built at once.
static function ProjectLines(XComGameState Frame, string Change)
{
	local XComGameStateHistory History;
	local XComGameState_HeadquartersProjectResearch Research, OldResearch;
	local XComGameState_HeadquartersProjectBuildFacility BuildFacility;
	local XComGameState_HeadquartersProjectBuildItem BuildItem;
	local XComGameState_Item Item, OldItem;
	local string Facility;
	local bool bItemProject;

	History = `XCOMHISTORY;
	if (Change == "Adding Research Project" || Change == "Adding Proving Ground Project")
	{
		foreach Frame.IterateByClassType(class'XComGameState_HeadquartersProjectResearch', Research)
		{
			OldResearch = XComGameState_HeadquartersProjectResearch(Before(Frame, Research.ObjectID));
			if (OldResearch == none || (OldResearch.bForcePaused && !Research.bForcePaused))
			{
				Emit(Actor() @ "started" @ ProjectName(XComGameState_Tech(History.GetGameStateForObjectID(Research.ProjectFocus.ObjectID))));
			}
		}
	}
	foreach Frame.IterateByClassType(class'XComGameState_HeadquartersProjectBuildFacility', BuildFacility)
	{
		if (Before(Frame, BuildFacility.ObjectID) == none)
		{
			Facility = FacilityName(BuildFacility.ProjectFocus.ObjectID);
			Emit(Actor() @ "started building" @ Article(Facility) @ Facility);
		}
	}
	foreach Frame.IterateByClassType(class'XComGameState_HeadquartersProjectBuildItem', BuildItem)
	{
		if (Before(Frame, BuildItem.ObjectID) == none)
		{
			bItemProject = true;
			Emit(Actor() @ "started building" @ ItemPhrase(ItemName(XComGameState_Item(History.GetGameStateForObjectID(BuildItem.ProjectFocus.ObjectID)))));
		}
	}
	if (Change != "Adding Item Project" || bItemProject)
	{
		return;
	}
	// built at once: the new item, or the stack it joined
	foreach Frame.IterateByClassType(class'XComGameState_Item', Item)
	{
		OldItem = XComGameState_Item(Before(Frame, Item.ObjectID));
		if (!Item.bRemoved && (OldItem == none || Item.Quantity > OldItem.Quantity))
		{
			Emit(Actor() @ "built" @ ItemPhrase(ItemName(Item)));
			return;
		}
	}
}

// Loadout changes (sent later, one line per soldier, see NoteEquip), promotions, a new name or look.
static function UnitLines(XComGameState Frame, string Change)
{
	local XComGameStateHistory History;
	local XComGameState_Unit Unit, Old;
	local StateObjectReference Ref;
	local SCATProgression Progress, OldProgress;
	local X2AbilityTemplate Ability;
	local name AbilityName;
	local array<int> Removed;
	local float Now;
	local int Added;
	local bool bHad;

	if (Change != "Equip Item" && Change != "Soldier Promotion" && Change != "Resistance Hero Promotion" && Change != "Unit Customize")
	{
		return;
	}
	History = `XCOMHISTORY;
	Now = class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds;
	foreach Frame.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		Old = XComGameState_Unit(Before(Frame, Unit.ObjectID));
		if (Old == none)
		{
			continue;
		}
		if (Change == "Equip Item")
		{
			Removed.Length = 0;
			foreach Old.InventoryItems(Ref)
			{
				if (Unit.InventoryItems.Find('ObjectID', Ref.ObjectID) == INDEX_NONE)
				{
					Removed.AddItem(Ref.ObjectID);
				}
			}
			Added = 0;
			foreach Unit.InventoryItems(Ref)
			{
				if (Old.InventoryItems.Find('ObjectID', Ref.ObjectID) == INDEX_NONE)
				{
					NoteEquip(Unit.ObjectID, Unit.GetName(eNameType_RankFull), Ref.ObjectID,
						ItemPhrase(ItemName(XComGameState_Item(History.GetGameStateForObjectID(Ref.ObjectID)))),
						Added < Removed.Length ? Removed[Added] : 0, Now);
					Added++;
				}
			}
		}
		else if (Change == "Unit Customize")
		{
			if (Old.GetName(eNameType_RankFull) != Unit.GetName(eNameType_RankFull))
			{
				Emit(Actor() @ "renamed" @ Old.GetName(eNameType_RankFull) @ "to" @ Unit.GetName(eNameType_RankFull));
			}
			else
			{
				Emit(Actor() @ "customized" @ Unit.GetName(eNameType_RankFull));
			}
		}
		else
		{
			foreach Unit.m_SoldierProgressionAbilties(Progress)
			{
				bHad = false;
				foreach Old.m_SoldierProgressionAbilties(OldProgress)
				{
					bHad = bHad || (OldProgress.iRank == Progress.iRank && OldProgress.iBranch == Progress.iBranch);
				}
				if (!bHad)
				{
					AbilityName = Unit.GetAbilityName(Progress.iRank, Progress.iBranch);
					Ability = class'X2AbilityTemplateManager'.static.GetAbilityTemplateManager().FindAbilityTemplate(AbilityName);
					Emit(Actor() @ "promoted" @ Unit.GetName(eNameType_RankFull) @ "with" @ ((Ability != none && Ability.LocFriendlyName != "") ? Ability.LocFriendlyName : string(AbilityName)));
				}
			}
		}
	}
}

// A soldier, engineer or scientist put into a facility, a construction or an excavation (not a covert action:
// the covert action line names it).
static function StaffLines(XComGameState Frame)
{
	local XComGameState_StaffSlot Slot, Old;
	local XComGameState_HeadquartersRoom Room;
	local string Place;

	foreach Frame.IterateByClassType(class'XComGameState_StaffSlot', Slot)
	{
		if (Slot.AssignedStaff.UnitRef.ObjectID == 0 || Slot.AssignedStaff.bGhostUnit || Slot.CovertAction.ObjectID != 0)
		{
			continue;
		}
		Old = XComGameState_StaffSlot(Before(Frame, Slot.ObjectID));
		if (Old != none && Old.AssignedStaff.UnitRef.ObjectID == Slot.AssignedStaff.UnitRef.ObjectID)
		{
			continue;
		}
		if (Slot.Facility.ObjectID != 0)
		{
			Place = "to the" @ FacilityName(Slot.Facility.ObjectID);
		}
		else
		{
			Room = XComGameState_HeadquartersRoom(`XCOMHISTORY.GetGameStateForObjectID(Slot.Room.ObjectID));
			Place = (Room != none && Room.UnderConstruction && Room.GetBuildFacilityProject() != none)
				? "to build the" @ FacilityName(Room.GetBuildFacilityProject().ProjectFocus.ObjectID)
				: "to excavate a room";
		}
		Emit(Actor() @ "assigned" @ class'CoopPresence'.static.UnitName(Slot.AssignedStaff.UnitRef.ObjectID) @ Place);
	}
}

static function UpgradeLines(XComGameState Frame)
{
	local XComGameState_FacilityXCom Facility, Old;
	local XComGameState_FacilityUpgrade Upgrade;
	local StateObjectReference Ref;

	foreach Frame.IterateByClassType(class'XComGameState_FacilityXCom', Facility)
	{
		Old = XComGameState_FacilityXCom(Before(Frame, Facility.ObjectID));
		if (Old == none)
		{
			continue;
		}
		foreach Facility.Upgrades(Ref)
		{
			if (Old.Upgrades.Find('ObjectID', Ref.ObjectID) == INDEX_NONE)
			{
				Upgrade = XComGameState_FacilityUpgrade(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
				Emit(Actor() @ "upgraded" @ Facility.GetMyTemplate().DisplayName @ "with" @ Upgrade.GetMyTemplate().DisplayName);
			}
		}
	}
}

static function CovertActionLines(XComGameState Frame)
{
	local XComGameState_CovertAction Action, Old;

	foreach Frame.IterateByClassType(class'XComGameState_CovertAction', Action)
	{
		Old = XComGameState_CovertAction(Before(Frame, Action.ObjectID));
		if (Action.bStarted && (Old == none || !Old.bStarted))
		{
			Emit(Actor() @ "started covert action" @ Action.GetDisplayName());
		}
	}
}

// Contact started (the region can be scanned for contact) and contact made.
static function RegionLines(XComGameState Frame, string Change)
{
	local XComGameState_WorldRegion Region, Old;

	foreach Frame.IterateByClassType(class'XComGameState_WorldRegion', Region)
	{
		Old = XComGameState_WorldRegion(Before(Frame, Region.ObjectID));
		if (Old == none)
		{
			continue;
		}
		if (Old.ResistanceLevel < eResLevel_Contact && Region.ResistanceLevel >= eResLevel_Contact)
		{
			Emit("XCOM made contact with" @ Region.GetDisplayName());
		}
		else if (Change == "Initiate Making Contact" && Region.bCanScanForContact && !Old.bCanScanForContact)
		{
			Emit(Actor() @ "started contact with" @ Region.GetDisplayName());
		}
	}
}

// Resistance orders put in, taken out or replaced: the faction slots and the wild card slots.
static function OrderLines(XComGameState Frame)
{
	local XComGameState_ResistanceFaction Faction, OldFaction;
	local XComGameState_HeadquartersResistance ResHQ, OldResHQ;

	foreach Frame.IterateByClassType(class'XComGameState_ResistanceFaction', Faction)
	{
		OldFaction = XComGameState_ResistanceFaction(Before(Frame, Faction.ObjectID));
		if (OldFaction != none)
		{
			CardLines(Faction.CardSlots, OldFaction.CardSlots);
		}
	}
	foreach Frame.IterateByClassType(class'XComGameState_HeadquartersResistance', ResHQ)
	{
		OldResHQ = XComGameState_HeadquartersResistance(Before(Frame, ResHQ.ObjectID));
		if (OldResHQ != none)
		{
			CardLines(ResHQ.WildCardSlots, OldResHQ.WildCardSlots);
		}
	}
}

static function CardLines(array<StateObjectReference> Slots, array<StateObjectReference> OldSlots)
{
	local int i, Card, OldCard;

	for (i = 0; i < Max(Slots.Length, OldSlots.Length); i++)
	{
		Card = i < Slots.Length ? Slots[i].ObjectID : 0;
		OldCard = i < OldSlots.Length ? OldSlots[i].ObjectID : 0;
		if (Card == OldCard)
		{
			continue;
		}
		if (OldCard == 0)
		{
			Emit(Actor() @ "put" @ CardName(Card) @ "in the orders");
		}
		else if (Card == 0)
		{
			Emit(Actor() @ "took" @ CardName(OldCard) @ "out of the orders");
		}
		else
		{
			Emit(Actor() @ "swapped" @ CardName(OldCard) @ "for" @ CardName(Card));
		}
	}
}

static function string CardName(int ObjectID)
{
	local XComGameState_StrategyCard Card;

	Card = XComGameState_StrategyCard(`XCOMHISTORY.GetGameStateForObjectID(ObjectID));
	return Card != none ? Card.GetDisplayName() : "";
}

static function BoughtLines(XComGameState Frame)
{
	local XComGameState_BlackMarket Market, Old;
	local Commodity Offer, Remaining;
	local bool bRemains;

	foreach Frame.IterateByClassType(class'XComGameState_BlackMarket', Market)
	{
		Old = XComGameState_BlackMarket(Before(Frame, Market.ObjectID));
		if (Old == none)
		{
			continue;
		}
		foreach Old.ForSaleItems(Offer)
		{
			bRemains = false;
			foreach Market.ForSaleItems(Remaining)
			{
				bRemains = bRemains || Remaining.RewardRef.ObjectID == Offer.RewardRef.ObjectID;
			}
			if (!bRemains)
			{
				Emit(Actor() @ "bought" @ Offer.Title @ "at the Black Market");
			}
		}
	}
}

// Items that left the inventory (all of a kind) or got fewer, in one line.
static function SoldLines(XComGameState Frame)
{
	local XComGameState_HeadquartersXCom HQ, Old;
	local XComGameState_Item Item, OldItem;
	local StateObjectReference Ref;
	local array<string> Sold;
	local array<int> Gone;

	foreach Frame.IterateByClassType(class'XComGameState_HeadquartersXCom', HQ)
	{
		Old = XComGameState_HeadquartersXCom(Before(Frame, HQ.ObjectID));
		if (Old == none)
		{
			continue;
		}
		foreach Old.Inventory(Ref)
		{
			if (HQ.Inventory.Find('ObjectID', Ref.ObjectID) == INDEX_NONE)
			{
				Gone.AddItem(Ref.ObjectID);
				OldItem = XComGameState_Item(Before(Frame, Ref.ObjectID));
				Sold.AddItem(SoldPhrase(OldItem, OldItem.Quantity));
			}
		}
	}
	foreach Frame.IterateByClassType(class'XComGameState_Item', Item)
	{
		OldItem = XComGameState_Item(Before(Frame, Item.ObjectID));
		if (OldItem != none && Gone.Find(Item.ObjectID) == INDEX_NONE && Item.Quantity < OldItem.Quantity)
		{
			Sold.AddItem(SoldPhrase(Item, OldItem.Quantity - Item.Quantity));
		}
	}
	if (Sold.Length > 0)
	{
		Emit(Actor() @ "sold" @ ListPhrase(Sold) @ "at the Black Market");
	}
}

// "an Alien Alloy", "3 Elerium Cores"
static function string SoldPhrase(XComGameState_Item Item, int Count)
{
	return Count == 1 ? ItemPhrase(ItemName(Item)) : Count @ Item.GetMyTemplate().GetItemFriendlyNamePlural();
}

// A scan started: the frame comes before the Geoscape's clock speeds up for the scan (UIStrategyMap.ToggleScan), so a
// clock at normal speed means this frame starts the scan, not stops it.
static function ScanLines(XComGameState Frame)
{
	local XComGameState_ScanningSite Site;

	if (`GAME.GetGeoscape().IsScanning())
	{
		return;
	}
	foreach Frame.IterateByClassType(class'XComGameState_ScanningSite', Site)
	{
		Emit(Actor() @ "started a scan at" @ PlaceName(Site.ObjectID));
		return;
	}
}
