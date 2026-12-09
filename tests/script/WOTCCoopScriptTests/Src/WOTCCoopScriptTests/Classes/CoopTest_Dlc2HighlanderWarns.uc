// Alien Hunters without CHL's component for it (CoopChl.Dlc2Missing) is a warning, not a requirement: the machine still
// hosts and joins (CoopRequirements.Refuse lets both through), and the main menu tells the player once, with the
// component's Workshop item, and waits until that dialog is up. Without the DLC, or with the component, the main menu
// has nothing to tell. An unmet requirement's dialog comes first, and is the start's one dialog.
// Break: Problem returns the warning (the machine is refused), TellOnMenu skips the warning or counts it as shown before
// the dialog is up, or the warning drops the Workshop item.
class CoopTest_Dlc2HighlanderWarns extends CoopScriptTest;

function Run()
{
	class'CoopRequirements'.default.TestProblem = "";
	class'CoopRequirements'.default.bToldOnMenu = false;
	class'CoopChl'.default.Dlc2Answer = 2;

	Expect(InStr(class'CoopChl'.static.Dlc2Warning(), "item 2534737016") != INDEX_NONE,
		"the warning names no Workshop item: " $ class'CoopChl'.static.Dlc2Warning());
	ExpectStr("the requirement Alien Hunters' component fails", class'CoopRequirements'.static.Problem(), "");
	Expect(!class'CoopRequirements'.static.Refuse("host"), "a machine without Alien Hunters' component may not host");
	Expect(!class'CoopRequirements'.static.Refuse("join"), "a machine without Alien Hunters' component may not join");
	class'CoopRequirements'.static.TellOnMenu(true);    // a commandlet has no presentation layer: the dialog cannot go up
	Expect(!class'CoopRequirements'.default.bToldOnMenu, "the main menu found nothing to tell, or counted a warning that did not go up");

	class'CoopRequirements'.default.TestProblem = "test: no Community Highlander";
	Expect(class'CoopRequirements'.static.Refuse("host"), "the warning hid an unmet requirement");
	class'CoopRequirements'.default.TestProblem = "";

	class'CoopChl'.default.Dlc2Answer = 1;
	ExpectStr("the warning with Alien Hunters' component or without the DLC", class'CoopChl'.static.Dlc2Warning(), "");
	class'CoopRequirements'.static.TellOnMenu(true);
	Expect(class'CoopRequirements'.default.bToldOnMenu, "the main menu keeps looking with nothing to tell");
	class'CoopRequirements'.default.bToldOnMenu = false;
}
