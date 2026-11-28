//---------------------------------------------------------------------------------------
//  FILE:    CoopDeferredGrant.uc
//  PURPOSE: Answers a deferred baton request a moment after a mission screen closed (CoopEditGate): its Launch button
//           closes the screen first and starts the launch after, which keeps the request waiting; a cancel hands
//           the baton over. One-shot actor (CoopEditGate is a screen listener and cannot own timers).
//---------------------------------------------------------------------------------------
class CoopDeferredGrant extends Actor;

static function Schedule()
{
	class'WorldInfo'.static.GetWorldInfo().Spawn(class'CoopDeferredGrant').SetTimer(0.1f, false, nameof(Fire));
}

function Fire()
{
	class'CoopEditGate'.static.ReleaseDeferred("mission screen closed, no launch under way");
	Destroy();
}
