// The host streams the frames of the aliens' turn to the guests: an initiative outside the shared turn (any entry that is
// not an XCom group with members) turns the stream on, and the shared turn's own initiative turns it off again. An alien
// initiative that resumes after an XCom interrupt turn streams again.
// Break: CoopSharedTurn.OnInitiativeBegun sets no bAlienTurn for an alien initiative (nothing streams), keeps it set when a
// shared turn begins, or AlienStreamDue drops !bTurnActive.
class CoopTest_SharedAlienTurnStreams extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_AIGroup Aliens, XCom;
	local XComGameState_Unit Soldier;

	SharedTurnHost(Ints(1));
	class'CoopDropWait'.static.NoteMissionAck(1);
	class'CoopSharedTurn'.default.SyncedFrames = 4;
	class'CoopSharedTurn'.default.SentFrames = 10;
	Aliens = new class'XComGameState_AIGroup';
	Aliens.TeamName = eTeam_Alien;
	// the group goes in its member's own frame (CoopTest_OwnGroupTurn)
	Frame = NewFrame();
	Soldier = AddUnit(Frame, class'XComGameState_CoopCampaign'.const.SLOT_HOST);
	XCom = class'CoopTest_OwnGroupTurn'.static.AddGroup(Frame, eTeam_XCom, Soldier);
	Submit(Frame);

	Expect(!class'CoopSharedTurn'.static.AlienStreamDue(12, false), "the host streamed the aliens' frames in the XCOM turn");
	class'CoopSharedTurn'.static.OnInitiativeBegun(Aliens);
	Expect(!class'CoopSharedTurn'.default.bTurnActive, "the shared turn ran on in an alien initiative");
	Expect(class'CoopSharedTurn'.static.AlienStreamDue(12, false), "the host did not stream the frames of an alien initiative");
	class'CoopSharedTurn'.default.AlienSends = 3;
	class'CoopSharedTurn'.static.OnInitiativeBegun(Aliens);
	ExpectInt("sends counted over a second alien initiative of the same aliens' turn", class'CoopSharedTurn'.default.AlienSends, 3);
	class'CoopSharedTurn'.static.OnInitiativeBegun(XCom);
	Expect(!class'CoopSharedTurn'.default.bAlienTurn, "the aliens' turn went on when the shared turn began");
	Expect(!class'CoopSharedTurn'.static.AlienStreamDue(12, false), "the host streamed the aliens' frames in the shared turn");
	class'CoopSharedTurn'.default.bAlienTurn = true;
	Expect(!class'CoopSharedTurn'.static.AlienStreamDue(12, false), "the host streamed the aliens' frames while a shared turn ran");
	class'CoopSharedTurn'.default.bAlienTurn = false;
	class'CoopSharedTurn'.static.OnInitiativeBegun(Aliens);
	Expect(class'CoopSharedTurn'.static.AlienStreamDue(12, false), "the host did not stream the aliens' frames after an interrupt turn");
	ExpectInt("sends counted in the aliens' turn after an interrupt turn", class'CoopSharedTurn'.default.AlienSends, 0);
}
