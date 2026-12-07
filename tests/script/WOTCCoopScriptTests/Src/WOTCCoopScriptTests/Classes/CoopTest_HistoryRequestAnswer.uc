// When the host's engine cannot apply a guest's partial history, it asks every connection for its whole history
// ("OnSendError_RequestNewHistory"), and each guest's engine has queued its whole history before the mod hears the
// command. Only the guest whose turn frames wait for the host's ack sent the partial history the host refused: it keeps
// its answer. Every other guest takes its answer out of the queue: in runs 20261207-042911 and -054118 of
// test_relay_rejoin a guest on the main menu answered with 0 frames, and the host read them as its history and crashed.
// Queue: pieces 1 and 2 of a history queued earlier, then the answer, pieces 4 to 6. Worked by hand, a guest without
// unacked frames keeps 1 and 2, and one whose frames wait for the host's ack keeps all five until the ack comes.
// Break: CoopTacticalNet.AnswerHistoryRequest keeps every guest's answer, or SendTurnFrames does not mark the frames
// unacked.
class CoopTest_HistoryRequestAnswer extends CoopScriptTest;

function Run()
{
	local XComGameStateNetworkManager NetMgr;
	local CoopTacticalNet Listener;
	local array<byte> NoParams;
	local CoopTestNet Net;

	Net = TestNet();
	Net.bClientConnection = true;
	GuestWithSlot();
	HostRuleset();    // the host's ack reaches the ruleset: here none of a mission
	class'CoopTacticalNet'.static.HostConnected();
	class'CoopHistoryPacer'.default.Held.Length = 0;
	class'CoopHistoryPacer'.default.bRunning = false;
	NetMgr = `XCOMNETMANAGER;
	Listener = new class'CoopTacticalNet';

	QueueAnswer(NetMgr);
	Listener.OnRemoteCommand("OnSendError_RequestNewHistory", NoParams);
	ExpectInts("the queue of a guest with no frames waiting for the host's ack", OrderIndices(NetMgr.OutGameData), Ints(1, 2));

	Beat(0, class'CoopHeartbeat'.const.PHASE_NONE);
	class'CoopTacticalNet'.static.SendTurnFrames("");
	QueueAnswer(NetMgr);
	Listener.OnRemoteCommand("OnSendError_RequestNewHistory", NoParams);
	ExpectInts("the queue of a guest whose frames wait for the host's ack", OrderIndices(NetMgr.OutGameData), Ints(1, 2, 4, 5, 6));

	Listener.OnRemoteCommand("CoopHistoryAck", IntParam(0));
	QueueAnswer(NetMgr);
	Listener.OnRemoteCommand("OnSendError_RequestNewHistory", NoParams);
	ExpectInts("the queue of a guest after the host's ack", OrderIndices(NetMgr.OutGameData), Ints(1, 2));
}

// The engine's queue: pieces 1 and 2 of a history queued earlier, then pieces 4 to 6 of the whole history the engine
// queued as this game's answer
static function QueueAnswer(XComGameStateNetworkManager NetMgr)
{
	NetMgr.OutGameData.Length = 0;
	NetMgr.OutGameData.AddItem(HistoryPiece(1, 0));
	NetMgr.OutGameData.AddItem(HistoryPiece(2, 608));
	NetMgr.OutGameData.AddItem(HistoryPiece(4, 0));
	NetMgr.OutGameData.AddItem(HistoryPiece(5, 608));
	NetMgr.OutGameData.AddItem(HistoryPiece(6, 1216));
}

// Piece OrderIndex of a whole history, BunchOffset bytes into it
static function XComGameStateNetworkManager.PendingGameData HistoryPiece(int OrderIndex, int BunchOffset)
{
	local XComGameStateNetworkManager.PendingGameData Data;

	Data = Piece(OrderIndex, BunchOffset);
	Data.GameDataType = eGDT_History;
	return Data;
}
