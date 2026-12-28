#!/usr/bin/env python3
"""Native NVDA speech dictionaries: a replaced word must sound, and place its
index marks, exactly like the same request with the replacement typed in."""
import argparse
import ctypes
from pathlib import Path

import _reloq_eci_direct as direct
from _reloq_eci_direct import DirectEciEngine, EciIndex, EciPitch, EciText

ENGLISH, GERMAN, SPANISH, JAPANESE = 0x10000, 0x40000, 0x20000, 0x80000
ENTRIES = ("\ufeff# comment\n"
           "gmail\tg mail\t0\t0\n"
           "Pat\tPatricia\t1\t2\n"
           "karaoke\tkarey okey\t0\t2\n"
           "okey\toh key\t0\t2\n"
           "\\bv(\\d+)\\b\tversion \\1\t0\t1\n"
           "MyThing\tmy gadget\t1\t2\n"
           "silent\t\t0\t2\n"
           "ab*z\talphabet\t0\t6\n").encode("utf-8")


class Speaker:
    def __init__(self, dll, dialect=ENGLISH, encoding="utf-8"):
        self.engine = DirectEciEngine(dll, native_voice=True, dialect=dialect, encoding=encoding)
        lib = self.engine._dll
        self.add_entries = lib.eciAddTextDictionary
        self.add_entries.argtypes = (ctypes.c_void_p, ctypes.c_int, ctypes.c_char_p, ctypes.c_size_t)
        self.clear_entries = lib.eciClearTextDictionaries
        self.clear_entries.argtypes = (ctypes.c_void_p,)

    def add(self, data, language=0):
        return self.add_entries(self.engine._handle, language, data, len(data))

    def clear(self):
        assert self.clear_entries(self.engine._handle) == 1

    def speak(self, *parts):
        """The audio, and the sample position at which each index arrived."""
        audio, marks = bytearray(), []
        self.engine.speak(list(parts), audio.extend, lambda index: marks.append((index, len(audio))))
        return bytes(audio), marks


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--library", type=Path, required=True)
    dll = parser.parse_args().library.resolve()
    plain, replaced = Speaker(dll), Speaker(dll)
    assert replaced.add(ENTRIES) == 1

    def same(source, expected):
        source, expected = ((p,) if isinstance(p, str) else p for p in (source, expected))
        want, got = plain.speak(*expected), replaced.speak(*source)
        assert want[0] and got == want, (source, expected, len(got[0]), len(want[0]), got[1], want[1])

    # Every kind of entry, in file order: the karaoke entry feeds the okey one.
    for source, expected in (
            ("Open Gmail now.", "Open g mail now."),
            ("Pat and pat, Patch.", "Patricia and pat, Patch."),
            ("Karaoke night", "karey oh key night"),
            ("Install v12 today.", "Install version 12 today."),
            ("Say abcdz now.", "Say alphabet now."),
            ("Nothing here changes, not even iPhone.", "Nothing here changes, not even iPhone.")):
        same(source, expected)
    # Fragments of one word join first, and marks stay with their words.
    same(("Open gm", "ail now."), "Open g mail now.")
    one, two, three = EciIndex(1), EciIndex(2), EciIndex(3)
    same((one, "Open ", two, "Gmail", three, " now."), (one, "Open ", two, "g mail", three, " now."))
    same((EciPitch(80), "Karaoke ", EciPitch(50), one, "Pat"),
         (EciPitch(80), "karey oh key ", EciPitch(50), one, "Patricia"))
    # An entry sees the word before camel case is split.
    for speaker in (plain, replaced):
        speaker.engine.set_parameter(direct.CAMEL_CASE, 1)
    same("Use MyThing and MyOther.", "Use my gadget and MyOther.")
    for speaker in (plain, replaced):
        speaker.engine.set_parameter(direct.CAMEL_CASE, 0)
    # Spelled characters and annotations are not text to replace.
    for speaker in (plain, replaced):
        speaker.engine.set_parameter(direct.PROCESS_TAGS, 1)
    same("`ts2 gmail `ts0 gmail", "`ts2 gmail `ts0 g mail")
    same("Fast `vs90 gmail", "Fast `vs90 g mail")
    for speaker in (plain, replaced):
        speaker.engine.set_parameter(direct.PROCESS_TAGS, 0)
    assert replaced.add(b"x\tlonger words\t0\t0\n") == 1
    same("x", "x")
    # A request emptied by an entry still delivers its marks.
    assert [index for index, _ in replaced.speak(one, "silent", two)[1]] == [1, 2]
    # Phonemes take the same route as audio.
    assert (replaced.engine._phonemes_for_probe("Open Gmail now.") ==
            plain.engine._phonemes_for_probe("Open g mail now."))

    # A file without a usable entry is refused and changes nothing.
    for bad in (b"(\tx\t0\t1\n", b"only two\tfields\n", b"a\tb\t0\t9\n", b"\xff\tb\t0\t0\n"):
        assert replaced.add(bad) == 0, bad
    assert replaced.add(ENTRIES, 0x7f0000) == 0
    same("Open Gmail now.", "Open g mail now.")
    replaced.clear()
    same("Open Gmail now.", "Open Gmail now.")

    # Like NVDA, unusable lines are skipped; a host can ask for their numbers.
    check = replaced.engine._dll.eciCheckTextDictionary
    check.argtypes = (ctypes.c_char_p, ctypes.c_size_t, ctypes.POINTER(ctypes.c_int),
                      ctypes.c_int, ctypes.POINTER(ctypes.c_int))

    def examine(data, room=8):
        lines, invalid = (ctypes.c_int * max(room, 1))(), ctypes.c_int()
        usable = check(data, len(data), lines, room, invalid)
        return usable, invalid.value, list(lines[:min(room, invalid.value)])

    mixed = (b"# comment\r\n\r\ncat\tdog\t0\t2\r\nbad\r\n(\tx\t0\t1\r\na\tb\t0\t9\r\n"
             b"cow\thorse\t0\t2\nlast\tone\t2\t0")
    assert examine(mixed) == (2, 4, [4, 5, 6, 8]) and examine(mixed, 2) == (2, 4, [4, 5])
    assert examine(mixed, 0) == (2, 4, [])
    assert examine(ENTRIES) == (8, 0, []) and examine(b"") == (0, 0, [])
    assert examine(b"word\t`[.1tEst]\n") == (0, 1, [1]) and examine(b"gr\xfcn\tx\t0\t0\n")[0] == -1
    assert replaced.add(mixed) == 1
    same("A cat and a cow.", "A dog and a horse.")
    replaced.clear()

    # One language, several files, and an empty file.
    assert replaced.add(b"word\tnombre\t0\t2\n", SPANISH) == 1
    same("A word.", "A word.")
    assert replaced.add(b"") == replaced.add(b"word\tthing\t0\t2\n", ENGLISH) == replaced.add(b"thing\titem\t0\t2\n") == 1
    same("A word.", "A item.")
    for speaker in (plain, replaced):
        speaker.engine.set_parameter(direct.PROCESS_TAGS, 1)
    same("A word. `l2.0 word.", "A item. `l2.0 nombre.")

    # Other languages, and the byte-oriented German input.
    for dialect, encoding, entry, source, expected in (
            (GERMAN, "utf-8", "grün\tschöner Baum\t0\t2\n", "Das ist GRÜN hier.", "Das ist schöner Baum hier."),
            (GERMAN, "cp1252", "grün\tschöner Baum\t0\t2\n", "Das ist grün hier.", "Das ist schöner Baum hier."),
            (JAPANESE, "utf-8", "東京\tとうきょう\t0\t0\n", "東京です。", "とうきょうです。")):
        plain, replaced = Speaker(dll, dialect, encoding), Speaker(dll, dialect, encoding)
        assert replaced.add(entry.encode("utf-8")) == 1
        same(source, expected)

    # A file whose entries double the text is skipped; speech continues.
    plain, replaced = Speaker(dll), Speaker(dll)
    assert replaced.add(b"a\taa\t0\t0\n" * 64) == replaced.add(b"cat\tdog\t0\t2\n") == 1
    same("A cat.", "A dog.")
    print("Native NVDA dictionaries: entries, order, marks, languages and refusals passed")


if __name__ == "__main__":
    main()
