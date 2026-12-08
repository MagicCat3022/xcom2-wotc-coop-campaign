//---------------------------------------------------------------------------------------
//  FILE:    CoopEndScreenSkip.uc
//  PURPOSE: Test runs only: continues a guest's post-mission screens the way its player's Continue does, SHOW_SECONDS
//           after each one shows, so that a test that does not look at them goes on as before: the mission summary on
//           the mission map (CoopMissionSummaryView: the guest's leave waits for it), then the line-up, the loot and the
//           rewards recap on the Avenger (CoopAfterActionView, CoopLootRecoveredView, CoopRewardsRecapView). The line-up
//           takes its Continue once it shows its soldiers (the game's PostM_ShowSoldierHUD, or its 10 s fallback), as a
//           player's. CoopHarness spawns it on every map when it has steps and bSkipEndScreens is set; coopkit sets it
//           unless a scenario keeps the end screens. Each continue logs "end screen continued <class> after <s> s".
//           A test that keeps them continues one with @endscreen (Run).
//---------------------------------------------------------------------------------------
class CoopEndScreenSkip extends Actor;

const POLL_SECONDS = 0.25f;
const SHOW_SECONDS = 1.0f;

var UIScreen Seen;      // the guest's screen on top at the last poll
var float SeenAt;       // RealTimeSeconds when it came on top

static function EnsureSpawned(Actor Spawner)
{
	local CoopEndScreenSkip Skip;

	foreach Spawner.AllActors(class'CoopEndScreenSkip', Skip)
	{
		return;
	}
	Spawner.Spawn(class'CoopEndScreenSkip');
}

event PostBeginPlay()
{
	super.PostBeginPlay();
	SetTimer(POLL_SECONDS, true, nameof(Poll));
}

function Poll()
{
	local XComPresentationLayerBase Pres;
	local UIScreen Top;

	Pres = XComPlayerController(GetALocalPlayerController()).Pres;
	if (Pres == none || Pres.ScreenStack == none)
	{
		return;
	}
	// script warnings (UIRedScreen: the lab starts the game without -noRedScreens) over the guest's screens
	if (Pres.ScreenStack.IsCurrentClass(class'UIRedScreen')
		&& (class'CoopMissionSummaryView'.static.IsUp() || class'CoopDebrief'.static.ScreensUp()))
	{
		class'CoopContentTests'.static.CloseRedScreens();
	}
	Top = Pres.ScreenStack.GetCurrentScreen();
	if (!IsEndScreen(Top))
	{
		Seen = none;
		return;
	}
	if (Top != Seen)
	{
		Seen = Top;
		SeenAt = WorldInfo.RealTimeSeconds;
		return;
	}
	if (WorldInfo.RealTimeSeconds - SeenAt < SHOW_SECONDS)
	{
		return;
	}
	if (!ContinueScreen(Top))
	{
		return;
	}
	`log("end screen continued" @ Top.Class.Name @ "after" @ (WorldInfo.RealTimeSeconds - SeenAt) @ "s",, 'CoopHarness');
	Seen = none;
}

// Returns false for commands this class does not know.
static function bool Run(string Cmd)
{
	local XComPresentationLayerBase Pres;
	local UIScreen Top;

	if (Cmd ~= "endscreen")
	{
		// "@endscreen": the guest's post-mission screen on top continues as its player's Continue does (wait for it
		// first: @waitscreen, or @waitpostmission UIAfterAction for a line-up that shows its soldiers)
		Pres = `PRESBASE;
		Top = Pres.ScreenStack.GetCurrentScreen();
		if (IsEndScreen(Top) && ContinueScreen(Top))
		{
			`log("endscreen: continued" @ Top.Class.Name,, 'CoopHarness');
		}
		else
		{
			`log("endscreen: no guest post-mission screen takes a Continue on top:"
				@ (Top != none ? string(Top.Class.Name) : "none"),, 'CoopHarness');
		}
		return true;
	}
	return false;
}

// The guest's post-mission screen's Continue, as its player's; false for a line-up that takes no input yet (its
// soldiers walk up until the game's PostM_ShowSoldierHUD, or its 10 s fallback)
static function bool ContinueScreen(UIScreen Top)
{
	if (CoopAfterActionView(Top) != none)
	{
		if (!CoopAfterActionView(Top).bRecievedShowHUDRemoteEvent && !CoopAfterActionView(Top).bForceHelpActivate)
		{
			return false;
		}
		CoopAfterActionView(Top).OnContinue();
	}
	else if (CoopRewardsRecapView(Top) != none)
	{
		CoopRewardsRecapView(Top).OnContinue();
	}
	else
	{
		Top.CloseScreen();
	}
	return true;
}

static function bool IsEndScreen(UIScreen Screen)
{
	return CoopMissionSummaryView(Screen) != none || CoopAfterActionView(Screen) != none
		|| CoopLootRecoveredView(Screen) != none || CoopRewardsRecapView(Screen) != none;
}

defaultproperties
{
	bAlwaysTick=true    // the guest's mission map stays paused under the summary (CoopLink.StartQuietLeave)
}
