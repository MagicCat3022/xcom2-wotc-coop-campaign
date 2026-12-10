//---------------------------------------------------------------------------------------
//  FILE:    CoopContentTests.uc
//  PURPOSE: Harness commands for game content that changes who controls a unit (mind control,
//           enemies of other teams). Run on the machine whose turn it is, like a player's action.
//           Unit specs: alien | lost | xcom | template:NAME | mc / mcxcom / mcalien (a mind-controlled unit, on any or
//           that side) | owner:N (a soldier of slot N on the XCom side) | ownerany:N (any side) | unit:ID |
//           offscreen:SPEC (of the units matching SPEC that this machine's camera does not show, the one farthest from
//           the camera). Result lines use the 'CoopContent' tag.
//           Also @growhistory, a campaign history of a given size.
//---------------------------------------------------------------------------------------
class CoopContentTests extends Object;

// The drawn banner of one of the game's event notices, in UI units (measured on the gallery HEAD-5ddf600 images at 1920x1080):
// a bar 420 wide and 88 high (the list item's own height), from the left edge on the Avenger and ending at the right edge in
// a mission. The Flash clip's own width counts its text field, so its logged rect is not the banner (EventNotice x 1909 w 1568).
const NOTICE_W = 420;
const NOTICE_H = 88;
// The Armory's description panel under its list: its frame reaches UI y 735 (gallery HEAD-5ddf600 chat-notice-long-A).
const DESC_Y = 590;
const DESC_H = 145;

// The comm link while a voice line plays: the speaker's portrait and name anchored to the top right, under the resource
// bar on the Avenger (UINarrativeCommLink.RefreshAnchorListener; measured on a layout shot at 1920x1080: UI x 1776 to
// 1912, y 102 to 264), at the same place in a mission (run 20261209-170507-test_guide_campaign-szub0ehl, launch-wait: x
// 1777 to 1908, y 92 to 254). The Flash clip's own rect counts its text field, so its rect (x 1892, w 933; in a mission
// y 240) is not the portrait. CoopTurnCounter.COMM_BOTTOM is COMM_Y + COMM_H.
const COMM_RIGHT = 144;
const COMM_Y = 102;
const COMM_W = 136;
const COMM_H = 162;
// A unit's flag (UIUnitFlag): the Flash size of its clip counts its hidden parts, so the flag is taken as 210 by 45 from
// its clip's corner.
const FLAG_W = 210;
const FLAG_H = 45;
// A unit's foot and head: its pawn's location this much lower and higher.
const FOOT_DROP = 48;
const HEAD_RISE = 72;
// @evac: a tile off the evac zone's own level ranks behind every tile on it (a map is far less than this many tiles wide)
const OTHER_LEVEL_RANK = 10000;
// @dropunit ... hidden: how many times a unit the game sighted as it landed is taken back and another one dropped. The
// game's own check decides, and a redrop costs about 10 ms: run 20261209-040636-test_shared_picker-hithiufv used up 3.
const HIDDEN_REDROPS = 20;

// Returns false for commands this class does not know.
static function bool Run(string Cmd)
{
	local array<string> Args;
	local XComGameState_EvacZone Zone;
	local X2Camera_LookAtLocationTimed LookAt;
	local string Reach;
	local int i;

	if (class'CoopSoakSteps'.static.Run(Cmd)) return true;
	if (class'CoopEndgameSteps'.static.Run(Cmd)) return true;
	if (class'CoopGuestClockSteps'.static.Run(Cmd)) return true;
	if (class'CoopLaunchSteps'.static.Run(Cmd)) return true;
	if (class'CoopEndScreenSkip'.static.Run(Cmd)) return true;
	if (class'CoopGeoActionSteps'.static.Run(Cmd)) return true;
	if (class'CoopObjectiveSteps'.static.Run(Cmd)) return true;
	if (class'CoopFingerprintSteps'.static.Run(Cmd)) return true;
	if (class'CoopTacticalSteps'.static.Run(Cmd)) return true;
	if (class'CoopFeedSteps'.static.Run(Cmd)) return true;
	if (class'CoopFollowSteps'.static.Run(Cmd)) return true;
	if (class'CoopFilm'.static.Run(Cmd)) return true;
	if (class'CoopCoverWatch'.static.Run(Cmd)) return true;
	if (class'CoopSharedSteps'.static.Run(Cmd)) return true;
	if (class'CoopPanelWatch'.static.Run(Cmd)) return true;
	if (class'CoopGallerySteps'.static.Run(Cmd)) return true;
	if (class'CoopPresenceSteps'.static.Run(Cmd)) return true;
	if (class'CoopGuestSquadSteps'.static.Run(Cmd)) return true;
	if (class'CoopGuestViewSteps'.static.Run(Cmd)) return true;
	if (Left(Cmd, 11) ~= "useability ")
	{
		// "@useability SRC ABILITY TGT [contest:N]": SRC uses ABILITY on TGT, as the X2UseAbility cheat does
		// (ability granted if missing, no validation, forced hit; contest:N sets the stat contest result,
		// which picks the effect of a stat-contest ability such as StunImpairingAbility: 3-4 = stunned)
		Args = SplitString(Mid(Cmd, 11), " ", true);
		if (Args.Length < 3)
		{
			`log("useability: needs SRC ABILITY TGT",, 'CoopContent');
		}
		else
		{
			UseAbility(Args[0], name(Args[1]), Args[2], (Args.Length > 3 && Left(Args[3], 8) ~= "contest:") ? int(Mid(Args[3], 8)) : -1);
		}
	}
	else if (Left(Cmd, 9) ~= "dropunit ")
	{
		// "@dropunit TEMPLATE TEAM [TILES] [scamper] [seen|hidden] [noshadow] [reach:SPEC]": a unit of TEAM (alien | lost |
		// resistance) about TILES (default 6) tiles from the first host soldier, as the DropUnit cheat does. "scamper": its
		// group reveals itself and scampers as a pod does when it meets XCom (the cheat's bAllowScamper); otherwise it
		// never does. "seen": on a tile TILES to TILES + 2 tiles out that a soldier with a standard shot of each player
		// sees. "noshadow" (with "seen"): only soldiers without a Reaper's Shadow count, whose attacks break the squad's
		// concealment (@shoot noshadow:SPEC); in run 20261206-055158-test_shared_camera-_r_5ascr Bob's Reaper alone had
		// the dropped Muton as a target. It also lands the unit out of its detection radius of each concealed soldier
		// (ConcealedNear), so the squad stays concealed until such an attack. "hidden": on a tile TILES to TILES + 2 tiles
		// out that no unit stands on and no XCom unit sees, as the visibility manager counts sight, with no line of sight
		// between a tile the unit fills and a tile an XCom unit fills in their sight radius, and no line the visibility
		// manager gives a stand-in unit on the tile (XComSight; a unit dropped where it sees XCom reveals its group at
		// once). Each tile left out logs "dropunit: tile ... left out:" and why. A hidden unit the game sighted all the
		// same is taken back and another one dropped on the next such tile, up to HIDDEN_REDROPS times; when the last one
		// was seen too ("was seen as it landed") or no tile was found, the step logs the wait DropHidden as failed, which
		// stops the run. "reach:SPEC": the unit also sees a tile
		// that unit SPEC can move to (CoopSharedSteps.PathSeenFrom, the tile @clickmove SPEC seenby: takes)
		Args = SplitString(Mid(Cmd, 9), " ", true);
		if (Args.Length < 2)
		{
			`log("dropunit: needs TEMPLATE TEAM",, 'CoopContent');
		}
		else
		{
			Reach = "";
			for (i = 2; i < Args.Length; i++)
			{
				if (Left(Args[i], 6) ~= "reach:")
				{
					Reach = Mid(Args[i], 6);
				}
			}
			DropUnitNearSquad(name(Args[0]), Args[1], (Args.Length > 2) ? int(Args[2]) : 6, Args.Find("scamper") > 2,
				Args.Find("seen") > 2, Args.Find("hidden") > 2, Reach, Args.Find("noshadow") > 2);
		}
	}
	else if (Left(Cmd, 5) ~= "mark ")
	{
		// a fixed line for the runner to find at a point in the step list
		`log("mark" @ Mid(Cmd, 5),, 'CoopContent');
	}
	else if (Left(Cmd, 6) ~= "toast ")
	{
		// "@toast TEXT": a toast on this copy's co-op HUD (CoopRoster.Toast), to see the toast's spot in a shot
		class'CoopRoster'.static.Toast(Mid(Cmd, 6));
	}
	else if (Cmd ~= "captured")
	{
		LogCaptured();
	}
	else if (Cmd ~= "mcstate")
	{
		LogUnitControl();
	}
	else if (Left(Cmd, 9) ~= "shotinfo ")
	{
		// "@shotinfo P": the game's shot breakdown for a standard shot by one of slot P's soldiers on an alien it flanks
		LogFlankShot(int(Mid(Cmd, 9)));
	}
	else if (Left(Cmd, 6) ~= "owned ")
	{
		// "@owned P": how many living soldiers of slot P in this mission are on each side
		LogOwnedCount(int(Mid(Cmd, 6)));
	}
	else if (Left(Cmd, 8) ~= "stunned ")
	{
		// "@stunned P": how many living soldiers of slot P are stunned (the Stunned effect is on them)
		LogStunnedCount(int(Mid(Cmd, 8)));
	}
	else if (Left(Cmd, 5) ~= "move ")
	{
		// "@move SPEC TILES": that unit walks to a reachable tile about TILES away, through the controller's
		// move, as a click on a tile does (the game's own path and validation)
		Args = SplitString(Mid(Cmd, 5), " ", true);
		MoveUnit(Args[0], Args.Length > 1 ? int(Args[1]) : 4);
	}
	else if (Left(Cmd, 7) ~= "moveto ")
	{
		// "@moveto SPEC TARGET": that unit walks to the reachable tile nearest the TARGET unit (at least 2 tiles
		// from it), as a click there does; e.g. into the view of an enemy on overwatch
		Args = SplitString(Mid(Cmd, 7), " ", true);
		MoveUnitToward(Args[0], Args[1]);
	}
	else if (Left(Cmd, 9) ~= "interact ")
	{
		// "@interact ABILITY SPEC": a unit matching SPEC uses ABILITY (e.g. Interact_TakeVial) on the mission's
		// objective object, as the game does after its hacking screen (no validation; the unit need not stand next to it)
		Args = SplitString(Mid(Cmd, 9), " ", true);
		InteractWithObjective(name(Args[0]), Args.Length > 1 ? Args[1] : "xcom");
	}
	else if (Cmd ~= "loadtest")
	{
		// "@loadtest": put up the guest's mission loading screen here (any map), to see it in a screenshot
		class'CoopMissionLoading'.static.TestBegin();
	}
	else if (Cmd ~= "loadtestend")
	{
		class'CoopMissionLoading'.static.End("test over");
	}
	else if (Cmd ~= "pingbind")
	{
		// "@pingbind": which key the tactical input binds to CoopPing on this machine, and what Alt + left click runs
		LogPingBinding();
	}
	else if (Left(Cmd, 9) ~= "presskey ")
	{
		// "@presskey H": run the command this machine's input binds to the key H, as a press of that key does, once the
		// screens take it (CoopHarness.PressKeyWhenReady)
		class'CoopHarness'.static.EnsureSpawned(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).StartActWait('PressKey', Mid(Cmd, 9));
	}
	else if (Cmd ~= "pawns")
	{
		// "@pawns": compare each XCOM unit's model (pawn) position on this machine with its game-state tile
		LogPawns();
	}
	else if (Left(Cmd, 12) ~= "actionwatch ")
	{
		// "@actionwatch SECONDS": log each visualization action / cinematic actor class that appears here
		class'CoopActionWatch'.static.Start(float(Mid(Cmd, 12)));
	}
	else if (Left(Cmd, 6) ~= "goobj ")
	{
		// "@goobj SPEC": if a unit matching SPEC is offered an ability on the mission's (unhacked) objective
		// object, use it through the HUD's call (normal validation); otherwise the matching unit nearest the
		// object walks toward it. Repeat each turn until it logs "goobj use"
		GoToObjective(Mid(Cmd, 6));
	}
	else if (Cmd ~= "hackscreen")
	{
		// "@hackscreen": on an open hacking screen, start the hack with the selected reward (as Enter does), or,
		// once it has started, close it as the key press after the result does: it waits until the game's hack
		// action takes input and presses until the screen is gone (CoopHackSteps)
		class'CoopHackSteps'.static.Press(class'WorldInfo'.static.GetWorldInfo());
	}
	else if (Cmd ~= "evacstate")
	{
		// "@evacstate": evac zones in the history and whether the mission's objective object has been hacked
		LogEvacState();
	}
	else if (Left(Cmd, 10) ~= "placeevac ")
	{
		// "@placeevac SPEC TILES" (the machine whose turn it is): the unit matching SPEC calls an evac zone (the game's
		// PlaceEvacZone ability, granted if missing, no validation) on the first valid area about TILES tiles from it
		Args = SplitString(Mid(Cmd, 10), " ", true);
		PlaceEvac(Args[0], (Args.Length > 1) ? int(Args[1]) : 4);
	}
	else if (Cmd ~= "evacvis")
	{
		// "@evacvis": whether this machine shows each evac zone of the history: the zone's visualizer
		// (X2Actor_EvacZone) and the blueprint it builds there (BP_Evac_Zone: the flare and the zone's outline)
		LogEvacVisuals();
	}
	else if (Left(Cmd, 5) ~= "evac ")
	{
		// "@evac SPEC": a unit matching SPEC that stands in the evac zone evacuates through the HUD's call (normal
		// validation); if none does, the first one with action points walks into the zone, on the zone's own level when it
		// can. Repeat until it logs "evac use"
		Evacuate(Mid(Cmd, 5));
	}
	else if (Cmd ~= "lookevac")
	{
		// "@lookevac": the camera looks at the XCom evac zone for 6 s, as it does when a zone is called (for a @shot);
		// the step waits until it has arrived
		Zone = class'XComGameState_EvacZone'.static.GetEvacZone(eTeam_XCom);
		if (Zone == none)
		{
			`log("lookevac failed: no XCom evac zone",, 'CoopContent');
			return true;
		}
		LookAt = new class'X2Camera_LookAtLocationTimed';
		LookAt.LookAtDuration = 6.0f;
		LookAt.UseTether = false;
		LookAt.LookAtLocation = `XWORLD.GetPositionFromTileCoordinates(Zone.CenterLocation);
		`CAMERASTACK.AddCamera(LookAt);
		`log("lookevac at=" $ TileStr(Zone.CenterLocation),, 'CoopContent');
		class'CoopHarness'.static.EnsureSpawned(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).WaitCamera(LookAt, "the evac zone");
	}
	else if (Left(Cmd, 7) ~= "lookat ")
	{
		// "@lookat SPEC": the camera looks at the tile of the first unit matching SPEC for 6 s (for a @shot); the step
		// waits until it has arrived
		LookAtUnit(Mid(Cmd, 7));
	}
	else if (Left(Cmd, 7) ~= "pingat ")
	{
		// "@pingat SPEC": the ping of Alt + left click (CoopTacticalController.CoopPing) on the tile of the first unit
		// matching SPEC; the harness cannot move the mouse
		PingAt(Mid(Cmd, 7));
	}
	else if (Cmd ~= "shot")
	{
		// "@shot": a screenshot of this copy's screen (console "shot"; tests move it into the run folder), once the co-op
		// HUD has refreshed since the step began (CoopHarness.StartShot: its panels and the turn counter take a new state
		// at that refresh), with the script-warning screens (UIRedScreen: the lab starts the game without -noRedScreens)
		// closed first. Logs what the shot shows (LogDrawn), so a test checks it from the log. The game moves the first
		// red screen back on top of each screen pushed after it (UIScreenStack.ForceStackOrder), and that screen hides
		// (bHideOnLoseFocus); a second red screen stays where it was pushed, and the first one's hidden 2D movie and red
		// overlay stay until every red screen is closed. Closing them shows the screens again through Flash commands the
		// movie runs at its next update, and fades the main menu in (UIShell.OnReceiveFocus), so the shot waits a second
		// for them ('Shot' in CoopHarness.CheckWait): read in this frame, the clips are still the hidden ones the red
		// screen covered. A red screen the game posts in that second (a mission's first turn posts several) is closed
		// too, and the shot waits again; after 5 s it takes the shot as the screen is.
		class'CoopHarness'.static.EnsureSpawned(class'WorldInfo'.static.GetWorldInfo()).StartShot();
	}
	else if (Left(Cmd, 10) ~= "narrative ")
	{
		// "@narrative X2NarrativeMoments.Strategy.Central_Support_No_Supply_Income": the game plays that narrative
		// moment as an objective's narrative trigger does; a voice line shows the speaker's portrait (UINarrativeCommLink)
		PlayNarrative(Mid(Cmd, 10));
	}
	else if (Cmd ~= "objectives")
	{
		// "@objectives": every objective of the active mission and whether it is complete, on this machine
		LogObjectives();
	}
	else if (Left(Cmd, 10) ~= "unitcount ")
	{
		// "@unitcount TEMPLATE": living units of that template on this machine, per team
		LogUnitCount(name(Mid(Cmd, 10)));
	}
	else if (Left(Cmd, 10) ~= "listeners ")
	{
		// "@listeners SPEC": for each of that unit's abilities with an event-listener trigger (OverwatchShot listens
		// on ObjectMoved), is the listener registered on THIS machine; and the unit's reserved (overwatch) points
		LogUnitListeners(Mid(Cmd, 10));
	}
	else if (Left(Cmd, 6) ~= "shoot ")
	{
		// "@shoot SPEC": a unit matching SPEC that can take a standard shot at a unit fires at the first unit the game
		// offers as a target, as the HUD's fire button fires (the context marked as a player's input, normal validation
		// and hit roll); when none has a unit to shoot, the first one that can shoot fires at the first target (an object)
		Shoot(Mid(Cmd, 6));
	}
	else if (Cmd ~= "touchmesh")
	{
		TouchMesh();
	}
	else if (Left(Cmd, 7) ~= "ustate ")
	{
		// "@ustate ABILITY WHO": every unit as of the last frame in which WHO used ABILITY; the runner compares
		// these lines between machines (sameustate). ABILITY "*" = any; WHO = a player slot, "alien" or "any"
		Args = SplitString(Mid(Cmd, 7), " ", true);
		LogUnitStatesAfter(Args[0], Args[1]);
	}
	else if (Cmd ~= "winmission")
	{
		// "@winmission": host only. Mark every objective of this mission complete, then win (the EndBattle
		// cheat alone wins without them, so a story mission stays on the Geoscape)
		WinMission();
	}
	else if (Left(Cmd, 9) ~= "removemc ")
	{
		// "@removemc SPEC": end the mind control on that unit, as a cleanse would
		RemoveMindControl(Mid(Cmd, 9));
	}
	else if (Left(Cmd, 7) ~= "trysel ")
	{
		TrySelect(Mid(Cmd, 7));
	}
	else if (Left(Cmd, 13) ~= "clicksoldier ")
	{
		MouseOnUnit(Mid(Cmd, 13), true);
	}
	else if (Left(Cmd, 13) ~= "cyclesoldier ")
	{
		MouseOnUnit(Mid(Cmd, 13), false);
	}
	else if (Left(Cmd, 12) ~= "growhistory ")
	{
		// "@growhistory KB": host on the Avenger with no connection open. Adds frames of new ADVENT troopers with
		// their weapons, the kind of state objects every mission leaves in a campaign's history, until the
		// history this machine would send is at least KB kilobytes. The step waits until the history takes frames
		// (CoopHarness.GrowWhenLoaded)
		class'CoopHarness'.static.EnsureSpawned(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).StartWait('Grow', int(Mid(Cmd, 12)));
	}
	else
	{
		return false;
	}
	return true;
}

// "eTeam_XCom" rather than the enum's number
static function string TeamStr(ETeam Team)
{
	return string(GetEnum(Enum'ETeam', Team));
}

static function bool UnitMatches(XComGameState_Unit Unit, string Spec)
{
	if (!Unit.IsAlive() || Unit.bRemovedFromPlay || Unit.GetMyTemplate() == none || Unit.GetMyTemplate().bIsCosmetic)
	{
		return false;
	}
	if (Left(Spec, 5) ~= "unit:")
	{
		return Unit.ObjectID == int(Mid(Spec, 5));
	}
	if (Left(Spec, 9) ~= "template:")
	{
		return Unit.GetMyTemplateName() == name(Mid(Spec, 9));
	}
	if (Left(Spec, 9) ~= "ownerany:")
	{
		return Unit.IsSoldier() && class'CoopOwnership'.static.OwnerOf(Unit) == int(Mid(Spec, 9));
	}
	if (Left(Spec, 6) ~= "owner:")
	{
		// a soldier of that player still on the XCom side
		return Unit.IsSoldier() && Unit.GetTeam() == eTeam_XCom && !Unit.IsMindControlled()
			&& class'CoopOwnership'.static.OwnerOf(Unit) == int(Mid(Spec, 6));
	}
	if (Left(Spec, 9) ~= "noshadow:")
	{
		// a unit of SPEC without a Reaper's Shadow, whose attacks always break the squad's concealment
		return !Unit.bHasSuperConcealment && UnitMatches(Unit, Mid(Spec, 9));
	}
	if (Spec ~= "mc")
	{
		return Unit.IsMindControlled();
	}
	// a mind-controlled unit now on that side
	if (Spec ~= "mcxcom")
	{
		return Unit.IsMindControlled() && Unit.GetTeam() == eTeam_XCom;
	}
	if (Spec ~= "mcalien")
	{
		return Unit.IsMindControlled() && Unit.GetTeam() == eTeam_Alien;
	}
	if (Spec ~= "alien")
	{
		return Unit.GetTeam() == eTeam_Alien && !Unit.IsMindControlled() && !Unit.GetMyTemplate().bIsTurret;
	}
	if (Spec ~= "lost")
	{
		return Unit.GetTeam() == eTeam_TheLost;
	}
	if (Spec ~= "xcom")
	{
		return Unit.GetTeam() == eTeam_XCom && Unit.IsSoldier();
	}
	return false;
}

static function XComGameState_Unit FindUnit(string Spec)
{
	local XComGameState_Unit Unit, Newest, Farthest, Shooter, Spare;
	local string Inner;
	local vector Eye, Spot;
	local rotator EyeRotation;
	local Vector2D ScreenCoords;

	if (Left(Spec, 10) ~= "offscreen:")
	{
		Inner = Mid(Spec, 10);
		class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController().GetPlayerViewPoint(Eye, EyeRotation);
		foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
		{
			Spot = `XWORLD.GetPositionFromTileCoordinates(Unit.TileLocation);
			if (UnitMatches(Unit, Inner) && !class'UIUtilities'.static.IsOnScreen(Spot, ScreenCoords) && (Farthest == none
				|| VSize2D(Spot - Eye) > VSize2D(`XWORLD.GetPositionFromTileCoordinates(Farthest.TileLocation) - Eye)))
			{
				Farthest = Unit;
			}
		}
		return Farthest;
	}
	// "newest:TEMPLATE": the living unit of that template with the highest ObjectID, i.e. the one dropped last
	// (the same unit on every machine; "template:" finds the first, which may be a pod's far away). "newest:SPEC" with
	// a spec that has its own prefix ("newest:owner:1"): the matching unit with the highest ObjectID.
	if (Left(Spec, 7) ~= "newest:")
	{
		Inner = Mid(Spec, 7);
		if (InStr(Inner, ":") == INDEX_NONE)
		{
			Inner = "template:" $ Inner;
		}
		foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
		{
			if (UnitMatches(Unit, Inner) && (Newest == none || Unit.ObjectID > Newest.ObjectID))
			{
				Newest = Unit;
			}
		}
		return Newest;
	}
	// "exposed:SPEC": the first matching unit without concealment. A Reaper keeps its own concealment after the squad's
	// breaks, and no reaction fire targets a concealed unit (X2Condition_Visibility.bRequireGameplayVisible).
	if (Left(Spec, 8) ~= "exposed:")
	{
		Inner = Mid(Spec, 8);
		foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
		{
			if (UnitMatches(Unit, Inner) && !Unit.IsConcealed())
			{
				return Unit;
			}
		}
		return none;
	}
	// "shooter:SPEC" / "mover:SPEC": the matching unit with the highest ObjectID that can take a standard shot at a
	// target now / that can move now to another tile (squadmates can box a unit in: run
	// 20261202-085230-test_shared_turn-3opass6s)
	if (Left(Spec, 8) ~= "shooter:" || Left(Spec, 6) ~= "mover:")
	{
		Inner = Mid(Spec, InStr(Spec, ":") + 1);
		foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
		{
			if (UnitMatches(Unit, Inner) && (Newest == none || Unit.ObjectID > Newest.ObjectID)
				&& (Left(Spec, 6) ~= "mover:" ? (CanUse(Unit, 'StandardMove') && CanLeaveTile(Unit)) : CanUse(Unit, 'StandardShot')))
			{
				Newest = Unit;
			}
		}
		return Newest;
	}
	// "spare:SPEC": the matching unit with the lowest ObjectID that can move now to another tile, other than the one
	// "shooter:SPEC" finds, so the move leaves that player a shot: a soldier that moved twice has no action point left
	// for one (run 20261209-031130-test_shared_picker-hrrs3vjm: Ann's two 3-tile moves were of unit 409, her only
	// soldier with the Muton as a target, and her next @lookshot shooter:owner:0 found none)
	if (Left(Spec, 6) ~= "spare:")
	{
		Inner = Mid(Spec, 6);
		Shooter = FindUnit("shooter:" $ Inner);
		foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
		{
			if (UnitMatches(Unit, Inner) && (Shooter == none || Unit.ObjectID != Shooter.ObjectID)
				&& (Spare == none || Unit.ObjectID < Spare.ObjectID) && CanUse(Unit, 'StandardMove') && CanLeaveTile(Unit))
			{
				Spare = Unit;
			}
		}
		return Spare;
	}
	// "with:ABILITY:SPEC": the first matching unit that has that ability (a soldier whose utility slot took the item)
	if (Left(Spec, 5) ~= "with:" && InStr(Mid(Spec, 5), ":") != INDEX_NONE)
	{
		Inner = Mid(Spec, 5);
		foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
		{
			if (UnitMatches(Unit, Mid(Inner, InStr(Inner, ":") + 1)) && Unit.FindAbility(name(Left(Inner, InStr(Inner, ":")))).ObjectID > 0)
			{
				return Unit;
			}
		}
		return none;
	}
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (UnitMatches(Unit, Spec))
		{
			return Unit;
		}
	}
	return none;
}

// The unit can use that ability now; a standard shot also needs a target.
static function bool CanUse(XComGameState_Unit Unit, name AbilityName)
{
	local GameRulesCache_Unit Cache;
	local AvailableAction Action;
	local XComGameState_Ability Ability;

	if (!`TACTICALRULES.GetGameRulesCache_Unit(Unit.GetReference(), Cache))
	{
		return false;
	}
	foreach Cache.AvailableActions(Action)
	{
		Ability = XComGameState_Ability(`XCOMHISTORY.GetGameStateForObjectID(Action.AbilityObjectRef.ObjectID));
		if (Ability != none && Ability.GetMyTemplateName() == AbilityName && Action.AvailableCode == 'AA_Success'
			&& (AbilityName != 'StandardShot' || Action.AvailableTargets.Length > 0))
		{
			return true;
		}
	}
	return false;
}

// The unit can reach a tile other than its own.
static function bool CanLeaveTile(XComGameState_Unit Unit)
{
	local XGUnit Vis;
	local array<TTile> All;

	Vis = XGUnit(Unit.GetVisualizer());
	if (Vis == none)
	{
		return false;
	}
	Vis.m_kReachableTilesCache.UpdateTileCacheIfNeeded();
	Vis.m_kReachableTilesCache.GetAllPathableTiles(All);
	return All.Length > 1;
}

// "@trysel SPEC": can this machine select that unit now (the selection gate plus the game's own rules)?
static function TrySelect(string Spec)
{
	local XComGameState_Unit Unit;
	local XComTacticalController TC;

	Unit = FindUnit(Spec);
	TC = XComTacticalController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	if (Unit == none || TC == none)
	{
		`log("trysel" @ Spec @ "failed: unit=" $ (Unit != none) @ "controller=" $ (TC != none),, 'CoopContent');
		return;
	}
	`log("trysel" @ Spec @ "unit=" $ Unit.ObjectID @ "team=" $ TeamStr(Unit.GetTeam()) @ "owner=" $ class'CoopOwnership'.static.OwnerOf(Unit)
		@ "selected=" $ class'CoopHarness'.static.BoolStr(TC.Visualizer_SelectUnit(Unit)),, 'CoopContent');
}

// "@clicksoldier SPEC": a click on that unit (XComTacticalInput.ClickSoldier). "@cyclesoldier SPEC": Tab's cycling
// to the next unit (Visualizer_SelectNextUnit) while the mouse is on that unit. The harness cannot move the mouse, so
// the controller takes the unit as the one under it (CoopTacticalController.HarnessMouseUnit). The log names the
// selected unit afterwards and the player who moves it.
static function MouseOnUnit(string Spec, bool bClick)
{
	local XComGameState_Unit Unit, Active;
	local CoopTacticalController TC;
	local XGUnit Visualizer;
	local bool bSelected;

	Unit = FindUnit(Spec);
	TC = CoopTacticalController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	Visualizer = (Unit != none) ? XGUnit(Unit.GetVisualizer()) : none;
	if (Visualizer == none || TC == none)
	{
		`log((bClick ? "clicksoldier" : "cyclesoldier") @ Spec @ "failed: unit=" $ (Visualizer != none) @ "controller=" $ (TC != none),, 'CoopContent');
		return;
	}
	TC.HarnessMouseUnit = Unit.ObjectID;
	bSelected = bClick ? XComTacticalInput(TC.PlayerInput).ClickSoldier(IMouseInteractionInterface(Visualizer.GetPawn()))
		: TC.Visualizer_SelectNextUnit();
	TC.HarnessMouseUnit = 0;
	Active = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(TC.ControllingUnit.ObjectID));
	`log((bClick ? "clicksoldier" : "cyclesoldier") @ Spec @ "unit=" $ Unit.ObjectID @ "input=" $ TC.PlayerInput.GetStateName()
		@ "selected=" $ class'CoopHarness'.static.BoolStr(bSelected) @ "active=" $ TC.ControllingUnit.ObjectID
		@ "player=" $ (Active != none ? class'CoopSharedTurn'.static.ControllerOfUnit(Active) : -1),, 'CoopContent');
}

static function PlayNarrative(string MomentPath)
{
	local XComNarrativeMoment Moment;

	Moment = XComNarrativeMoment(`CONTENT.RequestGameArchetype(MomentPath));
	if (Moment == none || `PRESBASE == none)
	{
		`log("narrative" @ MomentPath @ "failed: moment=" $ (Moment != none),, 'CoopContent');
		return;
	}
	`log("narrative" @ MomentPath @ "queued=" $ class'CoopHarness'.static.BoolStr(`PRESBASE.UINarrative(Moment)),, 'CoopContent');
}

static function UseAbility(string SourceSpec, name AbilityName, string TargetSpec, optional int Contest = -1)
{
	local XComGameStateHistory History;
	local X2TacticalGameRuleset Rules;
	local X2AbilityTemplate Template;
	local XComGameState NewGameState;
	local XComGameState_Unit Source, Target;
	local XComGameState_Ability Ability;
	local XComGameStateContext_Ability Context;
	local array<int> NoTargets;
	local array<vector> Locations;
	local bool bSubmitted;

	History = `XCOMHISTORY;
	Rules = `TACTICALRULES;
	Source = FindUnit(SourceSpec);
	Target = FindUnit(TargetSpec);
	Template = class'X2AbilityTemplateManager'.static.GetAbilityTemplateManager().FindAbilityTemplate(AbilityName);
	if (Source == none || Target == none || Template == none || Rules == none)
	{
		`log("useability failed: source=" $ SourceSpec $ "/" $ (Source != none) @ "target=" $ TargetSpec $ "/" $ (Target != none)
			@ "ability=" $ AbilityName $ "/" $ (Template != none),, 'CoopContent');
		return;
	}
	if (Source.FindAbility(AbilityName).ObjectID <= 0)
	{
		NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop test: grant ability" @ AbilityName);
		Rules.InitAbilityForUnit(Template, XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Source.ObjectID)), NewGameState);
		Rules.SubmitGameState(NewGameState);
		Source = XComGameState_Unit(History.GetGameStateForObjectID(Source.ObjectID));
	}
	Ability = XComGameState_Ability(History.GetGameStateForObjectID(Source.FindAbility(AbilityName).ObjectID));
	if (Ability == none)
	{
		`log("useability failed: unit" @ Source.ObjectID @ "has no" @ AbilityName,, 'CoopContent');
		return;
	}
	NoTargets.Length = 0;
	Locations.AddItem(`XWORLD.GetPositionFromTileCoordinates(Target.TileLocation));
	Context = class'XComGameStateContext_Ability'.static.BuildContextFromAbility(Ability, Target.ObjectID, NoTargets, Locations);
	Context.bSkipValidation = true;
	Context.ResultContext.HitResult = eHit_Success;
	if (Contest >= 0)
	{
		Context.ResultContext.StatContestResult = Contest;
	}
	bSubmitted = Rules.SubmitGameStateContext(Context);
	`log("useability" @ AbilityName @ "source=" $ Source.ObjectID @ "(" $ TeamStr(Source.GetTeam()) $ ") target=" $ Target.ObjectID
		@ "(" $ TeamStr(Target.GetTeam()) @ "owner=" $ class'CoopOwnership'.static.OwnerOf(Target) $ ") submitted=" $ class'CoopHarness'.static.BoolStr(bSubmitted),, 'CoopContent');
}

static function DropUnitNearSquad(name Template, string TeamSpec, int Tiles, bool bScamper, bool bSeen, bool bHidden, string Reach,
	optional bool bNoShadow)
{
	local XComGameStateHistory History;
	local XComGameState_BattleData BattleData;
	local XComGameState_Player PlayerState;
	local XComTacticalCheatManager Cheats;
	local XComGameState_Unit Anchor, Dropped, Mover;
	local StateObjectReference Ref, NewUnit;
	local ETeam Team;
	local TTile Tile;
	local vector Position;
	local int PlayerIndex, TeamIndex, Try, Step, Ring, Index;
	local XComGameState_Unit Unit;
	local array<int> Players, Seeing, Shooting;
	local array<TTile> Path;
	local bool bPlaced, bFloor;
	local GameRulesCache_VisibilityInfo Info;
	local string Shots;
	local float SightRadius;
	local X2CharacterTemplate CharTemplate;
	local int Redrops;
	local string Why;
	local CoopHarness Harness;

	History = `XCOMHISTORY;
	Team = eTeam_Alien;
	if (TeamSpec ~= "lost")
	{
		Team = eTeam_TheLost;
	}
	else if (TeamSpec ~= "resistance")
	{
		Team = eTeam_Resistance;
	}
	else if (TeamSpec ~= "xcom")
	{
		Team = eTeam_XCom;    // a unit joining XCOM mid-mission, as a rescued soldier or VIP does
	}
	// DropUnitAt takes the index among the players in the turn order
	BattleData = XComGameState_BattleData(History.GetSingleGameStateObjectForClass(class'XComGameState_BattleData'));
	PlayerIndex = -1;
	TeamIndex = -1;
	foreach BattleData.PlayerTurnOrder(Ref)
	{
		PlayerState = XComGameState_Player(History.GetGameStateForObjectID(Ref.ObjectID));
		if (PlayerState != none)
		{
			PlayerIndex++;
			if (PlayerState.TeamFlag == Team)
			{
				TeamIndex = PlayerIndex;
				break;
			}
		}
	}
	Cheats = XComTacticalCheatManager(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController().CheatManager);
	Anchor = FindUnit("owner:0");
	if (Anchor == none)
	{
		Anchor = FindUnit("xcom");
	}
	CharTemplate = class'X2CharacterTemplateManager'.static.GetCharacterTemplateManager().FindCharacterTemplate(Template);
	if (Reach != "")
	{
		Mover = FindUnit(Reach);
		SightRadius = `METERSTOUNITS(CharTemplate.CharacterBaseStats[eStat_SightRadius]);
	}
	if (TeamIndex < 0 || Cheats == none || Anchor == none || (Reach != "" && (Mover == none || XGUnit(Mover.GetVisualizer()) == none)))
	{
		`log("dropunit failed: team=" $ TeamSpec @ "index=" $ TeamIndex @ "cheats=" $ (Cheats != none) @ "anchor=" $ (Anchor != none)
			@ "reach=" $ Reach $ "/" $ (Mover != none),, 'CoopContent');
		return;
	}
	for (Try = 0; Try < ((bSeen || bHidden) ? 24 * Tiles + 24 : 8) && !bPlaced; Try++)
	{
		Tile = Anchor.TileLocation;
		if (bSeen || bHidden)
		{
			// the tiles of the rings Tiles, Tiles + 1 and Tiles + 2 out from the anchor, one after another
			Ring = Tiles;
			Index = Try;
			while (Index >= 8 * Ring)
			{
				Index -= 8 * Ring;
				Ring++;
			}
			Step = Index % (2 * Ring) - Ring;
			switch (Index / (2 * Ring))
			{
				case 0:
					Tile.X += Ring;
					Tile.Y += Step;
					break;
				case 1:
					Tile.X -= Ring;
					Tile.Y -= Step;
					break;
				case 2:
					Tile.Y += Ring;
					Tile.X -= Step;
					break;
				default:
					Tile.Y -= Ring;
					Tile.X += Step;
			}
		}
		else
		{
			Tile.X += (Try % 2 == 0) ? Tiles + Try : -(Tiles + Try);
			Tile.Y += (Try % 4 < 2) ? Try : -Try;
		}
		Position = `XWORLD.GetPositionFromTileCoordinates(Tile);
		Position = `XWORLD.GetValidSpawnLocation(Position);
		if (bSeen || bHidden)
		{
			// the spawn location the world gives still lies about Ring out
			bFloor = `XWORLD.GetFloorTileForPosition(Position, Tile);
			if (bHidden && !bFloor)
			{
				// the unit lands on a tile the checks below never saw
				LeftOut(Tile, "no floor tile at the spawn location");
				continue;
			}
			if (Max(Abs(Tile.X - Anchor.TileLocation.X), Abs(Tile.Y - Anchor.TileLocation.Y)) < Ring - 1)
			{
				LeftOut(Tile, "the spawn location lies nearer than" @ (Ring - 1) @ "tiles out");
				continue;
			}
			if (bNoShadow && ConcealedNear(Position, CharTemplate))
			{
				LeftOut(Tile, "a concealed soldier stands in its detection radius");
				continue;
			}
		}
		if (bHidden)
		{
			// a unit that lands where XCom sees it, or where it sees XCom, reveals its group at once (XComSight). A
			// tile another unit stands on is left out: the second hidden pod of run
			// 20261208-183015-test_shared_alien_stream-igk37pnd landed on the first one's tile, which XCom saw, so both
			// revealed themselves in XCOM's turn instead of walking into sight in the aliens' turn.
			Why = XComSight(Tile, (CharTemplate != none) ? CharTemplate.UnitHeight : 1,
				(CharTemplate != none) ? CharTemplate.CharacterBaseStats[eStat_SightRadius] : 0.0f);
			if (Why == "" && UnitOn(Tile))
			{
				Why = "a unit stands on it";
			}
			if (Why != "")
			{
				LeftOut(Tile, Why);
				continue;
			}
		}
		if (bSeen)
		{
			// a tile another unit stands on is left out here too: two units on one tile cannot happen in play, and the
			// third trooper of test_shared_turn landed on the second's tile in each of 12 runs. With the pair on one tile
			// in run 20261210-083747-test_shared_turn-dgfzl0lf, the host's rules gave Bob's unit 438 a shot and Bob's
			// did not, so @lookshot shooter:owner:1 picked another soldier on each machine (cause not proven)
			if (UnitOn(Tile))
			{
				LeftOut(Tile, "a unit stands on it");
				continue;
			}
			// each player with a soldier here has one with a standard shot that sees the tile from its own tile, as the
			// game's sight counts it (bNoShadow: one without a Reaper's Shadow)
			Players.Length = 0;
			Seeing.Length = 0;
			foreach History.IterateByClassType(class'XComGameState_Unit', Unit)
			{
				if (!UnitMatches(Unit, "xcom") || class'CoopOwnership'.static.OwnerOf(Unit) < 0)
				{
					continue;
				}
				if (Players.Find(class'CoopOwnership'.static.OwnerOf(Unit)) == INDEX_NONE)
				{
					Players.AddItem(class'CoopOwnership'.static.OwnerOf(Unit));
				}
				if (!(bNoShadow && Unit.bHasSuperConcealment)
					&& Unit.FindAbility('StandardShot').ObjectID > 0 && `XWORLD.CanSeeTileToTile(Unit.TileLocation, Tile, Info)
					&& Info.bClearLOS && Info.bVisibleDefaultToDefault
					&& Info.DefaultTargetDist <= Square(`METERSTOUNITS(Unit.GetVisibilityRadius()))
					&& Seeing.Find(class'CoopOwnership'.static.OwnerOf(Unit)) == INDEX_NONE)
				{
					Seeing.AddItem(class'CoopOwnership'.static.OwnerOf(Unit));
				}
			}
			if (Seeing.Length == 0 || Seeing.Length < Players.Length)
			{
				LeftOut(Tile, "a soldier with a standard shot of players" @ class'CoopSharedTurn'.static.SlotList(Seeing)
					@ "only sees it, of players" @ class'CoopSharedTurn'.static.SlotList(Players));
				continue;
			}
		}
		if (Reach != "")
		{
			// the unit's group reveals itself when the mover steps where the unit sees it
			Path.Length = 0;
			class'CoopSharedSteps'.static.PathSeenFrom(Mover, XGUnit(Mover.GetVisualizer()), Tile, SightRadius, Path);
			if (Path.Length < 2)
			{
				LeftOut(Tile, "no tile unit" @ Mover.ObjectID @ "can move to lies in its sight");
				continue;
			}
		}
		// a unit dropped already moves on to the next tile
		if (NewUnit.ObjectID <= 0)
		{
			NewUnit = Cheats.DropUnitAt(Position, Template, TeamIndex, false, bScamper);
		}
		else
		{
			PlaceUnit(NewUnit.ObjectID, Tile);
		}
		bPlaced = NewUnit.ObjectID > 0;
		Dropped = XComGameState_Unit(History.GetGameStateForObjectID(NewUnit.ObjectID));
		if (bPlaced && bHidden && Dropped.TileLocation != Tile)
		{
			// the checks above judged another tile than the one the unit stands on
			`log("dropunit: unit" @ NewUnit.ObjectID @ "landed on tile" @ TileStr(Dropped.TileLocation) @ "for the checked tile"
				@ TileStr(Tile),, 'CoopContent');
		}
		if (bPlaced && bHidden && Redrops < HIDDEN_REDROPS && SeenOnLanding(Dropped, Why))
		{
			// the checks above missed the game's sight: run 20261209-021346-test_shared_picker-dfudzkh_ sighted the
			// trooper as it landed (alert level 0), and the move meant to reveal it later revealed nothing. The game's
			// own check decides; a redrop costs about 10 ms
			`log("dropunit: took back unit" @ NewUnit.ObjectID @ "seen as it landed on tile" @ TileStr(Dropped.TileLocation)
				$ ":" @ Why,, 'CoopContent');
			TakeBackUnit(NewUnit.ObjectID);
			NewUnit.ObjectID = 0;
			bPlaced = false;
			Redrops++;
		}
		if (bPlaced && bSeen)
		{
			// the sight above is the world's; the game's own targeting decides whether a soldier can shoot the unit
			Shooting = ShootingPlayers(NewUnit.ObjectID, Shots, bNoShadow);
			bPlaced = Shooting.Length >= Players.Length;
			if (!bPlaced)
			{
				`log("dropunit: unit" @ NewUnit.ObjectID @ "on tile" @ TileStr(XComGameState_Unit(History.GetGameStateForObjectID(NewUnit.ObjectID)).TileLocation)
					@ "is a target of players" @ class'CoopSharedTurn'.static.SlotList(Shooting) @ "only (unit:code/target" $ Shots $ ")",, 'CoopContent');
			}
		}
	}
	Dropped = XComGameState_Unit(History.GetGameStateForObjectID(NewUnit.ObjectID));
	`log("dropunit" @ Template @ "team=" $ ((Dropped != none) ? TeamStr(Dropped.GetTeam()) : "none") @ "unit=" $ NewUnit.ObjectID
		@ "group=" $ ((Dropped != none && Dropped.GetGroupMembership() != none) ? string(Dropped.GetGroupMembership().ObjectID) : "none")
		@ "scamper=" $ class'CoopHarness'.static.BoolStr(bScamper) @ "seen=" $ class'CoopHarness'.static.BoolStr(bSeen)
		@ "hidden=" $ class'CoopHarness'.static.BoolStr(bHidden) @ "noshadow=" $ class'CoopHarness'.static.BoolStr(bNoShadow)
		@ "tile=" $ ((Dropped != none) ? TileStr(Dropped.TileLocation) : "none") @ "redrops=" $ Redrops,, 'CoopContent');
	if (!bHidden)
	{
		return;
	}
	Why = "";
	if (Dropped == none)
	{
		Why = "no tile";
	}
	else if (SeenOnLanding(Dropped, Why))
	{
		// the game revealed the group as it landed: its reveal plays now, not when the pod walks into sight
		`log("dropunit: the hidden unit" @ Dropped.ObjectID @ "was seen as it landed:" @ Why,, 'CoopContent');
		Why = "seen on landing";
	}
	else
	{
		Why = "";
	}
	if (Why != "")
	{
		Harness = class'CoopHarness'.static.EnsureSpawned(class'WorldInfo'.static.GetWorldInfo());
		Harness.TestEvent("wait", class'CoopHarness'.static.JStr("wait", "DropHidden") $ "," $ class'CoopHarness'.static.JStr("result", Why));
	}
}

// DropUnitNearSquad ("hidden"): the game sighted Dropped: its group was marked sighted (a first sighting as it landed),
// it is alerted red, or an XCom unit sees it now. Why: what the game holds of it.
static function bool SeenOnLanding(XComGameState_Unit Dropped, out string Why)
{
	local XComGameState_AIGroup Group;
	local XComGameState_Unit Viewer;
	local array<StateObjectReference> Viewers;
	local StateObjectReference Ref;
	local string Seers;

	Group = Dropped.GetGroupMembership();
	class'X2TacticalVisibilityHelpers'.static.GetEnemyViewersOfTarget(Dropped.ObjectID, Viewers);
	foreach Viewers(Ref)
	{
		Viewer = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
		if (Viewer != none && Viewer.GetTeam() == eTeam_XCom)
		{
			Seers $= ((Seers != "") ? "," : "") $ Ref.ObjectID;
		}
	}
	Why = "sighted by unit" @ ((Group != none) ? Group.SightedByUnitID : 0) @ "alert level" @ int(Dropped.GetCurrentStat(eStat_AlertLevel))
		@ "seen now by units" @ ((Seers != "") ? Seers : "none");
	return (Group != none && Group.EverSightedByEnemy) || Dropped.GetCurrentStat(eStat_AlertLevel) >= `ALERT_LEVEL_RED || Seers != "";
}

// DropUnitNearSquad ("hidden"): a living unit stands on Tile.
static function bool UnitOn(TTile Tile)
{
	local XComGameState_Unit Unit;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (Unit.IsAlive() && !Unit.bRemovedFromPlay && Unit.TileLocation == Tile)
		{
			return true;
		}
	}
	return false;
}

// DropUnitNearSquad ("hidden"): why XCom would see a unit Height tiles tall standing on Tile, or such a unit with a sight
// radius of SightMeters would see XCom; "" when neither. A unit's sight takes each tile it fills
// (XComGameState_Unit.GetVisibilityLocation: its floor tile up to UnitHeight - 1), the viewer's as well as the target's:
// from a viewer's floor tile low cover blocks the line that the game draws over it from eye height (run
// 20261209-040636-test_shared_picker-hithiufv: four tiles the floor-tile traces passed were each seen by 4 to 6 soldiers
// as the trooper landed). In order: the visibility manager gives an XCom viewer one of its tiles (XComViewerOfTile; the
// world's traces alone missed XCom's sight in runs 20261202-130019-test_shared_camera-5z5dbggn and
// 20261208-183015-test_shared_alien_stream-igk37pnd); a trace between one of its tiles and one of an XCom unit's is
// clear in the larger sight radius of the two; the visibility manager's own query for a unit standing elsewhere
// (GetVisibilityInfoFromRemoteLocation, which the move preview's enemy list uses) gives a stand-in unit of that height on
// Tile a line to the XCom unit.
static function string XComSight(TTile Tile, int Height, float SightMeters)
{
	local XComGameState_Unit Unit, StandIn;
	local GameRulesCache_VisibilityInfo Info;
	local TTile Spot, Eye;
	local float Reach;
	local int Z, EyeZ, Viewer;

	Height = Max(Height, 1);
	Spot = Tile;
	for (Z = 0; Z < Height; Z++)
	{
		Spot.Z = Tile.Z + Z;
		Viewer = XComViewerOfTile(Spot);
		if (Viewer > 0)
		{
			return "the visibility manager gives unit" @ Viewer @ "its tile" @ TileStr(Spot);
		}
	}
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (Unit.GetTeam() != eTeam_XCom || !Unit.IsAlive() || Unit.bRemovedFromPlay)
		{
			continue;
		}
		// XCom seeing the unit sights its group; the unit seeing XCom alerts it
		Reach = Square(`METERSTOUNITS(FMax(Unit.GetVisibilityRadius(), SightMeters)));
		Eye = Unit.TileLocation;
		for (EyeZ = 0; EyeZ < Max(Unit.UnitHeight, 1); EyeZ++)
		{
			Eye.Z = Unit.TileLocation.Z + EyeZ;
			for (Z = 0; Z < Height; Z++)
			{
				Spot.Z = Tile.Z + Z;
				`XWORLD.CanSeeTileToTile(Eye, Spot, Info);
				if ((Info.bClearLOS || Info.bVisibleBasic) && Info.DefaultTargetDist <= Reach)
				{
					return "unit" @ Unit.ObjectID @ "has a line from" @ TileStr(Eye) @ "to" @ TileStr(Spot) @ TilesOut(Info);
				}
				`XWORLD.CanSeeTileToTile(Spot, Eye, Info);
				if ((Info.bClearLOS || Info.bVisibleBasic) && Info.DefaultTargetDist <= Reach)
				{
					return "a line from" @ TileStr(Spot) @ "reaches unit" @ Unit.ObjectID @ "at" @ TileStr(Eye) @ TilesOut(Info);
				}
			}
		}
		StandIn = StandInFor(Unit, Height);
		if (StandIn != none
			&& `TACTICALRULES.VisibilityMgr.GetVisibilityInfoFromRemoteLocation(StandIn.ObjectID, Tile, Unit.ObjectID, Info)
			&& (Info.bClearLOS || Info.bVisibleBasic) && Info.DefaultTargetDist <= Reach)
		{
			return "unit" @ StandIn.ObjectID @ "(" $ StandIn.UnitHeight @ "tiles tall) standing on it would see unit" @ Unit.ObjectID
				@ TilesOut(Info);
		}
	}
	return "";
}

// XComSight: a living unit other than Viewer to stand on a tile for the visibility manager, one tile wide and Height
// tiles tall when there is one, else the tallest one tile wide.
static function XComGameState_Unit StandInFor(XComGameState_Unit Viewer, int Height)
{
	local XComGameState_Unit Unit, Best;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (Unit.ObjectID == Viewer.ObjectID || !Unit.IsAlive() || Unit.bRemovedFromPlay || Unit.UnitSize > 1)
		{
			continue;
		}
		if (Best == none || (Best.UnitHeight != Height && (Unit.UnitHeight == Height || Unit.UnitHeight > Best.UnitHeight)))
		{
			Best = Unit;
		}
	}
	return Best;
}

// XComSight: the distance a visibility info gives, in tiles.
static function string TilesOut(GameRulesCache_VisibilityInfo Info)
{
	return "about" @ int(Sqrt(Info.DefaultTargetDist) / `TILESTOUNITS(1) + 0.5f) @ "tiles out";
}

// DropUnitNearSquad: a tile the drop does not take, and why.
static function LeftOut(TTile Tile, string Why)
{
	`log("dropunit: tile" @ TileStr(Tile) @ "left out:" @ Why,, 'CoopContent');
}

// DropUnitNearSquad ("hidden"): a dropped unit taken out of play on every machine (its model hides: XGUnit.SyncVisualizer).
static function TakeBackUnit(int UnitID)
{
	local CoopTestContext Context;
	local XComGameState NewGameState;
	local XComGameState_Unit Unit;

	Context = CoopTestContext(class'CoopTestContext'.static.CreateXComGameStateContext());
	Context.ChangeInfo = "Coop test: take back a dropped unit";
	Context.bSyncUnits = true;
	NewGameState = `XCOMHISTORY.CreateNewGameState(true, Context);
	Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', UnitID));
	Unit.RemoveUnitFromPlay();
	`TACTICALRULES.SubmitGameState(NewGameState);
}

// DropUnitNearSquad ("noshadow"): a concealed soldier stands within the dropped unit's detection radius of Spot (2D, a
// tile to spare): the unit would see it as it lands, and the squad's concealment would break. In run
// 20261208-011853-test_shared_kept_concealment-zo45tso9 a Muton (12 m) dropped 12 tiles out landed on 91,0,1, 6.4
// tiles (9.6 m) from Bob's concealed soldier on 87,5,1, and the concealment broke at the drop: Bob's attack later
// alerted it with no concealment to wait for.
static function bool ConcealedNear(vector Spot, X2CharacterTemplate CharTemplate)
{
	local XComGameState_Unit Unit;
	local float Radius;

	if (CharTemplate == none)
	{
		return false;
	}
	Radius = `METERSTOUNITS(CharTemplate.CharacterBaseStats[eStat_DetectionRadius]) + `TILESTOUNITS(1);
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (Unit.GetTeam() == eTeam_XCom && Unit.IsAlive() && !Unit.bRemovedFromPlay && Unit.IsConcealed()
			&& VSize2D(`XWORLD.GetPositionFromTileCoordinates(Unit.TileLocation) - Spot) <= Radius)
		{
			return true;
		}
	}
	return false;
}

// XComSight: the XCom unit (its ObjectID; 0 for none) that sees Tile as the visibility manager counts sight
// (X2TacticalVisibilityHelpers.CanSquadSeeLocation), the sight the game reveals a newly placed pod by.
static function int XComViewerOfTile(TTile Tile)
{
	local array<GameRulesCache_VisibilityInfo> Viewers;
	local GameRulesCache_VisibilityInfo Info;
	local XComGameState_Unit Viewer;

	`TACTICALRULES.VisibilityMgr.GetAllViewersOfLocation(Tile, Viewers, class'XComGameState_Unit');
	foreach Viewers(Info)
	{
		Viewer = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Info.SourceID));
		if (Info.bVisibleBasic && Viewer != none && Viewer.GetTeam() == eTeam_XCom && Viewer.IsAlive() && !Viewer.bRemovedFromPlay)
		{
			return Viewer.ObjectID;
		}
	}
	return 0;
}

// The players with a soldier whose standard shot the game offers at the target now; Shots lists each soldier's
// availability and whether the target is among its targets. bNoShadow: soldiers with a Reaper's Shadow do not count.
static function array<int> ShootingPlayers(int TargetID, out string Shots, optional bool bNoShadow)
{
	local XComGameState_Unit Unit;
	local XComGameState_Ability Ability;
	local GameRulesCache_Unit Cache;
	local AvailableAction Action;
	local array<int> Players;
	local bool bTarget;
	local int i;

	Shots = "";
	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (!UnitMatches(Unit, "xcom") || class'CoopOwnership'.static.OwnerOf(Unit) < 0 || (bNoShadow && Unit.bHasSuperConcealment)
			|| !`TACTICALRULES.GetGameRulesCache_Unit(Unit.GetReference(), Cache))
		{
			continue;
		}
		foreach Cache.AvailableActions(Action)
		{
			Ability = XComGameState_Ability(`XCOMHISTORY.GetGameStateForObjectID(Action.AbilityObjectRef.ObjectID));
			if (Ability == none || Ability.GetMyTemplateName() != 'StandardShot')
			{
				continue;
			}
			bTarget = false;
			for (i = 0; i < Action.AvailableTargets.Length; i++)
			{
				bTarget = bTarget || Action.AvailableTargets[i].PrimaryTarget.ObjectID == TargetID;
			}
			bTarget = bTarget && Action.AvailableCode == 'AA_Success';
			Shots $= " " $ Unit.ObjectID $ ":" $ Action.AvailableCode $ "/" $ class'CoopHarness'.static.BoolStr(bTarget);
			if (bTarget && Players.Find(class'CoopOwnership'.static.OwnerOf(Unit)) == INDEX_NONE)
			{
				Players.AddItem(class'CoopOwnership'.static.OwnerOf(Unit));
			}
		}
	}
	return Players;
}

// A harness move of a unit to a tile, shown on every machine (CoopTestContext.bSyncUnits).
static function PlaceUnit(int UnitID, TTile Tile)
{
	local CoopTestContext Context;
	local XComGameState NewGameState;
	local XComGameState_Unit Unit;

	Context = CoopTestContext(class'CoopTestContext'.static.CreateXComGameStateContext());
	Context.ChangeInfo = "Coop test: move a dropped unit";
	Context.bSyncUnits = true;
	NewGameState = `XCOMHISTORY.CreateNewGameState(true, Context);
	Unit = XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', UnitID));
	Unit.bRequiresVisibilityUpdate = true;
	Unit.SetVisibilityLocation(Tile);
	`TACTICALRULES.SubmitGameState(NewGameState);
}

// Every unit whose control matters: soldiers with an owner, and mind-controlled units.
static function LogUnitControl()
{
	local XComGameState_Unit Unit;
	local XComGameState_AIGroup Group;
	local int UnitOwner;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (!Unit.IsAlive())
		{
			continue;
		}
		UnitOwner = class'CoopOwnership'.static.OwnerOf(Unit);
		if (UnitOwner == class'CoopOwnership'.const.NO_OWNER && !Unit.IsMindControlled())
		{
			continue;
		}
		Group = Unit.GetGroupMembership();
		`log("control unit=" $ Unit.ObjectID @ "team=" $ TeamStr(Unit.GetTeam()) @ "owner=" $ UnitOwner
			@ "mc=" $ class'CoopHarness'.static.BoolStr(Unit.IsMindControlled())
			@ "group=" $ ((Group != none) ? string(Group.ObjectID) : "none")
			@ "groupTeam=" $ ((Group != none) ? string(Group.TeamName) : "none")
			@ "runBy=" $ ((Group != none) ? string(class'CoopTactical'.static.ControllerOfInitiative(Group)) : "none")
			@ "ap=" $ Unit.ActionPoints.Length @ "removed=" $ class'CoopHarness'.static.BoolStr(Unit.bRemovedFromPlay)
			@ "stunned=" $ class'CoopHarness'.static.BoolStr(Unit.IsStunned()) @ "stunAP=" $ Unit.StunnedActionPoints
			@ "dazed=" $ class'CoopHarness'.static.BoolStr(Unit.IsDazed())
			$ MindControlTicks(Unit),, 'CoopContent');
	}
}

// How many listeners of EventID belong to the object ObjectID, counted in the event manager's debug text
// (one line per listener; the text names the delegate object as "<Class>_<n>" and its ObjectID).
static function int CountListeners(name EventID, int ObjectID)
{
	local string Text, Needle;
	local int Count, At;

	Text = `XEVENTMGR.AllEventListenersToString(EventID, "XComGameState_Effect");
	Needle = "ObjectID=" $ ObjectID;
	At = InStr(Text, Needle);
	while (At != INDEX_NONE)
	{
		Count++;
		Text = Mid(Text, At + Len(Needle));
		At = InStr(Text, Needle);
	}
	if (Count == 0 && Len(Text) > 0)
	{
		`log("listeners" @ EventID @ "for" @ ObjectID @ "none found; debug text starts:" @ Left(Text, 300),, 'CoopContent');
	}
	return Count;
}

// A mind control's countdown: turns left, and the player whose turn begins tick it (X2Effect_MindControl:
// WatchRule = eGameRule_PlayerTurnBegin, for ApplyEffectParameters.PlayerStateObjectRef).
static function string MindControlTicks(XComGameState_Unit Unit)
{
	local XComGameState_Effect Effect;
	local XComGameState_Player TickPlayer;
	local Object EffectObj;

	Effect = Unit.GetUnitAffectedByEffectState(class'X2Effect_MindControl'.default.EffectName);
	if (Effect == none)
	{
		return "";
	}
	EffectObj = Effect;
	TickPlayer = XComGameState_Player(`XCOMHISTORY.GetGameStateForObjectID(Effect.ApplyEffectParameters.PlayerStateObjectRef.ObjectID));
	return " mcleft=" $ Effect.iTurnsRemaining @ "infinite=" $ class'CoopHarness'.static.BoolStr(Effect.GetX2Effect().bInfiniteDuration)
		@ "tickTeam=" $ ((TickPlayer != none) ? TeamStr(TickPlayer.GetTeam()) : "none")
		@ "tickTurns=" $ ((TickPlayer != none) ? TickPlayer.PlayerTurnCount : -1)
		@ "listening=" $ class'CoopHarness'.static.BoolStr(`XEVENTMGR.IsRegistered(EffectObj, 'PlayerTurnBegun', ELD_OnStateSubmitted, Effect.OnPlayerTurnTicked))
		@ "listeners=" $ CountListeners('PlayerTurnBegun', Effect.ObjectID);
}

// The single-player rule says a flanking shot gets the shooter's eStat_FlankingCritChance as crit bonus; with a
// co-op connection open the game would use MP_FLANKING_CRIT_BONUS instead (CoopToHitCalc_StandardAim puts the
// stat back). Finds a soldier of slot P and a visible alien in no cover (the base code's flank test), asks the
// ability's own to-hit calculation for the breakdown and logs the flank crit modifier next to the stat.
static function LogFlankShot(int Slot)
{
	local XComGameStateHistory History;
	local XComGameState_Unit Shooter, Target;
	local XComGameState_Ability Ability;
	local StateObjectReference AbilityRef;
	local GameRulesCache_VisibilityInfo VisInfo;
	local AvailableTarget Avail;
	local ShotBreakdown Breakdown;
	local X2AbilityToHitCalc HitCalc;
	local int i, Pairs, FlankCrit;
	local bool bHasFlankMod;

	History = `XCOMHISTORY;
	foreach History.IterateByClassType(class'XComGameState_Unit', Shooter)
	{
		if (!Shooter.IsAlive() || Shooter.bRemovedFromPlay || Shooter.GetTeam() != eTeam_XCom
			|| class'CoopOwnership'.static.OwnerOf(Shooter) != Slot || !Shooter.CanFlank())
		{
			continue;
		}
		AbilityRef = Shooter.FindAbility('StandardShot');
		Ability = XComGameState_Ability(History.GetGameStateForObjectID(AbilityRef.ObjectID));
		if (Ability == none)
		{
			continue;
		}
		foreach History.IterateByClassType(class'XComGameState_Unit', Target)
		{
			if (!Target.IsAlive() || Target.bRemovedFromPlay || Target.GetTeam() != eTeam_Alien || !Target.GetMyTemplate().bCanTakeCover)
			{
				continue;
			}
			if (!`TACTICALRULES.VisibilityMgr.GetVisibilityInfo(Shooter.ObjectID, Target.ObjectID, VisInfo) || !VisInfo.bVisibleGameplay)
			{
				continue;
			}
			Pairs++;
			if (VisInfo.TargetCover != CT_None)
			{
				continue;
			}
			Avail.PrimaryTarget = Target.GetReference();
			HitCalc = Ability.GetMyTemplate().AbilityToHitCalc;
			HitCalc.GetShotBreakdown(Ability, Avail, Breakdown);
			bHasFlankMod = false;
			FlankCrit = 0;
			for (i = 0; i < Breakdown.Modifiers.Length; i++)
			{
				if (Breakdown.Modifiers[i].ModType == eHit_Crit && Breakdown.Modifiers[i].Reason == class'XLocalizedData'.default.FlankingCritBonus)
				{
					bHasFlankMod = true;
					FlankCrit += Breakdown.Modifiers[i].Value;
				}
			}
			`log("shotinfo shooter=" $ Shooter.ObjectID @ "target=" $ Target.ObjectID @ "calc=" $ HitCalc.Class.Name
				@ "coopmp=" $ class'CoopHarness'.static.BoolStr(class'CoopRules'.static.CoopMP())
				@ "mpgame=" $ class'CoopHarness'.static.BoolStr(`XENGINE.IsMultiplayerGame())
				@ "hit=" $ Breakdown.FinalHitChance @ "crit=" $ Breakdown.ResultTable[eHit_Crit]
				@ "flankmod=" $ class'CoopHarness'.static.BoolStr(bHasFlankMod)
				@ "flankcrit=" $ FlankCrit @ "stat=" $ int(Shooter.GetCurrentStat(eStat_FlankingCritChance))
				@ "mpconst=" $ class'X2AbilityToHitCalc_StandardAim'.default.MP_FLANKING_CRIT_BONUS,, 'CoopContent');
			return;
		}
	}
	`log("shotinfo: no flanked target for slot" @ Slot @ "among" @ Pairs @ "visible pairs",, 'CoopContent');
}

// "owned P xcom=N alien=N": slot P's soldiers in play on the XCom side and on the alien side (mind-controlled).
// Lets a test see a timed mind control end without knowing which soldier was taken.
static function LogOwnedCount(int Slot)
{
	local XComGameState_Unit Unit;
	local int XCom, Alien;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (!Unit.IsAlive() || Unit.bRemovedFromPlay || Unit.GetGroupMembership() == none
			|| class'CoopOwnership'.static.OwnerOf(Unit) != Slot)
		{
			continue;
		}
		if (Unit.GetTeam() == eTeam_XCom)
		{
			XCom++;
		}
		else if (Unit.GetTeam() == eTeam_Alien)
		{
			Alien++;
		}
	}
	`log("owned" @ Slot @ "xcom=" $ XCom @ "alien=" $ Alien,, 'CoopContent');
}

static function LogStunnedCount(int Slot)
{
	local XComGameState_Unit Unit;
	local int Stunned, StunAP, Dazed;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (Unit.IsAlive() && !Unit.bRemovedFromPlay && class'CoopOwnership'.static.OwnerOf(Unit) == Slot)
		{
			if (Unit.IsStunned())
			{
				Stunned++;
			}
			if (Unit.IsDazed())
			{
				Dazed++;
			}
			if (Unit.IsStunned() || Unit.IsDazed())
			{
				StunAP += Unit.StunnedActionPoints;
			}
		}
	}
	`log("stunned" @ Slot @ "count=" $ Stunned @ "stunAP=" $ StunAP @ "dazed=" $ Dazed,, 'CoopContent');
}

static function MoveUnitToward(string Spec, string TargetSpec)
{
	local XComGameState_Unit Unit, Target;
	local XGUnit Vis;
	local array<TTile> Path;
	local int Pathable;

	Unit = FindUnit(Spec);
	Target = FindUnit(TargetSpec);
	Vis = (Unit != none) ? XGUnit(Unit.GetVisualizer()) : none;
	if (Vis == none || Target == none)
	{
		`log("moveto failed: unit=" $ Spec $ "/" $ (Unit != none) @ "target=" $ TargetSpec $ "/" $ (Target != none),, 'CoopContent');
		return;
	}
	Pathable = PathNear(Vis, Target, Path);
	SubmitMove(Unit, Vis, Path, Pathable);
}

// Path: a path of the unit to the reachable tile nearest Target, at least 2 tiles from it (empty when it can reach none).
// Returns the count of reachable tiles.
static function int PathNear(XGUnit Vis, XComGameState_Unit Target, out array<TTile> Path)
{
	local array<TTile> All;
	local TTile Best, T;
	local int Score, BestScore, Gap;
	local bool bFound;

	Vis.m_kReachableTilesCache.UpdateTileCacheIfNeeded();
	Vis.m_kReachableTilesCache.GetAllPathableTiles(All);
	BestScore = 1000000;
	foreach All(T)
	{
		Gap = Max(Abs(T.X - Target.TileLocation.X), Abs(T.Y - Target.TileLocation.Y));
		Score = Gap * 10 + Abs(T.Z - Target.TileLocation.Z);
		if (Gap >= 2 && Score < BestScore)
		{
			Best = T;
			BestScore = Score;
			bFound = true;
		}
	}
	if (bFound)
	{
		Vis.m_kReachableTilesCache.BuildPathToTile(Best, Path);
	}
	return All.Length;
}

static function SubmitMove(XComGameState_Unit Unit, XGUnit Vis, array<TTile> Path, int Pathable)
{
	local XComTacticalController TC;
	local bool bSubmitted;

	TC = XComTacticalController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	if (Path.Length < 2 || TC == none)
	{
		`log("move failed: unit=" $ Unit.ObjectID @ "no path (" $ Pathable @ "pathable tiles)",, 'CoopContent');
		return;
	}
	bSubmitted = TC.GameStateMoveUnitSingle(Vis, Path, true);
	`log("move unit=" $ Unit.ObjectID @ "owner=" $ class'CoopOwnership'.static.OwnerOf(Unit)
		@ "from=" $ TileStr(Unit.TileLocation) @ "to=" $ TileStr(Path[Path.Length - 1]) @ "steps=" $ Path.Length
		@ "submitted=" $ class'CoopHarness'.static.BoolStr(bSubmitted),, 'CoopContent');
}

static function MoveUnit(string Spec, int Tiles)
{
	local XComGameState_Unit Unit;
	local XGUnit Vis;
	local array<TTile> Path;
	local int Pathable;

	Unit = FindUnit(Spec);
	Vis = (Unit != none) ? XGUnit(Unit.GetVisualizer()) : none;
	if (Vis == none)
	{
		`log("move failed: unit=" $ Spec $ "/" $ (Unit != none) @ "visualizer=" $ (Vis != none),, 'CoopContent');
		return;
	}
	Pathable = PathOfLength(Unit, Vis, Tiles, Path);
	SubmitMove(Unit, Vis, Path, Pathable);
}

// Path: a path of the unit to a reachable tile about Tiles tiles away (empty when it can reach none). Returns the count of
// reachable tiles.
static function int PathOfLength(XComGameState_Unit Unit, XGUnit Vis, int Tiles, out array<TTile> Path)
{
	local array<TTile> All;
	local TTile From, Best, T;
	local int Score, BestScore;
	local bool bFound;

	From = Unit.TileLocation;
	Vis.m_kReachableTilesCache.UpdateTileCacheIfNeeded();
	Vis.m_kReachableTilesCache.GetAllPathableTiles(All);
	BestScore = 1000000;
	foreach All(T)
	{
		Score = Abs(Max(Abs(T.X - From.X), Abs(T.Y - From.Y)) - Tiles) * 10 + Abs(T.Z - From.Z);
		if (Score < BestScore && !(T.X == From.X && T.Y == From.Y && T.Z == From.Z))
		{
			Best = T;
			BestScore = Score;
			bFound = true;
		}
	}
	if (bFound)
	{
		Vis.m_kReachableTilesCache.BuildPathToTile(Best, Path);
	}
	return All.Length;
}

static function Shoot(string Spec)
{
	local XComGameStateHistory History;
	local XComGameState_Unit Unit, Target;
	local XComGameState_Ability Ability;
	local XComGameStateContext InputFrame;
	local GameRulesCache_Unit Cache;
	local AvailableAction Action;
	local string Seen;
	local bool bSubmitted;
	local int Pass, i, Index;

	History = `XCOMHISTORY;
	for (Pass = 0; Pass < 2; Pass++)
	{
		foreach History.IterateByClassType(class'XComGameState_Unit', Unit)
		{
			if (!UnitMatches(Unit, Spec) || !`TACTICALRULES.GetGameRulesCache_Unit(Unit.GetReference(), Cache))
			{
				continue;
			}
			foreach Cache.AvailableActions(Action)
			{
				Ability = XComGameState_Ability(History.GetGameStateForObjectID(Action.AbilityObjectRef.ObjectID));
				if (Ability == none || Ability.GetMyTemplateName() != 'StandardShot')
				{
					continue;
				}
				if (Pass == 0)
				{
					Seen $= " " $ Unit.ObjectID $ ":" $ Action.AvailableCode $ "/" $ Action.AvailableTargets.Length;
				}
				if (Action.AvailableCode != 'AA_Success' || Action.AvailableTargets.Length == 0)
				{
					continue;
				}
				// the first pass takes a unit target only
				Index = (Pass == 0) ? -1 : 0;
				for (i = 0; i < Action.AvailableTargets.Length && Index < 0; i++)
				{
					if (XComGameState_Unit(History.GetGameStateForObjectID(Action.AvailableTargets[i].PrimaryTarget.ObjectID)) != none)
					{
						Index = i;
					}
				}
				if (Index < 0)
				{
					continue;
				}
				Target = XComGameState_Unit(History.GetGameStateForObjectID(Action.AvailableTargets[Index].PrimaryTarget.ObjectID));
				// a player's input, as the HUD's confirm marks it (UITacticalHUD_AbilityContainer.ConfirmAbility) on the
				// ability's last frame and clears it after: the context BuildContextFromAbility makes takes the mark, and
				// the ruleset hands a marked context to the network manager, which keeps it while a connection is open
				// (CoopWorldCleanup)
				InputFrame = Ability.GetParentGameState().GetContext();
				InputFrame.SetSendGameState(true);
				bSubmitted = class'XComGameStateContext_Ability'.static.ActivateAbility(Action, Index);
				InputFrame.SetSendGameState(false);
				`log("shoot unit=" $ Unit.ObjectID @ "owner=" $ class'CoopOwnership'.static.OwnerOf(Unit)
					@ "target=" $ Action.AvailableTargets[Index].PrimaryTarget.ObjectID
					@ "(" $ ((Target != none) ? TeamStr(Target.GetTeam()) @ "hp=" $ Target.GetCurrentStat(eStat_HP) : "?") $ ")"
					@ "submitted=" $ class'CoopHarness'.static.BoolStr(bSubmitted),, 'CoopContent');
				return;
			}
		}
	}
	`log("shoot failed: no unit matching" @ Spec @ "can take a standard shot (unit:code/targets" $ Seen $ ")",, 'CoopContent');
}

// "@touchmesh": the newest context the network manager keeps (a shot of @shoot) gets a projectile touch of its target's
// mesh, the touch a shot records when its projectile's path crosses a unit (GetProjectileTouchEvents). A shot in the
// open records none, so a lab mission does not get the live game's reference by chance: on 2026-12-06 a kept shot's
// touch held XComAlienPawn_19's mesh, and that kept the mission map past the load (CoopWorldCleanup).
static function TouchMesh()
{
	local XComGameStateNetworkManager NetMgr;
	local XComGameStateContext_Ability Context;
	local XGUnit Target;
	local ProjectileTouchEvent Touch;

	NetMgr = `XCOMNETMANAGER;
	if (NetMgr.ContextHistory.Length > 0)
	{
		Context = XComGameStateContext_Ability(NetMgr.ContextHistory[NetMgr.ContextHistory.Length - 1].ContextRef);
	}
	if (Context != none)
	{
		Target = XGUnit(`XCOMHISTORY.GetVisualizer(Context.InputContext.PrimaryTarget.ObjectID));
	}
	if (Target == none || Target.GetPawn() == none)
	{
		`log("touchmesh: the network manager keeps no shot at a unit (" $ NetMgr.ContextHistory.Length @ "kept contexts)",, 'CoopContent');
		return;
	}
	Touch.bEntry = true;
	Touch.HitLocation = Target.GetPawn().Location;
	Touch.TraceInfo.HitComponent = Target.GetPawn().Mesh;
	Context.InputContext.ProjectileEvents.AddItem(Touch);
	`log("touchmesh: kept context" @ PathName(Context) @ "holds" @ PathName(Touch.TraceInfo.HitComponent),, 'CoopContent');
}

static function InteractWithObjective(name AbilityName, string Spec)
{
	local XComGameStateHistory History;
	local XComGameState_ObjectiveInfo Info;
	local XComGameState_InteractiveObject Target;
	local XComGameState_Unit Unit;
	local XComGameState_Ability Ability;
	local XComGameStateContext_Ability Context;
	local array<int> NoTargets;
	local array<vector> Locations;
	local bool bSubmitted;

	History = `XCOMHISTORY;
	foreach History.IterateByClassType(class'XComGameState_ObjectiveInfo', Info)
	{
		Target = XComGameState_InteractiveObject(Info.FindComponentObject(class'XComGameState_InteractiveObject', true));
		if (Target != none)
		{
			break;
		}
	}
	foreach History.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (UnitMatches(Unit, Spec) && Unit.FindAbility(AbilityName).ObjectID > 0)
		{
			Ability = XComGameState_Ability(History.GetGameStateForObjectID(Unit.FindAbility(AbilityName).ObjectID));
			break;
		}
	}
	if (Target == none || Ability == none)
	{
		`log("interact failed: objective object=" $ (Target != none) @ "unit with" @ AbilityName @ "matching" @ Spec $ "=" $ (Ability != none),, 'CoopContent');
		return;
	}
	Locations.AddItem(`XWORLD.GetPositionFromTileCoordinates(Target.TileLocation));
	Context = class'XComGameStateContext_Ability'.static.BuildContextFromAbility(Ability, Target.ObjectID, NoTargets, Locations);
	Context.bSkipValidation = true;
	Context.ResultContext.HitResult = eHit_Success;
	bSubmitted = `TACTICALRULES.SubmitGameStateContext(Context);
	`log("interact" @ AbilityName @ "unit=" $ Ability.OwnerStateObject.ObjectID @ "owner=" $ class'CoopOwnership'.static.OwnerOf(XComGameState_Unit(History.GetGameStateForObjectID(Ability.OwnerStateObject.ObjectID)))
		@ "object=" $ Target.ObjectID @ "submitted=" $ class'CoopHarness'.static.BoolStr(bSubmitted),, 'CoopContent');
}

static function GoToObjective(string Spec)
{
	local XComGameStateHistory History;
	local XComGameState_ObjectiveInfo Info;
	local XComGameState_InteractiveObject Obj, Goal;
	local XComGameState_Unit Unit, Mover;
	local XComGameState_Ability Ability;
	local GameRulesCache_Unit Cache;
	local AvailableAction Action;
	local XGUnit Vis;
	local array<int> ObjIDs;
	local array<TTile> All, Path, Sides;
	local TTile Best, T;
	local int i, Score, BestScore, Gap, MoverGap;
	local bool bFound, bSubmitted;
	local string Seen;

	History = `XCOMHISTORY;
	foreach History.IterateByClassType(class'XComGameState_ObjectiveInfo', Info)
	{
		Obj = XComGameState_InteractiveObject(Info.FindComponentObject(class'XComGameState_InteractiveObject', true));
		if (Obj != none)
		{
			// the component lookup can return an older state of the object; use the newest
			Obj = XComGameState_InteractiveObject(History.GetGameStateForObjectID(Obj.ObjectID));
		}
		if (Obj != none && !Obj.bHasBeenHacked && !(Obj.MaxInteractionCount >= 0 && Obj.InteractionCount >= Obj.MaxInteractionCount)
			&& ObjIDs.Find(Obj.ObjectID) == INDEX_NONE)
		{
			ObjIDs.AddItem(Obj.ObjectID);
			if (Goal == none)
			{
				Goal = Obj;
			}
		}
	}
	if (Goal == none)
	{
		`log("goobj: no unhacked or unused objective object",, 'CoopContent');
		return;
	}
	MoverGap = 1000000;
	foreach History.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (!UnitMatches(Unit, Spec) || !`TACTICALRULES.GetGameRulesCache_Unit(Unit.GetReference(), Cache))
		{
			continue;
		}
		foreach Cache.AvailableActions(Action)
		{
			for (i = 0; i < Action.AvailableTargets.Length; i++)
			{
				if (ObjIDs.Find(Action.AvailableTargets[i].PrimaryTarget.ObjectID) == INDEX_NONE)
				{
					continue;
				}
				Ability = XComGameState_Ability(History.GetGameStateForObjectID(Action.AbilityObjectRef.ObjectID));
				Seen $= " " $ Unit.ObjectID $ ":" $ ((Ability != none) ? string(Ability.GetMyTemplateName()) : "?") $ ":" $ Action.AvailableCode;
				// skip what the HUD never shows (FinalizeHack/CancelHack: the hacking screen fires those)
				if (Ability == none || Action.AvailableCode != 'AA_Success' || Ability.GetMyTemplate() == none
					|| Ability.GetMyTemplate().eAbilityIconBehaviorHUD == eAbilityIconBehavior_NeverShow)
				{
					continue;
				}
				bSubmitted = class'XComGameStateContext_Ability'.static.ActivateAbility(Action, i);
				`log("goobj use" @ Ability.GetMyTemplateName() @ "unit=" $ Unit.ObjectID @ "owner=" $ class'CoopOwnership'.static.OwnerOf(Unit)
					@ "object=" $ Action.AvailableTargets[i].PrimaryTarget.ObjectID @ "submitted=" $ class'CoopHarness'.static.BoolStr(bSubmitted),, 'CoopContent');
				return;
			}
		}
		Gap = Max(Abs(Unit.TileLocation.X - Goal.TileLocation.X), Abs(Unit.TileLocation.Y - Goal.TileLocation.Y));
		if (Unit.NumActionPoints() > 0 && Gap < MoverGap)
		{
			Mover = Unit;
			MoverGap = Gap;
		}
	}
	Vis = (Mover != none) ? XGUnit(Mover.GetVisualizer()) : none;
	if (Vis == none)
	{
		`log("goobj: no unit matching" @ Spec @ "with action points (object=" $ Goal.ObjectID @ "offered:" $ Seen $ ")",, 'CoopContent');
		return;
	}
	Vis.m_kReachableTilesCache.UpdateTileCacheIfNeeded();
	Vis.m_kReachableTilesCache.GetAllPathableTiles(All);
	BestScore = (MoverGap + Abs(Mover.TileLocation.Z - Goal.TileLocation.Z)) * 10;
	if (MoverGap <= 1)
	{
		// next to it but not offered the interaction: it works only from some sides; try another side
		foreach All(T)
		{
			if (Max(Abs(T.X - Goal.TileLocation.X), Abs(T.Y - Goal.TileLocation.Y)) == 1 && Abs(T.Z - Goal.TileLocation.Z) <= 1
				&& !(T.X == Mover.TileLocation.X && T.Y == Mover.TileLocation.Y && T.Z == Mover.TileLocation.Z))
			{
				Sides.AddItem(T);
			}
		}
		if (Sides.Length > 0)
		{
			Best = Sides[Rand(Sides.Length)];
			bFound = true;
		}
	}
	else
	{
		foreach All(T)
		{
			Gap = Max(Abs(T.X - Goal.TileLocation.X), Abs(T.Y - Goal.TileLocation.Y));
			Score = (Gap + Abs(T.Z - Goal.TileLocation.Z)) * 10 + Abs(T.Z - Goal.TileLocation.Z);
			if (Gap >= 1 && Score < BestScore)
			{
				Best = T;
				BestScore = Score;
				bFound = true;
			}
		}
	}
	`log("goobj walk unit=" $ Mover.ObjectID @ "object=" $ Goal.ObjectID @ "at=" $ TileStr(Goal.TileLocation) @ "gap=" $ MoverGap
		@ "best=" $ (bFound ? TileStr(Best) : "none") @ "offered:" $ Seen,, 'CoopContent');
	if (bFound)
	{
		Vis.m_kReachableTilesCache.BuildPathToTile(Best, Path);
		SubmitMove(Mover, Vis, Path, All.Length);
	}
}

// What a screenshot shows: each screen of the 2D movie (the stack's and those loaded beside it, CoopHUDScreen), of the
// 3D movie (the Avenger's Armory and list screens; read only while a screen of the stack sits in it, since
// Get3DMovie makes the movie) and of the modal movie (CoopLoadingScreen on the main menu), shown or hidden, a line
// for each shown one ("shot: shown CoopLoadingScreen in the modal movie"), each co-op text and button label drawn
// ("shot: drawn CoopStatusText on UIFinalShell: ..."), the dialog a dialog box shows (DialogTitle, DialogText), each
// map ping's label on screen ("shot: drawn CoopPing on UIWorldMessageMgr: Bob colour=53B45E": a world message the
// manager keeps active and shown, and the widget colour it draws in), the rest of each ping's mark (CoopPingMark):
// whether its tile is on screen ("shot: ping spot on screen=true: Bob"), its marker if the renderer drew it in the last 0.3 s
// ("shot: drawn CoopPingMarker on the map: Bob") and each arrow of the mission HUD's shown arrows that points at a mark
// ("shot: drawn CoopPingArrow on UISpecialMissionHUD: Bob") or at an actor gone since ("...: (no target)"), and
// the mission HUD's own parts drawn (LogDrawnTacticalHUD), the turn counter ("shot: drawn CoopTurnCounter on
// UISpecialMissionHUD: BOB'S TURN / You watch / 2") and each banner of the game's notices drawn (LogDrawnNotices).
static function LogDrawn()
{
	local XComPresentationLayerBase Pres;
	local UIScreen Screen;
	local UIText T;
	local UIButton B;
	local TDialogueBoxData Dialog;
	local UIWorldMessageMgr Mgr;
	local CoopPingMark Mark;
	local UISpecialMissionHUD_Arrows Arrows;
	local UISpecialMissionHUD_Arrows.T3DArrow Arrow;
	local Vector2D ScreenCoords;
	local string Line, Text;
	local int i;

	Pres = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres;
	Line = ScreensOf(Pres.Get2DMovie(), "2D");
	if (Pres.GetModalMovie() != none)
	{
		Line @= "| modal:" $ ScreensOf(Pres.GetModalMovie(), "modal");
	}
	foreach Pres.ScreenStack.Screens(Screen)
	{
		if (UIMovie_3D(Screen.Movie) != none)
		{
			Line @= "| 3D:" $ ScreensOf(Screen.Movie, "3D");
			break;
		}
	}
	`log("shot: screens" $ Line @ "| cinematic=" $ class'CoopHarness'.static.BoolStr(Pres.ScreenStack.bCinematicMode),, 'CoopContent');
	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'UIText', T)
	{
		Text = PlainText(T.HtmlText);
		if (Left(string(T.MCName), 4) == "Coop" && Text != "" && Drawn(T))
		{
			LogText(T.MCName, T.Screen, Text);
		}
	}
	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'UIButton', B)
	{
		if (Left(string(B.MCName), 4) == "Coop" && B.Text != "" && Drawn(B))
		{
			LogText(B.MCName, B.Screen, PlainText(B.Text));
		}
	}
	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'UIScreen', Screen)
	{
		if (UIDialogueBox(Screen) != none && UIDialogueBox(Screen).GetTopDialogBoxData(Dialog) && Drawn(Screen))
		{
			LogText('DialogTitle', Screen, Dialog.strTitle);
			LogText('DialogText', Screen, Repl(Dialog.strText, "\n", " / "));
		}
	}
	Mgr = Pres.GetWorldMessenger();
	if (Mgr != none && Drawn(Mgr))
	{
		foreach Mgr.m_arrActiveMessages(i)
		{
			if (Left(Mgr.m_arrMsgs[i].m_sId, 8) == "CoopPing" && Mgr.m_arrMsgs[i].m_bVisible)
			{
				LogText('CoopPing', Mgr, PlainText(Mgr.m_arrMsgs[i].m_txtMsg) @ "colour="
					$ Caps(class'UIUtilities_Colors'.static.ConvertWidgetColorToHTML(EWidgetColor(Mgr.m_arrMsgs[i].m_eColor))));
			}
		}
	}
	foreach class'WorldInfo'.static.GetWorldInfo().DynamicActors(class'CoopPingMark', Mark)
	{
		`log("shot: ping spot on screen=" $ class'CoopHarness'.static.BoolStr(class'UIUtilities'.static.IsOnScreen(Mark.Location,
			ScreenCoords)) $ ":" @ Mark.Text,, 'CoopContent');
		if (Mark.Marker.StaticMesh != none && Mark.WorldInfo.TimeSeconds - Mark.Marker.LastRenderTime < 0.3f)
		{
			`log("shot: drawn CoopPingMarker on the map:" @ Mark.Text,, 'CoopContent');
		}
	}
	Arrows = class'CoopPingMark'.static.HUDArrows();
	if (Arrows != none && Drawn(Arrows))
	{
		foreach Arrows.arr3DArrows(Arrow)
		{
			Mark = CoopPingMark(Arrow.kActor);
			if (Mark != none)
			{
				LogText('CoopPingArrow', Arrows.Screen, Mark.Text);
			}
			else if (Arrow.kActor == none && IsZero(Arrow.loc))
			{
				LogText('CoopPingArrow', Arrows.Screen, "(no target)");
			}
		}
	}
	LogDrawnControls();
	LogDrawnPlayers();
	LogDrawnSelection();
	LogDrawnRoom();
	LogDrawnTacticalHUD();
	LogDrawnCounter();
	LogDrawnNotices();
	class'CoopPresenceView'.static.LogDrawn();
	class'CoopKeptOrderView'.static.LogDrawn();
	LogBoxes();
}

// The second counter of the mission HUD, the turn counter (CoopTurnCounter): "label / line / dial". The counter's own
// script copy of its texts; what the Flash clip shows is the shot's to prove. And the turn banner, the game's turn overlay
// bar (CoopTurnBannerPanel): "shot: drawn CoopTurnBannerText on UITurnOverlay: YOUR TURN".
static function LogDrawnCounter()
{
	local UISpecialMissionHUD_TurnCounter Counter;
	local XComPresentationLayer Pres;
	local CoopTurnBannerPanel Banner;

	Pres = XComPresentationLayer(class'CoopAvengerFeed'.static.LocalPres());
	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'CoopTurnBannerPanel', Banner)
	{
		if (Banner.BannerShown != "" && Pres != none && Pres.m_kTurnOverlay != none)
		{
			LogText('CoopTurnBannerText', Pres.m_kTurnOverlay, Banner.BannerShown);
		}
	}

	Counter = class'CoopTurnCounter'.static.Widget();
	if (Counter != none && Drawn(Counter))
	{
		LogText('CoopTurnCounter', Counter.Screen, class'CoopTurnCounter'.static.Describe(Counter.m_sLabel, Counter.m_sSubLabel,
			Counter.m_sCounter));
	}
}

// @waittoast: every banner of the game's notices is drawn as LogDrawnNotices reads it; true while the notices themselves
// are not drawn (a toast then waits in the queue or shows in the box).
static function bool NoticesDrawn()
{
	local XComPresentationLayerBase Pres;
	local UIEventNotices Notices;
	local int i;

	Pres = class'CoopAvengerFeed'.static.LocalPres();
	Notices = Pres != none ? Pres.m_kEventNotices : none;
	if (Notices == none || !Notices.bIsInited || !Drawn(Notices))
	{
		return true;
	}
	for (i = 0; i < Notices.Notices.Length; i++)
	{
		if (Notices.Notices[i].bIsBanner && (Notices.Notices[i].ListItem == none || !Drawn(Notices.Notices[i].ListItem)))
		{
			return false;
		}
	}
	return true;
}

// Each banner of the game's notices drawn ("shot: drawn EventNotice on UIEventNotices: Kim equipped ..."): the Avenger
// feed (CoopAvengerFeed.ShowWaiting) shows there.
static function LogDrawnNotices()
{
	local XComPresentationLayerBase Pres;
	local UIEventNotices Notices;
	local int i;

	Pres = class'CoopAvengerFeed'.static.LocalPres();
	Notices = Pres != none ? Pres.m_kEventNotices : none;
	if (Notices == none || !Notices.bIsInited || !Drawn(Notices))
	{
		return;
	}
	for (i = 0; i < Notices.Notices.Length; i++)
	{
		if (Notices.Notices[i].bIsBanner && Notices.Notices[i].ListItem != none && Drawn(Notices.Notices[i].ListItem))
		{
			LogText('EventNotice', Notices, Notices.Notices[i].DisplayString @ Notices.Notices[i].Label);
		}
	}
}

// The mission HUD's parts a screenshot shows: the objective list ("shot: drawn Objectives on UITacticalHUD: 3 lines"),
// the soldier panel (SoldierInfo: the active soldier's name), its weapon (Weapon) and its perks (Perks).
static function LogDrawnTacticalHUD()
{
	local XComTacticalController Controller;
	local UITacticalHUD HUD;
	local XComGameState_Unit Unit;
	local XComGameState_Item Weapon;

	Controller = XComTacticalController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	HUD = Controller != none ? XComPresentationLayer(Controller.Pres).GetTacticalHUD() : none;
	if (HUD == none || !HUD.bIsInited)
	{
		return;
	}
	if (Controller.GetActiveUnit() != none)
	{
		Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Controller.GetActiveUnit().ObjectID));
		Weapon = Unit != none ? Unit.GetPrimaryWeapon() : none;
	}
	if (Drawn(HUD.m_kObjectivesControl))
	{
		LogHUDPart("Objectives", HUD, HUD.m_kObjectivesControl.Items.Length @ "lines");
	}
	if (Drawn(HUD.m_kStatsContainer))
	{
		LogHUDPart("SoldierInfo", HUD, Unit != none ? Unit.GetFullName() : "(no soldier)");
	}
	if (Drawn(HUD.m_kInventory))
	{
		LogHUDPart("Weapon", HUD, Weapon != none ? Weapon.GetMyTemplate().GetItemFriendlyName(Weapon.ObjectID) : "(no weapon)");
	}
	if (Drawn(HUD.m_kPerks))
	{
		LogHUDPart("Perks", HUD, Unit != none ? Unit.GetFullName() : "(no soldier)");
	}
}

// LogText's line, with the part's name as a string: a name logs in the case the name table first saw it, and the
// soldier panel's clip name 'soldierInfo' makes 'SoldierInfo' log as "soldierInfo".
static function LogHUDPart(string Part, UIScreen Screen, string Text)
{
	`log("shot: drawn" @ Part @ "on" @ Screen.Class.Name $ ":" @ Text,, 'CoopContent');
}

// More of what a screenshot shows: each co-op panel title drawn (UIX2PanelHeader: "title / label"), each co-op progress
// bar drawn (CoopLoadingProgress: "25%"), the open text
// input dialog's title and the text it opened with (InputTitle, InputText), each disabled list item drawn
// (DisabledItem: "shot: drawn DisabledItem on UIPauseMenu: Load Game"), each item the mod added to a game's list
// (CoopPauseItem: "shot: drawn CoopPauseItem on UIPauseMenu: Co-op"), each co-op list row with a name of its own
// (CoopLobbyPlayer0: "shot: drawn CoopLobbyPlayer0 on CoopLobbyScreen: HOST Ann (you) | hosting"), whether the follow bar's text and buttons
// fit its box (CoopFollowBarFit: "fits", CoopFollowBar.FitText), each owner strip of Squad Select
// (CoopSlotOwner: "shot: drawn CoopSlotOwner1 on UISquadSelect: < ANN >")
// and where the toast's box is on the main menu (CoopToastBox: "UI y 190 to 240,
// x -320 to 320 of the centre", CoopToastPanel.BoxText; the Avenger and missions show toasts as notices).
static function LogDrawnControls()
{
	local UIX2PanelHeader Header;
	local UIProgressBar Meter;
	local UIInputDialogue Input;
	local UIListItemString Item;
	local CoopListRow Row;
	local CoopFollowBar Bar;
	local CoopSlotOwner Strip;
	local CoopHUDScreen HUD;

	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'UIX2PanelHeader', Header)
	{
		if (Left(string(Header.MCName), 4) == "Coop" && Drawn(Header))
		{
			LogText(Header.MCName, Header.Screen, Header.title $ (Header.label != "" ? " / " $ Header.label : ""));
		}
	}
	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'CoopListRow', Row)
	{
		// a row the code gave no name is named for its class and number (UIPanel.InitPanel): the co-op panel's action
		// rows, which LogDrawnPlayers logs
		if (Left(string(Row.MCName), 4) == "Coop" && Row.MCName != Row.Name && Drawn(Row))
		{
			LogText(Row.MCName, Row.Screen, PlainText(Row.Describe()));
		}
	}
	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'UIProgressBar', Meter)
	{
		if (Left(string(Meter.MCName), 4) == "Coop" && Drawn(Meter))
		{
			LogText(Meter.MCName, Meter.Screen, int(Meter.Percent * 100.0) $ "%");
		}
	}
	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'UIInputDialogue', Input)
	{
		if (Drawn(Input))
		{
			LogText('InputTitle', Input, Input.m_kData.strTitle);
			LogText('InputText', Input, Input.m_kData.strInputBoxText);
		}
	}
	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'UIListItemString', Item)
	{
		if (Item.bDisabled && Drawn(Item))
		{
			LogText('DisabledItem', Item.Screen, PlainText(Item.Text));
		}
		else if (Left(string(Item.MCName), 4) == "Coop" && Drawn(Item))
		{
			LogText(Item.MCName, Item.Screen, PlainText(Item.Text));
		}
	}
	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'CoopFollowBar', Bar)
	{
		if (Drawn(Bar))
		{
			LogText('CoopFollowBarFit', Bar.Screen, Bar.FitText());
		}
	}
	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'CoopSlotOwner', Strip)
	{
		if (Drawn(Strip.NameText))
		{
			LogText(Strip.MCName, Strip.Screen, PlainText(Strip.Describe()));
		}
	}
	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'CoopHUDScreen', HUD)
	{
		if (Drawn(HUD.Toast.Text))
		{
			LogText('CoopToastBox', HUD, HUD.Toast.BoxText());
		}
	}
	class'CoopGuestSquadSelect'.static.LogDrawn();
}

// The rows of the open co-op panel (the model's text; the picture proves the drawing): a player's "tag name / state or
// activity" (CoopPlayerRow), an action's "what it does / its button" (CoopPanelAction), and the selected row's action
// (CoopPanelSelected: "shot: drawn CoopPanelSelected on CoopHUDScreen: ask").
static function LogDrawnPlayers()
{
	local CoopPlayersPanel Panel;
	local int i;

	Panel = class'CoopPlayersPanel'.static.Find(class'WorldInfo'.static.GetWorldInfo());
	if (Panel == none || !Panel.bOpen || !Drawn(Panel.List))
	{
		return;
	}
	for (i = 0; i < Panel.Model.Length; i++)
	{
		if (Panel.Model[i].Action == '')
		{
			LogText('CoopPlayerRow', Panel.Screen, PlainText(Panel.Model[i].Desc) $ " / " $ PlainText(Panel.Model[i].Value));
		}
		else
		{
			LogText('CoopPanelAction', Panel.Screen, PlainText(Panel.Model[i].Desc));
		}
	}
	if (Panel.Selected >= 0 && Panel.Selected < Panel.Model.Length)
	{
		LogText('CoopPanelSelected', Panel.Screen, string(Panel.Model[Panel.Selected].Action));
	}
}

// What a screenshot shows of the game's own screens: the selected row of each list drawn, by its label (SelectedItem:
// "shot: drawn SelectedItem on UIArmory_MainMenu: CUSTOMIZE"), and the soldier each Armory screen's header names
// (SoldierHeader: "shot: drawn SoldierHeader on UIArmory_Loadout: Sqr. SPARK-001").
static function LogDrawnSelection()
{
	local UIList List;
	local UIPanel Selected;
	local UIArmory Armory;
	local string Text;

	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'UIList', List)
	{
		Selected = List.GetSelectedItem();
		Text = ItemLabel(Selected);
		if (Text != "" && Drawn(Selected))
		{
			LogText('SelectedItem', List.Screen, Text);
		}
	}
	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'UIArmory', Armory)
	{
		if (Armory.Header != none && Armory.GetUnit() != none && Drawn(Armory.Header))
		{
			LogText('SoldierHeader', Armory, Armory.GetUnit().GetName(eNameType_FullNick));
		}
	}
}

// What a screenshot shows of a facility room's own parts, which UIFacility hides when the room loses the focus: the
// Avenger HUD's room header (FacilityHeader: "shot: drawn FacilityHeader on UIAvengerHUD: AVENGER / LABORATORY"),
// and the room's staff slots (StaffSlots: their title and count) and Upgrade button (UpgradeButton: its label). And
// the Avenger's cap, the roof the post-mission cinematic shows over the rooms (XGBase.SetAvengerCapVisibility): while
// it is visible the side view has no room interiors (AvengerCap: "shot: drawn AvengerCap on UIAvengerHUD: visible").
static function LogDrawnRoom()
{
	local XComHQPresentationLayer HQPres;
	local UIX2ScreenHeader Header;
	local UIFacility Room;
	local XGBase Base;

	HQPres = XComHQPresentationLayer(XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres);
	if (HQPres == none)
	{
		return;
	}
	Header = HQPres.m_kAvengerHUD != none ? HQPres.m_kAvengerHUD.FacilityHeader : none;
	if (Header != none && Drawn(Header))
	{
		LogText('FacilityHeader', HQPres.m_kAvengerHUD, PlainText(Header.LocationField) @ "/" @ PlainText(Header.RoomField));
	}
	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'UIFacility', Room)
	{
		if (Room.m_kStaffSlotContainer != none && Drawn(Room.m_kStaffSlotContainer))
		{
			LogText('StaffSlots', Room, PlainText(Room.m_kStaffSlotContainer.Title) @ "/" @ Room.m_kStaffSlotContainer.StaffSlots.Length @ "slots");
		}
		if (Room.UpgradeButton != none && Drawn(Room.UpgradeButton))
		{
			LogText('UpgradeButton', Room, PlainText(Room.UpgradeButton.Text));
		}
	}
	Base = (`GAME != none && `GAME.GetGeoscape() != none) ? `GAME.GetGeoscape().m_kBase : none;
	if (Base != none && Base.AvengerCap_Level != none && Base.AvengerCap_Level.bIsVisible && HQPres.m_kAvengerHUD != none)
	{
		LogText('AvengerCap', HQPres.m_kAvengerHUD, "visible");
	}
}

// A list row's label as the player reads it. An inventory row puts its label into its clip only
// (UIInventory_ListItem.PopulateData): the commodity's title on a commodity screen (the research list), else the item's
// name.
static function string ItemLabel(UIPanel Item)
{
	local UIInventory_ListItem Row;

	Row = UIInventory_ListItem(Item);
	if (Row != none)
	{
		if (Row.ItemTemplate == none || ClassIsChildOf(Row.Screen.Class, class'UISimpleCommodityScreen'))
		{
			return Row.ItemComodity.Title;
		}
		return Row.ItemTemplate.GetItemFriendlyName(Row.ItemRef.ObjectID);
	}
	if (UIListItemString(Item) != none)
	{
		return PlainText(UIListItemString(Item).Text);
	}
	if (UIArmory_LoadoutItem(Item) != none)
	{
		return UIArmory_LoadoutItem(Item).title;
	}
	return "";
}

static function LogText(name Panel, UIScreen Screen, string Text)
{
	`log("shot: drawn" @ Panel @ "on" @ Screen.Class.Name $ ":" @ Text,, 'CoopContent');
}

// The movie's screens as " Class(shown) Class(hidden) ...", with a line for each shown one.
static function string ScreensOf(UIMovie Movie, string Kind)
{
	local UIScreen Screen;
	local string Line;

	foreach Movie.Screens(Screen)
	{
		Line @= Screen.Class.Name $ (Drawn(Screen) ? "(shown)" : "(hidden)");
		if (Drawn(Screen))
		{
			`log("shot: shown" @ Screen.Class.Name @ "in the" @ Kind @ "movie",, 'CoopContent');
		}
	}
	return Line;
}

// Closes the script-warning screens (UIRedScreen) anywhere in the screen stack; true if it closed one.
static function bool CloseRedScreens()
{
	local UIScreen Screen;
	local bool bClosed;

	Screen = `SCREENSTACK.GetFirstInstanceOf(class'UIRedScreen');
	while (Screen != none)
	{
		Screen.CloseScreen();
		bClosed = true;
		Screen = `SCREENSTACK.GetFirstInstanceOf(class'UIRedScreen');
	}
	return bClosed;
}

// "@pingat SPEC"
static function PingAt(string Spec)
{
	local XComGameState_Unit Unit;

	Unit = FindUnit(Spec);
	if (Unit == none)
	{
		`log("pingat" @ Spec @ "failed: no unit",, 'CoopContent');
		return;
	}
	`log("pingat" @ Spec @ "unit=" $ Unit.ObjectID @ "tile=" $ TileStr(Unit.TileLocation),, 'CoopContent');
	class'CoopPing'.static.SendPing(`XWORLD.GetPositionFromTileCoordinates(Unit.TileLocation));
}

// "@lookat SPEC"
static function LookAtUnit(string Spec)
{
	local XComGameState_Unit Unit;
	local X2Camera_LookAtLocationTimed LookAt;

	Unit = FindUnit(Spec);
	if (Unit == none)
	{
		`log("lookat" @ Spec @ "failed: no unit",, 'CoopContent');
		return;
	}
	LookAt = new class'X2Camera_LookAtLocationTimed';
	LookAt.LookAtDuration = 6.0f;
	LookAt.UseTether = false;
	LookAt.LookAtLocation = `XWORLD.GetPositionFromTileCoordinates(Unit.TileLocation);
	`CAMERASTACK.AddCamera(LookAt);
	`log("lookat" @ Spec @ "unit=" $ Unit.ObjectID @ "tile=" $ TileStr(Unit.TileLocation),, 'CoopContent');
	class'CoopHarness'.static.EnsureSpawned(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).WaitCamera(LookAt, Spec);
}

// "shot: box ..." lines, one per drawn co-op control and per part of the game's own screen that a layout depends on:
//   shot: box coop|game NAME KIND x=L y=T w=W h=H [value=V] [html=TEXT]
// KIND is box, text, button or row; the rectangle is in UI units, the 1920x1080 stage; TEXT is the control's HTML
// (UIText, UIButton), a row's text and V its value. A co-op control is named by its MCName: a control that moves into
// another panel class keeps its key. The first line, "shot: boxes layer=avenger|mission|menu stage=WxH", names the
// screen's layer. tests/ui_layout.py reads the lines.
static function LogBoxes()
{
	local XComPresentationLayerBase Pres;
	local UIPanel Panel;
	local string Layer;

	Pres = class'CoopAvengerFeed'.static.LocalPres();
	if (Pres == none)
	{
		return;
	}
	if (XComTacticalController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()) != none)
	{
		Layer = "mission";
	}
	else if (XComHQPresentationLayer(Pres) != none && XComHQPresentationLayer(Pres).m_kAvengerHUD != none)
	{
		Layer = "avenger";
	}
	else
	{
		Layer = "menu";
	}
	`log("shot: boxes layer=" $ Layer @ "stage=" $ Pres.Get2DMovie().UI_RES_X $ "x" $ Pres.Get2DMovie().UI_RES_Y,, 'CoopContent');
	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'UIPanel', Panel)
	{
		// a row of a co-op list is logged with its list (LogBox), not by itself
		if (UIScreen(Panel) == none && UIMechaListItem(Panel) == none && Left(string(Panel.MCName), 4) ~= "Coop" && Drawn(Panel))
		{
			LogBox(Panel);
		}
	}
	if (Layer == "avenger")
	{
		LogAvengerBoxes(XComHQPresentationLayer(Pres));
	}
	else if (Layer == "mission")
	{
		LogMissionBoxes(XComPresentationLayer(Pres));
	}
	LogCommonBoxes(Pres);
	LogChatBoxes();
}

// The chat window's lines as one text box: the window's Flash text field is not readable, so the box is the one the
// backing was sized for (CoopChat.TextRect), logged while the backing is drawn. The backing itself is a Coop panel
// and logs as a box in LogBoxes' own loop.
static function LogChatBoxes()
{
	local CoopChatBacking Backing;
	local int X0, Y0, W, H;
	local string Html;

	Backing = class'CoopChat'.static.FindBacking();
	if (Backing != none && Backing.Shade != none && Drawn(Backing.Shade) && class'CoopChat'.static.TextRect(X0, Y0, W, H, Html))
	{
		LogRect("coop", "CoopChatText", "text", X0, Y0, W, H, "", Html);
	}
}

// The box line of one drawn co-op control; a list also logs its rows.
static function LogBox(UIPanel Panel)
{
	local UIList List;
	local UIMechaListItem Item;
	local string Kind, Html, Value;
	local float TextH;
	local int X0, Y0, W, H, i;

	if (UIText(Panel) != none)
	{
		Kind = "text";
		Html = UIText(Panel).HtmlText != "" ? UIText(Panel).HtmlText : UIText(Panel).Text;
	}
	else if (UIButton(Panel) != none)
	{
		Kind = "button";
		Html = UIButton(Panel).Text;
	}
	else if (UIX2PanelHeader(Panel) != none)
	{
		Kind = "text";
		Html = UIX2PanelHeader(Panel).title;
	}
	else
	{
		Kind = "box";
	}
	// A screen in the 3D movie (the Armory's) is projected: the Flash coordinates do not give its place on the screen.
	if (Panel.Screen != none && Panel.Screen.bIsIn3D)
	{
		return;
	}
	if (!ClipRect(Panel.Movie, string(Panel.MCPath), X0, Y0, W, H))
	{
		return;
	}
	// The size: a text's width is its field's (script), its height the realized one (Flash); a header's width is its
	// own and its strip 45 units high (the Flash size of the header's clip counts its decoration); anything else has the
	// size script gave it. A panel with no size of its own (a holder of other controls) logs no box: the Flash size of
	// such a clip counts its children, hidden ones too.
	if (UIX2PanelHeader(Panel) != none)
	{
		W = UIX2PanelHeader(Panel).headerWidth;
		H = 45;
	}
	else if (UIText(Panel) != none)
	{
		// The Flash height of a text's clip counts its whole field; the text's own is textHeight (two lines of gutter).
		W = Panel.Width > 0 ? int(Panel.Width) : W;
		H = Panel.Height > 0 ? int(Panel.Height) : H;
		TextH = Panel.Movie.GetVariableNumber(string(Panel.MCPath) $ ".text.textHeight");
		if (TextH > 0)
		{
			H = int(TextH) + 4;
		}
	}
	else if (Panel.Width > 0 && Panel.Height > 0)
	{
		W = int(Panel.Width);
		H = int(Panel.Height);
	}
	else
	{
		W = 0;
	}
	if (Kind == "box" && W >= Panel.Movie.UI_RES_X && H >= Panel.Movie.UI_RES_Y)
	{
		Kind = "scrim";
	}
	if (Kind == "text" && Html == "")
	{
		W = 0;
	}
	if (W > 0 && H > 0)
	{
		LogRect("coop", string(Panel.MCName), Kind, X0, Y0, W, H, "", Html);
	}
	List = UIList(Panel);
	for (i = 0; List != none && i < List.GetItemCount(); i++)
	{
		Item = UIMechaListItem(List.GetItem(i));
		if (List.GetItem(i) == none || !Drawn(List.GetItem(i)) || !ClipRect(Panel.Movie, string(List.GetItem(i).MCPath), X0, Y0, W, H))
		{
			continue;
		}
		Html = "";
		Value = "";
		if (Item != none)
		{
			Html = Item.Desc != none ? Item.Desc.htmlText : "";
			Value = Item.Value != none ? Item.Value.htmlText : "";
			if (CoopListRow(Item) != none)
			{
				Value = CoopListRow(Item).ShownValue;
			}
		}
		LogRect("coop", string(Panel.MCName) $ "#" $ i, "row", X0, Y0, int(List.GetItem(i).Width), int(List.GetItem(i).Height), Value, Html);
	}
}

// One box line. The HTML goes last, with its line breaks as spaces.
static function LogRect(string Origin, string BoxName, string Kind, int X0, int Y0, int W, int H, string Value, string Html)
{
	local string Line;

	Line = "shot: box" @ Origin @ BoxName @ Kind @ "x=" $ X0 @ "y=" $ Y0 @ "w=" $ W @ "h=" $ H;
	if (Value != "")
	{
		Line @= "value=" $ Repl(Repl(Value, Chr(13), " "), Chr(10), " ");
	}
	if (Html != "")
	{
		Line @= "html=" $ Repl(Repl(Html, Chr(13), " "), Chr(10), " ");
	}
	`log(Line,, 'CoopContent');
}

// The Flash clip at Path: its top left corner and size in stage units, from the _x, _y, _width and _height of the clips
// along the path, each clip scaling the ones below it. False when a clip on the path is hidden or clear.
static function bool ClipRect(UIMovie Movie, string Path, out int X0, out int Y0, out int W, out int H)
{
	local array<string> Names;
	local string Prefix;
	local float X, Y, ScaleX, ScaleY;
	local int i;

	Names = SplitString(Path, ".", true);
	ScaleX = 1.0;
	ScaleY = 1.0;
	for (i = 0; i < Names.Length; i++)
	{
		if (i == 0)
		{
			Prefix = Names[0];
		}
		else
		{
			Prefix = Prefix $ "." $ Names[i];
		}
		if (!Movie.GetVariableBool(Prefix $ "._visible") || Movie.GetVariableNumber(Prefix $ "._alpha") <= 0)
		{
			return false;
		}
		X += Movie.GetVariableNumber(Prefix $ "._x") * ScaleX;
		Y += Movie.GetVariableNumber(Prefix $ "._y") * ScaleY;
		if (i < Names.Length - 1)
		{
			ScaleX *= Movie.GetVariableNumber(Prefix $ "._xscale") / 100.0;
			ScaleY *= Movie.GetVariableNumber(Prefix $ "._yscale") / 100.0;
		}
	}
	X0 = int(X);
	Y0 = int(Y);
	W = int(Movie.GetVariableNumber(Prefix $ "._width") * ScaleX);
	H = int(Movie.GetVariableNumber(Prefix $ "._height") * ScaleY);
	return Names.Length > 0;
}

// A part of the game's screen, by its panel: the box line when the panel is drawn. A clip anchored to the right or the
// bottom has its origin at the edge, and the Flash width and height of a clip count its hidden children; so a part may
// give its own x, y, width or height (not -1) in stage units, measured on the screen at 1920x1080.
static function LogPart(string PartName, UIPanel Panel, optional int FixX = -1, optional int FixY = -1, optional int FixW = -1, optional int FixH = -1)
{
	local int X0, Y0, W, H;

	if (Panel != none && Panel.bIsInited && Drawn(Panel) && ClipRect(Panel.Movie, string(Panel.MCPath), X0, Y0, W, H))
	{
		LogRect("game", PartName, "box", FixX >= 0 ? FixX : X0, FixY >= 0 ? FixY : Y0, FixW >= 0 ? FixW : W, FixH >= 0 ? FixH : H, "", "");
	}
}

// The parts of the Avenger's screens a co-op control may stand near: the resource bar, the event queue, the shortcuts,
// and the Armory's list, soldier header and description.
static function LogAvengerBoxes(XComHQPresentationLayer Pres)
{
	local UIArmory_MainMenu Armory;
	local int X0, Y0, W, H;

	LogPart("ResourceBar", Pres.m_kAvengerHUD.ResourceContainer, 1365, 0, 555, 60);
	LogPart("EventQueue", Pres.m_kAvengerHUD.EventQueue, 1500, 690, 420, 390);
	LogPart("Shortcuts", Pres.m_kAvengerHUD.Shortcuts, -1, -1, 740, 60);
	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'UIArmory_MainMenu', Armory)
	{
		if (Drawn(Armory))
		{
			LogPart("ArmoryList", Armory.List, 190, 245, 400, 340);
			LogPart("SoldierHeader", Armory.Header, 1200, 140, 555, 355);
			if (ClipRect(Armory.Movie, string(Armory.MCPath) $ ".descriptionText", X0, Y0, W, H))
			{
				LogRect("game", "DescriptionBox", "box", 190, DESC_Y, 400, DESC_H, "", "");
			}
		}
	}
}

// The parts of a mission's HUD a co-op control may stand near: objectives, soldier info, ability bar, the two turn
// counters, and the selected unit's flag and its box on the screen (the unit's body from foot to head).
static function LogMissionBoxes(XComPresentationLayer Pres)
{
	local XComTacticalController Controller;
	local UITacticalHUD HUD;
	local UISpecialMissionHUD Special;
	local XGUnit Unit;
	local int X0, Y0, W, H;

	Controller = XComTacticalController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	HUD = Pres.GetTacticalHUD();
	if (HUD != none && HUD.bIsInited)
	{
		LogPart("Objectives", HUD.m_kObjectivesControl);
		LogPart("SoldierInfo", HUD.m_kStatsContainer, 0, 1000, 420, 80);
		LogPart("AbilityBar", HUD.m_kAbilityHUD, -1, 1010, -1, 70);
	}
	Special = Pres.GetSpecialMissionHUD();
	if (Special != none)
	{
		LogPart("TurnCounter1", Special.m_kGenericTurnCounter, 1600, 75, 320, 100);
		LogPart("TurnCounter2", Special.m_kTurnCounter2, 1600, 185, 320, 90);
	}
	Unit = Controller.GetActiveUnit();
	if (Unit == none || Unit.GetPawn() == none)
	{
		return;
	}
	if (UnitFlagRect(Pres, Unit, X0, Y0, W, H))
	{
		LogRect("game", "SelectedUnitFlag", "box", X0, Y0, W, H, "", "");
	}
	if (UnitBodyRect(Pres, Unit, X0, Y0, W, H))
	{
		LogRect("game", "SelectedUnitBox", "box", X0, Y0, W, H, "", "");
	}
}

// A unit's flag on the screen, in UI units: FLAG_W by FLAG_H from its clip's corner. False while the flag does not show.
static function bool UnitFlagRect(XComPresentationLayer Pres, XGUnit Unit, out int X0, out int Y0, out int W, out int H)
{
	local UIUnitFlag Flag;

	Flag = Pres.m_kUnitFlagManager != none ? Pres.m_kUnitFlagManager.GetFlagForObjectID(Unit.ObjectID) : none;
	if (Flag == none || !Flag.bIsInited || !Drawn(Flag) || !ClipRect(Flag.Movie, string(Flag.MCPath), X0, Y0, W, H))
	{
		return false;
	}
	W = FLAG_W;
	H = FLAG_H;
	return true;
}

// A unit's foot on the screen, in UI units. False while it is off the screen.
static function bool UnitFootAt(XComPresentationLayer Pres, XGUnit Unit, out Vector2D At)
{
	local Vector Foot;
	local Vector2D Raw;

	Foot = Unit.GetPawn().Location;
	Foot.Z -= FOOT_DROP;
	if (!class'UIUtilities'.static.IsOnScreen(Foot, Raw, 0, 0))
	{
		return false;
	}
	At = Pres.Get2DMovie().ConvertNormalizedScreenCoordsToUICoords(Raw.X, Raw.Y, false);
	return true;
}

// A unit's body on the screen, in UI units: 80 wide around its foot, from its head to its foot. False while its foot or
// its head is off the screen.
static function bool UnitBodyRect(XComPresentationLayer Pres, XGUnit Unit, out int X0, out int Y0, out int W, out int H)
{
	local Vector Head;
	local Vector2D FootAt, HeadAt, Raw;

	Head = Unit.GetPawn().Location;
	Head.Z += HEAD_RISE;
	if (!UnitFootAt(Pres, Unit, FootAt) || !class'UIUtilities'.static.IsOnScreen(Head, Raw, 0, 0))
	{
		return false;
	}
	HeadAt = Pres.Get2DMovie().ConvertNormalizedScreenCoordsToUICoords(Raw.X, Raw.Y, false);
	X0 = int(FootAt.X) - 40;
	Y0 = int(HeadAt.Y);
	W = 80;
	H = int(FootAt.Y) - Y0;
	return true;
}

// The parts both layers have: the comm link (a voice line's portrait) and each banner of the game's event notices.
static function LogCommonBoxes(XComPresentationLayerBase Pres)
{
	local UINarrativeCommLink Link;
	local UIEventNotices Notices;
	local int i;

	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'UINarrativeCommLink', Link)
	{
		LogPart("CommLink", Link, Pres.Get2DMovie().UI_RES_X - COMM_RIGHT, COMM_Y, COMM_W, COMM_H);
	}
	Notices = Pres.m_kEventNotices;
	if (Notices == none || !Notices.bIsInited || !Drawn(Notices))
	{
		return;
	}
	for (i = 0; i < Notices.Notices.Length; i++)
	{
		if (Notices.Notices[i].bIsBanner && Notices.Notices[i].ListItem != none)
		{
			LogPart("EventNotice", Notices.Notices[i].ListItem, (XComPresentationLayer(Pres) != none) ? Pres.Get2DMovie().UI_RES_X - NOTICE_W : 0, -1, NOTICE_W, NOTICE_H);
		}
	}
}

// @shot's screenshot and its log lines
static function TakeShot()
{
	class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController().ConsoleCommand("shot");
	`log("shot taken",, 'CoopContent');
	LogDrawn();
}

// The panel's Flash clip and every clip it sits in are shown, in a movie that is shown. The clips decide, not the
// panels' script flags: the main menu's UIShell is shown in script from the menu's load while its clip stays hidden
// for the menu's first seconds, and a screen's own UIPanel.Remove marks it removed in script while its clip stays
// on screen (UIMovie.RemoveScreen takes it out).
static function bool Drawn(UIPanel Panel)
{
	local UIPanel Up;

	for (Up = Panel; Up != none; Up = Up.ParentPanel)
	{
		if (Up.Movie == none || !Up.Movie.GetVariableBool(string(Up.MCPath) $ "._visible")
			|| Up.Movie.GetVariableNumber(string(Up.MCPath) $ "._alpha") <= 0)
		{
			return false;
		}
	}
	return Panel.Screen != none && Panel.Screen.Movie != none && Panel.Screen.Movie.bIsVisible;
}

// A UIText's HTML as the player reads it: line breaks as " / ", tags dropped.
static function string PlainText(string Html)
{
	local string Out;
	local int Open, Close;

	Html = Repl(Html, "<br/>", " / ");
	Open = InStr(Html, "<");
	while (Open != INDEX_NONE)
	{
		Close = InStr(Mid(Html, Open), ">");
		if (Close == INDEX_NONE)
		{
			break;
		}
		Out $= Left(Html, Open);
		Html = Mid(Html, Open + Close + 1);
		Open = InStr(Html, "<");
	}
	return Repl(Repl(Repl(Out $ Html, "&gt;", ">"), "&lt;", "<"), "&amp;", "&");
}

static function LogEvacState()
{
	local XComGameStateHistory History;
	local XComGameState_EvacZone Zone;
	local XComGameState_ObjectiveInfo Info;
	local XComGameState_InteractiveObject Obj;
	local int Zones;
	local string Hacked;

	History = `XCOMHISTORY;
	foreach History.IterateByClassType(class'XComGameState_EvacZone', Zone)
	{
		Zones++;
	}
	foreach History.IterateByClassType(class'XComGameState_ObjectiveInfo', Info)
	{
		Obj = XComGameState_InteractiveObject(Info.FindComponentObject(class'XComGameState_InteractiveObject', true));
		if (Obj != none)
		{
			Obj = XComGameState_InteractiveObject(History.GetGameStateForObjectID(Obj.ObjectID));
			Hacked @= Obj.ObjectID $ "=" $ class'CoopHarness'.static.BoolStr(Obj.bHasBeenHacked) $ "/used=" $ Obj.InteractionCount $ "/max=" $ Obj.MaxInteractionCount;
		}
	}
	Hacked $= " used objects:";
	foreach History.IterateByClassType(class'XComGameState_InteractiveObject', Obj)
	{
		if (Obj.InteractionCount > 0 || Obj.LastInteractedSocket != '')
		{
			Hacked @= Obj.ObjectID $ ":" $ Obj.InteractionCount $ ":" $ Obj.LastInteractedSocket;
		}
	}
	`log("evacstate zones=" $ Zones @ "objectiveObjects hacked:" $ Hacked,, 'CoopContent');
}

static function PlaceEvac(string Spec, int Tiles)
{
	local XComGameStateHistory History;
	local X2TacticalGameRuleset Rules;
	local XComWorldData World;
	local X2AbilityTemplate Template;
	local XComGameState NewGameState;
	local XComGameState_Unit Unit;
	local XComGameState_Ability Ability;
	local XComGameStateContext_Ability Context;
	local array<int> NoTargets;
	local array<vector> Locations;
	local vector At;
	local TTile T, Floor;
	local int Ring, DX, DY;
	local bool bFound, bSubmitted;

	History = `XCOMHISTORY;
	Rules = `TACTICALRULES;
	World = `XWORLD;
	Unit = FindUnit(Spec);
	Template = class'X2AbilityTemplateManager'.static.GetAbilityTemplateManager().FindAbilityTemplate('PlaceEvacZone');
	if (Unit == none || Template == none)
	{
		`log("placeevac failed: unit=" $ Spec $ "/" $ (Unit != none) @ "ability template=" $ (Template != none),, 'CoopContent');
		return;
	}
	// an area the game would take for a zone: on the floor, mostly valid tiles, no XCom unit in it
	for (Ring = Tiles; Ring <= Tiles + 4 && !bFound; Ring++)
	{
		for (DX = -Ring; DX <= Ring && !bFound; DX++)
		{
			for (DY = -Ring; DY <= Ring && !bFound; DY++)
			{
				T = Unit.TileLocation;
				T.X += DX;
				T.Y += DY;
				At = World.GetPositionFromTileCoordinates(T);
				bFound = Max(Abs(DX), Abs(DY)) == Ring && World.GetFloorTileForPosition(At, Floor)
					&& class'X2TargetingMethod_EvacZone'.static.ValidateEvacArea(Floor, true);
			}
		}
	}
	if (!bFound)
	{
		`log("placeevac failed: no valid area" @ Tiles @ "to" @ (Tiles + 4) @ "tiles from unit" @ Unit.ObjectID,, 'CoopContent');
		return;
	}
	if (Unit.FindAbility('PlaceEvacZone').ObjectID <= 0)
	{
		NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop test: grant ability PlaceEvacZone");
		Rules.InitAbilityForUnit(Template, XComGameState_Unit(NewGameState.ModifyStateObject(class'XComGameState_Unit', Unit.ObjectID)), NewGameState);
		Rules.SubmitGameState(NewGameState);
		Unit = XComGameState_Unit(History.GetGameStateForObjectID(Unit.ObjectID));
	}
	Ability = XComGameState_Ability(History.GetGameStateForObjectID(Unit.FindAbility('PlaceEvacZone').ObjectID));
	Locations.AddItem(World.GetPositionFromTileCoordinates(Floor));
	Context = class'XComGameStateContext_Ability'.static.BuildContextFromAbility(Ability, Unit.ObjectID, NoTargets, Locations);
	Context.bSkipValidation = true;
	bSubmitted = Rules.SubmitGameStateContext(Context);
	`log("placeevac unit=" $ Unit.ObjectID @ "owner=" $ class'CoopOwnership'.static.OwnerOf(Unit) @ "at=" $ TileStr(Floor)
		@ "submitted=" $ class'CoopHarness'.static.BoolStr(bSubmitted),, 'CoopContent');
}

static function LogEvacVisuals()
{
	local XComGameState_EvacZone Zone;
	local X2Actor_EvacZone Vis;
	local XComBlueprint Blueprint;
	local int Zones, Shown;
	local bool bBlueprint;
	local string Detail;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_EvacZone', Zone)
	{
		Zones++;
		Vis = X2Actor_EvacZone(Zone.GetVisualizer());
		bBlueprint = false;
		if (Vis != none)
		{
			// X2Actor_EvacZone.InitEvacZone builds the blueprint where it stands
			foreach Vis.AllActors(class'XComBlueprint', Blueprint)
			{
				bBlueprint = bBlueprint || VSize(Blueprint.Location - Vis.Location) < 2 * class'XComWorldData'.const.WORLD_StepSize;
			}
		}
		Shown += bBlueprint ? 1 : 0;
		Detail $= " " $ Zone.ObjectID $ ":" $ TeamStr(Zone.Team) $ ":" $ TileStr(Zone.CenterLocation)
			$ ":visualizer=" $ ((Vis != none) ? string(Vis.Class.Name) : "none") $ ":blueprint=" $ class'CoopHarness'.static.BoolStr(bBlueprint);
	}
	`log("evacvis zones=" $ Zones @ "shown=" $ Shown $ Detail,, 'CoopContent');
}

static function Evacuate(string Spec)
{
	local XComGameStateHistory History;
	local XComGameState_EvacZone Zone;
	local XComGameState_Unit Unit, Mover;
	local XComGameState_Ability Ability;
	local GameRulesCache_Unit Cache;
	local AvailableAction Action;
	local XGUnit Vis;
	local array<TTile> All, Path;
	local TTile Low, High, Best, T;
	local int IsOnFloor, Rank, BestRank;
	local bool bFound, bSubmitted, bEvac;
	local string Seen, Outside;

	History = `XCOMHISTORY;
	Zone = class'XComGameState_EvacZone'.static.GetEvacZone(eTeam_XCom);
	if (Zone == none)
	{
		`log("evac failed: no XCom evac zone",, 'CoopContent');
		return;
	}
	foreach History.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (!UnitMatches(Unit, Spec))
		{
			continue;
		}
		if (!Zone.IsUnitInEvacZone(Unit))
		{
			Outside $= " " $ Unit.ObjectID $ "@" $ EvacTileStr(Zone, Unit.TileLocation);
			if (Mover == none && Unit.NumActionPoints() > 0)
			{
				Mover = Unit;
			}
			continue;
		}
		if (!`TACTICALRULES.GetGameRulesCache_Unit(Unit.GetReference(), Cache))
		{
			Seen $= " " $ Unit.ObjectID $ ":nocache";
			continue;
		}
		bEvac = false;
		foreach Cache.AvailableActions(Action)
		{
			Ability = XComGameState_Ability(History.GetGameStateForObjectID(Action.AbilityObjectRef.ObjectID));
			if (Ability == none || Ability.GetMyTemplateName() != 'Evac')
			{
				continue;
			}
			bEvac = true;
			Seen $= " " $ Unit.ObjectID $ ":" $ Action.AvailableCode;
			if (Action.AvailableCode == 'AA_Success')
			{
				bSubmitted = class'XComGameStateContext_Ability'.static.ActivateAbility(Action, 0);
				`log("evac use unit=" $ Unit.ObjectID @ "owner=" $ class'CoopOwnership'.static.OwnerOf(Unit)
					@ "submitted=" $ class'CoopHarness'.static.BoolStr(bSubmitted),, 'CoopContent');
				return;
			}
		}
		if (!bEvac)
		{
			Seen $= " " $ Unit.ObjectID $ ":noevac";
		}
	}
	Vis = (Mover != none) ? XGUnit(Mover.GetVisualizer()) : none;
	if (Vis == none)
	{
		`log("evac failed: no unit matching" @ Spec @ "can evacuate (in the zone, unit:code" $ Seen $ "; outside it, unit@tile"
			$ Outside $ ") or walk there",, 'CoopContent');
		return;
	}
	class'XComGameState_EvacZone'.static.GetEvacMinMax(Zone.CenterLocation, Low, High);
	Vis.m_kReachableTilesCache.UpdateTileCacheIfNeeded();
	Vis.m_kReachableTilesCache.GetAllPathableTiles(All);
	BestRank = 1000000;
	foreach All(T)
	{
		// the nearest of the tiles XComGameState_EvacZone.IsUnitInEvacZone takes, on the zone's own level first: GetEvacMinMax
		// also takes the level below the zone's, and a soldier that walked to such a tile, which passed these checks, was not
		// in the zone at the next call (zone 6,14,2, tile 7,14,1 in run 20261207-100432-test_evac_rejoin-hnys8fb9; zone
		// 9,27,6, tile 8,28,5 in run 20261207-045240-test_evac_rejoin-o4jvqtks). Every walk to the zone's level evacuated.
		Rank = Max(Abs(T.X - Mover.TileLocation.X), Abs(T.Y - Mover.TileLocation.Y))
			+ ((T.Z == Zone.CenterLocation.Z) ? 0 : OTHER_LEVEL_RANK);
		if (Rank < BestRank && T.X >= Low.X && T.X <= High.X && T.Y >= Low.Y && T.Y <= High.Y && T.Z >= Low.Z && T.Z <= High.Z
			&& class'X2TargetingMethod_EvacZone'.static.ValidateEvacTile(T, IsOnFloor, Zone.bMissionPlaced))
		{
			Best = T;
			BestRank = Rank;
			bFound = true;
		}
	}
	// Seen: each unit of SPEC in the zone and its Evac's code (nocache, noevac: none); Outside: each one not in the zone, its
	// tile and what the zone's checks say of that tile
	`log("evac walk unit=" $ Mover.ObjectID @ "zone=" $ TileStr(Zone.CenterLocation) @ "to=" $ (bFound ? TileStr(Best) : "none")
		@ "in the zone, unit:code" $ Seen $ "; outside it, unit@tile" $ Outside,, 'CoopContent');
	if (bFound)
	{
		Vis.m_kReachableTilesCache.BuildPathToTile(Best, Path);
		SubmitMove(Mover, Vis, Path, All.Length);
	}
}

// "7,14,1 bounds=true valid=false onfloor=1": a tile, whether it is inside the zone's bounds (XComGameState_EvacZone.GetEvacMinMax)
// and whether it is a valid evac tile now (X2TargetingMethod_EvacZone.ValidateEvacTile, with its IsOnFloor): the two checks of
// XComGameState_EvacZone.IsUnitInEvacZone for a unit on that tile
static function string EvacTileStr(XComGameState_EvacZone Zone, TTile T)
{
	local TTile Low, High;
	local int IsOnFloor;
	local bool bInside, bValid;

	class'XComGameState_EvacZone'.static.GetEvacMinMax(Zone.CenterLocation, Low, High);
	bInside = T.X >= Low.X && T.X <= High.X && T.Y >= Low.Y && T.Y <= High.Y && T.Z >= Low.Z && T.Z <= High.Z;
	bValid = class'X2TargetingMethod_EvacZone'.static.ValidateEvacTile(T, IsOnFloor, Zone.bMissionPlaced);
	return TileStr(T) @ "bounds=" $ class'CoopHarness'.static.BoolStr(bInside) @ "valid=" $ class'CoopHarness'.static.BoolStr(bValid)
		@ "onfloor=" $ IsOnFloor;
}

static function LogObjectives()
{
	local XComGameState_BattleData BattleData;
	local int i;

	BattleData = XComGameState_BattleData(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_BattleData', true));
	if (BattleData == none)
	{
		`log("objectives: no battle",, 'CoopContent');
		return;
	}
	for (i = 0; i < BattleData.MapData.ActiveMission.MissionObjectives.Length; i++)
	{
		`log("objectives mission=" $ BattleData.MapData.ActiveMission.sType @ "name=" $ BattleData.MapData.ActiveMission.MissionObjectives[i].ObjectiveName
			@ "strategy=" $ class'CoopHarness'.static.BoolStr(BattleData.MapData.ActiveMission.MissionObjectives[i].bIsStrategyObjective)
			@ "completed=" $ class'CoopHarness'.static.BoolStr(BattleData.MapData.ActiveMission.MissionObjectives[i].bCompleted),, 'CoopContent');
	}
}

static function LogUnitCount(name Template)
{
	local XComGameState_Unit Unit;
	local int XCom, Alien, Other;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (Unit.GetMyTemplateName() != Template || !Unit.IsAlive() || Unit.bRemovedFromPlay)
		{
			continue;
		}
		if (Unit.GetTeam() == eTeam_XCom)
		{
			XCom++;
		}
		else if (Unit.GetTeam() == eTeam_Alien)
		{
			Alien++;
		}
		else
		{
			Other++;
		}
	}
	`log("unitcount" @ Template @ "xcom=" $ XCom @ "alien=" $ Alien @ "other=" $ Other,, 'CoopContent');
}

static function LogUnitListeners(string Spec)
{
	local XComGameStateHistory History;
	local X2EventManager EventManager;
	local XComGameState_Unit Unit;
	local XComGameState_Ability AbilityState;
	local X2AbilityTemplate Template;
	local X2AbilityTrigger Trigger;
	local X2AbilityTrigger_EventListener TriggerListener;
	local StateObjectReference Ref;
	local Object TriggerObj;
	local int Total, Missing;

	History = `XCOMHISTORY;
	EventManager = `XEVENTMGR;
	Unit = FindUnit(Spec);
	if (Unit == none)
	{
		`log("listeners failed: no unit" @ Spec,, 'CoopContent');
		return;
	}
	foreach Unit.Abilities(Ref)
	{
		AbilityState = XComGameState_Ability(History.GetGameStateForObjectID(Ref.ObjectID));
		Template = (AbilityState != none) ? AbilityState.GetMyTemplate() : none;
		if (Template == none)
		{
			continue;
		}
		foreach Template.AbilityTriggers(Trigger)
		{
			TriggerListener = X2AbilityTrigger_EventListener(Trigger);
			if (TriggerListener == none)
			{
				continue;
			}
			TriggerObj = (TriggerListener.ListenerData.OverrideListenerSource != none) ? TriggerListener.ListenerData.OverrideListenerSource : AbilityState;
			Total++;
			if (!EventManager.IsRegistered(TriggerObj, TriggerListener.ListenerData.EventID, TriggerListener.ListenerData.Deferral, TriggerListener.ListenerData.EventFn))
			{
				Missing++;
				`log("listeners unit=" $ Unit.ObjectID @ "ability=" $ Template.DataName @ "event=" $ TriggerListener.ListenerData.EventID @ "registered=false",, 'CoopContent');
			}
			else if (Template.DataName == 'OverwatchShot')
			{
				`log("listeners unit=" $ Unit.ObjectID @ "ability=" $ Template.DataName @ "event=" $ TriggerListener.ListenerData.EventID @ "registered=true",, 'CoopContent');
			}
		}
	}
	`log("listeners unit=" $ Unit.ObjectID @ "template=" $ Unit.GetMyTemplateName() @ "triggers=" $ Total @ "missing=" $ Missing
		@ "reserveAP=" $ Unit.ReserveActionPoints.Length @ "tile=" $ TileStr(Unit.TileLocation),, 'CoopContent');
}

static function PressKey(name Key)
{
	local PlayerController PC;
	local string Command;

	PC = class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController();
	Command = PC.PlayerInput.GetBind(Key);
	`log("presskey" @ Key @ "runs:" @ (Command == "" ? "(nothing)" : Command),, 'CoopContent');
	if (Command != "")
	{
		PC.ConsoleCommand(Command);
	}
}

static function LogPingBinding()
{
	local PlayerInput PlayerIn;
	local KeyBind Bind;
	local string Found;
	local int i, PingAt, PlainAt;

	PlayerIn = class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController().PlayerInput;
	if (PlayerIn == none)
	{
		`log("pingbind: no player input",, 'CoopContent');
		return;
	}
	PingAt = -1;
	PlainAt = -1;
	for (i = 0; i < PlayerIn.Bindings.Length; i++)
	{
		Bind = PlayerIn.Bindings[i];
		if (Bind.Command ~= "CoopPing")
		{
			PingAt = i;
			Found $= " " $ Bind.Name $ (Bind.Alt ? "+Alt" : "") $ (Bind.Control ? "+Ctrl" : "") $ (Bind.Shift ? "+Shift" : "") $ "@" $ i;
		}
		else if (Bind.Name == 'LeftMouseButton' && !Bind.Alt)
		{
			PlainAt = i;
		}
	}
	// GetBind searches from the last binding, so the Alt binding must come after the plain left click
	`log("pingbind input=" $ PlayerIn.Class.Name @ "bindings=" $ PlayerIn.Bindings.Length @ "coopPing:" $ (Found == "" ? " none" : Found)
		@ "plainLeftClick@" $ PlainAt @ "altWins=" $ class'CoopHarness'.static.BoolStr(PingAt > PlainAt),, 'CoopContent');
}

// "@pawns": a unit whose model stands more than one tile from its game-state tile was moved in the game state but
// not shown moving on this machine
static function LogPawns()
{
	local XComGameState_Unit Unit;
	local XGUnit Vis;
	local TTile PawnTile;
	local int Checked, Off, Gap;
	local string Detail;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_Unit', Unit)
	{
		if (Unit.GetTeam() != eTeam_XCom || !Unit.IsAlive() || Unit.bRemovedFromPlay)
		{
			continue;
		}
		Vis = XGUnit(Unit.GetVisualizer());
		if (Vis == none || Vis.GetPawn() == none)
		{
			continue;
		}
		Checked++;
		PawnTile = `XWORLD.GetTileCoordinatesFromPosition(Vis.GetPawn().Location);
		Gap = Max(Abs(PawnTile.X - Unit.TileLocation.X), Abs(PawnTile.Y - Unit.TileLocation.Y));
		if (Gap > 1)
		{
			Off++;
			Detail $= " " $ Unit.ObjectID $ ":owner" $ class'CoopOwnership'.static.OwnerOf(Unit) $ ":state=" $ TileStr(Unit.TileLocation) $ ":pawn=" $ TileStr(PawnTile);
		}
	}
	`log("pawns checked=" $ Checked @ "off=" $ Off $ Detail,, 'CoopContent');
	`log("pawns visualization: canEvaluate=" $ class'CoopHarness'.static.BoolStr(`XCOMVISUALIZATIONMGR.CanEvaluateNewGameStates())
		@ "inReplay=" $ class'CoopHarness'.static.BoolStr(`XCOMVISUALIZATIONMGR.InReplay())
		@ "latent=" $ class'CoopHarness'.static.BoolStr(`XCOMGAME.GameRuleset.BuildingLatentGameState)
		@ "visState=" $ `XCOMVISUALIZATIONMGR.GetStateName() @ "rules=" $ `XCOMGAME.GameRuleset.GetStateName()
		@ "input=" $ XComTacticalController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).GetStateName(),, 'CoopContent');
}

static function string TileStr(TTile T)
{
	return T.X $ "," $ T.Y $ "," $ T.Z;
}

// WHO: a player slot ("1"), "alien" (a unit on the alien team then) or "any"
static function bool SourceMatches(XComGameState_Unit Source, string Who)
{
	if (Source == none)
	{
		return false;
	}
	if (Who ~= "any")
	{
		return true;
	}
	if (Who ~= "alien")
	{
		return Source.GetTeam() == eTeam_Alien;
	}
	return class'CoopOwnership'.static.OwnerOf(Source) == int(Who);
}

static function LogUnitStatesAfter(string AbilityName, string Slot)
{
	local XComGameStateHistory History;
	local XComGameState Frame;
	local XComGameStateContext_Ability Context, Found;
	local XComGameState_Unit Unit, Source;
	local int i, FrameIndex;

	History = `XCOMHISTORY;
	FrameIndex = -1;
	for (i = History.GetCurrentHistoryIndex(); i >= 0 && FrameIndex < 0; i--)
	{
		Frame = History.GetGameStateFromHistory(i, eReturnType_Reference);
		Context = (Frame != none) ? XComGameStateContext_Ability(Frame.GetContext()) : none;
		if (Context == none || (AbilityName != "*" && !(string(Context.InputContext.AbilityTemplateName) ~= AbilityName)))
		{
			continue;
		}
		Source = XComGameState_Unit(History.GetGameStateForObjectID(Context.InputContext.SourceObject.ObjectID, eReturnType_Reference, i));
		if (SourceMatches(Source, Slot))
		{
			FrameIndex = i;
			Found = Context;
		}
	}
	if (FrameIndex < 0)
	{
		`log("ustate" @ AbilityName @ Slot @ "none: no such frame",, 'CoopContent');
		return;
	}
	`log("ustate-frame" @ AbilityName @ Slot @ "index=" $ FrameIndex,, 'CoopContent');
	`log("ustate" @ AbilityName @ Slot @ "context ability=" $ Found.InputContext.AbilityTemplateName @ "source=" $ Found.InputContext.SourceObject.ObjectID
		@ "target=" $ Found.InputContext.PrimaryTarget.ObjectID
		@ "result=" $ GetEnum(Enum'EAbilityHitResult', Found.ResultContext.HitResult),, 'CoopContent');
	foreach History.IterateByClassType(class'XComGameState_Unit', Unit, eReturnType_Reference, , FrameIndex)
	{
		if (Unit.GetMyTemplate() == none || Unit.GetMyTemplate().bIsCosmetic || (Unit.GetTeam() != eTeam_XCom && Unit.GetTeam() != eTeam_Alien))
		{
			continue;
		}
		`log("ustate" @ AbilityName @ Slot @ "unit=" $ Unit.ObjectID @ "team=" $ TeamStr(Unit.GetTeam()) @ "owner=" $ class'CoopOwnership'.static.OwnerOf(Unit)
			@ "tile=" $ TileStr(Unit.TileLocation) @ "hp=" $ int(Unit.GetCurrentStat(eStat_HP)) $ "/" $ int(Unit.GetMaxStat(eStat_HP))
			@ "alive=" $ class'CoopHarness'.static.BoolStr(Unit.IsAlive()) @ "ap=" $ Unit.ActionPoints.Length
			@ "removed=" $ class'CoopHarness'.static.BoolStr(Unit.bRemovedFromPlay),, 'CoopContent');
	}
}

static function WinMission()
{
	local XComGameState_BattleData BattleData;
	local XComGameState NewGameState;
	local XGBattle_SP Battle;
	local int i, Total, Strategy;

	BattleData = XComGameState_BattleData(`XCOMHISTORY.GetSingleGameStateObjectForClass(class'XComGameState_BattleData', true));
	Battle = XGBattle_SP(`BATTLE);
	// the host, or a guest on its own turn (the game states of a guest's turn are its own)
	if (BattleData == none || Battle == none || `TACTICALRULES == none
		|| !(class'CoopRole'.static.IsHost() || class'CoopPresence'.static.MyTurn()))
	{
		`log("winmission failed: battle=" $ (BattleData != none) @ "host=" $ class'CoopRole'.static.IsHost()
			@ "myturn=" $ class'CoopPresence'.static.MyTurn(),, 'CoopContent');
		return;
	}
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop test: complete mission objectives");
	BattleData = XComGameState_BattleData(NewGameState.ModifyStateObject(class'XComGameState_BattleData', BattleData.ObjectID));
	for (i = 0; i < BattleData.MapData.ActiveMission.MissionObjectives.Length; i++)
	{
		Total++;
		if (BattleData.MapData.ActiveMission.MissionObjectives[i].bIsStrategyObjective)
		{
			Strategy++;
		}
		BattleData.CompleteObjective(BattleData.MapData.ActiveMission.MissionObjectives[i].ObjectiveName);
	}
	`TACTICALRULES.SubmitGameState(NewGameState);
	`log("winmission mission=" $ BattleData.MapData.ActiveMission.sType @ "objectives=" $ Total @ "strategy=" $ Strategy
		@ "allDone=" $ class'CoopHarness'.static.BoolStr(BattleData.AllStrategyObjectivesCompleted()),, 'CoopContent');
	`TACTICALRULES.EndBattle(Battle.GetHumanPlayer());
}

// Strategy or tactical: the soldiers each Chosen holds, with their owner tag.
static function LogCaptured()
{
	local XComGameState_AdventChosen Chosen;
	local XComGameState_Unit Unit;
	local StateObjectReference Ref;
	local int Count;

	foreach `XCOMHISTORY.IterateByClassType(class'XComGameState_AdventChosen', Chosen)
	{
		foreach Chosen.CapturedSoldiers(Ref)
		{
			Unit = XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Ref.ObjectID));
			`log("captured unit=" $ Ref.ObjectID @ "by=" $ Chosen.GetMyTemplateName()
				@ "owner=" $ ((Unit != none) ? string(class'CoopOwnership'.static.OwnerOf(Unit)) : "?"),, 'CoopContent');
			Count++;
		}
	}
	`log("captured total=" $ Count,, 'CoopContent');
}

// Ends the mind control effects on units matching Spec, as a cleanse would.
static function RemoveMindControl(string Spec)
{
	local XComGameStateHistory History;
	local XComGameState_Effect Effect;
	local array<XComGameState_Effect> Found;
	local XComGameStateContext_EffectRemoved Context;
	local XComGameState NewGameState;

	History = `XCOMHISTORY;
	foreach History.IterateByClassType(class'XComGameState_Effect', Effect)
	{
		if (!Effect.bRemoved && X2Effect_MindControl(Effect.GetX2Effect()) != none
			&& UnitMatches(XComGameState_Unit(History.GetGameStateForObjectID(Effect.ApplyEffectParameters.TargetStateObjectRef.ObjectID)), Spec))
		{
			Found.AddItem(Effect);
		}
	}
	foreach Found(Effect)
	{
		Context = class'XComGameStateContext_EffectRemoved'.static.CreateEffectRemovedContext(Effect);
		NewGameState = History.CreateNewGameState(true, Context);
		Effect.RemoveEffect(NewGameState, NewGameState, true);
		`TACTICALRULES.SubmitGameState(NewGameState);
		`log("removemc effect=" $ Effect.ObjectID @ "target=" $ Effect.ApplyEffectParameters.TargetStateObjectRef.ObjectID,, 'CoopContent');
	}
	`log("removemc done count=" $ Found.Length,, 'CoopContent');
}

// The size in bytes of the history as SendHistory serializes it. Only with no connection open: SendHistory then
// serializes into BaseHistoryData and queues nothing that leaves this machine. BaseHistoryData is put back.
static function int SerializedHistoryBytes()
{
	local XComGameStateNetworkManager NetMgr;
	local array<byte> KeptBase;
	local int Bytes;

	NetMgr = `XCOMNETMANAGER;
	KeptBase = NetMgr.BaseHistoryData;
	NetMgr.SendHistory(`XCOMHISTORY, `XEVENTMGR);
	Bytes = NetMgr.BaseHistoryData.Length;
	NetMgr.BaseHistoryData = KeptBase;
	NetMgr.OutGameData.Length = 0;
	return Bytes;
}

// Frames of 10 new units each, every unit with its character template's loadout. Returns the units added.
static function int AddTrooperFrames(X2CharacterTemplate Template, int Units)
{
	local XComGameState NewGameState;
	local XComGameState_Unit Unit;
	local int Added;

	while (Added < Units)
	{
		NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop test: history growth");
		do
		{
			Unit = Template.CreateInstanceFromTemplate(NewGameState);
			Unit.ApplyInventoryLoadout(NewGameState);
			Added++;
		} until (Added == Units || Added % 10 == 0);
		`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	}
	return Added;
}

// @growhistory: one frame with one trooper goes into the history now. In a save's first seconds on the Avenger the
// history took none of the frames submitted and kept each one pending; this one is cleaned up then, so the next frame
// starts clean.
static function bool HistoryTakesFrames()
{
	local XComGameStateHistory History;
	local XComGameState NewGameState;
	local int Frames;

	History = `XCOMHISTORY;
	Frames = History.GetNumGameStates();
	NewGameState = class'XComGameStateContext_ChangeContainer'.static.CreateChangeState("Coop test: history growth");
	class'X2CharacterTemplateManager'.static.GetCharacterTemplateManager().FindCharacterTemplate('AdvTrooperM1').CreateInstanceFromTemplate(NewGameState);
	`XCOMGAME.GameRuleset.SubmitGameState(NewGameState);
	if (History.GetNumGameStates() > Frames)
	{
		return true;
	}
	History.CleanupPendingGameState(NewGameState);
	return false;
}

// False, with the reason in the log, when the history cannot grow: a connection is open, or it took none of the frames.
static function bool GrowHistory(int TargetKB)
{
	local X2CharacterTemplate Template;
	local int StartBytes, StartFrames, Bytes, Units, Batch, Round;

	if (`XCOMNETMANAGER.HasConnections())
	{
		`log("growhistory: refused, a connection is open (the size measurement sends the history)",, 'CoopContent');
		return false;
	}
	Template = class'X2CharacterTemplateManager'.static.GetCharacterTemplateManager().FindCharacterTemplate('AdvTrooperM1');
	StartBytes = SerializedHistoryBytes();
	StartFrames = `XCOMHISTORY.GetNumGameStates();
	Bytes = StartBytes;
	Batch = 100;
	for (Round = 0; Round < 30 && Bytes < TargetKB * 1024; Round++)
	{
		Units += AddTrooperFrames(Template, Batch);
		if (`XCOMHISTORY.GetNumGameStates() == StartFrames)
		{
			`log("growhistory failed: the history took none of the frames of" @ Units @ "units",, 'CoopContent');
			return false;
		}
		Bytes = SerializedHistoryBytes();
		// the units still missing at the bytes per unit so far, plus 5%, at most 20000 (about 10 MB) per round
		Batch = Clamp(int(float(TargetKB * 1024 - Bytes) * 1.05f * float(Units) / float(Max(1, Bytes - StartBytes))) + 1, 1, 20000);
	}
	`log("growhistory: history" @ Bytes / 1024 @ "KB, was" @ StartBytes / 1024 @ "KB;" @ Units @ "units added; frames="
		$ `XCOMHISTORY.GetNumGameStates(),, 'CoopContent');
	return true;
}
