//---------------------------------------------------------------------------------------
//  FILE:    CoopGallerySteps.uc
//  PURPOSE: Harness commands of the UI gallery (tests/test_gallery.py): states of the co-op screens that need a pretend
//           partner, a canned screen or the real input path. Each command enters through the function the real event
//           uses; none of them changes the history. Result lines use the 'CoopGallery' tag, and each command that
//           shows something logs a "gallery: ..." line, the proof that the state was reached.
//             @galleryplayers N    N players show in the roster: the real ones and pretend ones (CoopRoster.TestPlayers)
//             @gallerymods         the mods screen (CoopModsScreen) with a canned comparison
//             @galleryaddresses    the hosting dialog (CoopHostScreen) shows addresses for all its rows: same network,
//                                  Tailscale and, the game cannot see one, a long IPv6 public address
//             @gallerycutscene S   this game announces a story movie for S seconds (no movie plays)
//             @gallerychat SLOT T  the chat line T from SLOT, on this machine only
//             @gallerytoast T      the toast T (a notice on the Avenger)
//             @gallerymission T    this guest's loading screen names the mission T at the host's next launch, in place of
//                                  the host's random name (CoopMissionLoading.TestMissionName)
//             @coopbar open|closed the co-op panel opens or closes, as a click on the co-op tag does
//             @chatopen            the chat's input row opens, as the key H does
//             @chattype T          the text T is typed into the open input row, unsent
//             @input NAME [N]      the FXS command NAME (UP DOWN LEFT RIGHT A B SELECT ENTER ESCAPE KEY_H KEY_C) N times, as
//                                  PRESS then RELEASE through XComInputBase.InputEvent: the input class first, then the
//                                  screen stack
//             @listselect last|N   row N of the top screen's list is selected
//             @clickrow LIST N     row N of the list named LIST is clicked: its button's callback, else its click
//                                  delegate, else the list's own click callback; the step waits for the list and its
//                                  row (CoopHarness.ACT_WAIT_SECONDS)
//             @clickrow LIST button  the first row of LIST that has a button, the list shown as the script knows it (the
//                                  squad view's rows come in the order of the host's screen, so a test cannot name the
//                                  row of its own soldier)
//             @galleryunitat X Y   the camera looks, for UNIT_AT_SECONDS, where the selected unit's foot shows at UI X, Y
//                                  (the 1920x1080 stage), and the step waits until the foot is within UNIT_AT_PX of it
//                                  (a co-op box's spot over the unit: the wait box's left dock)
//---------------------------------------------------------------------------------------
class CoopGallerySteps extends Actor;

// A canned comparison (CoopModCheck.Compare): two long names on each side and the mod's own build on both
const MODS_DIFF = "-Alien Hunters Extended Arsenal Pack -Long War Resistance Overhaul Rebalanced -WOTCCoopCampaign build 1a2b3c4d +Community Highlander Extended Soldier Customization +Free Camera Rotation And Tactical Overhaul Suite +WOTCCoopCampaign build 5e6f7a8b";
const UNIT_AT_SECONDS = 10.0;
const UNIT_AT_PX = 100;

// Returns false for commands this class does not know.
static function bool Run(string Cmd)
{
	local array<string> Parts;

	Parts = SplitString(Cmd, " ", true);
	if (Parts.Length == 0)
	{
		return false;
	}
	if (Parts[0] ~= "galleryplayers" && Parts.Length > 1)
	{
		class'CoopRoster'.static.SetTestPlayers(int(Parts[1]));
		`log("gallery: players" @ Parts[1],, 'CoopGallery');
	}
	else if (Parts[0] ~= "gallerymods")
	{
		class'CoopJoin'.static.ShowRefusal(MODS_DIFF);
		`log("gallery: mods screen",, 'CoopGallery');
	}
	else if (Parts[0] ~= "galleryaddresses")
	{
		class'CoopHostScreen'.default.TestNetwork = "192.168.1.20";
		class'CoopHostScreen'.default.TestTailscale = "100.101.102.103";
		class'CoopHostScreen'.default.TestInternet = "2001:0db8:85a3:0000:0000:8a2e:0370:7334";
		`log("gallery: addresses",, 'CoopGallery');
	}
	else if (Parts[0] ~= "gallerycutscene" && Parts.Length > 1)
	{
		EnsureSpawned(class'WorldInfo'.static.GetWorldInfo()).BeginCutscene(float(Parts[1]));
	}
	else if (Parts[0] ~= "gallerychat" && Parts.Length > 2)
	{
		class'CoopChat'.static.Show(int(Parts[1]), Mid(Cmd, Len(Parts[0]) + Len(Parts[1]) + 2));
		`log("gallery: chat line of slot" @ Parts[1],, 'CoopGallery');
	}
	else if (Parts[0] ~= "gallerytoast" && Parts.Length > 1)
	{
		class'CoopRoster'.static.Toast(Mid(Cmd, Len(Parts[0]) + 1));
		`log("gallery: toast" @ Mid(Cmd, Len(Parts[0]) + 1),, 'CoopGallery');
	}
	else if (Parts[0] ~= "gallerymission" && Parts.Length > 1)
	{
		class'CoopMissionLoading'.default.TestMissionName = Mid(Cmd, Len(Parts[0]) + 1);
		`log("gallery: mission name" @ class'CoopMissionLoading'.default.TestMissionName,, 'CoopGallery');
	}
	else if (Parts[0] ~= "coopbar" && Parts.Length > 1)
	{
		CoopBar(Parts[1] ~= "open");
	}
	else if (Parts[0] ~= "chatopen")
	{
		class'CoopChat'.static.Open();
		`log("gallery: chat input opened",, 'CoopGallery');
	}
	else if (Parts[0] ~= "chattype" && Parts.Length > 1)
	{
		`log("gallery: chat text typed" @ (class'CoopChat'.static.HarnessType(Mid(Cmd, Len(Parts[0]) + 1)) ? "ok" : "no open row"),, 'CoopGallery');
	}
	else if (Parts[0] ~= "input" && Parts.Length > 1)
	{
		SendInput(Parts[1], Parts.Length > 2 ? int(Parts[2]) : 1);
	}
	else if (Parts[0] ~= "listselect" && Parts.Length > 1)
	{
		ListSelect(Parts[1]);
	}
	else if (Parts[0] ~= "clickrow" && Parts.Length > 2)
	{
		// a list a step before opened (@coopbar open, @hud) fills a moment later: the click waits for its row
		class'CoopHarness'.static.EnsureSpawned(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController())
			.StartActWait('ClickRow', Parts[1] @ Parts[2]);
	}
	else if (Parts[0] ~= "galleryunitat" && Parts.Length > 2)
	{
		LookUnitAt(int(Parts[1]), int(Parts[2]));
	}
	else
	{
		return false;
	}
	return true;
}

static function CoopGallerySteps EnsureSpawned(Actor Spawner)
{
	local CoopGallerySteps Steps;

	foreach Spawner.AllActors(class'CoopGallerySteps', Steps)
	{
		return Steps;
	}
	return Spawner.Spawn(class'CoopGallerySteps');
}

// The story movie of a player who watches one alone: announced to the partners as CoopSharedMovie does (the heartbeat's
// phase, then the activity that names it), and over after Seconds. Nothing plays, so the real heartbeat carries the state.
function BeginCutscene(float Seconds)
{
	class'CoopHeartbeat'.static.Begin(class'CoopHeartbeat'.const.PHASE_CUTSCENE);
	class'CoopActivity'.static.Tick();
	SetTimer(Seconds, false, nameof(EndCutscene));
	`log("gallery: cutscene" @ int(Seconds) @ "s",, 'CoopGallery');
}

function EndCutscene()
{
	class'CoopHeartbeat'.static.End(class'CoopHeartbeat'.const.PHASE_CUTSCENE);
	class'CoopActivity'.static.Tick();
	`log("gallery: cutscene over",, 'CoopGallery');
}

// @galleryunitat: a timed camera that looks where the selected unit's foot shows at UI X, Y. The camera only moves, so
// the foot goes where the floor point under UI X, Y shows now: the camera looks at the floor point under the middle of
// the screen, moved by the distance from that point to the foot. The harness waits ('UnitAt', UnitAt).
static function LookUnitAt(int X, int Y)
{
	local XComTacticalController Controller;
	local XGUnit Unit;
	local X2Camera_LookAtLocationTimed LookAt;
	local CoopHarness Harness;
	local Vector Foot, Middle, Under;
	local Vector2D Corner, Far;

	Controller = XComTacticalController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	Unit = Controller != none ? Controller.GetActiveUnit() : none;
	if (Unit == none || Unit.GetPawn() == none)
	{
		`log("gallery: unitat failed: no selected unit",, 'CoopGallery');
		return;
	}
	// the UI's stage on the screen: its corners at the screen's relative 0,0 and 1,1
	Corner = Controller.Pres.Get2DMovie().ConvertNormalizedScreenCoordsToUICoords(0, 0, false);
	Far = Controller.Pres.Get2DMovie().ConvertNormalizedScreenCoordsToUICoords(1, 1, false);
	Foot = Unit.GetPawn().Location;
	Foot.Z -= class'CoopDrawn'.const.FOOT_DROP;
	if (!FloorAt(Controller, 0.5, 0.5, Foot.Z, Middle)
		|| !FloorAt(Controller, (X - Corner.X) / (Far.X - Corner.X), (Y - Corner.Y) / (Far.Y - Corner.Y), Foot.Z, Under))
	{
		`log("gallery: unitat failed: the view does not reach the floor",, 'CoopGallery');
		return;
	}
	LookAt = new class'X2Camera_LookAtLocationTimed';
	LookAt.LookAtDuration = UNIT_AT_SECONDS;
	LookAt.UseTether = false;
	LookAt.LookAtLocation = Middle + Foot - Under;
	`CAMERASTACK.AddCamera(LookAt);
	`log("gallery: unitat: unit" @ Unit.ObjectID @ "camera looks at" @ LookAt.LookAtLocation,, 'CoopGallery');
	Harness = class'CoopHarness'.static.EnsureSpawned(Controller);
	Harness.WaitText = X @ Y;
	Harness.StartWait('UnitAt', 0);
	Harness.WaitLeft = UNIT_AT_SECONDS;
}

// The point at height Z that shows at RelX, RelY of this player's view (0 to 1 from the top left).
static function bool FloorAt(PlayerController Controller, float RelX, float RelY, float Z, out Vector At)
{
	local Vector2D Rel;
	local Vector Origin, Dir;

	Rel.X = RelX;
	Rel.Y = RelY;
	LocalPlayer(Controller.Player).DeProject(Rel, Origin, Dir);
	if (Dir.Z > -0.01f)
	{
		return false;
	}
	At = Origin + Dir * ((Z - Origin.Z) / Dir.Z);
	return true;
}

// The 'UnitAt' wait (CoopHarness.CheckWait): the selected unit's foot shows within UNIT_AT_PX of UI "X Y". Logs where it
// shows once met, and at the wait's last poll.
static function bool UnitAt(string Where, bool bLast)
{
	local array<string> Parts;
	local XComTacticalController Controller;
	local XGUnit Unit;
	local Vector2D At;
	local bool bMet;

	Parts = SplitString(Where, " ", true);
	Controller = XComTacticalController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController());
	Unit = Controller != none ? Controller.GetActiveUnit() : none;
	if (Unit == none || Unit.GetPawn() == none || !class'CoopDrawn'.static.UnitFootAt(XComPresentationLayer(Controller.Pres), Unit, At))
	{
		if (bLast)
		{
			`log("gallery: unitat: no selected unit on the screen",, 'CoopGallery');
		}
		return false;
	}
	bMet = Abs(At.X - float(Parts[0])) <= UNIT_AT_PX && Abs(At.Y - float(Parts[1])) <= UNIT_AT_PX;
	if (bMet || bLast)
	{
		`log("gallery: unit at" @ int(At.X) $ "," $ int(At.Y) @ (bMet ? "within" : "not within") @ UNIT_AT_PX @ "px of" @ Where,, 'CoopGallery');
	}
	return bMet;
}

// The co-op panel opens or closes, as a click on the tag does.
static function CoopBar(bool bOpen)
{
	local CoopPlayersPanel Panel;

	Panel = class'CoopPlayersPanel'.static.Find(class'WorldInfo'.static.GetWorldInfo());
	if (Panel == none || !Panel.Tag.bIsVisible)
	{
		`log("gallery: coop tag not found",, 'CoopGallery');
		return;
	}
	if (Panel.bOpen != bOpen)
	{
		Panel.OnTagClicked(Panel.Tag);
	}
	`log("gallery: coop bar" @ (bOpen ? "open" : "closed"),, 'CoopGallery');
}

// The FXS command a name stands for, or INDEX_NONE.
static function int InputCommand(string Key)
{
	switch (Caps(Key))
	{
	case "UP":     return class'UIUtilities_Input'.const.FXS_DPAD_UP;
	case "DOWN":   return class'UIUtilities_Input'.const.FXS_DPAD_DOWN;
	case "LEFT":   return class'UIUtilities_Input'.const.FXS_DPAD_LEFT;
	case "RIGHT":  return class'UIUtilities_Input'.const.FXS_DPAD_RIGHT;
	case "A":      return class'UIUtilities_Input'.const.FXS_BUTTON_A;
	case "B":      return class'UIUtilities_Input'.const.FXS_BUTTON_B;
	case "SELECT": return class'UIUtilities_Input'.const.FXS_BUTTON_SELECT;
	case "ENTER":  return class'UIUtilities_Input'.const.FXS_KEY_ENTER;
	case "ESCAPE": return class'UIUtilities_Input'.const.FXS_KEY_ESCAPE;
	case "KEY_H":  return class'UIUtilities_Input'.const.FXS_KEY_H;
	case "KEY_C":  return class'UIUtilities_Input'.const.FXS_KEY_C;
	}
	return INDEX_NONE;
}

// The command as a player's press sends it: the input class gets it first (PreProcessCheckGameLogic), then the screen
// stack. A pad command passes the input class only while the mouse is not the active device
// (XComInputBase.IsEventWithinInputTypeRange), so the call lifts that check.
static function SendInput(string Key, int Times)
{
	local XComInputBase Input;
	local UIScreen Top;
	local bool bWasAll;
	local int Cmd, i;

	Cmd = InputCommand(Key);
	Input = XComInputBase(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController().PlayerInput);
	if (Cmd == INDEX_NONE || Input == none)
	{
		`log("gallery: input" @ Key @ "failed: no such command or no input class",, 'CoopGallery');
		return;
	}
	Top = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres.ScreenStack.GetCurrentScreen();
	bWasAll = Input.bAllowAllInput;
	Input.bAllowAllInput = true;
	for (i = 0; i < Times; i++)
	{
		Input.InputEvent(Cmd, class'UIUtilities_Input'.const.FXS_ACTION_PRESS);
		Input.InputEvent(Cmd, class'UIUtilities_Input'.const.FXS_ACTION_RELEASE);
	}
	Input.bAllowAllInput = bWasAll;
	`log("gallery: input" @ Caps(Key) @ "x" $ Times @ "over" @ (Top != none ? string(Top.Class.Name) : "no screen") @ "input class" @ Input.Class.Name,, 'CoopGallery');
}

// "@listselect last|N": the first list of the top screen with rows selects row N.
static function ListSelect(string Which)
{
	local UIScreen Top;
	local UIList List;
	local int Row;

	Top = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres.ScreenStack.GetCurrentScreen();
	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'UIList', List)
	{
		if (List.Screen == Top && List.GetItemCount() > 0)
		{
			Row = (Which ~= "last") ? List.GetItemCount() - 1 : Clamp(int(Which), 0, List.GetItemCount() - 1);
			List.SetSelectedIndex(Row, true);
			`log("gallery: list" @ List.MCName @ "row" @ Row @ "of" @ List.GetItemCount() @ "selected on" @ Top.Class.Name,, 'CoopGallery');
			return;
		}
	}
	`log("gallery: listselect failed: no list with rows on" @ (Top != none ? string(Top.Class.Name) : "no screen"),, 'CoopGallery');
}

// The panel and its parents show, as the script knows it. The first guest in a squad test sits behind the base game's
// debug red screens, which hold the HUD's movie back: nothing there is drawn, and the lists still take the click.
static function bool ScriptShown(UIPanel Panel)
{
	local UIPanel Up;

	for (Up = Panel; Up != none; Up = Up.ParentPanel)
	{
		if (!Up.bIsVisible)
		{
			return false;
		}
	}
	return true;
}

// "@clickrow LIST N": the click a player makes on row N of the drawn list LIST. Every UIMechaListItem button has the
// Flash name ButtonMC, so @clickui cannot tell two of them apart. False while the list or its row is not there yet;
// bLast: the harness wait's last look, which logs why.
static function bool ClickRow(name ListName, string Which, bool bLast)
{
	local UIList List;
	local UIMechaListItem Item;
	local int Row;

	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'UIList', List)
	{
		if (List.MCName != ListName || !(Which ~= "button" ? ScriptShown(List) : class'CoopDrawn'.static.Drawn(List)))
		{
			continue;
		}
		Row = int(Which);
		if (Which ~= "button")
		{
			for (Row = 0; Row < List.GetItemCount(); Row++)
			{
				Item = UIMechaListItem(List.GetItem(Row));
				if (Item != none && Item.Button != none && Item.OnButtonClickedCallback != none)
				{
					break;
				}
			}
		}
		Item = UIMechaListItem(List.GetItem(Row));
		if (Item != none && Item.Button != none && Item.OnButtonClickedCallback != none)
		{
			Item.OnButtonClickDelegate(Item.Button);
		}
		else if (Item != none && (CoopActionRow(Item) != none || CoopPickRow(Item) != none || Item.OnClickDelegate != none))
		{
			Item.Click();
		}
		else if (List.GetItem(Row) != none && List.OnItemClicked != none)
		{
			List.OnItemClicked(List, Row);
		}
		else
		{
			if (bLast)
			{
				`log("gallery: clickrow" @ ListName @ Row @ "failed: the row has no click",, 'CoopGallery');
			}
			return false;
		}
		`log("gallery: clickrow" @ ListName @ Row,, 'CoopGallery');
		return true;
	}
	if (bLast)
	{
		`log("gallery: clickrow" @ ListName @ Which @ "failed: no such list drawn",, 'CoopGallery');
	}
	return false;
}
