// A copy's XCom turn comes from the frame that begins its own group's turn, also when other groups' turns follow at
// once, as when the game passes over a group none of whose soldiers can act (CoopHarness.OwnGroupTurn, @waitturn).
// Break: OwnGroupTurn counts another copy's XCom group, or reads only the latest group begin, whoever's it is.
class CoopTest_OwnGroupTurn extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_Player XCom, Aliens;
	local XComGameState_Unit HostSoldier, GuestSoldier, Alien;
	local XComGameState_AIGroup HostGroup, GuestGroup, AlienGroup;

	class'CoopRole'.default.ConnectedSlots.Length = 0;
	class'CoopRole'.default.ConnectedSlots.AddItem(class'XComGameState_CoopCampaign'.const.SLOT_GUEST);
	Frame = NewFrame();
	XCom = XComGameState_Player(Frame.CreateNewStateObject(class'XComGameState_Player'));
	XCom.TeamFlag = eTeam_XCom;
	Aliens = XComGameState_Player(Frame.CreateNewStateObject(class'XComGameState_Player'));
	Aliens.TeamFlag = eTeam_Alien;
	HostSoldier = AddUnit(Frame, class'XComGameState_CoopCampaign'.const.SLOT_HOST);
	GuestSoldier = AddUnit(Frame, class'XComGameState_CoopCampaign'.const.SLOT_GUEST);
	Alien = AddUnit(Frame, class'CoopOwnership'.const.NO_OWNER);
	// the groups go in the units' own frame: AddUnitToGroup in a later frame ends the commandlet with the template
	// managers' assert (CoopScriptTestsCommandlet)
	HostGroup = AddGroup(Frame, eTeam_XCom, HostSoldier);
	GuestGroup = AddGroup(Frame, eTeam_XCom, GuestSoldier);
	AlienGroup = AddGroup(Frame, eTeam_Alien, Alien);
	Submit(Frame);

	BeginXComTurn(XCom, 1);
	BeginGroupTurn(XCom, HostGroup);
	BeginGroupTurn(XCom, GuestGroup);
	BeginGroupTurn(Aliens, AlienGroup);
	BeginXComTurn(XCom, 2);
	BeginGroupTurn(XCom, HostGroup);
	ExpectInt("the guest's turn while the host's group has begun turn 2", TurnOf(class'XComGameState_CoopCampaign'.const.SLOT_GUEST), 1);
	BeginGroupTurn(XCom, GuestGroup);
	BeginGroupTurn(Aliens, AlienGroup);
	ExpectInt("the host's turn after the guest's and the aliens' turn 2", TurnOf(class'XComGameState_CoopCampaign'.const.SLOT_HOST), 2);
	ExpectInt("the guest's turn after the aliens' turn 2", TurnOf(class'XComGameState_CoopCampaign'.const.SLOT_GUEST), 2);
}

static function int TurnOf(int Slot)
{
	class'CoopRole'.default.LocalSlotOverride = Slot;
	return class'CoopHarness'.static.OwnGroupTurn();
}

static function XComGameState_AIGroup AddGroup(XComGameState Frame, ETeam Team, XComGameState_Unit Member)
{
	local XComGameState_AIGroup Group;

	Group = XComGameState_AIGroup(Frame.CreateNewStateObject(class'XComGameState_AIGroup'));
	Group.TeamName = Team;
	Group.AddUnitToGroup(Member.ObjectID, Frame);
	return Group;
}

// the XCom player's turn count, as its turn-begin frame sets it
static function BeginXComTurn(XComGameState_Player XCom, int Count)
{
	local XComGameState Frame;

	Frame = NewFrame();
	XComGameState_Player(Frame.ModifyStateObject(class'XComGameState_Player', XCom.ObjectID)).PlayerTurnCount = Count;
	Submit(Frame);
}

// the frame X2TacticalGameRuleset.SetupUnitActionsForGroupTurnBegin submits
static function BeginGroupTurn(XComGameState_Player Player, XComGameState_AIGroup Group)
{
	local XComGameStateContext_TacticalGameRule Context;
	local XComGameState Frame;

	Context = XComGameStateContext_TacticalGameRule(class'XComGameStateContext_TacticalGameRule'.static.CreateXComGameStateContext());
	Context.GameRuleType = eGameRule_UnitGroupTurnBegin;
	Context.PlayerRef = Player.GetReference();
	Frame = `XCOMHISTORY.CreateNewGameState(true, Context);
	Frame.ModifyStateObject(class'XComGameState_AIGroup', Group.ObjectID);
	Submit(Frame);
}
