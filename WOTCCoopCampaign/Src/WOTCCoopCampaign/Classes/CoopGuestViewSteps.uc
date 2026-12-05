//---------------------------------------------------------------------------------------
//  FILE:    CoopGuestViewSteps.uc
//  PURPOSE: Harness command of the guest's squad view (tests/test_mission.py, tests/test_guide.py): the tests of the
//           control lend (CoopSquadLend) need a host whose Squad Select a guest cannot copy, as robojumper's is, and the
//           lab has the game's own. "@squadkind TEXT" on the host makes its squad view command name TEXT as what its
//           Squad Select is (CoopSquadView.KindOf): the guest's squad panel then has the Loadout buttons and no Open
//           Squad Select button. "@squadkind" alone sets it back. "@refuseedit" on the host makes it refuse the next
//           guest edit it takes off its queue, as an edit of an item that is gone is (the guest's card reads REFUSED).
//---------------------------------------------------------------------------------------
class CoopGuestViewSteps extends Actor;

// Returns false for commands this class does not know.
static function bool Run(string Cmd)
{
	if (Left(Cmd, 10) ~= "squadkind ")
	{
		class'CoopSquadView'.default.TestKind = Mid(Cmd, 10);
		`log("squadkind" @ class'CoopSquadView'.default.TestKind,, 'CoopSquad');
	}
	else if (Cmd ~= "squadkind")
	{
		class'CoopSquadView'.default.TestKind = "";
		`log("squadkind reset",, 'CoopSquad');
	}
	else if (Cmd ~= "refuseedit")
	{
		class'CoopSquadEdit'.default.bRefuseNext = true;
		`log("refuseedit: the next guest edit is refused",, 'CoopSquad');
	}
	else
	{
		return false;
	}
	return true;
}
