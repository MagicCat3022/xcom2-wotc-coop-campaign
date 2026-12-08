// v1 finding R12: an order still on its way from a guest that left is not queued. The host hears player 2 only; player
// 1's order is ignored (no queue entry, no answer), and player 2's is queued (the host is not in Squad Select here, so
// the queue refuses it at once: one refusal, to player 2).
// Break: CoopSquadEdit queues an order without checking that its sender is a connected guest (CoopRole.LiveGuest).
class CoopTest_SquadEditClosedSlotIgnored extends CoopScriptTest;

function Run()
{
	local CoopSquadEdit.SquadEdit Edit;
	local CoopSquadEdit Listener;
	local CoopTestNet Net;
	local array<byte> Params;
	local array<int> Answer;

	Net = TestNet();
	Listener = new class'CoopSquadEdit';
	class'CoopRole'.default.LocalSlotOverride = 0;
	class'CoopRole'.default.ConnectedSlots.Length = 0;
	class'CoopRole'.default.ConnectedSlots.AddItem(2);
	class'CoopRole'.default.ClosedSlots.Length = 0;
	class'CoopSquadEdit'.default.Queue.Length = 0;
	class'CoopSquadEdit'.default.bHold = false;
	Edit.FromSlot = 1;
	Edit.Seq = 3;
	class'CoopSquadEdit'.static.Encode(Edit, Params);
	Listener.OnRemoteCommand("CoopSquadEdit", Params);
	ExpectInt("answers to player 1's order", Net.Count("CoopSquadEditRefused"), 0);
	Edit.FromSlot = 2;
	Edit.Seq = 5;
	Params.Length = 0;
	class'CoopSquadEdit'.static.Encode(Edit, Params);
	Listener.OnRemoteCommand("CoopSquadEdit", Params);
	ExpectInt("answers", Net.Count("CoopSquadEditRefused"), 1);
	Answer = Net.LastInts("CoopSquadEditRefused");
	ExpectInt("the answer's player", Answer[0], 2);
	class'CoopRole'.default.ConnectedSlots.Length = 0;
}
