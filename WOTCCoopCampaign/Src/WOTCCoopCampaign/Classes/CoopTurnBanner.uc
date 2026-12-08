//---------------------------------------------------------------------------------------
//  FILE:    CoopTurnBanner.uc
//  PURPOSE: In co-op missions every player sees whose turn it is: the game's own turn overlay bar
//           (CoopTurnBannerPanel shows it) says "YOUR TURN" on the machine whose player's soldiers now act, with the
//           game's XCOM turn sound, and "ANN'S TURN" (that player's short name, CoopRoster.ShortName) on the others.
//           The bar goes after a few seconds; the turn stays on the
//           game's second turn counter under the mission timer (CoopTurnCounter). The machine that begins an XCom
//           initiative announces it (CoopTacticalRuleset) with "CoopTurnOf"(slot); the host passes
//           a guest's announcement on to the other guests (guests connect only to the host). A guest that enters a
//           running mission came after its turn's "CoopTurnOf": the host answers its "CoopWatching" (CoopDropWait)
//           with the turn whose banner the host shows ("CoopTurnNow"(guest slot, turn slot)), and the guest shows it.
//           Enemy turns keep the game's own banners. A banner that comes before CoopHUDScreen loads on this map
//           shows once it loads.
//           Shared turns (CoopTactical.SharedTurns): every machine shows "SHARED TURN" with the sound when XCOM's turn
//           begins: at the XCom group's entry, with the shared turn (CoopSharedTurn.OnInitiativeBegun), not at the
//           XCom player's entry before it (SharedTurnBegins). A guest that still replays the aliens' turn (the game's
//           ALIEN ACTIVITY bar is up) shows the next turn only once that bar has gone (ShowDeferred). The host that
//           loads a mission saved in the middle of a turn shows that turn as it resumes (OnLocalInitiativeBegun,
//           bResumed).
//           A plain Object (delegates on the network manager must not point at Actors).
//---------------------------------------------------------------------------------------
class CoopTurnBanner extends Object config(CoopCampaign);

const DEFER_SECONDS = 20.0;    // the longest a shared-turn state waits for the game's alien-turn bar to go
const NO_PENDING = -9;

var config bool bInited;       // config only so the default may be written
var config int LastLocalSlot;  // the player whose turn this machine announced last (-1 = none since)
var config int PendingSlot;    // the banner that came before CoopHUDScreen loaded (NO_PENDING = none)
var config string PendingMap;  // the map it came on
var config int ShownSlot;      // the player whose turn banner this machine showed last (-1 = none: an enemy turn)
var config string ShownMap;    // the map it was shown on
var config int DeferredSlot;   // the turn that waits for the game's own turn bar of the enemies to go (NO_PENDING = none)
var config string DeferredMap; // the map it came on
var config float DeferredAt;   // when it came (WorldInfo.RealTimeSeconds)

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
	default.DeferredSlot = NO_PENDING;
	Banner = new class'CoopTurnBanner';
	`XCOMNETMANAGER.AddReceiveRemoteCommandDelegate(Banner.OnRemoteCommand);
}

// CoopTacticalRuleset: a mission began, or began again: the turn the last attempt showed is not this one's, and the
// first turn of this map is a new one. A mission transfer ends the last map in XCOM's turn, so the next map's first
// XCom entry is of the same player as the last announced one: without this its banner never showed (run
// 20261208-044904-test_shared_start_transfer).
static function ForgetShown()
{
	default.LastLocalSlot = -1;
	default.ShownSlot = -1;
	default.ShownMap = "";
	default.DeferredSlot = NO_PENDING;
}

// The player whose turn an initiative entry is (CoopTactical.ControllerOfInitiative) for an XCom group or player, -1 for
// an enemy entry.
static function int TurnSlotOf(XComGameState_BaseObject Entry)
{
	local XComGameState_AIGroup Group;
	local XComGameState_Player Player;

	Group = XComGameState_AIGroup(Entry);
	Player = XComGameState_Player(Entry);
	if (!((Group != none && Group.TeamName == eTeam_XCom) || (Player != none && Player.TeamFlag == eTeam_XCom)))
	{
		return -1;
	}
	return class'CoopTactical'.static.ControllerOfInitiative(Entry);
}

// CoopTacticalRuleset: this machine just began an initiative entry; bResumed: the host loaded a mission saved in the
// middle of this turn, which no other machine is told of (a guest that joins gets it with "CoopTurnNow"). A resumed
// enemy turn shows nothing: the game's own banners come with the next. With shared turns the XCom player's entry shows
// nothing either: the turn begins at the XCom group's entry, 8 s later in run 20261207-180704-test_shared_turn (the
// banner came at 42.88, the turn at 50.82).
static function OnLocalInitiativeBegun(XComGameState_BaseObject Entry, optional bool bResumed)
{
	local int Slot;

	if (!class'CoopRole'.static.CoopActive() || Entry == none)
	{
		return;
	}
	Slot = TurnSlotOf(Entry);
	if (Slot < 0)
	{
		// an enemy entry: the next XCom entry is a new turn. Once per enemy turn, take down the banner of the
		// player who just played, here and on the other machines ("CoopTurnOf"(-1)).
		if (!bResumed && default.LastLocalSlot != -2)
		{
			default.LastLocalSlot = -2;
			Init();
			Show(-1);
			Send(-1);
		}
		return;
	}
	if (class'CoopTactical'.static.SharedTurns() && !SharedTurnBegins(Entry))
	{
		`log("turn banner waits for the shared turn: initiative" @ Entry.ObjectID @ "is no XCom group with soldiers",, 'CoopBanner');
		return;
	}
	if (Slot == default.LastLocalSlot)
	{
		return;    // the XCom player entry and the host's own group follow each other: one banner
	}
	default.LastLocalSlot = Slot;
	Init();
	Show(Slot);
	if (!bResumed)
	{
		Send(Slot);
	}
}

// The entry that begins a shared turn: an XCom group with members (as CoopSharedTurn.OnInitiativeBegun).
static function bool SharedTurnBegins(XComGameState_BaseObject Entry)
{
	local XComGameState_AIGroup Group;

	Group = XComGameState_AIGroup(Entry);
	return Group != none && Group.TeamName == eTeam_XCom && Group.m_arrMembers.Length > 0;
}

// CoopTacticalRuleset: this machine handed the turn to another; its next begin is a new turn.
static function OnHandedOver()
{
	default.LastLocalSlot = -1;
}

// Host, CoopDropWait: a guest that entered a running mission watches it ("CoopWatching"). Send it the turn whose
// banner this machine shows: the host shows every player's turn, and the mission history it sent names a guest's
// group only once that guest has handed its turn over (BattleData.UnitActionInitiativeRef). Nothing before the first
// turn of this map begins: the guest gets that turn's banner with its begin ("CoopTurnOf"), and an empty one now ran as
// an enemy turn's ("(hidden: enemy turn)") while the first turn waited for the players (CoopTacticalRuleset.
// TurnPhase_CoopStartHold).
static function SendRunningTurn(int ToSlot)
{
	local array<byte> Params;

	if (default.ShownMap != class'WorldInfo'.static.GetWorldInfo().GetMapName())
	{
		`log("turn banner of the turn in progress not sent to player" @ ToSlot $ ": no turn has begun on this map",, 'CoopBanner');
		return;
	}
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

// The banner's player is this machine's, or it is a shared turn: the banner is the game's XCom turn bar, with its sound.
static function bool OwnTurn(int Slot)
{
	return Slot == class'CoopRole'.static.LocalSlot() || class'CoopTactical'.static.SharedTurns();
}

// The game's own turn bar of the enemies is up: a guest replays the aliens' turn while the host has begun the next
// one, and the game says ALIEN ACTIVITY until that replay ends.
static function bool EnemyBarUp()
{
	local XComPresentationLayer Pres;

	Pres = XComPresentationLayer(class'CoopAvengerFeed'.static.LocalPres());
	return Pres != none && Pres.m_kTurnOverlay != none && (Pres.m_kTurnOverlay.IsShowingAlienTurn()
		|| Pres.m_kTurnOverlay.IsShowingTheLostTurn() || Pres.m_kTurnOverlay.IsShowingChosenTurn()
		|| Pres.m_kTurnOverlay.IsShowingSpecialTurn());
}

// CoopHUDScreen's timer: the turn that waited for the enemies' bar to go shows once it has, or after DEFER_SECONDS.
static function ShowDeferred()
{
	local int Slot;

	if (default.DeferredSlot == NO_PENDING)
	{
		return;
	}
	if (default.DeferredMap != class'WorldInfo'.static.GetWorldInfo().GetMapName())
	{
		default.DeferredSlot = NO_PENDING;
		return;
	}
	if (EnemyBarUp() && class'WorldInfo'.static.GetWorldInfo().RealTimeSeconds - default.DeferredAt < DEFER_SECONDS)
	{
		return;
	}
	Slot = default.DeferredSlot;
	default.DeferredSlot = NO_PENDING;
	Show(Slot);
}

static function Show(int Slot)
{
	local WorldInfo World;
	local CoopHUDScreen HUD;

	World = class'WorldInfo'.static.GetWorldInfo();
	if (Slot >= 0 && class'CoopRole'.static.IsGuest() && EnemyBarUp())
	{
		// the game still shows the aliens' turn here: say nothing of the next one until its replay ends
		default.DeferredSlot = Slot;
		default.DeferredMap = World.GetMapName();
		default.DeferredAt = World.RealTimeSeconds;
		`log("turn banner waits for the game's turn bar of the enemies:" @ TurnText(Slot) @ "(player" @ Slot $ ")",, 'CoopBanner');
		return;
	}
	default.DeferredSlot = NO_PENDING;
	// the first turn of a map shows on every machine together (CoopTacticalRuleset.TurnPhase_CoopStartHold): the time by
	// the system clock, which the machines of one PC share, compares the machines
	if (Slot >= 0 && default.ShownMap != World.GetMapName())
	{
		`log("turn banner: the first turn of this map shows at" @ class'CoopFingerprintSteps'.static.NowMs()
			@ "ms past midnight (system clock)",, 'CoopBanner');
	}
	default.ShownSlot = Slot;
	default.ShownMap = World.GetMapName();
	`log("turn banner:" @ (Slot < 0 ? "(hidden: enemy turn)" : TurnText(Slot)) @ "(player" @ Slot $ ")",, 'CoopBanner');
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
	Panel.ShowText(class'CoopTurnCounter'.static.Clean(TurnText(Slot)), OwnTurn(Slot));
	if (Panel.BannerShown != "")
	{
		`log("turn banner shown",, 'CoopBanner');
	}
}

// The game's turn overlay bar for Text: its XCom turn bar for this player's turn (with the XCOM turn sound), its
// other-player bar for another's. False while the overlay's Flash side is not up.
static function bool OverlayIn(string Text, bool bOwn)
{
	local XComPresentationLayer Pres;
	local UITurnOverlay Overlay;

	Pres = XComPresentationLayer(class'CoopAvengerFeed'.static.LocalPres());
	Overlay = Pres != none ? Pres.m_kTurnOverlay : none;
	if (Overlay == none || !Overlay.bIsInited)
	{
		return false;
	}
	Overlay.SetDisplayText(Overlay.m_sAlienTurn, bOwn ? Text : Overlay.m_sXComTurn, bOwn ? Overlay.m_sOtherTurn : Text,
		Overlay.m_sTheLostTurn, Overlay.m_sReflexAction, Overlay.m_sSpecialTurn, Overlay.m_sChosenTurn);
	if (bOwn)
	{
		Overlay.ShowXComTurn();
		`log("turn banner sound:" @ Overlay.XComTurnSoundResourcePath,, 'CoopBanner');
	}
	else
	{
		Overlay.ShowOtherTurn();
	}
	return true;
}

// The bar of OverlayIn goes, and the game's texts come back.
static function OverlayOut(bool bOwn)
{
	local XComPresentationLayer Pres;
	local UITurnOverlay Overlay;

	Pres = XComPresentationLayer(class'CoopAvengerFeed'.static.LocalPres());
	Overlay = Pres != none ? Pres.m_kTurnOverlay : none;
	if (Overlay == none || !Overlay.bIsInited)
	{
		return;
	}
	if (bOwn)
	{
		Overlay.HideXComTurn();
	}
	else
	{
		Overlay.HideOtherTurn();
	}
	Overlay.SetDisplayText(Overlay.m_sAlienTurn, Overlay.m_sXComTurn, Overlay.m_sOtherTurn, Overlay.m_sTheLostTurn,
		Overlay.m_sReflexAction, Overlay.m_sSpecialTurn, Overlay.m_sChosenTurn);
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
	if (class'CoopRole'.static.IsGuest() && class'CoopTactical'.default.bEnterMissionWatching)
	{
		// the host sends the turn in progress once this guest watches ("CoopTurnNow"); a banner now plays its sound under
		// the loading screen and comes again then (run 20261207-224045-test_clips_shared_turn: 76.60 and 78.77)
		`log("turn banner of player" @ Slot @ "skipped: this machine still loads the mission",, 'CoopBanner');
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
