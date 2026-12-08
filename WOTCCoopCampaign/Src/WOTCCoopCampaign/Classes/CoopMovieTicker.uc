//---------------------------------------------------------------------------------------
//  FILE:    CoopMovieTicker.uc
//  PURPOSE: Runs CoopSharedMovie.Tick every frame while a story movie is held, asked for, due, or waited on: a movie
//           starts in the first frame at or after its moment. One per map; a map change destroys it, Ensure spawns a
//           new one, and it ends itself when no movie is under way.
//---------------------------------------------------------------------------------------
class CoopMovieTicker extends Actor;

static function Ensure()
{
	local WorldInfo WI;
	local CoopMovieTicker Ticker;

	WI = class'WorldInfo'.static.GetWorldInfo();
	foreach WI.AllActors(class'CoopMovieTicker', Ticker)
	{
		return;
	}
	WI.Spawn(class'CoopMovieTicker');
}

event Tick(float DeltaTime)
{
	class'CoopSharedMovie'.static.Tick();
	if (class'CoopSharedMovie'.default.Job == class'CoopSharedMovie'.const.JOB_NONE)
	{
		Destroy();
	}
}

defaultproperties
{
	bAlwaysTick=true    // a paused game (the pause menu, a guest's quiet leave) still starts and ends its movie
}
