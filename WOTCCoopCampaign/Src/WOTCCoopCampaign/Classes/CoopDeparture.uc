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
//---------------------------------------------------------------------------------------
class CoopDeparture extends Actor;

// A departure whose map change has not come this many seconds after the pause (a mission map this game lacks, a save
// that did not load, a caller that changed its mind) failed: the world runs again.
const STUCK_SECONDS = 30;

var string What;           // the departure, for the log
var name By;               // the function that leaves: it calls Hold again once the pause is over
var float PausedAt;        // WorldInfo.RealTimeSeconds when the world was paused for it
var float LeaveAt;         // ... when the pause is over
var bool bPausedHere;      // the world ran until this departure paused it (not the pause menu)
var bool bLeft;            // Hold let its caller leave

// What: the departure, for the log. By: the function that leaves, which calls Hold first. Caller: the object By
// belongs to (the test bot); none for the static functions Due knows.
// True: the world is paused now for this departure (or for another one under way), and By runs again once the pause is
// over. False: leave now: at once off the Avenger, else once the pause is over (the line logged here says how long).
static function bool Hold(string InWhat, name InBy, optional Object Caller)
{
	local WorldInfo WI;
	local CoopDeparture Departure;
	local float Pause;

	WI = class'WorldInfo'.static.GetWorldInfo();
	Departure = Find();
	if (Departure != none)
	{
		// after a departure this map already waits for its change (a save load reads the file first), paused
		if (Departure.bLeft)
		{
			return false;
		}
		if (Departure.By != InBy)
		{
			`log("leaving the Avenger:" @ InWhat @ "dropped:" @ Departure.What @ "is under way",, 'CoopDeparture');
			return true;
		}
		// a second call before the pause is over (the host sent the campaign again) leaves with the first
		if (WI.RealTimeSeconds < Departure.LeaveAt - 0.1)
		{
			return true;
		}
		Departure.Leave();
		return false;
	}
	if (XComHeadquartersGame(WI.Game) == none)
	{
		return false;
	}
	Pause = class'CoopLink'.default.QuietLeaveSeconds;
	Departure = WI.Spawn(class'CoopDeparture');
	Departure.What = InWhat;
	Departure.By = InBy;
	Departure.bPausedHere = PauseWorld();
	Departure.PausedAt = WI.RealTimeSeconds;
	Departure.LeaveAt = Departure.PausedAt + Pause;
	if (Caller != none)
	{
		Departure.SetTimer(Pause, false, InBy, Caller);
	}
	else
	{
		Departure.SetTimer(Pause, false, nameof(Due));
	}
	Departure.SetTimer(Pause + STUCK_SECONDS, false, nameof(Stuck));
	return true;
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

function Leave()
{
	bLeft = true;
	`log("leaving the Avenger: paused" @ Tenths(WorldInfo.RealTimeSeconds - PausedAt) @ "s before" @ What,, 'CoopDeparture');
}

// the pause is over: the mod's own departure leaves (its function calls Hold, which lets it go)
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
	}
}

function Stuck()
{
	`log("leaving the Avenger:" @ What @ (bLeft ? "left" : "never left") @ WorldInfo.GetMapName() @ "within"
		@ STUCK_SECONDS @ "s of the pause: the world runs again",, 'CoopDeparture');
	if (bPausedHere)
	{
		WorldInfo.Pauser = none;
	}
	Destroy();
}

defaultproperties
{
	bAlwaysTick=true    // its timers run while the world is paused
}
