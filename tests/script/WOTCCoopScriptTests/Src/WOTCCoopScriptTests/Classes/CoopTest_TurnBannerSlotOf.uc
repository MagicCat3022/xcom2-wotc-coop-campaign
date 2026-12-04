// A turn's player, for the banner and counter of a resumed mission: an XCom group is its host's (a group without guest
// soldiers), an enemy group is nobody's (-1), so a loaded save that stopped in the aliens' turn shows no player turn.
// Break: TurnSlotOf returns a slot for an enemy entry, or none for an XCom group.
class CoopTest_TurnBannerSlotOf extends CoopScriptTest;

function Run()
{
	local XComGameState_AIGroup Group;

	Group = new class'XComGameState_AIGroup';
	Group.TeamName = eTeam_XCom;
	ExpectInt("the turn of an XCom group", class'CoopTurnBanner'.static.TurnSlotOf(Group), 0);
	Group.TeamName = eTeam_Alien;
	ExpectInt("the turn of an alien group", class'CoopTurnBanner'.static.TurnSlotOf(Group), -1);
	ExpectInt("the turn of nothing", class'CoopTurnBanner'.static.TurnSlotOf(none), -1);
}
