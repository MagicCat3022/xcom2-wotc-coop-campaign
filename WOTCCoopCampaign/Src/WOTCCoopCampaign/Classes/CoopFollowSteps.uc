//---------------------------------------------------------------------------------------
//  FILE:    CoopFollowSteps.uc
//  PURPOSE: Harness commands for follow mode (CoopFollow):
//           @follow on|off      a click on the "Follow <name>" button once it shows, or on the bar's "Stop following"
//           @waitfollow C [S]   holds the step list until the follower shows the latest chain and it ends with a
//                               screen of class C ("base": no screen), at most S seconds (default 30)
//           @followframes       the frames line (history, remote, local)
//           @followclick        a left click on a list row or button of the top mirrored screen (ClickTarget)
//           @followkey          Enter, A and Escape, pressed and released, through the game's input
//           @followbar stop|take       a left click on a bar button, as the mouse sends it
//           @followinput        the chat window's input row: whether it is open, has the mouse, and the stack's gate
//           @roomclick R        a left click on the room of facility template R in the Avenger view, as the mouse
//                               sends it; logs the top screen after it
//           @playername N       this copy's player name becomes N, from the main menu on and after map changes
//                               (CoopRoster.TestName); the roster sends it on
//           @fopen, @fselect, @ftab, @fequip, @fupgrade  the holder's screen changes (CoopFollowScreens.Drive)
//           The waits and the input tests hold the harness's step list (CoopHarness.WaitKind). Result lines use the
//           'CoopFollow' tag.
//---------------------------------------------------------------------------------------
class CoopFollowSteps extends Actor;

const BUTTON_WAIT_SECONDS = 120;
const FOLLOW_WAIT_SECONDS = 30;
const POLL_SECONDS = 0.25;
const TEST_SECONDS = 1.0;    // the input tests read the stack this long after the input

var CoopHarness Harness;
var name Mode;               // the wait under way: 'FollowButton', 'Follow' or 'FollowTest'
var name TopClass;           // 'Follow': the class the chain ends with
var float WaitLeft;
var string TestKind;         // 'FollowTest': "click" or "key"
var string TestTop;
var UIScreen TestScreen;
var string TestBefore;
var int TestLocal;

// Returns false for commands this class does not know.
static function bool Run(string Cmd)
{
	local array<string> Parts;
	local CoopFollowSteps Steps;

	Parts = SplitString(Cmd, " ", true);
	if (Parts.Length == 0)
	{
		return false;
	}
	if (Parts[0] ~= "fopen" || Parts[0] ~= "fselect" || Parts[0] ~= "ftab" || Parts[0] ~= "fequip" || Parts[0] ~= "fupgrade")
	{
		// the lab starts the game without -noRedScreens, and the stack keeps a script-warning screen above every
		// screen pushed after it: the step is for the player's screen under it
		class'CoopContentTests'.static.CloseRedScreens();
		if (!class'CoopFollowScreens'.static.Drive(Cmd))
		{
			`log("fdrive:" @ Cmd @ "failed: no screen family takes it",, 'CoopFollow');
		}
	}
	else if (Parts[0] ~= "follow" && Parts.Length > 1)
	{
		if (Parts[1] ~= "on")
		{
			EnsureSpawned().StartWait('FollowButton', BUTTON_WAIT_SECONDS);
		}
		else
		{
			FollowOff();
		}
	}
	else if (Parts[0] ~= "waitfollow" && Parts.Length > 1)
	{
		Steps = EnsureSpawned();
		Steps.TopClass = name(Parts[1]);
		Steps.StartWait('Follow', Parts.Length > 2 ? float(Parts[2]) : float(FOLLOW_WAIT_SECONDS));
	}
	else if (Parts[0] ~= "followframes")
	{
		class'CoopFollow'.static.LogFrames();
	}
	else if (Parts[0] ~= "followclick")
	{
		EnsureSpawned().InputTest("click");
	}
	else if (Parts[0] ~= "followkey")
	{
		EnsureSpawned().InputTest("key");
	}
	else if (Parts[0] ~= "followbar" && Parts.Length > 1)
	{
		BarClick(Parts[1]);
	}
	else if (Parts[0] ~= "followinput")
	{
		LogChatInput();
	}
	else if (Parts[0] ~= "roomclick" && Parts.Length > 1)
	{
		RoomClick(name(Parts[1]));
	}
	else if (Parts[0] ~= "playername" && Parts.Length > 1)
	{
		SetPlayerName(Mid(Cmd, Len(Parts[0]) + 1));
	}
	else
	{
		return false;
	}
	return true;
}

// The name CoopRoster.LocalName reads; the roster's tick takes it as this player's name and sends it to the others.
static function SetPlayerName(string PlayerName)
{
	class'CoopRoster'.default.TestName = PlayerName;
	`log("playername" @ class'CoopRoster'.static.LocalName(),, 'CoopFollow');
}

static function CoopFollowSteps EnsureSpawned()
{
	local CoopFollowSteps Steps;
	local WorldInfo WI;

	WI = class'WorldInfo'.static.GetWorldInfo();
	foreach WI.AllActors(class'CoopFollowSteps', Steps)
	{
		return Steps;
	}
	return WI.Spawn(class'CoopFollowSteps');
}

static function FollowOff()
{
	local CoopFollowBar Bar;

	Bar = class'CoopFollowBar'.static.Find();
	if (Bar == none || !class'CoopFollow'.static.IsFollowing())
	{
		`log("follow off: not following",, 'CoopFollow');
		return;
	}
	Bar.StopButton.OnClickedDelegate(Bar.StopButton);
}

// The mouse's click as UIMovie passes it on: the button runs its delegate only when the bar shows.
static function BarClick(string Which)
{
	local CoopFollowBar Bar;
	local UIButton Button;

	Bar = class'CoopFollowBar'.static.Find();
	if (Bar != none)
	{
		Button = Which ~= "stop" ? Bar.StopButton : (Which ~= "take" ? Bar.TakeButton : none);
	}
	if (Button == none)
	{
		`log("followbar" @ Which @ "failed: no such button",, 'CoopFollow');
		return;
	}
	Bar.Movie.FlashRaiseMouseEvent(string(Button.MCPath), class'UIUtilities_Input'.const.FXS_L_MOUSE_DOWN, "");
	Bar.Movie.FlashRaiseMouseEvent(string(Button.MCPath), class'UIUtilities_Input'.const.FXS_L_MOUSE_UP, "");
	`log("followbar" @ Which @ "clicked following=" $ class'CoopHarness'.static.BoolStr(class'CoopFollow'.static.IsFollowing()),, 'CoopFollow');
}

static function LogChatInput()
{
	local UIScreenStack Stack;
	local UIMultiplayerChatManager Chat;

	Stack = class'CoopFollow'.static.FollowStack();
	Chat = class'CoopChat'.static.Find();
	if (Stack == none || !class'CoopChat'.static.IsOpen(Chat))
	{
		`log("follow: chat input failed: not open",, 'CoopFollow');
		return;
	}
	// the row takes the mouse through its movie and the keys through the raw input: the stack's gate stays shut
	`log("follow: chat input open=" $ class'CoopHarness'.static.BoolStr(class'CoopChat'.static.IsOpen(Chat))
		@ "mouse=" $ class'CoopHarness'.static.BoolStr(Chat.bIsFocused || Chat.bProcessMouseEventsIfNotFocused)
		@ "gate=" $ class'CoopHarness'.static.BoolStr(Stack.IsInputBlocked)
		@ "following=" $ class'CoopHarness'.static.BoolStr(class'CoopFollow'.static.IsFollowing()),, 'CoopFollow');
}

// A left click on the room's outline, as UIMovie passes it on: the room's overlay opens the room on the release
// (UIFacilityGrid_FacilityOverlay.OnChildMouseEvent) while the Avenger view takes clicks. The first line names the
// gates the click passes (UIMovie.FlashRaiseMouseEvent, UIFacilityGrid_FacilityOverlay.OnConfirm).
static function RoomClick(name TemplateName)
{
	local UIFacilityGrid_FacilityOverlay Overlay;
	local XComGameState_FacilityXCom Facility;

	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'UIFacilityGrid_FacilityOverlay', Overlay)
	{
		Facility = Overlay.GetFacility();
		if (Facility != none && Facility.GetMyTemplateName() == TemplateName)
		{
			`log("roomclick" @ TemplateName @ "grid focused=" $ class'CoopHarness'.static.BoolStr(Overlay.Screen.bIsFocused)
				@ "mouse=" $ class'CoopHarness'.static.BoolStr(Overlay.Screen.bProcessMouseEventsIfNotFocused)
				@ "locked=" $ class'CoopHarness'.static.BoolStr(Overlay.bLocked)
				@ "mouseactive=" $ class'CoopHarness'.static.BoolStr(Overlay.Movie.MouseActive)
				@ "alttab=" $ class'CoopHarness'.static.BoolStr(XComPlayerController(Overlay.Movie.Pres.Owner).InAltTab()),,
				'CoopFollow');
			Overlay.Movie.FlashRaiseMouseEvent(string(Overlay.BGPanel.MCPath), class'UIUtilities_Input'.const.FXS_L_MOUSE_DOWN, "");
			Overlay.Movie.FlashRaiseMouseEvent(string(Overlay.BGPanel.MCPath), class'UIUtilities_Input'.const.FXS_L_MOUSE_UP, "");
			`log("roomclick" @ TemplateName @ "top=" $ `SCREENSTACK.GetCurrentScreen().Class.Name,, 'CoopFollow');
			return;
		}
	}
	`log("roomclick" @ TemplateName @ "failed: no such room",, 'CoopFollow');
}

function StartWait(name Kind, float Seconds)
{
	Mode = Kind;
	WaitLeft = Seconds;
	Harness = class'CoopHarness'.static.EnsureSpawned(self);
	Harness.WaitKind = Kind;
	`log("wait" @ Kind @ (Kind == 'Follow' ? string(TopClass) : "") @ Seconds $ "s",, 'CoopFollow');
	SetTimer(POLL_SECONDS, true, nameof(PollWait));
	SetTimer(0.001f, false, nameof(CheckWait));    // on the next tick, after the step that started the wait
}

// A poll: the time since the last look comes off the wait, then a look.
function PollWait()
{
	WaitLeft -= POLL_SECONDS;
	CheckWait();
}

function CheckWait()
{
	local array<CoopFollow.FollowEntry> Chain;
	local bool bMet;

	switch (Mode)
	{
	case 'FollowButton':
		if (!class'CoopFollow'.static.IsFollowing())
		{
			class'CoopPlayersPanel'.static.Click(self, 'follow');
		}
		bMet = class'CoopFollow'.static.IsFollowing();
		break;
	case 'Follow':
		bMet = class'CoopFollow'.static.ShowsLatest(TopClass);
		break;
	}
	if (!bMet && WaitLeft > 0)
	{
		return;
	}
	ClearTimer(nameof(PollWait));
	ClearTimer(nameof(CheckWait));
	if (!bMet && Mode == 'Follow')
	{
		Chain = class'CoopFollow'.default.Shown;
		`log("follow: wait for" @ TopClass @ "ran out: shown=" $ class'CoopFollow'.static.ChainString(Chain)
			@ "latest=" $ LatestString() @ "following=" $ class'CoopHarness'.static.BoolStr(class'CoopFollow'.static.IsFollowing()),, 'CoopFollow');
	}
	`log("wait" @ Mode @ (bMet ? "met" : "TIMEOUT"),, 'CoopHarness');
	Harness.TestEvent("wait", class'CoopHarness'.static.JStr("wait", string(Mode)) $ "," $ class'CoopHarness'.static.JStr("result", bMet ? "met" : "timeout"));
	Harness.WaitKind = '';
	Harness.ScheduleNext();
}

static function string LatestString()
{
	local array<CoopFollow.FollowEntry> Chain;

	if (!class'CoopFollow'.default.bHasLatest)
	{
		return "none";
	}
	Chain = class'CoopFollow'.default.LatestChain;
	return class'CoopFollow'.static.ChainString(Chain);
}

// Input the player could give the top mirrored screen; FinishInputTest logs what it changed.
function InputTest(string Kind)
{
	local XComInputBase PlayerInput;
	local UIScreen Top;
	local UIPanel Target;
	local string Why;

	Top = class'CoopFollow'.static.TopMirrored();
	if (!class'CoopFollow'.static.IsFollowing())
	{
		Why = "not following";
	}
	else if (Top == none)
	{
		Why = "no mirrored screen";
	}
	else if (Kind == "click")
	{
		Target = ClickTarget(Top);
		if (Target == none)
		{
			Why = "no clickable panel";
		}
	}
	else
	{
		PlayerInput = XComInputBase(GetALocalPlayerController().PlayerInput);
		if (PlayerInput == none)
		{
			Why = "no player input";
		}
	}
	if (Why != "")
	{
		`log("follow:" @ Kind @ "test failed:" @ Why,, 'CoopFollow');
		return;
	}
	TestKind = Kind;
	TestTop = string(Top.Class.Name);
	TestScreen = Top;
	TestBefore = class'CoopFollow'.static.StackChain();
	TestLocal = class'CoopFollow'.static.LocalFrames();
	if (Target != none)
	{
		`log("follow: click on" @ Target.MCPath,, 'CoopFollow');
		Top.Movie.FlashRaiseMouseEvent(string(Target.MCPath), class'UIUtilities_Input'.const.FXS_L_MOUSE_DOWN, "");
		Top.Movie.FlashRaiseMouseEvent(string(Target.MCPath), class'UIUtilities_Input'.const.FXS_L_MOUSE_UP, "");
	}
	else
	{
		Press(PlayerInput, class'UIUtilities_Input'.const.FXS_KEY_ENTER);
		Press(PlayerInput, class'UIUtilities_Input'.const.FXS_BUTTON_A);
		Press(PlayerInput, class'UIUtilities_Input'.const.FXS_KEY_ESCAPE);
	}
	Mode = 'FollowTest';
	Harness = class'CoopHarness'.static.EnsureSpawned(self);
	Harness.WaitKind = Mode;
	SetTimer(TEST_SECONDS, false, nameof(FinishInputTest));
}

static function Press(XComInputBase PlayerInput, int Cmd)
{
	PlayerInput.InputEvent(Cmd, class'UIUtilities_Input'.const.FXS_ACTION_PRESS);
	PlayerInput.InputEvent(Cmd, class'UIUtilities_Input'.const.FXS_ACTION_RELEASE);
}

// A row of the list the screen's selection comes from, other than the selected one: a click on it selects it or, on
// the Armory main menu, opens its screen. Else the first row of a list the screen shows, else its first button that
// takes clicks.
static function UIPanel ClickTarget(UIScreen Top)
{
	local UIPanel Panel;
	local UIList List;
	local UIButton Button;

	if (UIArmory_Loadout(Top) != none)
	{
		List = UIArmory_Loadout(Top).ActiveList;
	}
	else if (UIArmory_MainMenu(Top) != none)
	{
		List = UIArmory_MainMenu(Top).List;
	}
	else
	{
		List = class'CoopFollowLists'.static.ScreenList(Top);
	}
	if (List != none && List.bIsVisible && List.ItemCount > 1)
	{
		return List.GetItem(List.SelectedIndex == 0 ? 1 : 0);
	}
	foreach Top.ChildPanels(Panel)
	{
		List = UIList(Panel);
		if (List != none && List.bIsVisible && List.ItemCount > 0 && List.GetItem(0) != none)
		{
			return List.GetItem(0);
		}
	}
	foreach Top.ChildPanels(Panel)
	{
		Button = UIButton(Panel);
		if (Button != none && Button.bIsVisible && Button.bIsInited && !Button.IsDisabled)
		{
			return Button;
		}
	}
	return none;
}

// A screen the follower closed and opened again in the second shows as " (reopened)" after the chain.
function FinishInputTest()
{
	`log("follow:" @ TestKind @ "test top=" $ TestTop @ "before=" $ TestBefore @ "after=" $ class'CoopFollow'.static.StackChain()
		$ (class'CoopFollow'.static.TopMirrored() == TestScreen ? "" : " (reopened)")
		@ "frames=" $ (class'CoopFollow'.static.LocalFrames() - TestLocal),, 'CoopFollow');
	TestScreen = none;
	Mode = '';
	Harness.WaitKind = '';
	Harness.ScheduleNext();
}
