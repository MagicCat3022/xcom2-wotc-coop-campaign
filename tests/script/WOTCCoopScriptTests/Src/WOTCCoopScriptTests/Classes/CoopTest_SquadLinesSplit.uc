// The squad view's rows (CoopSquadPanel) come from the host's lines "Rk. Name  <font color='#X'>Owner</font>": the
// label is the line up to the owner, the owner its HTML, and a guest's own soldier is found by its name, once even when
// two soldiers share one; the header's label line stays within its width.
// Break: CoopSquadPanel.SplitLine or OwnIndexOf lets a name show twice or matches the wrong soldier.
class CoopTest_SquadLinesSplit extends CoopScriptTest;

function Run()
{
	local string Label, OwnerHtml;
	local array<string> Own;

	class'CoopSquadPanel'.static.SplitLine("Sgt. Li Ming  <font color='#53B45E'>Ann</font>", Label, OwnerHtml);
	ExpectStr("the label", Label, "Sgt. Li Ming");
	ExpectStr("the owner", OwnerHtml, "<font color='#53B45E'>Ann</font>");
	class'CoopSquadPanel'.static.SplitLine("Rk. Olga", Label, OwnerHtml);
	ExpectStr("a soldier nobody owns", Label, "Rk. Olga");
	ExpectStr("no owner", OwnerHtml, "");
	Own.AddItem("");
	Own.AddItem("Sgt. Li Ming");
	Own.AddItem("Sgt. Li Ming");
	ExpectInt("the first of two of one name", class'CoopSquadPanel'.static.OwnIndexOf("Sgt. Li Ming", Own), 1);
	ExpectInt("the second", class'CoopSquadPanel'.static.OwnIndexOf("Sgt. Li Ming", Own), 2);
	ExpectInt("a third line of that name", class'CoopSquadPanel'.static.OwnIndexOf("Sgt. Li Ming", Own), INDEX_NONE);
	ExpectInt("a soldier that is not this player's", class'CoopSquadPanel'.static.OwnIndexOf("Rk. Olga", Own), INDEX_NONE);
	ExpectStr("the header's label", class'CoopSquadPanel'.static.HeaderLabel("Ann"), "Ann is picking the squad");
	ExpectStr("a long name", class'CoopSquadPanel'.static.HeaderLabel("Meowster's Kitten Extraordinaire the Third"),
		"Meowster's Kitten Extraordinaire the Third is p...");
}
