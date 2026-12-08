// Each reason of a refusal reads as one of the game's notices (CoopAvengerFeed.SplitLine): a title and a body that are
// whole sentences, neither cut. The promotion's reason has its own title. An item another player took names that
// player: "Ann took that item first."
// Break: a reason's text has no localization in the .int (the notice shows nothing), or is longer than the notice's lines
// (the notice cuts it mid-sentence), or the taken item's notice does not name the player who took it.
class CoopTest_SquadEditRefusalTexts extends CoopScriptTest;

function Run()
{
	local int Why;

	for (Why = 1; Why <= 8; Why++)
	{
		Check(Why, class'CoopSquadEdit'.const.EDIT_EQUIP, "Loadout change refused");
	}
	Check(class'CoopSquadEdit'.const.REFUSE_CANNOT_PROMOTE, class'CoopSquadEdit'.const.EDIT_PROMOTE, "Promotion refused");
	class'CoopRole'.default.LocalSlotOverride = 1;
	class'CoopRoster'.default.PlayerNames.Length = 1;
	class'CoopRoster'.default.PlayerNames[0] = "Ann";
	Check(class'CoopSquadEdit'.const.REFUSE_ITEM_GONE, class'CoopSquadEdit'.const.EDIT_EQUIP, "Loadout change refused", 0);
	ExpectStr("the taken item's notice", class'CoopSquadEdit'.static.RefusalText(class'CoopSquadEdit'.const.REFUSE_ITEM_GONE,
		class'CoopSquadEdit'.const.EDIT_EQUIP, 0), "Loadout change refused: Ann took that item first.");
}

function Check(int Why, int Kind, string Title, optional int Who = -1)
{
	local string Line, ShownTitle, Body;

	Line = class'CoopSquadEdit'.static.RefusalText(Why, Kind, Who);
	class'CoopAvengerFeed'.static.SplitLine(Line, ShownTitle, Body);
	ExpectStr("title of reason" @ Why, ShownTitle, Title);
	ExpectStr("the line of reason" @ Why, ShownTitle $ ": " $ Body, Line);
	Expect(Right(Body, 1) == "." && Len(Body) > 12, "body of reason" @ Why $ ": \"" $ Body $ "\" is not a whole sentence");
}
