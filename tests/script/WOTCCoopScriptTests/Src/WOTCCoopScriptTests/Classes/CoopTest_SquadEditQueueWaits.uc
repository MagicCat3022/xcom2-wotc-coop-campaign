// The host's queue keeps its edits while the host's control is lent or Squad Select's own squad change is pending, applies
// them once it holds control with nothing pending, and refuses them all once Squad Select is gone.
// Break: QueueAction applies an edit while control is lent or a squad change is pending (the edit's frame would overwrite
// the pending change's XComHQ, or run against the guest that holds control), or waits with a closed Squad Select (the
// sender never hears).
class CoopTest_SquadEditQueueWaits extends CoopScriptTest;

function Run()
{
	local int Wait, Apply, Refuse;

	Wait = class'CoopSquadEdit'.const.QUEUE_WAIT;
	Apply = class'CoopSquadEdit'.const.QUEUE_APPLY;
	Refuse = class'CoopSquadEdit'.const.QUEUE_REFUSE;
	ExpectInt("control held, nothing pending", class'CoopSquadEdit'.static.QueueAction(true, true, false), Apply);
	ExpectInt("control lent", class'CoopSquadEdit'.static.QueueAction(true, false, false), Wait);
	ExpectInt("squad change pending", class'CoopSquadEdit'.static.QueueAction(true, true, true), Wait);
	ExpectInt("control lent and a change pending", class'CoopSquadEdit'.static.QueueAction(true, false, true), Wait);
	ExpectInt("Squad Select closed", class'CoopSquadEdit'.static.QueueAction(false, true, false), Refuse);
	ExpectInt("Squad Select closed, control lent", class'CoopSquadEdit'.static.QueueAction(false, false, false), Refuse);
}
