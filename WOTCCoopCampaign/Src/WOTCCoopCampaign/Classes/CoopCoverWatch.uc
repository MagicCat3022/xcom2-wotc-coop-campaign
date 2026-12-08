//---------------------------------------------------------------------------------------
//  FILE:    CoopCoverWatch.uc
//  PURPOSE: Test runs only: "@coverwatch SECONDS" names what this copy's screen shows in each frame for SECONDS
//           seconds, while the harness goes on with its next steps, and logs it ('CoopCover') at each change and in
//           each map's first frame: "cover: movie on <map>" (a full-screen movie, such as a map's loading movie),
//           "cover: drop-ship briefing on <map>" (a trip's CoopBriefingStart or CoopBriefingEnd drawn),
//           "cover: loading screen on <map>" (CoopLoadingScreen drawn), "cover: black map on <map>" (a mission map
//           under the camera's black fade; "black map with the load animation" while the game's load animation is
//           drawn), "cover: none, <screen> on top on <map>" (nothing covers the map's
//           screens). It ends at the first frame that shows a mission map: "cover: mission view on <map>". Its end
//           is wall-clock time in the class defaults, which survive map changes; the next map's harness spawns it
//           again (CoopHarness.PostBeginPlay), as CoopFilm does.
//---------------------------------------------------------------------------------------
class CoopCoverWatch extends Actor config(CoopHarness);

// config only so the defaults may be written: they carry the watch over map loads (never saved)
var config float EndsAt;     // wall clock (CoopHarness.WallSeconds) when the watch ends; 0 = no watch

var float EndAt;             // WorldInfo.RealTimeSeconds of the watch's end on this map
var string Shown;            // what the last logged frame on this map showed

// Returns false for commands this class does not know.
static function bool Run(string Cmd)
{
	if (Left(Cmd, 11) ~= "coverwatch ")
	{
		Start(float(Mid(Cmd, 11)));
		return true;
	}
	return false;
}

static function Start(float Seconds)
{
	local CoopHarness Harness;

	Harness = class'CoopHarness'.static.EnsureSpawned(class'WorldInfo'.static.GetWorldInfo());
	default.EndsAt = Harness.WallSeconds() + Seconds;
	`log("cover watch begins:" @ Seconds @ "s",, 'CoopCover');
	Resume(Harness);
}

// The watch's actor on this map, while the watch has time left (CoopHarness.PostBeginPlay calls it after a map load).
static function Resume(CoopHarness Harness)
{
	local CoopCoverWatch Watch;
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
		`log("cover watch ends: its time ran out during a map load",, 'CoopCover');
		default.EndsAt = 0;
		return;
	}
	foreach Harness.AllActors(class'CoopCoverWatch', Watch)
	{
		break;
	}
	if (Watch == none)
	{
		Watch = Harness.Spawn(class'CoopCoverWatch');
	}
	Watch.EndAt = Watch.WorldInfo.RealTimeSeconds + Remaining;
}

event Tick(float DeltaTime)
{
	local string Now;

	if (WorldInfo.RealTimeSeconds >= EndAt)
	{
		`log("cover watch ends: its time ran out",, 'CoopCover');
		default.EndsAt = 0;
		Destroy();
		return;
	}
	Now = Shows();
	if (Now != Shown)
	{
		Shown = Now;
		`log("cover:" @ Now @ "on" @ WorldInfo.GetMapName(),, 'CoopCover');
	}
	if (Now == "mission view")
	{
		default.EndsAt = 0;
		Destroy();
	}
}

// What this frame shows.
function string Shows()
{
	local CoopLoadingScreen Overlay;
	local UILoadScreenAnimation LoadAnimation;
	local XComPlayerController PC;
	local UIScreen Top;
	local bool bAnimation;

	if (class'XComEngine'.static.IsAnyMoviePlaying())
	{
		return "movie";
	}
	foreach AllActors(class'CoopLoadingScreen', Overlay)
	{
		if (Overlay.Briefing != none && class'CoopContentTests'.static.Drawn(Overlay.Briefing))
		{
			return "drop-ship briefing";
		}
		if (class'CoopContentTests'.static.Drawn(Overlay))
		{
			return "loading screen";
		}
	}
	PC = XComPlayerController(GetALocalPlayerController());
	if (class'CoopSession'.static.InTactical())
	{
		foreach AllActors(class'UILoadScreenAnimation', LoadAnimation)
		{
			bAnimation = bAnimation || class'CoopContentTests'.static.Drawn(LoadAnimation);
		}
		// the game's load blacks the camera out at once (fade 0 to 1 in no time) and takes the fade off as it ends
		if (PC != none && PC.PlayerCamera != none && PC.PlayerCamera.bEnableFading && PC.PlayerCamera.FadeAmount >= 1)
		{
			return bAnimation ? "black map with the load animation" : "black map";
		}
		return "mission view";
	}
	if (PC != none && PC.Pres != none && PC.Pres.ScreenStack != none)
	{
		Top = class'CoopMissionLoading'.static.TopScreen(PC.Pres.ScreenStack);
	}
	return "none," @ (Top == none ? "no screen" : string(Top.Class.Name)) @ "on top";
}

defaultproperties
{
	bAlwaysTick=true    // a paused world (the guest's quiet leave from the Avenger) draws its frames too
}
