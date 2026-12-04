// The keys of the co-op tag and panel (CoopHeadquartersInput): H opens the chat and C opens or closes the panel whenever the
// tag shows; the pad's Back button does the second over the Avenger's rooms only (the Geoscape uses it); Up, Down, A,
// Enter, B and Escape work the panel only while it is open, and a key nothing here knows is not ours.
// Break: CoopPlayersPanel.KeyAction takes the keys while the panel is closed (Escape and Enter would never reach the
// Avenger's screens), binds the Back button over the Geoscape, or leaves out a key.
class CoopTest_PanelKeys extends CoopScriptTest;

function Run()
{
	ExpectName("H closed", class'CoopPlayersPanel'.static.KeyAction(class'UIUtilities_Input'.const.FXS_KEY_H, false, true), 'chat');
	ExpectName("H open", class'CoopPlayersPanel'.static.KeyAction(class'UIUtilities_Input'.const.FXS_KEY_H, true, true), 'chat');
	ExpectName("C closed", class'CoopPlayersPanel'.static.KeyAction(class'UIUtilities_Input'.const.FXS_KEY_C, false, false), 'toggle');
	ExpectName("C open", class'CoopPlayersPanel'.static.KeyAction(class'UIUtilities_Input'.const.FXS_KEY_C, true, false), 'toggle');
	ExpectName("Back over a room", class'CoopPlayersPanel'.static.KeyAction(class'UIUtilities_Input'.const.FXS_BUTTON_SELECT, false, true), 'toggle');
	ExpectName("Back over the Geoscape", class'CoopPlayersPanel'.static.KeyAction(class'UIUtilities_Input'.const.FXS_BUTTON_SELECT, false, false), '');
	ExpectName("Up open", class'CoopPlayersPanel'.static.KeyAction(class'UIUtilities_Input'.const.FXS_ARROW_UP, true, true), 'up');
	ExpectName("D-pad down open", class'CoopPlayersPanel'.static.KeyAction(class'UIUtilities_Input'.const.FXS_DPAD_DOWN, true, true), 'down');
	ExpectName("A open", class'CoopPlayersPanel'.static.KeyAction(class'UIUtilities_Input'.const.FXS_BUTTON_A, true, true), 'activate');
	ExpectName("Enter open", class'CoopPlayersPanel'.static.KeyAction(class'UIUtilities_Input'.const.FXS_KEY_ENTER, true, false), 'activate');
	ExpectName("Escape open", class'CoopPlayersPanel'.static.KeyAction(class'UIUtilities_Input'.const.FXS_KEY_ESCAPE, true, false), 'close');
	ExpectName("B open", class'CoopPlayersPanel'.static.KeyAction(class'UIUtilities_Input'.const.FXS_BUTTON_B, true, true), 'close');
	ExpectName("Escape closed", class'CoopPlayersPanel'.static.KeyAction(class'UIUtilities_Input'.const.FXS_KEY_ESCAPE, false, true), '');
	ExpectName("Enter closed", class'CoopPlayersPanel'.static.KeyAction(class'UIUtilities_Input'.const.FXS_KEY_ENTER, false, true), '');
	ExpectName("A closed", class'CoopPlayersPanel'.static.KeyAction(class'UIUtilities_Input'.const.FXS_BUTTON_A, false, true), '');
	ExpectName("another key", class'CoopPlayersPanel'.static.KeyAction(class'UIUtilities_Input'.const.FXS_KEY_G, true, true), '');
}

function ExpectName(string What, name Actual, name Expected)
{
	Expect(Actual == Expected, What $ ": " $ Actual $ ", not " $ Expected);
}
