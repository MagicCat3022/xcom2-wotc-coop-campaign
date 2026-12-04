// A guest's edit of another player's soldier is refused (REFUSE_NOT_OWNER): Bob's player gives the Chosen rifle to the
// host's Ann, and nothing changes.
// Break: BuildEquip does not check the soldier's owner against the sender.
class CoopTest_SquadEditOtherSoldierRefused extends CoopSquadEditFixture;

function Run()
{
	local XComGameState Frame;
	local int Why, AnnRifle;

	Build();
	AnnRifle = PrimaryOf(Ann);
	Frame = class'CoopSquadEdit'.static.BuildEquip(PrimaryEdit(1, Ann, Rifle.ObjectID, AnnRifle), Why);
	Expect(Frame == none, "the edit of Ann is applied");
	ExpectInt("why the edit is refused", Why, class'CoopSquadEdit'.const.REFUSE_NOT_OWNER);
	ExpectInt("Ann's primary weapon", PrimaryOf(Ann), AnnRifle);
	Expect(InInventory(Rifle.ObjectID), "the Chosen rifle left the HQ inventory");
}
