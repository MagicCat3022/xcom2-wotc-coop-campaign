//---------------------------------------------------------------------------------------
//  FILE:    CoopHostSettings.uc
//  PURPOSE: The host's choices that last across game restarts (XComCoopHost.ini in the player's config folder;
//           CoopHostScreen saves them). Its own class and file: the classes of XComCoopCampaign.ini keep runtime
//           state there that must never be saved.
//---------------------------------------------------------------------------------------
class CoopHostSettings extends Object config(CoopHost);

var config string TurnMode;    // the Mission turns button: "PerPlayer" or "Shared"; "" until clicked (CoopTactical.TurnMode)
