// The squad view's rows (CoopSquadPanel) come from the host's lines "1. Rk. Name  <font color='#X'>Owner</font>": the
// label is the line up to the owner, the owner its HTML, and a guest's own soldier is found by its name, once even when
// two soldiers share one; the header's label line stays within its width.
// Break: CoopSquadPanel.SplitLine, SoldierName or OwnIndexOf lets a name show twice or matches the wrong soldier.
class CoopTest_SquadLinesSplit extends CoopScriptTest;

function Run()
{
	local string Label, OwnerHtml;
	local array<string> Own;

	class'CoopSquadPanel'.static.SplitLine("2. Sgt. Li Ming  <font color='#53B45E'>Ann</font>", Label, OwnerHtml);
	ExpectStr("the label", Label, "2. Sgt. Li Ming");
	ExpectStr("the owner", OwnerHtml, "<font color='#53B45E'>Ann</font>");
	class'CoopSquadPanel'.static.SplitLine("3. Rk. Olga", Label, OwnerHtml);
	ExpectStr("a soldier nobody owns", Label, "3. Rk. Olga");
	ExpectStr("no owner", OwnerHtml, "");
	ExpectStr("the name", class'CoopSquadPanel'.static.SoldierName("2. Sgt. Li Ming"), "Sgt. Li Ming");
	ExpectStr("an empty slot", class'CoopSquadPanel'.static.SoldierName("4. (empty)"), "(empty)");
	Own.AddItem("");
	Own.AddItem("Sgt. Li Ming");
	Own.AddItem("Sgt. Li Ming");
	ExpectInt("the first of two of one name", class'CoopSquadPanel'.static.OwnIndexOf("1. Sgt. Li Ming", Own), 1);
	ExpectInt("the second", class'CoopSquadPanel'.static.OwnIndexOf("2. Sgt. Li Ming", Own), 2);
	ExpectInt("a third line of that name", class'CoopSquadPanel'.static.OwnIndexOf("3. Sgt. Li Ming", Own), INDEX_NONE);
	ExpectStr("the header's label", class'CoopSquadPanel'.static.HeaderLabel("Ann", "Operation Empty Spark"), "Ann is picking - Operation Empty Spark");
	ExpectStr("a long label", class'CoopSquadPanel'.static.HeaderLabel("Meowster's Kitten Ext...", "Operation Empty Spark - Protect the Device"),
		"Meowster's Kitten Ext... is picking - Operation...");
	ExpectStr("no mission", class'CoopSquadPanel'.static.HeaderLabel("Ann", ""), "Ann is picking");
	ExpectInt("a soldier that is not this player's", class'CoopSquadPanel'.static.OwnIndexOf("4. Rk. Olga", Own), INDEX_NONE);
}
