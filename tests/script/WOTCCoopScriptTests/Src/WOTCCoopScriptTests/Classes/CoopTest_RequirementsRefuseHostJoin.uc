// A machine that lacks what co-op needs (CoopRequirements.Problem) neither hosts nor joins: the co-op screen's Host
// (CoopMenu.HostFromAvenger) leaves the campaign as it was, no server opens (CoopLink.HostOpen), and a join
// (CoopLink.GuestConnect) remembers no host and starts no connection attempts. The main menu's dialog waits until the
// menu is in front and the dialog is up. With every requirement met, both go on.
// Break: one of HostFromAvenger, HostOpen or GuestConnect skips CoopRequirements.Refuse, or TellOnMenu counts the
// dialog as shown before it is up.
class CoopTest_RequirementsRefuseHostJoin extends CoopScriptTest;

function Run()
{
	TestNet();
	HostRuleset();
	class'CoopSteamJoin'.default.bStarting = false;
	class'CoopLink'.default.GuestHost = "";
	class'CoopLink'.default.bJoinRetry = false;
	class'CoopLink'.default.HostPort = 0;
	class'CoopRequirements'.default.bToldOnMenu = false;
	class'CoopRequirements'.default.TestProblem = "test: no Community Highlander";

	Expect(class'CoopRequirements'.static.Refuse("host"), "a machine without the Highlander is not refused");
	class'CoopMenu'.static.HostFromAvenger();
	Expect(!class'CoopRole'.static.CoopActive(), "a refused host made the campaign a co-op one");
	Expect(!class'CoopLink'.static.HostOpen(7781), "a refused host opened a server");
	Expect(!`XCOMNETMANAGER.HasServerConnection(), "a refused host has a server");
	ExpectInt("the refused host's port", class'CoopLink'.default.HostPort, 0);
	Expect(!class'CoopLink'.static.GuestConnect("10.0.0.12", 7778), "a refused join connected");
	ExpectStr("the refused join's host", class'CoopLink'.default.GuestHost, "");
	Expect(!class'CoopLink'.default.bJoinRetry, "a refused join tries again");

	class'CoopRequirements'.static.TellOnMenu(false);
	Expect(!class'CoopRequirements'.default.bToldOnMenu, "the main menu told the player while another screen was in front");
	class'CoopRequirements'.static.TellOnMenu(true);    // a commandlet has no presentation layer: the dialog cannot go up
	Expect(!class'CoopRequirements'.default.bToldOnMenu, "the main menu counted a dialog that did not go up");

	class'CoopRequirements'.default.TestProblem = "";
	Expect(!class'CoopRequirements'.static.Refuse("join"), "a machine with the Highlander is refused");
	class'CoopRequirements'.static.TellOnMenu(true);
	Expect(class'CoopRequirements'.default.bToldOnMenu, "the main menu keeps looking with nothing to tell");
	class'CoopRequirements'.default.bToldOnMenu = false;
}
