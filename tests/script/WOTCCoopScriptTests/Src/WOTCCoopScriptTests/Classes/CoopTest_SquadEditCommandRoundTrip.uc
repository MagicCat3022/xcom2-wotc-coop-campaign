// The "CoopSquadEdit" command carries every field of an edit, in the order Encode writes them, and Decode reads them
// back: the same literals come out.
// Break: Encode and Decode disagree on the order, or one of them leaves out a field (the kind, or a promotion's rank,
// branch and cost).
class CoopTest_SquadEditCommandRoundTrip extends CoopScriptTest;

function Run()
{
	local CoopSquadEdit.SquadEdit Edit, Back;
	local array<byte> Params;

	Edit.FromSlot = 2;
	Edit.Kind = 2;
	Edit.Soldier = 311;
	Edit.InvSlot = 5;
	Edit.ItemRef = 412;
	Edit.PrevItem = 413;
	Edit.Rank = 3;
	Edit.Branch = 1;
	Edit.Cost = 25;
	Edit.Seq = 9;
	class'CoopSquadEdit'.static.Encode(Edit, Params);
	class'CoopSquadEdit'.static.Decode(Params, Back);
	ExpectInt("player", Back.FromSlot, 2);
	ExpectInt("kind", Back.Kind, 2);
	ExpectInt("soldier", Back.Soldier, 311);
	ExpectInt("slot", Back.InvSlot, 5);
	ExpectInt("item", Back.ItemRef, 412);
	ExpectInt("replaced item", Back.PrevItem, 413);
	ExpectInt("rank", Back.Rank, 3);
	ExpectInt("branch", Back.Branch, 1);
	ExpectInt("cost", Back.Cost, 25);
	ExpectInt("sequence", Back.Seq, 9);
}
