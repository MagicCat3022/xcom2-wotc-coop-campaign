//---------------------------------------------------------------------------------------
//  FILE:    CoopPingLabel.uc
//  PURPOSE: Takes a map ping's label (CoopPing) down PING_SECONDS after it shows. The world message manager keeps a
//           steady message on screen until RemoveMessage, whatever display time it was given: a label nobody took
//           down still showed 41 s after its ping, a whole round of turns later (test_mission). The game's message
//           queue shows a queued label at a later frame, so a queued label's time starts once the manager holds it.
//           One-shot actor (CoopPing is a plain Object and cannot own timers); it dies with the map, as the label does.
//---------------------------------------------------------------------------------------
class CoopPingLabel extends Actor;

var string Id;

static function Schedule(string PingId, bool bShown)
{
	local CoopPingLabel Label;

	Label = class'WorldInfo'.static.GetWorldInfo().Spawn(class'CoopPingLabel');
	Label.Id = PingId;
	if (bShown)
	{
		Label.SetTimer(class'CoopPing'.const.PING_SECONDS, false, nameof(TakeDown));
	}
	else
	{
		Label.SetTimer(0.5f, true, nameof(WaitShown));
	}
}

function WaitShown()
{
	local UIWorldMessageMgr Mgr;

	Mgr = Messenger();
	if (Mgr != none && Mgr.m_arrMsgs.Find('m_sId', Id) != INDEX_NONE)
	{
		ClearTimer(nameof(WaitShown));
		SetTimer(class'CoopPing'.const.PING_SECONDS, false, nameof(TakeDown));
	}
}

function TakeDown()
{
	local UIWorldMessageMgr Mgr;

	Mgr = Messenger();
	if (Mgr != none)
	{
		Mgr.RemoveMessage(Id);
	}
	`log("ping label" @ Id @ "taken down",, 'CoopPing');
	Destroy();
}

static function UIWorldMessageMgr Messenger()
{
	local XComPresentationLayerBase Pres;

	Pres = XComPlayerController(class'WorldInfo'.static.GetWorldInfo().GetALocalPlayerController()).Pres;
	return (Pres != none) ? Pres.GetWorldMessenger() : none;
}
