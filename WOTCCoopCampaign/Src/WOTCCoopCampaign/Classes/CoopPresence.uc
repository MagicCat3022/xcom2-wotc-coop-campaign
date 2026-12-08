//---------------------------------------------------------------------------------------
//  FILE:    CoopPresence.uc
//  PURPOSE: In a mission, what a player does, live on the other machines: in turns by player, the player whose turn it
//           is; in a shared turn (CoopSharedTurn), every player through the whole turn, whoever holds the token. The
//           game state only reaches the others when the turn or the token is handed over, so a watcher used to see
//           nothing at all during another player's turn (two PCs 2026-11-18), and in a shared turn only the moments
//           between a grant and its release, around each confirmed action (live game 2026-12-05).
//           A machine whose player plays (Plans) sends, 3 times a second while something changed and every 2 s anyway,
//           "CoopPresence"(slot, "unit,cx,cy,cz,doing,target,ux,uy,uz,tx,ty,tz,path"): the soldier selected, the
//           tile under the cursor (while the player's input is on, the 3D cursor follows the mouse), what the player does
//           (-1 off, 0 look around, 1 plan a move, 2 aim an ability), the unit aimed at, where the soldier and the
//           target stand now in the sender's history (the watcher's own model of them stays where the turn began until
//           the hand-over), and the planned move's path as "x:y:z;..." (at most MAX_PATH_POINTS corners, "-" for
//           none). It sends "off" once when its turn ends. In a shared turn, while the machine catches up with another
//           player's action (its input is off until then), it repeats its last presence, so its marks stay. It also
//           sends one entry for each ability its units use ("CoopFeed"(slot, "TemplateName|Unit|Target")), from the
//           game's 'AbilityActivated' event.
//           The host passes both on to the other guests. CoopPresenceView draws them on the other machines, each
//           player's own marks: rings and a path on the map (CoopPresenceRing, CoopPresencePath) and the abilities as
//           the game's mission notices.
//           A plain Object; the state lives in class defaults.
//---------------------------------------------------------------------------------------
class CoopPresence extends Object config(CoopCampaign);

const DO_OFF = -1;
const DO_LOOK = 0;
const DO_MOVE = 1;
const DO_AIM = 2;
const STALE_SECONDS = 4;
const RESEND_SECONDS = 2;
const MAX_PATH_POINTS = 12;   // a longer path goes without its ribbon: the cursor ring still shows
const MAX_NOTICES = 2;        // mission notices shown at once: the game stacks them upward from the bottom right
const FIELDS = 13;

var config bool bInited;
// sent (this machine)
var config string LastSent;
var config int LastSentAt;
var config bool bLive;       // the last thing this machine sent was a presence, not "off"
var config string PlanWhy;   // why this machine sends, keeps or stops its player's presence, as last logged (Tick)
// received: what each player does, by player slot (a shared turn has several at once)
struct PresenceMarks
{
	var bool bOn;           // a presence came and no "off" since
	var int Unit;
	var vector Cursor;
	var int Doing;
	var int Target;
	var vector UnitPos;     // the selected soldier's tile in the sender's history
	var vector TargetPos;   // the target's tile in the sender's history
	var string Path;        // the planned move's corners, "x:y:z;..." or "-"
	var int At;             // clock seconds of the last presence received
	var int Serial;         // counts the presences received: the view moves the marks when it changes
};
var config array<PresenceMarks> Received;
var config array<string> Feed;   // entries waiting to be shown as notices (CoopPresenceView takes them)
var config array<int> FeedSlots; // the player of each entry of Feed
var config int LeftSlot;         // the player whose connection closed last: its presence and feed are dropped; -1 = none

static function Init()
{
	local CoopPresence Listener;

	if (default.bInited)
	{
		return;
	}
	default.bInited = true;
	default.Received.Length = 0;
	default.LeftSlot = -1;
	Listener = new class'CoopPresence';
	`XCOMNETMANAGER.AddReceiveRemoteCommandDelegate(Listener.OnRemoteCommand);
}

static function bool MyTurn()
{
	local CoopTacticalRuleset Rules;

	Rules = CoopTacticalRuleset(`TACTICALRULES);
	return Rules != none && Rules.LocalPlaysXComTurn();
}

// A shared XCom turn runs (guests: as the host's last "CoopTokenState" said).
static function bool SharedTurnRuns()
{
	return class'CoopTactical'.static.SharedTurns() && class'CoopSharedTurn'.default.bTurnActive;
}

// This machine's player plays now, so its presence goes out: on its own turn; in a shared turn whenever the input is the
// player's: this machine holds the token, the host's turn phase runs (the token is free or the host's), or the look-only
// input is on while it watches another player's action (CoopSharedTurn.WatcherTick). The holder alone (MyTurn) left
// each player's marks on the other screens only between a grant and its release.
static function bool Plans()
{
	return PlanReason() != "";
}

// Why this machine's player plays now ("" = it does not): Plans.
static function string PlanReason()
{
	local CoopTacticalRuleset Rules;

	if (MyTurn())
	{
		return class'CoopTactical'.static.SharedTurns() ? "sent: it holds the token" : "sent: its turn";
	}
	Rules = CoopTacticalRuleset(`TACTICALRULES);
	if (Rules == none || !SharedTurnRuns())
	{
		return "";
	}
	if (class'CoopSharedTurn'.default.bLookOnly)
	{
		return "sent: its look-only input is on while another player's action plays";
	}
	if (class'CoopRole'.static.IsHost() && Rules.IsInState('TurnPhase_UnitActions'))
	{
		return "sent: the host's turn phase runs";
	}
	return "";
}

// A shared turn while this machine catches up with another player's action (its input is off): the last presence goes
// again every RESEND_SECONDS, so this player's marks stay on the other screens instead of going stale.
static function KeepLive()
{
	local int Now;

	Now = class'CoopMissionLoading'.static.ClockSeconds();
	if (!default.bLive || (Now - default.LastSentAt < RESEND_SECONDS && Now >= default.LastSentAt))
	{
		return;
	}
	default.LastSentAt = Now;
	Send(class'CoopRole'.static.LocalSlot(), default.LastSent);
}

// CoopPresenceView's timer in a mission, 3 times a second.
static function Tick()
{
	local XComTacticalController PC;
	local XComPresentationLayer Pres;
	local X2TargetingMethod Targeting;
	local XComPathingPawn PathPawn;
	local XComGameState_Unit UnitState, TargetState;
	local array<vector> Points;
	local int Unit, What, Target, Now, i;
	local vector Loc, UnitPos, TargetPos;
	local TTile Tile;
	local string Encoded, Path, Why;

	if (!class'CoopSession'.static.IsConnected() || !class'CoopSession'.static.InTactical())
	{
		return;
	}
	Init();
	Why = PlanReason();
	if (Why == "")
	{
		Why = SharedTurnRuns() ? "kept: its last marks repeat while it catches up" : "off: not this player's turn";
	}
	if (Why != default.PlanWhy)
	{
		default.PlanWhy = Why;
		`log("presence of this player:" @ Why,, 'CoopPresence');    // once per change: the decision, not each send
	}
	if (Left(Why, 5) != "sent:")
	{
		if (SharedTurnRuns())
		{
			KeepLive();
		}
		else
		{
			SendOff();
		}
		return;
	}
	PC = XComTacticalController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	if (PC == none)
	{
		return;
	}
	Unit = PC.GetActiveUnitStateRef().ObjectID;
	UnitState = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Unit));
	if (UnitState != none)
	{
		UnitPos = `XWORLD.GetPositionFromTileCoordinates(UnitState.TileLocation);
	}
	if (PC.GetCursor() != none)
	{
		Tile = `XWORLD.GetTileCoordinatesFromPosition(PC.GetCursor().Location);
		Loc = `XWORLD.GetPositionFromTileCoordinates(Tile);
	}
	What = DO_LOOK;
	Path = "-";
	Pres = XComPresentationLayer(PC.Pres);
	Targeting = (Pres != none && Pres.GetTacticalHUD() != none) ? Pres.GetTacticalHUD().GetTargetingMethod() : none;
	PathPawn = PC.m_kPathingPawn;
	if (Targeting != none)
	{
		What = DO_AIM;
		Target = Targeting.GetTargetedObjectID();
		TargetState = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Target));
		if (TargetState != none)
		{
			TargetPos = `XWORLD.GetPositionFromTileCoordinates(TargetState.TileLocation);
		}
	}
	else if (PathPawn != none && PathPawn.PathTiles.Length > 1 && PathPawn.VisualPath != none && PathPawn.VisualPath.IsValid())
	{
		What = DO_MOVE;
		for (i = 0; i < PathPawn.VisualPath.PathSize(); i++)
		{
			Points.AddItem(PathPawn.VisualPath.GetPoint(i));
		}
		Path = EncodePath(Points);
		// the game ends the path on the nearest tile it can reach when the cursor is on one it cannot (a wall, a drop):
		// the ring stands where the ribbon ends, as the game's own cursor puck does
		Tile = RingTile(Tile, PathPawn.PathTiles);
		Loc = `XWORLD.GetPositionFromTileCoordinates(Tile);
	}
	Encoded = Encode(Unit, Loc, What, Target, UnitPos, TargetPos, Path);
	Now = class'CoopMissionLoading'.static.ClockSeconds();
	if (Encoded == default.LastSent && Now - default.LastSentAt < RESEND_SECONDS && Now >= default.LastSentAt)
	{
		return;
	}
	if (Encoded != default.LastSent)
	{
		`log("presence sent:" @ DoingText(What) @ "unit" @ Unit @ "tile" @ Tile.X $ "," $ Tile.Y $ "," $ Tile.Z @ "target" @ Target
			@ "path" @ Points.Length @ "points",, 'CoopPresence');
	}
	default.LastSent = Encoded;
	default.LastSentAt = Now;
	default.bLive = true;
	Send(class'CoopRole'.static.LocalSlot(), Encoded);
}

// This machine's turn is over (in a shared turn: the XCom turn): the marks of this player go from the other screens
// now, not when they go stale.
static function SendOff()
{
	if (!default.bLive)
	{
		return;
	}
	default.bLive = false;
	default.LastSent = "";
	`log("presence off sent",, 'CoopPresence');
	Send(class'CoopRole'.static.LocalSlot(), Encode(0, vect(0, 0, 0), DO_OFF, 0, vect(0, 0, 0), vect(0, 0, 0), "-"));
}

// The tile the player's cursor ring stands on while they plan a move: where the game's path ends (the last of its tiles),
// which is the cursor's own tile only when the player can walk there. CursorTile when there is no path.
static function TTile RingTile(TTile CursorTile, array<TTile> PathTiles)
{
	return PathTiles.Length > 1 ? PathTiles[PathTiles.Length - 1] : CursorTile;
}

static function string Encode(int Unit, vector Cursor, int What, int Target, vector UnitPos, vector TargetPos, string Path)
{
	return Unit $ "," $ int(Cursor.X) $ "," $ int(Cursor.Y) $ "," $ int(Cursor.Z) $ "," $ What $ "," $ Target $ ","
		$ int(UnitPos.X) $ "," $ int(UnitPos.Y) $ "," $ int(UnitPos.Z) $ "," $ int(TargetPos.X) $ "," $ int(TargetPos.Y) $ ","
		$ int(TargetPos.Z) $ "," $ Path;
}

// The corners of a planned move as "x:y:z;x:y:z"; "-" for a path of fewer than two points or more than
// MAX_PATH_POINTS (a command has a size limit, and a long path is a cursor far away anyway).
static function string EncodePath(array<vector> Points)
{
	local string Out;
	local int i;

	if (Points.Length < 2 || Points.Length > MAX_PATH_POINTS)
	{
		return "-";
	}
	for (i = 0; i < Points.Length; i++)
	{
		Out $= (i > 0 ? ";" : "") $ int(Points[i].X) $ ":" $ int(Points[i].Y) $ ":" $ int(Points[i].Z);
	}
	return Out;
}

static function array<vector> ParsePath(string Encoded)
{
	local array<string> Items, Coords;
	local array<vector> Points;
	local vector P;
	local int i;

	ParseStringIntoArray(Encoded, Items, ";", true);
	for (i = 0; i < Items.Length; i++)
	{
		ParseStringIntoArray(Items[i], Coords, ":", false);
		if (Coords.Length >= 3)
		{
			P.X = float(Coords[0]);
			P.Y = float(Coords[1]);
			P.Z = float(Coords[2]);
			Points.AddItem(P);
		}
	}
	return Points;
}

static function Send(int FromSlot, string Encoded)
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(FromSlot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Encoded, Params);
	`XCOMNETMANAGER.SendRemoteCommand("CoopPresence", Params);
}

static function SendFeed(int FromSlot, string Text)
{
	local array<byte> Params;

	class'XComGameStateNetworkManager'.static.AddCommandParam_Int(FromSlot, Params);
	class'XComGameStateNetworkManager'.static.AddCommandParam_String(Text, Params);
	class'CoopLedger'.static.Send("CoopFeed", Params);
}

static function string DoingText(int What)
{
	switch (What)
	{
	case DO_OFF:  return "off";
	case DO_MOVE: return "planning a move";
	case DO_AIM:  return "aiming";
	}
	return "looking around";
}

// What PlayerSlot's player does, as its last presence said (no bOn: none, or it ended).
static function PresenceMarks Of(int PlayerSlot)
{
	local PresenceMarks Nothing;

	if (PlayerSlot < 0 || PlayerSlot >= default.Received.Length)
	{
		return Nothing;
	}
	return default.Received[PlayerSlot];
}

// The marks of PlayerSlot's player show now: a presence came, it did not end or go stale, and, in turns by player, this
// is not this machine's own turn (in a shared turn every player sees the others all the time).
static function bool Current(int PlayerSlot)
{
	local PresenceMarks Marks;
	local int Age;

	Marks = Of(PlayerSlot);
	if (!Marks.bOn)
	{
		return false;
	}
	Age = class'CoopMissionLoading'.static.ClockSeconds() - Marks.At;
	if (Age < 0 || Age > STALE_SECONDS)
	{
		return false;
	}
	return class'CoopTactical'.static.SharedTurns() || !MyTurn();
}

static function string UnitName(int ObjectID)
{
	local XComGameState_Unit Unit;

	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(ObjectID));
	if (Unit == none)
	{
		return "";
	}
	return Unit.IsSoldier() ? Unit.GetName(eNameType_RankFull) : Unit.GetName(eNameType_Full);
}

// The name a notice shows for a unit: a soldier's last name, another unit's full name ("ADVENT Trooper").
static function string ShortUnitName(XComGameState_Unit Unit)
{
	if (Unit == none)
	{
		return "";
	}
	return Unit.IsSoldier() ? Unit.GetLastName() : Unit.GetName(eNameType_Full);
}

// The machine that plays the turn: one of its units used an ability (event 'AbilityActivated', registered by
// CoopPresenceView on a mission map: the view lives as long as the map).
static function AbilityUsed(Object EventData, Object EventSource, XComGameState GameState)
{
	local XComGameState_Ability Ability;
	local XComGameState_Unit Unit, TargetUnit;
	local XComGameStateContext_Ability Context;
	local X2AbilityTemplate Template;
	local string Text, Target;

	if (!class'CoopSession'.static.IsConnected() || !MyTurn())
	{
		return;
	}
	Ability = XComGameState_Ability(EventData);
	Unit = XComGameState_Unit(EventSource);
	Context = XComGameStateContext_Ability(GameState.GetContext());
	if (Ability == none || Unit == none || Unit.GetTeam() != eTeam_XCom)
	{
		return;
	}
	Template = Ability.GetMyTemplate();
	// only what the player clicks (a reaction shot or a passive is no action of theirs); moves stay out: a turn has many,
	// and the ring and the path show each move the player plans (Q76)
	if (Template == none || Template.LocFriendlyName == "" || Template.DataName == 'StandardMove' || !Ability.IsAbilityInputTriggered())
	{
		return;
	}
	if (!CountsAsUse(Context))
	{
		`log("feed skips the interrupt step of" @ Template.DataName $ ": the ability's resume or full state sends it",, 'CoopPresence');
		return;
	}
	if (Context != none && Context.InputContext.PrimaryTarget.ObjectID > 0 && Context.InputContext.PrimaryTarget.ObjectID != Unit.ObjectID)
	{
		TargetUnit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Context.InputContext.PrimaryTarget.ObjectID));
		Target = UnitName(Context.InputContext.PrimaryTarget.ObjectID);
	}
	Text = Unit.GetName(eNameType_RankFull) @ "-" @ Template.LocFriendlyName $ (Target != "" ? " on " $ Target : "");
	`log("feed sent:" @ Text,, 'CoopPresence');
	SendFeed(class'CoopRole'.static.LocalSlot(), Template.DataName $ "|" $ ShortUnitName(Unit) $ "|" $ ShortUnitName(TargetUnit));
}

// The state of an ability that counts as the player's use of it. An ability that reactions can interrupt fires
// 'AbilityActivated' twice: at its interrupt step, before any reaction (XComGameStateContext_Ability.
// ContextBuildInterruptedGameState, status Interrupt), and at its resume or full state (AbilityPostActivationUpdates).
// The game's own listeners skip the interrupt step (XComGameState_Ability.uc:1658); the feed sent each shot twice
// (run 20261207-180704-test_shared_turn: two "feed sent:" at 76.44, two notices on the other machine).
static function bool CountsAsUse(XComGameStateContext_Ability Context)
{
	return Context == none || Context.InterruptionStatus != eInterruptionStatus_Interrupt;
}

// The next entry of the feed to show, and its player; false when none waits.
static function bool TakeFeed(out string Entry, out int FromSlot)
{
	if (default.Feed.Length == 0)
	{
		return false;
	}
	Entry = default.Feed[0];
	FromSlot = default.FeedSlots.Length > 0 ? default.FeedSlots[0] : -1;
	default.Feed.Remove(0, 1);
	if (default.FeedSlots.Length > 0)
	{
		default.FeedSlots.Remove(0, 1);
	}
	return true;
}

// The pieces of a feed entry "TemplateName|Unit|Target": the unit's name and the target's (""); the template's name is
// the return value.
static function string SplitEntry(string Entry, out string UnitText, out string TargetText)
{
	local array<string> Parts;

	ParseStringIntoArray(Entry, Parts, "|", false);
	UnitText = Parts.Length > 1 ? Parts[1] : "";
	TargetText = Parts.Length > 2 ? Parts[2] : "";
	return Parts.Length > 0 ? Parts[0] : "";
}

// The game's state colour of a notice's title bar for a player: the one nearest the player's colour (CoopUnitFlag).
static function EUIState NoticeState(int PlayerSlot)
{
	switch (PlayerSlot)
	{
	case 0: return eUIState_Warning;
	case 1: return eUIState_Good;
	case 2: return eUIState_Psyonic;
	}
	return eUIState_Warning2;
}

// The notice of a feed entry: its title (the ability's name; the name the sender gave when this machine has no such
// template), subtitle (NoticeSubtitle) and icon.
static function NoticeText(string Entry, int FromSlot, out string Title, out string Subtitle, out string Icon)
{
	local X2AbilityTemplate Template;
	local string TemplateName, UnitText, TargetText;

	TemplateName = SplitEntry(Entry, UnitText, TargetText);
	Template = class'X2AbilityTemplateManager'.static.GetAbilityTemplateManager().FindAbilityTemplate(name(TemplateName));
	Title = NoticeTitle(Template, TemplateName);
	Icon = Template != none ? Template.IconImage : "";
	Subtitle = NoticeSubtitle(FromSlot, UnitText, TargetText);
}

static function string NoticeTitle(X2AbilityTemplate Template, string SentName)
{
	return (Template != none && Template.LocFriendlyName != "") ? Template.LocFriendlyName : SentName;
}

// "Ann . Ilyushin", with the target "Ann . Ilyushin . ADVENT Trooper".
static function string NoticeSubtitle(int FromSlot, string UnitText, string TargetText)
{
	local string Dot;

	Dot = " " $ Chr(183) $ " ";
	return class'CoopRoster'.static.ShortName(FromSlot) $ (UnitText != "" ? Dot $ UnitText : "") $ (TargetText != "" ? Dot $ TargetText : "");
}

// The game's notices can show a mission notice now: the presentation layer runs, the notices are up and active, no
// loading overlay is up and fewer than MAX_NOTICES show (the list grows upward from the bottom right, and four reached
// the middle of the right edge).
static function bool NoticesReady()
{
	local XComPresentationLayerBase Pres;

	Pres = class'CoopAvengerFeed'.static.LocalPres();
	return Pres != none && Pres.IsPresentationLayerReady() && Pres.m_kEventNotices != none && Pres.m_kEventNotices.bIsInited
		&& Pres.m_kEventNotices.IsInState('Active') && !class'CoopMissionLoading'.default.bActive
		&& Pres.m_kEventNotices.Notices.Length < MAX_NOTICES;
}

// The connection of PlayerSlot's player closed (CoopRole on the host, CoopLink and CoopDropWait on a guest): what
// it did last is no longer going on. Its presence and its feed entries go at once, not when they go stale.
static function PlayerLeft(int PlayerSlot)
{
	local PresenceMarks Nothing;
	local int i;

	Init();
	default.LeftSlot = PlayerSlot;
	if (PlayerSlot >= 0 && PlayerSlot < default.Received.Length)
	{
		default.Received[PlayerSlot] = Nothing;
	}
	for (i = default.Feed.Length - 1; i >= 0; i--)
	{
		if (i < default.FeedSlots.Length && default.FeedSlots[i] == PlayerSlot)
		{
			default.Feed.Remove(i, 1);
			default.FeedSlots.Remove(i, 1);
		}
	}
	`log("presence and feed of player" @ PlayerSlot @ "dropped: its connection closed",, 'CoopPresence');
}

// A new campaign (CoopLink.ForgetCampaign): no presence or ability of the game played before is shown in it.
static function Forget()
{
	default.Received.Length = 0;
	default.Feed.Length = 0;
	default.FeedSlots.Length = 0;
	default.LastSent = "";
	default.bLive = false;
	default.PlanWhy = "";
}

function OnRemoteCommand(string Command, array<byte> RawParams)
{
	local array<string> Parts;
	local int FromSlot;
	local string Encoded;

	if (Command == "CoopPresence")
	{
		FromSlot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Encoded = class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams);
		if (FromSlot == class'CoopRole'.static.LocalSlot())
		{
			return;
		}
		ParseStringIntoArray(Encoded, Parts, ",", false);
		if (Parts.Length >= FIELDS)
		{
			Receive(FromSlot, Parts);
		}
		if (!class'CoopRole'.static.IsGuest() && class'CoopRole'.default.ConnectedSlots.Length > 1)
		{
			Send(FromSlot, Encoded);
		}
		return;
	}
	if (Command == "CoopFeed")
	{
		FromSlot = class'XComGameStateNetworkManager'.static.GetCommandParam_Int(RawParams);
		Encoded = class'XComGameStateNetworkManager'.static.GetCommandParam_String(RawParams);
		if (FromSlot == class'CoopRole'.static.LocalSlot())
		{
			return;
		}
		if (!class'CoopRole'.static.IsGuest() && !class'CoopLedger'.static.Fresh(FromSlot, "CoopFeed"))
		{
			return;
		}
		`log("feed from player" @ FromSlot $ ":" @ Encoded,, 'CoopPresence');
		if (default.LeftSlot == FromSlot)
		{
			default.LeftSlot = -1;
		}
		default.Feed.AddItem(Encoded);
		default.FeedSlots.AddItem(FromSlot);
		if (!class'CoopRole'.static.IsGuest() && class'CoopRole'.default.ConnectedSlots.Length > 1)
		{
			SendFeed(FromSlot, Encoded);
		}
	}
}

// A presence of FromSlot (the fields of Encode): "off" ends it at once, the rest is the state its marks show.
static function Receive(int FromSlot, array<string> Parts)
{
	local PresenceMarks Marks;

	if (FromSlot < 0 || FromSlot >= class'XComGameState_CoopCampaign'.const.MAX_PLAYERS)
	{
		return;
	}
	if (default.Received.Length <= FromSlot)
	{
		default.Received.Length = FromSlot + 1;
	}
	Marks = default.Received[FromSlot];
	if (int(Parts[4]) == DO_OFF)
	{
		if (Marks.bOn)
		{
			`log("presence of player" @ FromSlot $ ": off",, 'CoopPresence');
			Marks.bOn = false;
			default.Received[FromSlot] = Marks;
		}
		return;
	}
	if (!Marks.bOn || int(Parts[4]) != Marks.Doing || int(Parts[0]) != Marks.Unit || int(Parts[5]) != Marks.Target)
	{
		`log("presence of player" @ FromSlot $ ":" @ DoingText(int(Parts[4])) @ "unit" @ Parts[0] @ "target" @ Parts[5],, 'CoopPresence');
	}
	if (default.LeftSlot == FromSlot)
	{
		default.LeftSlot = -1;
	}
	Marks.bOn = true;
	Marks.Unit = int(Parts[0]);
	Marks.Cursor.X = float(Parts[1]);
	Marks.Cursor.Y = float(Parts[2]);
	Marks.Cursor.Z = float(Parts[3]);
	Marks.Doing = int(Parts[4]);
	Marks.Target = int(Parts[5]);
	Marks.UnitPos.X = float(Parts[6]);
	Marks.UnitPos.Y = float(Parts[7]);
	Marks.UnitPos.Z = float(Parts[8]);
	Marks.TargetPos.X = float(Parts[9]);
	Marks.TargetPos.Y = float(Parts[10]);
	Marks.TargetPos.Z = float(Parts[11]);
	Marks.Path = Parts.Length > 12 ? Parts[12] : "-";
	Marks.At = class'CoopMissionLoading'.static.ClockSeconds();
	Marks.Serial++;
	default.Received[FromSlot] = Marks;
}
