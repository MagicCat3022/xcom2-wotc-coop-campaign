//---------------------------------------------------------------------------------------
//  FILE:    CoopCutsceneSkip.uc
//  PURPOSE: Test runs only: skips each cutscene as soon as it starts, the way a player's skip key does, so a
//           test spends no time watching it. CoopHarness spawns it on every map when it has steps and
//           bSkipCutscenes is set; coopkit sets it unless a scenario keeps its cutscenes.
//           - Movies (CIN_ Binks): stopped with XComEngine.StopCurrentMovie, as the skip key stops them, also
//             those the game lets no player skip ([FullScreenMovie] UnskippableMovies: the final mission's end
//             movie, which plays while the Avenger loads). A narrative moment's movie blocks the game until its
//             end (UIPlayMovie waits for it), so this actor puts CoopCutsceneNarrativeMgr in place of the game's
//             narrative manager, which plays the movie without that wait.
//           - A new campaign's first movie, CIN_XP_PreIntro: UIShellDifficulty.StartIntroMovie plays it and waits for
//             its end inside one script call (XComEngine.WaitForMovie), which holds the game thread, so no poll runs
//             while it plays (150.9 s). The skip clears that function's timer before it fires and runs the rest of
//             the function: the intro as the loading movie of the next map, which SkipMovie stops.
//           - Matinees of tactical visualization actions (X2Action_PlayMatinee: the drop-ship intro, Chosen
//             reveals, ADVENT troop drops): CANCELMATINEE, the command the Escape key runs. A matinee that is
//             still playing after it (not skippable) jumps to its end, firing its events on the way.
//           Each skip logs "cutscene skipped <name> after <s> s" ('CoopHarness') and a "cutscene" harness event.
//---------------------------------------------------------------------------------------
class CoopCutsceneSkip extends Actor;

const POLL_SECONDS = 0.1f;

var float LastPollAt;            // RealTimeSeconds of the previous poll
var SeqAct_Interp Cancelled;     // the matinee CANCELMATINEE was sent for at the previous poll
var string CancelledName;
var float CancelledAt;           // its position then
// a skip is tried once: a movie or matinee that plays on after it is left alone until it ends
var string Stopped;
var SeqAct_Interp Jumped;

static function EnsureSpawned(Actor Spawner)
{
	local CoopCutsceneSkip Skip;

	foreach Spawner.AllActors(class'CoopCutsceneSkip', Skip)
	{
		return;
	}
	Spawner.Spawn(class'CoopCutsceneSkip');
}

event PostBeginPlay()
{
	super.PostBeginPlay();
	`log("cutscene skip on map=" $ WorldInfo.GetMapName(),, 'CoopHarness');
	LastPollAt = WorldInfo.RealTimeSeconds;
	SetTimer(POLL_SECONDS, true, nameof(Poll));
}

function Poll()
{
	UseNarrativeMgr();
	SkipPreIntro();
	SkipMovie();
	SkipMatinee();
	LastPollAt = WorldInfo.RealTimeSeconds;
}

// UIShellDifficulty.OnDifficultyConfirm sets the 0.6 s timer StartIntroMovie, which plays CIN_XP_PreIntro, waits
// for it, then plays CIN_TP_Intro as the loading movie of the map its next timer opens (the Avenger, or the tutorial's
// save). This runs that last part in place of the timer.
function SkipPreIntro()
{
	local UIShellDifficulty Screen;

	foreach DynamicActors(class'UIShellDifficulty', Screen)
	{
		if (Screen.IsTimerActive('StartIntroMovie'))
		{
			Screen.ClearTimer('StartIntroMovie');
			`XENGINE.PlaySpecificLoadingMovie("CIN_TP_Intro.bk2", "X2_001_Intro");
			`XENGINE.PlayLoadMapMovie(-1);
			Skipped("CIN_XP_PreIntro", 0, "movie, not started (UIShellDifficulty.StartIntroMovie)");
		}
	}
}

// Swaps in CoopCutsceneNarrativeMgr between narratives only: a conversation the game's manager has queued or
// plays stays with it.
function UseNarrativeMgr()
{
	local XComPlayerController PC;
	local UINarrativeMgr Mgr;
	local CoopCutsceneNarrativeMgr Ours;

	PC = XComPlayerController(GetALocalPlayerController());
	if (PC == none || PC.Pres == none)
	{
		return;
	}
	Mgr = PC.Pres.m_kNarrativeUIMgr;
	if (Mgr == none || CoopCutsceneNarrativeMgr(Mgr) != none || Mgr.bActivelyPlayingConversation
		|| Mgr.PendingConversations.Length > 0 || Mgr.m_arrConversations.Length > 0
		|| Mgr.m_arrVOOnlyConversations.Length > 0 || Mgr.PendingPreloadConversations.Length > 0)
	{
		return;
	}
	Ours = new(PC.Pres) class'CoopCutsceneNarrativeMgr';
	Ours.PreloadedConversations = Mgr.PreloadedConversations;
	Ours.bPodRevealHappend = Mgr.bPodRevealHappend;
	Ours.LastVOTime = Mgr.LastVOTime;
	Ours.bPaused = Mgr.bPaused;
	PC.Pres.m_kNarrativeUIMgr = Ours;
	`log("cutscene skip: narrative movies play without blocking the game on" @ WorldInfo.GetMapName(),, 'CoopHarness');
}

function SkipMovie()
{
	local string Movie;

	Movie = class'Engine'.static.GetLastMovieName();
	// loading screens are 1080_ movies; CIN_XP_UI_LogoSpin is the spinner of a mission load
	if (!(Left(Movie, 4) ~= "CIN_") || InStr(Movie, "_UI_") != INDEX_NONE || !class'XComEngine'.static.IsMoviePlaying(Movie))
	{
		Stopped = "";
		return;
	}
	if (Movie == Stopped)
	{
		return;
	}
	Stopped = Movie;
	class'XComEngine'.static.StopCurrentMovie();
	// it was not playing at the previous poll: that is the most it can have played
	Skipped(Movie, WorldInfo.RealTimeSeconds - LastPollAt, "movie");
}

function SkipMatinee()
{
	local XComTacticalController PC;
	local X2Action_PlayMatinee Action;
	local SeqAct_Interp Matinee;

	PC = XComTacticalController(GetALocalPlayerController());
	if (Jumped != none && !Jumped.bIsPlaying)
	{
		Jumped = none;
	}
	if (Cancelled != none)
	{
		if (Cancelled.bIsPlaying && Cancelled.InterpData != none && Cancelled.Position < Cancelled.InterpData.InterpLength - 0.05f)
		{
			Cancelled.SetPosition(Cancelled.InterpData.InterpLength);
			Jumped = Cancelled;
			Skipped(CancelledName, CancelledAt, "matinee not skippable: jumped to its end");
		}
		else
		{
			Skipped(CancelledName, CancelledAt, "matinee, CANCELMATINEE");
		}
		Cancelled = none;
		return;
	}
	// a matinee action puts the player in cinematic mode while it plays
	if (PC == none || !PC.m_bInCinematicMode)
	{
		return;
	}
	foreach DynamicActors(class'X2Action_PlayMatinee', Action)
	{
		foreach Action.Matinees(Matinee)
		{
			if (Matinee != none && Matinee != Jumped && Matinee.bIsPlaying && !Matinee.bLooping && Matinee.InterpData != none
				&& Matinee.Position < Matinee.InterpData.InterpLength - 0.05f)
			{
				Cancelled = Matinee;
				CancelledAt = Matinee.Position;
				CancelledName = Action.Class.Name $ ":" $ (Matinee.ObjComment != "" ? Matinee.ObjComment : string(Matinee.Name))
					$ " (" $ Seconds(Matinee.InterpData.InterpLength) $ " s long)";
				PC.ConsoleCommand("CANCELMATINEE 0");
				return;
			}
		}
	}
}

static function string Seconds(float S)
{
	return int(S) $ "." $ (int(S * 10) - int(S) * 10);
}

function Skipped(string What, float After, string How)
{
	`log("cutscene skipped" @ What @ "after" @ Seconds(After) @ "s:" @ How,, 'CoopHarness');
	class'CoopHarness'.static.EnsureSpawned(self).TestEvent("cutscene", class'CoopHarness'.static.JStr("name", What)
		$ "," $ class'CoopHarness'.static.JStr("after", Seconds(After)) $ "," $ class'CoopHarness'.static.JStr("how", How));
}

defaultproperties
{
	// polls while the world is paused too, as CoopHarness does
	bAlwaysTick=true
}
