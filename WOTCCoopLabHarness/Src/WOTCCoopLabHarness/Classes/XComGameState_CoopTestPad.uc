//---------------------------------------------------------------------------------------
//  FILE:    XComGameState_CoopTestPad.uc
//  PURPOSE: Test only (@padframe, CoopSharedSteps.PadFrame): data that makes a frame large, so a lab test streams a
//           history of a known size. Nothing reads it.
//---------------------------------------------------------------------------------------
class XComGameState_CoopTestPad extends XComGameState_BaseObject;

var array<int> Data;
