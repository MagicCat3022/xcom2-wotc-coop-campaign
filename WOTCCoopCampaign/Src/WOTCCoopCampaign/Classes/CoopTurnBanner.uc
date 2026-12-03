//---------------------------------------------------------------------------------------
//  FILE:    CoopTurnBanner.uc
//  PURPOSE: In co-op missions every player sees whose turn it is: a box at the top of the screen
//           (CoopTurnBannerPanel, on CoopHUDScreen) shows "YOUR TURN" on the machine whose player's soldiers now
//           act, with the game's XCOM turn sound, and "ANN'S TURN" (that player's short name, CoopRoster.ShortName)
//           on the others, in that player's flag color. Every box goes after a few seconds; the turn stays on the
//           game's second turn counter under the mission timer (CoopTurnCounter). The machine that begins an XCom
//           initiative announces it (CoopTacticalRuleset) with "CoopTurnOf"(slot); the host passes
//           a guest's announcement on to the other guests (guests connect only to the host). A guest that enters a
//           running mission came after its turn's "CoopTurnOf": the host answers its "CoopWatching" (CoopDropWait)
//           with the turn whose banner the host shows ("CoopTurnNow"(guest slot, turn slot)), and the guest shows it.
//           Enemy turns keep the game's own banners. A banner that comes before CoopHUDScreen loads on this map
//           shows once it loads.
//           Shared turns (CoopTactical.SharedTurns): every machine shows "SHARED TURN" in its own player's color,
//           with the sound, when XCOM's turn begins.
//           A plain Object (delegates on the network manager must not point at Actors).
//---------------------------------------------------------------------------------------
class CoopTurnBanner extends Object config(CoopCampaign);

const TURN_SOUND = "SoundTacticalUI.TacticalUI_XCOMTurn";
const NO_PENDING = -9;

var config bool bInited;       // config only so the default may be written
var config int LastLocalSlot;  // the player whose turn this machine announced last (-1 = none since)
var config int PendingSlot;    // the banner that came before CoopHUDScreen loaded (NO_PENDING = none)
var config string PendingMap;  // the map it came on
var config int ShownSlot;      // the player whose turn banner this machine showed last (-1 = none: an enemy turn)
var config string ShownMap;    // the map it was shown on

static function Init()
{
	local CoopTurnBanner Banner;

	if (default.bInited)
	{
		return;
	}
	default.bInited = true;
	default.LastLocalSlot = -1;
	default.ShownSlot = -1;
	default.PendingSlot = NO_PENDING;
	Banner = new class'CoopTurnBanner';
	`XCOMNETMANAGER.AddReceiveRemoteCommandDelegate(Banner.OnRemoteCommand);
}

// CoopTacticalRuleset: a mission began, or began again: the turn the last attempt showed is not this one's.
static function ForgetShown()
{
	default.ShownSlot = -1;
	default.ShownMap = "";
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

// Host, CoopDropWait: a guest that entered a running mission watches it ("CoopWatching"). Send it the turn whose
// banner this machine shows: the host shows every player's turn, and the mission history it sent names a guest's
// group only once that guest has handed its turn over (BattleData.UnitActionInitiativeRef).
static function SendRunningTurn(int ToSlot)
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(ToSlot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(default.ShownSlot, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopTurnNow", Params);
	`log("turn banner of the turn in progress sent to player" @ ToSlot $ ": player" @ default.ShownSlot,, 'CoopBanner');
}

// Guest, the host's "CoopTurnNow" for this machine: the banner of the turn in progress, as the other machines show it.
// None in an enemy turn; none in this player's own turn, which begins again here and shows YOUR TURN then.
static function ShowRunningTurn(int Slot)
{
	`log("turn banner of the turn in progress: player" @ Slot,, 'CoopBanner');
	if (Slot != class'CoopRole'.static.LocalSlot())
	{
		Show(Slot);
	}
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
	if (class'CoopTactical'.static.SharedTurns())
	{
		return "SHARED TURN";
	}
	if (Slot == class'CoopRole'.static.LocalSlot())
	{
		return "YOUR TURN";
	}
	return Caps(class'CoopRoster'.static.ShortName(Slot)) $ "'S TURN";
}

// The banner's player is this machine's, or it is a shared turn: the XCOM turn sound plays and the box shows in this
// player's color.
static function bool OwnTurn(int Slot)
{
	return Slot == class'CoopRole'.static.LocalSlot() || class'CoopTactical'.static.SharedTurns();
}

static function Show(int Slot)
{
	local WorldInfo World;
	local CoopHUDScreen HUD;

	World = class'WorldInfo'.static.GetWorldInfo();
	default.ShownSlot = Slot;
	default.ShownMap = World.GetMapName();
	`log("turn banner:" @ (Slot < 0 ? "(hidden: enemy turn)" : TurnText(Slot)) @ "(player" @ Slot $ ")",, 'CoopBanner');
	if (Slot >= 0 && OwnTurn(Slot))
	{
		World.PlayAkEvent(AkEvent(DynamicLoadObject(TURN_SOUND, class'AkEvent')));
		`log("turn banner sound:" @ TURN_SOUND,, 'CoopBanner');
	}
	class'CoopTurnCounter'.static.Apply();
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
	Panel.ShowText(TurnText(Slot), class'CoopUnitFlag'.static.OwnerColor(OwnTurn(Slot) ? class'CoopRole'.static.LocalSlot() : Slot));
	`log("turn banner shown",, 'CoopBanner');
}

function OnRemoteCommand(string Command, array<byte> RawParams)
{
	local int Slot, ToSlot;

	if (Command == "CoopTurnNow")
	{
		ToSlot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Slot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		if (class'CoopRole'.static.IsGuest() && ToSlot == class'CoopRole'.static.LocalSlot() && class'CoopSession'.static.InTactical())
		{
			ShowRunningTurn(Slot);
		}
		return;
	}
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
