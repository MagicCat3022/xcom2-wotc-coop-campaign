// With shared turns the turn's banner comes with the XCom group that has soldiers, as the shared turn itself
// (CoopSharedTurn.OnInitiativeBegun), not with the XCom player's entry: that came 8 s before the turn began (run
// 20261207-180704-test_shared_turn: banner at 42.88 s, "shared turn begins" at 50.82 s).
// Break: SharedTurnBegins accepts the XCom player's entry, an XCom group with no soldiers or an enemy group.
class CoopTest_TurnBannerSharedBegins extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_Player XCom;
	local XComGameState_AIGroup Squad, Empty, Aliens;

	Frame = NewFrame();
	XCom = XComGameState_Player(Frame.CreateNewStateObject(class'XComGameState_Player'));
	XCom.TeamFlag = eTeam_XCom;
	Squad = XComGameState_AIGroup(Frame.CreateNewStateObject(class'XComGameState_AIGroup'));
	Squad.TeamName = eTeam_XCom;
	Squad.AddUnitToGroup(AddUnit(Frame, class'XComGameState_CoopCampaign'.const.SLOT_HOST).ObjectID, Frame);
	Empty = XComGameState_AIGroup(Frame.CreateNewStateObject(class'XComGameState_AIGroup'));
	Empty.TeamName = eTeam_XCom;
	Aliens = XComGameState_AIGroup(Frame.CreateNewStateObject(class'XComGameState_AIGroup'));
	Aliens.TeamName = eTeam_Alien;
	Aliens.AddUnitToGroup(AddUnit(Frame, class'CoopOwnership'.const.NO_OWNER).ObjectID, Frame);
	Submit(Frame);
	Expect(!class'CoopTurnBanner'.static.SharedTurnBegins(XCom), "the XCom player's entry begins the shared turn");
	Expect(class'CoopTurnBanner'.static.SharedTurnBegins(Squad), "the XCom group with soldiers does not begin the shared turn");
	Expect(!class'CoopTurnBanner'.static.SharedTurnBegins(Empty), "an XCom group with no soldiers begins the shared turn");
	Expect(!class'CoopTurnBanner'.static.SharedTurnBegins(Aliens), "an alien group begins the shared turn");
}
