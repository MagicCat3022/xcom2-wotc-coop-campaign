// The guest's return flight (CoopBriefingEnd) shows the latest poster as CHL's return flight does: with CHL's automatic
// mission photo off it shows none unless the player took a photo this mission, and that photo shows once.
// Break: PosterShows ignores bDisableAutomaticMissionPhoto, or leaves bManualPhotoTakenOnLastMission set.
class CoopTest_ReturnFlightPoster extends CoopScriptTest;

function Run()
{
	class'CHHelpers'.default.bDisableAutomaticMissionPhoto = false;
	class'CHHelpers'.default.bManualPhotoTakenOnLastMission = false;
	Expect(class'CoopBriefingEnd'.static.PosterShows(), "the poster shows with the automatic photo on");

	class'CHHelpers'.default.bDisableAutomaticMissionPhoto = true;
	Expect(!class'CoopBriefingEnd'.static.PosterShows(), "no poster with the automatic photo off and no photo taken");

	class'CHHelpers'.default.bManualPhotoTakenOnLastMission = true;
	Expect(class'CoopBriefingEnd'.static.PosterShows(), "the poster shows with the automatic photo off and a photo taken");
	Expect(!class'CHHelpers'.default.bManualPhotoTakenOnLastMission, "the photo taken shows once");
	Expect(!class'CoopBriefingEnd'.static.PosterShows(), "no poster on the next return flight");

	class'CHHelpers'.default.bDisableAutomaticMissionPhoto = false;
}
