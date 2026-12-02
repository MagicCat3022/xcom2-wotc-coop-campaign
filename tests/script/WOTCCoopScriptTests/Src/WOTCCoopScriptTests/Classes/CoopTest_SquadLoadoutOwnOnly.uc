// The guest's squad panel offers a loadout button only for the guest's own soldiers in the squad the host picks: slot 0
// holds the host's soldier, slot 1 the guest's.
// Break: CoopSquadLend.OwnSquadSoldiers gives every soldier in the squad: the guest asks to change the host's soldier.
class CoopTest_SquadLoadoutOwnOnly extends CoopScriptTest;

function Run()
{
	local XComGameState Frame;
	local XComGameState_HeadquartersXCom XComHQ;
	local XComGameState_Unit HostUnit, GuestUnit;

	BatonPlayers(1);
	Frame = NewFrame();
	XComHQ = AddSquadCampaign(Frame);
	HostUnit = AddUnit(Frame, 0);
	GuestUnit = AddUnit(Frame, 1);
	XComHQ.Squad[0] = HostUnit.GetReference();
	XComHQ.Squad[1] = GuestUnit.GetReference();
	Submit(Frame);

	ExpectInts("the buttons' soldiers by squad slot", class'CoopSquadLend'.static.OwnSquadSoldiers(), Ints(0, GuestUnit.ObjectID));
}
