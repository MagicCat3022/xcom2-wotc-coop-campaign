"""tests/ui_layout.py on box lines: the lines of CoopContentTests.LogBoxes, as a lab run logs them. Every test names its
break: the change to ui_layout that turns it red.
"""
from tests import ui_layout
from tests.ui_layout import Box, Problem

HEAD = "[0104.92] CoopContent: shot: boxes layer={} stage=1920x1080\n"
LINE = "[0104.92] CoopContent: shot: box {origin} {name} {kind} x={x} y={y} w={w} h={h}{extra}\n"


def lines(layer: str, *boxes) -> str:
    """A shot's lines: each box (origin, name, kind, x, y, w, h[, extra])."""
    text = HEAD.format(layer)
    for box in boxes:
        origin, name, kind, x, y, w, h, *extra = box
        text += LINE.format(origin=origin, name=name, kind=kind, x=x, y=y, w=w, h=h, extra=extra[0] if extra else "")
    return text


def checks(text: str) -> list:
    return [(p.check, p.text) for p in ui_layout.check_text(text)]


def test_a_shot_is_read_with_its_layer_boxes_values_and_html():
    # break: read the value as part of the HTML, or the HTML up to its first space
    text = lines("avenger", ("coop", "CoopHUDBox", "box", -12, 34, 500, 80),
                 ("coop", "CoopHUDRows#0", "row", 0, 40, 400, 30, " value=P2 Bob html=<font color='#fcfcfc'>HOST Ann</font>"),
                 ("game", "ResourceBar", "box", 0, 0, 1920, 60))
    shot, = ui_layout.parse(text)
    assert shot.layer == "avenger"
    assert [b.name for b in shot.boxes] == ["CoopHUDBox", "CoopHUDRows#0", "ResourceBar"]
    assert shot.boxes[0] == Box("coop", "CoopHUDBox", "box", -12, 34, 500, 80)
    assert (shot.boxes[1].value, shot.boxes[1].html) == ("P2 Bob", "<font color='#fcfcfc'>HOST Ann</font>")


def test_lines_before_the_first_layer_line_belong_to_no_shot():
    # break: start a shot at the first box line
    text = LINE.format(origin="coop", name="CoopX", kind="box", x=0, y=0, w=10, h=10, extra="") + lines("menu")
    assert [len(s.boxes) for s in ui_layout.parse(text)] == [0]


def test_a_box_inside_another_is_no_overlap():
    # break: report every pair of intersecting boxes
    text = lines("avenger", ("coop", "CoopHUDBox", "box", 0, 0, 500, 200), ("coop", "CoopHUDHeader", "box", 10, 10, 480, 40))
    assert checks(text) == []


def test_two_boxes_that_cross_are_reported_as_check_1():
    # break: compare the boxes' left edges only
    text = lines("avenger", ("coop", "CoopToastBox", "box", 0, 0, 640, 50), ("coop", "CoopHUDBox", "box", 600, 20, 500, 200))
    assert checks(text) == [(1, "CoopToastBox (0,0 640x50) overlaps CoopHUDBox (600,20 500x200)")]


def test_boxes_that_touch_or_differ_by_rounding_are_no_overlap():
    # break: SLACK of 0
    text = lines("avenger", ("coop", "CoopA", "box", 0, 0, 100, 50), ("coop", "CoopB", "box", 99, 0, 100, 50),
                 ("coop", "CoopC", "box", 0, 50, 100, 50))
    assert checks(text) == []


def test_a_coop_box_over_a_game_part_is_check_2():
    # break: check co-op boxes against each other only
    text = lines("avenger", ("coop", "CoopHUDBox", "box", 1400, 20, 500, 200), ("game", "ResourceBar", "box", 0, 0, 1920, 60))
    assert checks(text) == [(2, "CoopHUDBox (1400,20 500x200) overlaps the game's ResourceBar (0,0 1920x60)")]


def test_a_persistent_box_over_the_selected_unit_is_check_3_and_a_toast_is_not():
    # break: judge the toast too, or leave out the unit's flag
    text = lines("mission", ("coop", "CoopHUDBox", "box", 800, 400, 300, 100), ("coop", "CoopToastBox", "box", 800, 420, 300, 50),
                 ("game", "SelectedUnitBox", "box", 850, 380, 80, 160), ("game", "SelectedUnitFlag", "box", 1000, 450, 60, 30))
    assert checks(text) == [(3, "CoopHUDBox (800,400 300x100) overlaps the selected unit's SelectedUnitBox (850,380 80x160)"),
                            (3, "CoopHUDBox (800,400 300x100) overlaps the selected unit's SelectedUnitFlag (1000,450 60x30)")]


def test_the_selected_unit_is_no_game_part_for_check_2():
    # break: put the unit's box in the game parts
    text = lines("mission", ("coop", "CoopWaitBox", "box", 800, 400, 300, 100), ("game", "SelectedUnitBox", "box", 850, 380, 80, 160))
    assert [c for c, _ in checks(text)] == [3]


def test_text_that_sticks_out_of_its_box_is_check_4():
    # break: compare the text's top left corner only
    text = lines("avenger", ("coop", "CoopToastBox", "box", 0, 0, 200, 50), ("coop", "CoopToastText", "text", 10, 10, 300, 30))
    assert checks(text) == [(4, "text CoopToastText (10,10 300x30) sticks out of CoopToastBox (0,0 200x50)")]


def test_text_over_the_world_has_no_backing_on_the_avenger_and_in_a_mission_only():
    # break: judge the menu too, or not the mission
    one = ("coop", "CoopMarkerText", "text", 100, 100, 300, 30)
    assert checks(lines("avenger", one)) == [(5, "text CoopMarkerText (100,100 300x30) has no box behind it")]
    assert checks(lines("mission", one)) == [(5, "text CoopMarkerText (100,100 300x30) has no box behind it")]
    assert checks(lines("menu", one)) == []


def test_text_over_a_game_part_is_check_2_and_has_a_backing_for_check_5():
    # break: accept co-op boxes only as a backing
    text = lines("avenger", ("coop", "CoopLine", "text", 20, 20, 200, 30), ("game", "EventNotice", "box", 0, 0, 400, 80))
    assert checks(text) == [(2, "CoopLine (20,20 200x30) overlaps the game's EventNotice (0,0 400x80)")]


def test_text_colours_need_4_5_to_1_and_large_text_3_to_1():
    # #707070 on #000101 is 4.2:1 and #767676 4.6:1; break: 3:1 for every text, or the size of the first tag only
    box = ("coop", "CoopBox", "box", 0, 0, 400, 100)
    grey = "<font color='#707070'>Waiting</font>"
    big = "<font size='24' color='#707070'>WAITING</font>"
    ok = "<font color='#767676'>Waiting</font>"
    text = lambda html: lines("avenger", box, ("coop", "CoopText", "text", 10, 10, 200, 30, f" html={html}"))
    assert [c for c, _ in checks(text(grey))] == [6]
    assert checks(text(big)) == []
    assert checks(text(ok)) == []


def test_the_banner_and_the_toast_are_the_transient_boxes():
    # break: list every co-op box
    text = lines("mission", ("coop", "CoopTurnBannerBox", "box", 0, 0, 10, 10), ("coop", "CoopToastBox", "box", 0, 0, 10, 10),
                 ("coop", "CoopHUDBox", "box", 0, 0, 10, 10), ("game", "Objectives", "box", 0, 0, 10, 10))
    assert [b.name for b in ui_layout.transient(ui_layout.parse(text)[0])] == ["CoopTurnBannerBox", "CoopToastBox"]


def test_check_text_keeps_the_checks_asked_for():
    # break: ignore the checks argument
    text = lines("avenger", ("coop", "CoopHUDBox", "box", 1400, 20, 500, 200), ("game", "ResourceBar", "box", 0, 0, 1920, 60),
                 ("coop", "CoopMarkerText", "text", 100, 100, 300, 30))
    assert [p.check for p in ui_layout.check_text(text, (2,))] == [2]
    assert [p.check for p in ui_layout.check_text(text)] == [2, 5]


def test_a_screen_with_a_scrim_hides_the_games_parts_from_the_checks():
    # break: judge the game's parts under a modal screen
    text = lines("avenger", ("coop", "CoopHostFill", "scrim", 0, 0, 1920, 1080), ("coop", "CoopHostBox", "box", 460, 260, 1000, 560),
                 ("coop", "CoopHostTitle", "text", 500, 280, 400, 45), ("game", "ResourceBar", "box", 0, 0, 1920, 60),
                 ("game", "Shortcuts", "box", 540, 700, 980, 60))
    assert checks(text) == []


def test_a_coop_box_made_before_a_modal_screens_scrim_is_check_8():
    # break: leave out the boxes before the scrim, or judge the boxes after it too
    text = lines("avenger", ("coop", "CoopBatonBG", "box", 1250, 62, 500, 40), ("coop", "CoopHostFill", "scrim", 0, 0, 1920, 1080),
                 ("coop", "CoopHostBox", "box", 460, 260, 1000, 560))
    assert checks(text) == [(8, "CoopBatonBG (1250,62 500x40) is drawn over the scrim CoopHostFill")]


def test_the_loading_screen_is_in_the_modal_movie_and_covers_what_was_made_before_it():
    # break: take every scrim as one of the 2D movie
    text = lines("menu", ("coop", "CoopJoinButton", "box", 100, 900, 200, 40), ("coop", "CoopLoadingFill", "scrim", 0, 0, 1920, 1080),
                 ("coop", "CoopLoadingBox", "box", 570, 335, 780, 410))
    assert checks(text) == []


def test_a_box_made_after_the_loading_screen_is_under_its_scrim_too():
    # the main menu's button is made after the loading screen on the main menu map; the screen is in the modal movie, so
    # it covers the button. break: judge only the boxes made before the scrim
    text = lines("menu", ("coop", "CoopLoadingFill", "scrim", 0, 0, 1920, 1080), ("coop", "CoopLoadingTripLine", "text", 362, 1036, 1200, 26),
                 ("coop", "CoopJoinButton", "button", 353, 1024, 132, 41))
    assert [problem for problem in checks(text) if problem[0] == 1] == []


def test_a_text_in_the_games_unit_flag_is_judged_as_part_of_the_flag():
    # break: drop FLAG_PARTS, so an owner tag over the selected unit's flag fails checks 3 and 5
    tag = ("coop", "CoopOwnerTag", "text", 1020, 400, 66, 28)
    text = lines("mission", tag, ("game", "SelectedUnitFlag", "box", 1000, 388, 210, 45))
    assert checks(text) == []


def test_a_world_label_skips_the_overlap_checks_but_keeps_text_fit_and_backing(monkeypatch):
    # break: skip a world label in checks 4 and 5 too, or leave it in checks 1 and 3
    monkeypatch.setattr(ui_layout, "WORLD_LABELS", ("CoopWorldName",))
    label = ("coop", "CoopWorldName", "text", 1020, 400, 66, 28)
    text = lines("mission", label, ("game", "SelectedUnitFlag", "box", 1000, 388, 210, 45), ("coop", "CoopWaitBox", "box", 1000, 380, 100, 80))
    assert checks(text) == [(3, "CoopWaitBox (1000,380 100x80) overlaps the selected unit's SelectedUnitFlag (1000,388 210x45)")]
    assert checks(lines("mission", label)) == [(5, "text CoopWorldName (1020,400 66x28) has no box behind it")]


def test_a_notice_of_the_games_event_notices_stays_at_the_right_edge_in_the_bottom_half_in_a_mission():
    # break: judge the Avenger's notices too (they stand at the left), or leave out the top limit or the left limit
    right = ("game", "EventNotice", "box", 1500, 700, 400, 80)
    assert checks(lines("mission", right)) == []
    assert checks(lines("mission", ("game", "EventNotice", "box", 1400, 700, 400, 80))) == [
        (9, "EventNotice (1400,700 400x80) starts left of UI x 1440 or above UI y 600")]
    assert checks(lines("mission", ("game", "EventNotice", "box", 1500, 400, 400, 80))) == [
        (9, "EventNotice (1500,400 400x80) starts left of UI x 1440 or above UI y 600")]
    assert checks(lines("avenger", ("game", "EventNotice", "box", 10, 700, 400, 80))) == []


def test_a_notice_over_another_part_of_the_games_screen_is_check_9():
    # E2: two notices on the Armory reach into the description panel's frame. Break: leave the game's parts out of check 9, judge
    # the unit's box too, or let a modal screen's hidden parts count
    armory = ("game", "DescriptionBox", "box", 190, 590, 400, 145)
    assert checks(lines("avenger", armory, ("game", "EventNotice", "box", 0, 702, 420, 88))) == [
        (9, "EventNotice (0,702 420x88) overlaps the game's DescriptionBox (190,590 400x145)")]
    assert checks(lines("avenger", armory, ("game", "EventNotice", "box", 0, 792, 420, 88))) == []
    assert checks(lines("avenger", ("game", "EventNotice", "box", 0, 702, 420, 88), ("game", "EventNotice", "box", 0, 790, 420, 88))) == []
    assert checks(lines("mission", ("game", "SelectedUnitBox", "box", 1600, 700, 80, 160), ("game", "EventNotice", "box", 1500, 672, 420, 88))) == []
    assert checks(lines("avenger", armory, ("coop", "CoopFill", "scrim", 0, 0, 1920, 1080), ("game", "EventNotice", "box", 0, 702, 420, 88))) == []


def test_the_owner_tag_and_its_backing_are_parts_of_the_flag():
    # break: leave CoopOwnerTagBack out of FLAG_PARTS, so the backing over the selected unit's flag fails check 3
    back = ("coop", "CoopOwnerTagBack", "box", 1000, 380, 80, 34)
    tag = ("coop", "CoopOwnerTag", "text", 1010, 382, 60, 28)
    assert checks(lines("mission", back, tag, ("game", "SelectedUnitFlag", "box", 1000, 388, 210, 45))) == []


def test_an_owner_tag_stays_under_a_modal_screens_scrim_with_its_flag():
    # run 20261206-010411-test_firstmission_coop: the co-op screen in a mission dims the flags with their tags. Break: leave
    # FLAG_PARTS out of check 8, so each tag made before the screen fails it
    text = lines("mission", ("coop", "CoopOwnerTagBack", "box", 876, 231, 65, 34), ("coop", "CoopOwnerTag", "text", 879, 232, 55, 28),
                 ("coop", "CoopLobbyFill", "scrim", 0, 0, 1920, 1080), ("coop", "CoopLobbyBox", "box", 513, 385, 900, 312))
    assert checks(text) == []


def test_the_pause_menus_coop_row_is_part_of_the_menu():
    # run 20261206-010411-test_firstmission_coop: the pause menu stands over the selected unit, its Co-op row too. Break: drop
    # MENU_PARTS, so the row fails check 3; judge it in check 8, so it fails under the co-op screen's scrim
    item = ("coop", "CoopPauseItem", "box", 758, 508, 415, 37)
    assert checks(lines("mission", item, ("game", "SelectedUnitBox", "box", 920, 378, 80, 137))) == []
    assert checks(lines("mission", item, ("coop", "CoopLobbyFill", "scrim", 0, 0, 1920, 1080))) == []


def test_the_presence_label_and_its_backing_are_world_labels():
    # break: leave the pair out of WORLD_LABELS: the label over the selected unit fails checks 1 and 3
    back = ("coop", "CoopPresenceNameBack", "box", 1000, 380, 80, 30)
    name = ("coop", "CoopPresenceName", "text", 1000, 381, 80, 27, " html=<font size='18' color='#fdce2b'>ANN</font>")
    assert checks(lines("mission", back, name, ("game", "SelectedUnitBox", "box", 1010, 360, 80, 160))) == []
