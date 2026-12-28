#!/usr/bin/env python3
"""Shares the tours through the app between several Macs.

    tours.py parts           which Macs are needed, as JSON
    tours.py <part>          the tours of one of them, one per line

With "[tours Map|Card]" in the first line of the commit message ($MESSAGE) only
those run, on one Mac. $NOW says what is worked on: it comes first on every Mac.
"""
import json
import os
import re
import sys

PARTS = 4
SOURCE = "AmgiApp/Tests/AmgiAppUITests/ScreenTourUITests.swift"
# Seconds that each part needs for something else: the first runs the unit
# tests, the last one has the iPhone.
OTHER_WORK = {1: 530, 4: 300}
# Seconds of the slow and the quick ones, measured in December 2026.
SECONDS = {
    "testMapStress": 356, "testDetails": 339, "testPens": 224, "testAMenu": 204, "testPortrait": 180, "testCardsOfASlide": 177,
    "testMapPen": 167, "testStudyHelp": 167, "testExamDays": 162, "testLecturesToCome": 154, "testNotebook": 138, "testCardWithThePen": 138,
    "testDark": 136, "testMapFromMemory": 130, "testTiming": 133, "testMapBox": 132, "testAskAboutAPiece": 130, "testHowThingsWork": 126, "testThingsOnAPage": 125,
    "testSearch": 85, "testMap": 84, "testTable": 82, "testMapWithoutAName": 79, "testStats": 76, "testCardExam": 74, "testSummary": 74,
    "testLinkOfAComputer": 66, "testGoal": 59, "testReminderAndSpace": 58, "testQuickNote": 50, "testTrash": 40,
}
USUAL = 110


def seconds(tour):
    return SECONDS.get(tour, USUAL)


def shared(tours, parts):
    """The longest first, each to whoever has the least to do."""
    load = {part: OTHER_WORK.get(part, 0) if parts > 1 else 0 for part in range(1, parts + 1)}
    work = {part: [] for part in load}
    for tour in sorted(tours, key=lambda tour: (-seconds(tour), tour)):
        part = min(load, key=lambda part: (load[part], part))
        work[part].append(tour)
        load[part] += seconds(tour)
    return work


def main():
    tours = re.findall(r"func (test[A-Za-z]*)", open(SOURCE).read())
    # Further down a message can also tell about these words.
    only = re.search(r"\[tours ([\w|]+)\]", os.environ.get("MESSAGE", "").partition("\n")[0])
    parts = PARTS
    if only:
        chosen = [tour for tour in tours if re.search(only[1], tour)]
        # A wrong name should not mean that nothing is looked at.
        if chosen:
            tours, parts = chosen, 1
    if sys.argv[1] == "parts":
        print(json.dumps(list(range(1, parts + 1))))
        return
    now = os.environ.get("NOW", "")
    mine = shared(tours, parts).get(int(sys.argv[1]), [])
    print("\n".join(sorted(mine, key=lambda tour: (not (now and re.search(now, tour)), tour))))


if __name__ == "__main__":
    main()
