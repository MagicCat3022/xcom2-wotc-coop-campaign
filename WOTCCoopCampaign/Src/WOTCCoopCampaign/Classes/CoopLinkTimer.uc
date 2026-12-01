//---------------------------------------------------------------------------------------
//  FILE:    CoopLinkTimer.uc
//  PURPOSE: Runs CoopLink.Tick and SweepNotices every second while CoopLink needs it (from the
//           first host or join on), and CoopMissionLoading.Show every frame. One per map; a map change destroys
//           it, Ensure spawns a new one.
//---------------------------------------------------------------------------------------
class CoopLinkTimer extends Actor;

static function Ensure()
{
	local WorldInfo WI;
	local CoopLinkTimer Timer;

	WI = class'WorldInfo'.static.GetWorldInfo();
	foreach WI.AllActors(class'CoopLinkTimer', Timer)
	{
		return;
	}
	Timer = WI.Spawn(class'CoopLinkTimer');
	Timer.SetTimer(1.0f, true, nameof(Fire));
}

function Fire()
{
	class'CoopLink'.static.Tick();
	class'CoopLink'.static.SweepNotices();
	if (!class'CoopLink'.static.NeedsTimer())
	{
		Destroy();
	}
}

// the guest's loading screen goes up in the first frame it can, under the map's loading movie
event Tick(float DeltaTime)
{
	class'CoopMissionLoading'.static.Show();
}

defaultproperties
{
	bAlwaysTick=true    // keeps firing while CoopLink.StartQuietLeave has the world paused
}
