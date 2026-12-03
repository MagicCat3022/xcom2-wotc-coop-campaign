// The once-a-second check of the unit flags (CoopUnitFlag.TagAll) changes the tags that differ from their unit's owner:
// a flag made since the last check has no tag, so it shows no owner and is on the list; a flag that shows the right
// owner is left alone; a soldier given away and a unit that left the owner's team are on the list.
// Break: CoopUnitFlag.Stale skips a flag whose tag shows no owner, or compares only the flags that had a tag.
class CoopTest_FlagTagPollNewFlag extends CoopScriptTest;

function Run()
{
	local int NoOwner;
	local array<int> Empty;

	NoOwner = class'CoopOwnership'.const.NO_OWNER;
	ExpectInts("a new flag of Bob's soldier beside two that are right", class'CoopUnitFlag'.static.Stale(Ints(0, NoOwner, 2), Ints(0, 1, 2)), Ints(1));
	ExpectInts("a soldier given from Ann to Cal", class'CoopUnitFlag'.static.Stale(Ints(0, 0), Ints(0, 2)), Ints(1));
	ExpectInts("a unit that left XCom's team", class'CoopUnitFlag'.static.Stale(Ints(1), Ints(NoOwner)), Ints(0));
	ExpectInts("every flag right", class'CoopUnitFlag'.static.Stale(Ints(0, 1, NoOwner), Ints(0, 1, NoOwner)), Empty);
}
