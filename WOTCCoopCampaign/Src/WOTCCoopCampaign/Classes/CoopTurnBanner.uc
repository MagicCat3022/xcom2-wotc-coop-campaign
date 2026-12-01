//---------------------------------------------------------------------------------------
//  FILE:    CoopTurnBanner.uc
//  PURPOSE: In co-op missions every player sees whose turn it is: a box at the top of the screen
//           (CoopTurnBannerPanel, on CoopHUDScreen) shows "YOUR TURN" on the machine whose player's soldiers now
//           act, with the game's XCOM turn sound, and "ANN'S TURN" (that player's short name, CoopRoster.ShortName)
//           on the others, in that player's flag color. The machine that begins an XCom
//           initiative announces it (CoopTacticalRuleset) with "CoopTurnOf"(slot); the host passes
//           a guest's announcement on to the other guests (guests connect only to the host).
//           Enemy turns keep the game's own banners. A banner that comes before CoopHUDScreen loads on this map
//           shows once it loads.
//           A plain Object (delegates on the network manager must not point at Actors).
//---------------------------------------------------------------------------------------
class CoopTurnBanner extends Object config(CoopCampaign);

const TURN_SOUND = "SoundTacticalUI.TacticalUI_XCOMTurn";
const NO_PENDING = -9;

var config bool bInited;       // config only so the default may be written
var config int LastLocalSlot;  // the player whose turn this machine announced last (-1 = none since)
var config int PendingSlot;    // the banner that came before CoopHUDScreen loaded (NO_PENDING = none)
var config string PendingMap;  // the map it came on

static function Init()
{
	local CoopTurnBanner Banner;

	if (default.bInited)
	{
		return;
	}
	default.bInited = true;
	default.LastLocalSlot = -1;
	default.PendingSlot = NO_PENDING;
	Banner = new class'CoopTurnBanner';
	`XCOMNETMANAGER.AddReceiveRemoteCommandDelegate(Banner.OnRemoteCommand);
}

// CoopTacticalRuleset: this machine just began an initiative entry.
static function OnLocalInitiativeBegun(XComGameState_BaseObject Entry)
{
	local XComGameState_AIGroup Group;
	local XComGameState_Player Player;
	local int Slot;

	if (!class'CoopRole'.static.CoopActive() || Entry == none)
	{
		return;
	}
	Group = XComGameState_AIGroup(Entry);
	Player = XComGameState_Player(Entry);
	if (!((Group != none && Group.TeamName == eTeam_XCom) || (Player != none && Player.TeamFlag == eTeam_XCom)))
	{
		// an enemy entry: the next XCom entry is a new turn. Once per enemy turn, take down the banner of the
		// player who just played, here and on the other machines ("CoopTurnOf"(-1)).
		if (default.LastLocalSlot != -2)
		{
			default.LastLocalSlot = -2;
			Init();
			Show(-1);
			Send(-1);
		}
		return;
	}
	Slot = class'CoopTactical'.static.ControllerOfInitiative(Entry);
	if (Slot == default.LastLocalSlot)
	{
		return;    // the XCom player entry and the host's own group follow each other: one banner
	}
	default.LastLocalSlot = Slot;
	Init();
	Show(Slot);
	Send(Slot);
}

// CoopTacticalRuleset: this machine handed the turn to another; its next begin is a new turn.
static function OnHandedOver()
{
	default.LastLocalSlot = -1;
}

// CoopWatchHUD: a guest that enters a running mission came after the turn's "CoopTurnOf"; it shows the banner of the
// XCom entry that has the initiative (BattleData.UnitActionInitiativeRef), as the other machines show it. None in an
// enemy turn.
static function ShowRunningTurn()
{
	local XComGameState_BattleData BattleData;
	local XComGameState_BaseObject Entry;
	local XComGameState_AIGroup Group;
	local XComGameState_Player Player;
	local int Slot;

	BattleData = XComGameState_BattleData(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_BattleData', true));
	if (!class'CoopRole'.static.CoopActive() || BattleData == none)
	{
		return;
	}
	Entry = `XCOMHISTORY.GetGameStateForObjectID(BattleData.UnitActionInitiativeRef.ObjectID);
	Group = XComGameState_AIGroup(Entry);
	Player = XComGameState_Player(Entry);
	if (!((Group != none && Group.TeamName == eTeam_XCom) || (Player != none && Player.TeamFlag == eTeam_XCom)))
	{
		return;
	}
	Slot = class'CoopTactical'.static.ControllerOfInitiative(Entry);
	if (Slot == class'CoopRole'.static.LocalSlot())
	{
		return;
	}
	`log("turn banner of the turn in progress: initiative" @ Entry.ObjectID,, 'CoopBanner');
	Init();
	Show(Slot);
}

static function Send(int Slot)
{
	local array<byte> Params;

	if (!`XCOMNETMANAGER.HasConnections())
	{
		return;
	}
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(Slot, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopTurnOf", Params);
}

static function string TurnText(int Slot)
{
	if (Slot == class'CoopRole'.static.LocalSlot())
	{
		return "YOUR TURN";
	}
	return Caps(class'CoopRoster'.static.ShortName(Slot)) $ "'S TURN";
}

static function Show(int Slot)
{
	local WorldInfo World;
	local CoopHUDScreen HUD;

	World = class'WorldInfo'.static.GetWorldInfo();
	`log("turn banner:" @ (Slot < 0 ? "(hidden: enemy turn)" : TurnText(Slot)) @ "(player" @ Slot $ ")",, 'CoopBanner');
	if (Slot >= 0 && Slot == class'CoopRole'.static.LocalSlot())
	{
		World.PlayAkEvent(AkEvent(DynamicLoadObject(TURN_SOUND, class'AkEvent')));
		`log("turn banner sound:" @ TURN_SOUND,, 'CoopBanner');
	}
	foreach World.AllActors(class'CoopHUDScreen', HUD)
	{
		if (HUD.TurnBanner != none)
		{
			Draw(HUD.TurnBanner, Slot);
			return;
		}
	}
	default.PendingSlot = Slot;
	default.PendingMap = World.GetMapName();
	`log("turn banner waits for the co-op HUD",, 'CoopBanner');
}

// CoopTurnBannerPanel, as CoopHUDScreen loads: the banner that came before it on this map.
static function ShowPending(CoopTurnBannerPanel Panel)
{
	if (default.PendingSlot == NO_PENDING || default.PendingMap != class'WorldInfo'.static.GetWorldInfo().GetMapName())
	{
		return;
	}
	Draw(Panel, default.PendingSlot);
	default.PendingSlot = NO_PENDING;
}

static function Draw(CoopTurnBannerPanel Panel, int Slot)
{
	if (Slot < 0)
	{
		Panel.HideBanner();
		return;
	}
	Panel.BannerSlot = Slot;
	// another player's turn stays up while they play; "YOUR TURN" goes after a few seconds
	Panel.ShowText(TurnText(Slot), class'CoopUnitFlag'.static.OwnerColor(Slot), Slot != class'CoopRole'.static.LocalSlot());
	`log("turn banner shown: stays=" $ (Slot != class'CoopRole'.static.LocalSlot()),, 'CoopBanner');
}

function OnRemoteCommand(string Command, array<byte> RawParams)
{
	local int Slot;

	if (Command != "CoopTurnOf")
	{
		return;
	}
	Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
	if (!class'CoopSession'.static.InTactical())
	{
		return;
	}
	if (Slot != class'CoopRole'.static.LocalSlot())
	{
		Show(Slot);
	}
	if (!class'CoopRole'.static.IsGuest() && class'CoopRole'.default.ConnectedSlots.Length > 1)
	{
		Send(Slot);    // forward a guest's turn to the other guests (the sender ignores its own slot)
	}
}
