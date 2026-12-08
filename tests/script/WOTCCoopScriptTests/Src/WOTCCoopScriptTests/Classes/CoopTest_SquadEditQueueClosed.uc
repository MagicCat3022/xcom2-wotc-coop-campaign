// The host leaves Squad Select with edits in its queue: each sender hears that the host left (REFUSE_CLOSED), in the
// order the edits arrived, and the queue is empty. A held queue (the lab's @holdsquadedits) refuses them too.
// Break: Process keeps the edits of a closed Squad Select (the guests wait for an answer that never comes), or answers
// one sender only.
class CoopTest_SquadEditQueueClosed extends CoopScriptTest;

function Run()
{
	local CoopSquadEdit.SquadEdit Edit;
	local CoopTestNet Net;

	Net = TestNet();
	class'CoopRole'.default.LocalSlotOverride = 0;
	class'CoopSquadEdit'.default.Queue.Length = 0;
	class'CoopSquadEdit'.default.RefusedCount = 0;
	class'CoopSquadEdit'.default.bHold = true;
	class'CoopSession'.default.BatchObjects.Length = 0;
	class'CoopSession'.default.LastBatchFrame = 0;
	Edit.FromSlot = 1;
	Edit.Seq = 4;
	class'CoopSquadEdit'.default.Queue.AddItem(Edit);
	Edit.FromSlot = 2;
	Edit.Seq = 7;
	class'CoopSquadEdit'.default.Queue.AddItem(Edit);
	class'CoopSquadEdit'.static.Process();
	class'CoopSquadEdit'.default.bHold = false;
	ExpectInt("edits left in the queue", class'CoopSquadEdit'.default.Queue.Length, 0);
	ExpectInt("refusals sent", Net.Count("CoopSquadEditRefused"), 2);
	ExpectInt("refusals counted", class'CoopSquadEdit'.default.RefusedCount, 2);
	ExpectInts("the last refusal: player, sequence, reason, taker, frame", Net.LastInts("CoopSquadEditRefused"),
		Ints(2, 7, class'CoopSquadEdit'.const.REFUSE_CLOSED, -1, 0));
}
