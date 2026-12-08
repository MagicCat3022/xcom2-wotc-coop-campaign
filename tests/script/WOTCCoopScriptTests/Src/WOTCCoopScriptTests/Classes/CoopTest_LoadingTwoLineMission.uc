// The loading screen's mission name can wrap: a two-line name is 85 high (gallery run
// 20261207-213407-test_gallery[modals]-vu_uvfof), a one-line name 38. The step list sits under the name either way,
// and a one-line name leaves the step list where the box puts it.
// Break: CoopLoadingScreen.TextExtra ignores the height, or MISSION_H is the two-line height.
class CoopTest_LoadingTwoLineMission extends CoopScriptTest;

function Run()
{
	local int Extra;

	Extra = class'CoopLoadingScreen'.static.TextExtra(85, class'CoopLoadingScreen'.const.MISSION_H);
	Expect(class'CoopLoadingScreen'.const.STEPS_Y + Extra >= class'CoopLoadingScreen'.const.MISSION_Y + 85,
		"the step list starts above the bottom of a two-line mission name");
	ExpectInt("the step list's shift under a one-line name",
		class'CoopLoadingScreen'.static.TextExtra(38, class'CoopLoadingScreen'.const.MISSION_H), 1);
}
