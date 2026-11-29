//---------------------------------------------------------------------------------------
//  FILE:    CoopGrantRetry.uc
//  PURPOSE: Calls CoopSession.TryAcceptGrant again after a delay. CoopSession is a plain
//           Object and cannot own timers; WorldInfo.SetTimer with the session as inObj
//           never fired in the strategy layer (test "baton-protocol-2"). The actor dies
//           with the map, which is fine: a grant is re-checked on every merge state too,
//           and after a resync's map load (CoopResync.GuestLoaded).
//---------------------------------------------------------------------------------------
class CoopGrantRetry extends Actor;

var CoopSession Target;

static function Schedule(CoopSession Session, float Delay)
{
	local CoopGrantRetry Retry;

	Retry = class'WorldInfo'.static.GetWorldInfo().Spawn(class'CoopGrantRetry');
	Retry.Target = Session;
	Retry.SetTimer(Delay, false, nameof(Fire));
}

static function bool Pending()
{
	local CoopGrantRetry Retry;

	foreach class'WorldInfo'.static.GetWorldInfo().AllActors(class'CoopGrantRetry', Retry)
	{
		return true;
	}
	return false;
}

// Destroyed first: the check it runs may schedule the next retry (Pending).
function Fire()
{
	local CoopSession Session;

	Session = Target;
	Destroy();
	Session.TryAcceptGrant();
}
