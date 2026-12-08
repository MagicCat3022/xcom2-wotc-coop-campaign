// Co-op needs the Community Highlander at the version the mod compiles against or a later one (CoopChl): no CHL and an
// older CHL each give the player a sentence that names the need, and the CHL of this build (the pinned one) gives none.
// Break: ProblemFor compares only the major version, or takes an older minor or patch version, or Present reads the
// class the wrong way round.
class CoopTest_ChlVersionCheck extends CoopScriptTest;

function Run()
{
	local string Pinned;

	Pinned = class'CoopChl'.const.MIN_MAJOR $ "." $ class'CoopChl'.const.MIN_MINOR $ "." $ class'CoopChl'.const.MIN_PATCH;
	Expect(class'CoopChl'.static.Present(), "this build runs on CHL, and CoopChl reads it as absent");
	ExpectStr("the running CHL's version", class'CoopChl'.static.VersionText(), Pinned);
	ExpectStr("the problem with this build's CHL", class'CoopChl'.static.Problem(), "");

	ExpectText("no CHL", class'CoopChl'.static.ProblemFor(false, 0, 0, 0), "needs the mod X2WOTCCommunityHighlander");
	ExpectText("an older minor version", class'CoopChl'.static.ProblemFor(true, 1, 31, 9), Pinned @ "or later");
	ExpectText("an older minor version's own number", class'CoopChl'.static.ProblemFor(true, 1, 31, 9), "runs 1.31.9.");
	ExpectText("an older major version", class'CoopChl'.static.ProblemFor(true, 0, 99, 99), "runs 0.99.99.");
	ExpectStr("the pinned version", class'CoopChl'.static.ProblemFor(true, class'CoopChl'.const.MIN_MAJOR,
		class'CoopChl'.const.MIN_MINOR, class'CoopChl'.const.MIN_PATCH), "");
	ExpectStr("a later patch", class'CoopChl'.static.ProblemFor(true, class'CoopChl'.const.MIN_MAJOR,
		class'CoopChl'.const.MIN_MINOR, class'CoopChl'.const.MIN_PATCH + 1), "");
	ExpectStr("a later minor version with patch 0", class'CoopChl'.static.ProblemFor(true, class'CoopChl'.const.MIN_MAJOR,
		class'CoopChl'.const.MIN_MINOR + 1, 0), "");
	ExpectStr("a later major version", class'CoopChl'.static.ProblemFor(true, class'CoopChl'.const.MIN_MAJOR + 1, 0, 0), "");
	if (class'CoopChl'.const.MIN_PATCH > 0)
	{
		ExpectText("an older patch", class'CoopChl'.static.ProblemFor(true, class'CoopChl'.const.MIN_MAJOR,
			class'CoopChl'.const.MIN_MINOR, class'CoopChl'.const.MIN_PATCH - 1), "or later");
	}
}
