//---------------------------------------------------------------------------------------
//  FILE:    CoopHUDSettings.uc
//  PURPOSE: The player's co-op HUD choices that last across game restarts (XComCoopHUD.ini in the player's config
//           folder; CoopPlayersPanel saves them). Its own class and file: the classes of XComCoopCampaign.ini keep
//           runtime state there that must never be saved.
//---------------------------------------------------------------------------------------
class CoopHUDSettings extends Object config(CoopHUD);

var config bool bPlayersHidden;    // the player panel's Players button hid it
