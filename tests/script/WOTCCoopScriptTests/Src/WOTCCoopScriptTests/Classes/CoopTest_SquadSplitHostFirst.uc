// The squad goes round the players in order, the host first: four soldiers and two players give 0 1 0 1, and three
// players give 0 1 2 0.
// Break: CoopSquadSplit.PlayerOfSoldier starts with a guest, or does not wrap round the players.
class CoopTest_SquadSplitHostFirst extends CoopScriptTest;

function Run()
{
	local array<int> Players, Got, Want;
	local int i;

	Players.AddItem(0);
	Players.AddItem(1);
	for (i = 0; i < 4; i++)
	{
		Got.AddItem(class'CoopSquadSplit'.static.PlayerOfSoldier(i, Players));
	}
	Want.AddItem(0);
	Want.AddItem(1);
	Want.AddItem(0);
	Want.AddItem(1);
	ExpectInts("four soldiers, two players", Got, Want);

	Players.AddItem(2);
	Got.Length = 0;
	for (i = 0; i < 4; i++)
	{
		Got.AddItem(class'CoopSquadSplit'.static.PlayerOfSoldier(i, Players));
	}
	Want.Length = 0;
	Want.AddItem(0);
	Want.AddItem(1);
	Want.AddItem(2);
	Want.AddItem(0);
	ExpectInts("four soldiers, three players", Got, Want);
}
