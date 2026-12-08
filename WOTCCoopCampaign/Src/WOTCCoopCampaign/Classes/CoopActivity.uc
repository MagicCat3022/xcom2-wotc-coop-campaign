//---------------------------------------------------------------------------------------
//  FILE:    CoopActivity.uc
//  PURPOSE: What each player is doing on the Avenger, for the others ("In the Armory", "On the Geoscape").
//           Every second (CoopLink's timer) a machine on the Avenger names the screen its player is in, and
//           sends "CoopActivity"(slot, text, editing, control) when that changes and every 10 s (for players who
//           join later); editing is 1 while the player has an edit screen open (CoopEditGate), control is 1 while
//           the player holds control of the Avenger (CoopSession.bHasBaton). The host passes a guest's activity on to
//           the other guests, and says it again for a guest whose game plays a story movie. CoopPlayersPanel shows it; the host's Avenger autosave waits while a guest edits
//           (CoopAutosaveMgr); the co-op tag names the player with control (CoopPlayersPanel); a follower follows the
//           player with control (CoopFollow).
//           A plain Object; the state lives in class defaults (they survive map changes).
//---------------------------------------------------------------------------------------
class CoopActivity extends Object config(CoopCampaign);

const RESEND_SECONDS = 10;
const MAX_PLAYERS = 4;
const IDLE_TEXT = "Looking around the Avenger";   // the ordinary state: the player panel shows nothing for it

// What a guest's soldier request changes (CoopEditGate, CoopSession.REQUEST_SOLDIER): the request carries a code, and the
// texts of the holder and of the toasts name it (SoldierWork).
const WORK_GEAR = 0;
const WORK_LOADOUT = 1;
const WORK_ABILITIES = 2;
const WORK_UPGRADES = 3;
const WORK_PCS = 4;
const WORK_APPEARANCE = 5;

var config bool bInited;
var config string LocalShown;          // our activity as last sent
var config bool bLocalEditing;         // our edit screen state as last sent
var config bool bLocalControl;         // our control of the Avenger as last sent
var config int LocalSentAt;            // clock seconds of the last send
var config array<string> SlotText;     // by player slot: what that player is doing ("" = unknown)
var config array<int> SlotEditing;     // by player slot: 1 while that player has an edit screen open
var config array<int> SlotControl;     // by player slot: 1 while that player holds control of the Avenger
var config array<int> SlotAt;          // by player slot: clock seconds of the last news

static function Init()
{
	local CoopActivity Listener;

	if (default.bInited)
	{
		return;
	}
	default.bInited = true;
	default.SlotText.Length = MAX_PLAYERS;
	default.SlotEditing.Length = MAX_PLAYERS;
	default.SlotControl.Length = MAX_PLAYERS;
	default.SlotAt.Length = MAX_PLAYERS;
	Listener = new class'CoopActivity';
	`XCOMNETMANAGER.AddReceiveRemoteCommandDelegate(Listener.OnRemoteCommand);
}

// The screens that tell what a player is doing; the first match from the top of the stack wins.
static function string TextFor(UIScreen Screen)
{
	if (Screen == none)                              return "";
	if (Screen.IsA('UISquadSelect'))                 return "Picking the squad";
	if (Screen.IsA('UIPersonnel_SquadSelect'))       return "Picking the squad";
	if (Screen.IsA('UIArmory_Promotion') || Screen.IsA('UIArmory_PromotionHero') || Screen.IsA('UIArmory_PromotionPsiOp'))
	                                                 return "Promoting a soldier";
	if (Screen.IsA('UIArmory_Loadout'))              return "Changing a soldier's loadout";
	if (Screen.IsA('UIArmory_WeaponUpgrade'))        return "Upgrading a weapon";
	if (Screen.IsA('UIArmory_Implants') || Screen.IsA('UIInventory_Implants'))
	                                                 return "Fitting PCS implants";
	if (Screen.IsA('UIArmory_Photobooth'))           return "In the photo booth";
	if (Screen.IsA('UICustomize'))                   return "Customizing a soldier";
	if (Screen.IsA('UIArmory'))                      return "In the Armory";
	if (Screen.IsA('UIChooseResearch'))              return "Choosing research";
	if (Screen.IsA('UIChooseProject'))               return "Choosing a Proving Ground project";
	if (Screen.IsA('UIChooseClass'))                 return "Training a soldier's class";
	if (Screen.IsA('UIChoosePsiAbility'))            return "Choosing a psionic ability";
	if (Screen.IsA('UIChooseUpgrade'))               return "Upgrading a facility";
	if (Screen.IsA('UIChooseFacility') || Screen.IsA('UIBuildFacilities'))
	                                                 return "Building facilities";
	// before the inventory: the loot recovered is a UIInventory
	if (Screen.IsA('UIAfterAction') || Screen.IsA('UIMissionSummary') || Screen.IsA('UIInventory_LootRecovered') || Screen.IsA('UIRewardsRecap'))
	                                                 return "Reviewing the mission";
	if (Screen.IsA('UIInventory_BuildItems'))        return "Building items in Engineering";
	if (Screen.IsA('UIOfficerTrainingSchool'))       return "At the Guerrilla Tactics School";
	if (Screen.IsA('UIInventory'))                   return "Looking at the inventory";
	if (Screen.IsA('UIRecruitSoldiers'))             return "Recruiting soldiers";
	if (Screen.IsA('UIPersonnel'))                   return "Managing personnel";
	if (Screen.IsA('UIBlackMarket') || Screen.IsA('UIBlackMarket_Buy') || Screen.IsA('UIBlackMarket_Sell'))
	                                                 return "At the Black Market";
	if (Screen.IsA('UIResistanceGoods'))             return "Trading with the Resistance";
	if (Screen.IsA('UICovertActions'))               return "Planning covert actions";
	if (Screen.IsA('UIStrategyPolicy'))              return "Setting Resistance Orders";
	if (Screen.IsA('UIResistanceReport') || Screen.IsA('UIResistanceReport_ChosenEvents') || Screen.IsA('UIResistanceReport_FactionEvents'))
	                                                 return "Reading the Resistance report";
	if (Screen.IsA('UIAlert'))                       return "Reading an alert";
	if (Screen.IsA('UIFacility_Labs'))               return "In the Research Lab";
	if (Screen.IsA('UIFacility_Workshop') || Screen.IsA('UIFacility_Storage'))
	                                                 return "In Engineering";
	if (Screen.IsA('UIFacility_ProvingGround'))      return "In the Proving Ground";
	if (Screen.IsA('UIFacility_Infirmary'))          return "In the Infirmary";
	if (Screen.IsA('UIFacility_TrainingCenter'))     return "In the Training Center";
	if (Screen.IsA('UIFacility_PsiLab'))             return "In the Psi Lab";
	if (Screen.IsA('UIFacility_ShadowChamber'))      return "In the Shadow Chamber";
	if (Screen.IsA('UIFacility_CovertActions'))      return "In the Resistance Ring";
	if (Screen.IsA('UIFacility_BarMemorial'))        return "In the Bar";
	if (Screen.IsA('UIFacility_LivingQuarters'))     return "In the Living Quarters";
	if (Screen.IsA('UIFacility'))                    return "Visiting a facility";
	if (Screen.IsA('UIStrategyMap'))                 return "On the Geoscape";
	if (Screen.IsA('UIFacilityGrid') || Screen.IsA('UIAvengerHUD'))
	                                                 return IDLE_TEXT;
	return "";
}

static function int WorkCode(UIScreen Screen)
{
	if (Screen.IsA('UIArmory_Loadout'))              return WORK_LOADOUT;
	if (Screen.IsA('UIArmory_Promotion') || Screen.IsA('UIArmory_PromotionHero') || Screen.IsA('UIArmory_PromotionPsiOp'))
	                                                 return WORK_ABILITIES;
	if (Screen.IsA('UIArmory_WeaponUpgrade'))        return WORK_UPGRADES;
	if (Screen.IsA('UIArmory_Implants') || Screen.IsA('UIInventory_Implants'))
	                                                 return WORK_PCS;
	if (Screen.IsA('UICustomize'))                   return WORK_APPEARANCE;
	return WORK_GEAR;
}

// "Sgt. Hicks's loadout": the soldier and what Code changes of it.
static function string SoldierWork(int SoldierID, int Code)
{
	local XComGameState_Unit Unit;
	local string S;

	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(SoldierID));
	S = (Unit != none ? Unit.GetName(eNameType_RankLast) : "a soldier") $ "'s";
	switch (Code)
	{
	case WORK_LOADOUT:    return S @ "loadout";
	case WORK_ABILITIES:  return S @ "abilities";
	case WORK_UPGRADES:   return S @ "weapon upgrades";
	case WORK_PCS:        return S @ "PCS";
	case WORK_APPEARANCE: return S @ "appearance";
	}
	return S @ "gear";
}

// A story movie plays above whatever screen was last on top (the post-mission loot screen, say): while this game plays
// one, that says more than the screens do.
static function string PhaseText(int Phase)
{
	return Phase == class'CoopHeartbeat'.const.PHASE_CUTSCENE ? "Watching a cutscene" : "";
}

static function string LocalText()
{
	local XComPresentationLayerBase Pres;
	local string Text;
	local int i;

	if (XComHeadquartersGame(class'WorldInfo'.static.GetWorldInfo().Game) == none)
	{
		return "";
	}
	if (class'CoopFollow'.static.IsFollowing())
	{
		return "Watching" @ class'CoopRoster'.static.DisplayName(class'CoopFollow'.default.FollowSlot);
	}
	if (PhaseText(class'CoopHeartbeat'.default.MyPhase) != "")
	{
		return PhaseText(class'CoopHeartbeat'.default.MyPhase);
	}
	Pres = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres;
	if (Pres == none || Pres.ScreenStack == none)
	{
		return "";
	}
	for (i = 0; i < Pres.ScreenStack.Screens.Length; i++)
	{
		Text = TextFor(Pres.ScreenStack.Screens[i]);
		if (Text != "")
		{
			return Text;
		}
	}
	return "On the Avenger";
}

// The Avenger room (MapIndex) of the facility screen our player is in; -1 when there is none or the Geoscape is open
// above it.
static function int LocalRoom()
{
	local XComPresentationLayerBase Pres;
	local UIFacility Facility;
	local int i;

	if (XComHeadquartersGame(class'WorldInfo'.static.GetWorldInfo().Game) == none)
	{
		return -1;
	}
	Pres = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres;
	if (Pres == none || Pres.ScreenStack == none)
	{
		return -1;
	}
	for (i = 0; i < Pres.ScreenStack.Screens.Length; i++)
	{
		if (Pres.ScreenStack.Screens[i].IsA('UIStrategyMap'))
		{
			return -1;
		}
		Facility = UIFacility(Pres.ScreenStack.Screens[i]);
		if (Facility != none && Facility.GetFacility() != none && Facility.GetFacility().GetRoom() != none)
		{
			return Facility.GetFacility().GetRoom().MapIndex;
		}
	}
	return -1;
}

// CoopLink.Tick, every second.
static function Tick()
{
	local string Text;
	local bool bEditing, bControl;

	if (!class'CoopSession'.static.IsConnected())
	{
		return;
	}
	Init();
	RelayCutscenes();
	Text = LocalText();
	if (Text == "")
	{
		return;
	}
	bEditing = class'CoopEditGate'.static.IsEditing();
	bControl = class'CoopSession'.default.bHasBaton;
	if (Text != default.LocalShown || bEditing != default.bLocalEditing || bControl != default.bLocalControl
		|| class'CoopMissionLoading'.static.ClockSeconds() - default.LocalSentAt >= RESEND_SECONDS
		|| class'CoopMissionLoading'.static.ClockSeconds() < default.LocalSentAt)
	{
		if (Text != default.LocalShown || bEditing != default.bLocalEditing || bControl != default.bLocalControl)
		{
			`log("activity: player" @ class'CoopRole'.static.LocalSlot() @ Text @ "editing=" $ class'CoopHarness'.static.BoolStr(bEditing)
				@ "control=" $ class'CoopHarness'.static.BoolStr(bControl),, 'CoopActivity');
		}
		default.LocalShown = Text;
		default.bLocalEditing = bEditing;
		default.bLocalControl = bControl;
		default.LocalSentAt = class'CoopMissionLoading'.static.ClockSeconds();
		Note(class'CoopRole'.static.LocalSlot(), Text, bEditing, bControl);
		Send(class'CoopRole'.static.LocalSlot(), Text, bEditing, bControl);
	}
}

static function Send(int Slot, string Text, bool bEditing, bool bControl)
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Slot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Text, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(bEditing ? 1 : 0, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(bControl ? 1 : 0, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopActivity", Params);
}

static function Note(int Slot, string Text, bool bEditing, bool bControl)
{
	if (Slot < 0 || Slot >= MAX_PLAYERS)
	{
		return;
	}
	if (default.SlotText.Length < MAX_PLAYERS)
	{
		default.SlotText.Length = MAX_PLAYERS;
		default.SlotEditing.Length = MAX_PLAYERS;
		default.SlotControl.Length = MAX_PLAYERS;
		default.SlotAt.Length = MAX_PLAYERS;
	}
	default.SlotText[Slot] = Text;
	default.SlotEditing[Slot] = bEditing ? 1 : 0;
	default.SlotControl[Slot] = bControl ? 1 : 0;
	default.SlotAt[Slot] = class'CoopMissionLoading'.static.ClockSeconds();
}

// What Slot's player is doing, "" when unknown or stale (no news for 30 s).
static function string TextOf(int Slot)
{
	local int Age;

	if (Slot < 0 || Slot >= default.SlotText.Length || default.SlotText[Slot] == "")
	{
		return "";
	}
	Age = class'CoopMissionLoading'.static.ClockSeconds() - default.SlotAt[Slot];
	if ((Age >= 0 && Age <= 3 * RESEND_SECONDS)
		|| (default.SlotText[Slot] == PhaseText(class'CoopHeartbeat'.const.PHASE_CUTSCENE) && class'CoopHeartbeat'.static.InCutscene(Slot)))
	{
		return default.SlotText[Slot];    // a movie blocks the player's game, which cannot send news until it ends
	}
	return "";
}

// Host: a guest whose game plays a story movie cannot send its activity again; the host says it again for the guest, to
// the other guests, which hear no phase of a guest.
static function RelayCutscenes()
{
	local int Slot;

	if (class'CoopRole'.static.IsGuest() || class'CoopRole'.default.ConnectedSlots.Length < 2)
	{
		return;
	}
	foreach class'CoopRole'.default.ConnectedSlots(Slot)
	{
		if (Slot > 0 && Slot < default.SlotText.Length && default.SlotText[Slot] == PhaseText(class'CoopHeartbeat'.const.PHASE_CUTSCENE)
			&& class'CoopHeartbeat'.static.InCutscene(Slot)
			&& class'CoopDropWait'.static.Since(default.SlotAt[Slot]) >= RESEND_SECONDS)
		{
			Note(Slot, default.SlotText[Slot], default.SlotEditing[Slot] != 0, default.SlotControl[Slot] != 0);
			Send(Slot, default.SlotText[Slot], default.SlotEditing[Slot] != 0, default.SlotControl[Slot] != 0);
		}
	}
}

// Host: a connected guest has an edit screen open, as its last activity (not stale) said.
static function bool AnyGuestEditing()
{
	local int Slot;

	foreach class'CoopRole'.default.ConnectedSlots(Slot)
	{
		if (Slot > 0 && Slot < default.SlotEditing.Length && default.SlotEditing[Slot] != 0 && TextOf(Slot) != "")
		{
			return true;
		}
	}
	return false;
}

// The player who holds control of the Avenger: this player, the one whose activity (not stale) says so, or with one
// other player, that player. -1 while no news names one (several players, control on its way).
static function int ControlSlot()
{
	local int Slot, MySlot, Other, Others;

	MySlot = class'CoopRoster'.static.MySlot();
	if (class'CoopSession'.default.bHasBaton)
	{
		return MySlot;
	}
	Other = -1;
	for (Slot = 0; Slot < MAX_PLAYERS; Slot++)
	{
		if (Slot == MySlot)
		{
			continue;
		}
		if (Slot < default.SlotControl.Length && default.SlotControl[Slot] != 0 && TextOf(Slot) != "")
		{
			return Slot;
		}
		if (class'CoopRoster'.static.StateOf(Slot) != class'CoopRoster'.const.PS_NONE
			&& class'CoopRoster'.static.StateOf(Slot) != class'CoopRoster'.const.PS_LEFT)
		{
			Other = Slot;
			Others++;
		}
	}
	return Others == 1 ? Other : -1;
}

function OnRemoteCommand(string Command, array<byte> RawParams)
{
	local int Slot;
	local string Text;
	local bool bEditing, bControl;

	if (Command != "CoopActivity")
	{
		return;
	}
	Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	Text = class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams);
	bEditing = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams) != 0;
	bControl = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams) != 0;
	if (Slot == class'CoopRole'.static.LocalSlot())
	{
		return;    // our own, forwarded back
	}
	if (TextOf(Slot) != Text || (Slot >= 0 && Slot < default.SlotEditing.Length && (default.SlotEditing[Slot] != 0) != bEditing)
		|| (Slot >= 0 && Slot < default.SlotControl.Length && (default.SlotControl[Slot] != 0) != bControl))
	{
		`log("activity of player" @ Slot $ ":" @ Text @ "editing=" $ class'CoopHarness'.static.BoolStr(bEditing)
			@ "control=" $ class'CoopHarness'.static.BoolStr(bControl),, 'CoopActivity');
	}
	Note(Slot, Text, bEditing, bControl);
	if (!class'CoopRole'.static.IsGuest() && class'CoopRole'.default.ConnectedSlots.Length > 1)
	{
		Send(Slot, Text, bEditing, bControl);    // to the other guests (guests connect only to the host)
	}
}
