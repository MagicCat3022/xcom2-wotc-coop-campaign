//---------------------------------------------------------------------------------------
//  FILE:    CoopPresenceView.uc
//  PURPOSE: What the player whose turn it is does, on the machines that watch it (CoopPresence carries the data), as
//           it would look on their own screen: no text box. On the map, in their colour:
//             - a ring on the tile under their cursor (hex brackets), with their name over it; it glides between
//               updates. A ring that sits on a unit whose flag shows the same player's tag carries no name (the flag
//               says it); open ground and other units keep it;
//             - a full ring under the soldier they selected, on the soldier's real tile;
//             - while they aim at a unit, a pulsing ring under it (the cursor ring hides: it would be the same tile);
//             - while they plan a move, a ribbon along the path the game computed on their machine.
//           Their abilities show on the game's own notices at the bottom right (UIEventNotices, at most
//           CoopPresence.MAX_NOTICES at a time, the rest waits); a move gets none (Q76).
//           A UIPanel on CoopHUDScreen, in a mission only; its timer (0.1 s) also sends this player's presence
//           (CoopPresence.Tick) and takes the notices off the queue. The name label moves every frame
//           (UIUpdate callback of the presentation layer): a label placed by a timer trails its ring by 40 px.
//           The label is a dark box with the name over it, both made at the start: a box made after a text draws over it.
//---------------------------------------------------------------------------------------
class CoopPresenceView extends UIPanel;

const LABEL_LIFT = 58;       // UI px from the ring's centre up to the label's top edge
const LABEL_HEIGHT = 30;
const LABEL_CHAR_PX = 14;    // UI px per capital of the label's font (size 18, bold), rounded up
const LABEL_PAD = 22;

var CoopPresenceRing CursorRing, UnitRing, TargetRing;
var CoopPresencePath PathLine;
var UIBGBox NameBack;
var UIText NameText;
var CoopPresenceRing LabelRing;   // the ring the label follows; none = no label
var string LabelShown;            // the label's HTML on screen now
var bool bLabelUp;
var int LabelSlot;
var int SeenSerial;               // CoopPresence.Serial of the presence the marks show
var string MarksState;            // what the marks show: look, move, aim or off (the test harness waits for it)
var string MarksLogged;
var string WaitLogged;
var int PresenceTicks;

simulated function CoopPresenceView InitView()
{
	InitPanel('CoopPresenceView');
	NameBack = Spawn(class'UIBGBox', self);
	NameBack.InitBG('CoopPresenceNameBack', 0, 0, 60, LABEL_HEIGHT, eUIState_Normal);
	NameText = Spawn(class'UIText', self);
	NameText.InitText('CoopPresenceName', "");
	NameBack.Hide();
	NameText.Hide();
	SeenSerial = -1;
	MarksState = "off";
	ListenForAbilities();
	Movie.Pres.SubscribeToUIUpdate(UpdateLabel);
	SetTimer(0.1f, true, nameof(PresenceTick));
	return self;
}

// The game's 'AbilityActivated' event on this map (the screen lives as long as the map), for CoopPresence's feed.
simulated function ListenForAbilities()
{
	local Object ThisObj;

	ThisObj = self;
	`XEVENTMGR.RegisterForEvent(ThisObj, 'AbilityActivated', OnAbilityActivated, ELD_OnStateSubmitted);
	`log("co-op HUD: listening for abilities to report",, 'CoopHUD');
}

function EventListenerReturn OnAbilityActivated(Object EventData, Object EventSource, XComGameState GameState, Name EventID, Object CallbackData)
{
	class'CoopPresence'.static.AbilityUsed(EventData, EventSource, GameState);
	return ELR_NoInterrupt;
}

// Ten times a second in a mission: send our presence (3 times a second), show the notices that wait, and move the marks.
simulated function PresenceTick()
{
	local int Slot;

	PresenceTicks++;
	if (PresenceTicks % 3 == 0)
	{
		class'CoopPresence'.static.Tick();
	}
	ShowNotices();
	if (!class'CoopPresence'.static.Current(Slot))
	{
		HideMarks();
		return;
	}
	if (class'CoopPresence'.default.Serial != SeenSerial)
	{
		SeenSerial = class'CoopPresence'.default.Serial;
		MoveMarks(Slot);
	}
}

// The next entries of the feed on the game's notices, while it has room for them.
simulated function ShowNotices()
{
	local XComPresentationLayerBase Pres;
	local string Entry, Title, Subtitle, Icon;
	local int FromSlot;

	Pres = class'CoopAvengerFeed'.static.LocalPres();
	while (Pres != none && class'CoopPresence'.default.Feed.Length > 0)
	{
		if (!class'CoopPresence'.static.NoticesReady())
		{
			if (WaitLogged != class'CoopPresence'.default.Feed[0])
			{
				WaitLogged = class'CoopPresence'.default.Feed[0];
				`log("notice waits:" @ WaitLogged,, 'CoopPresence');
			}
			return;
		}
		class'CoopPresence'.static.TakeFeed(Entry, FromSlot);
		class'CoopPresence'.static.NoticeText(Entry, FromSlot, Title, Subtitle, Icon);
		Pres.m_kEventNotices.NotifyBanner(Title, Icon, Subtitle, "", class'CoopPresence'.static.NoticeState(FromSlot));
		`log("notice shown:" @ Title @ "/" @ Subtitle,, 'CoopPresence');
	}
}

// The marks of the presence on screen (CoopPresence's fields), for the player in Slot.
simulated function MoveMarks(int Slot)
{
	local int Aimed, Target;
	local bool bAimUnit, bMove, bUnit, bCursor;
	local array<vector> Points;
	local vector UnitSpot, CursorSpot, TargetSpot;
	local string Marks;

	Points = class'CoopPresence'.static.ParsePath(class'CoopPresence'.default.PresPath);
	Aimed = class'CoopPresence'.default.Doing;
	Target = class'CoopPresence'.default.TargetID;
	bAimUnit = Aimed == class'CoopPresence'.const.DO_AIM && Target > 0 && !IsZero(class'CoopPresence'.default.PresTargetPos);
	bMove = Aimed == class'CoopPresence'.const.DO_MOVE && Points.Length >= 2;
	bUnit = class'CoopPresence'.default.PresUnit > 0 && !IsZero(class'CoopPresence'.default.PresUnitPos);
	UnitSpot = class'CoopPresenceRing'.static.FloorSpot(class'CoopPresence'.default.PresUnitPos);
	CursorSpot = class'CoopPresenceRing'.static.FloorSpot(class'CoopPresence'.default.PresCursor);
	TargetSpot = class'CoopPresenceRing'.static.FloorSpot(class'CoopPresence'.default.PresTargetPos);
	// the cursor ring marks where the player looks: not while they aim at a unit, not on the soldier's own tile
	bCursor = !bAimUnit && !IsZero(class'CoopPresence'.default.PresCursor)
		&& (!bUnit || VSize2D(CursorSpot - UnitSpot) > 48.0 || Abs(CursorSpot.Z - UnitSpot.Z) > 48.0);

	if (CursorRing == none)
	{
		CursorRing = class'CoopPresenceRing'.static.Make(class'CoopPresenceRing'.const.KIND_CURSOR);
		UnitRing = class'CoopPresenceRing'.static.Make(class'CoopPresenceRing'.const.KIND_UNIT);
		TargetRing = class'CoopPresenceRing'.static.Make(class'CoopPresenceRing'.const.KIND_TARGET);
		PathLine = Spawn(class'CoopPresencePath');
	}
	if (bCursor)
	{
		CursorRing.Place(CursorSpot, Slot, 1.0);
		CursorRing.bOwnTag = FlagShowsAt(CursorSpot, Slot);
	}
	else
	{
		CursorRing.Remove();
	}
	if (bUnit)
	{
		UnitRing.Place(UnitSpot, Slot, 1.0);
		UnitRing.bOwnTag = FlagShows(XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(class'CoopPresence'.default.PresUnit)), Slot);
	}
	else
	{
		UnitRing.Remove();
	}
	if (bAimUnit)
	{
		TargetRing.Place(TargetSpot, Slot, 1.0);
		TargetRing.bOwnTag = FlagShowsAt(TargetSpot, Slot);
	}
	else
	{
		TargetRing.Remove();
	}
	if (bMove)
	{
		PathLine.Show(Points, Slot);
	}
	else
	{
		PathLine.Remove();
	}
	MarksState = bAimUnit ? "aim" : (bMove ? "move" : "look");
	LabelRing = bAimUnit ? TargetRing : (bCursor ? CursorRing : (bUnit ? UnitRing : none));
	LabelSlot = Slot;
	Marks = class'CoopRoster'.static.ShortName(Slot) @ MarksState @ "unit" @ class'CoopPresence'.default.PresUnit
		@ "cursor" @ bCursor @ "target" @ (bAimUnit ? Target : 0) @ "path" @ (bMove ? Points.Length : 0);
	if (Marks != MarksLogged)
	{
		MarksLogged = Marks;
		`log("marks:" @ Marks,, 'CoopPresence');
	}
}

simulated function HideMarks()
{
	SeenSerial = -1;
	MarksState = "off";
	LabelRing = none;
	if (CursorRing != none)
	{
		CursorRing.Remove();
		UnitRing.Remove();
		TargetRing.Remove();
		PathLine.Remove();
	}
	if (MarksLogged != "")
	{
		MarksLogged = "";
		`log("marks: off",, 'CoopPresence');
	}
}

// A unit's flag shows Slot's tag: an XCom unit of that player in a co-op campaign (CoopUnitFlag.OwnerToShow).
static function bool FlagShows(XComGameState_Unit Unit, int Slot)
{
	return Unit != none && !Unit.IsDead() && class'CoopUnitFlag'.static.OwnerToShow(class'CoopRole'.static.CoopActive(), Unit.GetTeam(),
		class'CoopOwnership'.static.OwnerOf(Unit)) == Slot;
}

// A unit of Slot's stands on the floor spot Spot, in this machine's history.
static function bool FlagShowsAt(vector Spot, int Slot)
{
	local XComGameState_Unit Unit;
	local vector UnitSpot;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (FlagShows(Unit, Slot))
		{
			UnitSpot = `XWORLD.GetPositionFromTileCoordinates(Unit.TileLocation);
			if (VSize2D(UnitSpot - Spot) < 48.0 && Abs(UnitSpot.Z - Spot.Z) < 96.0)
			{
				return true;
			}
		}
	}
	return false;
}

// The ring the name stands over: the preferred one (LabelRing) when it is on the screen, else another that is: the
// watcher's camera need not show where the player looks. A ring on a unit that carries the player's tag has no name.
simulated function bool NamedRing(out vector2D Screen2D)
{
	local array<CoopPresenceRing> Rings;
	local int i;

	Rings.AddItem(LabelRing);
	Rings.AddItem(UnitRing);
	Rings.AddItem(CursorRing);
	Rings.AddItem(TargetRing);
	for (i = 0; i < Rings.Length; i++)
	{
		if (Rings[i] != none && Rings[i].bShown && !Rings[i].bOwnTag && class'UIUtilities'.static.IsOnScreen(Rings[i].Location, Screen2D, 0, 0))
		{
			return true;
		}
	}
	return false;
}

// Every frame (the presentation layer's UI update): the name over the ring it follows, where the ring is now.
simulated function UpdateLabel()
{
	local vector2D Screen2D, UIPos;
	local string Label, Html;
	local int Width;

	if (LabelRing == none || Movie.Pres.ScreenStack.bCinematicMode || !NamedRing(Screen2D))
	{
		if (bLabelUp)
		{
			bLabelUp = false;
			NameBack.Hide();
			NameText.Hide();
		}
		return;
	}
	Label = Caps(class'CoopRoster'.static.ShortName(LabelSlot));
	Html = "<p align='CENTER'><font size='18' color='#" $ class'CoopUnitFlag'.static.OwnerColor(LabelSlot) $ "'><b>"
		$ class'CoopChat'.static.Escape(Label) $ "</b></font></p>";
	Width = Len(Label) * LABEL_CHAR_PX + LABEL_PAD;
	UIPos = Movie.ConvertNormalizedScreenCoordsToUICoords(Screen2D.X, Screen2D.Y, false);
	NameBack.SetSize(Width, LABEL_HEIGHT);
	NameBack.SetPosition(UIPos.X - Width / 2, UIPos.Y - LABEL_LIFT);
	NameText.SetWidth(Width);
	NameText.SetPosition(UIPos.X - Width / 2, UIPos.Y - LABEL_LIFT + 1);
	if (Html != LabelShown && NameText.bIsInited)
	{
		LabelShown = Html;
		NameText.SetHTMLText(Html);
	}
	if (!bLabelUp)
	{
		bLabelUp = true;
		NameBack.Show();
		NameText.Show();
	}
}

// For the test harness (@waitpresence): what the marks show, "look", "move", "aim" or "off".
static function string MarksNow(Actor AnyActor)
{
	local CoopPresenceView View;

	foreach AnyActor.AllActors(class'CoopPresenceView', View)
	{
		return View.MarksState;
	}
	return "off";
}

// A ring or the ribbon the renderer drew in the last 0.3 s ("shot: drawn CoopPresenceRing on the map: Ann cursor",
// "... CoopPresencePath on the map: Ann 3 points"): in the camera's view and shown, not hidden by the world.
static function LogDrawn()
{
	local CoopPresenceRing Ring;
	local CoopPresencePath Path;

	foreach class'WorldInfo'.static.GetWorldInfo().DynamicActors(class'CoopPresenceRing', Ring)
	{
		if (Ring.Drawn())
		{
			`log("shot: drawn CoopPresenceRing on the map:" @ class'CoopRoster'.static.ShortName(Ring.TintSlot) @ (Ring.Kind == class'CoopPresenceRing'.const.KIND_CURSOR ? "cursor"
				: (Ring.Kind == class'CoopPresenceRing'.const.KIND_UNIT ? "unit" : "target")),, 'CoopContent');
		}
	}
	foreach class'WorldInfo'.static.GetWorldInfo().DynamicActors(class'CoopPresencePath', Path)
	{
		if (Path.Drawn())
		{
			`log("shot: drawn CoopPresencePath on the map:" @ class'CoopRoster'.static.ShortName(Path.TintSlot) @ Path.Points @ "points",, 'CoopContent');
		}
	}
}
