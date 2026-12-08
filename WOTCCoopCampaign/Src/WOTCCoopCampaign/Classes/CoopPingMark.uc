//---------------------------------------------------------------------------------------
//  FILE:    CoopPingMark.uc
//  PURPOSE: One map ping on this machine's screen (CoopPing.Show): its label (a floating world message: the player's
//           name in the player's colour, LabelColor), the tutorial's "go here" marker on the pinged tile in the game's
//           colour (its materials have no 'Color' parameter to tint: run 20261207-210824-test_mission), an arrow at
//           the edge of the screen while the tile is off screen, and the sound of placing a movement waypoint, once.
//           All of it is local: nothing here writes a game state. Everything comes down PING_SECONDS after the ping,
//           or when the same player's next ping replaces it.
//           The world message manager keeps a steady message on screen until RemoveMessage, whatever display time
//           it was given: a label nobody took down still showed 41 s after its ping, a whole round of turns later
//           (test_mission run 20261201-131854-test_mission-ubvi7tnn).
//           Two PCs 2026-11-18: with the game's message queue (QueueWorldMessage) and one id per player, the player
//           whose turn it was saw only their first ping (a message whose id is on screen is not drawn again
//           elsewhere) and a watching player saw none (the queue waits while the watcher's game replays); the queue
//           also submits a game state for each message. So the label goes straight to the manager under an id of
//           its own, and waits for the manager while the presentation layer has none yet (a guest loading the map).
//           The arrow is the mission HUD's (UISpecialMissionHUD_Arrows, the objective arrows), which draws an arrow
//           above an on-screen spot too, so this mark adds it only while the tile is off screen. The game's own
//           indicator arrows are game state objects, which a guest must not create.
//           An Actor: CoopPing is a plain Object and cannot own timers; the mark dies with the map, as its label
//           and arrow do.
//---------------------------------------------------------------------------------------
class CoopPingMark extends Actor;

const MARKER_MESH = "UI_3D.Waypoint.GoHere_Destination";
const PING_SOUND = "SoundTacticalUI.TacticalUI_Waypoint";

var int Slot;
var string Id;
var string Text;        // the player's name
var vector LabelSpot;   // the pinged spot; the mark itself sits on the floor below it
var bool bLabelShown;
var bool bArrowShown;
var StaticMeshComponent Marker;

static function Show(int PingSlot, string PingId, string PingText, vector Spot)
{
	local WorldInfo World;
	local CoopPingMark Mark;
	local array<CoopPingMark> Replaced;
	local vector Floor;
	local AkEvent Sound;
	local int SoundId;

	World = class'WorldInfo'.static.GetWorldInfo();
	foreach World.DynamicActors(class'CoopPingMark', Mark)
	{
		if (Mark.Slot == PingSlot)
		{
			Replaced.AddItem(Mark);
		}
	}
	foreach Replaced(Mark)
	{
		Mark.TakeDown();
	}
	Floor = Spot;
	Floor.Z = `XWORLD.GetFloorZForPosition(Spot) + class'XComPathingPawn'.default.PathHeightOffset;
	Mark = World.Spawn(class'CoopPingMark', , , Floor);
	Mark.Slot = PingSlot;
	Mark.Id = PingId;
	Mark.Text = PingText;
	Mark.LabelSpot = Spot;
	Mark.Marker.SetStaticMesh(StaticMesh(DynamicLoadObject(MARKER_MESH, class'StaticMesh')));
	Mark.SetTimer(class'CoopPing'.const.PING_SECONDS, false, nameof(TakeDown));
	Mark.Tick(0);
	// the event's bank loads with the event; Wwise answers a playing id, 0 when it plays nothing
	Sound = AkEvent(DynamicLoadObject(PING_SOUND, class'AkEvent'));
	SoundId = (Sound != none) ? World.PlayAkSound(string(Sound.Name)) : 0;
	`log("ping" @ PingId @ "marker=" $ Mark.Marker.StaticMesh @ "at" @ Floor @ "sound=" $ Sound @ "playing=" $ SoundId,,
		'CoopPing');
}

event Tick(float DeltaTime)
{
	local UIWorldMessageMgr Mgr;
	local UISpecialMissionHUD_Arrows Arrows;
	local Vector2D ScreenCoords;
	local bool bOffScreen;

	if (!bLabelShown)
	{
		Mgr = Messenger();
		if (Mgr != none)
		{
			Mgr.Message(class'CoopChat'.static.Escape(Text), LabelSpot, , LabelColor(Slot),
				class'UIWorldMessageMgr'.const.FXS_MSG_BEHAVIOR_STEADY,
				Id, , , , class'CoopPing'.const.PING_SECONDS);
			bLabelShown = true;
			`log("ping" @ Id @ "label shown: managerVisible=" $ Mgr.bIsVisible,, 'CoopPing');
		}
	}
	Arrows = HUDArrows();
	if (Arrows == none)
	{
		return;
	}
	bOffScreen = !class'UIUtilities'.static.IsOnScreen(Location, ScreenCoords);
	if (bOffScreen && !bArrowShown)
	{
		Arrows.AddArrowPointingAtActor(self, , eUIState_Warning);
		`log("ping" @ Id @ "off screen: arrow added",, 'CoopPing');
	}
	else if (!bOffScreen && bArrowShown)
	{
		Arrows.RemoveArrowPointingAtActor(self);
		`log("ping" @ Id @ "on screen: arrow removed",, 'CoopPing');
	}
	bArrowShown = bOffScreen;
}

// The label's widget colour: the world message draws its text and icon in it, and a font tag in the text changes
// nothing (run 20261207-221623-test_clips_mission drew Bob's name, in a green font tag, in the game's cyan). The game
// has the colours of players 1 and 2 (CoopUnitFlag.OwnerColor); players 3 and 4 get the nearest it has.
static function int LabelColor(int PingSlot)
{
	switch (PingSlot)
	{
	case 0: return eColor_Attention;    // FDCE2B, the host's gold
	case 1: return eColor_Good;         // 53B45E, player 2's green
	case 2: return eColor_Purple;       // for player 3's pink
	}
	return eColor_Orange;               // for player 4's orange
}

function TakeDown()
{
	local UIWorldMessageMgr Mgr;
	local UISpecialMissionHUD_Arrows Arrows;

	Mgr = Messenger();
	if (Mgr != none && bLabelShown)
	{
		Mgr.RemoveMessage(Id);
	}
	Arrows = HUDArrows();
	if (Arrows != none && bArrowShown)
	{
		Arrows.RemoveArrowPointingAtActor(self);
	}
	`log("ping" @ Id @ "taken down",, 'CoopPing');
	Destroy();
}

static function UIWorldMessageMgr Messenger()
{
	local XComPlayerController PC;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	return (PC != none && PC.Pres != none) ? PC.Pres.GetWorldMessenger() : none;
}

static function UISpecialMissionHUD_Arrows HUDArrows()
{
	local XComPlayerController PC;
	local UISpecialMissionHUD HUD;

	PC = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	HUD = (PC != none && XComPresentationLayer(PC.Pres) != none) ? XComPresentationLayer(PC.Pres).GetSpecialMissionHUD() : none;
	return (HUD != none) ? HUD.m_kArrows : none;
}

defaultproperties
{
	Begin Object Class=StaticMeshComponent Name=MarkerMesh
		CastShadow=FALSE
		CollideActors=FALSE
		BlockActors=FALSE
		BlockZeroExtent=FALSE
		BlockNonZeroExtent=FALSE
		BlockRigidBody=FALSE
		HiddenGame=FALSE
	End Object
	Marker=MarkerMesh
	Components.Add(MarkerMesh)
}
