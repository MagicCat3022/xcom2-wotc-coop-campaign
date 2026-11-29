//---------------------------------------------------------------------------------------
//  FILE:    CoopScriptTestsCommandlet.uc
//  PURPOSE: Runs the script tests (coopkit.scriptunit):
//             XComGame.com run WOTCCoopScriptTests.CoopScriptTestsCommandlet [test=<name> ...]
//               [fixture=<folder relative to XComGame>|<name>|<fingerprint> ...]
//           Without test= it runs every test of Tests, in order. For each test it logs "ScriptUnit: RUN <name>",
//           then "ScriptUnit: PASS <name>", "ScriptUnit: FAIL <name>: <detail>" or "ScriptUnit: SKIP <name>: <why>";
//           "ScriptUnit: done ..." follows the last test.
//           A commandlet's editor engine creates no history and none of the managers the game creates at its start
//           (XComEditorEngine.Init does not run): each test gets a new history, event manager, card manager and
//           network manager. Template managers have no script constructor (Engine.TemplateManagerMap): code that
//           looks a template up through one ends the process with an assert (an object created without its
//           template, as a loaded history's objects are; X2SitRepTemplateManager.IterateEffects).
//---------------------------------------------------------------------------------------
class CoopScriptTestsCommandlet extends Commandlet;

var array< class<CoopScriptTest> > Tests;

event int Main(string Params)
{
	local array<string> Args, Names, Fixtures;
	local string Arg, Name;
	local class<CoopScriptTest> TestClass;
	local CoopScriptTest Test;
	local int Passed, Failed, Skipped;

	ParseStringIntoArray(Params, Args, " ", true);
	foreach Args(Arg)
	{
		if (Left(Arg, 5) == "test=")
		{
			Names.AddItem(Mid(Arg, 5));
		}
		else if (Left(Arg, 8) == "fixture=")
		{
			Fixtures.AddItem(Mid(Arg, 8));
		}
	}
	foreach Tests(TestClass)
	{
		Name = Mid(string(TestClass.Name), Len("CoopTest_"));
		if (Names.Length > 0 && Names.Find(Name) == INDEX_NONE)
		{
			continue;
		}
		`log("RUN" @ Name,, 'ScriptUnit');
		class'CoopScriptTest'.static.NewEngineState();
		Test = new TestClass;
		Test.Fixtures = Fixtures;
		Test.Run();
		if (Test.Failure != "")
		{
			Failed++;
			`log("FAIL" @ Name $ ":" @ Test.Failure,, 'ScriptUnit');
		}
		else if (Test.SkipReason != "")
		{
			Skipped++;
			`log("SKIP" @ Name $ ":" @ Test.SkipReason,, 'ScriptUnit');
		}
		else
		{
			Passed++;
			`log("PASS" @ Name,, 'ScriptUnit');
		}
	}
	`log("done passed=" $ Passed @ "failed=" $ Failed @ "skipped=" $ Skipped,, 'ScriptUnit');
	return Failed > 0 ? 1 : 0;
}

defaultproperties
{
	Tests.Add(class'CoopTest_ObjectivesNoCancel')
	Tests.Add(class'CoopTest_FixtureParts')
	Tests.Add(class'CoopTest_SweepInPlaceChange')
	Tests.Add(class'CoopTest_SweepShiftedObjects')
	Tests.Add(class'CoopTest_SquadGuestIntoHostSlot')
	Tests.Add(class'CoopTest_SquadOtherOwnerUndone')
	Tests.Add(class'CoopTest_SquadClaimUnowned')
	Tests.Add(class'CoopTest_AckLastCompletes')
	Tests.Add(class'CoopTest_AckStrayIgnored')
	Tests.Add(class'CoopTest_AckUnknownGuest')
	Tests.Add(class'CoopTest_PacerBatches')
	Tests.Add(class'CoopTest_PacerStaleMark')
	Tests.Add(class'CoopTest_PacerConnectionClosed')
	Tests.Add(class'CoopTest_ResyncAttemptsBounded')
	Tests.Add(class'CoopTest_ResyncNoResultUncounted')
	Tests.Add(class'CoopTest_BatonTakenVoidsGrant')
	Tests.Add(class'CoopTest_GrantWaitsForHeldBatch')
}
