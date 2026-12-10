//---------------------------------------------------------------------------------------
//  FILE:    CoopDeparture.uc
//  PURPOSE: Every map change the mod or its test bot starts from a running Avenger waits here first, with the world
//           paused (Hold). The game's handler for a matinee sound's Wwise callback (XCom2.exe+0xa7d5b0, callback type
//           8, on the AK::EventManager thread) reads GWorld (XCom2.exe RVA 0x1E27388) with no check, and
//           UGameEngine::LoadMap sets GWorld to null while it unloads the old map (+0x4dff2c) until the new map's
//           package has loaded (+0x4e11b7). A sound an Avenger matinee posted in the last frames before the unload
//           then crashes the game at XCom2.exe+0x6d0695 (UWorld::GetWorldInfo on a null world), with no crash record.
//           In the lab runs of 2026-12-01 to 06 that crash ended 7 of 329 departures from a running Avenger that left
//           at once, and none of 1,834 that paused the world first (dumps XCom2.exe.5188, 185412, 181544, 2828). A
//           paused world runs no Kismet or matinee, so nothing new is posted, and after CoopLink.QuietLeaveSeconds the
//           callbacks already queued are done. CoopLink.StartQuietLeave, a guest's way to the main menu, pauses the
//           same way (PauseWorld).
//           One actor per departure; the map change destroys it. While it exists CoopLink.Tick starts nothing new.
//           Fire, the departure's own timer, says when the pause is over; Answer reads only its verdict (bDue), never
//           the clock. A timer also counts the frame it was set in, so after a long frame it fires before
//           WorldInfo.RealTimeSeconds has moved on by the pause. In run 20261206-044152-test_login_after_block-ls9l1cqq
//           the timers ran 0.11 s ahead of that clock; the caller's call came 0.89 s into the 1 s pause, a check of the
//           clock took it for an early second call, and the departure was lost with no line (Answer).
//           The host's mission launch (CoopStrategy) sets its timer in a long frame: the frame starts the loading movie
//           and closes the network. In five runs of 2026-12-07 the 1 s timer fired 0.4 to 0.6 s after the pause by
//           that clock. In run 20261207-173215-test_mission-fwsbv8aa the frame ran 0.6 s before the pause.
//           So Fire sets itself again until WorldInfo.RealTimeSeconds has also moved on by the pause, and no pause is
//           shorter than the one the lab data supports.
//           The player never sees the paused Avenger (Cover): a pause that nothing on the screen covers (the Avenger's
//           UI, the credits, the pause menu) runs under the game's loading movie, started as the pause begins. It is
//           the movie the map change plays next (XComEngine.PlayLoadMapMovie(-1), as UGameEngine::LoadMap does), and it
//           goes on through the map's load, so the player sees one loading movie from the departure to the next map.
//           Before, the guest's Avenger stood still for the 1 s pause after the host's campaign came (a player joined,
//           a resync), and the credits stood still after their Back button, before the movie of the map change.
//           A save being written (XComOnlineEventMgr.CheckpointIsSerializing) keeps a copy of the history, outered to
//           this world, in the root set until it completes (CoopAction_TransferToNewMission). A map load before then
//           cannot collect the old world and crashes the game: "World ... not cleaned up by garbage collection"
//           (UnGame.cpp:3107). In run 20261210-093000-test_transfer_during_save[coop]-ifez6s8w the host's launch left
//           5 s into the autosave of its 12 MB campaign and crashed so. Fire waits for such a save once the pause is
//           over (WaitsForSave); after SAVE_WAIT_SECONDS the departure leaves whatever the save does.
//---------------------------------------------------------------------------------------
class CoopDeparture extends Actor;

// A departure whose map change has not come this many seconds after the pause and its wait for a save (a mission map
// this game lacks, a save that did not load, a caller that changed its mind) failed: the world runs again.
const STUCK_SECONDS = 30;
// the longest a departure waits for a save being written (WaitsForSave), as the transfer does
// (CoopAction_TransferToNewMission.MaxSaveWait)
const SAVE_WAIT_SECONDS = 60;

// Answer: what Hold does with a call while a departure is under way
const ANSWER_WAIT = 0;     // the departure's pause runs: the call waits, and the departure leaves once it is over
const ANSWER_LEAVE = 1;    // the pause is over: the caller leaves now
const ANSWER_DROP = 2;     // another departure is under way: this call is dropped
const ANSWER_GONE = 3;     // the departure has left and this map waits for its change: the caller goes on at once

var string What;           // the departure, for the log
var name By;               // the function that leaves: it calls Hold again once the pause is over
var Object Caller;         // the object By belongs to (the test bot); none for the static functions Due knows
var float PausedAt;        // WorldInfo.RealTimeSeconds when the world was paused for it
var bool bPausedHere;      // the world ran until this departure paused it (not the pause menu)
var bool bDue;             // its pause is over (Fire)
var bool bLeft;            // Hold let its caller leave
var bool bMovieHere;       // Cover started the game's loading movie for this departure's pause
var float SaveWaitFrom;    // WorldInfo.RealTimeSeconds when Fire found a save being written; 0: none found

// What: the departure, for the log. By: the function that leaves, which calls Hold first. Caller: the object By
// belongs to (the test bot); none for the static functions Due knows.
// True: the world is paused now for this departure (or for another one under way), and By runs again once the pause is
// over. False: leave now: at once off the Avenger, else once the pause is over (the line logged here says how long).
static function bool Hold(string InWhat, name InBy, optional Object InCaller)
{
	local WorldInfo WI;
	local CoopDeparture Departure;
	local float Pause;
	local int Reply;

	WI = class'WorldInfo'.static.GetWorldInfo();
	Departure = Find();
	if (Departure != none)
	{
		Reply = Answer(Departure.By, Departure.What, Departure.bDue, Departure.bLeft, InBy, InWhat,
			WI.RealTimeSeconds - Departure.PausedAt);
		if (Reply == ANSWER_LEAVE)
		{
			Departure.bLeft = true;
		}
		return Reply == ANSWER_WAIT || Reply == ANSWER_DROP;
	}
	if (XComHeadquartersGame(WI.Game) == none)
	{
		return false;
	}
	Pause = class'CoopLink'.default.QuietLeaveSeconds;
	Departure = WI.Spawn(class'CoopDeparture');
	Departure.What = InWhat;
	Departure.By = InBy;
	Departure.Caller = InCaller;
	Departure.Cover();
	Departure.bPausedHere = PauseWorld();
	Departure.PausedAt = WI.RealTimeSeconds;
	Departure.SetTimer(Pause, false, nameof(Fire));
	Departure.SetTimer(Pause + STUCK_SECONDS, false, nameof(Stuck));
	return true;
}

// Before the world's pause: the player sees a movie that plays (the launch's loading movie), the co-op loading screen,
// or the black of the camera's fade (the launch of the final mission); else the game's loading movie starts here (the
// class header). Logs which, naming the departure.
function Cover()
{
	local PlayerController PC;
	local string Movie;

	Movie = class'Engine'.static.GetLastMovieName();
	if (class'XComEngine'.static.IsLoadingMoviePlaying())
	{
		`log("leaving the Avenger: the world pauses under the loading movie" @ Movie @ "before" @ What,, 'CoopDeparture');
		return;
	}
	if (class'XComEngine'.static.IsAnyMoviePlaying())
	{
		`log("leaving the Avenger: the world pauses under the movie" @ Movie @ "before" @ What,, 'CoopDeparture');
		return;
	}
	if (class'CoopMissionLoading'.default.bActive)
	{
		`log("leaving the Avenger: the world pauses under the co-op loading screen before" @ What,, 'CoopDeparture');
		return;
	}
	PC = GetALocalPlayerController();
	if (PC != none && PC.PlayerCamera != none && PC.PlayerCamera.bEnableFading && PC.PlayerCamera.FadeAmount >= 1)
	{
		`log("leaving the Avenger: the world pauses under a black screen before" @ What,, 'CoopDeparture');
		return;
	}
	`XENGINE.PlayLoadMapMovie(-1);
	Movie = class'Engine'.static.GetLastMovieName();
	if (!class'XComEngine'.static.IsAnyMoviePlaying())
	{
		`log("leaving the Avenger: the world pauses over the Avenger before" @ What $ ": the game's loading movie did not"
			@ "start (XComEngine.PlayLoadMapMovie)",, 'CoopDeparture');
		return;
	}
	bMovieHere = true;
	if (!class'XComEngine'.static.IsLoadingMoviePlaying())
	{
		// the Avenger's load waits for the end of a movie the engine does not count as a loading movie (XGStrategy's
		// StartingFromTactical)
		`log("leaving the Avenger: the world pauses under the movie" @ Movie $ ", started for the pause, before" @ What
			$ "; the engine does not count it as a loading movie",, 'CoopDeparture');
		return;
	}
	`log("leaving the Avenger: the world pauses under the game's loading movie" @ Movie $ ", started for the pause,"
		@ "before" @ What,, 'CoopDeparture');
}

// Hold, a call while a departure is under way. By, What: the departure's. bDue: its pause is over (its timer fired).
// bLeft: it has left. InBy, InWhat: the call's. Paused: wall-clock seconds since the pause, for the log only: the
// timer, not that clock, says when the pause is over (the class header). Every answer but ANSWER_GONE logs a line.
static function int Answer(name By, string What, bool bDue, bool bLeft, name InBy, string InWhat, float Paused)
{
	if (bLeft)
	{
		// after a departure this map already waits for its change (a save load reads the file first), paused
		return ANSWER_GONE;
	}
	if (By != InBy)
	{
		`log("leaving the Avenger:" @ InWhat @ "dropped:" @ What @ "is under way",, 'CoopDeparture');
		return ANSWER_DROP;
	}
	if (!bDue)
	{
		// a second call before the pause is over (the host sent the campaign again) leaves with the first
		`log("leaving the Avenger:" @ InWhat @ "called again" @ Tenths(Paused) @ "s into the pause: it leaves once the"
			@ "pause is over",, 'CoopDeparture');
		return ANSWER_WAIT;
	}
	`log("leaving the Avenger: paused" @ Tenths(Paused) @ "s before" @ What,, 'CoopDeparture');
	return ANSWER_LEAVE;
}

// What the pause menu's pause does to the world, without the menu: Kismet, matinees and every actor that does not tick
// while paused (bAlwaysTick) stop; network data still comes in. False: the world was paused already, or cannot be.
static function bool PauseWorld()
{
	local WorldInfo WI;
	local PlayerController PC;

	WI = class'WorldInfo'.static.GetWorldInfo();
	PC = WI.GetALocalPlayerController();
	if (WI.Pauser != none || PC == none || PC.PlayerReplicationInfo == none)
	{
		return false;
	}
	WI.Pauser = PC.PlayerReplicationInfo;
	return true;
}

static function CoopDeparture Find()
{
	local CoopDeparture Departure;

	foreach class'WorldInfo'.static.GetWorldInfo().DynamicActors(class'CoopDeparture', Departure)
	{
		return Departure;
	}
	return none;
}

// CoopLink.Tick: the world is paused for a departure from this map
static function bool Pending()
{
	return Find() != none;
}

// "1.2": seconds to a tenth
static function string Tenths(float Seconds)
{
	local int T;

	T = int(Seconds * 10 + 0.5);
	return (T / 10) $ "." $ (T % 10);
}

// The departure's pause is over once its timer has fired, the wall clock has moved on by the pause and no save is
// being written (the class header): its function runs again, and Hold lets it leave (Answer). The caller's own
// function runs from a timer in the next frame, with the pause already over.
function Fire()
{
	local float Left;

	Left = class'CoopLink'.default.QuietLeaveSeconds - (WorldInfo.RealTimeSeconds - PausedAt);
	if (Left > 0)
	{
		SetTimer(Left, false, nameof(Fire));
		return;
	}
	if (WaitsForSave())
	{
		return;
	}
	bDue = true;
	if (Caller != none)
	{
		SetTimer(0.001, false, By, Caller);
	}
	else
	{
		Due();
	}
}

// Fire, once the wall clock has moved on by the pause. True: a save is being written, and Fire runs again in 0.1 s.
// False: the departure leaves; after a wait the line logged here says how long it was and whether the save was
// written. Stuck stays armed throughout: SAVE_WAIT_SECONDS and STUCK_SECONDS after the wait's start, then
// STUCK_SECONDS after its end.
function bool WaitsForSave()
{
	local bool bWriting;
	local float Waited;

	bWriting = `ONLINEEVENTMGR.CheckpointIsSerializing;
	if (SaveWaitFrom == 0)
	{
		if (!bWriting)
		{
			return false;
		}
		SaveWaitFrom = WorldInfo.RealTimeSeconds;
		SetTimer(SAVE_WAIT_SECONDS + STUCK_SECONDS, false, nameof(Stuck));
		`log("leaving the Avenger:" @ What @ "waits for the save being written",, 'CoopDeparture');
	}
	Waited = WorldInfo.RealTimeSeconds - SaveWaitFrom;
	if (bWriting && Waited < SAVE_WAIT_SECONDS)
	{
		SetTimer(0.1, false, nameof(Fire));
		return true;
	}
	SetTimer(STUCK_SECONDS, false, nameof(Stuck));
	`log("leaving the Avenger:" @ What @ "waited" @ Tenths(Waited) @ "s for the save; save written="
		$ (bWriting ? "false" : "true"),, 'CoopDeparture');
	return false;
}

// the mod's own departures (its function calls Hold, which lets it go)
function Due()
{
	switch (By)
	{
		case 'EnterAvengerAsGuest':
			class'CoopTacticalNet'.static.EnterAvengerAsGuest();
			break;
		case 'LoadMissionAsWatcher':
			class'CoopTacticalNet'.static.LoadMissionAsWatcher();
			break;
		default:
			`log("leaving the Avenger:" @ What @ "dropped: no caller for" @ By,, 'CoopDeparture');
	}
}

function Stuck()
{
	local string Why;

	if (bLeft)
	{
		Why = "left, but this game is still on";
	}
	else if (bDue)
	{
		Why = "was dropped: its pause ended and its caller never came back; this game is still on";
	}
	else
	{
		Why = "was dropped: its pause never ended; this game is still on";
	}
	`log("leaving the Avenger:" @ What @ Why @ WorldInfo.GetMapName() @ STUCK_SECONDS @ "s after the pause: the world"
		@ "runs again" $ (bMovieHere ? ", and the loading movie started for the pause stops" : ""),, 'CoopDeparture');
	if (bPausedHere)
	{
		WorldInfo.Pauser = none;
	}
	if (bMovieHere)
	{
		// what XComPresentationLayerBase.HideLoadingScreen does, for any movie name
		class'Engine'.static.StopMovie(false);
		class'Helpers'.static.SetGameRenderingEnabled(true, 0);
	}
	Destroy();
}

defaultproperties
{
	bAlwaysTick=true    // its timers run while the world is paused
}
