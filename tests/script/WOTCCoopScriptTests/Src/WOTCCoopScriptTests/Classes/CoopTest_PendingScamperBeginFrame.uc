// A group told to scamper before the newest XCom turn's begin frame has its scamper dropped with the round: the turn
// does not queue it again. A group told after that frame, and any group once a later XCom turn has begun, still has
// its scamper in the queue (CoopTactical.PendingAtXComTurnBegin). The aliens' turn begin frames do not count.
// Break: PendingAtXComTurnBegin reads the newest turn begin of any player, or the oldest XCom one, or none.
class CoopTest_PendingScamperBeginFrame extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_Player XCom, Aliens;
	local XComGameState_AIGroup Early, Late;

	Frame = NewFrame();
	XCom = XComGameState_Player(Frame.CreateNewStateObject(class'XComGameState_Player'));
	XCom.TeamFlag = eTeam_XCom;
	Aliens = XComGameState_Player(Frame.CreateNewStateObject(class'XComGameState_Player'));
	Aliens.TeamFlag = eTeam_Alien;
	Early = XComGameState_AIGroup(Frame.CreateNewStateObject(class'XComGameState_AIGroup'));
	Early.TeamName = eTeam_Alien;
	Late = XComGameState_AIGroup(Frame.CreateNewStateObject(class'XComGameState_AIGroup'));
	Late.TeamName = eTeam_Alien;
	Submit(Frame);

	SetPending(Early);
	Expect(!class'CoopTactical'.static.PendingAtXComTurnBegin(Early), "a group counted as pending before any turn had begun");
	BeginTurn(XCom);
	SetPending(Late);
	BeginTurn(Aliens);
	Expect(class'CoopTactical'.static.PendingAtXComTurnBegin(Early), "the group told before the XCom turn began");
	Expect(!class'CoopTactical'.static.PendingAtXComTurnBegin(Late), "the group told after the XCom turn began");
	BeginTurn(XCom);
	Expect(class'CoopTactical'.static.PendingAtXComTurnBegin(Late), "the group told before the next XCom turn began");
}

static function SetPending(XComGameState_AIGroup Group)
{
	local XComGameState Frame;

	Frame = NewFrame();
	XComGameState_AIGroup(Frame.ModifyStateObject(class'XComGameState_AIGroup', Group.ObjectID)).bPendingScamper = true;
	Submit(Frame);
}

// the frame X2TacticalGameRuleset.SetupUnitActionsForGroupTurnBegin's PlayerTurnBegin makes for a player
static function BeginTurn(XComGameState_Player Player)
{
	local XComGameStateContext_TacticalGameRule Context;
	local XComGameState Frame;

	Context = XComGameStateContext_TacticalGameRule(class'XComGameStateContext_TacticalGameRule'.static.CreateXComGameStateContext());
	Context.GameRuleType = eGameRule_PlayerTurnBegin;
	Context.PlayerRef = Player.GetReference();
	Frame = `XCOMHISTORY.CreateNewGameState(true, Context);
	Frame.ModifyStateObject(class'XComGameState_Player', Player.ObjectID);
	Submit(Frame);
}
