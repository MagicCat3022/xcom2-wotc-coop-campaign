// Every fixture stored with the mod's fingerprint format, loaded here, gives the fingerprint parts the game logged
// when it saved the fixture (fixture.json "fp"). The soldiers' part is left out: a loaded unit looks its character
// template up in a template manager, which a commandlet does not have. coopkit.scriptunit passes the fixtures: each
// save without its header (the history the game wrote), and its fingerprint.
// Break: a change to what a part hashes, or how, while CoopFingerprint.FORMAT stays: a peer on an older build and
// every stored fixture fingerprint then disagree with this build's (test_fixture_join compares them).
class CoopTest_FixtureParts extends CoopScriptTest;

function Run()
{
	local array<string> Fields;
	local string Fixture, Parts, Logged;
	local CoopFingerprint Fp;

	if (Fixtures.Length == 0)
	{
		SkipReason = "no fixture stored with this fingerprint format";
		return;
	}
	foreach Fixtures(Fixture)
	{
		ParseStringIntoArray(Fixture, Fields, "|", false);
		NewEngineState();
		if (!`XCOMHISTORY.ReadHistoryFromFile(Fields[0], Fields[1]))
		{
			Expect(false, Fields[1] $ ": the history did not load from" @ Fields[0]);
			continue;
		}
		Fp = new class'CoopFingerprint';
		Parts = ".ahq:" $ ToHex(Fp.AlienPart()) $ ".ch:" $ ToHex(Fp.ChosenPart()) $ ".res:" $ ToHex(Fp.ResistancePart())
			$ ".ca:" $ ToHex(Fp.CovertPart()) $ ".ms:" $ ToHex(Fp.MissionPart()) $ ".obj:" $ ToHex(Fp.ObjectivePart())
			$ ".bm:" $ ToHex(Fp.BlackMarketPart());
		Logged = Mid(Fields[2], InStr(Fields[2], ".ahq:"), Len(Parts));
		`log(Fields[1] $ ":" @ `XCOMHISTORY.GetNumGameStates() @ "frames, parts" @ Parts,, 'ScriptUnit');
		Expect(Parts == Logged, Fields[1] $ ": the parts are" @ Parts $ ", the game logged" @ Logged);
	}
}
