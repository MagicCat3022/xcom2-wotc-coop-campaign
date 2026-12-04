// A mission name that wraps pushes the loading screen's steps down by the extra lines: the extra height is the text's
// own height (Flash's textHeight, 37 for one line of the 28 px title font, 81 for two as in the gallery run
// 20261204-034155 where "Operation Brooding Daze - Recover Item from ADVENT Facility" wrapped behind the first step)
// plus 4 of gutter, less the one-line height. A one-line name and a text with no height yet add nothing.
// Break: CoopLoadingScreen.TextExtra leaves the gutter out, or returns the whole height instead of the extra.
class CoopTest_LoadingMissionExtra extends CoopScriptTest;

function Run()
{
	ExpectInt("one line", class'CoopLoadingScreen'.static.TextExtra(37.0, class'CoopLoadingScreen'.const.MISSION_H), 0);
	ExpectInt("two lines", class'CoopLoadingScreen'.static.TextExtra(81.0, class'CoopLoadingScreen'.const.MISSION_H), 44);
	ExpectInt("three lines", class'CoopLoadingScreen'.static.TextExtra(125.0, class'CoopLoadingScreen'.const.MISSION_H), 88);
	ExpectInt("no height yet", class'CoopLoadingScreen'.static.TextExtra(0.0, class'CoopLoadingScreen'.const.MISSION_H), 0);
	ExpectInt("the host's line, one line", class'CoopLoadingScreen'.static.TextExtra(26.0, class'CoopLoadingScreen'.const.NOANSWER_ONE_H), 0);
	ExpectInt("the host's line, two lines", class'CoopLoadingScreen'.static.TextExtra(52.0, class'CoopLoadingScreen'.const.NOANSWER_ONE_H), 26);
}
