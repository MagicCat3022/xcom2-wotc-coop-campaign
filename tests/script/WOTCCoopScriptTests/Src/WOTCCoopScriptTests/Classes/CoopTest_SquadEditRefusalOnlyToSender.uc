// The host's refusal goes out as one command naming the sender's slot (a host cannot send to one guest), with the
// player who took the item (-1: not known) and the host's batch frame; a guest shows the notice only when the slot is
// its own, and the sender's newest edit counts as refused. Player 2's notice names the reason; player 1 shows nothing.
// Break: a guest shows a refusal of another player's edit, or the host's refusal names another slot than the sender's.
class CoopTest_SquadEditRefusalOnlyToSender extends CoopScriptTest;

function Run()
{
	local CoopSquadEdit Listener;
	local CoopSquadEdit.SquadEdit Edit;
	local CoopTestNet Net;

	Net = TestNet();
	Listener = new class'CoopSquadEdit';
	Edit.FromSlot = 2;
	Edit.Seq = 7;
	class'CoopRole'.default.LocalSlotOverride = 0;
	class'CoopSession'.default.BatchObjects.Length = 0;
	class'CoopSession'.default.LastBatchFrame = 12;
	class'CoopSquadEdit'.static.Refuse(Edit, class'CoopSquadEdit'.const.REFUSE_ITEM_GONE, -1);
	ExpectInts("the host's refusal: player, sequence, reason, taker, frame", Net.LastInts("CoopSquadEditRefused"),
		Ints(2, 7, class'CoopSquadEdit'.const.REFUSE_ITEM_GONE, -1, 12));
	class'CoopOptimism'.static.Reset("test");

	class'CoopRoster'.default.Toasts.Length = 0;
	class'CoopSquadEdit'.default.Sent.Seq = 7;
	class'CoopSquadEdit'.default.SentState = class'CoopSquadEdit'.const.SENT_WAITING;
	class'CoopRole'.default.LocalSlotOverride = 1;
	Listener.OnRemoteCommand("CoopSquadEditRefused", IntParams(Ints(2, 7, class'CoopSquadEdit'.const.REFUSE_ITEM_GONE, -1, 12)));
	ExpectStr("player 1's notices", Toasts(), "");
	ExpectInt("player 1's newest edit", class'CoopSquadEdit'.default.SentState, class'CoopSquadEdit'.const.SENT_WAITING);
	class'CoopRole'.default.LocalSlotOverride = 2;
	Listener.OnRemoteCommand("CoopSquadEditRefused", IntParams(Ints(2, 7, class'CoopSquadEdit'.const.REFUSE_ITEM_GONE, -1, 12)));
	ExpectStr("player 2's notices", Toasts(), "Loadout change refused: Another player took that item first.");
	ExpectInt("player 2's newest edit", class'CoopSquadEdit'.default.SentState, class'CoopSquadEdit'.const.SENT_REFUSED);
}
