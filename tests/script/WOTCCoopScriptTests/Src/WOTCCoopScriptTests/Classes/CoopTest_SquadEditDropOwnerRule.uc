// A drop takes an item off the soldier that holds it. That soldier must be the sender's or outside the squad: Bob's
// player drops the rifle of Ann, a squad soldier of the host (REFUSE_ITEM_ON_OTHER, nothing changes), and the rifle of
// Dee, a soldier of player 2 who is not in the squad (applied: the rifle is an infinite item, so it goes out of the
// game and Dee gets a new one).
// Break: BuildDrop takes an item off another player's soldier in the squad, or refuses a soldier outside the squad.
class CoopTest_SquadEditDropOwnerRule extends CoopSquadEditFixture;

function Run()
{
	local XComGameState Frame;
	local XComGameState_Unit Dee;
	local int Why, AnnRifle, DeeRifle;

	Build();
	Frame = NewFrame();
	Dee = AddRookie(Frame, SECOND_GUEST, "Dee");
	Submit(Frame);
	AnnRifle = PrimaryOf(Ann);
	DeeRifle = PrimaryOf(Dee);
	Frame = class'CoopSquadEdit'.static.BuildDrop(DropEdit(1, Bob, AnnRifle), Why);
	Expect(Frame == none, "the drop of Ann's rifle is applied");
	ExpectInt("why the drop is refused", Why, class'CoopSquadEdit'.const.REFUSE_ITEM_ON_OTHER);
	ExpectInt("Ann's primary weapon", PrimaryOf(Ann), AnnRifle);
	Frame = class'CoopSquadEdit'.static.BuildDrop(DropEdit(1, Bob, DeeRifle), Why);
	Expect(Frame != none, "the drop of Dee's rifle is refused: why=" $ Why);
	if (Frame == none)
	{
		return;
	}
	Submit(Frame);
	Expect(PrimaryOf(Dee) != DeeRifle, "Dee still holds the dropped rifle");
}
