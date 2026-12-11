//---------------------------------------------------------------------------------------
//  FILE:    CoopPresenceSteps.uc
//  PURPOSE: Harness commands for the presence marks and notices of a mission (CoopPresenceView; the gallery and the
//           lab tests that watch another player's turn): the cursor on a tile as a mouse puts it there (@hovermove),
//           a grenade's aim at a tile (@aimgrenade), and waits for what the watcher's screen shows (@waitpresence,
//           @waitnotice). The waits hold the harness's step list (CoopHarness.WaitKind). Result lines use the
//           'CoopPresence' tag.
//---------------------------------------------------------------------------------------
class CoopPresenceSteps extends Actor;

const DEFAULT_WAIT_SECONDS = 60;
const HOVER_SECONDS = 14;
const AIM_LOOK_SECONDS = 2.0;    // @aimgrenade: the aim is read this long after the targeting opened
const AIM_THROW_SECONDS = 90.0;  // @aimgrenade ... confirm: the throw may wait for the token
const AIM_FAR_REACHES = 10;      // @aimgrenade far: the distances from the thrower tried in a direction, half a tile apart
const AIM_FLOORS_DOWN = 6;       // @aimgrenade far: floors looked for down to this many levels under the thrower's

var CoopHarness Harness;
var name Mode;          // the wait under way: 'Marks', 'Notice' or 'AimGrenade'
var string WaitText;
var float WaitLeft;
var int AimPhase;       // @aimgrenade: 1 = targeting opened, 2 = confirm sent
var float AimAt;        // @aimgrenade: WaitLeft when the aim is read
var int AimUnit, AimAbility, AimFrames;
var name AimTemplate;
var TTile AimTile;
var array<TTile> AimFar;  // @aimgrenade far: the far tiles in the order AimStep tries them (FarTiles, SpreadFarTiles)
var array<float> AimFarScore;  // the distance of each far tile from the first unit, in units
var int AimFarFirst, AimFarTry;
var float AimRange;
var bool bAimConfirm, bAimKept;

// Returns false for commands this class does not know.
static function bool Run(string Cmd)
{
	local array<string> Parts;
	local CoopPresenceSteps Steps;

	Parts = SplitString(Cmd, " ", true);
	if (Parts.Length == 0)
	{
		return false;
	}
	if (Parts[0] ~= "hovermove" && Parts.Length > 2)
	{
		// "@hovermove SPEC TILES [S]": the soldier of SPEC is selected and the 3D cursor goes to a tile TILES tiles of
		// movement away that it can reach, so its path shows as a mouse over that tile makes it (no mouse in the lab).
		// The cursor is held there each frame for S seconds (default 14), as the mouse's pick moves it every frame
		EnsureSpawned().HoverMove(Parts[1], int(Parts[2]), Parts.Length > 3 ? float(Parts[3]) : float(HOVER_SECONDS));
	}
	else if (Parts[0] ~= "hoverunit" && Parts.Length > 2)
	{
		// "@hoverunit SPEC OVERSPEC [S]": the soldier of SPEC is selected and the cursor stands on the tile of OVERSPEC's unit
		// (no path shows over an occupied tile: the marks are the look-around state), kept there as @hovermove does
		EnsureSpawned().HoverUnit(Parts[1], Parts[2], Parts.Length > 3 ? float(Parts[3]) : float(HOVER_SECONDS));
	}
	else if (Parts[0] ~= "hoverstop")
	{
		// "@hoverstop": the cursor is left where it is
		if (EnsureSpawned().Controller() != none)
		{
			EnsureSpawned().Controller().HoldCursor(vect(0, 0, 0), 0);
		}
	}
	else if (Parts[0] ~= "lookmarks")
	{
		// "@lookmarks": the camera looks at the middle of another player's marks for 6 s (for a @shot): the lab's
		// watcher has no player to move its camera to where the marks are. The step waits until it has arrived
		LookAtMarks();
	}
	else if (Parts[0] ~= "cancelaim")
	{
		// "@cancelaim": a player's Escape in the shot HUD (@lookshot leaves it raised)
		EnsureSpawned().CancelAim();
	}
	else if (Parts[0] ~= "aimgrenade" && Parts.Length > 2)
	{
		// "@aimgrenade SPEC far|X,Y,Z [confirm]": the soldier of SPEC is selected (kept when it already is, as a player
		// keeps it), its grenade's targeting opens as a click on the ability's icon opens it, and the cursor is held at
		// the floor of the tile (far: a tile the grenade reaches that lies beyond its range from the history's first
		// soldier, the first of them in AimFar's order that the grenade's arc reaches); after AIM_LOOK_SECONDS the step
		// logs the aim. Without confirm it then closes the targeting; with it, it confirms the throw and logs the tile
		// the thrown grenade's ability went to
		EnsureSpawned().StartAim(Parts[1], Parts[2], Parts.Length > 3 && Parts[3] ~= "confirm");
	}
	else if (Parts[0] ~= "waitpresence" && Parts.Length > 1)
	{
		// "@waitpresence look|move|aim|unit|off|on [S]": until the marks of another player show that state ("unit": look
		// with the name on the soldier's own ring, no cursor ring; "on": any marks; "off": no player's)
		Steps = EnsureSpawned();
		Steps.WaitText = Locs(Parts[1]);
		Steps.StartWait('Marks', Parts.Length > 2 ? float(Parts[2]) : float(DEFAULT_WAIT_SECONDS));
	}
	else if (Parts[0] ~= "waitnotice" && Parts.Length > 1)
	{
		// "@waitnotice TEXT": until one of the game's notices shows TEXT (any case) in its title or subtitle
		Steps = EnsureSpawned();
		Steps.WaitText = Mid(Cmd, 11);
		Steps.StartWait('Notice', DEFAULT_WAIT_SECONDS);
	}
	else
	{
		return false;
	}
	return true;
}

static function CoopPresenceSteps EnsureSpawned()
{
	local CoopPresenceSteps Steps;
	local WorldInfo World;

	World = class'WorldInfo'.static.GetWorldInfo();
	foreach World.AllActors(class'CoopPresenceSteps', Steps)
	{
		return Steps;
	}
	return World.Spawn(class'CoopPresenceSteps');
}

function HoverMove(string Spec, int Tiles, float Seconds)
{
	local XComGameState_Unit Unit;
	local XGUnit Vis;
	local array<TTile> Path;

	Unit = class'CoopContentTests'.static.FindUnit(Spec);
	Vis = (Unit != none) ? XGUnit(Unit.GetVisualizer()) : none;
	if (Vis == none || Controller() == none)
	{
		`log("hovermove failed: unit=" $ (Unit != none) @ "visualizer=" $ (Vis != none),, 'CoopPresence');
		return;
	}
	class'CoopContentTests'.static.TrySelect(Spec);
	class'CoopContentTests'.static.PathOfLength(Unit, Vis, Tiles, Path);
	if (Path.Length < 2)
	{
		`log("hovermove failed: no path of" @ Tiles @ "tiles",, 'CoopPresence');
		return;
	}
	Controller().HoldCursor(`XWORLD.GetPositionFromTileCoordinates(Path[Path.Length - 1]), Seconds);
	`log("hovermove unit=" $ Unit.ObjectID @ "from" @ class'CoopFormat'.static.TileStr(Unit.TileLocation) @ "to"
		@ class'CoopFormat'.static.TileStr(Path[Path.Length - 1]),, 'CoopPresence');
}

// The soldier of Spec is selected and the cursor stands on the tile of the unit of OverSpec.
function HoverUnit(string Spec, string OverSpec, float Seconds)
{
	local XComGameState_Unit Over;

	Over = class'CoopContentTests'.static.FindUnit(OverSpec);
	if (Over == none || Controller() == none || class'CoopContentTests'.static.FindUnit(Spec) == none)
	{
		`log("hoverunit failed: over=" $ (Over != none) @ "controller=" $ (Controller() != none),, 'CoopPresence');
		return;
	}
	class'CoopContentTests'.static.TrySelect(Spec);
	Controller().HoldCursor(`XWORLD.GetPositionFromTileCoordinates(Over.TileLocation), Seconds);
	`log("hoverunit" @ Spec @ "over unit" @ Over.ObjectID @ "at" @ class'CoopFormat'.static.TileStr(Over.TileLocation),, 'CoopPresence');
}

function CoopTacticalController Controller()
{
	return CoopTacticalController(WorldInfo.GetALocalPlayerController());
}

function CancelAim()
{
	local UITacticalHUD HUD;

	HUD = XComPresentationLayer(class'CoopAvengerFeed'.static.LocalPres()).GetTacticalHUD();
	if (HUD != none && HUD.IsMenuRaised())
	{
		HUD.CancelTargetingAction();
	}
	`log("cancelaim: raised=" $ class'CoopFormat'.static.BoolStr(HUD != none && HUD.IsMenuRaised()),, 'CoopPresence');
}

// The camera looks at the middle of the soldier and of what the first player with marks marks: the target they aim at,
// else their cursor.
static function LookAtMarks()
{
	local X2Camera_LookAtLocationTimed LookAt;
	local CoopPresence.PresenceMarks Marks;
	local vector Sum;
	local int Count, Slot;

	for (Slot = 0; Slot < class'XComGameState_CoopCampaign'.const.MAX_PLAYERS; Slot++)
	{
		if (class'CoopPresence'.static.Current(Slot))
		{
			Marks = class'CoopPresence'.static.Of(Slot);
			break;
		}
	}
	if (!IsZero(Marks.UnitPos))
	{
		Sum += Marks.UnitPos;
		Count++;
	}
	if (Marks.Doing == class'CoopPresence'.const.DO_AIM && !IsZero(Marks.TargetPos))
	{
		Sum += Marks.TargetPos;
		Count++;
	}
	else if (!IsZero(Marks.Cursor))
	{
		Sum += Marks.Cursor;
		Count++;
	}
	if (Count == 0)
	{
		`log("lookmarks failed: no marks",, 'CoopPresence');
		return;
	}
	LookAt = new class'X2Camera_LookAtLocationTimed';
	LookAt.LookAtDuration = 6.0f;
	LookAt.UseTether = false;
	LookAt.LookAtLocation = Sum / float(Count);
	`CAMERASTACK.AddCamera(LookAt);
	`log("lookmarks at" @ LookAt.LookAtLocation,, 'CoopPresence');
	class'CoopHarness'.static.EnsureSpawned(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).WaitCamera(LookAt, "the marks");
}

// The grenade ability (ThrowGrenade, LaunchGrenade) the HUD of the selected unit offers first, or -1.
function int GrenadeIndex(UITacticalHUD HUD)
{
	local int Index;

	HUD.m_kAbilityHUD.UpdateAbilitiesArray();
	Index = HUD.m_kAbilityHUD.GetAbilityIndexByName('LaunchGrenade');
	return (Index >= 0) ? Index : HUD.m_kAbilityHUD.GetAbilityIndexByName('ThrowGrenade');
}

// @aimgrenade, at once: the unit selected, its grenade's targeting opened, the cursor held on the tile.
function StartAim(string Spec, string Where, bool bConfirm)
{
	local XComGameState_Unit Unit;
	local CoopTacticalController PC;
	local UITacticalHUD HUD;
	local XComGameState_Ability Ability;
	local array<string> XYZ;
	local float RangeTiles;
	local int Index, First;
	local bool bOpened;

	AimPhase = 0;
	bAimConfirm = bConfirm;
	PC = Controller();
	Unit = class'CoopContentTests'.static.FindUnit(Spec);
	HUD = (PC != none) ? XComPresentationLayer(PC.Pres).GetTacticalHUD() : none;
	if (Unit == none || HUD == none || HUD.m_kAbilityHUD == none)
	{
		`log("aimgrenade failed: unit=" $ (Unit != none) @ "hud=" $ (HUD != none),, 'CoopPresence');
		StartWait('AimGrenade', 0.5f);
		return;
	}
	bAimKept = PC.GetActiveUnitStateRef().ObjectID == Unit.ObjectID;
	if (!bAimKept)
	{
		// a player closes a raised targeting (Escape) before selecting another soldier
		if (HUD.IsMenuRaised())
		{
			HUD.CancelTargetingAction();
		}
		PC.Visualizer_SelectUnit(Unit);
	}
	Index = GrenadeIndex(HUD);
	Ability = (Index >= 0) ? XComGameState_Ability(`XCOMHISTORY.GetGameStateForObjectID(HUD.m_kAbilityHUD.m_arrAbilities[Index].AbilityObjectRef.ObjectID)) : none;
	if (Ability == none)
	{
		`log("aimgrenade failed: unit" @ Unit.ObjectID @ "has no grenade on the HUD (selected=" $ (bAimKept ? "kept" : "clicked") $ ")",, 'CoopPresence');
		StartWait('AimGrenade', 0.5f);
		return;
	}
	AimUnit = Unit.ObjectID;
	AimAbility = Ability.ObjectID;
	AimTemplate = Ability.GetMyTemplateName();
	AimRange = `UNITSTOTILES(`METERSTOUNITS(Ability.GetAbilityCursorRangeMeters()));
	RangeTiles = AimRange;
	First = CameraFirstUnit();
	AimFar.Length = 0;
	AimFarScore.Length = 0;
	AimFarFirst = First;
	AimFarTry = 0;
	if (Where ~= "far")
	{
		FarTiles(Unit, RangeTiles, First, Ability.GetAbilityRadius());
		AimTile = AimFar[0];
		LogFarTile();
	}
	else
	{
		XYZ = SplitString(Where, ",", true);
		AimTile.X = int(XYZ[0]);
		AimTile.Y = int(XYZ[1]);
		AimTile.Z = int(XYZ[2]);
	}
	bOpened = HUD.m_kAbilityHUD.AbilityClicked(Index);
	HoldAim(PC);
	`log("aimgrenade unit=" $ AimUnit @ "ability=" $ AimTemplate @ "range=" $ RangeTiles @ "tile=" $ class'CoopFormat'.static.TileStr(AimTile)
		@ "from" @ class'CoopFormat'.static.TileStr(Unit.TileLocation) @ "first=" $ First @ "selected=" $ (bAimKept ? "kept" : "clicked")
		@ "opened=" $ class'CoopFormat'.static.BoolStr(bOpened) @ "raised=" $ class'CoopFormat'.static.BoolStr(HUD.IsMenuRaised()),, 'CoopPresence');
	AimPhase = 1;
}

// The cursor held at the floor of AimTile, and the aim read AIM_LOOK_SECONDS later.
function HoldAim(CoopTacticalController PC)
{
	local vector Floor;

	if (!`XWORLD.GetFloorPositionForTile(AimTile, Floor))
	{
		Floor = `XWORLD.GetPositionFromTileCoordinates(AimTile);
	}
	PC.HoldCursor(Floor, AIM_THROW_SECONDS);
	StartWait('AimGrenade', AIM_THROW_SECONDS + AIM_LOOK_SECONDS + 5.0f);
	AimAt = WaitLeft - AIM_LOOK_SECONDS;
}

function LogFarTile()
{
	`log("aimgrenade far tile" @ class'CoopFormat'.static.TileStr(AimTile) @ "for unit" @ AimUnit @ "range" @ AimRange
		@ "tiles from first unit" @ AimFarFirst $ ":" @ `UNITSTOTILES(AimFarScore[AimFarTry]),, 'CoopPresence');
}

// The unit the mission's start camera (X2Action_InitCamera.InitCamera) looks at and chains the cursor to: the
// first unit of the history whose player is not remote (a unit of no player counts, as it does there), -1 when that
// unit has no visualizer and the cursor stays where it was.
static function int CameraFirstUnit()
{
	local XComGameState_Unit Unit;
	local XGPlayer PlayerVis;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		PlayerVis = XGPlayer(`XCOMHISTORY.GetVisualizer(Unit.ControllingPlayer.ObjectID));
		if (PlayerVis == none || !PlayerVis.IsRemote())
		{
			break;
		}
	}
	return (Unit != none && XGUnit(Unit.GetVisualizer()) != none) ? Unit.ObjectID : -1;
}

// The floor tiles the unit's grenade reaches with a tile to spare that lie beyond the grenade's range from unit First,
// the soldier a replay's start chains the cursor to (a cursor left chained there stops short of them): in directions up
// to 90 degrees off the line from First through the unit, AIM_FAR_REACHES distances from the unit (1.5 tiles short of
// the range, each next half a tile nearer), one tile per direction and distance, at the unit's floor, one above, or the
// first floor under it down to AIM_FLOORS_DOWN levels (a squad on a platform: run
// 20261208-004517-test_shared_grenade-jqbcjqq0 stood on level 5 of Plot_TUN_SubwayExit_Guerilla_TLE, whose floors
// around it lie on levels 1 and 2, found no tile and aimed at the thrower's own), in AimFar, with AimFarScore their
// distance from First, in the order SpreadFarTiles gives; the unit's own tile when none is. A tile whose blast (Radius,
// in units) reaches a living soldier of the thrower's team, the thrower too, is left out: the game asks "WARNING:
// FRIENDLY FIRE" before such a throw (FriendlyInBlast). The same tiles on every machine: they depend on the units'
// tiles and the map only. A tile on a roof or behind a wall can be out of the grenade's arc: AimStep then tries the
// next.
function FarTiles(XComGameState_Unit Unit, float RangeTiles, int First, float Radius)
{
	local XComGameState_Unit FirstUnit;
	local vector From, FirstPos, Away, Dir, Spot, Floor;
	local TTile Tile;
	local float Angle, Score, Reach, MinScore;
	local int Turn, Step, Level, Skipped, Near, i;

	From = `XWORLD.GetPositionFromTileCoordinates(Unit.TileLocation);
	FirstUnit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(First));
	if (FirstUnit != none && FirstUnit.ObjectID != Unit.ObjectID)
	{
		FirstPos = `XWORLD.GetPositionFromTileCoordinates(FirstUnit.TileLocation);
		Away = From - FirstPos;
		Away.Z = 0;
	}
	if (VSize(Away) < 1.0f)
	{
		FirstPos = From;
		Away = vect(1, 0, 0);
	}
	Away = Normal(Away);
	MinScore = `TILESTOUNITS(RangeTiles) + 1.0f;
	for (Turn = 0; Turn <= 18; Turn++)
	{
		Angle = float((Turn + 1) / 2) * 10.0f * ((Turn % 2 == 1) ? 1.0f : -1.0f) * Pi / 180.0f;
		Dir.X = Away.X * Cos(Angle) - Away.Y * Sin(Angle);
		Dir.Y = Away.X * Sin(Angle) + Away.Y * Cos(Angle);
		Dir.Z = 0;
		for (Step = 0; Step < AIM_FAR_REACHES; Step++)
		{
			Reach = RangeTiles - 1.5f - Step * 0.5f;
			Spot = From + Dir * `TILESTOUNITS(Reach);
			Tile = `XWORLD.GetTileCoordinatesFromPosition(Spot);
			// the unit's level, one above, one under, then further down through levels with no floor: the first floor
			// tile there is the spot's (a floor under the unit's level that the tile cannot use hides the ones under it)
			for (Level = 0; Level < AIM_FLOORS_DOWN + 2; Level++)
			{
				Tile.Z = Unit.TileLocation.Z + ((Level == 0) ? 0 : ((Level == 1) ? 1 : 1 - Level));
				if (Tile.Z < 0 || `XWORLD.IsTileOutOfRange(Tile) || !`XWORLD.GetFloorPositionForTile(Tile, Floor))
				{
					continue;
				}
				if (!`XWORLD.IsTileOccupied(Tile) && VSize(Floor - From) <= `TILESTOUNITS(RangeTiles - 1.0f))
				{
					Score = VSize2D(Floor - FirstPos);
					if (Score <= MinScore)
					{
						Near++;
						break;
					}
					if (FriendlyInBlast(Unit, Floor, Radius))
					{
						Skipped++;
						break;
					}
					for (i = 0; i < AimFar.Length && AimFarScore[i] >= Score && AimFar[i] != Tile; i++)
					{
					}
					if (i == AimFar.Length || AimFar[i] != Tile)
					{
						AimFar.InsertItem(i, Tile);
						AimFarScore.InsertItem(i, Score);
					}
					break;
				}
				if (Level >= 2)
				{
					break;
				}
			}
		}
	}
	`log("aimgrenade far tiles for unit" @ Unit.ObjectID $ ":" @ AimFar.Length @ "found," @ Skipped
		@ "left out with a soldier of its team in the blast (radius" @ `UNITSTOTILES(Radius) @ "tiles)," @ Near
		@ "left out within" @ RangeTiles @ "tiles of the first unit",, 'CoopPresence');
	SpreadFarTiles();
	if (AimFar.Length == 0)
	{
		AimFar.AddItem(Unit.TileLocation);
		AimFarScore.AddItem(-1);
	}
}

// AimFar and AimFarScore in the order AimStep tries the tiles: the one farthest from unit First first, then each time
// the one farthest from all those before it (ties: the one farther from First). An obstacle beside the thrower can stop
// the arcs to a whole sector of tiles, so the tiles tried in a row lie in different sectors.
function SpreadFarTiles()
{
	local array<TTile> Rest;
	local array<float> RestScore, Gap;
	local float Dx, Dy;
	local int Pick, i;

	Rest = AimFar;
	RestScore = AimFarScore;
	AimFar.Length = 0;
	AimFarScore.Length = 0;
	for (i = 0; i < Rest.Length; i++)
	{
		Gap.AddItem(100000.0f);
	}
	while (Rest.Length > 0)
	{
		Pick = 0;
		for (i = 1; i < Rest.Length; i++)
		{
			if (Gap[i] > Gap[Pick])
			{
				Pick = i;
			}
		}
		AimFar.AddItem(Rest[Pick]);
		AimFarScore.AddItem(RestScore[Pick]);
		for (i = 0; i < Rest.Length; i++)
		{
			Dx = float(Rest[i].X - Rest[Pick].X);
			Dy = float(Rest[i].Y - Rest[Pick].Y);
			Gap[i] = FMin(Gap[i], Dx * Dx + Dy * Dy);
		}
		Rest.Remove(Pick, 1);
		RestScore.Remove(Pick, 1);
		Gap.Remove(Pick, 1);
	}
}

// A living soldier of Thrower's team (Thrower too) stands on a tile whose middle lies within Radius plus a tile of
// Floor, ignoring height: the targeting marks it in the blast (X2TargetingMethod.CheckForFriendlyUnit), and the game
// asks "WARNING: FRIENDLY FIRE" before the throw (run 20261208-004517-test_shared_grenade-jqbcjqq0 held the throw there).
static function bool FriendlyInBlast(XComGameState_Unit Thrower, vector Floor, float Radius)
{
	local XComGameState_Unit Other;
	local array<TTile> Tiles;
	local int i;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Other)
	{
		if (Other.GetTeam() != Thrower.GetTeam() || !Other.IsAlive() || Other.bRemovedFromPlay)
		{
			continue;
		}
		Tiles.Length = 0;
		Other.GetVisibilityLocation(Tiles);
		for (i = 0; i < Tiles.Length; i++)
		{
			if (VSize2D(`XWORLD.GetPositionFromTileCoordinates(Tiles[i]) - Floor) <= Radius + `TILESTOUNITS(1))
			{
				return true;
			}
		}
	}
	return false;
}

// @aimgrenade, then: the aim read and the targeting closed or confirmed; after a confirm, the throw. True once done.
// A far tile out of the grenade's arc (the cursor stands on it, the target lands elsewhere) gives way to the next far
// tile, until none is left: confirmed, a throw that falls short beside the thrower raises the friendly-fire warning and
// is never thrown. A cursor kept off the tile (a chain to another unit caps it) keeps the tile, for the test to see. A
// dialog that holds the throw ends the wait with its title.
function bool AimStep()
{
	local CoopTacticalController PC;
	local UITacticalHUD HUD;
	local XCom3DCursor Cursor;
	local XComGameState_Unit Unit;
	local XComGameStateContext_Ability Context;
	local UIDialogueBox DialogScreen;
	local TDialogueBoxData Dialog;
	local array<vector> Locations;
	local vector Aimed, Target, From, Chained, Feet;
	local TTile TargetTile, CursorTile;
	local bool bRaised, bResult;
	local int i;

	if (AimPhase == 0)
	{
		return true;
	}
	PC = Controller();
	if (AimPhase == 2)
	{
		for (i = `XCOMHISTORY.GetNumGameStates() - 1; i >= AimFrames; i--)
		{
			Context = XComGameStateContext_Ability(`XCOMHISTORY.GetGameStateFromHistory(i).GetContext());
			if (Context != none && Context.InputContext.SourceObject.ObjectID == AimUnit && Context.InputContext.AbilityRef.ObjectID == AimAbility
				&& Context.InputContext.TargetLocations.Length > 0)
			{
				Target = Context.InputContext.TargetLocations[0];
				`log("aimgrenade thrown unit=" $ AimUnit @ "ability=" $ AimTemplate @ "tile=" $ class'CoopFormat'.static.TileStr(`XWORLD.GetTileCoordinatesFromPosition(Target))
					@ "frame=" $ i,, 'CoopPresence');
				return true;
			}
		}
		DialogScreen = UIDialogueBox(PC.Pres.ScreenStack.GetFirstInstanceOf(class'UIDialogueBox'));
		if (DialogScreen != none && DialogScreen.GetTopDialogBoxData(Dialog))
		{
			`log("aimgrenade thrown unit=" $ AimUnit @ "ability=" $ AimTemplate @ "tile=none: the dialog \"" $ Dialog.strTitle $ "\" holds the throw",, 'CoopPresence');
			return true;
		}
		if (WaitLeft <= 0)
		{
			`log("aimgrenade thrown unit=" $ AimUnit @ "ability=" $ AimTemplate @ "tile=none: no throw in the history",, 'CoopPresence');
		}
		return false;
	}
	if (WaitLeft > AimAt)
	{
		return false;
	}
	HUD = XComPresentationLayer(PC.Pres).GetTacticalHUD();
	bRaised = HUD != none && HUD.IsMenuRaised();
	if (bRaised && HUD.m_kAbilityHUD.TargetingMethod != none)
	{
		HUD.m_kAbilityHUD.TargetingMethod.GetTargetLocations(Locations);
	}
	Cursor = PC.GetCursor();
	Feet = Cursor.GetCursorFeetLocation();
	CursorTile = `XWORLD.GetTileCoordinatesFromPosition(Feet);
	Aimed = `XWORLD.GetPositionFromTileCoordinates(AimTile);
	Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(AimUnit));
	From = `XWORLD.GetPositionFromTileCoordinates(Unit.TileLocation);
	if (Locations.Length > 0)
	{
		Target = Locations[0];
		TargetTile = `XWORLD.GetTileCoordinatesFromPosition(Target);
	}
	if (Locations.Length > 0 && CursorTile == AimTile && TargetTile != AimTile && AimFar.Length > 0)
	{
		`log("aimgrenade arc short: aimed=" $ class'CoopFormat'.static.TileStr(AimTile) @ "target="
			$ class'CoopFormat'.static.TileStr(TargetTile) @ "(far tile" @ (AimFarTry + 1) @ "of" @ AimFar.Length $ ")",, 'CoopPresence');
		if (AimFarTry + 1 < AimFar.Length)
		{
			AimFarTry++;
			AimTile = AimFar[AimFarTry];
			LogFarTile();
			HoldAim(PC);
			return false;
		}
	}
	if (Cursor.ChainedPawn != none)
	{
		Chained = Cursor.ChainedPawn.Location;
	}
	`log("aimgrenade aim unit=" $ AimUnit @ "ability=" $ AimTemplate @ "aimed=" $ class'CoopFormat'.static.TileStr(AimTile)
		@ "target=" $ ((Locations.Length > 0) ? class'CoopFormat'.static.TileStr(TargetTile) : "none")
		@ "cursor=" $ class'CoopFormat'.static.TileStr(CursorTile) @ "at" @ Feet
		@ "chained=" $ class'CoopReplayMgr'.static.UnitIdOf(Cursor.ChainedPawn) @ "maxchain=" $ `UNITSTOTILES(Cursor.m_fMaxChainedDistance)
		@ "off=" $ ((Locations.Length > 0) ? string(`UNITSTOTILES(VSize2D(Target - Aimed))) : "none")
		@ "thrower-cursor=" $ `UNITSTOTILES(VSize2D(Feet - From)) @ "chained-cursor=" $ ((Cursor.ChainedPawn != none) ? string(`UNITSTOTILES(VSize2D(Feet - Chained))) : "none")
		@ "raised=" $ class'CoopFormat'.static.BoolStr(bRaised) @ "input=" $ PC.PlayerInput.GetStateName()
		@ "selected=" $ (bAimKept ? "kept" : "clicked") @ "frame=" $ (class'CoopSharedTurn'.static.Frames() - 1),, 'CoopPresence');
	if (!bAimConfirm || !bRaised)
	{
		if (bRaised)
		{
			HUD.CancelTargetingAction();
		}
		PC.HoldCursor(vect(0, 0, 0), 0);
		return true;
	}
	AimFrames = class'CoopSharedTurn'.static.Frames();
	bResult = HUD.m_kAbilityHUD.ConfirmAbility(HUD.m_kAbilityHUD.GetSelectedAction());
	PC.HoldCursor(vect(0, 0, 0), 0);
	`log("aimgrenade confirm returned=" $ class'CoopFormat'.static.BoolStr(bResult),, 'CoopPresence');
	AimPhase = 2;
	return false;
}

function StartWait(name Kind, float Seconds)
{
	Mode = Kind;
	WaitLeft = Seconds;
	Harness = class'CoopHarness'.static.EnsureSpawned(self);
	Harness.WaitKind = Kind;
	`log("wait" $ Locs(Kind) @ WaitText @ int(Seconds),, 'CoopPresence');
	SetTimer(class'CoopHarness'.const.POLL_SECONDS, true, nameof(PollWait));
	SetTimer(0.001f, false, nameof(CheckWait));    // on the next tick, after the step that started the wait
}

// A poll: the time since the last look comes off the wait, then a look.
function PollWait()
{
	WaitLeft -= class'CoopHarness'.const.POLL_SECONDS;
	CheckWait();
}

function CheckWait()
{
	local bool bMet;

	if (Mode == 'Marks')
	{
		bMet = class'CoopPresenceView'.static.MarksShow(self, WaitText);
	}
	else if (Mode == 'AimGrenade')
	{
		bMet = AimStep();
	}
	else
	{
		bMet = NoticeShown(WaitText);
	}
	if (bMet || WaitLeft <= 0)
	{
		ClearTimer(nameof(PollWait));
		ClearTimer(nameof(CheckWait));
		`log("wait" @ Mode @ WaitText @ (bMet ? "met" : "TIMEOUT"),, 'CoopHarness');
		Harness.TestEvent("wait", class'CoopHarness'.static.JStr("wait", string(Mode)) $ "," $ class'CoopHarness'.static.JStr("result", bMet ? "met" : "timeout"));
		Harness.WaitKind = '';
		Harness.ScheduleNext();
	}
}

// One of the game's notices shows Text (any case) in its title or its subtitle.
static function bool NoticeShown(string Text)
{
	local XComPresentationLayerBase Pres;
	local int i;

	Pres = class'CoopAvengerFeed'.static.LocalPres();
	if (Pres == none || Pres.m_kEventNotices == none)
	{
		return false;
	}
	for (i = 0; i < Pres.m_kEventNotices.Notices.Length; i++)
	{
		if (InStr(Locs(Pres.m_kEventNotices.Notices[i].DisplayString @ Pres.m_kEventNotices.Notices[i].Label), Locs(Text)) != INDEX_NONE)
		{
			return true;
		}
	}
	return false;
}
