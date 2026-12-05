// A promotion the history no longer allows is refused: another player's soldier (REFUSE_NOT_OWNER), an ability picked
// already, the other ability of a rank that has one, a rank the soldier has not reached, and a cost the soldier and the
// shared pool cannot pay (REFUSE_CANNOT_PROMOTE). Nothing changes.
// Break: BuildPromote skips one of the checks.
class CoopTest_SquadEditPromotionRefusals extends CoopSquadEditFixture;

function Run()
{
	local XComGameState Frame;
	local int Why, Cannot;

	Cannot = class'CoopSquadEdit'.const.REFUSE_CANNOT_PROMOTE;
	Build();
	RankUpTwice(Bob);
	Frame = class'CoopSquadEdit'.static.BuildPromote(PromoteEdit(2, Bob, 1, 0, 0), Why);
	Expect(Frame == none, "the promotion of another player's soldier is applied");
	ExpectInt("not the sender's soldier", Why, class'CoopSquadEdit'.const.REFUSE_NOT_OWNER);
	Frame = class'CoopSquadEdit'.static.BuildPromote(PromoteEdit(1, Bob, 5, 0, 0), Why);
	Expect(Frame == none, "the promotion to a rank Bob has not reached is applied");
	ExpectInt("a rank not reached", Why, Cannot);
	Frame = class'CoopSquadEdit'.static.BuildPromote(PromoteEdit(1, Bob, 1, 0, 100000), Why);
	Expect(Frame == none, "the promotion Bob cannot pay for is applied");
	ExpectInt("a cost too high", Why, Cannot);
	Frame = class'CoopSquadEdit'.static.BuildPromote(PromoteEdit(1, Bob, 1, 0, 0), Why);
	Expect(Frame != none, "the first pick is refused: why=" $ Why);
	if (Frame == none)
	{
		return;
	}
	Submit(Frame);
	Frame = class'CoopSquadEdit'.static.BuildPromote(PromoteEdit(1, Bob, 1, 0, 0), Why);
	Expect(Frame == none, "the same pick twice is applied");
	ExpectInt("a pick made already", Why, Cannot);
	Frame = class'CoopSquadEdit'.static.BuildPromote(PromoteEdit(1, Bob, 1, 1, 0), Why);
	Expect(Frame == none, "the other ability of the rank is applied");
	ExpectInt("the other ability of the rank", Why, Cannot);
}
