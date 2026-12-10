"""No screen listener keeps an actor past a map change (P4; skill://xcom2-modding 4.2).

A UIScreenListener's events run on its class default object, which lives as long as the process. A field of it that
holds an Actor (a screen, a panel, a list row: UIPanel derives from Actor) keeps that actor's world alive, and the next
map load stops the game at "World ... not cleaned up by garbage collection" (UnGame.cpp:3107). Runs plap9_hz
(test_gallery[avenger]) and _7jsndef (test_guide_campaign) stopped there on UIScreenListener_CoopChat:HudScreen until
407d9c0. Such a field is fine only when CoopWorldCleanup clears it at the map's unload: CoopWorldCleanup calls the
listener's ForgetWorld on its default object, and that function sets the field to none (an array's Length to 0).
The class tree comes from the SDK's original sources, the mod's and its lab harness's.
"""
import pytest

from tests.offline import ucsource

SDK = ucsource.sdk_root()
pytestmark = pytest.mark.skipif(SDK is None, reason="needs the SDK's original sources (XCOM2_SDK)")

CLEANUP = "CoopWorldCleanup"


def cleaned_listeners(folders=ucsource.CLASS_FOLDERS) -> set[str]:
    """The classes whose ForgetWorld CoopWorldCleanup calls (on their default object)."""
    c = ucsource.code(ucsource.class_file(CLEANUP, folders))
    return {c.qualifier(i) for i in c.calls("ForgetWorld")} - {None}


def clears(c: ucsource.Code, field: str) -> bool:
    """The class's ForgetWorld sets the field to none, or its Length to 0."""
    body, t = c.body("ForgetWorld"), c.toks
    if body is None:
        return False
    texts = [x.text.lower() for x in t[body.start:body.end]]
    name = field.lower()
    return any(texts[k] == name and (texts[k + 1:k + 3] == ["=", "none"] or texts[k + 1:k + 5] == [".", "length", "=", "0"])
               for k in range(len(texts) - 2))


def held_actors(folders=ucsource.CLASS_FOLDERS) -> list[str]:
    parents = ucsource.class_parents(ucsource.sdk_class_folders(SDK) + folders)
    cleaned = cleaned_listeners(folders)
    found = []
    for path in ucsource.source_files(folders):
        if not ucsource.derives(path.stem, "UIScreenListener", parents):
            continue
        c = ucsource.code(path)
        for f in ucsource.fields(c):
            if ucsource.derives(f.type, "Actor", parents) and not (path.stem in cleaned and clears(c, f.name)):
                found.append(f"{f.where} {path.stem}.{f.name} ({f.type}, an Actor) outlives the map: clear it in "
                             f"the listener's ForgetWorld and call that from {CLEANUP}.ForgetWorld")
    return found


def test_no_screen_listener_field_holds_an_actor_past_a_map_change():
    # P4 (407d9c0). break: add `var UIScreen HudScreen;` to UIScreenListener_CoopChat, or drop `LoadScreen = none;`
    # from UIScreenListener_CoopLoadScreen.ForgetWorld
    assert held_actors() == []
