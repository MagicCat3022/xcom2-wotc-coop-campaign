//---------------------------------------------------------------------------------------
//  FILE:    CoopFilm.uc
//  PURPOSE: Test runs only: "@film SECONDS FPS" takes the game's screenshot (console "shot", as @shot does) FPS
//           times a second for SECONDS seconds, while the harness goes on with its next steps: a short moving
//           picture of what the copy shows (tests/test_clips.py makes GIFs of it). Every shot the game is asked for
//           in one frame makes one file, so the film asks at most once a tick. Each shot logs "film <n> shot <k>"
//           ('CoopFilm'), so a test knows from the log which screenshot files are the film's and when each was
//           taken. The film closes the script-warning screens (UIRedScreen) as they come, as @shot does. A red screen
//           the game pushes after the film's tick shows in that frame's shot, and the film closes it in its next tick:
//           it then logs "film <n>: red screen on shot <k>" (tests/test_clips.py leaves that shot out) and takes no
//           shot in that tick, as the screens under the red screen come back at their movie's next update.
//           A full-screen movie (a map's loading movie) keeps the game from drawing its frames, and the shots asked
//           for meanwhile make one file at most once it ends (run 20261201-111000-test_clips_mission): the film takes
//           no shot while one plays. A map change ends this actor; the next map's harness spawns it again until the
//           film's time is up (its end is wall-clock time in the class defaults, which survive map changes).
//---------------------------------------------------------------------------------------
class CoopFilm extends Actor config(CoopHarness);

// config only so the defaults may be written: they carry the film over map loads (never saved)
var config float EndsAt;     // wall clock (CoopHarness.WallSeconds) when the film ends; 0 = no film
var config float Interval;   // seconds between two shots
var config int Film;         // the film's number in this process: 1 for the first
var config int Taken;        // the film's shots so far

var float StartedAt;   // WorldInfo.RealTimeSeconds when the film started or came to this map
var float NextAt;      // of the next shot
var float EndAt;       // of the film's end
var int Frames;        // ticks on this map since StartedAt
var bool bShotLastTick;    // the film took a shot in its last tick

// Returns false for commands this class does not know.
static function bool Run(string Cmd)
{
	local array<string> Args;

	if (Left(Cmd, 5) ~= "film ")
	{
		// "@film SECONDS FPS": FPS shots a second (10 if left out) for SECONDS seconds, from now on; the harness's
		// next step does not wait for them
		Args = SplitString(Mid(Cmd, 5), " ", true);
		Start(float(Args[0]), Args.Length > 1 ? float(Args[1]) : 10.0f);
		return true;
	}
	return false;
}

static function Start(float Seconds, float Fps)
{
	local CoopHarness Harness;

	Harness = class'CoopHarness'.static.EnsureSpawned(class'WorldInfo'.static.GetWorldInfo());
	default.Film++;
	default.Taken = 0;
	default.Interval = 1.0f / FMax(Fps, 0.1f);
	default.EndsAt = Harness.WallSeconds() + Seconds;
	`log("film" @ default.Film @ "begins:" @ Seconds @ "s at" @ Fps @ "shots a second",, 'CoopFilm');
	Resume(Harness);
}

// The film's actor on this map, while the film has time left (CoopHarness.PostBeginPlay calls it after a map load).
static function Resume(CoopHarness Harness)
{
	local CoopFilm Camera;
	local float Remaining;

	if (default.EndsAt <= 0)
	{
		return;
	}
	Remaining = default.EndsAt - Harness.WallSeconds();
	if (Remaining < -43200)
	{
		Remaining += 86400;    // past midnight
	}
	if (Remaining <= 0)
	{
		`log("film" @ default.Film @ "ends:" @ default.Taken @ "shots; its time ran out during a map load",, 'CoopFilm');
		default.EndsAt = 0;
		return;
	}
	foreach Harness.AllActors(class'CoopFilm', Camera)
	{
		break;
	}
	if (Camera == none)
	{
		Camera = Harness.Spawn(class'CoopFilm');
	}
	Camera.StartedAt = Camera.WorldInfo.RealTimeSeconds;
	Camera.NextAt = Camera.StartedAt;
	Camera.EndAt = Camera.StartedAt + Remaining;
	Camera.Frames = 0;
	Camera.bShotLastTick = false;
}

event Tick(float DeltaTime)
{
	local PlayerController PC;
	local XComPresentationLayerBase Pres;
	local float Now;

	Now = WorldInfo.RealTimeSeconds;
	if (Now >= EndAt)
	{
		`log("film" @ default.Film @ "ends:" @ default.Taken @ "shots;" @ Frames @ "frames in" @ (Now - StartedAt)
			@ "s on this map",, 'CoopFilm');
		default.EndsAt = 0;
		Destroy();
		return;
	}
	Frames++;
	PC = GetALocalPlayerController();
	Pres = XComPlayerController(PC) != none ? XComPlayerController(PC).Pres : none;
	if (Pres != none && Pres.ScreenStack != none && class'CoopContentTests'.static.CloseRedScreens())
	{
		if (bShotLastTick)
		{
			`log("film" @ default.Film $ ": red screen on shot" @ default.Taken,, 'CoopFilm');
		}
		bShotLastTick = false;
		return;
	}
	bShotLastTick = false;
	if (Now >= NextAt && PC != none && !class'XComEngine'.static.IsAnyMoviePlaying())
	{
		PC.ConsoleCommand("shot");
		default.Taken++;
		bShotLastTick = true;
		`log("film" @ default.Film @ "shot" @ default.Taken,, 'CoopFilm');
		// a slow frame does not shift the shots after it; a film behind its time takes one shot a frame
		NextAt = FMax(NextAt + default.Interval, Now);
	}
}

defaultproperties
{
	bAlwaysTick=true    // a paused game (the pause menu) draws its frames too
}
