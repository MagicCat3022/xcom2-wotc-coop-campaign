//---------------------------------------------------------------------------------------
//  FILE:    CoopTemplateTests.uc
//  PURPOSE: Runs the script tests of code that looks up game templates (coopkit.scriptunit, template mode).
//           Only XComEditorEngine.Init creates the template managers, and a commandlet never runs it, so these
//           tests run in the SDK editor (XComGame.exe editor -unattended). The strategy element template manager
//           takes the templates of every X2StrategyElement subclass of a loaded package, this one's included, and
//           validates each template once every manager has its templates: the validation of
//           CoopTemplateTestsHook runs Tests, in order (CoopScriptTest.RunTests logs the outcomes), before the
//           editor opens a window. coopkit.scriptunit ends the editor at "ScriptUnit: done".
//           The run's engine ini (config) names the tests to run (Names; every test of Tests when empty) and the
//           fixtures (Fixtures: "<folder relative to XComGame>|<name>|<fingerprint>").
//           The editor creates its world after the validation, and XComGameState.CreateNewStateObject calls
//           BeginTacticalPlay, which reads the world (TACTICALRULES) unless the new object's bInPlay is set: a test
//           that creates state objects sets bInPlay in the defaults of each class it creates.
//---------------------------------------------------------------------------------------
class CoopTemplateTests extends X2StrategyElement config(Engine);

var config array<string> Names;
var config array<string> Fixtures;
var array< class<CoopScriptTest> > Tests;

static function array<X2DataTemplate> CreateTemplates()
{
	local array<X2DataTemplate> Templates;
	local CoopTemplateTestsHook Hook;

	`CREATE_X2TEMPLATE(class'CoopTemplateTestsHook', Hook, 'CoopTemplateTestsHook');
	Templates.AddItem(Hook);
	return Templates;
}

defaultproperties
{
	Tests.Add(class'CoopTest_FixtureParts')
	Tests.Add(class'CoopTest_AmbushSquadKept')
	Tests.Add(class'CoopTest_RoomPowerCoreAfterReport')
	Tests.Add(class'CoopTest_RoomShadowChamberAfterReport')
	Tests.Add(class'CoopTest_RoomProvingGroundAfterReport')
	Tests.Add(class'CoopTest_RoomPowerCoreFlagsEngineering')
	Tests.Add(class'CoopTest_FollowResearchRollsExhausted')
	Tests.Add(class'CoopTest_FollowResearchRollsUnmet')
	Tests.Add(class'CoopTest_NewUnitTakesSourceOwner')
	Tests.Add(class'CoopTest_PickerPlainMoves')
	Tests.Add(class'CoopTest_HackedUnitTakesNewOwner')
	Tests.Add(class'CoopTest_MindControlJoinsControllerGroup')
	Tests.Add(class'CoopTest_TakenBackSoldierJoinsHostGroup')
	Tests.Add(class'CoopTest_SkulljackSinglePlayerChance')
	Tests.Add(class'CoopTest_HitChanceLine')
	Tests.Add(class'CoopTest_MindControlUseLine')
	Tests.Add(class'CoopTest_SquadEditApplied')
	Tests.Add(class'CoopTest_SquadEditTakenItemRefused')
	Tests.Add(class'CoopTest_SquadEditOtherSoldierRefused')
	Tests.Add(class'CoopTest_SquadEditStaleSlotRefused')
	Tests.Add(class'CoopTest_SquadEditReadsLoadoutFrame')
	Tests.Add(class'CoopTest_SquadEditDropApplied')
	Tests.Add(class'CoopTest_SquadEditDropOwnerRule')
	Tests.Add(class'CoopTest_SquadEditDropRefusals')
	Tests.Add(class'CoopTest_SquadEditReadsDropFrame')
	Tests.Add(class'CoopTest_SquadEditClassifiesFrames')
	Tests.Add(class'CoopTest_SquadEditUtilityOrderKept')
	Tests.Add(class'CoopTest_SquadEditIntroFlags')
	Tests.Add(class'CoopTest_SquadEditPromotionApplied')
	Tests.Add(class'CoopTest_SquadEditPromotionRefusals')
	Tests.Add(class'CoopTest_SquadEditReadsPromotionFrame')
	Tests.Add(class'CoopTest_SquadEditQueueArrivalOrder')
	Tests.Add(class'CoopTest_SquadSlotHandOver')
	Tests.Add(class'CoopTest_ProbeObliterateUndoesFrames')
	Tests.Add(class'CoopTest_ProbeObjectIDCounter')
	Tests.Add(class'CoopTest_ProbeOldVersionCopy')
	Tests.Add(class'CoopTest_ProbeRebaseCycle')
	Tests.Add(class'CoopTest_ProbeMergeOverOptimistic')
	Tests.Add(class'CoopTest_ProbeObliterateTakesMerge')
	Tests.Add(class'CoopTest_ProbeSecondRollbackKeepsMerge')
	Tests.Add(class'CoopTest_OptimismSettledByBatch')
	Tests.Add(class'CoopTest_OptimismReappliedAfterUnrelatedBatch')
	Tests.Add(class'CoopTest_OptimismRefusedOnRace')
	Tests.Add(class'CoopTest_OptimismRefusalWaitsForBatch')
	Tests.Add(class'CoopTest_SquadEditSameIntentNoChange')
	Tests.Add(class'CoopTest_OptimismDoneSilent')
	Tests.Add(class'CoopTest_OptimismGapClick')
	Tests.Add(class'CoopTest_OptimismGuardLowered')
	Tests.Add(class'CoopTest_OptimismSecondRollbackKeepsMerge')
	Tests.Add(class'CoopTest_NoiseAlertVisualization')
	Tests.Add(class'CoopTest_ChosenAlertRepaired')
}
