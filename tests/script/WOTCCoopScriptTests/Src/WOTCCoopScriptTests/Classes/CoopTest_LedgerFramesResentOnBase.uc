// The host lacks a guest's turn frames after a quiet rejoin ("CoopFramesWanted"): the guest puts back the base those
// frames first went out on, which the host still holds, and sends them again as a partial history, not its whole one
// (757 pieces took 20.8 s at 60 +- 40 ms of lag).
// Break: FramesWanted sends the whole history.
class CoopTest_LedgerFramesResentOnBase extends CoopScriptTest;

function Run()
{
	local CoopTestNet Net;
	local array<byte> First, Later;

	GuestWithSlot();
	QuietMission();
	Net = TestNet();
	Net.bClientConnection = true;
	First.AddItem(1);
	First.AddItem(2);
	First.AddItem(3);
	Later.AddItem(9);
	Net.BaseHistoryData = First;
	class'CoopLedger'.static.Frames(`XCOMHISTORY.GetNumGameStates());
	class'CoopLedger'.static.KeepFrameBase();
	Net.BaseHistoryData = Later;    // the engine's base after the send
	class'CoopLedger'.static.FramesWanted(class'CoopLedger'.default.NextSeq);
	ExpectInt("whole histories sent", Net.HistorySends, 0);
	ExpectInt("partial histories sent", Net.PartialSends, 1);
	ExpectInt("the base sent on: its length", Net.BaseHistoryData.Length, 3);
	ExpectInt("the base sent on: its first byte", Net.BaseHistoryData[0], 1);
}
