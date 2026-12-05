// On the host, a guest's promotion (CoopSquadEdit.BuildPromote) gives its soldier the ability: Bob, a Corporal Ranger, picks
// the first ability of rank 1.
// Break: BuildPromote does not buy the ability, or buys another branch or rank.
class CoopTest_SquadEditPromotionApplied extends CoopSquadEditFixture;

function Run()
{
	local XComGameState Frame;
	local int Why;

	Build();
	RankUpTwice(Bob);
	Frame = class'CoopSquadEdit'.static.BuildPromote(PromoteEdit(1, Bob, 1, 0, 0), Why);
	Expect(Frame != none, "the promotion is refused: why=" $ Why);
	if (Frame == none)
	{
		return;
	}
	Submit(Frame);
	Expect(class'CoopSquadEdit'.static.Picked(XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Bob.ObjectID)), 1, 0),
		"Bob did not pick the ability of rank 1, branch 0");
	Expect(!class'CoopSquadEdit'.static.Picked(XComGameState_Unit(`XCOMHISTORY.GetGameStateForObjectID(Bob.ObjectID)), 1, 1),
		"Bob picked the other ability of rank 1");
}
