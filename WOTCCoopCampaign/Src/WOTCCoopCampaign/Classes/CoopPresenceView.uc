//---------------------------------------------------------------------------------------
//  FILE:    CoopPresenceView.uc
//  PURPOSE: What the other players do (CoopPresence carries the data), on this machine, as it would look on their own
//           screen: no text box. In turns by player, the player whose turn it is; in a shared turn, every other player at
//           once, each with its own marks. On the map, in the player's colour:
//             - a ring on the tile under their cursor (hex brackets), with their name over it; it glides between
//               updates. A ring that sits on a unit whose flag shows the same player's tag carries no name (the flag
//               says it); open ground and other units keep it;
//             - a full ring under the soldier they selected, on the soldier's real tile;
//             - while they aim at a unit, a pulsing ring under it (the cursor ring hides: it would be the same tile);
//             - while they plan a move, a ribbon along the path the game computed on their machine.
//           Their abilities show on the game's own notices at the bottom right (UIEventNotices, at most
//           CoopPresence.MAX_NOTICES at a time, the rest waits); a move gets none (Q76).
//           A UIPanel on CoopHUDScreen, in a mission only; its timer (0.1 s) also sends this player's presence
//           (CoopPresence.Tick) and takes the notices off the queue. The name labels move every frame
//           (UIUpdate callback of the presentation layer): a label placed by a timer trails its ring by 40 px.
//           A label is a dark box with the name over it, in a panel of its player's, both made at the start: a box made
//           after a text draws over it. A later player's label draws over an earlier one's where they meet.
//---------------------------------------------------------------------------------------
class CoopPresenceView extends UIPanel;

const LABEL_LIFT = 58;       // UI px from the ring's centre up to the label's top edge
const LABEL_HEIGHT = 30;
const LABEL_CHAR_PX = 14;    // UI px per capital of the label's font (size 18, bold), rounded up
const LABEL_PAD = 22;

// the marks of one player
struct MarkSet
{
	var CoopPresenceRing CursorRing;
	var CoopPresenceRing UnitRing;
	var CoopPresenceRing TargetRing;
	var CoopPresencePath PathLine;
	var UIPanel Label;              // holds the name's box and text
	var UIBGBox NameBack;
	var UIText NameText;
	var CoopPresenceRing LabelRing; // the ring the label follows; none = no label
	var string LabelShown;          // the label's HTML on screen now
	var bool bLabelUp;
	var int SeenSerial;             // the serial of the presence the marks show (CoopPresence.PresenceMarks)
	var string State;               // what the marks show: look, move, aim or off (the test harness waits for it)
	var string Logged;
};
var array<MarkSet> Sets;          // by player slot
var string WaitLogged;
var int PresenceTicks;

simulated function CoopPresenceView InitView()
{
	local int Slot;

	InitPanel('CoopPresenceView');
	Sets.Length = class'XComGameState_CoopCampaign'.const.MAX_PLAYERS;
	for (Slot = 0; Slot < Sets.Length; Slot++)
	{
		Sets[Slot].Label = Spawn(class'UIPanel', self);
		Sets[Slot].Label.InitPanel(name("PresenceLabel" $ Slot));
		Sets[Slot].NameBack = Spawn(class'UIBGBox', Sets[Slot].Label);
		Sets[Slot].NameBack.InitBG('CoopPresenceNameBack', 0, 0, 60, LABEL_HEIGHT, eUIState_Normal);
		Sets[Slot].NameText = Spawn(class'UIText', Sets[Slot].Label);
		Sets[Slot].NameText.InitText('CoopPresenceName', "");
		Sets[Slot].NameBack.Hide();
		Sets[Slot].NameText.Hide();
		Sets[Slot].SeenSerial = -1;
		Sets[Slot].State = "off";
	}
	ListenForAbilities();
	Movie.Pres.SubscribeToUIUpdate(UpdateLabels);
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

// Ten times a second in a mission: send our presence (3 times a second), show the notices that wait, and move each
// player's marks.
simulated function PresenceTick()
{
	local CoopPresence.PresenceMarks Marks;
	local int Slot;

	PresenceTicks++;
	if (PresenceTicks % 3 == 0)
	{
		class'CoopPresence'.static.Tick();
	}
	ShowNotices();
	for (Slot = 0; Slot < Sets.Length; Slot++)
	{
		if (!class'CoopPresence'.static.Current(Slot))
		{
			HideMarks(Slot);
			continue;
		}
		Marks = class'CoopPresence'.static.Of(Slot);
		if (Marks.Serial != Sets[Slot].SeenSerial)
		{
			Sets[Slot].SeenSerial = Marks.Serial;
			MoveMarks(Slot, Marks);
		}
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

// The marks of Slot's player on screen, as its presence (Marks) says.
simulated function MoveMarks(int Slot, CoopPresence.PresenceMarks Marks)
{
	local bool bAimUnit, bMove, bUnit, bCursor;
	local array<vector> Points;
	local vector UnitSpot, CursorSpot, TargetSpot;
	local string Line;

	Points = class'CoopPresence'.static.ParsePath(Marks.Path);
	bAimUnit = Marks.Doing == class'CoopPresence'.const.DO_AIM && Marks.Target > 0 && !IsZero(Marks.TargetPos);
	bMove = Marks.Doing == class'CoopPresence'.const.DO_MOVE && Points.Length >= 2;
	bUnit = Marks.Unit > 0 && !IsZero(Marks.UnitPos);
	UnitSpot = class'CoopPresenceRing'.static.FloorSpot(Marks.UnitPos);
	CursorSpot = class'CoopPresenceRing'.static.FloorSpot(Marks.Cursor);
	TargetSpot = class'CoopPresenceRing'.static.FloorSpot(Marks.TargetPos);
	// the cursor ring marks where the player looks: not while they aim at a unit, not on the soldier's own tile
	bCursor = !bAimUnit && !IsZero(Marks.Cursor)
		&& (!bUnit || VSize2D(CursorSpot - UnitSpot) > 48.0 || Abs(CursorSpot.Z - UnitSpot.Z) > 48.0);

	if (Sets[Slot].CursorRing == none)
	{
		Sets[Slot].CursorRing = class'CoopPresenceRing'.static.Make(class'CoopPresenceRing'.const.KIND_CURSOR);
		Sets[Slot].UnitRing = class'CoopPresenceRing'.static.Make(class'CoopPresenceRing'.const.KIND_UNIT);
		Sets[Slot].TargetRing = class'CoopPresenceRing'.static.Make(class'CoopPresenceRing'.const.KIND_TARGET);
		Sets[Slot].PathLine = Spawn(class'CoopPresencePath');
	}
	if (bCursor)
	{
		Sets[Slot].CursorRing.Place(CursorSpot, Slot, 1.0);
		Sets[Slot].CursorRing.bOwnTag = FlagShowsAt(CursorSpot, Slot);
	}
	else
	{
		Sets[Slot].CursorRing.Remove();
	}
	if (bUnit)
	{
		Sets[Slot].UnitRing.Place(UnitSpot, Slot, 1.0);
		Sets[Slot].UnitRing.bOwnTag = FlagShows(XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Marks.Unit)), Slot);
	}
	else
	{
		Sets[Slot].UnitRing.Remove();
	}
	if (bAimUnit)
	{
		Sets[Slot].TargetRing.Place(TargetSpot, Slot, 1.0);
		Sets[Slot].TargetRing.bOwnTag = FlagShowsAt(TargetSpot, Slot);
	}
	else
	{
		Sets[Slot].TargetRing.Remove();
	}
	if (bMove)
	{
		Sets[Slot].PathLine.Show(Points, Slot);
	}
	else
	{
		Sets[Slot].PathLine.Remove();
	}
	Sets[Slot].State = bAimUnit ? "aim" : (bMove ? "move" : "look");
	Sets[Slot].LabelRing = bAimUnit ? Sets[Slot].TargetRing : (bCursor ? Sets[Slot].CursorRing : (bUnit ? Sets[Slot].UnitRing : none));
	Line = class'CoopRoster'.static.ShortName(Slot) @ Sets[Slot].State @ "unit" @ Marks.Unit
		@ "cursor" @ bCursor @ "target" @ (bAimUnit ? Marks.Target : 0) @ "path" @ (bMove ? Points.Length : 0);
	if (Line != Sets[Slot].Logged)
	{
		Sets[Slot].Logged = Line;
		`log("marks:" @ Line,, 'CoopPresence');
	}
}

simulated function HideMarks(int Slot)
{
	Sets[Slot].SeenSerial = -1;
	Sets[Slot].State = "off";
	Sets[Slot].LabelRing = none;
	if (Sets[Slot].CursorRing != none)
	{
		Sets[Slot].CursorRing.Remove();
		Sets[Slot].UnitRing.Remove();
		Sets[Slot].TargetRing.Remove();
		Sets[Slot].PathLine.Remove();
	}
	if (Sets[Slot].Logged != "")
	{
		Sets[Slot].Logged = "";
		`log("marks:" @ class'CoopRoster'.static.ShortName(Slot) @ "off",, 'CoopPresence');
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

// The ring Slot's name stands over: the preferred one (LabelRing) when it is on the screen, else another that is: this
// machine's camera need not show where the player looks. A ring on a unit that carries the player's tag has no name.
simulated function bool NamedRing(int Slot, out vector2D Screen2D)
{
	local array<CoopPresenceRing> Rings;
	local int i;

	Rings.AddItem(Sets[Slot].LabelRing);
	Rings.AddItem(Sets[Slot].UnitRing);
	Rings.AddItem(Sets[Slot].CursorRing);
	Rings.AddItem(Sets[Slot].TargetRing);
	for (i = 0; i < Rings.Length; i++)
	{
		if (Rings[i] != none && Rings[i].bShown && !Rings[i].bOwnTag && class'UIUtilities'.static.IsOnScreen(Rings[i].Location, Screen2D, 0, 0))
		{
			return true;
		}
	}
	return false;
}

// Every frame (the presentation layer's UI update): each name over the ring it follows, where the ring is now.
simulated function UpdateLabels()
{
	local int Slot;

	for (Slot = 0; Slot < Sets.Length; Slot++)
	{
		UpdateLabel(Slot);
	}
}

simulated function UpdateLabel(int Slot)
{
	local vector2D Screen2D, UIPos;
	local string Label, Html;
	local int Width;

	if (Sets[Slot].LabelRing == none || Movie.Pres.ScreenStack.bCinematicMode || !NamedRing(Slot, Screen2D))
	{
		if (Sets[Slot].bLabelUp)
		{
			Sets[Slot].bLabelUp = false;
			Sets[Slot].NameBack.Hide();
			Sets[Slot].NameText.Hide();
		}
		return;
	}
	Label = Caps(class'CoopRoster'.static.ShortName(Slot));
	Html = "<p align='CENTER'><font size='18' color='#" $ class'CoopUnitFlag'.static.OwnerColor(Slot) $ "'><b>"
		$ class'CoopChat'.static.Escape(Label) $ "</b></font></p>";
	Width = Len(Label) * LABEL_CHAR_PX + LABEL_PAD;
	UIPos = Movie.ConvertNormalizedScreenCoordsToUICoords(Screen2D.X, Screen2D.Y, false);
	Sets[Slot].NameBack.SetSize(Width, LABEL_HEIGHT);
	Sets[Slot].NameBack.SetPosition(UIPos.X - Width / 2, UIPos.Y - LABEL_LIFT);
	Sets[Slot].NameText.SetWidth(Width);
	Sets[Slot].NameText.SetPosition(UIPos.X - Width / 2, UIPos.Y - LABEL_LIFT + 1);
	if (Html != Sets[Slot].LabelShown && Sets[Slot].NameText.bIsInited)
	{
		Sets[Slot].LabelShown = Html;
		Sets[Slot].NameText.SetHTMLText(Html);
	}
	if (!Sets[Slot].bLabelUp)
	{
		Sets[Slot].bLabelUp = true;
		Sets[Slot].NameBack.Show();
		Sets[Slot].NameText.Show();
	}
}

// For the test harness (@waitpresence): the marks of another player show State ("look", "move" or "aim"; "unit": look
// with no cursor ring, the name on the soldier's own ring; "on": any marks; "off": no player's).
static function bool MarksShow(Actor AnyActor, string State)
{
	local CoopPresenceView View;
	local int i;

	foreach AnyActor.AllActors(class'CoopPresenceView', View)
	{
		for (i = 0; i < View.Sets.Length; i++)
		{
			if (View.Sets[i].State ~= "off")
			{
				continue;
			}
			if (State ~= "off")
			{
				return false;
			}
			if (State ~= "on" || View.Sets[i].State ~= State
				|| (State ~= "unit" && View.Sets[i].State ~= "look" && View.Sets[i].LabelRing == View.Sets[i].UnitRing))
			{
				return true;
			}
		}
	}
	return State ~= "off";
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
